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

resource "grafana_dashboard" "service_health" {
  folder      = grafana_folder.cesta.uid
  config_json = file("${path.module}/dashboards/service-health.json")
  overwrite   = true
}

resource "grafana_dashboard" "sync_health" {
  folder      = grafana_folder.cesta.uid
  config_json = file("${path.module}/dashboards/sync-health.json")
  overwrite   = true
}

output "dashboard_urls" {
  value = {
    service_health = grafana_dashboard.service_health.url
    sync_health    = grafana_dashboard.sync_health.url
  }
}
