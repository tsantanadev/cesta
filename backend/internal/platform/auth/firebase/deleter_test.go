package firebase_test

import (
	"context"
	"crypto/rand"
	"crypto/rsa"
	"crypto/x509"
	"encoding/json"
	"encoding/pem"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"sync/atomic"
	"testing"
	"time"

	"github.com/golang-jwt/jwt/v5"

	"github.com/tsantanadev/cesta/backend/internal/platform/auth/firebase"
	"github.com/tsantanadev/cesta/backend/internal/testkit/fakes"
)

type metadataServer struct {
	srv     *httptest.Server
	fetches atomic.Int32
	token   string
	down    atomic.Bool
}

func newMetadataServer(t *testing.T, token string) *metadataServer {
	t.Helper()
	ms := &metadataServer{token: token}
	ms.srv = httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		ms.fetches.Add(1)
		if r.Header.Get("Metadata-Flavor") != "Google" {
			http.Error(w, "missing Metadata-Flavor header", http.StatusForbidden)
			return
		}
		if ms.down.Load() {
			http.Error(w, "unavailable", http.StatusServiceUnavailable)
			return
		}
		_ = json.NewEncoder(w).Encode(map[string]any{
			"access_token": ms.token,
			"expires_in":   3600,
			"token_type":   "Bearer",
		})
	}))
	t.Cleanup(ms.srv.Close)
	return ms
}

func TestDeleterCallsIdentityToolkitWithMetadataToken(t *testing.T) {
	ms := newMetadataServer(t, "gcp-access-token")
	var gotAuth, gotLocalID string
	idp := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodPost {
			t.Errorf("method = %s, want POST", r.Method)
		}
		gotAuth = r.Header.Get("Authorization")
		var body struct {
			LocalID string `json:"localId"`
		}
		if err := json.NewDecoder(r.Body).Decode(&body); err != nil {
			t.Errorf("decode request body: %v", err)
		}
		gotLocalID = body.LocalID
		w.WriteHeader(http.StatusOK)
		_, _ = w.Write([]byte(`{"kind":"identitytoolkit#DeleteAccountResponse"}`))
	}))
	t.Cleanup(idp.Close)

	d := firebase.NewDeleter(project,
		firebase.WithEndpoint(idp.URL),
		firebase.WithMetadataURL(ms.srv.URL),
		firebase.WithDeleterClock(fakes.NewClock(now)),
	)

	if err := d.DeleteUser(context.Background(), "uid-ana"); err != nil {
		t.Fatalf("DeleteUser: %v", err)
	}
	if gotAuth != "Bearer gcp-access-token" {
		t.Fatalf("Authorization = %q, want %q", gotAuth, "Bearer gcp-access-token")
	}
	if gotLocalID != "uid-ana" {
		t.Fatalf("localId = %q, want %q", gotLocalID, "uid-ana")
	}
}

func TestDeleterTreatsUserNotFoundIdempotently(t *testing.T) {
	ms := newMetadataServer(t, "gcp-access-token")
	idp := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		w.WriteHeader(http.StatusBadRequest)
		_, _ = w.Write([]byte(`{"error":{"code":400,"message":"USER_NOT_FOUND","errors":[{"message":"USER_NOT_FOUND"}]}}`))
	}))
	t.Cleanup(idp.Close)

	d := firebase.NewDeleter(project,
		firebase.WithEndpoint(idp.URL),
		firebase.WithMetadataURL(ms.srv.URL),
		firebase.WithDeleterClock(fakes.NewClock(now)),
	)

	if err := d.DeleteUser(context.Background(), "uid-already-gone"); err != nil {
		t.Fatalf("DeleteUser on USER_NOT_FOUND = %v, want nil", err)
	}
}

func TestDeleterCachesAndRefreshesMetadataTokens(t *testing.T) {
	ms := newMetadataServer(t, "gcp-access-token")
	idp := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		w.WriteHeader(http.StatusOK)
		_, _ = w.Write([]byte(`{}`))
	}))
	t.Cleanup(idp.Close)

	clk := fakes.NewClock(now)
	d := firebase.NewDeleter(project,
		firebase.WithEndpoint(idp.URL),
		firebase.WithMetadataURL(ms.srv.URL),
		firebase.WithDeleterClock(clk),
	)

	for range 3 {
		if err := d.DeleteUser(context.Background(), "uid-ana"); err != nil {
			t.Fatalf("DeleteUser: %v", err)
		}
	}
	if got := ms.fetches.Load(); got != 1 {
		t.Fatalf("metadata fetches = %d, want 1", got)
	}

	clk.Advance(time.Hour)
	if err := d.DeleteUser(context.Background(), "uid-bruno"); err != nil {
		t.Fatalf("DeleteUser after expiry: %v", err)
	}
	if got := ms.fetches.Load(); got != 2 {
		t.Fatalf("metadata fetches after expiry = %d, want 2", got)
	}
}

