# Contributing to `spine`

Thank you for your interest in contributing to `spine` — Opinionated, single-binary full-stack Blood framework composing web, SQLite WAL, auth, jobs, payments, UI, and workflows.

Bug reports, documentation improvements, benchmarks, and Pull Requests from outside contributors are welcome.

## Ways to Contribute

- **Report bugs** using the [Bug Report](.github/ISSUE_TEMPLATE/bug_report.yml) form with reproduction steps and environment details.
- **Propose features or improvements** using the [Feature Request](.github/ISSUE_TEMPLATE/feature_request.yml) form or [GitHub Discussions](https://github.com/henriquemeireles7/spine/discussions).
- **Submit Pull Requests** from a fork focused on one clear change with tests.

## Prerequisites (Building from Source)

- **Blood toolchain** pinned in [`blood-toolchain.toml`](blood-toolchain.toml)
- **Clang 16+**
- **Git 2.30+**
- **`clot`** (optional local gate: `https://github.com/henriquemeireles7/clot`)

## Local Development Workflow

1. Fork and clone the repository:
   ```sh
   git clone https://github.com/<your-handle>/spine.git
   cd spine
   ```
2. Run type checks and unit tests:
   ```sh
   blood check
   blood test
   ```
3. Run static hygiene and secret checks before opening a PR:
   ```sh
   clot check . --strict
   clot secrets .
   ```

## Engineering Invariants

- **Architecture:** `spine` sits at Layer 3 of the Blood stack (`Apache-2.0`). Keep `spine` strictly within Layer 3 boundaries—never import higher-layer apps or rebuild lower-layer primitives.
- **Never weaken checks to pass:** Do not skip tests, lower test floors, or suppress lint errors without justification.
- **Zero leaked secrets or personal data:** Never commit `.env` files, API tokens, keys, or private test fixtures.
- **Deterministic CLI / MCP behavior:** Keep machine-readable `--json` outputs sorted and stable where supported.

## Commit Style & Pull Requests

- Use **Conventional Commits** (`feat:`, `fix:`, `perf:`, `refactor:`, `docs:`, `test:`, `chore:`).
- **How fork PRs are checked:** This repository runs zero automated GitHub Actions workflows on untrusted forks. A maintainer reviews your diff and runs the local test and `clot` verification gate before merging.

## License

By contributing to `spine`, you agree that your contributions will be licensed under the repository's `Apache-2.0` [LICENSE](LICENSE).
