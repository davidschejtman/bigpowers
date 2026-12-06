#!/usr/bin/env bash
# story: BUG-2026-07-03-yaml-roundtrip-corruption
# story: respond-review-r1 (A-S3, B9)
# test-yaml-tools-flow.sh — `yaml-tools.py set` stores a flow collection
# ('[1, 2]', '{a: 1}') as a real list/map, and any other bracket-led text
# ('[WIP] x', '{{placeholder}}') as the raw string instead of crashing.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/bp-yaml-flow-XXXXXX")"
trap 'rm -rf "$TMP"' EXIT
source "$ROOT/scripts/lib/python-env.sh" 2>/dev/null

F="$TMP/state.yaml"
printf 'handoff:\n  next_skill: plan-work\n' > "$F"

fail=0
# expect <value> <python-literal of the stored value>
expect() {
  local got
  if ! "$PYTHON" "$ROOT/scripts/yaml-tools.py" set "$F" handoff.context "$1" 2>"$TMP/err"; then
    echo "FAIL: set '$1' crashed: $(tail -1 "$TMP/err")"
    fail=1
    return
  fi
  got=$("$PYTHON" -c 'import sys, yaml; print(repr(yaml.safe_load(open(sys.argv[1]))["handoff"]["context"]))' "$F")
  if [ "$got" = "$2" ]; then
    echo "ok  : '$1' -> $got"
  else
    echo "FAIL: '$1' — want $2, got $got"
    fail=1
  fi
}

expect '[WIP] x'          "'[WIP] x'"
expect '{{placeholder}}'  "'{{placeholder}}'"
expect '[unterminated'    "'[unterminated'"
expect '[1, 2]'           '[1, 2]'
expect '{a: 1}'           "{'a': 1}"

nxt=$("$PYTHON" -c 'import sys, yaml; print(yaml.safe_load(open(sys.argv[1]))["handoff"]["next_skill"])' "$F")
[ "$nxt" = plan-work ] || { echo "FAIL: sibling key lost (next_skill=$nxt)"; fail=1; }

[ "$fail" -eq 0 ] || exit 1
echo "ok  : yaml-tools flow values round-trip"
