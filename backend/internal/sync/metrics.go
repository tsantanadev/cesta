package sync

import (
	"context"

	"go.opentelemetry.io/otel"
	"go.opentelemetry.io/otel/attribute"
	"go.opentelemetry.io/otel/metric"
)

// Metric names. Dashboards and alerts (#39) query them by name.
const (
	metricMutations = "cesta.sync.mutations"
)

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
}

func newMetrics(mp metric.MeterProvider) metrics {
	m := mp.Meter("github.com/tsantanadev/cesta/backend/internal/sync")
	var out metrics
	var err error
	out.mutations, err = m.Int64Counter(metricMutations,
		metric.WithUnit("{mutation}"),
		metric.WithDescription("Pushed mutations, by type and outcome (and reason, for a rejection)."))
	if err != nil {
		otel.Handle(err)
	}
	return out
}

// mutation counts one pushed mutation of type t: a first result res, or a replay.
func (m metrics) mutation(ctx context.Context, t MutationType, res Result, replayed bool) {
	attrs := []attribute.KeyValue{attribute.String("type", typeAttr(t))}
	switch {
	case replayed:
		attrs = append(attrs, attribute.String("outcome", outcomeReplayed))
	case res.Applied:
		attrs = append(attrs, attribute.String("outcome", outcomeApplied))
	default:
		attrs = append(attrs, attribute.String("outcome", outcomeRejected), attribute.String("reason", string(res.Reason)))
	}
	m.mutations.Add(ctx, 1, metric.WithAttributes(attrs...))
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
