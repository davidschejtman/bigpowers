#!/usr/bin/env bash
# story: BUG-2026-07-04-python-interpreter-fragility
# Resolve a Python interpreter that is guaranteed to have PyYAML
# and other requirements.txt dependencies.
# Source this script, then use $PYTHON instead of bare python3.
#
# Resolution order:
#   1. .venv/bin/python3 in the package's physical root (scripts/ is often a symlink)
#   2. project .venv/bin/python3
#   3. python3 on PATH

resolve_python() {
  local script_dir package_root project_root
  script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
  package_root="$(cd "$script_dir/../.." && pwd -P)"
  project_root="${PWD:-$package_root}"
  local package_python="$package_root/.venv/bin/python3"
  local project_python="$project_root/.venv/bin/python3"

  if [ -x "$package_python" ]; then
    PYTHON="$package_python"
  elif [ -x "$project_python" ]; then
    PYTHON="$project_python"
  elif command -v python3 >/dev/null 2>&1; then
    PYTHON="python3"
  else
    echo "python-env: ERROR — no python3 found anywhere" >&2
    echo "  Tried: $package_python, $project_python, python3 on PATH" >&2
    return 1
  fi

  if ! "$PYTHON" -c "import yaml" 2>/dev/null; then
    echo "python-env: WARN — $PYTHON lacks PyYAML" >&2
    echo "  Run: node $package_root/bin/init.js" >&2
  fi

  export PYTHON
  echo "python-env: Using $PYTHON" >&2
}

resolve_python
