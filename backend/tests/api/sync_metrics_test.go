package api_test

import (
	"maps"
	"net/http"
	"slices"
	"sort"
	"strings"
	"testing"

	"go.opentelemetry.io/otel"
	"go.opentelemetry.io/otel/attribute"
	"go.opentelemetry.io/otel/metric/noop"
	sdkmetric "go.opentelemetry.io/otel/sdk/metric"
	"go.opentelemetry.io/otel/sdk/metric/metricdata"

	"github.com/tsantanadev/cesta/backend/internal/testkit"
	"github.com/tsantanadev/cesta/backend/internal/testkit/metrictest"
)

// meteredServer starts a backend whose metrics are read by the returned reader.
func meteredServer(t *testing.T, opts ...testkit.Option) (*testkit.Server, *metrictest.Reader) {
	t.Helper()
	reader := metrictest.NewReader(t)
	return testkit.NewServer(t, append(opts, testkit.WithMeterProvider(reader.Provider))...), reader
}

// syncMetrics collects the cesta.sync.* metrics by name.
func syncMetrics(t *testing.T, reader *metrictest.Reader) map[string]metricdata.Aggregation {
	t.Helper()
	out := reader.Collect(t)
	maps.DeleteFunc(out, func(name string, _ metricdata.Aggregation) bool {
		return !strings.HasPrefix(name, "cesta.sync.")
	})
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
func mutationCounts(t *testing.T, reader *metrictest.Reader) map[string]int64 {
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
	// The add's delay was recorded when it was first received, not on its replays.
	if dp := histogram[float64](t, reader, "cesta.sync.mutation.delay")["type=item_create"]; dp.Count != 1 {
		t.Fatalf("item_create delay count = %d, want 1: replays record no delay", dp.Count)
	}
}

// histogram returns metric name as a histogram of N, keyed by its data points' attributes.
func histogram[N int64 | float64](t *testing.T, reader *metrictest.Reader, name string) map[string]metricdata.HistogramDataPoint[N] {
	t.Helper()
	data, ok := syncMetrics(t, reader)[name]
	if !ok {
		t.Fatalf("%s was not recorded", name)
	}
	h, ok := data.(metricdata.Histogram[N])
	if !ok {
		t.Fatalf("%s = %T, want %T", name, data, h)
	}
	out := map[string]metricdata.HistogramDataPoint[N]{}
	for _, dp := range h.DataPoints {
		out[attrs(dp.Attributes)] = dp
	}
	return out
}

// requireObserved fails t unless dp holds exactly want, in any order.
func requireObserved[N int64 | float64](t *testing.T, name string, dp metricdata.HistogramDataPoint[N], want ...N) {
	t.Helper()
	var sum N
	for _, v := range want {
		sum += v
	}
	if dp.Count != uint64(len(want)) || dp.Sum != sum {
		t.Fatalf("%s: count %d sum %v, want %v", name, dp.Count, dp.Sum, want)
	}
}

func TestEachPushRecordsHowManyMutationsItCarried(t *testing.T) {
	srv, reader := meteredServer(t)
	ana := srv.As(testkit.Ana)
	createList(t, ana, groceriesID, "Groceries")

	pushOK(t, ana, createItem(groceriesID, milkID, `{"name": "Milk"}`), createItem(groceriesID, breadID, `{"name": "Bread"}`))
	pushOK(t, ana, deleteItem(milkID))

	sizes := histogram[int64](t, reader, "cesta.sync.push.batch_size")
	if len(sizes) != 1 {
		t.Fatalf("cesta.sync.push.batch_size points = %v, want one, without attributes", sizes)
	}
	requireObserved(t, "cesta.sync.push.batch_size", sizes[""], 2, 1)
}

func TestEachMutationRecordsHowLongItWaitedOnTheDevice(t *testing.T) {
	srv, reader := meteredServer(t)
	ana := srv.As(testkit.Ana)
	createList(t, ana, groceriesID, "Groceries")
	// The server receives everything at 09:00.
	offline := createItem(groceriesID, milkID, `{"name": "Milk"}`)
	offline.id, offline.at = "0190a3b4-7c5d-7e6f-8a9b-00000000a003", "2026-03-01T09:00:00Z"
	skewed := updateItem(milkID, `{"name": "Oat milk"}`)
	skewed.at = "2026-03-02T09:30:00Z" // a device clock running ahead
	missing := deleteItem(breadID)
	missing.at = "2026-03-02T08:59:30Z"

	results := push(t, ana, offline, skewed, missing)
	push(t, ana, offline) // a replay waited no further

	requireRejected(t, results[2], "item_not_found")
	delay := histogram[float64](t, reader, "cesta.sync.mutation.delay")
	if len(delay) != 3 {
		t.Fatalf("cesta.sync.mutation.delay points = %v, want one per type", delay)
	}
	requireObserved(t, "item_create delay", delay["type=item_create"], 24*60*60)
	requireObserved(t, "item_update delay (clamped)", delay["type=item_update"], 0)
	requireObserved(t, "item_delete delay", delay["type=item_delete"], 30)
}

func TestEachPullRecordsHowManyChangesItReturnedAndWhetherMoreRemain(t *testing.T) {
	srv, reader := meteredServer(t)
	ana := srv.As(testkit.Ana)
	createList(t, ana, groceriesID, "Groceries")
	pushOK(t, ana,
		createItem(groceriesID, milkID, `{"name": "Milk"}`),
		createItem(groceriesID, breadID, `{"name": "Bread", "checked": true}`))
	pushOK(t, ana, clearItem(breadID)) // a tombstone and an Item history entry

	first := pullPage(t, ana, "", 2)
	rest := pullPage(t, ana, first.Cursor, 2)
	pullPage(t, ana, rest.Cursor, 2)

	if !first.HasMore || rest.HasMore {
		t.Fatalf("hasMore = %v then %v, want true then false", first.HasMore, rest.HasMore)
	}
	changes := histogram[int64](t, reader, "cesta.sync.pull.changes")
	if len(changes) != 2 {
		t.Fatalf("cesta.sync.pull.changes points = %v, want has_more true and false", changes)
	}
	requireObserved(t, "pulls with more", changes["has_more=true"], 2)
	requireObserved(t, "pulls without more", changes["has_more=false"], 1, 0)
}

// allowedSyncAttributes are every attribute a sync metric may carry, with every
// value it may take (the cardinality rule): never an ID or personal data. It is
// written out rather than derived from package sync's constants, so a new value
// is a deliberate change here and not one the test accepts by construction.
var allowedSyncAttributes = map[string][]string{
	"type":    {"item_create", "item_update", "item_delete", "item_clear", "unknown"},
	"outcome": {"applied", "rejected", "replayed"},
	"reason": {
		"invalid_request", "invalid_item", "item_not_found", "item_deleted", "item_not_checked",
		"list_not_found", "list_deleted", "not_a_member", "limit_exceeded",
	},
	"has_more": {"true", "false"},
}

func TestSyncMetricsCarryOnlyAttributesFromFixedSets(t *testing.T) {
	srv, reader := meteredServer(t)
	ana := srv.As(testkit.Ana)
	createList(t, ana, groceriesID, "Groceries")
	add := createItem(groceriesID, milkID, `{"name": "Milk", "note": "ana@example.com"}`)
	add.id = "0190a3b4-7c5d-7e6f-8a9b-00000000a004"
	push(t, ana, add, updateItem(breadID, `{"name": "Rye"}`))
	push(t, ana, add)
	pullPage(t, ana, "", 1)

	metrics := syncMetrics(t, reader)
	for name, data := range metrics {
		for _, set := range attributeSets(data) {
			for _, kv := range set.ToSlice() {
				if !slices.Contains(allowedSyncAttributes[string(kv.Key)], kv.Value.String()) {
					t.Errorf("%s carries %s=%q, outside the fixed sets", name, kv.Key, kv.Value.String())
				}
			}
		}
	}
	if len(metrics) != 4 {
		t.Fatalf("saw sync metrics %v, want all 4", slices.Sorted(maps.Keys(metrics)))
	}
}

// attributeSets returns the attributes of every data point in data.
func attributeSets(data metricdata.Aggregation) []attribute.Set {
	var out []attribute.Set
	switch d := data.(type) {
	case metricdata.Sum[int64]:
		for _, dp := range d.DataPoints {
			out = append(out, dp.Attributes)
		}
	case metricdata.Histogram[int64]:
		for _, dp := range d.DataPoints {
			out = append(out, dp.Attributes)
		}
	case metricdata.Histogram[float64]:
		for _, dp := range d.DataPoints {
			out = append(out, dp.Attributes)
		}
	}
	return out
}

func TestSyncMetricsRecordWithTheGlobalMeterProviderByDefault(t *testing.T) {
	// Export on installs an SDK meter provider globally (telemetry.Setup) before
	// the backend starts; this stands in for it.
	reader := metrictest.NewReader(t)
	otel.SetMeterProvider(reader.Provider)
	t.Cleanup(func() { otel.SetMeterProvider(noop.NewMeterProvider()) })
	srv := testkit.NewServer(t)
	ana := srv.As(testkit.Ana)
	createList(t, ana, groceriesID, "Groceries")

	pushOK(t, ana, createItem(groceriesID, milkID, `{"name": "Milk"}`))

	requireCounts(t, mutationCounts(t, reader), map[string]int64{"outcome=applied,type=item_create": 1})
}

func TestSyncMetricsAreANoOpWhenExportIsOff(t *testing.T) {
	// With export off no SDK meter provider is installed, so the default one,
	// otel.GetMeterProvider(), is a no-op: sync records into it and works as before.
	if mp, ok := otel.GetMeterProvider().(*sdkmetric.MeterProvider); ok {
		t.Fatalf("an SDK meter provider %v is installed", mp)
	}
	srv := testkit.NewServer(t)
	ana := srv.As(testkit.Ana)
	createList(t, ana, groceriesID, "Groceries")

	pushOK(t, ana, createItem(groceriesID, milkID, `{"name": "Milk"}`))

	if p := pullAll(t, ana, ""); len(p.Items) != 1 {
		t.Fatalf("pulled Items = %+v, want Milk", p.Items)
	}
}
