package sync

import (
	"context"
	"errors"
	"fmt"
	"time"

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

// Attributes of the sync metrics. Every value comes from a fixed set (the
// telemetry cardinality rule): never an ID.
var (
	typeKey    = attribute.Key("type")
	outcomeKey = attribute.Key("outcome")
	reasonKey  = attribute.Key("reason")
	hasMoreKey = attribute.Key("has_more")

	// Outcomes of a pushed mutation, as cesta.sync.mutations counts them.
	outcomeApplied  = outcomeKey.String("applied")
	outcomeRejected = outcomeKey.String("rejected")
	outcomeReplayed = outcomeKey.String("replayed")
)

// metrics records how sync behaves.
type metrics struct {
	mutations   metric.Int64Counter
	batchSize   metric.Int64Histogram
	delay       metric.Float64Histogram
	pullChanges metric.Int64Histogram
}

// newMetrics creates the sync instruments with mp.
func newMetrics(mp metric.MeterProvider) (metrics, error) {
	m := mp.Meter("github.com/tsantanadev/cesta/backend/internal/sync")
	var out metrics
	var errMutations, errBatch, errDelay, errPulled error
	out.mutations, errMutations = m.Int64Counter(metricMutations,
		metric.WithUnit("{mutation}"),
		metric.WithDescription("Pushed mutations, by type and outcome (and reason, for a rejection)."))
	out.batchSize, errBatch = m.Int64Histogram(metricBatchSize,
		metric.WithUnit("{mutation}"),
		metric.WithDescription("Mutations carried by one successful push."),
		metric.WithExplicitBucketBoundaries(1, 2, 5, 10, 20, 50, MaxBatch))
	out.delay, errDelay = m.Float64Histogram(metricDelay,
		metric.WithUnit("s"),
		metric.WithDescription("How long a mutation waited on its device: server receipt minus client timestamp, at least 0."),
		metric.WithExplicitBucketBoundaries(delayBuckets...))
	out.pullChanges, errPulled = m.Int64Histogram(metricPulled,
		metric.WithUnit("{change}"),
		metric.WithDescription("Changes (Items, Item history and tombstones) returned by one pull, by has_more."),
		metric.WithExplicitBucketBoundaries(0, 1, 5, 10, 50, 100, 250, DefaultPullLimit, MaxPullLimit))
	if err := errors.Join(errMutations, errBatch, errDelay, errPulled); err != nil {
		return metrics{}, fmt.Errorf("sync: metric instruments: %w", err)
	}
	return out, nil
}

// pushed records a successful push of n mutations.
func (m metrics) pushed(ctx context.Context, n int) {
	m.batchSize.Record(ctx, int64(n))
}

// pulled records a pull that returned ch.
func (m metrics) pulled(ctx context.Context, ch Changes) {
	n := len(ch.Items) + len(ch.History) + len(ch.Tombstones)
	m.pullChanges.Record(ctx, int64(n), metric.WithAttributes(hasMoreKey.Bool(ch.HasMore)))
}

// received records mutation mu, received at receivedAt for the first time,
// with its result res: its outcome and how long it waited on its device.
func (m metrics) received(ctx context.Context, mu Mutation, res Result, receivedAt time.Time) {
	typ := typeAttr(mu.Type)
	if res.Applied {
		m.mutations.Add(ctx, 1, metric.WithAttributes(typ, outcomeApplied))
	} else {
		m.mutations.Add(ctx, 1, metric.WithAttributes(typ, outcomeRejected, reasonKey.String(string(res.Reason))))
	}
	if mu.ClientTimestamp.IsZero() {
		return
	}
	// Device clocks can be skewed ahead of the server's.
	delay := max(receivedAt.Sub(mu.ClientTimestamp), 0)
	m.delay.Record(ctx, delay.Seconds(), metric.WithAttributes(typ))
}

// replayed records a retry of mutation mu. Its outcome and delay were recorded
// when it was first received.
func (m metrics) replayed(ctx context.Context, mu Mutation) {
	m.mutations.Add(ctx, 1, metric.WithAttributes(typeAttr(mu.Type), outcomeReplayed))
}

// typeAttr is t as a metric attribute: a type the Service knows, or "unknown"
// for anything else a client sent, so the attribute stays a fixed set.
func typeAttr(t MutationType) attribute.KeyValue {
	if t.known() {
		return typeKey.String(string(t))
	}
	return typeKey.String("unknown")
}
