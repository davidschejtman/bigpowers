#!/usr/bin/env bash
# story: respond-review-r1 (A-S4, A-S5, A-S11, A-C10, A-C12 / B12, B13, B19, B28)
# Fixture-driven regression tests for the artifact-asserting verify lines of
# skills n–z. Each verify must FAIL in a freshly initialized consumer and PASS
# once the artifact the skill documents exists. Commands are read from the
# SKILL.md files, so a drifted or tautological verify line fails here.
# Network-free: registry tools (npm, cargo, pip) are replaced by PATH stubs.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

pass_count=0
fail_count=0

# verify_cmd <skill> <n> — the n-th `→ verify:` command of a skill, unquoted.
verify_cmd() {
  grep -E '^(> )?→ verify:' "$REPO_ROOT/skills/$1/SKILL.md" | sed -n "${2}p" \
    | sed 's/^> //; s/^→ verify: *//; s/^`//; s/`$//'
}

# expect <PASS|FAIL> <label> <skill> <n> — run the verify in the current sandbox.
expect() {
  local want="$1" label="$2" cmd got
  cmd=$(verify_cmd "$3" "$4")
  if [ -z "$cmd" ]; then
    echo "  FAIL $label (no verify line #$4 in $3)"; fail_count=$((fail_count + 1)); return
  fi
  if bash -c "$cmd" >/dev/null 2>&1; then got=PASS; else got=FAIL; fi
  if [ "$got" = "$want" ]; then
    echo "  PASS $label"; pass_count=$((pass_count + 1))
  else
    echo "  FAIL $label (expected $want, got $got)"; fail_count=$((fail_count + 1))
  fi
}

TMP_ROOT=$(mktemp -d)
trap 'rm -rf "$TMP_ROOT"' EXIT

# fresh_consumer <name> — a consumer as init.js leaves it: git repo, scripts/
# linked to the package, and the specs/ dirs init creates.
fresh_consumer() {
  local d="$TMP_ROOT/$1"
  mkdir -p "$d/specs/bugs" "$d/specs/verifications"
  ln -s "$REPO_ROOT/scripts" "$d/scripts"
  git -C "$d" init -q -b main
  git -C "$d" -c user.name=t -c user.email=t@t commit -q --allow-empty -m 'chore: init'
  cd "$d"
}

echo "=== skill verify lines (n–z): fail fresh, pass with artifact ==="

fresh_consumer smoke
expect FAIL "smoke-test fails without a smoke log" smoke-test 1
printf '=== Smoke Test Summary ===\nTotal: 1 | Passed: 0 | Failed: 1\nSmoke test FAILED.\n' \
  > specs/verifications/smoke-2026-01-01T000000Z.log
expect FAIL "smoke-test fails when the smoke log records a failed run" smoke-test 1
touch -t 202601010000 specs/verifications/smoke-2026-01-01T000000Z.log
printf '=== Smoke Test Summary ===\nTotal: 1 | Passed: 1 | Failed: 0\n\nAll checks passed.\n' \
  > specs/verifications/smoke-2026-01-02T000000Z.log
expect PASS "smoke-test passes when the newest smoke log passed" smoke-test 1

fresh_consumer sim
expect FAIL "simulate-agents fails without a SIMULATION report" simulate-agents 1
printf '# Simulation\n## Mock User\nno gaps\n' > specs/SIMULATION-login.md
expect FAIL "simulate-agents fails when the Auditor report is missing" simulate-agents 1
printf '## Auditor\nPASS\n' >> specs/SIMULATION-login.md
expect PASS "simulate-agents passes with both reports" simulate-agents 1

fresh_consumer readme
expect FAIL "write-document fails without README.md" write-document 1
printf '# Demo\n## Install\n## Usage\n' > README.md
expect FAIL "write-document fails on a README with too few sections" write-document 1
printf '## A\n## B\n## C\n## D\n## E\n' >> README.md
expect PASS "write-document passes on a template-complete README" write-document 1

