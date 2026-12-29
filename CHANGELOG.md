# Changelog

All notable changes to `spine` are documented in this file.

## [1.0.0] - 2026-12-29

### Added
- Full 19-member Blood `0.0.23` workspace covering all 12 Core Features (`guard`, `contract`, `web-core`, `auth`, `jobs`, `payments`, `storage`, `connectors`, `notify`, `mcp-kit`, `ui`, `flows`, `observe`, `otel`, `support`, `macos-shell`), opt-in `media` (`hollyblood`), unified `spine` CLI (`packages/cli`), and runnable `starter-app/`.
- Strict 5-Tier One-Way DAG verifier (`spine check-dag`), deterministic 8-target contract codegen (`spine gen` / `spine check-gen`), and combined `spine verify --json`.
- 6 opt-in profiles (`site`, `tool`, `desktop`, `saas`, `ai`, `media`) and VPS hosting templates (`ops/`).
- `examples/quickstart/README.md`, `AGENTS.md`, `CONTRIBUTING.md`, `SECURITY.md`, and `LICENSE` (`Apache-2.0`).

### Changed
- Standardized license to `Apache-2.0` across `LICENSE` and `README.md`.
- Sanitized test fixtures in `packages/media` to use `/tmp/spine-media-test/...` with zero hardcoded host paths.
