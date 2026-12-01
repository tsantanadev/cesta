package firebase

import (
	"bytes"
	"context"
	"crypto/x509"
	"encoding/json"
	"encoding/pem"
	"errors"
	"fmt"
	"net/http"
	"net/url"
	"os"
	"strings"
	"sync"
	"time"

	"github.com/golang-jwt/jwt/v5"

	"github.com/tsantanadev/cesta/backend/internal/platform/auth"
	"github.com/tsantanadev/cesta/backend/internal/platform/clock"
)

// DefaultMetadataTokenURL returns an OAuth2 access token for Cloud Run / GCE's
// default runtime service account.
const DefaultMetadataTokenURL = "http://metadata.google.internal/computeMetadata/v1/instance/service-accounts/default/token" //nolint:gosec // public metadata endpoint URL, not a credential

const (
	defaultTokenURI    = "https://oauth2.googleapis.com/token" //nolint:gosec // public OAuth2 token endpoint URL, not a credential
	identityScope      = "https://www.googleapis.com/auth/identitytoolkit"
	deleteTimeout      = 10 * time.Second
	tokenRefreshMargin = time.Minute
	maxResponseBytes   = 64 << 10
)

var _ auth.UserDeleter = (*Deleter)(nil)

// Deleter deletes users from Firebase Authentication via the Identity Toolkit
// REST API using GCP Application Default Credentials (GOOGLE_APPLICATION_CREDENTIALS
// or the Cloud Run / GCE metadata server).
type Deleter struct {
	endpoint        string
	metadataURL     string
	credentialsFile string
	client          *http.Client
	clock           clock.Clock

	mu      sync.Mutex
	token   string
	expires time.Time
}

// DeleterOption configures a Deleter.
type DeleterOption func(*Deleter)

// WithEndpoint overrides the Identity Toolkit accounts:delete URL.
func WithEndpoint(endpoint string) DeleterOption {
	return func(d *Deleter) { d.endpoint = endpoint }
}

// WithMetadataURL overrides the GCP metadata server token URL and disables
// GOOGLE_APPLICATION_CREDENTIALS lookup so tests stay deterministic.
func WithMetadataURL(metadataURL string) DeleterOption {
	return func(d *Deleter) {
		d.metadataURL = metadataURL
		d.credentialsFile = ""
	}
}

// WithDeleterClock uses c as the current time.
func WithDeleterClock(c clock.Clock) DeleterOption {
	return func(d *Deleter) { d.clock = c }
}

// NewDeleter returns a Deleter for Firebase projectID.
func NewDeleter(projectID string, opts ...DeleterOption) *Deleter {
	d := &Deleter{
		endpoint:        "https://identitytoolkit.googleapis.com/v1/projects/" + url.PathEscape(projectID) + "/accounts:delete",
		metadataURL:     DefaultMetadataTokenURL,
		credentialsFile: os.Getenv("GOOGLE_APPLICATION_CREDENTIALS"),
		client:          &http.Client{Timeout: deleteTimeout},
		clock:           clock.System{},
	}
	for _, opt := range opts {
		opt(d)
	}
	return d
}

// DeleteUser removes subject (the Firebase UID) from Firebase Authentication.
// USER_NOT_FOUND is treated idempotently as success.
func (d *Deleter) DeleteUser(ctx context.Context, subject string) error {
	if subject == "" {
		return errors.New("firebase: delete user: empty subject")
	}
	tok, err := d.accessToken(ctx)
	if err != nil {
		return fmt.Errorf("firebase: delete user: %w", err)
	}
	payload, err := json.Marshal(struct {
		LocalID string `json:"localId"`
	}{LocalID: subject})
	if err != nil {
		return fmt.Errorf("firebase: delete user: %w", err)
	}
	reqCtx, cancel := context.WithTimeout(ctx, deleteTimeout)
	defer cancel()
	req, err := http.NewRequestWithContext(reqCtx, http.MethodPost, d.endpoint, bytes.NewReader(payload))
	if err != nil {
		return fmt.Errorf("firebase: delete user: %w", err)
	}
	req.Header.Set("Authorization", "Bearer "+tok)
	req.Header.Set("Content-Type", "application/json")

	res, err := d.client.Do(req)
	if err != nil {
		return fmt.Errorf("firebase: delete user: %w", err)
	}
	defer func() { _ = res.Body.Close() }()

	if res.StatusCode == http.StatusOK {
		return nil
	}
	if res.StatusCode == http.StatusUnauthorized {
		d.invalidateToken(tok)
	}
	var errResp struct {
		Error struct {
			Message string `json:"message"`
		} `json:"error"`
	}
	_ = json.NewDecoder(http.MaxBytesReader(nil, res.Body, maxResponseBytes)).Decode(&errResp)
	if strings.Contains(errResp.Error.Message, "USER_NOT_FOUND") {
		return nil
	}
	if errResp.Error.Message != "" {
		return fmt.Errorf("firebase: delete user: %s (%s)", res.Status, errResp.Error.Message)
	}
	return fmt.Errorf("firebase: delete user: %s", res.Status)
}

func (d *Deleter) invalidateToken(tok string) {
	d.mu.Lock()
	defer d.mu.Unlock()
	if d.token == tok {
		d.token = ""
		d.expires = time.Time{}
	}
}

