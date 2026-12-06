#!/usr/bin/env bash
# story: e82s02
# Print the branch kickoff-branch anchors on, in order: origin/HEAD, main,
# master, else the current branch (with a note on stderr saying so).
# Exits 1 on a detached HEAD when none of those exist.
# Usage: default-branch.sh            (run inside the repository)
#        default-branch.sh --self-test
set -uo pipefail

default_branch() {
  local b
  if b=$(git symbolic-ref --short refs/remotes/origin/HEAD 2>/dev/null); then
    echo "${b#origin/}"
    return 0
  fi
  b=$(git for-each-ref --format='%(refname:short)' refs/heads/main refs/heads/master | head -1)
  if [ -n "$b" ]; then
    echo "$b"
    return 0
  fi
  b=$(git branch --show-current)
  if [ -n "$b" ]; then
    echo "kickoff-branch: no origin/HEAD, main or master; using the current branch '$b' as the default branch." >&2
    echo "$b"
    return 0
  fi
  echo "kickoff-branch: detached HEAD and no origin/HEAD, main or master; check out a branch first." >&2
  return 1
}

self_test() {
  local fails=0
  # Global, not local: the EXIT trap runs after this function returns.
  tmp=$(mktemp -d "${TMPDIR:-/tmp}/default-branch-XXXXXX")
  trap 'rm -rf "$tmp"' EXIT

  repo() { # repo <dir> <initial-branch>
    git init -q -b "$2" "$tmp/$1"
    git -C "$tmp/$1" -c user.name=t -c user.email=t@t commit -q --allow-empty -m 'chore: init'
  }
  check() { # check <name> <dir> <expected-stdout> <expected-exit> [stderr-substring]
    local out err rc
    out=$(cd "$tmp/$2" && default_branch 2>"$tmp/err")
    rc=$?
    err=$(cat "$tmp/err")
    if [ "$out" = "$3" ] && [ "$rc" -eq "$4" ] && { [ -z "${5:-}" ] || [[ "$err" == *"$5"* ]]; }; then
      echo "PASS: $1"
    else
      echo "FAIL: $1 — got stdout='$out' exit=$rc stderr='$err'"
      fails=$((fails + 1))
    fi
  }

  repo trunk-only trunk
  check "no main/master falls back to the current branch" trunk-only trunk 0 "using the current branch 'trunk'"

  repo has-main trunk
  git -C "$tmp/has-main" branch main
  check "main wins over the current branch" has-main main 0

  repo master-only master
  check "master is found without a remote" master-only master 0

  repo with-origin main
  git -C "$tmp/with-origin" update-ref refs/remotes/origin/dev HEAD
  git -C "$tmp/with-origin" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/dev
  check "origin/HEAD wins over main" with-origin dev 0

  repo detached trunk
  git -C "$tmp/detached" checkout -q --detach
  check "detached HEAD with no default branch exits 1" detached "" 1 "detached HEAD"

  [ "$fails" -eq 0 ]
}

if [ "${1:-}" = "--self-test" ]; then
  self_test
else
  default_branch
fi
