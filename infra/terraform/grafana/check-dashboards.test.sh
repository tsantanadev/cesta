#!/usr/bin/env bash
# Tests for check-dashboards.sh: testdata/good.json must pass, each copy of it
# with one rule broken must fail with that rule's message, and so must
# unreadable or broken input.
set -uo pipefail
cd "$(dirname "$0")"
grafana_dir=$PWD

failures=0
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# expect_failure [--checker=PATH] [--path=DIRS] DESC WANT [ARGS...]
# Runs the checker (default ./check-dashboards.sh) with ARGS, and PATH=DIRS if
# given. It must fail, print WANT on stdout and print nothing on stderr.
expect_failure() {
  local checker=./check-dashboards.sh path=
  while [[ $1 == --* ]]; do
    case $1 in
      --checker=*) checker=${1#--checker=} ;;
      --path=*) path=${1#--path=} ;;
    esac
    shift
  done
  local desc=$1 want=$2
  shift 2

  local -a run=("$checker")
  [[ -n $path ]] && run=(env "PATH=$path" "$checker")
  local status=0
  "${run[@]}" "$@" >"$tmp/out" 2>"$tmp/err" || status=$?

  if ((status == 0)); then
    echo "FAIL $desc was accepted (want: $want)"
  elif ! grep -qF -- "$want" "$tmp/out"; then
    echo "FAIL $desc failed, but not with \"$want\":"
    sed 's/^/  /' "$tmp/out" "$tmp/err"
  elif [[ -s $tmp/err ]]; then
    echo "FAIL $desc wrote to stderr:"
    sed 's/^/  /' "$tmp/err"
  else
    echo "ok   $desc: $want"
    return 0
  fi
  failures=$((failures + 1))
}

# bad NAME PATCH WANT: good.json with the jq PATCH applied must fail with WANT.
bad() {
  local name=$1 patch=$2 want=$3
  if ! jq "$patch" testdata/good.json >"$tmp/$name.json"; then
    echo "FAIL $name: jq patch failed: $patch"
    failures=$((failures + 1))
    return
  fi
  if [[ $(jq -S . testdata/good.json) == $(jq -S . "$tmp/$name.json") ]]; then
    echo "FAIL $name: patch changed nothing: $patch"
    failures=$((failures + 1))
    return
  fi
  expect_failure "$name" "$want" "$tmp/$name.json"
}

if out=$(./check-dashboards.sh testdata/good.json 2>&1); then
  echo "ok   testdata/good.json passes"
else
  echo "FAIL testdata/good.json was rejected:"
  sed 's/^/  /' <<<"$out"
  failures=$((failures + 1))
fi

# Variables.
bad missing-prom '.templating.list |= map(select(.name != "prom"))' \
  'missing variable prom'
bad tempo-not-datasource '(.templating.list[] | select(.name == "tempo") | .type) = "custom"' \
  'variable tempo must be a tempo data-source variable'
bad missing-env '.templating.list |= map(select(.name != "env"))' \
  'missing variable env'
bad env-default-dev '(.templating.list[] | select(.name == "env") | .current) = {"text": "dev", "value": "dev"}' \
  'variable env must default to prod'
bad env-wrong-label '(.templating.list[] | select(.name == "env") | .query) = "label_values(target_info, env)"' \
  'variable env must come from label deployment_environment_name'

# Data sources.
bad datasource-name '.panels[0].datasource = "grafanacloud-cesta-prom"' \
  'hard-coded data-source uid "grafanacloud-cesta-prom"'
bad hardcoded-uid '.panels[0].targets[0].datasource.uid = "grafanacloud-prom"' \
  'hard-coded data-source uid "grafanacloud-prom"'
bad nested-hardcoded-uid '.panels[1].panels[0].targets[0].datasource.uid = "not-a-real-uid"' \
  'hard-coded data-source uid "not-a-real-uid"'

# Export leftovers.
bad numeric-id '.id = 12' \
  'top-level id must be null'
bad export-inputs '.__inputs = [{"name": "DS_PROM", "pluginId": "prometheus", "type": "datasource"}]' \
  'remove __inputs'
bad export-requires '.__requires = [{"id": "grafana", "type": "grafana", "version": "11.0.0"}]' \
  'remove __requires'

