package sync

import (
	"context"
	"testing"
	"time"

	sdkmetric "go.opentelemetry.io/otel/sdk/metric"
	"go.opentelemetry.io/otel/sdk/metric/metricdata"
)

// The API requires a client timestamp, so only a caller of the Service can omit
// one; this is checked here rather than through the HTTP API.
func TestAMutationWithoutAClientTimestampIsCountedButNotTimed(t *testing.T) {
	reader := sdkmetric.NewManualReader()
	mp := sdkmetric.NewMeterProvider(sdkmetric.WithReader(reader))
	t.Cleanup(func() { _ = mp.Shutdown(context.WithoutCancel(t.Context())) })

	newMetrics(mp).mutation(t.Context(), Mutation{Type: ItemCreate}, Result{Applied: true}, false, time.Now())

	var rm metricdata.ResourceMetrics
	if err := reader.Collect(t.Context(), &rm); err != nil {
		t.Fatalf("collect: %v", err)
	}
	got := map[string]bool{}
	for _, sm := range rm.ScopeMetrics {
		for _, m := range sm.Metrics {
			got[m.Name] = true
		}
	}
	if !got[metricMutations] || got[metricDelay] {
		t.Fatalf("recorded %v, want %s and not %s", got, metricMutations, metricDelay)
	}
}
