package firebase_test

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"sync/atomic"
	"testing"
	"time"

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
