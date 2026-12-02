// Package app wires the modular monolith into one HTTP handler.
//
// main builds Deps from real adapters; Seam 1 tests build them with a real
// Postgres and the fakes in package testkit/fakes.
package app

import (
	"context"
	"log/slog"
	"net/http"
	"strings"
	"time"

	"github.com/jackc/pgx/v5/pgxpool"
	"go.opentelemetry.io/contrib/instrumentation/net/http/otelhttp"
	"go.opentelemetry.io/otel"
	"go.opentelemetry.io/otel/metric"
	semconv "go.opentelemetry.io/otel/semconv/v1.43.0"
	"go.opentelemetry.io/otel/trace"

	"github.com/tsantanadev/cesta/backend/internal/httpapi"
	"github.com/tsantanadev/cesta/backend/internal/identity"
	"github.com/tsantanadev/cesta/backend/internal/lists"
	"github.com/tsantanadev/cesta/backend/internal/membership"
	"github.com/tsantanadev/cesta/backend/internal/platform/auth"
	"github.com/tsantanadev/cesta/backend/internal/platform/clock"
	"github.com/tsantanadev/cesta/backend/internal/platform/hosting"
	"github.com/tsantanadev/cesta/backend/internal/platform/ratelimit"
	"github.com/tsantanadev/cesta/backend/internal/sharing"
	cestasync "github.com/tsantanadev/cesta/backend/internal/sync"
)

// Deps are the external dependencies of the backend.
type Deps struct {
	DB            *pgxpool.Pool
	Logger        *slog.Logger
	TokenVerifier auth.TokenVerifier
	UserDeleter   auth.UserDeleter
	// Clock defaults to the system clock.
	Clock clock.Clock
	// RateLimits default to DefaultRateLimits.
	RateLimits RateLimits
	// TrustedProxyHops is how many proxies in front of the backend append the
	// client address to X-Forwarded-For. 0 uses the connection's address.
	TrustedProxyHops int
	// PublicHost is the custom domain Firebase Hosting serves the API on. When set,
	// requests that didn't come through it get 404 (see package hosting).
	PublicHost string
	// MaxListsPerUser is how many Lists a User can own that are not deleted.
	// 0 means lists.DefaultMaxPerUser.
	MaxListsPerUser int
	// MaxItemsPerList is how many Items a List can hold. 0 means
	// lists.DefaultMaxItemsPerList.
	MaxItemsPerList int
	// MaxMembersPerList is how many Members a List can have, including the Owner.
	// 0 means membership.DefaultMaxPerList.
	MaxMembersPerList int
	// MeterProvider records the backend's own metrics. nil means
	// otel.GetMeterProvider(), a no-op unless telemetry export is on.
	MeterProvider metric.MeterProvider
}

// RateLimits are the per-client-IP and per-User request limits.
type RateLimits struct {
	PerIP   ratelimit.Rule
	PerUser ratelimit.Rule
}

// DefaultRateLimits allow short bursts (a sync after reconnecting) and a steady
// 240 requests a minute per IP address and 120 per User.
var DefaultRateLimits = RateLimits{
	PerIP:   ratelimit.Rule{Burst: 120, Every: 250 * time.Millisecond},
	PerUser: ratelimit.Rule{Burst: 60, Every: 500 * time.Millisecond},
}

// Purge removes Lists deleted more than lists.RestoreWindow ago, old
// deleted_list_tombstones and expired deleted_auth_subjects, and returns how
// many Lists it removed. `cesta purge` runs it daily in production; Seam 1 runs
// it through testkit against the fake Clock.
func Purge(ctx context.Context, d Deps) (int, error) {
	c := d.Clock
	if c == nil {
		c = clock.System{}
	}
	now := c.Now()
	n, err := newLists(d, c, membership.NewService(d.DB, d.MaxMembersPerList)).Purge(ctx, now)
	if err != nil {
		return 0, err
	}
	if err := identity.PurgeDeletedSubjects(ctx, d.DB, now); err != nil {
		return 0, err
	}
	return n, nil
}

// newLists builds the lists module, the same way for serving and for the purge.
func newLists(d Deps, c clock.Clock, members *membership.Service) *lists.Service {
	return lists.NewService(d.DB, c, members, lists.Limits{ListsPerUser: d.MaxListsPerUser, ItemsPerList: d.MaxItemsPerList})
}

// New returns the backend's HTTP handler, instrumented with OpenTelemetry.
// Requests rejected by the hosting check are not traced. It fails only if the
// backend's metric instruments cannot be created.
func New(d Deps) (http.Handler, error) {
	c := d.Clock
	if c == nil {
		c = clock.System{}
	}
	limits := d.RateLimits
	if limits == (RateLimits{}) {
		limits = DefaultRateLimits
	}
	mp := d.MeterProvider
	if mp == nil {
		mp = otel.GetMeterProvider()
	}
	members := membership.NewService(d.DB, d.MaxMembersPerList)
	ls := newLists(d, c, members)
	users := identity.NewService(d.DB, c, d.TokenVerifier, d.UserDeleter, ratelimit.New(limits.PerUser, c))
	syncService, err := cestasync.NewService(d.DB, c, ls, members, users, mp)
	if err != nil {
		return nil, err
	}
	api := &httpapi.Server{
		DB:               d.DB,
		Logger:           d.Logger,
		Identity:         users,
		Lists:            ls,
		Sharing:          sharing.NewService(d.PublicHost, d.DB, c, ls, members, users),
		Sync:             syncService,
		PerIP:            ratelimit.New(limits.PerIP, c),
		TrustedProxyHops: d.TrustedProxyHops,
	}
	return hosting.OnlyVia(d.PublicHost, instrumentHTTP(api.Handler())), nil
}

// instrumentHTTP wraps next with OpenTelemetry tracing and metrics. otelhttp's
// default formatter names spans "{method} {route}" from r.Pattern after ServeMux
// matches; tagMatchedRoute also records http.route on the span itself.
func instrumentHTTP(next http.Handler) http.Handler {
	return otelhttp.NewHandler(tagMatchedRoute(next), "")
}

func tagMatchedRoute(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		span := trace.SpanFromContext(r.Context())
		defer func() {
			if route := routeFromPattern(r.Pattern); route != "" {
				span.SetAttributes(semconv.HTTPRoute(route))
			}
		}()
		next.ServeHTTP(w, r)
	})
}

func routeFromPattern(pattern string) string {
	if idx := strings.IndexByte(pattern, '/'); idx >= 0 {
		return pattern[idx:]
	}
	return ""
}
