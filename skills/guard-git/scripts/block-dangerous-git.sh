#!/usr/bin/env bash
# Blocks dangerous git commands for Claude Code, Cursor, and Gemini CLI hooks.
# Requires jq on PATH.
# GIT_GUARDRAILS_MODE: claude (default) | cursor | gemini
#   claude/cursor: stderr message, exit 2 on block, exit 0 on allow
#   gemini: JSON with decision on stdout, exit 0 always (allow or deny)

set -euo pipefail
# Resolve the hook through symlinks (~/.claude/hooks/block-dangerous-git.sh is a
# link into the package) so lib/ and scripts/lib/git-argv.py are found from the
# physical location. readlink without -f: bash 3.2 / macOS compatible.
SELF="${BASH_SOURCE[0]}"
while [ -L "$SELF" ]; do
  LINK="$(readlink "$SELF")"
  case "$LINK" in
    /*) SELF="$LINK" ;;
    *) SELF="$(dirname "$SELF")/$LINK" ;;
  esac
done
GUARD_LIB_DIR="$(cd "$(dirname "$SELF")/lib" && pwd -P)"
# shellcheck source=lib/git-guardrails-core.sh
. "$GUARD_LIB_DIR/git-guardrails-core.sh"

INPUT=$(cat)
COMMAND=$(echo "$INPUT" | jq -r '.command // .tool_input.command // empty')
HOOK_CWD=$(echo "$INPUT" | jq -r '.cwd // .tool_input.cwd // empty')
MODE="${GIT_GUARDRAILS_MODE:-claude}"

if [ -z "$COMMAND" ]; then
  if [ "$MODE" = "gemini" ]; then
    echo '{"decision":"allow"}'
  fi
  exit 0
fi

REASON=""
if VERDICT=$(git_guardrails_verdict "$COMMAND" "$HOOK_CWD"); then
  REASON="BLOCKED: '$COMMAND' — $VERDICT"
fi

if [ -n "$REASON" ]; then
  case "$MODE" in
    gemini)
      jq -nc --arg reason "$REASON" '{decision: "deny", reason: $reason}'
      exit 0
      ;;
    claude|cursor|*)
      echo "$REASON" >&2
      exit 2
      ;;
  esac
fi
if [ "$MODE" = "gemini" ]; then
  echo '{"decision":"allow"}'
fi
exit 0
