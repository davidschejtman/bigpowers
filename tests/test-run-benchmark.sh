#!/usr/bin/env bash
# story: e45s01
# End-to-end regression for scripts/run-benchmark.sh in a consumer project:
#  - definitions and reports live in the project's specs/benchmarks (cwd), not the package;
#  - a run no longer dies with NameError while writing the YAML report;
#  - a drop below the pinned baseline reports REGRESSION and exits non-zero;
#  - a skill with no measurable scenario reports UNMEASURED, not STABLE_OR_IMPROVED.
set -euo pipefail

PKG="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/run-bench.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

fail() { echo "FAIL: $*"; exit 1; }

cd "$WORK"
ln -s "$PKG/scripts" scripts   # consumer dir-mode layout
mkdir -p specs/benchmarks
cat > specs/benchmarks/demo-skill.yaml <<'EOF'
runs: 1
scenarios:
  - id: marker-present
    split: validation
    grader:
      type: code
      command: test -f marker
EOF
cat > specs/benchmarks/rubric-only.yaml <<'EOF'
runs: 1
scenarios:
  - id: judged
    split: validation
    grader:
      type: rubric
EOF
REPORTS="$WORK/specs/benchmarks/reports"

touch marker
bash scripts/run-benchmark.sh demo-skill --baseline >"$WORK/pin.log" 2>&1 \
  || { cat "$WORK/pin.log"; fail "pinning the baseline failed"; }
[ -f "$REPORTS/baseline-demo-skill.json" ] || fail "baseline not written under the project's specs/benchmarks"
grep -q 'pass_at_k_with: 1.0' "$REPORTS/BASELINE-demo-skill.yaml" || fail "baseline YAML missing the measured score"

bash scripts/run-benchmark.sh demo-skill >"$WORK/stable.log" 2>&1 \
  || { cat "$WORK/stable.log"; fail "an unchanged score must exit 0"; }
grep -q 'Baseline comparison: STABLE_OR_IMPROVED' "$WORK/stable.log" || fail "unchanged score not STABLE_OR_IMPROVED"

rm marker
rc=0
bash scripts/run-benchmark.sh demo-skill >"$WORK/regress.log" 2>&1 || rc=$?
[ "$rc" -ne 0 ] || { cat "$WORK/regress.log"; fail "a regression against the baseline must exit non-zero"; }
grep -q 'Baseline comparison: REGRESSION' "$WORK/regress.log" || fail "score drop not reported as REGRESSION"

bash scripts/run-benchmark.sh rubric-only --baseline >/dev/null 2>&1 || fail "pinning the rubric-only baseline failed"
bash scripts/run-benchmark.sh rubric-only >"$WORK/unmeasured.log" 2>&1 \
  || { cat "$WORK/unmeasured.log"; fail "an unmeasured run must not fail"; }
grep -q 'Baseline comparison: UNMEASURED' "$WORK/unmeasured.log" || fail "unscored run not reported as UNMEASURED"

echo "PASS: run-benchmark resolves the project, compares baselines, exits non-zero on regression"
