---
name: guard-git
model: haiku
effort: standard
description: Block dangerous git commands (push, force push, reset --hard, clean, checkout/restore .) and enforce Conventional Commits & Branch Protection before an AI agent runs them. Installs hook scripts for Claude Code, Cursor, Cursor CLI, and Gemini CLI; documents Google Antigravity Terminal deny lists. Use when the user wants git safety hooks, to block git push or destructive git in agents, or to mirror the same policy across AI coding tools.
---

# Guard Git
> **HARD GATE** — **HARD GATE** — Before committing, verify: branch is not main/master, author is correct, git user is configured. Bad commits are hard to fix.


Installs a shared hook that blocks destructive git operations and enforces workflow discipline. **Requires `jq` on the agent's PATH** when the hook runs.

## What gets blocked/enforced

- **Safety**: force push (`-f`, `--force`, `+refspec`), `reset` with `--hard`, `clean` with any `-f*`, `checkout`/`restore` that discard work (`-f`, `.` pathspec). `branch -D` is allowed: squash-landed branches never count as merged.
- **Argv, not substrings**: the hook tokenizes each command, strips git's global options (`-C <path>`, `-c k=v`, `--no-pager`, `--git-dir=…`) and judges the `(subcommand, arguments)` pair — so `git -C repo reset -q --hard` is blocked, while `git push --force-with-lease` is allowed. Rules live in `scripts/lib/git-argv.py`, mirrored in `extensions/omp-hooks.ts`; `scripts/test-guard-git-normalize.sh` fails if the two disagree.
- **Discipline**: Blocks direct commits on protected branches (`main`, `master`) and pushes whose destination is one (`origin main`, `HEAD:main`, `x:refs/heads/master`, `heads/main`, wildcard refspecs, `--all`/`--mirror`, or a bare `git push` / `origin HEAD` while on `main`), unless `GIT_BIGPOWERS_LAND=1` (set only by `scripts/land-branch.sh`). The branch is read where the git call actually runs: after `cd <dir>`, `-C`, `--git-dir`/`--work-tree` and `GIT_DIR=`/`GIT_WORK_TREE=`; `git` after `{`, `!`, `then`, `do` or a wrapper (`timeout`, `nice`, `env -u X`) is judged too.
- **Allows**: `git push origin <feature-branch>` for backup/CI; solo land push to `main` only inside `land-branch.sh`.
- **Standardization**: Enforces [Conventional Commits](https://www.conventionalcommits.org/) on the subject of every `git commit` message (`-m "…"`, `-m '…'`, `-m'…'`, `-am …`, `--message=…`, `-F file`).
- **Secrets**: Blocks a commit when an added line of the staged diff (or the message) holds a secret token — anchored patterns for `sk-…`, `ghp_…`/`gho_…`, `AKIA…`, `xoxb-…`, `-----BEGIN … PRIVATE KEY-----` — see [REFERENCE.md](REFERENCE.md).
- **Scope**: the commit/push policy only judges `git` in command position (start of a command, after `;`/`&&`/`|`/newline, after `VAR=x` or `env`). `echo git commit`, `git stash -m`, `git tag -m`, `python3 -m` and file names like `task-list` are never blocked. Policy lives in `skills/guard-git/scripts/lib/git-policy.py` (needs `python3`; without it only the destructive rules apply); regression test: `bash tests/test-guard-git-policy.sh`.

## Quick start

1. **Scope**: ask project-only vs global (paths differ per product).
2. **Write the hook bundle** from [REFERENCE.md](REFERENCE.md) into the client's hooks directory.
3. **Run `chmod +x`** on `pre-tool-use.sh`.
4. **Merge** the hook snippet from [REFERENCE.md](REFERENCE.md) into the right settings file — do not wipe unrelated keys.
5. **Verify** with the tests in [REFERENCE.md](REFERENCE.md).

| Client | Mechanism | Config |
|--------|-----------|--------|
| Claude Code | `PreToolUse` (Bash) | `.claude/settings.json` or `~/.claude/settings.json` |
| Cursor / Cursor CLI | `beforeShellExecution` | `.cursor/hooks.json` or `~/.cursor/hooks.json` |
| Gemini CLI | `BeforeTool` + `run_shell_command` | `.gemini/settings.json` or `~/.gemini/settings.json` |
| Google Antigravity | Built-in Terminal **Deny list** | Settings UI (no shell hook) |

**Modes (env on the hook command):** `GIT_GUARDRAILS_MODE` is `claude` (default) or `cursor` → stderr + exit `2` on block. Set `gemini` for Gemini CLI → JSON `decision` on stdout.

## Customization

The rule table lives in `scripts/lib/git-argv.py` (shell hooks) and is mirrored in `extensions/omp-hooks.ts`. Add a rule to both and a row to `specs/verifications/fixtures/guard-git-normalize.yaml`.

The TS side is judged through `evaluateBashCall()` — the single pure function the `tool_call` handler calls — so the fixture covers **every** rule (destructive argv, protected-branch push, Conventional Commits), not just the argv table. The gate (`bash scripts/test-guard-git-normalize.sh`) runs both implementations with `GIT_BIGPOWERS_LAND` unset and fails if they disagree, so a verdict can never depend on the developer's shell.

Protected-branch rules answer differently on `main` than on a feature branch, so a row that touches commit/push semantics states its `branch:` and both sides are run in it (the shell hook in a throwaway repo checked out on that branch). A row without `branch:` is judged on a feature branch. Do not pin the branch inside either implementation — that is what made the gate pass on PRs and fail on `main`.

## Advanced

Full JSON examples, merge rules, Antigravity deny-list entries, and test commands: [REFERENCE.md](REFERENCE.md).



<!-- story: e01s03 -->
