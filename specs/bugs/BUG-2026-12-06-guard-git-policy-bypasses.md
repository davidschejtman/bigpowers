---
bug_id: BUG-2026-12-06-guard-git-policy-bypasses
status: fixed
severity: medium
scope: guard-git
title: guard-git commit/push policy misses grouped, cd'd and refname-DWIM forms
---

# BUG-2026-12-06 — guard-git policy bypasses

Source: `specs/security/REVIEW.md` findings 1–4 (verify-work, fix/consumer-project-defects).

## Root cause

`skills/guard-git/scripts/lib/git-policy.py`:

1. `git_calls` treats only assignments and six wrappers as command-start, so `{`, `!`, `then`, `do`, `timeout 60`, `env -u X` hide the following `git` (regression vs the old anywhere-regex).
2. The branch is read from the hook cwd plus `-C` only; `cd <dir> &&`, `GIT_DIR=`/`GIT_WORK_TREE=` and `--git-dir`/`--work-tree` are ignored.
3. `push_destinations` only strips `refs/heads/`; `heads/main`, `refs/main` and wildcard refspecs pass.
4. `git commit <pathspec>` commits working-tree content but only the index is scanned for secrets.
5. Doc drift: `branch -D` is allowed by decision but still advertised as blocked.

## Fix approach

- Reset command position on shell keywords/grouping; skip wrapper options and numeric args.
- Track `cd` targets and git location options/env per call; run branch lookup with them.
- Normalise destinations (`refs/heads/`, `heads/`, `refs/`); block `*` refspecs.
- Scan `git diff -U0 -- <paths>` when pathspecs are given.
- Align SKILL.md and docstrings on `branch -D`.

## Verify

`bash tests/test-guard-git-policy.sh` with new cases for each form above.
