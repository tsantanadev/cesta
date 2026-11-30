package api_test

import (
	"context"
	"net/http"
	"sort"
	"strings"
	"testing"

	"go.opentelemetry.io/otel/attribute"
	sdkmetric "go.opentelemetry.io/otel/sdk/metric"
	"go.opentelemetry.io/otel/sdk/metric/metricdata"

	"github.com/tsantanadev/cesta/backend/internal/testkit"
)

// meteredServer starts a backend whose sync metrics are read by the returned reader.
func meteredServer(t *testing.T, opts ...testkit.Option) (*testkit.Server, *sdkmetric.ManualReader) {
	t.Helper()
	reader := sdkmetric.NewManualReader()
	mp := sdkmetric.NewMeterProvider(sdkmetric.WithReader(reader))
	// t.Context() is already canceled when cleanups run.
	t.Cleanup(func() { _ = mp.Shutdown(context.WithoutCancel(t.Context())) })
	return testkit.NewServer(t, append(opts, testkit.WithMeterProvider(mp))...), reader
}

// syncMetrics collects the cesta.sync.* metrics by name.
func syncMetrics(t *testing.T, reader *sdkmetric.ManualReader) map[string]metricdata.Aggregation {
	t.Helper()
	var rm metricdata.ResourceMetrics
	if err := reader.Collect(t.Context(), &rm); err != nil {
		t.Fatalf("collect: %v", err)
	}
	out := map[string]metricdata.Aggregation{}
	for _, sm := range rm.ScopeMetrics {
		for _, m := range sm.Metrics {
			if strings.HasPrefix(m.Name, "cesta.sync.") {
				out[m.Name] = m.Data
			}
		}
	}
	return out
}

// attrs formats a data point's attributes as "k=v,k=v" in key order.
func attrs(set attribute.Set) string {
	parts := make([]string, 0, set.Len())
	for _, kv := range set.ToSlice() {
		parts = append(parts, string(kv.Key)+"="+kv.Value.String())
	}
	sort.Strings(parts)
	return strings.Join(parts, ",")
}

// mutationCounts returns cesta.sync.mutations keyed by its attributes.
func mutationCounts(t *testing.T, reader *sdkmetric.ManualReader) map[string]int64 {
	t.Helper()
	out := map[string]int64{}
	data, ok := syncMetrics(t, reader)["cesta.sync.mutations"]
	if !ok {
		return out
	}
	s, ok := data.(metricdata.Sum[int64])
	if !ok || !s.IsMonotonic {
		t.Fatalf("cesta.sync.mutations = %T (monotonic %v), want a monotonic int64 counter", data, s.IsMonotonic)
	}
	for _, dp := range s.DataPoints {
		out[attrs(dp.Attributes)] = dp.Value
	}
	return out
}

func requireCounts(t *testing.T, got, want map[string]int64) {
	t.Helper()
	if len(got) != len(want) {
		t.Fatalf("cesta.sync.mutations = %v, want %v", got, want)
	}
	for k, v := range want {
		if got[k] != v {
			t.Fatalf("cesta.sync.mutations = %v, want %v", got, want)
		}
	}
}

func TestAppliedMutationsAreCountedByType(t *testing.T) {
	srv, reader := meteredServer(t)
	ana := srv.As(testkit.Ana)
	createList(t, ana, groceriesID, "Groceries")

	pushOK(t, ana,
		createItem(groceriesID, milkID, `{"name": "Milk"}`),
		createItem(groceriesID, breadID, `{"name": "Bread"}`),
		updateItem(milkID, `{"checked": true}`),
		deleteItem(breadID),
		clearItem(milkID))

	requireCounts(t, mutationCounts(t, reader), map[string]int64{
		"outcome=applied,type=item_create": 2,
		"outcome=applied,type=item_update": 1,
		"outcome=applied,type=item_delete": 1,
		"outcome=applied,type=item_clear":  1,
	})
}

// rejectedCounts keeps only the rejected mutations of counts.
func rejectedCounts(counts map[string]int64) map[string]int64 {
	out := map[string]int64{}
	for k, v := range counts {
		if strings.Contains(k, "outcome=rejected") {
			out[k] = v
		}
	}
	return out
}