func TestDeleterReportsErrors(t *testing.T) {
	ms := newMetadataServer(t, "gcp-access-token")
	idp := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		w.WriteHeader(http.StatusForbidden)
		_, _ = w.Write([]byte(`{"error":{"code":403,"message":"PERMISSION_DENIED"}}`))
	}))
	t.Cleanup(idp.Close)

	d := firebase.NewDeleter(project,
		firebase.WithEndpoint(idp.URL),
		firebase.WithMetadataURL(ms.srv.URL),
		firebase.WithDeleterClock(fakes.NewClock(now)),
	)

	if err := d.DeleteUser(context.Background(), ""); err == nil {
		t.Fatal("DeleteUser(\"\") = nil, want error")
	}
	if err := d.DeleteUser(context.Background(), "uid-ana"); err == nil {
		t.Fatal("DeleteUser on 403 = nil, want error")
	}

	ms.down.Store(true)
	d2 := firebase.NewDeleter(project,
		firebase.WithEndpoint(idp.URL),
		firebase.WithMetadataURL(ms.srv.URL),
		firebase.WithDeleterClock(fakes.NewClock(now)),
	)
	if err := d2.DeleteUser(context.Background(), "uid-ana"); err == nil {
		t.Fatal("DeleteUser with metadata server down = nil, want error")
	}
}

func TestDeleterUsesServiceAccountCredentialsFile(t *testing.T) {
	key, err := rsa.GenerateKey(rand.Reader, 2048)
	if err != nil {
		t.Fatalf("generate RSA key: %v", err)
	}
	pkcs8, err := x509.MarshalPKCS8PrivateKey(key)
	if err != nil {
		t.Fatalf("marshal PKCS8 key: %v", err)
	}
	pemKey := pem.EncodeToMemory(&pem.Block{Type: "PRIVATE KEY", Bytes: pkcs8})

	const clientEmail = "cesta-backend@cesta-test.iam.gserviceaccount.com"
	var gotGrantType, gotAssertion string
	tokenSrv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodPost {
			t.Errorf("token method = %s, want POST", r.Method)
		}
		if err := r.ParseForm(); err != nil {
			t.Errorf("parse token form: %v", err)
			http.Error(w, "bad form", http.StatusBadRequest)
			return
		}
		gotGrantType = r.FormValue("grant_type")
		gotAssertion = r.FormValue("assertion")
		_ = json.NewEncoder(w).Encode(map[string]any{
			"access_token": "sa-access-token",
			"expires_in":   3600,
			"token_type":   "Bearer",
		})
	}))
	t.Cleanup(tokenSrv.Close)

	credsJSON, err := json.Marshal(map[string]string{
		"type":         "service_account",
		"client_email": clientEmail,
		"private_key":  string(pemKey),
		"token_uri":    tokenSrv.URL,
	})
	if err != nil {
		t.Fatalf("marshal service account credentials: %v", err)
	}
	credsPath := filepath.Join(t.TempDir(), "service-account.json")
	if err := os.WriteFile(credsPath, credsJSON, 0o600); err != nil {
		t.Fatalf("write credentials file: %v", err)
	}
	t.Setenv("GOOGLE_APPLICATION_CREDENTIALS", credsPath)

	var gotAuth, gotLocalID string
	idp := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		gotAuth = r.Header.Get("Authorization")
		var body struct {
			LocalID string `json:"localId"`
		}
		if err := json.NewDecoder(r.Body).Decode(&body); err != nil {
			t.Errorf("decode request body: %v", err)
		}
		gotLocalID = body.LocalID
		w.WriteHeader(http.StatusOK)
		_, _ = w.Write([]byte(`{}`))
	}))
	t.Cleanup(idp.Close)

	d := firebase.NewDeleter(project,
		firebase.WithEndpoint(idp.URL),
		firebase.WithDeleterClock(fakes.NewClock(now)),
	)

	if err := d.DeleteUser(context.Background(), "uid-sa"); err != nil {
		t.Fatalf("DeleteUser with service_account ADC: %v", err)
	}
	if gotGrantType != "urn:ietf:params:oauth:grant-type:jwt-bearer" {
		t.Fatalf("grant_type = %q, want jwt-bearer", gotGrantType)
	}
	parsed, err := jwt.Parse(gotAssertion, func(tok *jwt.Token) (any, error) {
		if tok.Method != jwt.SigningMethodRS256 {
			t.Errorf("signing method = %v, want RS256", tok.Method)
		}
		return &key.PublicKey, nil
	}, jwt.WithTimeFunc(func() time.Time { return now }))
	if err != nil || !parsed.Valid {
		t.Fatalf("verify JWT assertion: err=%v valid=%v", err, parsed != nil && parsed.Valid)
	}
	claims, ok := parsed.Claims.(jwt.MapClaims)
	if !ok {
		t.Fatalf("claims type = %T, want jwt.MapClaims", parsed.Claims)
	}
	if claims["iss"] != clientEmail || claims["aud"] != tokenSrv.URL ||
		claims["scope"] != "https://www.googleapis.com/auth/identitytoolkit" {
		t.Fatalf("unexpected JWT claims: %+v", claims)
	}
	if gotAuth != "Bearer sa-access-token" || gotLocalID != "uid-sa" {
		t.Fatalf("IdP call = (auth=%q, localId=%q), want (Bearer sa-access-token, uid-sa)", gotAuth, gotLocalID)
	}
}

