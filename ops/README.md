# bloodspine Live Hosting & Deploy Pack (`ops/`)

Reusable, zero-secret, POSIX-safe templates and scripts for hosting **one or many** compiled Blood apps built on `bloodspine` behind automatic HTTPS on a single Linux VPS.

## Deploy Split: Static-Edge (`site`) vs Stateful-VPS (`bloodserver`)

Spine cleanly separates **$0/mo static edge sites** from **stateful Blood + SQLite VPS apps** so landing pages, blogs, and docs never share blast radius or compute with production databases:

| Spine Profile | Target | Manifest Template | Deployer | Needs VPS / SQLite? |
|---|---|---|---|---|
| **`site`** (landing, docs, blog, personal sites) | Cloudflare Pages / Static Edge CDN | `ops/bloodserver/static-edge.json.template` (`bloodserver_deploy.SiteDeploySpec`) | `ops/scripts/deploy-static-edge.sh` (`--dry-run` default) | **No** ($0/mo edge CDN, zero DB/secrets) |
| **`tool` / `saas` / `ai` / `media`** (dynamic apps) | Stateful Linux VPS managed by **`bloodserver`** | `ops/bloodserver/spine-deploy.json.template` (`bloodserver_deploy.DeploySpec`) | `bloodserver` SSH deploy or `ops/scripts/deploy-app.sh` | **Yes** (atomic `current` swap, SQLite WAL backup, Caddy TLS, `/healthz`+`/readyz`) |

### Static-Edge Dry-Run (`site` Profile)

```sh
sh ops/scripts/deploy-static-edge.sh \
  --dist ./dist \
  --project spine-site \
  --domain spine.example.com \
  --dry-run
```

Validates `index.html`, `sitemap.xml`, `robots.txt`, Cloudflare Pages security `_headers`, zero forbidden `.sqlite`/`.env`/`.key` files, and zero leaked secret patterns before printing the exact `wrangler pages deploy` plan. Live execution requires both `--execute` and `--confirm-live <project>`.

## Contents

| Path | Purpose |
|---|---|
| `ops/bloodserver/spine-deploy.json.template` | Stateful VPS deploy manifest aligned with `bloodserver_deploy.DeploySpec` (atomic release swap, `/healthz` + `/readyz` probe, SQLite WAL backup hook, Caddy automatic TLS). |
| `ops/bloodserver/static-edge.json.template` | Static-site edge CDN manifest aligned with `bloodserver_deploy.SiteDeploySpec` for `site` profile apps (Cloudflare Pages, zero VPS). |
| `ops/scripts/deploy-static-edge.sh` | Safe `--dry-run`-default static edge deployer validating `index.html`, `sitemap.xml`, `robots.txt`, `_headers`, and zero secrets. |
|---|---|
| `ops/caddy/Caddyfile.template` | Automatic HTTPS reverse proxy, HSTS, strict security headers, zstd/gzip, `/healthz` active checks, body limits, single-app + multi-app examples (`yaptocash`, `eddy`, `scaly`, `stucky`). |
| `ops/systemd/blood-app.service.template` | Hardened `systemd` unit (`ProtectSystem=strict`, `NoNewPrivileges=yes`, `PrivateTmp=yes`, `MemoryMax=512M`, `ReadWritePaths=/var/lib/${APP_NAME}`). |
| `ops/scripts/backup-sqlite.sh` | Online WAL-safe SQLite backup (`sqlite3 .backup` with lock-checked fallback), `.sha256` checksum, `--keep N` retention rotation, and `--verify` integrity check. |
| `ops/scripts/probe-health.sh` | Retrying `/healthz` + `/readyz` HTTP probe outputting machine-readable JSON `{ok, healthz_status, readyz_status, latency_ms}`. |
| `ops/scripts/deploy-app.sh` | Zero-downtime atomic release helper with `--dry-run`, SHA-256 verification, preflight `doctor` check, pre-deploy SQLite backup, atomic `current` symlink flip, health probe, and automatic rollback on failure. |
| `ops/tests/verify-ops.sh` | Self-contained end-to-end test suite covering syntax, WAL backups, checksum/integrity verify, pruning, health probing, `--dry-run`, and live atomic swap + rollback. |

