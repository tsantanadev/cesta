package sync

import (
	"context"
	"errors"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
	"go.opentelemetry.io/otel/metric"
	"go.opentelemetry.io/otel/metric/noop"
	sdkmetric "go.opentelemetry.io/otel/sdk/metric"
	"go.opentelemetry.io/otel/sdk/metric/metricdata"

	"github.com/tsantanadev/cesta/backend/internal/platform/clock"
)

// meteredProvider returns a MeterProvider whose metrics are read by the returned reader.
func meteredProvider(t *testing.T) (*sdkmetric.MeterProvider, *sdkmetric.ManualReader) {
	t.Helper()
	reader := sdkmetric.NewManualReader()
	mp := sdkmetric.NewMeterProvider(sdkmetric.WithReader(reader))
	// t.Context() is already canceled when cleanups run.
	t.Cleanup(func() { _ = mp.Shutdown(context.WithoutCancel(t.Context())) })
	return mp, reader
}

// recorded collects reader's metrics by name.
func recorded(t *testing.T, reader *sdkmetric.ManualReader) map[string]metricdata.Aggregation {
	t.Helper()
	var rm metricdata.ResourceMetrics
	if err := reader.Collect(t.Context(), &rm); err != nil {
		t.Fatalf("collect: %v", err)
	}
	out := map[string]metricdata.Aggregation{}
	for _, sm := range rm.ScopeMetrics {
		for _, m := range sm.Metrics {
			out[m.Name] = m.Data
		}
	}
	return out
}

// The API requires a client timestamp, so only a caller of the Service can omit
// one; this is checked here rather than through the HTTP API.
func TestAMutationWithoutAClientTimestampIsCountedButNotTimed(t *testing.T) {
	mp, reader := meteredProvider(t)
	m, err := newMetrics(mp)
	if err != nil {
		t.Fatalf("newMetrics: %v", err)
	}

	m.received(t.Context(), Mutation{Type: ItemCreate}, Result{Applied: true}, time.Now())

	got := recorded(t, reader)
	if _, ok := got[metricMutations]; !ok {
		t.Fatalf("recorded %v, want %s", got, metricMutations)
	}
	if _, ok := got[metricDelay]; ok {
		t.Fatalf("recorded %v, want no %s", got, metricDelay)
	}
}

// The API only accepts the known types, so only a caller of the Service can
// send another; this is checked here rather than through the HTTP API.
func TestAMutationOfAnUnknownTypeIsCountedAsUnknown(t *testing.T) {
	mp, reader := meteredProvider(t)
	m, err := newMetrics(mp)
	if err != nil {
		t.Fatalf("newMetrics: %v", err)
	}

	m.received(t.Context(), Mutation{Type: "item_frobnicate"}, Result{Reason: ReasonInvalidRequest}, time.Now())

	sum, ok := recorded(t, reader)[metricMutations].(metricdata.Sum[int64])
	if !ok || len(sum.DataPoints) != 1 {
		t.Fatalf("%s = %+v, want one data point", metricMutations, sum)
	}
	if typ, _ := sum.DataPoints[0].Attributes.Value("type"); typ.AsString() != "unknown" {
		t.Fatalf("type = %q, want unknown", typ.AsString())
	}
}

var errNoInstrument = errors.New("no instrument")

// brokenMeterProvider cannot create a histogram.
type brokenMeterProvider struct{ noop.MeterProvider }

func (brokenMeterProvider) Meter(string, ...metric.MeterOption) metric.Meter { return brokenMeter{} }

type brokenMeter struct{ noop.Meter }

func (brokenMeter) Int64Histogram(string, ...metric.Int64HistogramOption) (metric.Int64Histogram, error) {
	return noop.Int64Histogram{}, errNoInstrument
}

func TestNewServiceReportsAMetricItCannotCreate(t *testing.T) {
	_, err := NewService(nil, nil, nil, nil, nil, brokenMeterProvider{})

	if !errors.Is(err, errNoInstrument) {
		t.Fatalf("NewService error = %v, want %v", err, errNoInstrument)
	}
}

// A push the HTTP API answers with a 5xx cannot be caused through it: the
// signed-in User is read from the database before the push starts.
func TestAPushThatFailsRecordsNoBatchSize(t *testing.T) {
	mp, reader := meteredProvider(t)
	// Nothing listens on port 1: every transaction fails to start.
	db, err := pgxpool.New(t.Context(), "postgres://cesta@127.0.0.1:1/cesta?connect_timeout=1")
	if err != nil {
		t.Fatalf("pool: %v", err)
	}
	t.Cleanup(db.Close)
	s, err := NewService(db, clock.System{}, nil, nil, nil, mp)
	if err != nil {
		t.Fatalf("NewService: %v", err)
	}

	if _, err := s.Push(t.Context(), uuid.New(), []Mutation{{ID: uuid.New(), Type: ItemCreate}}); err == nil {
		t.Fatal("Push succeeded without a database")
	}

	if got := recorded(t, reader); got[metricBatchSize] != nil {
		t.Fatalf("recorded %s = %+v for a failed push, want nothing", metricBatchSize, got[metricBatchSize])
	}
}
