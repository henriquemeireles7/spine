# `spine` (`bloodspine`) Frozen Contract & Layer Wall

1. **Strict Layer Wall (CI-enforced via `scripts/check-layer-wall.sh`):**
   - `spine` (`bloodspine`) sits at Layer 3. Lower-layer libraries (Layers 0–2) MUST NEVER import `spine`.
   - `packages/*` (including `packages/cli` and `packages/flows`) MUST NEVER depend on or reference `starter-app` or any downstream commercial/personal app (`decidy`, `eddy`, `unstucky`/`stucky`, `yappy`/`yaptocash`, `scaly`, `story`, `findy`, `personal-henry`, `personal-indy`), and MUST NEVER wire `std.sys.*.Live` internally.
   - `starter-app` and `packages/cli` may ONLY depend on `packages/*` (`getzeny.*`), `std`, and approved Blood OSS infra deps (`clot.lib`, `bloodkit`, `bloodui`, `bloodflows`, `bloodserver`, `openvein`, `hollyblood`, `bsqlite`).
2. **Parallel Worktrees:** Always use `clot wt open --name <slug>` -> verify -> commit -> `clot submit` -> `clot wt finish`. Never push directly to `main` after bootstrap. Zero GitHub Actions, zero PRs.
3. **Money & Privacy Safety:** All payment/billing/ad/email outbound actions default to `test` / `dry_run` / `PAUSED` mode (`money_gated: true`). Zero secrets, live keys, vaults, or household PII in git or logs.
4. **Quality Gate:** Every landed change must pass `layer-wall`, `blood check`, `blood test`, `bandage . && bandage complexity .` (0 findings), and `clot check . --strict && clot secrets .`.
