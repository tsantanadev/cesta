package telemetry_test

import (
	"context"
	"testing"
	"time"

	"github.com/jackc/pgx/v5/pgxpool"
	"go.opentelemetry.io/otel/attribute"
	sdkmetric "go.opentelemetry.io/otel/sdk/metric"
	"go.opentelemetry.io/otel/sdk/metric/metricdata"

	"github.com/tsantanadev/cesta/backend/internal/platform/telemetry"
	"github.com/tsantanadev/cesta/backend/internal/testkit"
)

// observedPool returns a live pool of at most 4 connections whose metrics are read by the returned reader.
func observedPool(t *testing.T) (*pgxpool.Pool, *sdkmetric.ManualReader) {
	t.Helper()
	pool := testkit.NewDatabase(t)
	reader := sdkmetric.NewManualReader()
	mp := sdkmetric.NewMeterProvider(sdkmetric.WithReader(reader))
	t.Cleanup(func() { _ = mp.Shutdown(context.Background()) })
	if err := telemetry.ObserveDBPool(mp, pool); err != nil {
		t.Fatalf("ObserveDBPool: %v", err)
	}
	return pool, reader
}

func collect(t *testing.T, reader *sdkmetric.ManualReader) map[string]metricdata.Aggregation {
	t.Helper()
	var rm metricdata.ResourceMetrics
	if err := reader.Collect(context.Background(), &rm); err != nil {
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

// intPoints returns the int64 data points of a non-monotonic sum, keyed by their "state" attribute.
func intPoints(t *testing.T, metrics map[string]metricdata.Aggregation, name string) map[string]int64 {
	t.Helper()
	sum, ok := metrics[name].(metricdata.Sum[int64])
	if !ok {
		t.Fatalf("%s: got %T, want an int64 sum (have %v)", name, metrics[name], keys(metrics))
	}
	if sum.IsMonotonic {
		t.Errorf("%s is monotonic, want an up-down counter", name)
	}
	out := map[string]int64{}
	for _, dp := range sum.DataPoints {
		state, _ := dp.Attributes.Value(attribute.Key("state"))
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
	ctx := context.Background()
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

	usage := intPoints(t, metrics, "db.client.connections.usage")
	if usage["used"] != 1 || usage["idle"] != 1 {
		t.Errorf("db.client.connections.usage = %v, want used=1 idle=1", usage)
	}
	if maxConns := intPoints(t, metrics, "db.client.connections.max"); maxConns[""] != 4 {
		t.Errorf("db.client.connections.max = %v, want 4", maxConns)
	}
}

func TestDBPoolMetricsReportTimeSpentWaitingForAFreeConnection(t *testing.T) {
	pool, reader := observedPool(t)
	ctx := context.Background()
	var all []*pgxpool.Conn
	for range 4 {
		c, err := pool.Acquire(ctx)
		if err != nil {
			t.Fatalf("acquire: %v", err)
		}
		all = append(all, c)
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

	sum, ok := metrics["db.client.connections.acquire_wait_time"].(metricdata.Sum[float64])
	if !ok {
		t.Fatalf("db.client.connections.acquire_wait_time: got %T, want a float64 sum", metrics["db.client.connections.acquire_wait_time"])
	}
	if !sum.IsMonotonic || len(sum.DataPoints) != 1 {
		t.Fatalf("db.client.connections.acquire_wait_time = %+v, want one monotonic data point", sum)
	}
	if got := sum.DataPoints[0].Value; got < 0.04 {
		t.Errorf("db.client.connections.acquire_wait_time = %vs, want at least the ~0.05s the acquire waited", got)
	}
}
