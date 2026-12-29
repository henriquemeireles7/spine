<!-- standalone-oss-split: henriquemeireles7/spine (Apache-2.0) from getzenyOS -->
<div align="center">

<img src="assets/spine-logo.svg" alt="spine" width="240">

<p><strong>Opinionated, contract-first, single-binary full-stack Blood framework composing SQLite WAL, auth, jobs, fail-closed payments, UI, and workflows on a strict 5-Tier DAG.</strong></p>

<p>
  <a href="LICENSE"><img alt="License: Apache-2.0" src="https://img.shields.io/badge/license-Apache--2.0-18191b"></a>
  <a href="https://blood-lang.org"><img alt="Blood 0.0.23" src="https://img.shields.io/badge/blood-0.0.23-dc1f3a"></a>
  <img alt="Layer 3 Framework" src="https://img.shields.io/badge/layer-3%20framework-18191b">
  <img alt="Zero Telemetry" src="https://img.shields.io/badge/telemetry-zero-18191b">
</p>

<p>
  <a href="#quickstart">Quickstart</a> ·
  <a href="#examples">Examples</a> ·
  <a href="#architecture">Architecture</a> ·
  <a href="docs/INTEGRATIONS.md">Integrations</a> ·
  <a href="#agent-skill">Agent Skill</a> ·
  <a href="#contributing">Contributing</a>
</p>

<img src="assets/demo-animated.svg" alt="spine animated demo: 5-tier strict one-way DAG composing web-core, sqlite, bloodui, and bloodflows into a single native binary" width="820">

</div>

> [!NOTE]
> **Status & Trust:** Pre-1.0 framework (`Apache-2.0`, `spine` CLI `v1.0.0`) with zero telemetry and zero Node/Python/Electron bloat. Auth, tenant isolation, SSRF guards, and payments/outbound comms fail closed by default (`test` / `dry_run` locked behind explicit approval tokens).

## Quickstart