func TestEachRejectionIsCountedWithItsReason(t *testing.T) {
	cases := []struct {
		reason string
		typ    string
		opts   []testkit.Option
		// reject sets up the Groceries List and pushes one mutation that is rejected.
		reject func(t *testing.T, srv *testkit.Server, ana *testkit.Client) []mutationResult
	}{
		{"invalid_request", "item_create", nil, func(t *testing.T, _ *testkit.Server, ana *testkit.Client) []mutationResult {
			return push(t, ana, mutation{typ: "item_create", entity: milkID, fields: `{"name": "Milk"}`})
		}},
		{"invalid_item", "item_create", nil, func(t *testing.T, _ *testkit.Server, ana *testkit.Client) []mutationResult {
			return push(t, ana, createItem(groceriesID, milkID, `{"name": "  "}`))
		}},
		{"item_not_found", "item_update", nil, func(t *testing.T, _ *testkit.Server, ana *testkit.Client) []mutationResult {
			return push(t, ana, updateItem(milkID, `{"name": "Oat milk"}`))
		}},
		{"item_deleted", "item_update", nil, func(t *testing.T, _ *testkit.Server, ana *testkit.Client) []mutationResult {
			pushOK(t, ana, createItem(groceriesID, milkID, `{"name": "Milk"}`), deleteItem(milkID))
			return push(t, ana, updateItem(milkID, `{"name": "Oat milk"}`))
		}},
		{"item_not_checked", "item_clear", nil, func(t *testing.T, _ *testkit.Server, ana *testkit.Client) []mutationResult {
			pushOK(t, ana, createItem(groceriesID, milkID, `{"name": "Milk"}`))
			return push(t, ana, clearItem(milkID))
		}},
		{"list_not_found", "item_create", nil, func(t *testing.T, _ *testkit.Server, ana *testkit.Client) []mutationResult {
			return push(t, ana, createItem(otherListID, milkID, `{"name": "Milk"}`))
		}},
		{"list_deleted", "item_delete", nil, func(t *testing.T, _ *testkit.Server, ana *testkit.Client) []mutationResult {
			pushOK(t, ana, createItem(groceriesID, milkID, `{"name": "Milk"}`))
			ana.Delete(t, "/api/lists/"+groceriesID).RequireStatus(t, http.StatusOK)
			return push(t, ana, deleteItem(milkID))
		}},
		{"not_a_member", "item_create", nil, func(t *testing.T, srv *testkit.Server, ana *testkit.Client) []mutationResult {
			bruno := srv.As(testkit.Bruno)
			join(t, bruno, makeShareLink(t, ana, groceriesID)).RequireStatus(t, http.StatusOK)
			bruno.Post(t, "/api/lists/"+groceriesID+"/leave", "").RequireStatus(t, http.StatusNoContent)
			return push(t, bruno, createItem(groceriesID, milkID, `{"name": "Milk"}`))
		}},
		{"limit_exceeded", "item_create", []testkit.Option{testkit.WithMaxItemsPerList(1)},
			func(t *testing.T, _ *testkit.Server, ana *testkit.Client) []mutationResult {
				pushOK(t, ana, createItem(groceriesID, milkID, `{"name": "Milk"}`))
				return push(t, ana, createItem(groceriesID, breadID, `{"name": "Bread"}`))
			}},
	}
	for _, tc := range cases {
		t.Run(tc.reason, func(t *testing.T) {
			srv, reader := meteredServer(t, tc.opts...)
			ana := srv.As(testkit.Ana)
			createList(t, ana, groceriesID, "Groceries")

			res := tc.reject(t, srv, ana)

			requireRejected(t, res[0], tc.reason)
			requireCounts(t, rejectedCounts(mutationCounts(t, reader)), map[string]int64{
				"outcome=rejected,reason=" + tc.reason + ",type=" + tc.typ: 1,
			})
		})
	}
}

func TestARetriedMutationIsCountedOnlyAsReplayed(t *testing.T) {
	srv, reader := meteredServer(t)
	ana := srv.As(testkit.Ana)
	createList(t, ana, groceriesID, "Groceries")
	add := createItem(groceriesID, milkID, `{"name": "Milk"}`)
	add.id = "0190a3b4-7c5d-7e6f-8a9b-00000000a001"
	edit := updateItem(breadID, `{"name": "Rye"}`)
	edit.id = "0190a3b4-7c5d-7e6f-8a9b-00000000a002"
	push(t, ana, add, edit)

	push(t, ana, add, edit)
	push(t, ana, add)

	requireCounts(t, mutationCounts(t, reader), map[string]int64{
		"outcome=applied,type=item_create":                        1,
		"outcome=rejected,reason=item_not_found,type=item_update": 1,
		"outcome=replayed,type=item_create":                       2,
		"outcome=replayed,type=item_update":                       1,
	})
}
