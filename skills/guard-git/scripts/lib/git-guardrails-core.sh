# shellcheck shell=bash
# Shared guardrail evaluator. Source from block-dangerous-git.sh only.
# Needs GUARD_LIB_DIR: the physical (symlink-resolved) directory of this file.
#
# The verdict comes from git-policy.py (one python start per command that
# mentions git): destructive argv rules from scripts/lib/git-argv.py plus the
# commit/push policy, which applies only to a real `git commit` / `git push`.
# Without python3 (or without git-argv.py) the literal regexes below still
# block the destructive commands; the commit/push policy then needs python3.

# git_guardrails_verdict <command> [cwd]: prints the block reason and returns 0
# when the command is blocked; returns 1 when it is allowed.
git_guardrails_verdict() {
  local command="$1" cwd="${2:-}" out="" rc=0
  case "$command" in *git*) ;; *) return 1 ;; esac
  if command -v python3 >/dev/null 2>&1; then
    if [ -n "$cwd" ]; then
      out=$(python3 "$GUARD_LIB_DIR/git-policy.py" --command "$command" --cwd "$cwd" 2>/dev/null) || rc=$?
    else
      out=$(python3 "$GUARD_LIB_DIR/git-policy.py" --command "$command" 2>/dev/null) || rc=$?
    fi
    case "$rc" in
      0) return 1 ;;
      10) printf '%s' "${out#block: }"; return 0 ;;
    esac
    # rc 3: policy allowed, destructive table missing; anything else: helper
    # failed. Either way fall through to the literal destructive rules.
  fi
  git_guardrails_literal "$command"
}

git_guardrails_literal() {
  local command="$1" reason=""
  if [[ "$command" =~ git[[:space:]]+reset[[:space:]].*--hard ]]; then reason="git reset --hard discards uncommitted work"
  elif [[ "$command" =~ git[[:space:]]+clean[[:space:]].*-[A-Za-z]*f ]]; then reason="git clean -f deletes untracked files"
  elif [[ "$command" =~ git[[:space:]]+branch[[:space:]].*(-D|--delete[[:space:]].*--force) ]]; then reason="git branch -D deletes an unmerged branch"
  elif [[ "$command" =~ git[[:space:]]+(checkout|restore)[[:space:]].*\.[[:space:]]*$ ]]; then reason="git checkout/restore . discards local changes"
  elif [[ "$command" =~ git[[:space:]]+push[[:space:]].*([[:space:]]|^)(-f|--force)([[:space:]]|$) ]]; then reason="force push rewrites remote history"
  fi
  [[ -n "$reason" ]] || return 1
  printf '%s' "$reason"
}