Requires [Blood](https://blood-lang.org) `0.0.23`. Boot the included `starter-app/` or scaffold and verify a fresh 5-tier DAG project in a disposable temp directory:

```sh
# Option A: Run the included starter-app in <30 seconds
mkdir -p build && blood build starter_app.main -o build/starter-app
./build/starter-app doctor
./build/starter-app serve --host 127.0.0.1 --port 8080 --db "$(mktemp -d)/starter.db"

# Option B: Build the `spine` CLI and scaffold + verify a new 5-tier DAG app
mkdir -p build && blood build spine.cli.main -o build/spine
./build/spine new acme-app --name "Acme App" --profile saas --out /tmp/acme-app
./build/spine gen /tmp/acme-app --dry-run --json
./build/spine doctor /tmp/acme-app --json
./build/spine verify /tmp/acme-app --json
```

### AI Agent Paste Prompt (Read-Only First)

```text
Read skills/spine/SKILL.md first. Run `blood check && blood test`, build `./build/spine`, run `./build/spine doctor starter-app --json` and `./build/starter-app doctor`, summarize workspace readiness and profile options, and stop before writing files or deploying until I confirm.
```

### Compose Routing + SQLite WAL + `bloodui` + `bloodflows` in 15 Lines

One compiled binary wires polled HTTP/1.1, embedded SQLite WAL, WCAG 2.2 AA `bloodui` components, and durable `bloodflows` blueprints with zero external runtime:

```blood
// Tier 4 composition root: SQLite WAL + bloodflows + bloodui + polled HTTP/1.1
let db = getzeny.web_core.open_wal_db("/tmp/acme.db")?
let flows = getzeny.flows.SpineFlowStore.open_wal("/tmp/acme.flows.db")?
let compiled = getzeny.flows.compile_blueprint("approval_gate")?
let card = getzeny.ui.render_kpi_card("Active Blueprints", "${getzeny.flows.blueprint_count()}", "SQLite WAL", "success", "")
let srv = getzeny.web_core.default_server_config("127.0.0.1", 8080u16)

provide { std.sys.Poll.Live } {
    getzeny.web_core.serve_polled_db(mut db, srv, { mut hdb, req =>
        if req.path == "/healthz" { return getzeny.web_core.healthz_response("acme", "0.1.0", 0i64) }
        if req.path == "/" { return getzeny.web_core.html_response(200u16, "<main>${card}</main>") }
        getzeny.web_core.error_response(404u16, "Not found: ${req.path}")
    })
}
```

## Architecture

### 4-Layer Strict One-Way Dependency Wall

Libraries (Layers 0–2) sit **below** `spine` and never import it. Applications (Layer 4) sit **above** `spine` and opt into only the modules their profile needs:

```mermaid
flowchart BT
    L0["Layer 0 · clot (sub-100ms gate, anti-cheat, secret scanner)"]
    L1["Layer 1 · bloodkit (http, sqlite, mcp, vault, resilience, otel, proc)"]
    L2["Layer 2 · OSS Bricks (bloodui · bloodflows · bloodserver · freewill · openvein · hollyblood · bloodbot)"]
    L3["Layer 3 · spine (12 Core Features, 6 Profiles, 5-Tier DAG, 8-Target Codegen, spine CLI)"]
    L4["Layer 4 · Your Apps & Sites (thin UX + domain logic ONLY)"]
    L0 --> L1 --> L2 --> L3 --> L4
```

### 5-Tier Strict One-Way DAG Layout

Every `spine new` project enforces one-way dependencies verified mechanically by `spine check-dag` (`getzeny.guard`) and `spine check-gen` (`getzeny.contract`):

```text
<app-slug>/
├── package.blood · spine.toml · AGENT-MAP.json · FEATURES.md · clot.json · bandage.toml
├── contracts/     # Tier 0 (caps: []) — app.contract.json + pure shared contracts
├── generated/     # 7 auto-generated artifacts (+ root AGENT-MAP.json = 8 targets total)
│                  #   http_routes.blood · cli_dispatch.blood · mcp_tools.blood · sdk_blood.blood
│                  #   sdk_ts.ts · openapi.json · contract_tests.blood
├── domain/        # Tier 1 (caps: []) — pure domain logic & bloodflows workflows (no Live I/O)
├── data/          # Tier 2 — SQLite WAL persistence, migrations, auth & test-locked payment adapters
├── surfaces/      # Tier 3 — independent UI (bloodui), HTTP, CLI, MCP, macOS, observe & media adapters
├── app/           # Tier 4 — composition root (main.blood); ONLY tier permitted to wire std.sys.*.Live
└── tests/         # Hermetic TestAppContext, contract & Bug-Back security proofs
```

### 6 Opt-In Profiles

Pay only for what your product needs. See [FRAMEWORK.md §4](FRAMEWORK.md#4-the-6-opt-in-profiles-matrix) for complete module wiring:

| Profile | Best For | Default Modules | Deploy Target | Command |
|---|---|---|---|---|
| **`site`** | Landing pages, personal sites, blogs, docs | `ui` (`bloodui.site` + SEO), `contract`, `guard` | Static Edge CDN | `spine new <slug> --profile site` |
| **`tool`** | Local CLIs, MCP utilities, ops binaries | `flows`, `observe`, `contract`, `guard`, `mcp_kit`, `bsqlite` | Single Native Binary | `spine new <slug> --profile tool` |
| **`desktop`** | Local-first macOS apps & cockpits | `ui`, `flows`, `macos` (`macos_shell`), `observe`, `contract`, `guard` | macOS `.app` Bundle | `spine new <slug> --profile desktop` |
| **`saas`** | Multi-tenant commercial web apps | All 12 Core Features (`guard`, `contract`, `web_core`..`support`, `observe`) | Stateful `bloodserver` / VPS | `spine new <slug> --profile saas` |
| **`ai`** | Commercial LLM & agentic apps | `saas` + `openvein` AI router slot | Stateful `bloodserver` / VPS | `spine new <slug> --profile ai` |
| **`media`** | Video, audio & 3D creative apps | `tool` + `getzeny.media` (`hollyblood`) + `flows` + `observe` | Stateful `bloodserver` / Compute Node | `spine new <slug> --profile media` |

### 12 Core Features (`packages/*`)

1. **`getzeny.guard`** (`packages/guard`, `caps: []`): Branded types (`TenantId`, `UserId`, `RequestId`, `Cents`, `Millis`, `SafePath`), `Redacted<T>`, `TenantScope`, `MoneyGate`, `SpineError`, 5-tier import DAG verifier (`check_dag`), and pure anti-slop scanner (`audit_source`)
2. **`getzeny.contract`** (`packages/contract`, `caps: []`): Single-source-of-truth contract AST (`ContractSpec`), deterministic **8-target codegen**, and fail-closed drift detection (`check_drift`)
3. **`getzeny.web_core`** (`packages/web-core`): Polled keep-alive HTTP/1.1 + SSE + Range streaming + CSP/CORS/CSRF + bounded `RateLimiter` + SQLite WAL + versioned migrations
4. **`getzeny.auth`** (`packages/auth`): Multi-user accounts, passwordless magic-link login (hashed OTP + TTL + rate limit), workspaces with RBAC, scoped API/agent keys, HMAC sessions, tenant isolation
5. **`getzeny.jobs`** (`packages/jobs`): Persistent SQLite WAL job queue, cron/interval schedules, exponential backoff + DLQ, idempotency keys, worker leases, SSE progress snapshots
6. **`getzeny.payments`** (`packages/payments`): Fail-closed Stripe Checkout/Portal/Connect/Webhooks (`test`-mode default locked by `FounderApprovalToken`), dunning/recovery, VAMP airbag, split ledger
7. **`getzeny.storage`** (`packages/storage`): Local SHA-256 content-addressed blob store + pure-Blood S3/R2 SigV4 presigner + expiring HMAC share links with download caps & revocation
8. **`getzeny.connectors` + `getzeny.notify`** (`packages/connectors`, `packages/notify`): SSRF-guarded outbound HTTP/HTTPS client with retries, circuit breaker & secret redaction; transactional email (RFC 8058 unsubscribe + SQLite dry-run outbox) & HMAC-signed outbound webhooks
9. **`getzeny.mcp_kit`** (`packages/mcp-kit`): Typed stdio MCP + JSON CLI framework (`--dry-run`, `money_gated` guard, `violation / why / fix` errors)
10. **`getzeny.ui` + `getzeny.flows`** (`packages/ui`, `packages/flows`): WCAG 2.2 AA design tokens, light/dark parity, responsive desktop/mobile/macOS components & SEO site blocks on `bloodui`; durable SQLite WAL business workflows & 30 blueprints on `bloodflows`
11. **`getzeny.observe` + `getzeny.otel` + `getzeny.support`** (`packages/observe`, `packages/otel`, `packages/support`): Wide-event JSON logs, W3C `traceparent`, secret scrubbing, fingerprinted error tracking, p50/p95/p99 latency + `/metrics`, OTel sinks, and shared in-app Help widget
12. **`getzeny.macos_shell`** (`packages/macos-shell`): Native macOS `.app` bundle builder, native window chrome & HUD, lifecycle hooks, and SHA-256 atomic auto-updater

## Examples

- **[examples/README.md](examples/README.md)** — Index of runnable examples
- **[examples/quickstart/README.md](examples/quickstart/README.md)** — 60-second `starter-app` and `spine` CLI walkthrough
- **[starter-app/FEATURES.md](starter-app/FEATURES.md)** & **[starter-app/spine.toml](starter-app/spine.toml)** — Live reference app exercising all 12 core features on a 5-tier DAG
- **[ops/README.md](ops/README.md)** — Production VPS hosting (`Caddyfile.template`, hardened `systemd` unit, WAL-safe `backup-sqlite.sh`, `/healthz` + `/readyz` probes, and atomic `deploy-app.sh` with `--dry-run` + rollback)

## Agent Skill

`spine` ships a portable AI agent skill at **[`skills/spine/SKILL.md`](skills/spine/SKILL.md)** paired with **[`AGENTS.md`](AGENTS.md)** (auto-loaded by Claude Code via [`CLAUDE.md`](CLAUDE.md)).

- **Single fail-closed gate:** Run `blood check && blood test` on the workspace, or `spine verify <app-dir> --json` on any scaffolded app (`doctor` + `check-dag` + `check-gen`).
- **Read-only previews first:** Always pass `--dry-run --json` on `spine gen`, `spine bundle`, and `spine deploy` before writing files or touching servers.
- **Machine-readable output & Schemas:** All verification commands emit single-document JSON with `--json` and exit `0` clean, `1` finding/failure, `2` usage error. Validate `spine.toml` / `spine.json` fields against [`schemas/manifest.schema.json`](schemas/manifest.schema.json).
- **Shell Completions & `NO_COLOR=1`:** Run `spine completions <bash|zsh|fish>` for shell tab completions; CLI honors `NO_COLOR=1`. See [`docs/INTEGRATIONS.md`](docs/INTEGRATIONS.md) for Claude Code, Codex, Cursor, GitHub Actions, and sibling repo integrations.

## Platform & Prerequisites

| Platform | Status | Requirements |
|---|---|---|
| Linux x86-64 | Supported (dev + production VPS) | Blood `0.0.23`, Clang 16+, Git 2.30+ |
| macOS Apple Silicon (`arm64`) | Supported (dev + native `.app` bundles) | Blood `0.0.23`, macOS 15+, Xcode Command Line Tools |
| Linux ARM64 (`aarch64`) | Supported (source build) | Blood `0.0.23`, Clang 16+ |
| Windows | Supported via WSL2 | WSL2 Linux with Blood `0.0.23` |

## Troubleshooting & FAQ

- **Non-loopback bind refused on `starter-app serve`?** By design. Export a >=32-byte signing secret via environment variable when binding outside `127.0.0.1` / `localhost` / `::1`.
- **`spine check-gen` fails after editing `contracts/app.contract.json`?** Re-run `spine gen <dir> --dry-run --json` to preview the diff, then `spine gen <dir> --json` to regenerate all 8 artifacts deterministically.
- **`spine check-dag` flags an import violation?** Check that `contracts/` and `domain/` stay pure (`caps: []`), surfaces do not import sibling surfaces, and `std.sys.*.Live` is wired only inside Tier 4 (`app/`).
- **Can lower-layer libraries (`bloodui`, `bloodflows`, `bloodkit`) import `spine`?** Never. Dependencies flow strictly upward (`Layer 0 -> Layer 1 -> Layer 2 -> Layer 3 -> Layer 4`).

## Repository Map

| Path | Purpose |
|---|---|
| [`packages/`](packages/) | 18 Blood workspace packages implementing the 12 Core Features, `spine` CLI (`packages/cli`), and opt-in `media` slot |
| [`starter-app/`](starter-app/FEATURES.md) | Complete 5-tier DAG reference app proving all 12 core features end to end |
| [`examples/`](examples/README.md) | 60-second quickstart walkthrough for `starter-app` and `spine` CLI |
| [`docs/INTEGRATIONS.md`](docs/INTEGRATIONS.md) | Copy-paste setup for Claude Code, Codex, Cursor, GitHub Actions, shell completions, and sibling repos |
| [`schemas/manifest.schema.json`](schemas/manifest.schema.json) | Checked-in JSON Schema for `SpineManifest` (`spine.toml` / `spine.json`) |
| [`skills/spine/SKILL.md`](skills/spine/SKILL.md) | Portable AI agent skill for scaffolding, verifying, and extending `spine` |
| [`ops/`](ops/README.md) | Hardened VPS hosting templates, WAL SQLite backups, health probes, and atomic deploy scripts |
| [`FRAMEWORK.md`](FRAMEWORK.md) | Full v1.0 architecture specification, 12 principles, and 6-profile matrix |
| [`CONTRACT.md`](CONTRACT.md) | Frozen layer-wall contract, safety boundaries, and quality gates |
| [`workspace.blood`](workspace.blood) | Blood `0.0.23` workspace manifest and capability grants |

## Blood Ecosystem (`Apache-2.0`)

| Layer | Repository | Role |
|---|---|---|
| Layer 0 | [`clot`](https://github.com/henriquemeireles7/clot) | Sub-100 ms local gate, AI anti-cheat linter, secret scanner, issue board, and merge queue |
| Layer 1 | [`bloodkit`](https://github.com/henriquemeireles7/bloodkit) | Core runtime primitives: HTTP, SQLite WAL, MCP, Vault, Resilience, OTel, Proc, Browser, Visual |
| Layer 2 | [`bloodbot`](https://github.com/henriquemeireles7/bloodbot) | Subscription-native internal agent cockpit and Kanban board for autonomous fleets |
| Layer 2 | [`freewill`](https://github.com/henriquemeireles7/freewill) | Headless decision ledger, ranking, CRM, Four-Stops money locks, and telemetry |
| Layer 2 | [`openvein`](https://github.com/henriquemeireles7/openvein) | Pure-Blood LLM router and minimalist Pi agent loop for commercial apps and local models |
| Layer 2 | [`hollyblood`](https://github.com/henriquemeireles7/hollyblood) | 100% headless video editing, BYO-key AI media generation, and 3D motion graphics |
| Layer 2 | [`bloodui`](https://github.com/henriquemeireles7/bloodui) | Headless & styled UI primitives, WCAG 2.2 AA themes, and static Website/Blog/Docs kit |
| Layer 2 | [`bloodflows`](https://github.com/henriquemeireles7/bloodflows) | Headless transactional workflow engine, 30 reusable business blueprints, and adapters |
| Layer 2 | [`bloodserver`](https://github.com/henriquemeireles7/bloodserver) | Self-hosted fleet control plane: compute balancer, SSH deployer, cleaner, and macOS cockpit |
| Layer 3 | **[`spine`](https://github.com/henriquemeireles7/spine)** | **Opinionated single-binary full-stack Blood framework composing Layers 0–2 (this repo)** |

## Contributing

Contributions from outside forks are welcome! Start with [CONTRIBUTING.md](CONTRIBUTING.md), [AGENTS.md](AGENTS.md), and [CODE_OF_CONDUCT.md](CODE_OF_CONDUCT.md). Report vulnerabilities via [SECURITY.md](SECURITY.md) and review release notes in [CHANGELOG.md](CHANGELOG.md).

Licensed under the **Apache License 2.0** — see [LICENSE](LICENSE).
