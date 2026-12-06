# Shared guardrail evaluator. Source from block-dangerous-git.sh only.

GIT_GUARDRAILS_PATTERNS=(
  "git reset --hard"
  "git clean -f"
  "git branch -D"
  "git checkout ."
  "git restore ."
  "git push --force"
  "git push +refspec"
)

git_guardrails_first_match() {
  local command="$1" reason=""
  local parser="${SCRIPT_DIR}/../../../scripts/lib/git-argv.py"
  if [[ -f "$parser" ]] && reason=$(python3 "$parser" --command "$command" 2>/dev/null); then
    [[ "$reason" == block:* ]] && { printf '%s' "${reason#block: }"; return 0; }
  else
    if [[ "$command" =~ git[[:space:]]+reset[[:space:]].*--hard ]]; then reason="git reset --hard discards uncommitted work"
    elif [[ "$command" =~ git[[:space:]]+clean[[:space:]].*-[A-Za-z]*f ]]; then reason="git clean -f deletes untracked files"
    elif [[ "$command" =~ git[[:space:]]+branch[[:space:]].*(-D|--delete[[:space:]].*--force) ]]; then reason="git branch -D deletes an unmerged branch"
    elif [[ "$command" =~ git[[:space:]]+(checkout|restore)[[:space:]].*\.[[:space:]]*$ ]]; then reason="git checkout/restore . discards local changes"
    elif [[ "$command" =~ git[[:space:]]+push[[:space:]].*([[:space:]]|^)(-f|--force)([[:space:]]|$) ]]; then reason="force push rewrites remote history"
    fi
    [[ -n "$reason" ]] && { printf '%s' "$reason"; return 0; }
  fi
  return 1
}

git_guardrails_policy_match() {
  local command="$1" branch=""
  [[ "${GIT_BIGPOWERS_LAND:-}" == "1" ]] && return 1
  branch=$(git symbolic-ref --quiet --short HEAD 2>/dev/null || true)
  if [[ "$command" =~ (^|[[:space:]])git[[:space:]]+commit([[:space:]]|$) ]] &&
     [[ "$branch" == main || "$branch" == master ]]; then
    printf "Direct commits to protected branch '%s' are forbidden" "$branch"; return 0
  fi
  if [[ "$command" =~ (^|[[:space:]])git[[:space:]]+push([[:space:]]|$) ]] &&
     [[ "$command" =~ (^|[[:space:]])(main|master)([[:space:]]|$) ]]; then
    printf "Direct pushes to protected branch are forbidden"; return 0
  fi
    local message conventional
    message=$(printf '%s' "$command" | sed -nE 's/.*-m[[:space:]]+"([^"]*)".*/\1/p')
    conventional='^(feat|fix|docs|style|refactor|perf|test|build|ci|chore|revert)(\([^)]*\))?!?:[[:space:]].+'
    if [[ -n "$message" ]] && ! [[ "$message" =~ $conventional ]]; then
      printf "Commit message must follow Conventional Commits"; return 0
    fi
    if [[ "$command" =~ (sk-|ghp_|gho_|AKIA|xoxb-|-----BEGIN) ]] ||
       git diff --cached --binary 2>/dev/null | grep -qE 'sk-|ghp_|gho_|AKIA|xoxb-|-----BEGIN'; then
      printf "Commit contains a likely secret"; return 0
    fi
  return 1
}
