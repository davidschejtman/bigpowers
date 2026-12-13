---
bug_id: BUG-2026-12-11-cursor-plugin-skill-gate
status: fixed
severity: high
scope: "cursor-plugin"
title: "Cursor plugin skill gate blocks tools after a skill was read and resets on every prompt"
files_changed: "cursor-plugin/hooks/bigpowers.ts, cursor-plugin/README.md, tests/test-cursor-plugin-hook.sh, scripts/lib/golden-suite-gates.sh"
approach: "Replace the read-modify-write JSON turn file with an append-only conversation log; skills last for the conversation, code/state flags stay per prompt"
risk_level: low
commit_message: "fix(cursor): keep skill reads across concurrent hooks and prompts"
fix_evidence: "tests/test-cursor-plugin-hook.sh (red before, green after)"
---

# BUG-2026-12-11-cursor-plugin-skill-gate

## Reproduction

With `/bigpowers on`, a sequence of skills (session-state, then plan-work, then
run-planning) stalls. Cursor hook logs show `preToolUse` denying Shell and Write
with "No bigpowers skill read in this prompt" right after a `postToolUse` for
`skills/session-state/SKILL.md`. The agent re-reads the skill, retries, and often
ends the turn before the planned work.

## Root cause

`cursor-plugin/hooks/bigpowers.ts` kept the turn in one JSON file per
conversation and updated it with read-modify-write:

1. Cursor runs `postToolUse` hooks for parallel tool calls at the same time. Two
   hooks read the file, each adds its data, and the last write wins. A skill read
   recorded by one hook is lost.
2. The file was reset whenever `generation_id` changed, so each new prompt
   ("sim", ".") started with no skill and every tool was blocked again.

## Fix

- Append-only log `$TMPDIR/cursor-bigpowers/<conversation>.log`, one line per
  event. Appends do not overwrite each other.
- `skill <name>` lines count for the whole conversation.
- `code <generation>` / `state <generation>` lines keep the state.yaml follow-up
  per prompt.
- `tests/test-cursor-plugin-hook.sh` covers concurrent reads, the next prompt,
  and the per-prompt follow-up; registered as the `cursor-plugin-hook` gate.
