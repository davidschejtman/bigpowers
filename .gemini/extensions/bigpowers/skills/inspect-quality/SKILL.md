---
name: inspect-quality
model: sonnet
description: "Interactive QA session where user reports bugs or issues conversationally, and the agent logs them to specs/bugs/registry.yaml with a structured audit schema. Explores the codebase in the background for context and domain language. Use when user wants to report bugs, do QA, or mentions \"QA session\"."
disable-model-invocation: true
---

# Inspect Quality
> **HARD GATE** — **HARD GATE** — Quality metrics (coverage, lint, cyclomatic complexity, security scans) must be monitored. If a metric degrades, surface it as a blocker. Do NOT accept regressions.


Run an interactive QA session. The user describes problems they're encountering. You clarify, explore the codebase for context, and log each issue to `specs/bugs/registry.yaml` with a structured, durable format.

## For each issue the user raises

### 1. Listen and lightly clarify

Let the user describe the problem in their own words. Ask **at most 2–3 short clarifying questions** focused on:

- What they expected vs what actually happened
- Steps to reproduce (if not obvious)
- Whether it's consistent or intermittent

Do NOT over-interview. If the description is clear enough to log, move on.

### 2. Explore the codebase in the background

Kick off an Agent (subagent_type=Explore) to understand the relevant area. The goal is NOT to find a fix — it's to:

- Learn the domain language used in that area (check `specs/UBIQUITOUS_LANGUAGE_LATEST.md` if present)
- Understand what the feature is supposed to do
- Identify the user-facing behavior boundary

### 3. Assess scope: single issue or breakdown?

Break down when:

- The fix spans multiple independent areas
- There are clearly separable concerns that could be worked on in parallel
- The user describes something with multiple distinct failure modes

Keep as a single issue when:

- It's one behavior that's wrong in one place
- The symptoms are all caused by the same root behavior

### 4. Log to specs/bugs/registry.yaml

Append the issue to `specs/bugs/registry.yaml`. Create the `specs/bugs/` directory if it doesn't exist.

The file is YAML, not Markdown. Keep a top-level `bugs` sequence; each issue is one mapping:

```yaml
bugs:
  - id: BUG-YYYY-MM-DDTHHMMSS
    status: open
    severity: medium
    priority: p2
    scope: checkout
    title: Short user-facing title
    what_happened: Actual behavior
    what_expected: Expected behavior
    steps_to_reproduce:
      - Step 1
    root_cause: ""
    files_changed: ""
    approach: ""
    risk_level: medium
    new_tests: 0
    type_check: ""
    lint: ""
    commit_type: ""
    release_type: ""
    commit_message: ""
    follow_ups: ""
    file: bugs/BUG-YYYY-MM-DDTHHMMSS.md
```

Use a full timestamp for `id`; it must match the detailed bug filename. Keep behaviors and reproduction steps in YAML strings/lists, not Markdown table rows. Resolution fields remain empty until `validate-fix`.

For context, include the user-facing details in the mapping (`what_happened`, `what_expected`, and `steps_to_reproduce`). Do not append Markdown headings or tables to this YAML file.

#### Rules for all entries

- **bug_id** uses full timestamp: `BUG-YYYY-MM-DDTHHMMSS` — matches the individual bug file name in `specs/bugs/`
- **No file paths or line numbers** — these go stale
- **Use the project's domain language** (check `specs/UBIQUITOUS_LANGUAGE_LATEST.md` if it exists)
- **Describe behaviors, not code** — "the sync service fails to apply the patch" not "applyPatch() throws"
- **Reproduction steps are mandatory** — if you can't determine them, ask the user

### 5. Continue the session

After logging, ask: "Next issue, or are we done?" Keep going until the user says done. Each issue is independent — don't batch them.

## Verify

→ verify: `grep -q '^bugs:' specs/bugs/registry.yaml && grep -qE '^  - id: BUG-' specs/bugs/registry.yaml`
