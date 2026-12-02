package telemetry_test

import (
	"context"
	"testing"

	"github.com/google/uuid"
	"go.opentelemetry.io/otel/attribute"
	"go.opentelemetry.io/otel/sdk/resource"

	"github.com/tsantanadev/cesta/backend/internal/platform/telemetry"
)

// platform is a fake resource detector standing in for the GCP detector.
type platform struct {
	attrs []attribute.KeyValue
	err   error
}

func (p platform) Detect(context.Context) (*resource.Resource, error) {
	if p.attrs == nil {
		return nil, p.err
	}
	return resource.NewSchemaless(p.attrs...), p.err
}

// offGCP is what the GCP detector finds when not running on Google Cloud: nothing.
var offGCP = platform{}

// cloudRun is what the GCP detector finds on a Cloud Run instance.
var cloudRun = platform{attrs: []attribute.KeyValue{
	attribute.String("cloud.provider", "gcp"),
	attribute.String("cloud.platform", "gcp_cloud_run"),
	attribute.String("faas.name", "cesta-backend"),
	attribute.String("faas.version", "cesta-backend-00042-xyz"),
	attribute.String("faas.instance", "0069c7a988f4f0c8"),
}}

// cleanResourceEnv clears OTEL_SERVICE_NAME and OTEL_RESOURCE_ATTRIBUTES for t, so
// values set in the developer's or CI's environment can't override what is detected.
func cleanResourceEnv(t *testing.T) {
	t.Helper()
	t.Setenv("OTEL_SERVICE_NAME", "")
	t.Setenv("OTEL_RESOURCE_ATTRIBUTES", "")
}

func resourceAttrs(t *testing.T, on platform) map[string]string {
	t.Helper()
	res, err := telemetry.NewResourceOn(t.Context(), "cesta-backend", "abc123", on)
	if err != nil {
		t.Fatalf("NewResource: %v", err)
	}
	attrs := map[string]string{}
	for _, kv := range res.Attributes() {
		attrs[string(kv.Key)] = kv.Value.String()
	}
	return attrs
}

func TestResourceNamesTheServiceAndVersion(t *testing.T) {
	cleanResourceEnv(t)
	t.Setenv("OTEL_RESOURCE_ATTRIBUTES", "deployment.environment.name=dev")

	attrs := resourceAttrs(t, offGCP)

	if attrs["service.name"] != "cesta-backend" {
		t.Errorf("service.name = %q, want cesta-backend", attrs["service.name"])
	}
	if attrs["service.version"] != "abc123" {
		t.Errorf("service.version = %q, want abc123", attrs["service.version"])
	}
	if attrs["deployment.environment.name"] != "dev" {
		t.Errorf("deployment.environment.name = %q, want dev (from OTEL_RESOURCE_ATTRIBUTES)", attrs["deployment.environment.name"])
	}
}

func TestResourceLetsTheEnvironmentOverrideTheServiceName(t *testing.T) {
	cleanResourceEnv(t)
	t.Setenv("OTEL_SERVICE_NAME", "cesta-backend-canary")

	attrs := resourceAttrs(t, cloudRun)

	if attrs["service.name"] != "cesta-backend-canary" {
		t.Errorf("service.name = %q, want cesta-backend-canary (OTEL_SERVICE_NAME wins)", attrs["service.name"])
	}
}

func TestResourceOffGCPIdentifiesThisProcessWithAStableUUID(t *testing.T) {
	cleanResourceEnv(t)

	first, second := resourceAttrs(t, offGCP)["service.instance.id"], resourceAttrs(t, offGCP)["service.instance.id"]

	if _, err := uuid.Parse(first); err != nil {
		t.Fatalf("service.instance.id = %q, want a UUID: %v", first, err)
	}
	if first != second {
		t.Errorf("service.instance.id changed within one process: %q then %q", first, second)
	}
}

func TestResourceOnCloudRunDescribesTheServiceRevisionAndInstance(t *testing.T) {
	cleanResourceEnv(t)

	attrs := resourceAttrs(t, cloudRun)

	for key, want := range map[string]string{
		"cloud.platform":      "gcp_cloud_run",
		"faas.name":           "cesta-backend",
		"faas.version":        "cesta-backend-00042-xyz",
		"faas.instance":       "0069c7a988f4f0c8",
		"service.instance.id": "0069c7a988f4f0c8", // Cloud Run's own instance ID, not a UUID
		"service.name":        "cesta-backend",
	} {
		if attrs[key] != want {
			t.Errorf("%s = %q, want %q", key, attrs[key], want)
		}
	}
}

func TestResourceKeepsWhatThePlatformFoundWhenSomeOfItFailed(t *testing.T) {
	cleanResourceEnv(t)
	partial := platform{attrs: cloudRun.attrs[:2], err: resource.ErrPartialResource}

	attrs := resourceAttrs(t, partial)

	if attrs["cloud.platform"] != "gcp_cloud_run" {
		t.Errorf("cloud.platform = %q, want gcp_cloud_run (kept from the partial detection)", attrs["cloud.platform"])
	}
	if _, err := uuid.Parse(attrs["service.instance.id"]); err != nil {
		t.Errorf("service.instance.id = %q without faas.instance, want the process UUID", attrs["service.instance.id"])
	}
}

func TestResourceLetsTheEnvironmentOverrideTheInstanceIDAndRevision(t *testing.T) {
	cleanResourceEnv(t)
	t.Setenv("OTEL_RESOURCE_ATTRIBUTES", "service.instance.id=pinned-instance,faas.version=pinned-revision")

	attrs := resourceAttrs(t, cloudRun)

	if attrs["service.instance.id"] != "pinned-instance" {
		t.Errorf("service.instance.id = %q, want pinned-instance (OTEL_RESOURCE_ATTRIBUTES wins)", attrs["service.instance.id"])
	}
	if attrs["faas.version"] != "pinned-revision" {
		t.Errorf("faas.version = %q, want pinned-revision (OTEL_RESOURCE_ATTRIBUTES wins)", attrs["faas.version"])
	}
}
