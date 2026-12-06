#!/usr/bin/env bash
# story: e76
# Regression: generate-allure-report.sh must read the OKF ledger that
# scripts/record-cycle-time.sh appends (frontmatter with inline comments plus
# Markdown bodies). It used to crash with
# "could not convert string to float: '... # Σ idle-stripped'".
set -euo pipefail

PKG="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/allure-okf.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

fail() { echo "FAIL: $*"; exit 1; }

cd "$WORK"
git init -q -b main
ln -s "$PKG/scripts" scripts   # consumer dir-mode layout
mkdir -p specs/metrics

T0=1700000000
commit_at() {  # <epoch> <story>
  GIT_AUTHOR_DATE="@$1 +0000" GIT_COMMITTER_DATE="@$1 +0000" \
    git -c user.email=t@example.com -c user.name=t \
    commit -q --allow-empty -m "feat: work" -m "Story: $2"
}
commit_at "$T0" e01s01
commit_at "$((T0 + 1800))" e01s01
commit_at "$((T0 + 2400))" e01s02

cat > specs/execution-status.yaml <<'EOF'
epics:
  e01:
    title: One
    status: in_progress
stories:
  e01s01:
    epic: e01
    title: First
    bcps: 3
    status: done
  e01s02:
    epic: e01
    title: Second
    bcps: 2
    status: in_progress
EOF

MERGED=$((T0 + 5400))
bash scripts/record-cycle-time.sh append --story e01s01 --bcps 3 --merged-at "$MERGED" >/dev/null 2>&1
bash scripts/record-cycle-time.sh append --story e01s02 --bcps 2 --merged-at "$MERGED" >/dev/null 2>&1
grep -q '# Σ idle-stripped' specs/metrics/cycle-times.yaml \
  || fail "fixture is not in record-cycle-time's OKF format (inline comments missing)"
[ "$(grep -c '^okf_kind: story-metrics' specs/metrics/cycle-times.yaml)" -eq 2 ] \
  || fail "fixture should hold two story-metrics documents"

bash scripts/generate-allure-report.sh >"$WORK/out.log" 2>&1 \
  || { cat "$WORK/out.log"; fail "generate-allure-report crashed on the OKF ledger"; }

python3 - "$WORK/allure-results/junit-results.xml" <<'PY'
import sys, xml.etree.ElementTree as ET
cases = {c.get("name").split(":")[0]: c for c in ET.parse(sys.argv[1]).getroot().iter("testcase")}
def prop(case, name):
    return next(p.get("value") for p in case.iter("property") if p.get("name") == name)
s1, s2 = cases["e01s01"], cases["e01s02"]
errors = []
if prop(s1, "lead_time_minutes") != "90": errors.append(f"e01s01 lead {prop(s1, 'lead_time_minutes')} != 90")
if s1.get("time") != "5400.0": errors.append(f"e01s01 time {s1.get('time')} != 5400.0")
if prop(s2, "lead_time_minutes") != "50": errors.append(f"e01s02 lead {prop(s2, 'lead_time_minutes')} != 50")
if float(prop(s1, "bcp_per_hour")) <= 0: errors.append("e01s01 bcp_per_hour not derived from effort_hours")
if errors:
    print("FAIL: " + "; ".join(errors)); sys.exit(1)
PY

echo "PASS: generate-allure-report reads record-cycle-time OKF ledger"
