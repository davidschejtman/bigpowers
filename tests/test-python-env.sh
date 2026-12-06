#!/usr/bin/env bash
# story: BUG-2026-07-04-python-interpreter-fragility
# story: respond-review-r1 (A-M2, B10)
# test-python-env.sh — python-env.sh accepts an interpreter only if it can
# `import yaml`, tried in order: package .venv → PATH python3 → project .venv.
# Regression: a consumer app's own .venv (no PyYAML) used to win over a PATH
# python3 that had PyYAML, breaking every YAML script in Python projects.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/bp-python-env-XXXXXX")" && pwd -P)"
trap 'rm -rf "$TMP"' EXIT

mkdir -p "$TMP/pkg/scripts/lib" "$TMP/proj" "$TMP/bin"
cp "$ROOT/scripts/lib/python-env.sh" "$TMP/pkg/scripts/lib/"

# fake_python <path> <yaml-exit>: `-c import yaml` exits <yaml-exit>, all else 0.
fake_python() {
  mkdir -p "$(dirname "$1")"
  printf '#!/bin/sh\ncase "$*" in *"import yaml"*) exit %s;; esac\nexit 0\n' "$2" > "$1"
  chmod +x "$1"
}

fail=0
# expect <label> <pkg-venv> <path-python> <proj-venv> <want>; each arg is
# yes (has yaml), no (lacks yaml) or none (absent).
expect() {
  local label=$1 want=$5 got
  rm -rf "$TMP/pkg/.venv" "$TMP/proj/.venv" "$TMP/bin/python3"
  [ "$2" = none ] || fake_python "$TMP/pkg/.venv/bin/python3" "$([ "$2" = yes ] && echo 0 || echo 1)"
  [ "$3" = none ] || fake_python "$TMP/bin/python3" "$([ "$3" = yes ] && echo 0 || echo 1)"
  [ "$4" = none ] || fake_python "$TMP/proj/.venv/bin/python3" "$([ "$4" = yes ] && echo 0 || echo 1)"
  got=$(cd "$TMP/proj" && PATH="$TMP/bin:/usr/bin:/bin" bash -c \
    'source "$1" 2>/dev/null; printf %s "$PYTHON"' _ "$TMP/pkg/scripts/lib/python-env.sh")
  if [ "$got" = "$want" ]; then
    echo "ok  : $label"
  else
    echo "FAIL: $label — want $want, got $got"
    fail=1
  fi
}

PKG_PY="$TMP/pkg/.venv/bin/python3"
PROJ_PY="$TMP/proj/.venv/bin/python3"
expect "package .venv with yaml wins"                 yes yes yes "$PKG_PY"
expect "PATH python3 with yaml beats project .venv"   none yes no  python3
expect "package .venv without yaml is skipped"        no  yes no  python3
expect "project .venv used when only it has yaml"     no  no  yes "$PROJ_PY"
expect "no yaml anywhere falls back to first runnable" no no  no  "$PKG_PY"

[ "$fail" -eq 0 ] || exit 1
echo "ok  : python-env resolution order holds"
