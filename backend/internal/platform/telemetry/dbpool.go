package telemetry

import (
	"context"
	"errors"
	"fmt"

	"github.com/jackc/pgx/v5/pgxpool"
	"go.opentelemetry.io/otel/attribute"
	"go.opentelemetry.io/otel/metric"
)

var (
	connStateUsed = metric.WithAttributes(attribute.String("state", "used"))
	connStateIdle = metric.WithAttributes(attribute.String("state", "idle"))
)

// ObserveDBPool exports the state of pool, read from pool.Stat() each time mp collects:
//
//   - db.client.connections.usage: open connections by state (used | idle)
//   - db.client.connections.max: the most connections the pool may open
//   - db.client.connections.acquire_wait_time: total seconds callers waited for a
//     connection because the pool had none free (its rate is the saturation signal)
//
// The first two follow the OTel DB-client semantic conventions. Pass
// otel.GetMeterProvider(): when export is off it is a no-op and the pool is never read.
func ObserveDBPool(mp metric.MeterProvider, pool *pgxpool.Pool) error {
	m := mp.Meter("github.com/tsantanadev/cesta/backend/internal/platform/telemetry")
	usage, errUsage := m.Int64ObservableUpDownCounter("db.client.connections.usage",
		metric.WithUnit("{connection}"),
		metric.WithDescription("Connections in the pool, by state."))
	maxConns, errMax := m.Int64ObservableUpDownCounter("db.client.connections.max",
		metric.WithUnit("{connection}"),
		metric.WithDescription("The most connections the pool may open."))
	wait, errWait := m.Float64ObservableCounter("db.client.connections.acquire_wait_time",
		metric.WithUnit("s"),
		metric.WithDescription("Total time spent waiting for a connection because the pool had none free."))
	if err := errors.Join(errUsage, errMax, errWait); err != nil {
		return fmt.Errorf("telemetry: db pool instruments: %w", err)
	}

	_, err := m.RegisterCallback(func(_ context.Context, o metric.Observer) error {
		s := pool.Stat()
		o.ObserveInt64(usage, int64(s.AcquiredConns()), connStateUsed)
		o.ObserveInt64(usage, int64(s.IdleConns()), connStateIdle)
		o.ObserveInt64(maxConns, int64(s.MaxConns()))
		o.ObserveFloat64(wait, s.EmptyAcquireWaitTime().Seconds())
		return nil
	}, usage, maxConns, wait)
	if err != nil {
		return fmt.Errorf("telemetry: db pool callback: %w", err)
	}
	return nil
}
