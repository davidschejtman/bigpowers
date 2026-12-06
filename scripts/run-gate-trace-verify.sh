#!/usr/bin/env bash
# story: e80s01
# Pre-flight runner for gate-trace skill verify — ensures critic inputs exist.
# Usage: bash scripts/run-gate-trace-verify.sh [--self-test]
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
PACKAGE_ROOT="$(cd "$(cd "$SCRIPT_DIR/lib" && pwd -P)/../.." && pwd)"

# Self-test: run the real critic against a throwaway project and prove both
# outcomes — a clean fixture passes, a missing matrix blocks. Never writes into
# the project's own specs/.
self_test() {
  SELFTEST_TMP="$(mktemp -d)"
  trap 'rm -rf "$SELFTEST_TMP"' EXIT
  local tmp="$SELFTEST_TMP"
  mkdir -p "$tmp/specs/verifications"
  printf 'active_flow: build_epic\nactive_story_id: e00s01\n' > "$tmp/specs/state.yaml"
  echo '{"stories":[{"id":"e00s01","status":"in_progress","links":[{"method":"explicit_tag"}]}],"coverage_percent":85}' \
    > "$tmp/specs/traceability-matrix.json"
  echo '{"findings":[]}' > "$tmp/specs/blind-spots.json"
  (cd "$tmp" && bash "$PACKAGE_ROOT/scripts/lib/completeness-critic.sh" >/dev/null) \
    || { echo "FAIL: self-test — critic blocked a clean fixture"; return 1; }
  rm "$tmp/specs/traceability-matrix.json"
  if (cd "$tmp" && bash "$PACKAGE_ROOT/scripts/lib/completeness-critic.sh" >/dev/null 2>&1); then
    echo "FAIL: self-test — critic passed without a traceability matrix"; return 1
  fi
  grep -q 'completeness-critic' "$PACKAGE_ROOT/skills/gate-trace/SKILL.md"
  echo "run-gate-trace-verify: self-test OK"
}

if [[ "${1:-}" == "--self-test" ]]; then
  self_test
  exit 0
fi

[[ -f specs/traceability-matrix.json ]] || bash scripts/trace-stories.sh --json
[[ -f specs/blind-spots.json ]] || bash scripts/check-blind-spots.sh 2>/dev/null || true

if [[ ! -f specs/traceability-matrix.json ]]; then
  echo "FAIL: missing specs/traceability-matrix.json"
  exit 1
fi

bash scripts/lib/completeness-critic.sh
echo "run-gate-trace-verify: OK"
