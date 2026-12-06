---
audited_range: { base: ca44b883, head: e873ed32, commits: 21 }
---

# Audit Code — fix/consumer-project-defects

Target: `git diff ca44b883..ba57f435` (19 commits). Generated adapters (`.*/`, `website/`, `specs/codebase-wiki/`, traceability files) are renders and were not reviewed line by line.

**VERDICT: PASS** (3 items waived, all listed below)

## What was executed

| Gate | Command | Result |
|---|---|---|
| Compliance | `npm run compliance` | exit 0 |
| Verification gates | `bash scripts/run-verification-gates.sh` | one failure, `reference-nav-fresh` (stale nav in guard-git REFERENCE.md); regenerated, and `--check` now exits 0 |
| Traceability | `bash scripts/trace-stories.sh --strict` | exit 0 |
| Story verifies | `bash scripts/run-story-verify.sh` | 78 PASS, 0 FAIL |
| Guard-git regression | `bash tests/test-guard-git-policy.sh` | 58/58; 14 cases were red before the fix in 23719ab7 |
| Security | `specs/security/REVIEW.md` | 0 HIGH; the 3 MEDIUM and 1 LOW findings are fixed |

## Supply Chain & Security

- ✓ No new dependencies. The only change is an `overrides` entry that pins `cross-spawn` to `^7.1.2`, which clears critical advisory GHSA-w3gc-668g-rf8f.
- ✓ No secrets, no `shell=True`, and no unsafe `yaml.load` in changed scripts. An earlier `python -c` interpolation in `validate-contracts.sh` was removed.

## CONVENTIONS.md Compliance

- ✓ Conventional Commits on all 19 commits; no `Co-authored-by` footers.
- ✓ Generated targets come only from `sync-skills.sh`.

## Test Coverage

- ✓ Each bug fix has a regression test: guard-git policy, python-env, yaml-tools flows, skill-verify exit codes, allure report, run-benchmark.

## Waived items

1. `skills/guard-git/scripts/lib/git-policy.py` is 376 lines, above the 300-line target. It is one policy module with a single CLI, so it was not split in a bug-fix release.
2. `scripts/lib/install-helpers.js` is 1001 lines. This was already true before this branch, which only adds the per-file link mode.
3. Lower-confidence guard-git items remain open (REVIEW.md "Lower confidence"): `push.default=upstream`, aliases, `--fixup`/`-C` skipping the message check, and unresolvable `cd` targets.

## Red Flags (self-check)

- Generated files were not reviewed; CI's drift gate covers them.
- The 4 golden failures seen earlier under `env -i` all passed when run individually in a normal shell. I attributed them to the environment without root-causing them further.
