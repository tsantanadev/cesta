package telemetry

import (
	"context"

	"go.opentelemetry.io/otel/sdk/resource"
)

// NewResourceOn is NewResource with platform in place of the GCP detector, so tests
// can play Cloud Run without a metadata server.
func NewResourceOn(ctx context.Context, serviceName, version string, platform resource.Detector) (*resource.Resource, error) {
	return newResource(ctx, serviceName, version, platform)
}

// Metric names and the pool name, shared with the external tests.
const (
	MetricConnUsage    = metricConnUsage
	MetricConnMax      = metricConnMax
	MetricConnWaitTime = metricConnWaitTime
	AppPoolName        = appPoolName
)
