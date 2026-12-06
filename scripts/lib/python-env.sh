#!/usr/bin/env bash
# story: BUG-2026-07-04-python-interpreter-fragility
# Resolve a Python interpreter that is guaranteed to have PyYAML
# and other requirements.txt dependencies.
# Source this script, then use $PYTHON instead of bare python3.
#
# A candidate is accepted only if it can `import yaml`. Tried in order:
#   1. .venv/bin/python3 in the package's physical root (scripts/ is often a symlink)
#   2. python3 on PATH
#   3. project .venv/bin/python3 (the consumer app's own venv rarely has PyYAML)
# If none can import yaml, fall back to the first runnable one and warn.

resolve_python() {
  local script_dir package_root project_root candidate fallback=""
  script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
  package_root="$(cd "$script_dir/../.." && pwd -P)"
  project_root="${PWD:-$package_root}"
  local package_python="$package_root/.venv/bin/python3"
  local project_python="$project_root/.venv/bin/python3"

  PYTHON=""
  for candidate in "$package_python" python3 "$project_python"; do
    if [ "$candidate" = python3 ]; then
      command -v python3 >/dev/null 2>&1 || continue
    else
      [ -x "$candidate" ] || continue
    fi
    [ -n "$fallback" ] || fallback="$candidate"
    if "$candidate" -c "import yaml" >/dev/null 2>&1; then
      PYTHON="$candidate"
      break
    fi
  done

  if [ -z "$PYTHON" ]; then
    if [ -z "$fallback" ]; then
      echo "python-env: ERROR — no python3 found anywhere" >&2
      echo "  Tried: $package_python, python3 on PATH, $project_python" >&2
      return 1
    fi
    PYTHON="$fallback"
    echo "python-env: WARN — no interpreter with PyYAML; using $PYTHON" >&2
    echo "  Run: node $package_root/bin/init.js" >&2
  fi

  export PYTHON
  echo "python-env: Using $PYTHON" >&2
}

resolve_python
