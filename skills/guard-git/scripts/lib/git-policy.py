#!/usr/bin/env python3
"""guard-git verdict for one shell command: destructive argv + commit/push policy.

Destructive rules (reset --hard, clean -f, force push, …) come from the shared
table in `scripts/lib/git-argv.py`. This module adds the workflow policy, and
applies it only to a real `git commit` / `git push` invocation, i.e. `git` in
command position (start of the command, after `;`, `&&`, `|`, `(`, a newline,
`VAR=value` prefixes, or `env`/`command`/`exec`/`sudo`/`time`/`nohup`).
`echo git commit`, `git stash push -m …` and `python3 -m …` are never judged.

Policy (skipped when GIT_BIGPOWERS_LAND=1, set only by scripts/land-branch.sh):
  commit  block on a protected branch (main, master); block a subject that is
          not Conventional Commits (-m X, -mX, -am X, --message=X, -F file);
          block when an added line of the staged diff (or the message) holds a
          secret token (anchored patterns, not substrings).
  push    block when a refspec destination is main/master (`origin main`,
          `HEAD:main`, `+x:refs/heads/master`, `:main`), on --all/--mirror, and
          on a bare push or `HEAD`/`@` refspec while on a protected branch.

CLI:  git-policy.py --command "<shell command>" [--cwd DIR]
Exit: 0 allow, 10 block (prints `block: <reason>`), 3 allowed by policy but the
      destructive table (git-argv.py) was not found, 2 usage error.
"""
from __future__ import annotations

import importlib.util
import os
import re
import shlex
import subprocess
import sys
from pathlib import Path

PROTECTED = {"main", "master"}
CONVENTIONAL = re.compile(
    r"^(feat|fix|docs|style|refactor|perf|test|build|ci|chore|revert)(\([^)]*\))?!?:\s.+"
)
# Anchored: the token must start at a non-word boundary and have its full body,
# so `task-list`, `risk-register` and `desk-check` never match.
SECRET = re.compile(
    r"(?<![A-Za-z0-9_-])(?:"
    r"sk-(?:proj-|ant-)?[A-Za-z0-9_-]{20,}"
    r"|gh[pousr]_[A-Za-z0-9]{36,}"
    r"|AKIA[0-9A-Z]{16}"
    r"|xox[abprs]-[A-Za-z0-9-]{10,}"
    r")(?![A-Za-z0-9])"
    r"|-----BEGIN [A-Z ]*PRIVATE KEY-----"
)
SEPARATOR_CHARS = set(";|&()\n")
WRAPPERS = {"env", "command", "exec", "sudo", "time", "nohup", "timeout", "nice", "xargs", "stdbuf", "ionice"}
# Options of those wrappers that take the next token as their value.
WRAPPER_VALUE_OPTS = {"-u", "--unset", "-n", "--adjustment", "-k", "--kill-after", "-s", "--signal", "-C", "--chdir"}
WRAPPER_NUMBER = re.compile(r"^[0-9.]+[smhd]?$")
# Shell words after which the next word is again in command position.
SHELL_RESET = {"{", "}", "!", "if", "then", "do", "else", "elif", "while", "until"}
LOCATION_ENV = {"GIT_DIR", "GIT_WORK_TREE"}
LOCATION_OPTS = {"--git-dir", "--work-tree"}
ASSIGNMENT = re.compile(r"^[A-Za-z_][A-Za-z0-9_]*=")
# Short commit flags whose value follows (attached or as the next token).
COMMIT_VALUE_SHORT = set("mFCct")
PUSH_VALUE_OPTS = {"-o", "--push-option", "--repo", "--receive-pack", "--exec"}


def load_git_argv():
    """Find scripts/lib/git-argv.py above this file (package or rendered copy)."""
    for parent in Path(__file__).resolve().parents:
        candidate = parent / "scripts" / "lib" / "git-argv.py"
        if candidate.is_file():
            spec = importlib.util.spec_from_file_location("git_argv", candidate)
            module = importlib.util.module_from_spec(spec)
            spec.loader.exec_module(module)
            return module
    return None


def tokenize(command: str) -> list[str]:
    lex = shlex.shlex(command, posix=True, punctuation_chars=";|&()<>\n")
    lex.whitespace = " \t\r"
    lex.whitespace_split = True
    lex.commenters = ""
    try:
        return list(lex)
    except ValueError:
        return command.split()


def is_separator(token: str) -> bool:
    return bool(token) and set(token) <= SEPARATOR_CHARS


class Location:
    """Where a git call runs: cwd plus the options/env that move its repository."""

    def __init__(self, cwd: str, gitopts: list[str], env: dict[str, str]):
        self.cwd, self.gitopts, self.env = cwd, gitopts, env


