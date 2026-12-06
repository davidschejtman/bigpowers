#!/usr/bin/env bash
# story: e80s02
# Contract validation runner for validate-contracts skill.
# Modes (auto-detected from the contract's top-level key):
#   sources: → key-set   every reference key must exist in the target
#   schema:  → schema    check the JSON Schema itself, then validate the data in
#                        file: or endpoint: (SKIP when the contract names no data)
#   fields:  → shape     type-check every row of the JSON in file:
# Relative endpoints are joined to $CONTRACTS_BASE_URL; an unreachable endpoint is a FAIL.
# Exit codes: 0 PASS/SKIP, 1 FAIL, 2 usage or unsupported contract.
# Usage: bash scripts/validate-contracts.sh [--shape] <contract.yaml> | --self-test
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
source "$SCRIPT_DIR/lib/python-env.sh"
resolve_python

# expect <exit-code> <output-regex> <contract> [--shape]
expect() {
  local want_rc="$1" want_out="$2" out rc=0
  shift 2
  out=$(bash "$0" "$@" 2>&1) || rc=$?
  if [[ "$rc" != "$want_rc" ]] || ! grep -qE "$want_out" <<<"$out"; then
    echo "FAIL: self-test $* — expected exit $want_rc matching /$want_out/, got exit $rc:"
    echo "$out"
    exit 1
  fi
}

self_test() {
  dir="$(mktemp -d "${TMPDIR:-/tmp}/contracts-selftest.XXXXXX")"
  trap 'rm -rf "$dir"' EXIT

  # key-set
  echo '{"a":1,"b":2,"c":3}' > "$dir/ref.json"
  echo '{"a":1,"b":2}' > "$dir/target.json"
  printf 'sources:\n  reference: %s\n  target: %s\nmode: subset\n' "$dir/ref.json" "$dir/target.json" > "$dir/keyset.yaml"
  expect 1 'FAIL: key-set — 1 keys' "$dir/keyset.yaml"
  echo '{"a":1,"b":2,"c":3}' > "$dir/target.json"
  expect 0 '^PASS: key-set' "$dir/keyset.yaml"

  # shape: optional field may be absent, auto-detected without --shape
  echo '[{"user_id":1,"full_name":"Ann"},{"user_id":2,"full_name":"Bo","created_at":"2026-01-01"}]' > "$dir/rows.json"
  printf 'file: %s\nfields:\n  - name: user_id\n    type: number\n    required: true\n  - name: full_name\n    type: string\n  - name: created_at\n    type: string\n    required: false\n' "$dir/rows.json" > "$dir/shape.yaml"
  expect 0 '^PASS: shape — 3 fields validated, 2 rows OK' "$dir/shape.yaml"
  expect 0 '^PASS: shape' --shape "$dir/shape.yaml"
  printf 'file: %s\nfields:\n  - name: nickname\n    type: string\n' "$dir/rows.json" > "$dir/shape-missing.yaml"
  expect 1 'FAIL: row 1 missing field nickname' "$dir/shape-missing.yaml"
  printf 'file: %s\nfields:\n  - name: user_id\n    type: strng\n' "$dir/rows.json" > "$dir/shape-type.yaml"
  expect 1 "FAIL: field user_id has unknown type 'strng'" "$dir/shape-type.yaml"
  printf 'file: %s\nfields:\n  - name: user_id\n    type: number\n  - name: user_id\n    type: string\n' "$dir/rows.json" > "$dir/shape-dup.yaml"
  expect 1 'FAIL: duplicate shape field name user_id' "$dir/shape-dup.yaml"
  printf 'file: %s\nfields:\n  - name: full_name\n    type: number\n' "$dir/rows.json" > "$dir/shape-wrong.yaml"
  expect 1 'FAIL: field full_name row 1 has type str, expected number' "$dir/shape-wrong.yaml"

  # schema: the schema itself must be valid
  printf 'schema:\n  type: banana\n' > "$dir/schema-type.yaml"
  expect 1 '^FAIL: invalid schema' "$dir/schema-type.yaml"
  printf 'schema:\n  type: object\n  properties: 5\n' > "$dir/schema-props.yaml"
  expect 1 '^FAIL: invalid schema' "$dir/schema-props.yaml"
  # no data → SKIP, never PASS
  printf 'schema:\n  type: object\n  required: [id]\n  properties:\n    id: { type: number }\n' > "$dir/schema-only.yaml"
  expect 0 '^SKIP: schema syntax only' "$dir/schema-only.yaml"
  # file data is validated
  echo '{"id":1}' > "$dir/user.json"
  echo '{"name":"x"}' > "$dir/bad-user.json"
  { echo "file: $dir/user.json"; cat "$dir/schema-only.yaml"; } > "$dir/schema-file.yaml"
  expect 0 '^PASS: schema' "$dir/schema-file.yaml"
  { echo "file: $dir/bad-user.json"; cat "$dir/schema-only.yaml"; } > "$dir/schema-bad.yaml"
  expect 1 '^FAIL: schema .*id' "$dir/schema-bad.yaml"
  # endpoints: unreachable and unresolvable are FAILs
  { echo 'endpoint: http://127.0.0.1:9/api/users'; cat "$dir/schema-only.yaml"; } > "$dir/schema-down.yaml"
  expect 1 '^FAIL: endpoint .* unreachable' "$dir/schema-down.yaml"
  { echo 'endpoint: /api/users'; cat "$dir/schema-only.yaml"; } > "$dir/schema-rel.yaml"
  CONTRACTS_BASE_URL='' expect 1 '^FAIL: .*CONTRACTS_BASE_URL' "$dir/schema-rel.yaml"

  printf 'other: 1\n' > "$dir/unknown.yaml"
  expect 2 '^FAIL: unsupported contract type' "$dir/unknown.yaml"
  echo "validate-contracts: self-test OK"
}