---

## Standard Host Directory Layout

```text
/opt/getzeny/<app>/
  releases/
    20261228T034500Z/
      <app>                 # Compiled Blood binary (0755)
      <app>.sha256          # Recorded binary SHA-256
  current -> releases/...   # Atomically flipped symlink

/var/lib/<app>/
  <app>.db                  # SQLite WAL database (+ -wal, -shm)
  blobs/                    # Optional local content-addressed storage

/var/backups/getzeny/<app>/
  <app>-20261228T034500Z.sqlite
  <app>-20261228T034500Z.sqlite.sha256

/etc/getzeny/<app>.env      # Per-app env secrets (root:<app>, mode 0640)
```

---

## Quickstart: Host 1 App (`<app>.getzeny.app`)

### 1. Create Dedicated Service User & Directories

```sh
APP_NAME=eddy
APP_PORT=8081

sudo useradd --system --home-dir "/var/lib/${APP_NAME}" --shell /usr/sbin/nologin "${APP_NAME}"
sudo install -d -o root -g "${APP_NAME}" -m 0755 "/opt/getzeny/${APP_NAME}/releases"
sudo install -d -o "${APP_NAME}" -g "${APP_NAME}" -m 0750 "/var/lib/${APP_NAME}"
sudo install -d -o root -g root -m 0700 "/var/backups/getzeny/${APP_NAME}"
sudo install -d -o root -g root -m 0755 /etc/getzeny
```

### 2. Provision Per-App Environment File (Never Commit Secrets)

```sh
sudo tee "/etc/getzeny/${APP_NAME}.env" >/dev/null <<'EOF'
APP_ENV=production
APP_HOST=127.0.0.1
APP_PORT=8081
DATABASE_PATH=/var/lib/eddy/eddy.db
PAYMENT_MODE=test
SESSION_SECRET=REPLACE_WITH_GENERATED_SECRET_OUTSIDE_GIT
EOF
sudo chown "root:${APP_NAME}" "/etc/getzeny/${APP_NAME}.env"
sudo chmod 0640 "/etc/getzeny/${APP_NAME}.env"
```

### 3. Install Hardened `systemd` Unit

```sh
export APP_NAME=eddy APP_USER=eddy APP_GROUP=eddy APP_PORT=8081
envsubst '${APP_NAME} ${APP_USER} ${APP_GROUP} ${APP_PORT}' \
  < ops/systemd/blood-app.service.template \
  | sudo tee "/etc/systemd/system/getzeny-${APP_NAME}.service" >/dev/null
sudo systemctl daemon-reload
sudo systemctl enable "getzeny-${APP_NAME}.service"
```

### 4. Configure Caddy Automatic HTTPS

```sh
export APP_DOMAIN=eddy.getzeny.app APP_PORT=8081
envsubst '${APP_DOMAIN} ${APP_PORT}' \
  < ops/caddy/Caddyfile.template \
  | sudo tee /etc/caddy/Caddyfile >/dev/null
sudo caddy validate --config /etc/caddy/Caddyfile
sudo systemctl reload caddy
```

### 5. Hosting Many Apps on One VPS

Assign each Blood app a unique loopback port (`127.0.0.1`), its own system user, `/var/lib/<app>`, `/etc/getzeny/<app>.env`, and `getzeny-<app>.service`:

| App | Subdomain | Path Example | Loopback Port |
|---|---|---|---|
| `yaptocash` | `yaptocash.getzeny.app` | `getzeny.app/yaptocash` | `127.0.0.1:8081` |
| `eddy` | `eddy.getzeny.app` | `getzeny.app/eddy` | `127.0.0.1:8082` |
| `scaly` | `scaly.getzeny.app` | `getzeny.app/scaly` | `127.0.0.1:8083` |
| `stucky` | `stucky.getzeny.app` | `getzeny.app/stucky` | `127.0.0.1:8084` |

See the commented multi-app subdomain and path-prefix blocks inside `ops/caddy/Caddyfile.template`.

---

## Zero-Downtime Deploy Flow

Always run `--dry-run` first, then execute the live atomic deploy:

