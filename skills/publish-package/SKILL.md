---
name: publish-package
description: "Package registry publishing for npm, crates.io, PyPI, and Homebrew. Verifies prerequisites, runs the publish command, confirms success, and surfaces actionable error hints on failure."
model: sonnet
effort: standard
---

# Publish Package

> **HARD GATE** — Do not attempt to publish without verifying prerequisites. Missing auth tokens, stale builds, or duplicate versions cause CI failures that are hard to debug post-push.
>
> **HARD GATE** — Always run `--dry-run` first. Package registries are append-only — a bad publish cannot be fully undone on most registries.

Publish packages to language-specific registries. Detects package type from manifest files, verifies publish prerequisites, runs the registry-specific publish command, and confirms the version appears on the registry.

## Process

### 1. Detect package type

Read the project root for manifest files to determine the package type:

| Manifest | Registry | Publish command |
|----------|----------|----------------|
| `package.json` | npm | `npm publish --access public` |
| `Cargo.toml` | crates.io | `cargo publish` |
| `setup.py` / `pyproject.toml` | PyPI | `twine upload dist/*` or `flit publish` |
| `Formula/<name>.rb` | Homebrew | `brew bump-formula-pr` |
| Multiple detected | Polyglot | Error: specify registry with `--registry <npm|crates.io|pypi|brew>` |

If no manifest is found, prompt the user to specify the type or pass `--type <npm|crates.io|pypi|brew>`.

### 2. Verify prerequisites

Before attempting any publish, run all applicable checks:

**npm (`package.json`):**
See [REFERENCE.md](REFERENCE.md)

**crates.io (`Cargo.toml`):**
See [REFERENCE.md](REFERENCE.md)

**PyPI (`setup.py` / `pyproject.toml`):**
See [REFERENCE.md](REFERENCE.md)

### 3. Run publish

After all prerequisite checks pass, run the registry-specific command:

See [REFERENCE.md](REFERENCE.md)

### 4. Verify publish success

After publish, confirm the version appears on the registry:

See [REFERENCE.md](REFERENCE.md)

### 5. Error handling

On failure, surface actionable hints:

See [REFERENCE.md](REFERENCE.md)

### 6. Dry-run mode (`--dry-run`)

Run `--dry-run` to verify all prerequisites without actually publishing:

See [REFERENCE.md](REFERENCE.md)

### 7. Dry-run mode per registry

See [REFERENCE.md](REFERENCE.md)

## Verify

The verify confirms step 4 for the detected manifest: the manifest's current version is on its registry. Only that registry's tool is needed (`npm` for npm, `cargo` for crates.io, `pip` for PyPI).

→ verify: `if test -f package.json; then V=$(node -p "const p=require('./package.json'); p.name+'@'+p.version") && npm view "$V" version | grep -q .; elif test -f Cargo.toml; then N=$(sed -n 's/^name *= *"\(.*\)"/\1/p' Cargo.toml | head -1) && V=$(sed -n 's/^version *= *"\(.*\)"/\1/p' Cargo.toml | head -1) && cargo search "$N" --limit 1 | grep -q "^$N = \"$V\""; elif test -f pyproject.toml; then N=$(sed -n 's/^name *= *"\(.*\)"/\1/p' pyproject.toml | head -1) && V=$(sed -n 's/^version *= *"\(.*\)"/\1/p' pyproject.toml | head -1) && python3 -m pip index versions "$N" 2>/dev/null | grep -qF "($V)"; else exit 1; fi`
