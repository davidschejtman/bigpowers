# bigpowers Cursor plugin

Cursor plugin that brings the bigpowers lifecycle gates of the omp extension to the Cursor Agents window, plus a tools-first reminder.

## What it does

- **Rule `tools-first`** (always applied) and **hook `tools.sh`** (`beforeSubmitPrompt`, registered in `~/.cursor/hooks.json`, see Install): every prompt reminds the agent to check the available tools, MCP servers, skills and subagents and pick the best fit.
- **Hook `bigpowers.ts`**, off by default, enabled per project:
  - injects the detected phase, epic, story and next skill from `specs/`;
  - blocks Shell and project writes until a bigpowers skill is read in the conversation (a skill read once stays valid for the next prompts);
  - before Build, only `specs/` and root `CLAUDE.md`, `AGENTS.md`, `CONVENTIONS.md` may change;
  - from Build on, code does not change on `main`/`master`;
  - runs the package `hooks/pre-tool-use.sh` for git commands and file edits;
  - asks once for a `specs/state.yaml` update when code changed without it.

## Requirements

- `bun` on `PATH`.
- The bigpowers package installed. The hook looks for it in `BIGPOWERS_HOME`, then `~/.pi/agent/git/github.com/davidschejtman/bigpowers`, `~/.pi/agent/npm/node_modules/bigpowers`, `~/dev/bigpowers`.

## Install

Cursor loads local plugins only from real folders inside `~/.cursor/plugins/local` (symlinks to other places are skipped), so copy it:

```bash
rm -rf ~/.cursor/plugins/local/bigpowers
cp -R cursor-plugin ~/.cursor/plugins/local/bigpowers
```

Add `tools.sh` to `beforeSubmitPrompt` in `~/.cursor/hooks.json`:

```json
{
  "command": "[ ! -f \"$HOME/.cursor/plugins/local/bigpowers/hooks/tools.sh\" ] || sh \"$HOME/.cursor/plugins/local/bigpowers/hooks/tools.sh\"",
  "timeout": 5
}
```

It is registered there, not in the plugin `hooks/hooks.json`, because Cursor drops all plugin hooks when it fails to fetch the plugin list from its server (for example after a network drop) and does not restore them until the window reloads. Hooks in `~/.cursor/hooks.json` keep running.

Then run **Developer: Reload Window** and confirm the rule and hooks under **Customize**. Run the same two commands again after updating the repo.

## Use

In the Agents chat, with a project folder open:

- `/bigpowers on` — enable for this project (all its worktrees)
- `/bigpowers off` — disable
- `/bigpowers` or `/bigpowers status` — show state and phase

The message is answered by the hook and never sent to the model. From a terminal: `bun ~/.cursor/plugins/local/bigpowers/hooks/bigpowers.ts on|off|status [dir]`.

State lives in `~/.cursor/bigpowers-state.json`, separate from omp's `~/.omp/agent/bigpowers-state.json`.

## Maintenance

`hooks/phase.ts` is a copy of the phase detection and path heuristics in the omp extension `~/.omp/agent/extensions/bigpowers.ts`. Change both when the rules change.
