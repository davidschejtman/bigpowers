#!/usr/bin/env bash
# story: e80s04
# Validates generalize-fix sweep artifact exists and has required fields.
# Usage:
#   bash scripts/verify-generalize-sweep.sh [--self-test]
#   bash scripts/verify-generalize-sweep.sh specs/verifications/generalize-sweep-BUG-*.json
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
PACKAGE_ROOT="$(cd "$(cd "$SCRIPT_DIR/lib" && pwd -P)/../.." && pwd)"

validate_artifact() {
  local file="$1"
  [[ -f "$file" ]] || { echo "FAIL: missing $file"; return 1; }
  grep -q '"defect_class"' "$file" || { echo "FAIL: $file missing defect_class"; return 1; }
  grep -q '"grep_pattern"' "$file" || { echo "FAIL: $file missing grep_pattern"; return 1; }
  grep -q '"match_count"' "$file" || { echo "FAIL: $file missing match_count"; return 1; }
  echo "PASS: $file"
}

# Self-test fixtures live in a throwaway dir, never in the project's specs/.
# Proves both outcomes: a complete artifact passes, one missing a field fails.
self_test() {
  SELFTEST_TMP="$(mktemp -d)"
  trap 'rm -rf "$SELFTEST_TMP"' EXIT
  local sample="$SELFTEST_TMP/generalize-sweep-selftest.json"
  cat > "$sample" <<'JSON'
{
  "defect_class": "fail-open-verify",
  "grep_pattern": "|| echo",
  "match_count": 0,
  "sweep_scope": "skills/*/SKILL.md",
  "notes": "self-test fixture for verify-generalize-sweep.sh"
}
JSON
  validate_artifact "$sample"
  grep -v '"match_count"' "$sample" > "$SELFTEST_TMP/generalize-sweep-incomplete.json"
  if validate_artifact "$SELFTEST_TMP/generalize-sweep-incomplete.json" >/dev/null; then
    echo "FAIL: self-test — artifact without match_count passed"; return 1
  fi
  grep -q 'generalize-fix' "$PACKAGE_ROOT/skills/validate-fix/SKILL.md"
  echo "verify-generalize-sweep: self-test OK"
}

if [[ "${1:-}" == "--self-test" ]]; then
  self_test
  exit 0
fi

if [[ $# -gt 0 ]]; then
  for f in "$@"; do validate_artifact "$f"; done
  exit 0
fi

shopt -s nullglob
artifacts=(specs/verifications/generalize-sweep-*.json)
if [[ ${#artifacts[@]} -eq 0 ]]; then
  echo "FAIL: no specs/verifications/generalize-sweep-*.json artifact (generalize-fix not evidenced)"
  exit 1
fi
for f in "${artifacts[@]}"; do validate_artifact "$f"; done
