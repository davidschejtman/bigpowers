#!/usr/bin/env bash
# story: e45s14
# check-import-boundaries.sh — enforce specs/import-boundaries.json in CI
#
# Checks the project at the logical cwd. Files that resolve outside the project
# (a consumer's scripts/ linked to the bigpowers package) are not the project's
# code and are skipped. Recognized imports: shell `source`/`.`, JS/TS
# `import … from`/`require()`/`import()`, Python `import`/`from … import`.
#
# Rule: { "from": <glob>, "allow": [<glob>…], "deny": [<glob>…] }
#   - a project-local import from a matching file must match `allow` (when the
#     rule has an `allow` list) and must not match `deny`;
#   - a non-local import (a package) only has to avoid `deny`.
#
# Usage:
#   bash scripts/check-import-boundaries.sh              # check the project
#   bash scripts/check-import-boundaries.sh --self-test  # fixture-driven test
set -euo pipefail

PACKAGE_ROOT="$(cd "$(cd "$(dirname "${BASH_SOURCE[0]}")/lib" && pwd -P)/../.." && pwd)"

check_project() {
  local root="$1" boundaries="$1/specs/import-boundaries.json"
  if [[ ! -f "$boundaries" ]]; then
    echo "FAIL: missing $boundaries"
    return 1
  fi
  python3 - "$root" "$boundaries" <<'PY'
import fnmatch, json, os, posixpath, re, sys
from pathlib import Path

root = Path(sys.argv[1])
real_root = root.resolve()
rules = json.loads(Path(sys.argv[2]).read_text(encoding="utf-8")).get("boundaries") or []
if not rules:
    print("IMPORT BOUNDARY FAIL: specs/import-boundaries.json declares 0 rules — "
          "an empty allowlist checks nothing; declare at least one boundary")
    sys.exit(1)

SKIP_DIRS = {".git", "node_modules", ".venv", "venv", "__pycache__", "dist", "build", "target"}
SH_IMPORT = [re.compile(r'^\s*(?:source|\.)\s+["\']?([^"\'\s;]+)')]
JS_IMPORT = [
    re.compile(r'\bfrom\s+["\']([^"\']+)["\']'),
    re.compile(r'\brequire\(\s*["\']([^"\']+)["\']\s*\)'),
    re.compile(r'\bimport\(\s*["\']([^"\']+)["\']\s*\)'),
    re.compile(r'^\s*import\s+["\']([^"\']+)["\']'),
]
PATTERNS = {".sh": SH_IMPORT, ".bash": SH_IMPORT}
PATTERNS.update({s: JS_IMPORT for s in (".js", ".mjs", ".cjs", ".jsx", ".ts", ".mts", ".cts", ".tsx")})
PY_IMPORT = re.compile(r'^\s*(?:from\s+([\w.]+)\s+import\b|import\s+([\w.]+))')

def project_files():
    for dirpath, dirnames, filenames in os.walk(root):
        dirnames[:] = [d for d in dirnames if d not in SKIP_DIRS and not d.startswith(".")]
        for name in filenames:
            path = Path(dirpath) / name
            try:
                path.resolve().relative_to(real_root)
            except ValueError:
                continue  # linked in from outside the project (e.g. the bigpowers package)
            yield path

def imports(path, rel_dir):
    patterns = PATTERNS.get(path.suffix)
    if patterns is None and path.suffix != ".py":
        return
    text = path.read_text(encoding="utf-8", errors="replace")
    for line in text.splitlines():
        if patterns is None:
            m = PY_IMPORT.match(line)
            mod = m and (m.group(1) or m.group(2))
            targets = [mod.replace(".", "/")] if mod and not mod.startswith(".") else []
        else:
            targets = [m.group(1) for p in patterns for m in p.finditer(line)]
        for t in targets:
            if t.startswith("$"):
                continue  # dynamic path, cannot be resolved statically
            if t.startswith("./") or t.startswith("../"):
                t = posixpath.normpath(posixpath.join(rel_dir, t))
            yield t

def is_local(target):
    first = target.split("/", 1)[0]
    return first not in ("", ".", "..") and (root / first).exists()

files = [(p, p.relative_to(root).as_posix()) for p in project_files()]
violations = []
for rule in rules:
    from_pat, allow, deny = rule["from"], rule.get("allow"), rule.get("deny", [])
    matched = 0
    for path, rel in files:
        if not fnmatch.fnmatch(rel, from_pat):
            continue
        matched += 1
        for target in imports(path, posixpath.dirname(rel)):
            if any(fnmatch.fnmatch(target, d) for d in deny):
                violations.append(f"{rel}: forbidden import {target}")
            elif allow is not None and is_local(target) and not any(fnmatch.fnmatch(target, a) for a in allow):
                violations.append(f"{rel}: import {target} not in allowlist for {from_pat}")
    if matched == 0:
        print(f"WARN: rule from={from_pat} matches no project file")

if violations:
    print("IMPORT BOUNDARY FAIL:")
    for v in violations:
        print(f"  {v}")
    sys.exit(1)

print(f"IMPORT BOUNDARIES OK ({len(rules)} rules)")
PY
}

# Fixtures prove: zero rules fail; a consumer's own violating import fails;
# package files linked into the consumer are not checked; a clean project passes.
self_test() {
  SELFTEST_TMP="$(mktemp -d)"
  trap 'rm -rf "$SELFTEST_TMP"' EXIT
  local p="$SELFTEST_TMP/proj"
  mkdir -p "$p/specs" "$p/src/ui" "$p/src/db"
  ln -s "$PACKAGE_ROOT/scripts" "$p/scripts"
  printf 'export const q = 1;\n' > "$p/src/db/query.js"
  printf "import { q } from '../db/query.js';\nimport React from 'react';\n" > "$p/src/ui/view.js"
  printf 'import os\nfrom src.db.query import q\n' > "$p/src/ui/page.py"

  printf '{"version":1,"boundaries":[]}\n' > "$p/specs/import-boundaries.json"
  if check_project "$p" >/dev/null; then
    echo "FAIL: self-test — zero rules passed"; return 1
  fi

  printf '{"boundaries":[{"from":"src/ui/*","allow":["src/ui/*"],"deny":["src/db/*"]}]}\n' \
    > "$p/specs/import-boundaries.json"
  local out
  out=$(check_project "$p") && { echo "FAIL: self-test — ui→db imports were not flagged"; return 1; }
  if ! printf '%s' "$out" | grep -q 'src/ui/view.js: forbidden import src/db/query.js' \
    || ! printf '%s' "$out" | grep -q 'src/ui/page.py: forbidden import src/db/query'; then
    echo "FAIL: self-test — expected JS and Python ui→db violations: $out"; return 1
  fi

  printf '{"boundaries":[{"from":"src/ui/*","allow":["src/*"]},{"from":"scripts/*.sh","allow":[]}]}\n' \
    > "$p/specs/import-boundaries.json"
  out=$(check_project "$p") || { echo "FAIL: self-test — clean project failed: $out"; return 1; }
  if ! printf '%s' "$out" | grep -q 'WARN: rule from=scripts/\*.sh matches no project file'; then
    echo "FAIL: self-test — package-linked scripts/ were checked as project code: $out"; return 1
  fi
  echo "check-import-boundaries: self-test OK"
}

if [[ "${1:-}" == "--self-test" ]]; then
  self_test
  exit 0
fi
check_project "$PWD"
