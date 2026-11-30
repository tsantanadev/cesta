#!/usr/bin/env bash
# Checks dashboard JSON before it is committed. Usage:
#   ./check-dashboards.sh [file.json ...]    (default: dashboards/*.json)
# Prints one line per problem and exits 1 if any file has one.
set -euo pipefail

if ! command -v jq >/dev/null; then
  echo "check-dashboards.sh: jq is required but not installed"
  exit 1
fi

if (($# == 0)); then
  cd "$(dirname "$0")"
  shopt -s nullglob
  set -- dashboards/*.json
  shopt -u nullglob
  if (($# == 0)); then
    echo "check-dashboards.sh: no dashboards found in dashboards/"
    exit 1
  fi
fi

# Each rule emits zero or more problem strings for the dashboard on stdin.
read -r -d '' rules <<'JQ' || true
def var($name): (.templating.list // []) | map(select(.name == $name)) | first;

def require_datasource_var($name; $plugin):
  var($name) as $v
  | if $v == null then "missing variable \($name)"
    elif $v.type != "datasource" or $v.query != $plugin
    then "variable \($name) must be a \($plugin) data-source variable"
    else empty end;

def require_env_var:
  var("env") as $v
  | if $v == null then "missing variable env"
    else
      # Newer Grafana stores the query as an object.
      ($v.query | if type == "object" then .query else . end // "") as $q
      | ([$v.current.value] | flatten) as $current
      | (if $current != ["prod"] then "variable env must default to prod" else empty end),
        (if ($q | test("\\bdeployment_environment_name\\b")) | not
         then "variable env must come from label deployment_environment_name" else empty end)
    end;

# Data sources are picked through ${prom}/${tempo}, so a dashboard works on any
# stack. Grafana's built-in sources are the only other uids allowed.
def allowed_datasource_uids:
  ["${prom}", "$prom", "${tempo}", "$tempo",
   "-- Grafana --", "grafana", "-- Mixed --", "-- Dashboard --"];

# Input: the uid. $where is "" or e.g. " in link".
def hardcoded_uid_problem($where):
  "hard-coded data-source uid \(tojson)\($where): use ${prom} or ${tempo}";

def no_hardcoded_datasources:
  [.. | objects | select(has("datasource")) | .datasource
   | if type == "object" then .uid elif type == "string" then . else empty end
   | select(. != null and (IN(allowed_datasource_uids[]) | not))]
  | unique[]
  | hardcoded_uid_problem("");

def no_export_cruft:
  (if .id != null then "top-level id must be null (strip it after exporting)" else empty end),
  (if has("__inputs") then "remove __inputs (export with \"Export for sharing externally\" off)" else empty end),
  (if has("__requires") then "remove __requires (export with \"Export for sharing externally\" off)" else empty end);

# Labels with one value per user, device, request or instance. Querying them
# makes a dashboard heavy and can expose personal data (ADR-0005).
def unbounded_labels:
  ["user_id", "list_id", "item_id", "device_id", "enduser_id", "trace_id", "span_id",
   "http_target", "url_full", "url_path", "url_query", "client_address",
   "user_agent_original", "instance", "service_instance_id"];

def exprs: [.. | objects | .expr? | strings] | unique[];

# ${env} -> $env, so the braces left are label matchers.
def normalise_vars: gsub("\\$\\{(?<v>[A-Za-z0-9_]+)(:[A-Za-z]+)?\\}"; "$\(.v)");

# Every selector {...} must filter on the env variable, and there must be one.
def env_filtered:
  normalise_vars
  | [scan("\\{[^{}]*\\}")] as $selectors
  | ($selectors | length) > 0
    and all($selectors[]; test("\\bdeployment_environment_name\\s*=~?\\s*\"\\$env\""));

def exprs_filter_env:
  exprs | select(env_filtered | not)
  | "expr must filter deployment_environment_name=\"$env\" in every selector: \(.)";

def no_unbounded_labels:
  exprs as $e
  | unbounded_labels[] as $label
  | select($e | test("\\b\($label)\\b"))
  | "unbounded label \($label) in expr: \($e)";

# Links that open Explore (e.g. a table row -> its traces in Tempo).
def explore_links: [.. | objects | .url? | strings | select(test("/explore\\b"))] | unique[];

def explore_links_filter_env:
  explore_links
  | select(normalise_vars | test("deployment[._]environment[._]name\\s*=~?[\\s\\\\\"]*\\$env\\b") | not)
  | "Explore link must filter deployment.environment.name by $env: \(.)";

# The pane state in an Explore URL names its data source as "datasource":"<uid>"
# or "uid":"<uid>".
def explore_links_use_datasource_vars:
  [explore_links | scan("\"(?:datasource|uid)\"\\s*:\\s*\"([^\"]*)\"")[0]
   | select(IN(allowed_datasource_uids[]) | not)]
  | unique[]
  | hardcoded_uid_problem(" in link");

# The rules. infra/README.md points here instead of repeating them.
require_datasource_var("prom"; "prometheus"),
require_datasource_var("tempo"; "tempo"),
require_env_var,
no_hardcoded_datasources,
no_export_cruft,
exprs_filter_env,
no_unbounded_labels,
explore_links_filter_env,
explore_links_use_datasource_vars
JQ

# Prints each line of $2 prefixed with "$1: ".
prefix_lines() {
  local line
  while IFS= read -r line; do
    printf '%s: %s\n' "$1" "$line"
  done <<<"$2"
}

status=0
for f in "$@"; do
  if [[ ! -f $f || ! -r $f ]]; then
    echo "$f: cannot read file"
    status=1
  elif ! jq empty "$f" 2>/dev/null; then
    echo "$f: not valid JSON"
    status=1
  elif ! problems=$(jq -r "$rules" "$f" 2>&1); then
    prefix_lines "$f" "check failed: $problems"
    status=1
  elif [[ -n $problems ]]; then
    prefix_lines "$f" "$problems"
    status=1
  fi
done
exit "$status"