```sh
# 1. Dry-run (validates binary, SHA-256, and doctor check without mutating host state)
sh ops/scripts/deploy-app.sh \
  --app eddy \
  --binary ./build/eddy \
  --sha256 "$(sha256sum ./build/eddy | awk '{print $1}')" \
  --db /var/lib/eddy/eddy.db \
  --backup-dir /var/backups/getzeny/eddy \
  --url http://127.0.0.1:8082 \
  --dry-run

# 2. Live atomic deploy (pre-deploy WAL backup -> release dir -> atomic current flip -> restart -> health probe -> auto-rollback on failure)
sudo sh ops/scripts/deploy-app.sh \
  --app eddy \
  --binary ./build/eddy \
  --sha256 "$(sha256sum ./build/eddy | awk '{print $1}')" \
  --db /var/lib/eddy/eddy.db \
  --backup-dir /var/backups/getzeny/eddy \
  --url http://127.0.0.1:8082
```

If `/healthz` or `/readyz` fails after restart, `deploy-app.sh` automatically flips `/opt/getzeny/<app>/current` back to the previous release, restarts the service, probes health again, and exits non-zero.

---

## Backup & Restore Runbook

### Automated Backups (Cron / systemd timer)

```sh
# Daily at 03:15 UTC, keeping 14 snapshots
15 3 * * * /opt/getzeny/ops/scripts/backup-sqlite.sh --db /var/lib/eddy/eddy.db --dest /var/backups/getzeny/eddy --keep 14
```

### Verify a Backup Before Relying on It

```sh
sh ops/scripts/backup-sqlite.sh --verify /var/backups/getzeny/eddy/eddy-20261228T031500Z.sqlite
```

This checks both the `.sha256` digest and `PRAGMA integrity_check;` = `ok`.

### Point-in-Time Restore Procedure

```sh
APP_NAME=eddy
BACKUP=/var/backups/getzeny/eddy/eddy-20261228T031500Z.sqlite

# 1. Verify the snapshot before touching production
sh ops/scripts/backup-sqlite.sh --verify "$BACKUP"

# 2. Stop the service cleanly so no writers remain
sudo systemctl stop "getzeny-${APP_NAME}.service"

# 3. Preserve the current DB and remove stale WAL/SHM sidecars
sudo cp -p "/var/lib/${APP_NAME}/${APP_NAME}.db" "/var/lib/${APP_NAME}/${APP_NAME}.db.pre-restore"
sudo rm -f "/var/lib/${APP_NAME}/${APP_NAME}.db-wal" "/var/lib/${APP_NAME}/${APP_NAME}.db-shm"

# 4. Restore snapshot and fix ownership/permissions
sudo install -o "${APP_NAME}" -g "${APP_NAME}" -m 0640 "$BACKUP" "/var/lib/${APP_NAME}/${APP_NAME}.db"

# 5. Start service and prove health
sudo systemctl start "getzeny-${APP_NAME}.service"
sh ops/scripts/probe-health.sh --url http://127.0.0.1:8082 --retries 5
```

---

## Production Security Checklist

- [ ] **Firewall:** Expose only `80/tcp`, `443/tcp`, and `22/tcp` (SSH key-only); bind every Blood app strictly to `127.0.0.1:<port>`.
- [ ] **Process isolation:** One dedicated nologin system user per app, `ProtectSystem=strict`, `NoNewPrivileges=yes`, `PrivateTmp=yes`, `CapabilityBoundingSet=`.
- [ ] **Secrets hygiene:** Store secrets only in `/etc/getzeny/<app>.env` (`0640 root:<app>`); never commit secrets, tokens, or PII to git or logs.
- [ ] **TLS & headers:** Caddy automatic HTTPS with HSTS, `nosniff`, `DENY` framing, `request_body` limits, and stripped `Server` header.
- [ ] **Safe billing defaults:** Keep `PAYMENT_MODE=test` / dry-run flags enabled until explicit founder sign-off.
- [ ] **Verified backups:** Schedule `backup-sqlite.sh` daily and periodically test `--verify` + restore into a temp directory.

---

## Automated Verification

Run the self-contained end-to-end ops test suite (uses only temp directories and an ephemeral loopback port):

```sh
sh ops/tests/verify-ops.sh
```
