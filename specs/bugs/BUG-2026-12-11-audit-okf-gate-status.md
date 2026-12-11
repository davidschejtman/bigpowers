---
bug_id: BUG-2026-12-11-audit-okf-gate-status
status: fixed
severity: medium
scope: "verification gates"
title: "audit-compliance writes gate_status pass-warn, which the OKF validator rejects"
files_changed: "scripts/lib/audit-compliance-report.sh, tests/test-audit-okf-report.sh, scripts/lib/golden-suite-gates.sh"
approach: "Write the OKF enum value concerns for the thin-margin band (94-96%); keep exit 0 and the terminal warning"
risk_level: low
commit_message: "fix(gates): write OKF gate_status concerns for the thin-margin audit band"
fix_evidence: "tests/test-audit-okf-report.sh (red before, green after)"
---

# BUG-2026-12-11-audit-okf-gate-status

## Reproduction

With a compliance score between 94% and 96%, `npm run compliance` writes
`specs/verifications/reports/audit-<date>.okf.md` with `gate_status: "pass-warn"`.
The `okf-bundles` gate in `scripts/run-verification-gates.sh` then fails:
`invalid gate_status 'pass-warn' — must be pass|fail|concerns|waived`.

## Root cause

`audit_gate_status` in `scripts/lib/audit-compliance-report.sh` added a
`pass-warn` band, but the OKF schema (`docs/references/okf.md`) and
`scripts/lib/validate-okf-kinds.sh` allow only `pass`, `fail`, `concerns` and
`waived`. No test fed the audit report into the validator.

## Fix

- Emit `concerns` for the 94–96% band. Exit code and terminal warning are unchanged.
- `tests/test-audit-okf-report.sh` writes a report for each band and validates it.
- Register the test as the `audit-okf-report` golden gate.

## Related environment note

On macOS, `/bin/bash` is 3.2 (no `mapfile`, no `globstar`), and PyYAML may be
missing from the default `python3`. Several gates fail for that reason only.
Run the gates with bash 5 (`brew install bash`) and a Python that has PyYAML.
