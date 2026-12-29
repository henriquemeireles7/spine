# `spine` Integrations Guide

Copy-paste setup snippets for AI coding agents, CI pipelines, shell completions, and sibling Blood ecosystem repos.

---

## Claude Code (`CLAUDE.md` / `SKILL.md`)

Add this block to your project's `CLAUDE.md` (or symlink `skills/spine/SKILL.md` into `.claude/skills/spine/SKILL.md`):

```markdown
## Full-Stack Framework (`spine`)
- Load `skills/spine/SKILL.md` before scaffolding apps, editing `contracts/app.contract.json`, or modifying any 5-Tier DAG tier.
- Always preview mutating commands with `--dry-run --json` (`spine new`, `spine add`, `spine gen`, `spine bundle`, `spine deploy`).
- Enforce one-way DAG imports (`Contracts -> Domain -> Data -> Surfaces -> App`) and keep `std.sys.*.Live` wiring strictly inside Tier 4 (`app/`).
- Run `spine verify . --json && blood check && blood test` before finishing.
```

---

## OpenAI Codex (`AGENTS.md`)

Add this section to your repository `AGENTS.md`:

```markdown
## `spine` Contract
1. Inspect workspace health with `spine doctor . --json` and `spine verify . --json`.
2. Regenerate all 8 contract artifacts cleanly with `spine gen . --dry-run --json` before `spine gen . --json`.
3. Keep `packages/guard` and `packages/contract` at `caps: []` and preserve `test` / `dry_run` locks on payments and outbound comms.
4. Validate `spine.toml` / `spine.json` fields against `schemas/manifest.schema.json`.
```

---

## Cursor (`.cursor/rules/spine.mdc`)

Save as `.cursor/rules/spine.mdc`:

```markdown
---
description: Enforce spine 5-Tier Strict One-Way DAG, 8-target contract codegen, and fail-closed money locks
globs: ["**/*.blood", "spine.toml", "spine.json", "contracts/**"]
---

- Never import upward across layers (`infra/*` below `spine` never imports `spine`) or across sibling surfaces in Tier 3.
- Keep `contracts/` and `domain/` pure (`caps: []`); wire `std.sys.*.Live` only in Tier 4 (`app/main.blood`).
- After editing `contracts/app.contract.json`, run `spine gen` and verify zero drift via `spine check-gen --json`.
- Validate manifests against `schemas/manifest.schema.json`.
```

---

## GitHub Actions

Save as `.github/workflows/spine-ci.yml`:

```yaml
name: spine CI
on:
  push:
    branches: [main]
  pull_request:

jobs:
  verify:
    runs-on: ubuntu-latest
    env:
      NO_COLOR: "1"
    steps:
      - uses: actions/checkout@v4
      - name: Check & test spine workspace
        run: |
          blood check
          blood test
      - name: Build CLI & verify starter-app
        run: |
          mkdir -p build
          blood build spine.cli.main -o build/spine
          blood build starter_app.main -o build/starter-app
          ./build/starter-app doctor
          ./build/spine verify starter-app --json
```

---

## Sibling Blood Repos (`clot`, `bloodbot`, `bloodserver`)

### With `clot` (Layer 0 Gate)

Run `clot` anti-cheat + secret checks alongside `spine verify`:

```sh
clot check . --strict
spine verify . --json
blood check && blood test
```

### With `bloodbot` (Autonomous Fleet & Kanban)

Drive every `spine` app deterministically via `AGENT-MAP.json`, stdio MCP (`getzeny.mcp_kit`), and machine-readable CLI reports:

```sh
NO_COLOR=1 spine verify ./my-app --json
NO_COLOR=1 ./build/starter-app agent-map
```

### With `bloodserver` (Fleet Deployment & Compute Offload)

Preview a `spine` deployment plan and hand off to `bloodserver` for atomic VPS release with SQLite WAL backups:

```sh
spine deploy --dir ./my-app --target bloodserver --dry-run --json
bloodserver deploy --app my-app --dry-run
```

---

## Shell Completions & `NO_COLOR=1`

Generate tab completions for your shell:

```sh
# Bash
spine completions bash > ~/.local/share/bash-completion/completions/spine

# Zsh
spine completions zsh > ~/.zfunc/_spine

# Fish
spine completions fish > ~/.config/fish/completions/spine.fish
```

- **`NO_COLOR=1`:** `spine` honors [`NO_COLOR`](https://no-color.org/) and strips any ANSI escape sequences before writing CLI output.
- **JSON Schema:** Validate `spine.json` / `spine.toml` fields against [`schemas/manifest.schema.json`](../schemas/manifest.schema.json).
