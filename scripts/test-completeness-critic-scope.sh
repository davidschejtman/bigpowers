#!/usr/bin/env bash
# story: e53s01
# test-completeness-critic-scope.sh — regression test for
# BUG-2026-07-23-completeness-critic-code-tags-schema-drift: the zero-tag
# check must scope to the active story only (not siblings/other epics), and
# must WARN — not silently no-op — when active_story_id is unset or unresolved.
#
# Runs the critic inside a throwaway project (mktemp), so the package's own
# specs/ is never touched.
#
# Usage: bash scripts/test-completeness-critic-scope.sh

set -euo pipefail
PACKAGE_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
CRITIC="$PACKAGE_ROOT/scripts/lib/completeness-critic.sh"

TA_PASS=0
TA_FAIL=0
TA_TMPDIR="$(mktemp -d)"
source "$PACKAGE_ROOT/scripts/lib/test-assertions.sh"
trap ta_cleanup EXIT

mkdir -p "$TA_TMPDIR/specs/verifications"
echo '{"findings":[]}' > "$TA_TMPDIR/specs/blind-spots.json"

run_critic() {
  (cd "$TA_TMPDIR" && bash "$CRITIC" 2>&1) || true
}

write_state() {
  printf 'active_flow: build_epic\n%s' "$1" > "$TA_TMPDIR/specs/state.yaml"
}

# Fixture matrix: one untagged sibling story (e00s02) that must NOT block,
# and the active story (e00s01) which is under test.
write_matrix() {
  cat > "$TA_TMPDIR/specs/traceability-matrix.json" <<FIXTUREEOF
{
  "stories": [
    {"id": "e00s01", "status": "in_progress", "links": $1},
    {"id": "e00s02", "status": "todo", "links": []}
  ]
}
FIXTUREEOF
}

# --- Scenario: active_story_id unset → WARNING, not silent pass ---
write_state ''
write_matrix '[]'
if run_critic | grep -q "\[WARNING\].*no active_story_id set"; then
  ta_pass "unset active_story_id produces an explicit WARNING"
else
  ta_fail "unset active_story_id did not produce the expected WARNING"
fi

# --- Scenario: legacy `active_story:` key is not read (schema is active_story_id) ---
write_state 'active_story: e00s01
'
if run_critic | grep -q "\[WARNING\].*no active_story_id set"; then
  ta_pass "legacy active_story key is ignored"
else
  ta_fail "legacy active_story key was read instead of active_story_id"
fi

# --- Scenario: active_story_id set but absent from the matrix → WARNING ---
write_state 'active_story_id: e99s99
'
if run_critic | grep -q "\[WARNING\].*e99s99 not found"; then
  ta_pass "unresolved active_story_id produces an explicit WARNING"
else
  ta_fail "unresolved active_story_id did not produce the expected WARNING"
fi

# --- Scenario: active story has zero explicit_tag links → BLOCKER, scoped to it ---
write_state 'active_story_id: "e00s01"  # quoted, with comment
'
output=$(run_critic)
if echo "$output" | grep -q "\[BLOCKER\] active story e00s01 has zero explicit story-tag links"; then
  ta_pass "active story with zero tags is correctly flagged as BLOCKER"
else
  ta_fail "active story with zero tags was not flagged as BLOCKER"
fi

# --- Scenario: active story IS tagged → no BLOCKER, even though sibling e00s02 is untagged ---
write_matrix '[{"method": "explicit_tag", "file": "scripts/fixture.sh", "line": 1, "confidence": 1.0}]'
output=$(run_critic)
if echo "$output" | grep -q "\[BLOCKER\] active story e00s01"; then
  ta_fail "tagged active story incorrectly flagged as BLOCKER"
else
  ta_pass "tagged active story is not flagged, and untagged sibling e00s02 does not leak into the check"
fi

echo "---"
echo "test-completeness-critic-scope: $TA_PASS passed, $TA_FAIL failed"
exit "$TA_FAIL"
