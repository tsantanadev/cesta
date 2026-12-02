// Package telemetry configures OpenTelemetry traces and metrics.
//
// Export is off by default (no-op providers), so local runs and tests need no collector.
// Setting OTEL_EXPORTER_OTLP_ENDPOINT (e.g. Grafana Cloud's OTLP gateway) turns on
// OTLP/HTTP export of both traces and metrics, with personal span attributes dropped
// (RedactingExporter). The exporters read the standard OTEL_* variables themselves
// (OTEL_EXPORTER_OTLP_HEADERS, OTEL_SERVICE_NAME, ...).
//
// # Cardinality rule
//
// Metric attributes take only values from a fixed, known set: routes, enum values (such
// as mutation types or rejection reasons) and outcomes. They never carry a User, List,
// Item or mutation ID, or an email: each distinct value is a new time series, and those
// would be both unbounded and personal data. Questions about a single entity go to
// traces, which already drop personal attributes (RedactingExporter).
package telemetry

import (
	"context"
	"errors"
	"fmt"
	"os"

	"github.com/google/uuid"
	"go.opentelemetry.io/contrib/detectors/gcp"
	"go.opentelemetry.io/otel"
	"go.opentelemetry.io/otel/exporters/otlp/otlpmetric/otlpmetrichttp"
	"go.opentelemetry.io/otel/exporters/otlp/otlptrace/otlptracehttp"
	"go.opentelemetry.io/otel/propagation"
	sdkmetric "go.opentelemetry.io/otel/sdk/metric"
	"go.opentelemetry.io/otel/sdk/resource"
	sdktrace "go.opentelemetry.io/otel/sdk/trace"
	semconv "go.opentelemetry.io/otel/semconv/v1.43.0"
)

// Shutdown flushes and stops telemetry export.
type Shutdown func(context.Context) error

// Enabled reports whether OTLP export is configured in the environment.
func Enabled() bool {
	return os.Getenv("OTEL_EXPORTER_OTLP_ENDPOINT") != "" ||
		os.Getenv("OTEL_EXPORTER_OTLP_TRACES_ENDPOINT") != "" ||
		os.Getenv("OTEL_EXPORTER_OTLP_METRICS_ENDPOINT") != ""
}

// Setup installs the global propagator and, when Enabled, OTLP trace and metric providers.
// Only W3C Trace Context is installed — W3C Baggage is intentionally omitted so untrusted
// internet/mobile clients cannot inject arbitrary baggage entries into request context.
func Setup(ctx context.Context, serviceName, version string) (Shutdown, error) {
	otel.SetTextMapPropagator(propagation.TraceContext{})
	if !Enabled() {
		return func(context.Context) error { return nil }, nil
	}

	res, err := NewResource(ctx, serviceName, version)
	if err != nil {
		return nil, err
	}

	traceExp, err := otlptracehttp.New(ctx)
	if err != nil {
		return nil, fmt.Errorf("telemetry: trace exporter: %w", err)
	}
	tp := sdktrace.NewTracerProvider(sdktrace.WithBatcher(RedactingExporter(traceExp)), sdktrace.WithResource(res))

	metricExp, err := otlpmetrichttp.New(ctx)
	if err != nil {
		return nil, errors.Join(fmt.Errorf("telemetry: metric exporter: %w", err), tp.Shutdown(ctx))
	}
	mp := sdkmetric.NewMeterProvider(
		sdkmetric.WithReader(sdkmetric.NewPeriodicReader(metricExp)),
		sdkmetric.WithResource(res),
	)

	otel.SetTracerProvider(tp)
	otel.SetMeterProvider(mp)
	return func(ctx context.Context) error {
		return errors.Join(tp.Shutdown(ctx), mp.Shutdown(ctx))
	}, nil
}

// processInstanceID is this process's service.instance.id when the platform gives none
// (anywhere but Cloud Run), so instances' cumulative counters stay separate series.
var processInstanceID = uuid.NewString()

// NewResource describes this process to the telemetry backend. In order, later sources
// overriding earlier ones:
//
//   - the platform, from the GCP resource detector: on Cloud Run cloud.provider,
//     cloud.platform, cloud.account.id, cloud.region, faas.name (the service), faas.version
//     (the revision) and faas.instance (the instance); off GCP, nothing
//   - service.name and service.version
//   - OTEL_SERVICE_NAME and OTEL_RESOURCE_ATTRIBUTES
//
// service.instance.id, unless the environment sets it, is the Cloud Run instance ID
// (faas.instance), so telemetry joins up with Cloud Run's own logs and metrics, and a
// per-process UUID elsewhere.
func NewResource(ctx context.Context, serviceName, version string) (*resource.Resource, error) {
	return newResource(ctx, serviceName, version, gcp.NewDetector())
}

func newResource(ctx context.Context, serviceName, version string, platform resource.Detector) (*resource.Resource, error) {
	res, err := resource.New(ctx,
		resource.WithTelemetrySDK(),
		resource.WithDetectors(platform),
		resource.WithAttributes(semconv.ServiceName(serviceName), semconv.ServiceVersion(version)),
		resource.WithFromEnv(),
	)
	switch {
	case errors.Is(err, resource.ErrPartialResource):
		// Some platform attributes could not be read (e.g. a metadata server hiccup):
		// export with the rest rather than fail startup.
		otel.Handle(err)
	case err != nil:
		return nil, fmt.Errorf("telemetry: resource: %w", err)
	}

	if _, ok := res.Set().Value(semconv.ServiceInstanceIDKey); ok {
		return res, nil
	}
	id := processInstanceID
	if v, ok := res.Set().Value(semconv.FaaSInstanceKey); ok && v.AsString() != "" {
		id = v.AsString()
	}
	res, err = resource.Merge(res, resource.NewSchemaless(semconv.ServiceInstanceID(id)))
	if err != nil {
		return nil, fmt.Errorf("telemetry: resource: %w", err)
	}
	return res, nil
}
