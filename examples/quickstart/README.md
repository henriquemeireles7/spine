# `spine` 60-Second Quickstart (`starter-app` & `spine` CLI)

Go from a fresh checkout to a running single-binary Blood app in under 60 seconds with zero monorepo hacks and zero external databases.

## Prerequisites

- [Blood](https://blood-lang.org) `0.0.23` toolchain on `PATH`

## Path 1: Run `starter-app` Directly

From the root of the `spine` repository:

```sh
# 1. Verify workspace types and build the starter-app binary
mkdir -p build
blood check
blood build starter_app.main -o build/starter-app

# 2. Run read-only self-diagnostics
./build/starter-app doctor

# 3. Boot locally against an isolated temp SQLite WAL DB and storage directory
TMP_DIR="$(mktemp -d)"
./build/starter-app serve \
  --host 127.0.0.1 \
  --port 8080 \
  --db "$TMP_DIR/starter.db" \
  --storage "$TMP_DIR/storage"
```

Verify health in another terminal:

```sh
curl -sS http://127.0.0.1:8080/healthz
curl -sS http://127.0.0.1:8080/readyz
```

## Path 2: Scaffold & Verify a Fresh 5-Tier DAG App with `spine`

```sh
# 1. Build the unified `spine` CLI
mkdir -p build && blood build spine.cli.main -o build/spine
./build/spine --help

# 2. Scaffold a new app (profiles: site | tool | desktop | saas | ai | media)
APP_DIR="$(mktemp -d)/acme-app"
./build/spine new acme-app --name "Acme App" --profile saas --out "$APP_DIR"

# 3. Preview 8-target contract codegen (read-only), then generate
./build/spine gen "$APP_DIR" --dry-run --json
./build/spine gen "$APP_DIR" --json

# 4. Run doctor + 5-tier DAG check + drift check end to end
./build/spine verify "$APP_DIR" --json

# 5. Optional: preview native macOS .app bundle or atomic VPS deploy (dry-run only)
./build/spine bundle --dir "$APP_DIR" --out "$APP_DIR/dist" --dry-run
./build/spine deploy --dir "$APP_DIR" --dry-run --json
```

## Next Steps

- Explore `starter-app/FEATURES.md` and `starter-app/spine.toml` to see how profiles map to modules.
- Read [../../FRAMEWORK.md](../../FRAMEWORK.md) for the 12 Principles, 6 Profiles, and 5-Tier DAG rules.
- Read [../../ops/README.md](../../ops/README.md) when you are ready to deploy with Caddy, systemd, and WAL-safe SQLite backups.
