# `spine` v1.0 Framework Specification (`bloodspine`)

> **Canonical Identity:** **`spine` v1.0** (repository: [`henriquemeireles7/spine`](https://github.com/henriquemeireles7/spine)) — the opinionated, modular, contract-first, single-binary full-stack [Blood](https://blood-lang.org) framework built on **Blood `0.0.23`**, embedded **`bsqlite`**, and the **`clot`** async merge queue.

`spine` sits at **Layer 3** of the Blood ecosystem. It composes hardened Layer 0–2 open-source primitives into one cohesive, opt-in application platform usable by commercial SaaS products, personal websites and blogs, internal developer tools, native macOS apps, and app-level open-source software (such as `bloodbot`) — without runtime bloat or forced monolith dependencies.

---

## 1. Architecture & Strict 4-Layer Wall

```text
Layer 4 · Applications        Commercial apps (decidy, eddy, unstucky, yappy, scaly, story, findy),
                              personal brands (personal-henry, personal-indy), app-level OSS (bloodbot)
        ▲ imports opt-in spine profiles & Layer 0-2 bricks ONLY (never sibling apps)
Layer 3 · spine (bloodspine)  Opinionated full-stack framework (12 Principles, 12 Core Features,
                              6 Profiles, 5-Tier DAG, 8-Target Contract Codegen, spine CLI, ops/)
        ▲ composes Layer 0-2 bricks; lower libraries NEVER import spine
Layer 2 · OSS Bricks          bloodui · bloodflows · bloodserver · openvein · hollyblood · freewill · bloodbot
Layer 1 · Core Runtime        bloodkit (http, sqlite, mcp, vault, resilience, otel_sink, proc, browser, visual)
Layer 0 · Gates & Validators  clot (clot.lib caps: [], clot issue, clot submit, clot check --strict, clot secrets)
```

Enforced by CI (`scripts/check-layer-wall.sh`) and `getzeny.guard`:
- Lower-layer libraries (Layers 0–2) **never** import `spine`.
- `packages/*` inside `bloodspine` **never** import `starter-app` or any Layer 4 application.
- Library packages **never** wire `std.sys.*.Live` internally so every package remains externally fetchable via `.Git` imports.
- Zero `.github/workflows/`, zero pull requests, zero direct pushes to `main`.

---

## 2. The 12 Principles of `spine` v1.0

1. **Single-Binary Zero-Runtime-Bloat**
   Every `spine` application compiles to a native Blood `0.0.23` binary backed by embedded `bsqlite`. Zero Node.js, zero Python runtimes, zero Electron wrappers, and zero container sprawl required to ship production software.

2. **Modular Opt-In Profiles (`site`, `tool`, `desktop`, `saas`, `ai`, `media`)**
   Pay only for what you use. A static blog (`site`) never pulls SQLite, auth, or payments; a local utility (`tool`) never drags in web auth or email transports. Teams start with a profile (`spine new`) and opt into modules incrementally via `spine add <module>`.

3. **Contract-First Single Source of Truth (`packages/contract`)**
   Every app declares its actions, typed fields, auth roles, tables, flows, and money gates once in `contracts/app.contract.json`. `spine gen` (`getzeny.contract.generate_all`) deterministically generates all **8 artifacts** (HTTP routes, CLI dispatch, MCP tools, Blood SDK, TypeScript SDK, OpenAPI 3.1.0, negative security tests, and `AGENT-MAP.json`). `spine check-gen` (`getzeny.contract.check_drift`) fails closed on even a 1-byte drift.

4. **Strict 5-Tier One-Way Import DAG (`packages/guard`)**
   Inside every `spine` app, imports flow strictly one way: `Contracts(0) -> Domain(1) -> Data(2) -> Surfaces(3) -> App(4)` (plus `Generated` between Contracts and Surfaces). Cycles, upward imports, cross-surface sibling imports, host capabilities in Contracts/Domain, and `std.sys.*.Live` outside `app/` are statically blocked by `spine check-dag`.

5. **Compile-Time Safety & Anti-Slop Guards (`packages/guard`)**
   Pure `caps: []` branded types (`TenantId`, `UserId`, `RequestId`, `Cents`, `Millis`, `SafePath`), `Redacted<T>` secret wrappers, `TenantScope` proof tokens, `MoneyGate`, and `SpineError` prevent entire bug classes before runtime. `spine doctor` runs `getzeny.guard.audit_source` to block `TODO` stubs, empty `catch {}` blocks, raw HTML interpolation, fake-zero placeholders, and complexity creep.

6. **Libraries Below, Apps Above & Compose Never Rebuild**
   Strict 4-layer dependency direction (`clot` -> `bloodkit` -> Layer 2 OSS bricks -> `spine` -> Layer 4 apps). `spine` composes proven MIT bricks (`bloodui`, `bloodflows`, `bloodserver`, `openvein`, `hollyblood`) instead of duplicating plumbing, following the **Extract-on-2** rule.

7. **Embedded SQLite WAL First**
   Single-file ACID persistence via `bsqlite` in WAL mode is the default data store. Schema changes travel as deterministic, versioned migrations, paired with online WAL-safe backups (`ops/scripts/backup-sqlite.sh`), SHA-256 checksums, and `PRAGMA integrity_check` verification.

8. **Fail-Closed Four-Stops Money & Comms Lock**
   Every payment, payout, refund, live price change, outbound email, and external API side effect defaults strictly to `test` / `dry_run` / `PAUSED` mode (`money_gated: true`). Transitioning to live spend or outbound human communication fails closed until an explicit `FounderApprovalToken` is supplied.

9. **Flagship Native UX, Zero AI Slop**
   Product-led interfaces built on `bloodui` with enforced WCAG 2.2 AA contrast, first-class light/dark parity, responsive desktop + mobile layouts, and flagship native macOS window chrome + `.app` packaging via `getzeny.macos_shell` — never generic template slop or forced quiz funnels.

10. **Agent-Native by Default**
    Every `spine` app ships with a machine-readable `AGENT-MAP.json` capability map, typed stdio MCP tools (`auto_heal_allowed: false` on money-gated actions), and JSON CLIs with `--dry-run` and structured `violation / why / fix` diagnostics.

11. **Built-In Production Observability & Support (`packages/observe`)**
    Canonical wide-event JSON logs with W3C `traceparent` propagation and secret scrubbing, fingerprinted error tracking (SQLite WAL + bounded ring buffer), live p50/p95/p99 latency histograms, Prometheus + JSON `/metrics`, SLO alerting for `bloodserver`, OTel sinks (`getzeny.otel`), and an in-app Help & ticket widget (`getzeny.support`) ship out of the box with local defaults and pluggable `freewill` adapters.

12. **Static-Edge vs Stateful-VPS Deploy Split & Continuous Proof**
    Static sites (`site`) emit zero-server assets for edge CDNs, while stateful apps (`saas`, `ai`, `media`) deploy to `bloodserver` / hardened Linux VPS nodes with Caddy HTTPS, locked-down systemd, and atomic rollback. Every change proves itself via `spine verify`, `clot check --strict`, `clot secrets`, `bandage . && bandage complexity .`, Bug-Back security proofs, and measured speed rounds.

---

## 3. The 12 Core Features of `spine` v1.0

| # | Core Feature | Package(s) (`packages/*`) | Layer 2 Brick / Role | Key Capabilities |
|---|---|---|---|---|
| 1 | **Compile-Time Guards & 5-Tier DAG** | `getzeny.guard` (`packages/guard`, `caps: []`) | Zero-I/O pure core | Branded IDs (`TenantId`, `UserId`, `RequestId`, `Cents`, `Millis`, `SafePath`), `Redacted<T>`, `TenantScope`, `MoneyGate`, `SpineError`, 5-tier import DAG verifier (`parse_blood_source_imports` + `check_dag`), pure source anti-slop scanner (`audit_source`) |
| 2 | **Contract-First 8-Target Codegen** | `getzeny.contract` (`packages/contract`, `caps: []`) | Zero-I/O pure core | Single-source-of-truth `ContractSpec` AST, deterministic 8-target generation (`http_routes.blood`, `cli_dispatch.blood`, `mcp_tools.blood`, `sdk_blood.blood`, `sdk_ts.ts`, `openapi.json`, `contract_tests.blood`, `AGENT-MAP.json`), FNV-1a 64-bit fail-closed drift detection (`check_drift`) |
| 3 | **Web Core & SQLite WAL** | `getzeny.web_core` (`packages/web-core`) | `bloodkit.http`, `bsqlite` | Polled keep-alive HTTP/1.1 server, SSE, Range streaming, CSP/CORS/CSRF guard, bounded `RateLimiter`, SQLite WAL + versioned migrations, deterministic `TestAppContext` |
| 4 | **Auth, Workspaces & RBAC** | `getzeny.auth` (`packages/auth`) | — | Multi-user accounts, passwordless magic-link login (hashed OTP + TTL + rate limit), workspaces/households with RBAC roles, scoped API/agent keys, HMAC signed sessions, strict tenant isolation |
| 5 | **Background Jobs & Schedules** | `getzeny.jobs` (`packages/jobs`) | — | Persistent SQLite WAL job queue, idempotency keys, worker leases + crash recovery, exponential backoff + DLQ, cron/interval schedules, SSE progress snapshots |
| 6 | **Fail-Closed Payments** | `getzeny.payments` (`packages/payments`) | — | Stripe Checkout/Portal/Connect/Webhooks + outbound HTTPS client (`test`-mode default + `FounderApprovalToken` Four-Stops lock), dunning/recovery, VAMP airbag, split ledger |
| 7 | **Content-Addressed Storage** | `getzeny.storage` (`packages/storage`) | — | Local SHA-256 deduplicated blob store with tamper detection, expiring HMAC share links (download caps + revocation), pure-Blood S3/R2 SigV4 presigner |
| 8 | **Resilient Connectors & Transactional Notify** | `getzeny.connectors` + `getzeny.notify` (`packages/connectors`, `packages/notify`) | `bloodkit.resilience` | SSRF-guarded outbound HTTP/HTTPS client, retries, per-host circuit breaker, secret redaction; Resend/Postmark transactional email (RFC 8058 unsubscribe, suppression list, SQLite dry-run outbox) + HMAC-signed outbound webhooks |
| 9 | **Agent-Native MCP & JSON CLI Kit** | `getzeny.mcp_kit` (`packages/mcp-kit`) | `bloodkit.mcp` | Typed stdio MCP server + JSON CLI router with `--dry-run`, `money_gated` guard, and structured `violation / why / fix` error envelopes |
| 10 | **Flagship UI, Themes, SEO & Business Workflows** | `getzeny.ui` + `getzeny.flows` (`packages/ui`, `packages/flows`) | Composed on **`bloodui`** & **`bloodflows`** | WCAG 2.2 AA design tokens, light/dark parity, responsive desktop/mobile/macOS primitives & SEO/blog/docs blocks; durable SQLite WAL business workflow engine & 30 reusable blueprints |
| 11 | **Production Observe, OTel & Support** | `getzeny.observe` + `getzeny.otel` + `getzeny.support` (`packages/observe`, `packages/otel`, `packages/support`) | `bloodkit.otel_sink` + optional **`freewill`** adapter | Canonical wide-event JSON logging, W3C `traceparent`, secret scrubbing, fingerprinted SQLite WAL + ring-buffer error tracking, live p50/p95/p99 + Prometheus/JSON `/metrics`, SLO alerting (`bloodserver` cockpit), plus in-app Help & ticket widget |
| 12 | **Flagship Native macOS Shell** | `getzeny.macos_shell` (`packages/macos-shell`) | — | Reusable macOS `.app` bundle builder, native window chrome & HUD controls, desktop lifecycle hooks, URL scheme routing, and SHA-256 verified atomic auto-updater |

### Unified `spine` CLI, Opt-In Slots & Deploy Pack

- **Unified `spine` CLI (`packages/cli`, `spine.cli` v1.0.0):**
  - `spine new <slug> --name "..." --out PATH --profile site|tool|desktop|saas|ai|media [--git-tag TAG] [--dry-run] [--force] [--json]` — scaffolds the complete 5-tier DAG layout, `spine.toml`, `contracts/app.contract.json`, and all 8 generated contract artifacts.
  - `spine add <ui|flows|auth|pay|macos|observe|contract|guard|ai|media> [--dir PATH] [--dry-run] [--json]` — idempotently wires dependencies and tier stubs.
  - `spine gen [dir] [--contract PATH] [--out DIR] [--dry-run] [--json]` — runs `getzeny.contract.generate_all` to emit all 8 artifacts (`generated/http_routes.blood`, `generated/cli_dispatch.blood`, `generated/mcp_tools.blood`, `generated/sdk_blood.blood`, `generated/sdk_ts.ts`, `generated/openapi.json`, `generated/contract_tests.blood`, `AGENT-MAP.json`).
  - `spine check-gen [dir] [--json]` — runs `getzeny.contract.check_drift` and exits non-zero if even 1 byte drifted or an artifact is missing/unexpected.
  - `spine check-dag [dir] [--json]` — runs `getzeny.guard.parse_blood_source_imports` + `getzeny.guard.check_dag` across all `.blood` files and emits structured `violation / why / fix` diagnostics.
  - `spine doctor [dir] [--json]` — checks `package.blood`, `spine.toml`, 5-tier DAG layout, zero `.github/workflows`, zero hardcoded live secrets, profile consistency, and runs `getzeny.guard.audit_source` anti-slop checks on all hand-authored `.blood` files.
  - `spine verify [dir] [--dry-run] [--json]` — runs `doctor` + `check-dag` + `check-gen` end-to-end as one fail-closed gate.
  - `spine dev`, `spine bench`, `spine bundle` (via `getzeny.macos_shell`), and `spine deploy --dry-run` (static-edge vs `bloodserver` split).
- **Opt-In Media Plugin Slot (`getzeny.media`, `packages/media`):** Composed on MIT **`hollyblood`** for headless FFmpeg, Whisper transcription, word-timeline alignment, SVG batch rasterization, and `bloodshot` 3D/motion graphics pipelines.
- **Opt-In AI Plugin Slot (`openvein`):** Pure-Blood LLM router + minimalist Pi agent loop for **commercial apps and local/API-key models only** (never replaces subscription CLIs in `bloodbot`).
- **Live Hosting & Fleet Deploy (`ops/` + `bloodserver`):** Caddy automatic HTTPS template, hardened systemd unit, online WAL SQLite backup + verify, `/healthz` + `/readyz` probe, zero-downtime atomic `deploy-app.sh` with auto-rollback, and fleet deployment via MIT **`bloodserver`**.

---

## 4. The 6 Opt-In Profiles Matrix

Start lean with the profile that matches your product, then compose extra modules with `spine add <module>` when needed:

| Profile | Best For | Default Modules / Packages | Deploy Target | CLI Command |
|---|---|---|---|---|
| **`site`** | Marketing sites, personal brands (`personal-henry`, `personal-indy`), blogs, docs | `ui` (`bloodui.site` + SEO), `contract`, `guard` (zero SQLite/auth/payments bloat) | **Static Edge CDN** (zero server runtime) | `spine new acme-site --profile site --out ./acme-site` |
| **`tool`** | Local CLIs, MCP utilities, internal dev/ops binaries | `flows`, `observe`, `contract`, `guard`, `web_core`, `mcp_kit`, `bsqlite` | **Single Native Binary** (`bloodserver` / local / CI) | `spine new acme-tool --profile tool --out ./acme-tool` |
| **`desktop`** | Local-first macOS apps (`decidy`, native cockpits) | `ui`, `flows`, `macos` (`macos_shell`), `observe`, `contract`, `guard`, `web_core`, `mcp_kit`, `bsqlite` | **Native macOS `.app` Bundle** (SHA-256 auto-updater) | `spine new acme-desk --profile desktop --out ./acme-desk` |
| **`saas`** | Multi-tenant web products (`eddy`, `unstucky`, `yappy`, `scaly`, `findy`) | All 12 Core Features (`guard`, `contract`, `web_core`, `auth`, `jobs`, `payments`, `storage`, `connectors`, `notify`, `mcp_kit`, `ui`, `flows`, `observe`, `otel`, `support`) | **Stateful `bloodserver` / Hardened VPS** (Caddy + systemd + atomic swap) | `spine new acme-saas --profile saas --out ./acme-saas` |
| **`ai`** | Agentic & LLM-powered commercial apps | `saas` + **`openvein`** LLM router/Pi loop slot | **Stateful `bloodserver` / Hardened VPS** | `spine new acme-ai --profile ai --out ./acme-ai` |
| **`media`** | Creative, video, audio & 3D apps (`story`, headless renderers) | `tool` + `getzeny.media` (**`hollyblood`**) + `flows` + `observe` | **Stateful `bloodserver` / Compute Node** (VPS or Mac worker) | `spine new acme-studio --profile media --out ./acme-studio` |

### Adding Modules Incrementally

```sh
spine add ui
spine add flows
spine add auth
spine add pay
spine add macos
spine add observe
spine add contract
spine add guard
spine add ai
spine add media
```

Each `spine add <module>` updates `spine.toml`, patches `package.blood` with minimal capability grants, scaffolds the matching tier stub if absent, and is safe to run repeatedly (idempotent).

---

## 5. Exact 5-Tier Strict One-Way DAG Folder Tree

Every `spine` v1.0 application follows the **5-Tier Strict One-Way DAG** layout enforced by `getzeny.guard.check_dag` and `spine check-dag`:

```text
<app-slug>/
├── package.blood                    # Package manifest, minimal caps[], tagged bloodspine/OSS deps
├── spine.toml                       # Spine v1.0 manifest (slug, profile, modules, deploy_target, money_gated)
├── AGENT-MAP.json                   # [Generated Target 8] Agent-native capability map (routes, CLI, MCP, tables, flows)
├── FEATURES.md                      # Human & agent feature/DAG contract summary
├── clot.json                        # Local CI gate, anti-cheat, secret rules & merge queue (zero GitHub Actions)
├── bandage.toml                     # Complexity & public API lint rules (0 findings required)
├── contracts/                       # TIER 0 · Contracts (caps: []) — imports NOTHING from higher tiers
│   ├── app.contract.json            #   Single-source-of-truth spine.contract.v1 specification
│   └── mod.blood                    #   Shared pure contract types & constants
├── generated/                       # GENERATED · Auto-generated by `spine gen` (`getzeny.contract.generate_all`)
│   ├── http_routes.blood            #   [Target 1] Typed HTTP/JSON + SSE dispatcher, auth/CSRF/MoneyGate guards
│   ├── cli_dispatch.blood           #   [Target 2] JSON CLI dispatcher, --help, --dry-run, violation/why/fix
│   ├── mcp_tools.blood              #   [Target 3] Stdio MCP tool descriptors & JSON-RPC dispatcher
│   ├── sdk_blood.blood              #   [Target 4] Typed Blood client SDK structs & request/response builders
│   ├── sdk_ts.ts                    #   [Target 5] Zero-dependency TypeScript Fetch SDK + SpineApiError
│   ├── openapi.json                 #   [Target 6] OpenAPI 3.1.0 + JSON Schema specification
│   └── contract_tests.blood         #   [Target 7] Negative security contract tests (400/401/403/MoneyGate)
├── domain/                          # TIER 1 · Domain (caps: []) — imports contracts/ ONLY; zero I/O, zero Live
│   ├── mod.blood                    #   Pure domain rules, invariants & branded-type logic
│   ├── flows.blood                  #   Durable business workflows composed on getzeny.flows / bloodflows
│   └── ai.blood                     #   [ai profile] Commercial LLM router slot (openvein)
├── data/                            # TIER 2 · Data — imports contracts/, domain/ ONLY
│   ├── mod.blood                    #   SQLite WAL pragmas, migrations & tenant-scoped repositories
│   ├── auth.blood                   #   [auth module] Passwordless sessions, workspaces & RBAC adapter
│   └── payments.blood               #   [pay module] Fail-closed Stripe & Four-Stops test-locked adapter
├── surfaces/                        # TIER 3 · Surfaces — imports contracts/, generated/, domain/, data/ ONLY
│   ├── mod.blood                    #   HTTP / MCP / CLI surface adapters (zero cross-surface sibling imports)
│   ├── ui.blood                     #   Accessible bloodui / getzeny.ui HTML views (XSS-escaped)
│   ├── macos.blood                  #   [desktop profile] Native macOS shell & bundle metadata
│   ├── observe.blood                #   [observe module] Wide-event logs, /metrics & SLO health snapshots
│   └── media.blood                  #   [media profile] Headless hollyblood / getzeny.media pipeline adapter
├── app/                             # TIER 4 · App (Composition Root) — ONLY tier allowed to wire std.sys.*.Live
│   └── main.blood                   #   Binary entrypoint wiring Live capabilities; NOTHING imports app/
└── tests/                           # Hermetic TestAppContext, DAG & Bug-Back security proofs
    └── app_tests.blood
```

### Enforced DAG Rules (`getzeny.guard.check_dag`)

| Rule ID | What It Blocks |
|---|---|
| `UPWARD_IMPORT` | Any lower tier importing a higher tier (e.g., `domain/` importing `data/`, `surfaces/`, or `app/`; `generated/` importing `surfaces/` or `app/`). |
| `GENERATED_IMPORTED_BY_CORE` | `contracts/` or `domain/` importing `generated/`. |
| `CROSS_SURFACE_IMPORT` | Sibling surface groups (e.g., `surfaces/ui.blood` and `surfaces/macos.blood`) importing each other instead of extracting shared logic downward. |
| `LIVE_WIRING_OUTSIDE_APP` | Any reference to `std.sys.<Service>.Live` outside Tier 4 (`app/`). |
| `TIER_CAPS_FORBIDDEN` | Non-empty host capabilities declared in Tier 0 (`contracts/`) or Tier 1 (`domain/`). |
| `IMPORT_CYCLE` | Any cyclic dependency detected by 3-color DFS. |

---

## 6. Backward-Compatibility & Migration Path for `getzeny`

### `v0.3.x` -> `v1.0` Compatibility Guarantee

Existing `getzeny` apps (`eddy`, `unstucky` [`apps/stucky`], `yappy` [`apps/yaptocash`], `scaly`, `story`, `findy`) and `decidy` remain **100% source-compatible**:

- **Package names stay stable:** Every existing `getzeny.*` package identifier (`getzeny.guard`, `getzeny.contract`, `getzeny.observe`, `getzeny.web_core`, `getzeny.auth`, `getzeny.jobs`, `getzeny.payments`, `getzeny.storage`, `getzeny.connectors`, `getzeny.notify`, `getzeny.mcp_kit`, `getzeny.ui`, `getzeny.flows`, `getzeny.otel`, `getzeny.support`, `getzeny.macos_shell`, `getzeny.media`) continues to resolve without renaming imports.
- **Manifest compatibility:** `spine.toml` is the canonical v1.0 manifest while legacy `spine.json` remains readable via `spine doctor` and `spine add`.
- **Scaffolder compatibility:** `scripts/new-app.sh` remains supported as a legacy POSIX scaffolder while `packages/cli` (`spine`) is the primary unified CLI.

### Migrating `getzeny/apps/*` to Tagged `bloodspine` Imports

1. **Pin tagged `.Git` dependencies** in the app's `package.blood` (only the modules its profile uses):
   ```blood
   Dep {
       name: "getzeny.guard",
       source: .Git {
           url: "https://github.com/henriquemeireles7/spine.git",
           tag: "v1.0.0",
           path: "packages/guard"
       },
       caps: []
   }
   ```
2. **Adopt the 5-Tier DAG + contract codegen incrementally:** Add `contracts/app.contract.json`, run `spine gen`, and enforce `spine verify` (`doctor` + `check-dag` + `check-gen`) on every change.
3. **Verify through the `clot` gate:**
   ```sh
   sh scripts/check-layer-wall.sh
   spine verify . --json
   blood check
   blood test
   bandage . && bandage complexity .
   clot check . --strict && clot secrets .
   ```

---

## 7. Related Documents

- [README.md](README.md) — 60-second `spine` v1.0 CLI walkthrough, 5-tier DAG overview, profile matrix, and Blood Stack index.
- [CONTRACT.md](CONTRACT.md) — Frozen layer-wall contract, safety boundaries, and quality gates.
- [ops/README.md](ops/README.md) — Production VPS hosting, Caddy/systemd templates, backup/restore runbook, and atomic deploy verification.
