package telemetry_test

import (
	"context"
	"testing"
	"time"

	"github.com/jackc/pgx/v5/pgxpool"
	"go.opentelemetry.io/otel/attribute"
	"go.opentelemetry.io/otel/metric/noop"
	sdkmetric "go.opentelemetry.io/otel/sdk/metric"
	"go.opentelemetry.io/otel/sdk/metric/metricdata"

	"github.com/tsantanadev/cesta/backend/internal/platform/telemetry"
	"github.com/tsantanadev/cesta/backend/internal/testkit"
)

// poolNameKey is the semconv attribute naming the pool a connection metric describes.
const poolNameKey = attribute.Key("db.client.connection.pool.name")

// observedPool returns a live pool of at most 4 connections whose metrics are read by the returned reader.
func observedPool(t *testing.T) (*pgxpool.Pool, *sdkmetric.ManualReader) {
	t.Helper()
	pool := testkit.NewDatabase(t)
	reader := sdkmetric.NewManualReader()
	mp := sdkmetric.NewMeterProvider(sdkmetric.WithReader(reader))
	// t.Context() is already canceled when cleanups run.
	t.Cleanup(func() { _ = mp.Shutdown(context.WithoutCancel(t.Context())) })
	if err := telemetry.ObserveDBPool(mp, pool); err != nil {
		t.Fatalf("ObserveDBPool: %v", err)
	}
	return pool, reader
}

func collect(t *testing.T, reader *sdkmetric.ManualReader) map[string]metricdata.Aggregation {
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

// sum returns metric name as a sum of N, failing unless it has the wanted monotonicity
// and every data point names the app pool.
func sum[N int64 | float64](t *testing.T, metrics map[string]metricdata.Aggregation, name string, monotonic bool) metricdata.Sum[N] {
	t.Helper()
	s, ok := metrics[name].(metricdata.Sum[N])
	if !ok {
		t.Fatalf("%s: got %T, want %T (have %v)", name, metrics[name], s, keys(metrics))
	}
	if s.IsMonotonic != monotonic {
		t.Errorf("%s: monotonic = %v, want %v", name, s.IsMonotonic, monotonic)
	}
	for _, dp := range s.DataPoints {
		if pn, _ := dp.Attributes.Value(poolNameKey); pn.AsString() != telemetry.AppPoolName {
			t.Errorf("%s: %s = %q, want %q", name, poolNameKey, pn.AsString(), telemetry.AppPoolName)
		}
	}
	return s
}

// intPoints returns the int64 data points of a non-monotonic sum, keyed by their "db.client.connection.state" attribute.
func intPoints(t *testing.T, metrics map[string]metricdata.Aggregation, name string) map[string]int64 {
	t.Helper()
	out := map[string]int64{}
	for _, dp := range sum[int64](t, metrics, name, false).DataPoints {
		state, _ := dp.Attributes.Value(attribute.Key("db.client.connection.state"))
		out[state.AsString()] = dp.Value
	}
	return out
}

func keys(m map[string]metricdata.Aggregation) []string {
	var ks []string
	for k := range m {
		ks = append(ks, k)
	}
	return ks
}

func TestDBPoolMetricsReportUsedIdleAndMaxConnections(t *testing.T) {
	pool, reader := observedPool(t)
	ctx := t.Context()
	held, err := pool.Acquire(ctx)
	if err != nil {
		t.Fatalf("acquire: %v", err)
	}
	defer held.Release()
	released, err := pool.Acquire(ctx)
	if err != nil {
		t.Fatalf("acquire: %v", err)
	}
	released.Release()

	metrics := collect(t, reader)

	usage := intPoints(t, metrics, telemetry.MetricConnUsage)
	if usage["used"] != 1 || usage["idle"] != 1 {
		t.Errorf("%s = %v, want used=1 idle=1", telemetry.MetricConnUsage, usage)
	}
	if maxConns := intPoints(t, metrics, telemetry.MetricConnMax); maxConns[""] != 4 {
		t.Errorf("%s = %v, want 4", telemetry.MetricConnMax, maxConns)
	}
}

func TestDBPoolMetricsReportTimeSpentWaitingForAFreeConnection(t *testing.T) {
	pool, reader := observedPool(t)
	ctx := t.Context()
	var all []*pgxpool.Conn
	for range 4 {
		c, err := pool.Acquire(ctx)
		if err != nil {
			t.Fatalf("acquire: %v", err)
		}
		all = append(all, c)
	}
	// Opening those 4 connections already counts as waiting; measure only the blocked acquire.
	before := sum[float64](t, collect(t, reader), telemetry.MetricConnWaitTime, true)
	if len(before.DataPoints) != 1 {
		t.Fatalf("%s = %+v, want one data point", telemetry.MetricConnWaitTime, before)
	}
	waited := make(chan error)
	go func() {
		c, err := pool.Acquire(ctx)
		if err == nil {
			c.Release()
		}
		waited <- err
	}()
	time.Sleep(50 * time.Millisecond)
	for _, c := range all {
		c.Release()
	}
	if err := <-waited; err != nil {
		t.Fatalf("waiting acquire: %v", err)
	}

	metrics := collect(t, reader)

	wait := sum[float64](t, metrics, telemetry.MetricConnWaitTime, true)
	if len(wait.DataPoints) != 1 {
		t.Fatalf("%s = %+v, want one data point", telemetry.MetricConnWaitTime, wait)
	}
	if got := wait.DataPoints[0].Value - before.DataPoints[0].Value; got < 0.04 {
		t.Errorf("%s rose by %vs, want at least the ~0.05s the acquire waited", telemetry.MetricConnWaitTime, got)
	}
}

func TestDBPoolMetricsAreANoOpWhenExportIsOff(t *testing.T) {
	// With export off the meter provider is a no-op: registering succeeds and nothing is
	// ever collected, so the (here nil) pool is never read.
	if err := telemetry.ObserveDBPool(noop.NewMeterProvider(), nil); err != nil {
		t.Fatalf("ObserveDBPool with a no-op meter provider: %v", err)
	}
}