# Queries.
bad expr-no-env '.panels[0].targets[0].expr = "sum(rate(http_server_request_duration_seconds_count[5m]))"' \
  'expr must filter deployment_environment_name="$env"'
bad expr-other-env '.panels[0].targets[0].expr = "sum(rate(http_server_request_duration_seconds_count{deployment_environment_name=\"prod\"}[5m]))"' \
  'expr must filter deployment_environment_name="$env"'
bad expr-prefixed-env-label '.panels[0].targets[0].expr |= sub("deployment_environment_name"; "foo_deployment_environment_name")' \
  'expr must filter deployment_environment_name="$env"'
bad expr-one-side-env '.panels[1].panels[0].targets[0].expr = "sum(rate(cesta_sync_mutations_total{outcome=\"replayed\",deployment_environment_name=\"$env\"}[5m])) / sum(rate(cesta_sync_mutations_total{outcome=\"applied\"}[5m]))"' \
  'expr must filter deployment_environment_name="$env"'
bad unbounded-by '.panels[0].targets[0].expr = "sum by (instance) (rate(http_server_request_duration_seconds_count{deployment_environment_name=\"$env\"}[5m]))"' \
  'unbounded label instance'
bad unbounded-matcher '.panels[1].panels[0].targets[0].expr = "sum(rate(cesta_sync_mutations_total{deployment_environment_name=\"$env\",user_id!=\"\"}[5m]))"' \
  'unbounded label user_id'

# Explore links.
link='.panels[0].fieldConfig.defaults.links[0].url'
bad link-no-env "$link |= sub(\"resource\\\\.deployment\\\\.environment\\\\.name=[^%]*%26%26\"; \"\")" \
  'Explore link must filter deployment.environment.name by $env'
bad link-env-not-equal "$link |= sub(\"environment\\\\.name=\"; \"environment.name!=\")" \
  'Explore link must filter deployment.environment.name by $env'
bad link-hardcoded-uid "$link |= gsub(\"\\\\$\\\\{tempo\\\\}\"; \"grafanacloud-traces\")" \
  'hard-coded data-source uid "grafanacloud-traces" in link'

# Unreadable or broken input, and how the checker is run.
printf '{"title": ' >"$tmp/truncated.json"
jq '.templating = "not a list"' testdata/good.json >"$tmp/templating-string.json"
mkdir "$tmp/bin" "$tmp/no-dashboards" "$tmp/a|b&c"
# A PATH with what the checker needs except jq.
ln -s "$(command -v bash)" "$tmp/bin/bash"
ln -s "$(command -v dirname)" "$tmp/bin/dirname"
cp check-dashboards.sh "$tmp/no-dashboards/"
jq '.id = 12' testdata/good.json >"$tmp/a|b&c/numeric-id.json"
jq '.id = 12' testdata/good.json >"$tmp/no-dashboards/rel.json"

expect_failure "missing file" "$tmp/missing.json: cannot read file" "$tmp/missing.json"
expect_failure "invalid JSON" "$tmp/truncated.json: not valid JSON" "$tmp/truncated.json"
expect_failure "jq runtime error" "$tmp/templating-string.json: check failed: " "$tmp/templating-string.json"
expect_failure --path="$tmp/bin" "jq not installed" "jq is required" testdata/good.json
expect_failure "path with | and &" "$tmp/a|b&c/numeric-id.json: top-level id must be null" "$tmp/a|b&c/numeric-id.json"
expect_failure --checker="$tmp/no-dashboards/check-dashboards.sh" "no dashboards" "no dashboards found"
# A relative path resolves against the caller's directory, not the script's.
cd "$tmp/no-dashboards"
expect_failure --checker="$grafana_dir/check-dashboards.sh" "relative path from another directory" "rel.json: top-level id must be null" rel.json
cd "$grafana_dir"

if out=$(./check-dashboards.sh 2>&1); then
  echo "ok   dashboards/*.json pass"
else
  echo "FAIL dashboards/*.json:"
  sed 's/^/  /' <<<"$out"
  failures=$((failures + 1))
fi

if ((failures)); then
  echo "$failures failure(s)"
  exit 1
fi
