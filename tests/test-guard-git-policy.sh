#!/usr/bin/env bash
# story: e01s03
# Regression: guard-git hook (skills/guard-git/scripts/block-dangerous-git.sh).
# - commit/push policy runs only for a real `git commit` / `git push`;
# - secret patterns are anchored and read only added lines of the staged diff;
# - every -m form is checked; HEAD:main and bare push on main are blocked;
# - the hook works when invoked through a symlink (installed ~/.claude/hooks).
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
HOOK_SRC="$REPO_ROOT/skills/guard-git/scripts/block-dangerous-git.sh"

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

# Installed layout: only the hook file is linked; lib/ is NOT next to the link.
mkdir -p "$TMP/hooks"
ln -s "$HOOK_SRC" "$TMP/hooks/block-dangerous-git.sh"
HOOK="$TMP/hooks/block-dangerous-git.sh"

REPO="$TMP/repo"
git init -q -b main "$REPO"
git -C "$REPO" config user.email t@example.com
git -C "$REPO" config user.name t
git -C "$REPO" commit -q --allow-empty -m "chore: init"

pass=0
fail=0

# run_hook <command>: exit status of the hook for <command>, run from $REPO.
run_hook() {
  local payload
  payload=$(jq -nc --arg c "$1" --arg d "$REPO" '{tool_input: {command: $c}, cwd: $d}')
  (cd "$REPO" && printf '%s' "$payload" | bash "$HOOK" >/dev/null 2>&1)
}

expect() {
  local want="$1" label="$2" cmd="$3" got=0
  run_hook "$cmd" || got=$?
  if { [ "$want" = block ] && [ "$got" -eq 2 ]; } || { [ "$want" = allow ] && [ "$got" -eq 0 ]; }; then
    pass=$((pass + 1))
  else
    echo "FAIL: [$label] expected $want, hook exited $got: $cmd" >&2
    fail=$((fail + 1))
  fi
}

on_branch() { git -C "$REPO" checkout -q "$@"; }

echo "=== feature branch: non-commit commands are never judged ==="
on_branch -b feat/x
expect allow "A-M1/B1 sk- inside task-"      'ls task-list.md'
expect allow "B1 sk- inside risk-"           'mkdir risk-register'
expect allow "A-M1 branch name task-123"     'git checkout -b task-123'
expect allow "A-M1 desk-check"               'npm run desk-check'
expect allow "A-M1/B1 stash -m"              'git stash push -m "wip stuff"'
expect allow "A-M1/B1 tag -m"                'git tag -a v1.0 -m "Release 1.0"'
expect allow "B1 python3 -m"                 'python3 -m "http.server"'
expect allow "conventional commit"           'git commit -m "feat: add x"'
expect allow "push feature branch"           'git push origin feat/x'
expect allow "force-with-lease"              'git push --force-with-lease origin feat/x'

echo "=== feature branch: staged diff ==="
printf 'id: "task-1"\n' > "$REPO/notes.yaml"
git -C "$REPO" add notes.yaml
expect allow "A-M1/B1 staged task-1 + ls"     'ls'
expect allow "B1 staged task-1 + npm test"    'npm test'
expect allow "staged task-1 + commit"         'git commit -m "docs: notes"'
printf 'key = "sk-%s"\n' "abcdefghijklmnopqrstuvwx1234" > "$REPO/secret.env"
git -C "$REPO" add secret.env
expect block "A-M1 staged real secret"        'git commit -m "feat: config"'
expect allow "staged secret + ls"             'ls'
git -C "$REPO" reset -q
rm -f "$REPO/secret.env" "$REPO/notes.yaml"

echo "=== feature branch: every -m form is checked ==="
expect block "A-S8 single-quoted -m"          "git commit -m 'bad msg'"
expect block "A-S8 --message="                "git commit --message='bad msg'"
expect block "A-S8 attached -m'...'"          "git commit -m'bad msg'"
expect block "-am cluster"                    'git commit -am "bad msg"'
expect block "after separator"                'ls && git commit -m "bad msg"'
expect block "after env prefix"               'GIT_EDITOR=true git commit -m "bad msg"'

echo "=== feature branch: push destinations ==="
expect block "A-S8/B21 HEAD:main"             'git push origin HEAD:main'
expect block "+src:refs/heads/master"         'git push origin +feat/x:refs/heads/master'
expect block "push origin main"               'git push origin main'
expect allow "main-like branch name"          'git push origin feat/main-menu'
expect block "heads/main DWIM"               'git push origin heads/main'
expect block "src:heads/main DWIM"           'git push origin feat/x:heads/main'
expect block "wildcard refspec"              "git push origin 'refs/heads/*:refs/heads/*'"

