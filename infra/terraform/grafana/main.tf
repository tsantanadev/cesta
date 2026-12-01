# Dashboards on the Grafana Cloud stack that dev and prod both send to.
# Apply by hand (infra/README.md). Dashboards are edited in the UI, exported
# into dashboards/ and checked with ./check-dashboards.sh before committing.

terraform {
  required_version = ">= 1.17"

  # bucket comes from backend.hcl: terraform init -backend-config=backend.hcl
  backend "gcs" {
    prefix = "cesta/grafana"
  }

  required_providers {
    grafana = {
      source  = "grafana/grafana"
      version = "~> 4.55"
    }
  }
}

variable "grafana_url" {
  description = "The stack URL, e.g. https://<stack>.grafana.net."
  type        = string
}

variable "grafana_auth" {
  description = "Service-account token with Dashboards and Folders permissions only. Leave unset to use GRAFANA_AUTH."
  type        = string
  sensitive   = true
  default     = null
}

provider "grafana" {
  url  = var.grafana_url
  auth = var.grafana_auth # null falls back to the GRAFANA_AUTH environment variable
}

resource "grafana_folder" "cesta" {
  title = "Cesta"
  uid   = "cesta"
}

# One dashboard per dashboards/*.json, keyed by file name (e.g. "service-health").
resource "grafana_dashboard" "this" {
  for_each = fileset("${path.module}/dashboards", "*.json")

  folder      = grafana_folder.cesta.uid
  config_json = file("${path.module}/dashboards/${each.value}")
  overwrite   = true
}

output "dashboard_urls" {
  value = { for name, d in grafana_dashboard.this : trimsuffix(name, ".json") => d.url }
}
