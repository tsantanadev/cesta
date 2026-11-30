#!/usr/bin/env bash
# Tests for check-dashboards.sh: testdata/good.json must pass, and every
# testdata/bad-*.json must fail with the message in its "_expect" field.
set -uo pipefail
cd "$(dirname "$0")"

failures=0

if out=$(./check-dashboards.sh testdata/good.json 2>&1); then
  echo "ok   testdata/good.json passes"
else
  echo "FAIL testdata/good.json was rejected:"
  sed 's/^/  /' <<<"$out"
  failures=$((failures + 1))
fi

shopt -s nullglob
bad_fixtures=(testdata/bad-*.json)
shopt -u nullglob
if ((${#bad_fixtures[@]} == 0)); then
  echo "FAIL no testdata/bad-*.json fixtures found"
  failures=$((failures + 1))
fi

# The ${a[@]+...} form keeps bash 3.2 (macOS) from calling an empty array unbound.
for f in ${bad_fixtures[@]+"${bad_fixtures[@]}"}; do
  expect=$(jq -r '._expect | strings' "$f" 2>/dev/null || true)
  if [[ -z $expect || $expect == null ]]; then
    echo "FAIL $f has no \"_expect\" message"
    failures=$((failures + 1))
  elif out=$(./check-dashboards.sh "$f" 2>&1); then
    echo "FAIL $f was accepted (want: $expect)"
    failures=$((failures + 1))
  elif ! grep -qF -- "$expect" <<<"$out"; then
    echo "FAIL $f failed, but not with \"$expect\":"
    sed 's/^/  /' <<<"$out"
    failures=$((failures + 1))
  else
    echo "ok   $f: $expect"
  fi
done

# Runs $checker (default ./check-dashboards.sh) with PATH=$path_override (if
# set) and the given args. It must fail, print $want on stdout and print
# nothing on stderr.
expect_failure() {
  local desc=$1 want=$2
  shift 2
  local status=0
  if [[ -n ${path_override:-} ]]; then
    PATH=$path_override "${checker:-./check-dashboards.sh}" "$@" >"$tmp/out" 2>"$tmp/err" || status=$?
  else
    "${checker:-./check-dashboards.sh}" "$@" >"$tmp/out" 2>"$tmp/err" || status=$?
  fi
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

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
printf '{"title": ' >"$tmp/truncated.json"
jq '.templating = "not a list"' testdata/good.json >"$tmp/templating-string.json"
mkdir "$tmp/bin" "$tmp/empty"
# A PATH with what the checker needs except jq.
ln -s "$(command -v bash)" "$tmp/bin/bash"
ln -s "$(command -v dirname)" "$tmp/bin/dirname"
cp check-dashboards.sh "$tmp/empty/"
mkdir "$tmp/a|b&c"
cp testdata/bad-numeric-id.json "$tmp/a|b&c/"

expect_failure "missing file" "$tmp/missing.json: cannot read file" "$tmp/missing.json"
expect_failure "invalid JSON" "$tmp/truncated.json: not valid JSON" "$tmp/truncated.json"
expect_failure "jq runtime error" "$tmp/templating-string.json: check failed: " "$tmp/templating-string.json"
path_override=$tmp/bin expect_failure "jq not installed" "jq is required" testdata/good.json
expect_failure "path with | and &" "$tmp/a|b&c/bad-numeric-id.json: top-level id must be null" "$tmp/a|b&c/bad-numeric-id.json"
checker=$tmp/empty/check-dashboards.sh expect_failure "no dashboards" "no dashboards found"
# A relative path resolves against the caller's directory, not the script's.
cp testdata/bad-numeric-id.json "$tmp/empty/rel.json"
here=$PWD
cd "$tmp/empty"
checker=$here/check-dashboards.sh expect_failure "relative path from another directory" "rel.json: top-level id must be null" rel.json
cd "$here"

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
