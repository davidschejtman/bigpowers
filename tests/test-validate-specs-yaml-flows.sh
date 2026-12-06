#!/usr/bin/env bash
# story: respond-review-r1 (A-C11)
# test-validate-specs-yaml-flows.sh — release-plan.yaml/execution-status.yaml
# are optional in the planning and fix_bug flows (bug-only projects never run
# plan-release), required in build_epic, and fully checked whenever present.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VALIDATOR="$ROOT/scripts/validate-specs-yaml.sh"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/bp-validate-specs-XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

fail=0
# expect <label> <active_flow> <release-plan body|none> <want-exit>
expect() {
  local label=$1 flow=$2 plan=$3 want=$4 got=0
  rm -rf "$TMP/specs"; mkdir -p "$TMP/specs"
  printf 'active_flow: %s\n' "$flow" > "$TMP/specs/state.yaml"
  [ "$plan" = none ] || printf '%s\n' "$plan" > "$TMP/specs/release-plan.yaml"
  bash "$VALIDATOR" "$TMP/specs" >/dev/null 2>&1 || got=$?
  if [ "$got" = "$want" ]; then
    echo "ok  : $label"
  else
    echo "FAIL: $label — want exit $want, got $got"
    fail=1
  fi
}

expect "fix_bug flow without release-plan passes"      fix_bug    none 0
expect "planning flow without release-plan passes"     planning   none 0
expect "build_epic flow without release-plan fails"    build_epic none 1
expect "fix_bug flow with an invalid release-plan fails" fix_bug  'release: 1' 1

[ "$fail" -eq 0 ] || exit 1
echo "ok  : validate-specs-yaml flow rules hold"