func (d *Deleter) accessToken(ctx context.Context) (string, error) {
	d.mu.Lock()
	defer d.mu.Unlock()
	now := d.clock.Now()
	if d.token != "" && now.Add(tokenRefreshMargin).Before(d.expires) {
		return d.token, nil
	}
	tok, ttl, err := d.fetchToken(ctx, now)
	if err != nil {
		return "", err
	}
	d.token = tok
	d.expires = now.Add(ttl)
	return tok, nil
}

func (d *Deleter) fetchToken(ctx context.Context, now time.Time) (string, time.Duration, error) {
	if d.credentialsFile != "" {
		return d.fetchCredentialsFileToken(ctx, now)
	}
	return d.fetchMetadataToken(ctx)
}

func (d *Deleter) fetchMetadataToken(ctx context.Context) (string, time.Duration, error) {
	reqCtx, cancel := context.WithTimeout(ctx, fetchTimeout)
	defer cancel()
	req, err := http.NewRequestWithContext(reqCtx, http.MethodGet, d.metadataURL, http.NoBody)
	if err != nil {
		return "", 0, err
	}
	req.Header.Set("Metadata-Flavor", "Google")
	res, err := d.client.Do(req)
	if err != nil {
		return "", 0, fmt.Errorf("fetch metadata token: %w", err)
	}
	defer func() { _ = res.Body.Close() }()
	if res.StatusCode != http.StatusOK {
		return "", 0, fmt.Errorf("metadata token endpoint answered %s", res.Status)
	}
	return decodeTokenResponse(res)
}

func (d *Deleter) fetchCredentialsFileToken(ctx context.Context, now time.Time) (string, time.Duration, error) {
	raw, err := os.ReadFile(d.credentialsFile)
	if err != nil {
		return "", 0, fmt.Errorf("read credentials file: %w", err)
	}
	var creds struct {
		Type         string `json:"type"`
		ClientEmail  string `json:"client_email"`
		PrivateKey   string `json:"private_key"`
		TokenURI     string `json:"token_uri"`
		ClientID     string `json:"client_id"`
		ClientSecret string `json:"client_secret"`
		RefreshToken string `json:"refresh_token"`
	}
	if err := json.Unmarshal(raw, &creds); err != nil {
		return "", 0, fmt.Errorf("decode credentials file: %w", err)
	}
	tokenURI := creds.TokenURI
	if tokenURI == "" {
		tokenURI = defaultTokenURI
	}
	form := url.Values{}
	switch creds.Type {
	case "service_account":
		assertion, err := signServiceAccountAssertion(creds.ClientEmail, creds.PrivateKey, tokenURI, now)
		if err != nil {
			return "", 0, err
		}
		form.Set("grant_type", "urn:ietf:params:oauth:grant-type:jwt-bearer")
		form.Set("assertion", assertion)
	case "authorized_user":
		form.Set("grant_type", "refresh_token")
		form.Set("client_id", creds.ClientID)
		form.Set("client_secret", creds.ClientSecret)
		form.Set("refresh_token", creds.RefreshToken)
	default:
		return "", 0, fmt.Errorf("unsupported credentials type %q", creds.Type)
	}
	reqCtx, cancel := context.WithTimeout(ctx, fetchTimeout)
	defer cancel()
	req, err := http.NewRequestWithContext(reqCtx, http.MethodPost, tokenURI, strings.NewReader(form.Encode()))
	if err != nil {
		return "", 0, err
	}
	req.Header.Set("Content-Type", "application/x-www-form-urlencoded")
	res, err := d.client.Do(req)
	if err != nil {
		return "", 0, fmt.Errorf("exchange credentials token: %w", err)
	}
	defer func() { _ = res.Body.Close() }()
	if res.StatusCode != http.StatusOK {
		return "", 0, fmt.Errorf("token endpoint answered %s", res.Status)
	}
	return decodeTokenResponse(res)
}

func signServiceAccountAssertion(email, pemKey, tokenURI string, now time.Time) (string, error) {
	block, _ := pem.Decode([]byte(pemKey))
	if block == nil {
		return "", errors.New("decode service account private key: invalid PEM")
	}
	key, err := x509.ParsePKCS8PrivateKey(block.Bytes)
	if err != nil {
		key, err = x509.ParsePKCS1PrivateKey(block.Bytes)
		if err != nil {
			return "", fmt.Errorf("parse service account private key: %w", err)
		}
	}
	claims := jwt.MapClaims{
		"iss":   email,
		"scope": identityScope,
		"aud":   tokenURI,
		"iat":   now.Unix(),
		"exp":   now.Add(time.Hour).Unix(),
	}
	signed, err := jwt.NewWithClaims(jwt.SigningMethodRS256, claims).SignedString(key)
	if err != nil {
		return "", fmt.Errorf("sign service account assertion: %w", err)
	}
	return signed, nil
}

func decodeTokenResponse(res *http.Response) (string, time.Duration, error) {
	var body struct {
		AccessToken string `json:"access_token"`
		ExpiresIn   int    `json:"expires_in"`
	}
	if err := json.NewDecoder(http.MaxBytesReader(nil, res.Body, maxResponseBytes)).Decode(&body); err != nil {
		return "", 0, fmt.Errorf("decode access token: %w", err)
	}
	if body.AccessToken == "" {
		return "", 0, errors.New("token endpoint returned an empty access token")
	}
	ttl := time.Duration(body.ExpiresIn) * time.Second
	if ttl <= 0 {
		ttl = time.Hour
	}
	return body.AccessToken, ttl, nil
}
