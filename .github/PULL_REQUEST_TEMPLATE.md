## Summary

<!-- Briefly describe what this PR changes and why. -->

## Type of Change

- [ ] Bug fix (`fix:`)
- [ ] Feature (`feat:`)
- [ ] Performance improvement (`perf:`)
- [ ] Documentation / DevEx (`docs:`)
- [ ] Refactor / Tests (`refactor:` / `test:`)

## Verification

- [ ] `blood check` passes with zero errors
- [ ] `blood test` passes with zero skipped or weakened tests
- [ ] `starter-app` builds cleanly and passes `./build/starter-app doctor`
- [ ] `spine` CLI builds cleanly (`blood build spine.cli.main -o build/spine && ./build/spine --help`)
- [ ] `clot check . --strict && clot secrets .` passes (if `clot` is installed)

## Layer & Safety Invariants

- [ ] `packages/guard` and `packages/contract` remain `caps: []` (zero I/O)
- [ ] Strict Layer 3 boundary respected (`packages/*` never import `starter-app` or Layer 4 apps, and never wire `std.sys.*.Live`)
- [ ] Fail-closed auth, tenant isolation, SSRF guards, and payment `test`-mode locks remain intact
- [ ] Zero hardcoded personal paths, live keys, secrets, or private hostnames
