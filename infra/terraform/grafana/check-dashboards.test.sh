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

for f in testdata/bad-*.json; do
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
