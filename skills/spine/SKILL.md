---
name: spine
description: Scaffold, build, verify, and extend single-binary full-stack Blood applications using spine — the Layer 3 opinionated framework composing Layers 0–2 on a strict 5-Tier One-Way DAG.
---

# `spine` Agent Skill

Use this skill whenever an agent needs to scaffold a new Blood application, add framework modules, run contract codegen, verify the 5-tier import DAG, exercise `starter-app/`, or contribute to `spine`.

## When to Use

- **Building full-stack single-binary Blood apps:** Compose Layer 0–2 open-source primitives (`clot`, `bloodkit`, `bloodui`, `bloodflows`, `hollyblood`, `openvein`, `freewill`, `bloodserver`) through opt-in profiles without runtime bloat.
- **Contract-first 8-target codegen (`spine gen` / `spine check-gen`):** Generate HTTP routes, CLI dispatch, MCP tools, Blood SDK, TypeScript SDK, OpenAPI 3.1.0, negative security tests, and `AGENT-MAP.json` from `contracts/app.contract.json`.
- **Enforcing architecture mechanically (`spine check-dag` / `spine verify`):** Guarantee one-way imports (`Contracts -> Domain -> Data -> Surfaces -> App`), zero `Live` host wiring outside Tier 4, and anti-slop source checks.
- **Running or extending `starter-app/`:** Use the included reference app to prove end-to-end SQLite WAL, auth, jobs, test-locked payments, storage, `bloodui`, `bloodflows`, observability, and stdio MCP behavior.

## Profiles (`spine new` & `spine add`)

Pick the leanest profile that fits the product, then opt into extra modules incrementally via `spine add <module>`:

| Profile | Best For | Default Modules | Deploy Target |
|---|---|---|---|
| `site` | Marketing sites, personal brands, blogs, docs | `ui` (`bloodui.site` + SEO), `contract`, `guard` | Static Edge CDN |
| `tool` | Local CLIs, MCP utilities, ops binaries | `flows`, `observe`, `contract`, `guard`, `web_core`, `mcp_kit`, `bsqlite` | Single Native Binary |
| `desktop` | Local-first macOS apps & cockpits | `ui`, `flows`, `macos_shell`, `observe`, `contract`, `guard`, `web_core`, `mcp_kit` | macOS `.app` Bundle |
| `saas` | Multi-tenant commercial web apps | All 12 Core Features (`guard` through `support` + `observe`) | `bloodserver` / VPS |
| `ai` | Commercial LLM & agentic apps | `saas` + `openvein` LLM router slot | `bloodserver` / VPS |
| `media` | Video, audio & 3D creative apps | `tool` + `getzeny.media` (`hollyblood`) + `flows` + `observe` | `bloodserver` / Compute Node |

## Fast Workflow (`starter-app/` & `spine` CLI)

Always preview mutating operations with `--dry-run --json` before writing files or deploying:

```sh
# 1. Verify the entire spine workspace
blood check && blood test

# 2. Build and exercise the included starter-app
mkdir -p build && blood build starter_app.main -o build/starter-app
./build/starter-app doctor
./build/starter-app agent-map
./build/starter-app serve --host 127.0.0.1 --port 8080 --db "$(mktemp -d)/starter.db"

# 3. Build the unified spine CLI and scaffold + verify a fresh app
blood build spine.cli.main -o build/spine
./build/spine new acme-app --name "Acme App" --profile saas --out /tmp/acme-app
./build/spine gen /tmp/acme-app --dry-run --json
./build/spine gen /tmp/acme-app --json
./build/spine verify /tmp/acme-app --json
./build/spine completions bash
```

- **Schemas, Completions & Integrations:** Validate `spine.toml` / `spine.json` fields against [`schemas/manifest.schema.json`](../../schemas/manifest.schema.json). Generate shell completions via `spine completions <bash|zsh|fish>` (honors `NO_COLOR=1`). Copy-paste agent/CI wiring lives in [`docs/INTEGRATIONS.md`](../../docs/INTEGRATIONS.md).

## Non-Negotiable Layer & Safety Rules

1. **Strict 4-layer dependency wall:**
   - Libraries **below** `spine` (Layers 0–2: `clot`, `bloodkit`, `bloodui`, `bloodflows`, `hollyblood`, `openvein`, `freewill`, `bloodserver`) **NEVER** import `spine`.
   - `packages/*` inside `spine` **NEVER** import `starter-app` or any Layer 4 app, and **NEVER** bind `std.sys.*.Live` internally.
   - Applications **above** `spine` (Layer 4) opt into only the modules their profile needs — never rebuild lower-layer plumbing.
2. **Pure zero-I/O guards:** `packages/guard` and `packages/contract` MUST remain `caps: []`.
3. **Fail-closed security & money locks:**
   - Never weaken `check_dag`, `check_drift`, `audit_source`, SSRF IP checks (`packages/connectors`), or contract route auth gates.
   - Payments (`packages/payments`) and outbound comms (`packages/notify`) default strictly to `test` / `dry_run` mode behind explicit approval tokens (`MoneyGate` / `FounderApprovalToken`).
4. **Keep `starter-app/` green:** Whenever a core `packages/*` API changes, verify `starter-app` compiles and passes `starter-app doctor` and `blood test`.
5. **Zero leaks:** Never commit personal paths, API keys, live Stripe keys, or private hostnames. Use temp directories and synthetic fixtures in all tests.
