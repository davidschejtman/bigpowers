#!/usr/bin/env bash
# story: e45s02
# test-audit-okf-report.sh — the audit OKF report must pass the OKF validator
# for every score band (fail, thin-margin warn, pass).
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=../scripts/lib/audit-compliance-report.sh
source "$ROOT/scripts/lib/audit-compliance-report.sh"

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
fail=0

check_band() {
  local pass="$1" failed="$2" want="$3" file got
  TOTAL_GLOBAL_PASS="$pass" TOTAL_GLOBAL_FAIL="$failed" TOTAL_GLOBAL_WAIVED=0
  (cd "$TMP" && audit_write_okf_report >/dev/null)
  file="$(ls "$TMP"/specs/verifications/reports/audit-*.okf.md)"
  got="$(grep '^gate_status:' "$file" | tr -d '" ' | cut -d: -f2)"
  if [ "$got" != "$want" ]; then
    echo "FAIL: score band $pass/$((pass + failed)) wrote gate_status '$got', want '$want'"
    fail=1
  elif ! bash "$ROOT/scripts/validate-okf.sh" --bundle "$file" >/dev/null 2>&1; then
    echo "FAIL: gate_status '$got' rejected by validate-okf.sh"
    fail=1
  else
    echo "ok  : $pass/$((pass + failed)) -> gate_status '$got' is valid"
  fi
  rm -f "$file"
}

check_band 90 10 fail
check_band 96 4 concerns
check_band 99 1 pass

exit "$fail"
