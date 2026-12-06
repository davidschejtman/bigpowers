#!/usr/bin/env bash
# story: e28s04
# build-skill-index.sh — lexical index for search-skills
#
# Skills are read from the bigpowers package (physical root); the index is
# written into the project at the logical cwd. Scripts are linked into
# consumers, which have no skills/ of their own.
#
# Usage:
#   bash scripts/build-skill-index.sh              # write specs/SKILL-SEARCH-INDEX_LATEST.md
#   bash scripts/build-skill-index.sh --self-test  # build from a throwaway consumer
set -euo pipefail
PACKAGE_ROOT="$(cd "$(cd "$(dirname "${BASH_SOURCE[0]}")/lib" && pwd -P)/../.." && pwd)"
source "$PACKAGE_ROOT/scripts/lib/skill-common.sh"

build_index() {
  local out="$PWD/specs/SKILL-SEARCH-INDEX_LATEST.md" skill_md name model desc
  mkdir -p "$(dirname "$out")"
  { echo "# Skill Search Index (auto-generated)"; echo ""; echo "Regenerate: \`bash scripts/build-skill-index.sh\`"; echo ""; echo "| name | model | description |"; echo "|------|-------|-------------|"
    for skill_md in "$PACKAGE_ROOT"/skills/*/SKILL.md; do
      parse_frontmatter "$skill_md" || continue
      name="$_PF_NAME"; model="${_PF_MODEL:-sonnet}"
      desc=$(echo "$_PF_DESCRIPTION" | sed 's/|/\\|/g' | LC_ALL=C head -c 200)
      [[ -z "$name" ]] && continue
      echo "| $name | $model | $desc |"
    done
  } > "$out"
  echo "build-skill-index: wrote $out"
}

# A consumer whose scripts/ links to the package must get a populated index in
# its own specs/, and the package must not be written. Regression for the
# header-only index built from the consumer's (absent) skills/ (B5).
self_test() {
  SELFTEST_TMP="$(mktemp -d)"
  trap 'rm -rf "$SELFTEST_TMP"' EXIT
  ln -s "$PACKAGE_ROOT/scripts" "$SELFTEST_TMP/scripts"
  (cd "$SELFTEST_TMP" && bash scripts/build-skill-index.sh >/dev/null)
  local index="$SELFTEST_TMP/specs/SKILL-SEARCH-INDEX_LATEST.md" rows
  rows=$(( $(grep -c '^| ' "$index") - 1 ))
  if ! grep -q '^| search-skills |' "$index"; then
    echo "FAIL: self-test — consumer index lacks package skills ($rows rows)"; return 1
  fi
  echo "build-skill-index: self-test OK ($rows skills indexed into the consumer)"
}

if [[ "${1:-}" == "--self-test" ]]; then
  self_test
  exit 0
fi
build_index
