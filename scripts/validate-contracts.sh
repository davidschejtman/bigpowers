#!/usr/bin/env bash
# story: e80s02
# Contract validation runner for validate-contracts skill.
# Supports key-set mode, schema syntax checks, and shape validation for JSON exports.
# Usage: bash scripts/validate-contracts.sh [--shape] <contract.yaml> [--self-test]
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
PACKAGE_ROOT="$(cd "$(cd "$SCRIPT_DIR/lib" && pwd -P)/../.." && pwd)"
REPO_ROOT="$(pwd -P)"
source "$SCRIPT_DIR/lib/python-env.sh"
resolve_python
WORK_ROOT="${PWD:-$REPO_ROOT}"
self_test() {
  local dir="$WORK_ROOT/specs/verifications/fixtures/contracts-selftest"
  mkdir -p "$dir"
  echo '{"a":1,"b":2,"c":3}' > "$dir/ref.json"
  echo '{"a":1,"b":2}' > "$dir/target.json"
  cat > "$dir/keyset.yaml" <<YAML
sources:
  reference: specs/verifications/fixtures/contracts-selftest/ref.json
  target: specs/verifications/fixtures/contracts-selftest/target.json
mode: subset
YAML
  if bash "$0" "$dir/keyset.yaml"; then
    echo "FAIL: expected divergence on missing key c"
    exit 1
  fi
  echo '{"a":1,"b":2,"c":3}' > "$dir/target.json"
  bash "$0" "$dir/keyset.yaml"
  echo "validate-contracts: self-test OK"
}

if [[ "${1:-}" == "--self-test" ]]; then
  self_test
  exit 0
fi

SHAPE_MODE=false
if [[ "${1:-}" == "--shape" ]]; then
  SHAPE_MODE=true
  shift
fi

CONTRACT="${1:-}"
if [[ -z "$CONTRACT" || ! -f "$CONTRACT" ]]; then
  echo "Usage: bash scripts/validate-contracts.sh [--shape] <contract.yaml>"
  exit 2
fi

if [[ "$SHAPE_MODE" == true ]]; then
  "$PYTHON" - "$CONTRACT" <<'PY'
import json, sys
from pathlib import Path
import yaml

contract_path = Path(sys.argv[1])
try:
    contract = yaml.safe_load(contract_path.read_text())
except Exception as exc:
    print(f"FAIL: invalid contract YAML: {exc}")
    raise SystemExit(1)
if not isinstance(contract, dict) or not isinstance(contract.get("fields"), list):
    print("FAIL: shape contract requires a fields list")
    raise SystemExit(1)
source = contract.get("file")
if not source or not Path(source).is_file():
    print("FAIL: shape contract file is missing")
    raise SystemExit(1)
try:
    rows = json.loads(Path(source).read_text())
except Exception as exc:
    print(f"FAIL: shape input is not JSON: {exc}")
    raise SystemExit(1)
if isinstance(rows, dict):
    rows = [rows]
if not isinstance(rows, list):
    print("FAIL: shape input must be a JSON object or array")
    raise SystemExit(1)
expected = {field.get("name"): field.get("type") for field in contract["fields"]
            if isinstance(field, dict) and field.get("name")}
if len(expected) != len(contract["fields"]):
    print("FAIL: each shape field requires a name")
    raise SystemExit(1)
checks = {"string": str, "number": (int, float), "integer": int,
          "boolean": bool, "object": dict, "array": list}
for row_no, row in enumerate(rows, 1):
    if not isinstance(row, dict):
        print(f"FAIL: row {row_no} is not an object")
        raise SystemExit(1)
    for name, kind in expected.items():
        if name not in row:
            print(f"FAIL: row {row_no} missing field {name}")
            raise SystemExit(1)
        if kind in checks and (not isinstance(row[name], checks[kind])
                               or kind in ("number", "integer") and isinstance(row[name], bool)):
            print(f"FAIL: field {name} row {row_no} has type {type(row[name]).__name__}, expected {kind}")
            raise SystemExit(1)
print(f"PASS: shape — {len(expected)} fields validated, {len(rows)} rows OK")
PY
  exit $?
fi

if grep -q '^sources:' "$CONTRACT"; then
  REF=$(grep 'reference:' "$CONTRACT" | head -1 | awk '{print $2}')
  TGT=$(grep 'target:' "$CONTRACT" | head -1 | awk '{print $2}')
  [[ -f "$REF" && -f "$TGT" ]] || { echo "FAIL: missing source files"; exit 1; }
  REF_KEYS=$("$PYTHON" -c "import json; print('\n'.join(sorted(json.load(open('$REF')).keys())))")
  TGT_KEYS=$("$PYTHON" -c "import json; print('\n'.join(sorted(json.load(open('$TGT')).keys())))")
  MISSING=$(comm -23 <(echo "$REF_KEYS") <(echo "$TGT_KEYS") | wc -l | tr -d ' ')
  if [[ "$MISSING" -gt 0 ]]; then
    echo "FAIL: key-set — $MISSING keys in reference missing from target"
    exit 1
  fi
  echo "PASS: key-set contract"
  exit 0
fi

if grep -q '^schema:' "$CONTRACT"; then
  "$PYTHON" - "$CONTRACT" <<'PY'
import sys
from pathlib import Path
import yaml

try:
    contract = yaml.safe_load(Path(sys.argv[1]).read_text())
except Exception as exc:
    print(f"FAIL: invalid contract YAML: {exc}")
    raise SystemExit(1)
schema = contract.get("schema") if isinstance(contract, dict) else None
if not isinstance(schema, dict) or not isinstance(schema.get("type"), str):
    print("FAIL: schema contract requires schema.type")
    raise SystemExit(1)
print("PASS: schema contract")
PY
  exit $?
fi

echo "FAIL: unsupported contract type in $CONTRACT"
exit 2