echo "=== feature branch: commit targeting a main checkout ==="
git -C "$REPO" worktree add -q "$TMP/mainwt" main
expect block "cd main checkout && commit"    "cd $TMP/mainwt && git commit -m \"feat: x\""
expect block "--git-dir/--work-tree commit"  "git --git-dir=$REPO/.git/worktrees/mainwt --work-tree=$TMP/mainwt commit -m \"feat: x\""
expect block "GIT_DIR= prefix commit"        "GIT_DIR=$REPO/.git/worktrees/mainwt git commit -m \"feat: x\""
expect allow "cd elsewhere && commit"        "cd $REPO && git commit -m \"feat: x\""
git -C "$REPO" worktree remove "$TMP/mainwt"

echo "=== feature branch: pathspec commit scans the worktree ==="
printf 'clean\n' > "$REPO/tracked.env"
git -C "$REPO" add tracked.env && git -C "$REPO" commit -q -m "chore: tracked"
printf 'key = "sk-%s"\n' "abcdefghijklmnopqrstuvwx1234" > "$REPO/tracked.env"
expect block "pathspec commit with secret"   'git commit -m "feat: x" tracked.env'
git -C "$REPO" checkout -q -- tracked.env

echo "=== symlinked hook still reaches git-argv.py (B2) ==="
expect block "B2 git -C . reset --hard"       'git -C . reset --hard'
expect block "B2 git -c x=y clean -fdx"       'git -c x=y clean -fdx'
expect block "B2 git push origin +feat/x"     'git push origin +feat/x'
expect allow "B2 --no-pager branch -D"        'git --no-pager branch -D foo'

echo "=== main branch ==="
on_branch main
expect allow "A-S8 echo git commit on main"   'echo git commit'
expect block "commit on main"                 'git commit -m "feat: x"'
expect block "A-S8/B21 bare push on main"     'git push'
expect block "push origin HEAD on main"       'git push origin HEAD'
expect allow "status on main"                 'git status'
expect block "brace group commit"            '{ git commit -m "feat: x"; }'
expect block "if/then push"                  'if true; then git push origin main; fi'
expect block "negated push"                  '! git push origin main'
expect block "timeout wrapper commit"        'timeout 60 git commit -m "feat: x"'
expect block "env -u wrapper push"           'env -u X git push origin main'
expect block "nice -n wrapper commit"        'nice -n 10 git commit -m "feat: x"'
expect block "while/do push"                 'while false; do git push; done'

echo "=== land mode and gemini output ==="
if (cd "$REPO" && printf '{"command":"git push origin main"}' | GIT_BIGPOWERS_LAND=1 bash "$HOOK" >/dev/null 2>&1); then
  pass=$((pass + 1))
else
  echo "FAIL: [land] GIT_BIGPOWERS_LAND=1 must allow push to main" >&2; fail=$((fail + 1))
fi
if (cd "$REPO" && printf '{"command":"git reset --hard"}' | GIT_BIGPOWERS_LAND=1 bash "$HOOK" >/dev/null 2>&1); then
  echo "FAIL: [land] GIT_BIGPOWERS_LAND=1 must still block reset --hard" >&2; fail=$((fail + 1))
else
  pass=$((pass + 1))
fi
decision=$(cd "$REPO" && printf '{"command":"git commit -m \\"bad\\""}' | GIT_GUARDRAILS_MODE=gemini bash "$HOOK" | jq -r .decision)
if [ "$decision" = deny ]; then pass=$((pass + 1)); else
  echo "FAIL: [gemini] expected deny, got $decision" >&2; fail=$((fail + 1))
fi

echo "=== helper exit codes (B2: exit 10 handled explicitly) ==="
POLICY="$REPO_ROOT/skills/guard-git/scripts/lib/git-policy.py"
rc=0; out=$(cd "$REPO" && python3 "$POLICY" --command 'git reset --hard') || rc=$?
if [ "$rc" -eq 10 ] && [ "$out" = "block: git reset --hard discards uncommitted work" ]; then pass=$((pass + 1)); else
  echo "FAIL: [exit10] rc=$rc out=$out" >&2; fail=$((fail + 1))
fi
rc=0; (cd "$REPO" && python3 "$POLICY" --command 'ls' >/dev/null) || rc=$?
if [ "$rc" -eq 0 ]; then pass=$((pass + 1)); else
  echo "FAIL: [exit0] rc=$rc" >&2; fail=$((fail + 1))
fi

echo "=== copy without scripts/lib/git-argv.py: exit 3 → literal fallback ==="
mkdir -p "$TMP/bare"
cp -R "$REPO_ROOT/skills/guard-git/scripts" "$TMP/bare/"
HOOK="$TMP/bare/scripts/block-dangerous-git.sh"
rc=0; (cd "$REPO" && python3 "$TMP/bare/scripts/lib/git-policy.py" --command 'ls' >/dev/null 2>&1) || rc=$?
if [ "$rc" -eq 3 ]; then pass=$((pass + 1)); else
  echo "FAIL: [exit3] expected 3 without git-argv.py, got $rc" >&2; fail=$((fail + 1))
fi
expect block "fallback reset --hard"          'git reset --hard'
expect block "fallback policy still applies"  'git commit -m "feat: x"'
expect allow "fallback ls task-list"          'ls task-list'

echo "Results: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