def git_calls(tokens: list[str], git_argv) -> list[tuple[str, list[str], list[str], list[str], dict]]:
    """(subcommand, args, chdirs, location opts, location env) per git call in command position.

    chdirs carries every earlier `cd <dir>` of the command line, then the call's own -C paths.
    """
    calls = []
    i, at_start, in_wrapper, cds, env = 0, True, False, [], {}
    while i < len(tokens):
        token = tokens[i]
        if is_separator(token):
            i, at_start, in_wrapper, env = i + 1, True, False, {}
            continue
        if not at_start or token in SHELL_RESET:
            i += 1
            continue
        if ASSIGNMENT.match(token):
            name, _, value = token.partition("=")
            if name in LOCATION_ENV:
                env[name] = value
            i += 1
            continue
        if token in WRAPPERS:
            i, in_wrapper = i + 1, True
            continue
        if in_wrapper and token.startswith("-"):
            i += 2 if token in WRAPPER_VALUE_OPTS else 1
            continue
        if in_wrapper and WRAPPER_NUMBER.match(token):
            i += 1
            continue
        at_start = False
        if token == "cd":
            if i + 1 < len(tokens) and not is_separator(tokens[i + 1]):
                cds.append(tokens[i + 1])
            i += 1
            continue
        if token.rsplit("/", 1)[-1] != "git":
            i += 1
            continue
        j, chdirs, gitopts = i + 1, [], []
        while j < len(tokens) and not is_separator(tokens[j]):
            opt = tokens[j]
            name = opt.split("=", 1)[0]
            if name in git_argv_value_flags(git_argv) | LOCATION_OPTS:
                value = opt.split("=", 1)[1] if "=" in opt else (tokens[j + 1] if j + 1 < len(tokens) else "")
                if name == "-C":
                    chdirs.append(value)
                elif name in LOCATION_OPTS:
                    gitopts.append(f"{name}={value}")
                j += 1 if "=" in opt else 2
                continue
            if opt.startswith("-"):
                j += 1
                continue
            break
        if j >= len(tokens) or is_separator(tokens[j]):
            i = j
            continue
        k = j + 1
        while k < len(tokens) and not is_separator(tokens[k]):
            k += 1
        calls.append((tokens[j], tokens[j + 1 : k], cds + chdirs, gitopts, dict(env)))
        i = k
    return calls


def git_argv_value_flags(git_argv) -> set[str]:
    if git_argv is not None:
        return git_argv.VALUE_FLAGS
    return {"-C", "-c", "--git-dir", "--work-tree", "--namespace", "--exec-path", "--config-env"}


def run_git(loc: Location, *args: str) -> str:
    try:
        return subprocess.run(
            ["git", *loc.gitopts, *args],
            cwd=loc.cwd or None,
            env={**os.environ, **loc.env},
            capture_output=True,
            text=True,
            timeout=10,
        ).stdout
    except (OSError, subprocess.SubprocessError):
        return ""


def current_branch(loc: Location) -> str:
    return run_git(loc, "symbolic-ref", "--quiet", "--short", "HEAD").strip()


def resolve_cwd(base: str, chdirs: list[str]) -> str:
    path = base or os.getcwd()
    for c in chdirs:
        path = os.path.join(path, os.path.expanduser(c))
    return path


def commit_message(args: list[str], cwd: str) -> str | None:
    """First message given on the command line, or None (editor / reuse)."""
    i = 0
    while i < len(args):
        arg = args[i]
        if arg == "--":
            break
        nxt = args[i + 1] if i + 1 < len(args) else ""
        if arg in ("--message", "-m"):
            return nxt
        if arg.startswith("--message="):
            return arg.split("=", 1)[1]
        if arg in ("--file", "-F") or arg.startswith("--file="):
            name = arg.split("=", 1)[1] if "=" in arg else nxt
            return read_message_file(name, cwd)
        if arg.startswith("-") and not arg.startswith("--") and len(arg) > 1:
            for pos, letter in enumerate(arg[1:], start=1):
                if letter in COMMIT_VALUE_SHORT:
                    value = arg[pos + 1 :] or nxt
                    if letter == "m":
                        return value
                    if letter == "F":
                        return read_message_file(value, cwd)
                    if not arg[pos + 1 :]:
                        i += 1
                    break
        i += 1
    return None


def read_message_file(name: str, cwd: str) -> str | None:
    if not name or name == "-":
        return None
    try:
        return Path(cwd, name).read_text(encoding="utf-8", errors="replace")
    except OSError:
        return None


COMMIT_VALUE_LONG = {
    "--message", "--file", "--author", "--date", "--reuse-message", "--reedit-message", "--fixup",
    "--squash", "--template", "--cleanup", "--trailer", "--pathspec-from-file",
}