fresh_consumer reset
expect FAIL "reset-baseline fails with untracked files" reset-baseline 1
git stash push -q -u -m reset-baseline
expect PASS "reset-baseline passes after WIP is stashed" reset-baseline 1

fresh_consumer ci
expect FAIL "wire-ci fails without any CI config" wire-ci 2
printf 'stages: [test]\n' > .gitlab-ci.yml
expect PASS "wire-ci accepts a GitLab config (forge-neutral)" wire-ci 2
rm .gitlab-ci.yml && mkdir -p .github/workflows && printf 'name: Test Build Release\n' > .github/workflows/tbr.yml
expect PASS "wire-ci accepts a GitHub workflow" wire-ci 2

fresh_consumer vcs
expect FAIL "survey-context fails before vcs.kind is recorded" survey-context 2
printf 'active_flow: planning\n' > specs/state.yaml
bash scripts/bp-yaml-set.sh specs/state.yaml vcs.kind git >/dev/null 2>&1
expect PASS "survey-context passes once bp-yaml-set wrote vcs.kind" survey-context 2

fresh_consumer plan
expect FAIL "plan-work fails without tasks" plan-work 1
mkdir -p specs/epics
cp -R "$REPO_ROOT/specs/epics/e55-extract-constitution" specs/epics/
expect PASS "plan-work passes on a consistent capsule" plan-work 1
mkdir -p specs/epics/e99-broken
printf 'spec: e99s01.md\ntasks: []\n' > specs/epics/e99-broken/e99s01-tasks.yaml
printf 'active_epic_id: e99\n' > specs/state.yaml
expect FAIL "plan-work runs plan-consistency-check on the active epic (no epic.yaml)" plan-work 1

# publish-package: stub the registry tools; real npm/cargo/pip are never called.
STUB="$TMP_ROOT/stub"
mkdir -p "$STUB"
cat > "$STUB/cargo" <<'SH'
#!/bin/sh
[ "$1 $2" = "search demo" ] && echo 'demo = "1.2.3"    # A demo crate'
SH
cat > "$STUB/npm" <<'SH'
#!/bin/sh
[ "$1 $2" = "view demo@1.0.0" ] && { echo 1.0.0; exit 0; }
exit 1
SH
cat > "$STUB/python3" <<'SH'
#!/bin/sh
[ "$*" = "-m pip index versions demo" ] && echo 'demo (0.1.0)'
SH
chmod +x "$STUB/cargo" "$STUB/npm" "$STUB/python3"
NODE_DIR=$(dirname "$(command -v node)")
SAVED_PATH=$PATH

fresh_consumer pub
PATH="$STUB:/usr/bin:/bin"
expect FAIL "publish-package fails without a manifest" publish-package 1
printf '[package]\nname = "demo"\nversion = "1.2.3"\n' > Cargo.toml
expect PASS "publish-package checks crates.io without npm" publish-package 1
printf '[package]\nname = "demo"\nversion = "1.2.4"\n' > Cargo.toml
expect FAIL "publish-package fails when the crate version is not on crates.io" publish-package 1
rm Cargo.toml
printf '[project]\nname = "demo"\nversion = "0.1.0"\n' > pyproject.toml
expect PASS "publish-package checks PyPI without npm" publish-package 1
rm pyproject.toml
PATH="$STUB:$NODE_DIR:/usr/bin:/bin"
printf '{"name":"demo","version":"1.0.0"}\n' > package.json
expect PASS "publish-package checks npm for package.json" publish-package 1
printf '{"name":"demo","version":"1.0.1"}\n' > package.json
expect FAIL "publish-package fails when the npm version is unpublished" publish-package 1
PATH=$SAVED_PATH

echo ""
echo "Results: $pass_count PASS, $fail_count FAIL"
[ "$fail_count" -eq 0 ]
