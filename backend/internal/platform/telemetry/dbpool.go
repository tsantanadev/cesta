package telemetry

import (
	"context"
	"errors"
	"fmt"

	"github.com/jackc/pgx/v5/pgxpool"
	"go.opentelemetry.io/otel/attribute"
	"go.opentelemetry.io/otel/metric"
)

// Metric and attribute names follow the current OTel DB-client semantic conventions
// (db.client.connection.*, which replaced the deprecated db.client.connections.*).
// Dashboards and alerts (#38, #39) query them by name.
const (
	metricConnUsage    = "db.client.connection.count"
	metricConnMax      = "db.client.connection.max"
	metricConnWaitTime = "db.client.connection.acquire_wait_time"
)

// appPoolName is the db.client.connection.pool.name of the backend's one pool.
const appPoolName = "app"

var (
	poolName      = attribute.String("db.client.connection.pool.name", appPoolName)
	connPool      = metric.WithAttributes(poolName)
	connStateUsed = metric.WithAttributes(poolName, attribute.String("db.client.connection.state", "used"))
	connStateIdle = metric.WithAttributes(poolName, attribute.String("db.client.connection.state", "idle"))
)

// ObserveDBPool exports the state of pool, read from pool.Stat() each time mp collects:
//
//   - db.client.connection.count: open connections by db.client.connection.state (used | idle);
//     a connection still being opened counts as used, since an acquire is already waiting on it
//   - db.client.connection.max: the most connections the pool may open
//   - db.client.connection.acquire_wait_time: total seconds acquires spent with no idle
//     connection to take, whether blocked until one was released or opening a new one
//
// Every data point carries db.client.connection.pool.name="app".
//
// count and max follow the OTel DB-client semantic conventions. acquire_wait_time is
// not a semconv metric: semconv's db.client.connection.wait_time is a histogram of
// individual waits, which pgx does not expose, so this is a cumulative (monotonic)
// counter of pgx's EmptyAcquireWaitTime instead; query its rate, not its value.
// pgx does not separate blocking from dialing, so the rate also rises on cold starts and
// connection churn: read it as saturation only while count (used) is at max.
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
		metric.WithDescription("Total time acquires spent with no idle connection, blocked or opening a new one."))
	if err := errors.Join(errUsage, errMax, errWait); err != nil {
		return fmt.Errorf("telemetry: db pool instruments: %w", err)
	}

	_, err := m.RegisterCallback(func(_ context.Context, o metric.Observer) error {
		s := pool.Stat()
		o.ObserveInt64(usage, int64(s.AcquiredConns()+s.ConstructingConns()), connStateUsed)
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