def commit_paths(args: list[str]) -> list[str]:
    """Pathspecs of a `git commit` (its working-tree content is what gets committed)."""
    paths, i = [], 0
    while i < len(args):
        arg = args[i]
        if arg == "--":
            return paths + args[i + 1 :]
        if arg.startswith("--"):
            i += 2 if arg in COMMIT_VALUE_LONG else 1
            continue
        if arg.startswith("-") and len(arg) > 1:
            skip = 1
            for pos, letter in enumerate(arg[1:], start=1):
                if letter in COMMIT_VALUE_SHORT:
                    skip = 1 if arg[pos + 1 :] else 2
                    break
            i += skip
            continue
        paths.append(arg)
        i += 1
    return paths


def added_lines(loc: Location, include_worktree: bool, paths: list[str]) -> str:
    diff = ("diff", "-U0", "--no-color", "--no-ext-diff")
    diffs = [run_git(loc, *diff, "--cached")]
    if include_worktree:
        diffs.append(run_git(loc, *diff))
    elif paths:
        diffs.append(run_git(loc, *diff, "--", *paths))
    return "\n".join(
        line[1:]
        for diff in diffs
        for line in diff.splitlines()
        if line.startswith("+") and not line.startswith("+++")
    )


def judge_commit(args: list[str], loc: Location) -> str | None:
    branch = current_branch(loc)
    if branch in PROTECTED:
        return f"Direct commits to protected branch '{branch}' are forbidden"
    message = commit_message(args, loc.cwd)
    if message is not None:
        subject = message.strip().splitlines()[0] if message.strip() else ""
        if not CONVENTIONAL.match(subject):
            return "Commit message must follow Conventional Commits"
        if SECRET.search(message):
            return "Commit message contains a likely secret"
    worktree = "--all" in args or any(
        a.startswith("-") and not a.startswith("--") and "a" in a[1:].split("m", 1)[0] for a in args
    )
    if SECRET.search(added_lines(loc, worktree, commit_paths(args))):
        return "Commit contains a likely secret"
    return None


def push_destinations(args: list[str], branch: str) -> list[str] | None:
    """Destination branch names, [] when none is named, None for --all/--mirror/wildcards."""
    positional, i = [], 0
    while i < len(args):
        arg = args[i]
        if arg in ("--all", "--mirror", "--branches"):
            return None
        if arg in PUSH_VALUE_OPTS:
            i += 2
            continue
        if not arg.startswith("-"):
            positional.append(arg)
        i += 1
    dests = []
    for spec in positional[1:]:
        if "*" in spec:
            return None
        spec = spec.lstrip("+")
        src, _, dst = spec.partition(":")
        target = dst if ":" in spec and dst else src
        if target in ("HEAD", "@"):
            target = branch
        # git's refname DWIM: heads/main and refs/main both name refs/heads/main.
        for prefix in ("refs/heads/", "heads/", "refs/"):
            if target.startswith(prefix):
                target = target[len(prefix):]
                break
        dests.append(target)
    return dests


def judge_push(args: list[str], loc: Location) -> str | None:
    branch = current_branch(loc)
    dests = push_destinations(args, branch)
    if dests is None:
        return "Pushing all branches (--all/--mirror/wildcard refspec) includes protected branches"
    if not dests and branch in PROTECTED:
        return f"Direct pushes to protected branch '{branch}' are forbidden"
    for dest in dests:
        if dest in PROTECTED:
            return f"Direct pushes to protected branch '{dest}' are forbidden"
    return None


def judge(command: str, base_cwd: str, git_argv) -> str | None:
    if git_argv is not None:
        reason = git_argv.classify(command)
        if reason:
            return reason
    if os.environ.get("GIT_BIGPOWERS_LAND") == "1":
        return None
    for sub, args, chdirs, gitopts, env in git_calls(tokenize(command), git_argv):
        if sub not in ("commit", "push"):
            continue
        loc = Location(resolve_cwd(base_cwd, chdirs), gitopts, env)
        reason = judge_commit(args, loc) if sub == "commit" else judge_push(args, loc)
        if reason:
            return reason
    return None


def main(argv: list[str]) -> int:
    if len(argv) not in (3, 5) or argv[1] != "--command" or (len(argv) == 5 and argv[3] != "--cwd"):
        print(__doc__, file=sys.stderr)
        return 2
    base_cwd = argv[4] if len(argv) == 5 else ""
    git_argv = load_git_argv()
    reason = judge(argv[2], base_cwd, git_argv)
    if reason:
        print(f"block: {reason}")
        return 10
    if git_argv is None:
        print("allow: destructive table unavailable", file=sys.stderr)
        return 3
    print("allow")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
