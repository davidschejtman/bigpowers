# Security Review — fix/consumer-project-defects

- Date: 2026-12-06
- Scope: hand-written changes in `git diff main...HEAD` (generated harness dirs, website and specs excluded)
- Reviewer: security-reviewer subagent; findings were traced by reading the code, not by running payloads
- Verdict: **no HIGH findings** — the gate passes. The MEDIUM findings feed the gaps loop.

## Findings at confidence ≥ 8

| # | File:Line | Severity | Category | Conf | Summary |
|---|---|---|---|---|---|
| 1 | `skills/guard-git/scripts/lib/git-policy.py:85-99` | MEDIUM | guard bypass (regression) | 9 | `git_calls` skips any `git` that follows `{`, `!`, `then` or `timeout`. The old regex blocked these. |
| 2 | `skills/guard-git/scripts/lib/git-policy.py:146-150,241-247` | MEDIUM | guard bypass | 9 | The branch is read from the hook's cwd. `cd ../main && git commit`, `GIT_DIR=` and `--git-dir` are not followed. |
| 3 | `skills/guard-git/scripts/lib/git-policy.py:220-228` | MEDIUM | guard bypass | 8 | The destinations `heads/main` and `refs/heads/*:refs/heads/*` are not normalised. |
| 4 | `skills/guard-git/scripts/lib/git-policy.py:194-211` | LOW | secret-scan bypass | 8 | `git commit <pathspec>` commits working-tree content, but only `--cached` is scanned. |

## Lower confidence (informational)

- `git push` with `push.default=upstream` to `origin/main` (conf 6).
- Aliases set with `-c alias.*` (conf 6).
- The commit-message check skips `-C`, `--fixup` and `-F -` (conf 7).
- `load_git_argv` walks all ancestor directories (conf 4).
- `branch -D` is now allowed by decision, but `SKILL.md:5,16`, the `git-argv.py:20` docstring and the `git-guardrails-core.sh:36` fallback still say it is blocked.

## Reviewed with no finding

- `block-dangerous-git.sh`, `git-guardrails-core.sh`: arguments are passed as argv; no `eval`.
- `validate-contracts.sh`: an earlier `python -c` injection was removed.
- `python-env.sh`: candidates are fixed paths; the project venv now ranks lower.
- `yaml-tools.py`: uses `safe_load`.
- `install-helpers.js`, `wire-ci.sh`, `run-skill-verify.sh`, `default-branch.sh`.
- The hook hunks.