if [[ "${1:-}" == "--self-test" ]]; then
  self_test
  exit 0
fi

MODE=auto
if [[ "${1:-}" == "--shape" ]]; then
  MODE=shape
  shift
fi

CONTRACT="${1:-}"
if [[ -z "$CONTRACT" || ! -f "$CONTRACT" ]]; then
  echo "Usage: bash scripts/validate-contracts.sh [--shape] <contract.yaml> | --self-test"
  exit 2
fi

exec "$PYTHON" - "$MODE" "$CONTRACT" <<'PY'
import json, os, sys, urllib.error, urllib.parse, urllib.request
from pathlib import Path
import yaml

mode, contract_path = sys.argv[1], Path(sys.argv[2])


def fail(msg, code=1):
    print(f"FAIL: {msg}")
    raise SystemExit(code)


def load_json(path, what):
    if not path or not Path(path).is_file():
        fail(f"{what} file is missing: {path}")
    try:
        return json.loads(Path(path).read_text())
    except ValueError as exc:
        fail(f"{what} file {path} is not JSON: {exc}")


try:
    contract = yaml.safe_load(contract_path.read_text())
except yaml.YAMLError as exc:
    fail(f"invalid contract YAML: {exc}")
if not isinstance(contract, dict):
    fail(f"unsupported contract type in {contract_path}", 2)
if mode == "auto":
    mode = next((m for k, m in (("sources", "keyset"), ("schema", "schema"), ("fields", "shape"))
                 if k in contract), None)
    if mode is None:
        fail(f"unsupported contract type in {contract_path}", 2)


def keyset():
    sources = contract.get("sources")
    if not isinstance(sources, dict):
        fail("key-set contract requires sources.reference and sources.target")
    ref = load_json(sources.get("reference"), "reference")
    tgt = load_json(sources.get("target"), "target")
    if not isinstance(ref, dict) or not isinstance(tgt, dict):
        fail("key-set sources must be JSON objects")
    missing = sorted(set(ref) - set(tgt))
    if missing:
        fail(f"key-set — {len(missing)} keys in reference missing from target: {missing}")
    print("PASS: key-set contract")


# JSON Schema primitive types; bool is not a number in JSON Schema.
TYPES = {"string": str, "number": (int, float), "integer": int, "boolean": bool,
         "object": dict, "array": list, "null": type(None)}


def is_type(value, kind):
    if kind in ("number", "integer") and isinstance(value, bool):
        return False
    return isinstance(value, TYPES[kind])


def shape():
    fields = contract.get("fields")
    if not isinstance(fields, list) or not fields:
        fail("shape contract requires a fields list")
    seen = {}
    for field in fields:
        if not isinstance(field, dict) or not field.get("name"):
            fail("each shape field requires a name")
        name, kind = field["name"], field.get("type")
        if name in seen:
            fail(f"duplicate shape field name {name}")
        if kind not in TYPES or kind == "null":
            fail(f"field {name} has unknown type {kind!r} (expected one of string, number, integer, boolean, object, array)")
        seen[name] = (kind, field.get("required", True) is not False)
    rows = load_json(contract.get("file"), "shape contract")
    if isinstance(rows, dict):
        rows = [rows]
    if not isinstance(rows, list):
        fail("shape input must be a JSON object or array")
    for row_no, row in enumerate(rows, 1):
        if not isinstance(row, dict):
            fail(f"row {row_no} is not an object")
        for name, (kind, required) in seen.items():
            if row.get(name) is None and not required:
                continue
            if name not in row:
                fail(f"row {row_no} missing field {name}")
            if not is_type(row[name], kind):
                fail(f"field {name} row {row_no} has type {type(row[name]).__name__}, expected {kind}")
    print(f"PASS: shape — {len(seen)} fields validated, {len(rows)} rows OK")


