package telemetry_test

import (
	"fmt"
	"os"
	"os/exec"
	"strings"
	"testing"

	"github.com/google/uuid"

	"github.com/tsantanadev/cesta/backend/internal/platform/telemetry"
)

// cleanResourceEnv clears OTEL_RESOURCE_ATTRIBUTES for t, so attributes set in the
// developer's or CI's environment can't override what NewResource detects.
func cleanResourceEnv(t *testing.T) {
	t.Helper()
	t.Setenv("OTEL_RESOURCE_ATTRIBUTES", "")
}

func resourceAttrs(t *testing.T) map[string]string {
	t.Helper()
	res, err := telemetry.NewResource(t.Context(), "cesta-backend", "abc123")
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
	t.Setenv("OTEL_SERVICE_NAME", "")
	t.Setenv("OTEL_RESOURCE_ATTRIBUTES", "deployment.environment.name=dev")

	attrs := resourceAttrs(t)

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
	t.Setenv("OTEL_SERVICE_NAME", "cesta-backend-canary")
	cleanResourceEnv(t)

	attrs := resourceAttrs(t)

	if attrs["service.name"] != "cesta-backend-canary" {
		t.Errorf("service.name = %q, want cesta-backend-canary (OTEL_SERVICE_NAME wins)", attrs["service.name"])
	}
}

func TestResourceIdentifiesThisProcessWithAStableUUID(t *testing.T) {
	cleanResourceEnv(t)

	first, second := resourceAttrs(t)["service.instance.id"], resourceAttrs(t)["service.instance.id"]

	if _, err := uuid.Parse(first); err != nil {
		t.Fatalf("service.instance.id = %q, want a UUID: %v", first, err)
	}
	if first != second {
		t.Errorf("service.instance.id changed within one process: %q then %q", first, second)
	}
}

// printInstanceIDEnv makes TestHelperPrintInstanceID print this process's instance ID,
// so a test can compare it with another process's.
const printInstanceIDEnv = "CESTA_TEST_PRINT_INSTANCE_ID"

func TestHelperPrintInstanceID(t *testing.T) {
	if os.Getenv(printInstanceIDEnv) == "" {
		t.Skip("helper process only")
	}
	fmt.Printf("instance=%s\n", resourceAttrs(t)["service.instance.id"])
}

func instanceIDOfNewProcess(t *testing.T) string {
	t.Helper()
	cmd := exec.CommandContext(t.Context(), os.Args[0], "-test.run=^TestHelperPrintInstanceID$", "-test.count=1")
	cmd.Env = append(os.Environ(), printInstanceIDEnv+"=1", "OTEL_RESOURCE_ATTRIBUTES=")
	out, err := cmd.Output()
	if err != nil {
		t.Fatalf("helper process: %v\n%s", err, out)
	}
	for line := range strings.SplitSeq(string(out), "\n") {
		if id, ok := strings.CutPrefix(line, "instance="); ok {
			return id
		}
	}
	t.Fatalf("helper process printed no instance ID:\n%s", out)
	return ""
}

func TestResourceGivesEveryProcessADifferentInstanceID(t *testing.T) {
	cleanResourceEnv(t)

	a, b := instanceIDOfNewProcess(t), instanceIDOfNewProcess(t)

	if a == "" || a == b {
		t.Errorf("two processes reported service.instance.id %q and %q, want two different IDs", a, b)
	}
	if mine := resourceAttrs(t)["service.instance.id"]; mine == a || mine == b {
		t.Errorf("this process shares service.instance.id %q with a helper process", mine)
	}
}

func TestResourceNamesTheCloudRunRevisionWhenRunningOnCloudRun(t *testing.T) {
	cleanResourceEnv(t)
	t.Setenv("K_REVISION", "cesta-backend-00042-xyz")

	attrs := resourceAttrs(t)

	if attrs["cloud.run.revision"] != "cesta-backend-00042-xyz" {
		t.Errorf("cloud.run.revision = %q, want cesta-backend-00042-xyz (from K_REVISION)", attrs["cloud.run.revision"])
	}
}

func TestResourceOmitsTheCloudRunRevisionOutsideCloudRun(t *testing.T) {
	cleanResourceEnv(t)
	t.Setenv("K_REVISION", "")

	attrs := resourceAttrs(t)

	if v, ok := attrs["cloud.run.revision"]; ok {
		t.Errorf("cloud.run.revision = %q without K_REVISION, want it absent", v)
	}
}

func TestResourceLetsTheEnvironmentOverrideTheInstanceIDAndRevision(t *testing.T) {
	t.Setenv("K_REVISION", "cesta-backend-00042-xyz")
	t.Setenv("OTEL_RESOURCE_ATTRIBUTES", "service.instance.id=pinned-instance,cloud.run.revision=pinned-revision")

	attrs := resourceAttrs(t)

	if attrs["service.instance.id"] != "pinned-instance" {
		t.Errorf("service.instance.id = %q, want pinned-instance (OTEL_RESOURCE_ATTRIBUTES wins)", attrs["service.instance.id"])
	}
	if attrs["cloud.run.revision"] != "pinned-revision" {
		t.Errorf("cloud.run.revision = %q, want pinned-revision (OTEL_RESOURCE_ATTRIBUTES wins)", attrs["cloud.run.revision"])
	}
}
