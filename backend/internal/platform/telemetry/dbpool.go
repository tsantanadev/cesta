package telemetry

import (
	"context"
	"errors"
	"fmt"

	"github.com/jackc/pgx/v5/pgxpool"
	"go.opentelemetry.io/otel/attribute"
	"go.opentelemetry.io/otel/metric"
)

// Metric names are fixed by the telemetry spec (#37); dashboards and alerts (#38, #39)
// query them by name.
const (
	metricConnUsage    = "db.client.connections.usage"
	metricConnMax      = "db.client.connections.max"
	metricConnWaitTime = "db.client.connections.acquire_wait_time"
)

// appPoolName is the db.client.connections.pool.name of the backend's one pool.
const appPoolName = "app"

var (
	poolName      = attribute.String("db.client.connections.pool.name", appPoolName)
	connPool      = metric.WithAttributes(poolName)
	connStateUsed = metric.WithAttributes(poolName, attribute.String("state", "used"))
	connStateIdle = metric.WithAttributes(poolName, attribute.String("state", "idle"))
)

// ObserveDBPool exports the state of pool, read from pool.Stat() each time mp collects:
//
//   - db.client.connections.usage: open connections by state (used | idle)
//   - db.client.connections.max: the most connections the pool may open
//   - db.client.connections.acquire_wait_time: total seconds callers waited for a
//     connection because the pool had none free (its rate is the saturation signal)
//
// Every data point carries db.client.connections.pool.name="app".
//
// usage and max follow the OTel DB-client semantic conventions. acquire_wait_time is
// not a semconv metric: semconv's db.client.connections.wait_time is a histogram of
// individual waits, which pgx does not expose, so this is a cumulative (monotonic)
// counter of pgx's EmptyAcquireWaitTime instead; query its rate, not its value.
//
// Pass otel.GetMeterProvider(): when export is off it is a no-op and the pool is never read.
func ObserveDBPool(mp metric.MeterProvider, pool *pgxpool.Pool) error {
	m := mp.Meter("github.com/tsantanadev/cesta/backend/internal/platform/telemetry")
	usage, errUsage := m.Int64ObservableUpDownCounter(metricConnUsage,
		metric.WithUnit("{connection}"),
		metric.WithDescription("Connections in the pool, by state."))
	maxConns, errMax := m.Int64ObservableUpDownCounter(metricConnMax,
		metric.WithUnit("{connection}"),
		metric.WithDescription("The most connections the pool may open."))
	wait, errWait := m.Float64ObservableCounter(metricConnWaitTime,
		metric.WithUnit("s"),
		metric.WithDescription("Total time spent waiting for a connection because the pool had none free."))
	if err := errors.Join(errUsage, errMax, errWait); err != nil {
		return fmt.Errorf("telemetry: db pool instruments: %w", err)
	}

	_, err := m.RegisterCallback(func(_ context.Context, o metric.Observer) error {
		s := pool.Stat()
		o.ObserveInt64(usage, int64(s.AcquiredConns()), connStateUsed)
		o.ObserveInt64(usage, int64(s.IdleConns()), connStateIdle)
		o.ObserveInt64(maxConns, int64(s.MaxConns()), connPool)
		o.ObserveFloat64(wait, s.EmptyAcquireWaitTime().Seconds(), connPool)
		return nil
	}, usage, maxConns, wait)
	if err != nil {
		return fmt.Errorf("telemetry: db pool callback: %w", err)
	}
	return nil
}