def check_schema_builtin(schema, path="schema"):
    """Structural check of the keywords the built-in validator understands."""
    if not isinstance(schema, dict):
        return f"{path} must be an object"
    kind = schema.get("type")
    kinds = kind if isinstance(kind, list) else [kind] if kind is not None else []
    bad = [k for k in kinds if k not in TYPES]
    if bad:
        return f"{path}.type {bad[0]!r} is not a JSON Schema type"
    props = schema.get("properties", {})
    if not isinstance(props, dict):
        return f"{path}.properties must be an object"
    req = schema.get("required", [])
    if not isinstance(req, list) or not all(isinstance(r, str) for r in req):
        return f"{path}.required must be a list of strings"
    if "enum" in schema and not isinstance(schema["enum"], list):
        return f"{path}.enum must be a list"
    for name, sub in props.items():
        err = check_schema_builtin(sub, f"{path}.properties.{name}")
        if err:
            return err
    if "items" in schema:
        return check_schema_builtin(schema["items"], f"{path}.items")
    return None


def validate_builtin(schema, value, path="$"):
    kind = schema.get("type")
    kinds = kind if isinstance(kind, list) else [kind] if kind is not None else []
    if kinds and not any(is_type(value, k) for k in kinds):
        return f"{path} has type {type(value).__name__}, expected {kind}"
    if "enum" in schema and value not in schema["enum"]:
        return f"{path} value {value!r} not in enum {schema['enum']}"
    if isinstance(value, dict):
        for name in schema.get("required", []):
            if name not in value:
                return f"{path} missing required property {name!r}"
        for name, sub in schema.get("properties", {}).items():
            if name in value:
                err = validate_builtin(sub, value[name], f"{path}.{name}")
                if err:
                    return err
    if isinstance(value, list) and "items" in schema:
        for i, item in enumerate(value):
            err = validate_builtin(schema["items"], item, f"{path}[{i}]")
            if err:
                return err
    return None


def fetch(endpoint):
    url = endpoint
    if not urllib.parse.urlparse(endpoint).scheme:
        base = os.environ.get("CONTRACTS_BASE_URL", "")
        if not base:
            fail(f"endpoint {endpoint} is relative; set CONTRACTS_BASE_URL to the service under test")
        url = base.rstrip("/") + "/" + endpoint.lstrip("/")
    req = urllib.request.Request(url, method=str(contract.get("method", "GET")).upper())
    try:
        with urllib.request.urlopen(req, timeout=10) as resp:
            body = resp.read()
    except (urllib.error.URLError, OSError) as exc:
        fail(f"endpoint {url} unreachable: {exc}")
    try:
        return url, json.loads(body)
    except ValueError as exc:
        fail(f"endpoint {url} did not return JSON: {exc}")


def schema_mode():
    schema = contract.get("schema")
    try:
        import jsonschema
    except ImportError:
        jsonschema = None
    if jsonschema:
        cls = jsonschema.validators.validator_for(schema if isinstance(schema, dict) else {})
        try:
            cls.check_schema(schema)
        except jsonschema.exceptions.SchemaError as exc:
            fail(f"invalid schema: {exc.message}")
        validate = lambda value: next((e.message for e in cls(schema).iter_errors(value)), None)
    else:
        err = check_schema_builtin(schema)
        if err:
            fail(f"invalid schema: {err}")
        validate = lambda value: validate_builtin(schema, value)
    if contract.get("file"):
        source, data = contract["file"], load_json(contract["file"], "schema data")
    elif contract.get("endpoint"):
        source, data = fetch(str(contract["endpoint"]))
    else:
        print("SKIP: schema syntax only — no data validated (add file: or endpoint:)")
        return
    err = validate(data)
    if err:
        fail(f"schema — {source}: {err}")
    print(f"PASS: schema contract — {source} conforms")


{"keyset": keyset, "shape": shape, "schema": schema_mode}[mode]()
PY
