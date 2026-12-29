# Starter App — Spine v1.0 Flagship Reference Feature Map

## 1. Product Purpose & Profile
- **App:** `starter-app` (`Starter App` v1.0.0)
- **Profile:** `saas` (multi-profile reference proving all 12 `spine` v1.0 core features live in one native Blood binary)
- **Deploy Target:** `bloodserver` (plus native macOS `.app` bundle via `getzeny.macos_shell`)
- **Safety Posture:** `money_gated = true` (Four-Stops Money Lock; dry-run/test default), strict `TenantScope` isolation, zero-secret-leak wide-event logging

## 2. 5-Tier Strict One-Way DAG Layout
| Tier | File(s) | Responsibility | Allowed Imports |
|---|---|---|---|
| **Tier 0 · Contracts** | `src/contracts.blood`, `AGENT-MAP.json` | Canonical `ContractSpec`, branded IDs (`TenantId`, `UserId`, `Cents`, `SafePath`), `SpineError`, 5-tier DAG model | `getzeny.guard`, `getzeny.contract` (zero I/O) |
| **Tier 1 · Domain** | `src/domain.blood` | Pure business rules, `MoneyGate` policy, `TenantScope` verification, `getzeny.flows` blueprint resolution | Tier 0, `getzeny.guard`, `getzeny.flows` |
| **Tier 2 · Data** | `src/data.blood` | SQLite WAL + schema migrations (`auth`, `jobs`, `payments`, `storage`, `notify`, `observe_errors`), `SpineFlowStore`, `StarterObservability` | Tiers 0–1, Spine data packages |
| **Tier 3 · Surfaces** | `src/surfaces.blood`, `src/surfaces_ui.blood`, `src/mcp_cli.blood` | HTTP/SSE/metrics/OpenAPI/AGENT-MAP endpoints, `bloodui` + SEO dashboard, MCP stdio tools, `doctor`, flagship macOS `bundle`, `bench` | Tiers 0–2 (sibling surfaces isolated) |
| **Tier 4 · App** | `src/main.blood` | Composition root (`starter_app.main`), CLI dispatch, sole binder of `std.sys.Poll.Live` | Tiers 0–3 (nothing imports Tier 4) |

## 3. All 12 Spine v1.0 Features Proven Live
1. **Web Core (`getzeny.web_core`):** Polled HTTP/1.1 + SSE + Range 206 + CSP + CSRF same-origin protection + `/healthz` + `/readyz`.
2. **Compile-Time Guard (`getzeny.guard`):** Branded IDs, `Redacted` secrets, `TenantScope` cross-tenant denial, fail-closed `MoneyGate`, and 5-tier DAG verification.
3. **Contract-First SSOT (`getzeny.contract`):** Single `ContractSpec` driving `/api/openapi.json`, `/api/agent-map.json`, `AGENT-MAP.json`, and zero-drift `doctor` gate.
4. **Observability (`getzeny.observe` + `getzeny.otel`):** Wide-event JSON logs with W3C `traceparent`, automatic secret scrubbing, Prometheus & JSON `/metrics`, fingerprinted SQLite WAL `/api/errors`, and SLO checks.
5. **Auth & Tenancy (`getzeny.auth` + `getzeny.notify`):** Magic-link issuance with dry-run outbox email, session cookies, scoped API keys, and `TenantScope`-verified workspace creation.
6. **Durable Jobs (`getzeny.jobs`):** Idempotent SQLite WAL queue enqueue, queue stats, and live SSE progress streaming.
7. **Verified Storage (`getzeny.storage`):** Content-addressed local blob puts, HMAC-signed expiring share links, and HTTP 206 byte-range reads.
8. **Durable Workflows (`getzeny.flows`):** Transactional `bloodflows` blueprint compilation, idempotent instance transitions (`POST /api/flows/transition`), audit events, and XSS-safe badge/timeline UI models.
9. **Fail-Closed Payments (`getzeny.payments`):** Test-locked Stripe checkout manifests guarded by `MoneyGate` + Four-Stops lock.
10. **Flagship UI & SEO (`getzeny.ui`):** `bloodui` WCAG 2.2 AA light/dark theme tokens, KPI cards, OpenGraph tags, `SoftwareApplication` JSON-LD, and SEO self-audit.
11. **Agent-Native MCP & Support (`getzeny.mcp_kit` + `getzeny.support` + `getzeny.connectors`):** JSON-RPC 2.0 stdio MCP server (`5` tools), dry-run `freewill` support intake, and secret-redacted OTel spans.
12. **Native macOS Chrome (`getzeny.macos_shell`):** Flagship `.app` bundle generator with transparent titlebar, frosted vibrancy, `NSMenu`, `Launcher.swift`, and `desktop-chrome.css`.

## 4. Verification Commands
```sh
blood test starter-app
starter-app doctor
starter-app bench --n 200
starter-app bundle --out /tmp/starter-dist
```
