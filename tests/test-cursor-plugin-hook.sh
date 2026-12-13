#!/usr/bin/env bash
# test-cursor-plugin-hook.sh — the Cursor plugin skill gate must survive concurrent hooks and new prompts.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
HOOK="$ROOT/cursor-plugin/hooks/bigpowers.ts"
command -v bun >/dev/null || { echo "skip: bun not installed"; exit 0; }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home" TMPDIR="$TMP/run" BIGPOWERS_HOME="$ROOT"
mkdir -p "$HOME" "$TMPDIR" "$TMP/proj/specs"
printf 'project_cycle:\n  current_phase: 4\n' > "$TMP/proj/specs/state.yaml"
git -C "$TMP/proj" init -q -b feat/x
PROJ="$(cd "$TMP/proj" && pwd -P)"
bun "$HOOK" on "$PROJ" >/dev/null
SKILL="$ROOT/skills/session-state/SKILL.md"
fail=0

event() { # event <name> <generation> <tool> <field> <value>
  printf '{"hook_event_name":"%s","conversation_id":"c1","generation_id":"%s","workspace_roots":["%s"],"tool_name":"%s","tool_input":{"%s":"%s"}}' \
    "$1" "$2" "$PROJ" "$3" "$4" "$5" | bun "$HOOK"
}

expect_allow() { # expect_allow <label> <json>
  if grep -q '"allow"' <<<"$2"; then echo "ok  : $1"; else echo "FAIL: $1 -> $2"; fail=1; fi
}

# Two concurrent postToolUse reads (skill + another file) must not drop the skill.
event postToolUse g1 Read file_path "$SKILL" >/dev/null &
event postToolUse g1 Read file_path "$PROJ/specs/state.yaml" >/dev/null &
wait
expect_allow "write after concurrent reads" "$(event preToolUse g1 Write file_path "$PROJ/specs/state.yaml")"

# A new prompt in the same conversation keeps the skill already read.
expect_allow "shell on next prompt" "$(event preToolUse g2 Shell command "ls")"

# Code changed in g2 without state.yaml: stop asks once; a fresh prompt g3 does not inherit it.
event postToolUse g2 Write file_path "$PROJ/app.py" >/dev/null
stop() { printf '{"hook_event_name":"stop","conversation_id":"c1","generation_id":"%s","workspace_roots":["%s"],"status":"completed","loop_count":0}' "$1" "$PROJ" | bun "$HOOK"; }
if grep -q followup_message <<<"$(stop g2)"; then echo "ok  : stop follow-up on code change"; else echo "FAIL: no follow-up for g2"; fail=1; fi
if grep -q followup_message <<<"$(stop g3)"; then echo "FAIL: g3 inherited g2 code change"; fail=1; else echo "ok  : new prompt starts clean"; fi

exit "$fail"