func TestDeleterUsesAuthorizedUserCredentialsFile(t *testing.T) {
	var gotGrantType, gotClientID, gotClientSecret, gotRefreshToken string
	tokenSrv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodPost {
			t.Errorf("token method = %s, want POST", r.Method)
		}
		if err := r.ParseForm(); err != nil {
			t.Errorf("parse token form: %v", err)
			http.Error(w, "bad form", http.StatusBadRequest)
			return
		}
		gotGrantType = r.FormValue("grant_type")
		gotClientID = r.FormValue("client_id")
		gotClientSecret = r.FormValue("client_secret")
		gotRefreshToken = r.FormValue("refresh_token")
		_ = json.NewEncoder(w).Encode(map[string]any{
			"access_token": "adc-user-token",
			"expires_in":   3600,
			"token_type":   "Bearer",
		})
	}))
	t.Cleanup(tokenSrv.Close)

	credsJSON, err := json.Marshal(map[string]string{
		"type":          "authorized_user",
		"client_id":     "test-client-id",
		"client_secret": "test-client-secret",
		"refresh_token": "test-refresh-token",
		"token_uri":     tokenSrv.URL,
	})
	if err != nil {
		t.Fatalf("marshal authorized_user credentials: %v", err)
	}
	credsPath := filepath.Join(t.TempDir(), "authorized-user.json")
	if err := os.WriteFile(credsPath, credsJSON, 0o600); err != nil {
		t.Fatalf("write credentials file: %v", err)
	}
	t.Setenv("GOOGLE_APPLICATION_CREDENTIALS", credsPath)

	var gotAuth, gotLocalID string
	idp := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		gotAuth = r.Header.Get("Authorization")
		var body struct {
			LocalID string `json:"localId"`
		}
		if err := json.NewDecoder(r.Body).Decode(&body); err != nil {
			t.Errorf("decode request body: %v", err)
		}
		gotLocalID = body.LocalID
		w.WriteHeader(http.StatusOK)
		_, _ = w.Write([]byte(`{}`))
	}))
	t.Cleanup(idp.Close)

	d := firebase.NewDeleter(project,
		firebase.WithEndpoint(idp.URL),
		firebase.WithDeleterClock(fakes.NewClock(now)),
	)

	if err := d.DeleteUser(context.Background(), "uid-adc"); err != nil {
		t.Fatalf("DeleteUser with authorized_user ADC: %v", err)
	}
	if gotGrantType != "refresh_token" || gotClientID != "test-client-id" ||
		gotClientSecret != "test-client-secret" || gotRefreshToken != "test-refresh-token" {
		t.Fatalf("token exchange form = (%q, %q, %q, %q), want (refresh_token, test-client-id, test-client-secret, test-refresh-token)",
			gotGrantType, gotClientID, gotClientSecret, gotRefreshToken)
	}
	if gotAuth != "Bearer adc-user-token" || gotLocalID != "uid-adc" {
		t.Fatalf("IdP call = (auth=%q, localId=%q), want (Bearer adc-user-token, uid-adc)", gotAuth, gotLocalID)
	}
}
