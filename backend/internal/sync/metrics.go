package sync

import (
	"context"
	"errors"
	"time"

	"go.opentelemetry.io/otel"
	"go.opentelemetry.io/otel/attribute"
	"go.opentelemetry.io/otel/metric"
)

// Metric names. Dashboards and alerts (#39) query them by name.
const (
	metricMutations = "cesta.sync.mutations"
	metricBatchSize = "cesta.sync.push.batch_size"
	metricDelay     = "cesta.sync.mutation.delay"
	metricPulled    = "cesta.sync.pull.changes"
)

// delayBuckets span a device that was online (seconds) to one offline for
// weeks: 1s, 5s, 15s, 1m, 5m, 15m, 1h, 3h, 12h, 1d, 3d, 1w, 30d.
var delayBuckets = []float64{1, 5, 15, 60, 300, 900, 3600, 10800, 43200, 86400, 259200, 604800, 2592000}

// Outcomes of a pushed mutation, as cesta.sync.mutations counts them.
const (
	outcomeApplied  = "applied"
	outcomeRejected = "rejected"
	outcomeReplayed = "replayed"
)

// metrics records how sync behaves. Every attribute value comes from a fixed set
// (the telemetry cardinality rule): never an ID.
type metrics struct {
	mutations metric.Int64Counter
	batchSize metric.Int64Histogram
	delay     metric.Float64Histogram
	pulled    metric.Int64Histogram
}

// newMetrics creates the sync instruments with mp. An instrument it cannot
// create is reported to otel.Handle and records nothing; sync works on.
func newMetrics(mp metric.MeterProvider) metrics {
	m := mp.Meter("github.com/tsantanadev/cesta/backend/internal/sync")
	var out metrics
	var errMutations, errBatch, errDelay, errPulled error
	out.mutations, errMutations = m.Int64Counter(metricMutations,
		metric.WithUnit("{mutation}"),
		metric.WithDescription("Pushed mutations, by type and outcome (and reason, for a rejection)."))
	out.batchSize, errBatch = m.Int64Histogram(metricBatchSize,
		metric.WithUnit("{mutation}"),
		metric.WithDescription("Mutations carried by one push."),
		metric.WithExplicitBucketBoundaries(1, 2, 5, 10, 20, 50, MaxBatch))
	out.delay, errDelay = m.Float64Histogram(metricDelay,
		metric.WithUnit("s"),
		metric.WithDescription("How long a mutation waited on its device: server receipt minus client timestamp, at least 0."),
		metric.WithExplicitBucketBoundaries(delayBuckets...))
	out.pulled, errPulled = m.Int64Histogram(metricPulled,
		metric.WithUnit("{change}"),
		metric.WithDescription("Changes (Items, history entries and tombstones) returned by one pull, by has_more."),
		metric.WithExplicitBucketBoundaries(0, 1, 5, 10, 50, 100, 250, DefaultPullLimit, MaxPullLimit))
	if err := errors.Join(errMutations, errBatch, errDelay, errPulled); err != nil {
		otel.Handle(err)
	}
	return out
}

// push records a push of n mutations.
func (m metrics) push(ctx context.Context, n int) {
	m.batchSize.Record(ctx, int64(n))
}

// pull records a pull that returned ch.
func (m metrics) pull(ctx context.Context, ch Changes) {
	n := len(ch.Items) + len(ch.History) + len(ch.Tombstones)
	m.pulled.Record(ctx, int64(n), metric.WithAttributes(attribute.Bool("has_more", ch.HasMore)))
}

// mutation records one pushed mutation m: the first result res, received at
// receivedAt, or a replay. A replay was already counted and timed when first received.
func (m metrics) mutation(ctx context.Context, mu Mutation, res Result, replayed bool, receivedAt time.Time) {
	typ := attribute.String("type", typeAttr(mu.Type))
	switch {
	case replayed:
		m.mutations.Add(ctx, 1, metric.WithAttributes(typ, attribute.String("outcome", outcomeReplayed)))
		return
	case res.Applied:
		m.mutations.Add(ctx, 1, metric.WithAttributes(typ, attribute.String("outcome", outcomeApplied)))
	default:
		m.mutations.Add(ctx, 1, metric.WithAttributes(typ,
			attribute.String("outcome", outcomeRejected), attribute.String("reason", string(res.Reason))))
	}
	if mu.ClientTimestamp.IsZero() {
		return
	}
	// Device clocks can be skewed ahead of the server's.
	delay := max(receivedAt.Sub(mu.ClientTimestamp), 0)
	m.delay.Record(ctx, delay.Seconds(), metric.WithAttributes(typ))
}

// typeAttr is t as a metric attribute: one of the mutation types, or "unknown"
// for anything else a client sent, so the attribute stays a fixed set.
func typeAttr(t MutationType) string {
	switch t {
	case ItemCreate, ItemUpdate, ItemDelete, ItemClear:
		return string(t)
	}
	return "unknown"
}
