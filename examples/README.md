# `spine` Examples

Runnable single-binary Blood examples that require zero external databases and zero monorepo shortcuts.

| Example | Path | What It Demonstrates |
|---|---|---|
| **60-Second Quickstart** | [`quickstart/`](quickstart/README.md) | Building & running `starter-app` locally + scaffolding and verifying a fresh 5-tier DAG app with `spine new`, `spine gen`, and `spine verify` |
| **Reference App (`starter-app`)** | [`../starter-app/`](../starter-app/FEATURES.md) | Complete 5-tier DAG application wiring all 12 `spine` modules: SQLite WAL, magic-link auth, jobs, test-locked payments, storage, `bloodui`, `bloodflows`, wide-event observability, and stdio MCP |

## Quick Run

From the repository root:

```sh
mkdir -p build && blood build starter_app.main -o build/starter-app
./build/starter-app doctor
./build/starter-app serve --host 127.0.0.1 --port 8080 --db "$(mktemp -d)/starter.db"
```

See [examples/quickstart/README.md](quickstart/README.md) for the full `starter-app` and `spine` CLI walkthrough.
