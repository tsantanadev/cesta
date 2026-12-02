// Package metrictest reads the metrics code records in tests. It is separate
// from package testkit so that packages testkit depends on can use it too.
package metrictest

import (
	"context"
	"testing"

	sdkmetric "go.opentelemetry.io/otel/sdk/metric"
	"go.opentelemetry.io/otel/sdk/metric/metricdata"
)

// Reader is a MeterProvider whose metrics a test reads on demand.
type Reader struct {
	// Provider records the metrics; pass it to the code under test.
	Provider *sdkmetric.MeterProvider
	manual   *sdkmetric.ManualReader
}

// NewReader returns a Reader, shut down when t ends.
func NewReader(t testing.TB) *Reader {
	t.Helper()
	manual := sdkmetric.NewManualReader()
	mp := sdkmetric.NewMeterProvider(sdkmetric.WithReader(manual))
	// t.Context() is already canceled when cleanups run.
	t.Cleanup(func() { _ = mp.Shutdown(context.WithoutCancel(t.Context())) })
	return &Reader{Provider: mp, manual: manual}
}

// Collect returns every metric recorded so far, by name.
func (r *Reader) Collect(t testing.TB) map[string]metricdata.Aggregation {
	t.Helper()
	var rm metricdata.ResourceMetrics
	if err := r.manual.Collect(t.Context(), &rm); err != nil {
		t.Fatalf("collect metrics: %v", err)
	}
	out := map[string]metricdata.Aggregation{}
	for _, sm := range rm.ScopeMetrics {
		for _, m := range sm.Metrics {
			out[m.Name] = m.Data
		}
	}
	return out
}
