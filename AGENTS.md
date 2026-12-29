# AGENTS.md — `spine` Contributor Contract

> Claude Code users: [`CLAUDE.md`](CLAUDE.md) loads this file automatically (`@AGENTS.md`). For scaffolding, profile selection, 5-tier DAG workflows, and `starter-app/` guidance, read [`skills/spine/SKILL.md`](skills/spine/SKILL.md).

- **Layer:** Layer 3 Opinionated Full-Stack Blood Framework (`Apache-2.0`, Blood `0.0.23`). Composes Layers 0–2 (`clot`, `bloodkit`, `bloodui`, `bloodflows`, `hollyblood`, `openvein`, `freewill`, `bloodserver`). Lower libraries NEVER import `spine`; `spine` NEVER imports Layer 4 apps.
- **Verify Before Finishing:**
  ```sh
  blood check && blood test
  mkdir -p build && blood build spine.cli.main -o build/spine && ./build/spine --help
  ```
- **Core Invariants:**
  - `packages/guard` and `packages/contract` MUST remain `caps: []` (zero I/O, deterministic pure checks & codegen).
  - Never weaken `check_dag`, `check_drift`, `audit_source`, SSRF IP checks (`packages/connectors`), or fail-closed payment test-mode locks (`packages/payments`).
  - `packages/*` MUST NEVER import `starter-app` or wire `std.sys.*.Live` internally.
  - Keep `starter-app/` compiling and passing `./build/starter-app doctor` whenever core package APIs change.
  - Reuse Layer 0–2 primitives (`bloodkit`, `bloodui`, `bloodflows`, `hollyblood`) instead of duplicating plumbing inside `spine`.
- **CLI / Machine Contract:**
  - `spine` subcommands (`doctor`, `gen`, `check-gen`, `check-dag`, `verify`, `bench`, `deploy`) emit single-document JSON with `--json` on stdout and support `--dry-run` before mutating disk or remote hosts.
  - Exit codes: `0` clean, `1` finding/verification failure, `2` usage error.
- **Zero Leaks / Privacy:**
  - Never commit personal home paths, secrets, API keys, live Stripe keys, or private hostnames.
  - Use temp directories (`std.r#test.TempDir` or `/tmp/spine-*-test/...`) and synthetic fixtures in all tests and examples.
