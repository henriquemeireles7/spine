#!/bin/sh
# End-to-end verification suite for ops/ Live Hosting & Deploy Pack.
set -eu

SCRIPT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
OPS_DIR="$(CDPATH= cd -- "${SCRIPT_DIR}/.." && pwd)"
BACKUP_SH="${OPS_DIR}/scripts/backup-sqlite.sh"
PROBE_SH="${OPS_DIR}/scripts/probe-health.sh"
DEPLOY_SH="${OPS_DIR}/scripts/deploy-app.sh"

TMP_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/zeny-ops-verify.XXXXXX")"
SERVER_PID_FILE="${TMP_ROOT}/mock-server.pid"
EXTRA_PIDS=""

cleanup() {
  if [ -f "$SERVER_PID_FILE" ]; then
    pid="$(cat "$SERVER_PID_FILE" 2>/dev/null || true)"
    if [ -n "$pid" ]; then
      kill "$pid" 2>/dev/null || true
    fi
  fi
  for p in $EXTRA_PIDS; do
    kill "$p" 2>/dev/null || true
  done
  rm -rf "$TMP_ROOT"
}
trap cleanup EXIT INT TERM

fail() {
  printf 'FAIL: %s\n' "$1" >&2
  exit 1
}

pass() {
  printf 'PASS: %s\n' "$1"
}

# ---------------------------------------------------------------------------
# 1. POSIX sh syntax check on all ops scripts
# ---------------------------------------------------------------------------
for script in "${OPS_DIR}"/scripts/*.sh "${OPS_DIR}"/tests/*.sh; do
  sh -n "$script" || fail "syntax error in $script"
done
pass "sh -n syntax passed on all ops scripts"

# ---------------------------------------------------------------------------
# 2. Verify templates exist and include mandatory hardening directives
# ---------------------------------------------------------------------------
CADDY_TPL="${OPS_DIR}/caddy/Caddyfile.template"
SYSTEMD_TPL="${OPS_DIR}/systemd/blood-app.service.template"
[ -f "$CADDY_TPL" ] || fail "missing $CADDY_TPL"
[ -f "$SYSTEMD_TPL" ] || fail "missing $SYSTEMD_TPL"

for token in "Strict-Transport-Security" "encode zstd gzip" "health_uri /healthz" "request_body" "yaptocash" "eddy" "scaly" "stucky"; do
  grep -Fq "$token" "$CADDY_TPL" || fail "Caddyfile.template missing: $token"
done
for token in "NoNewPrivileges=yes" "PrivateTmp=yes" "ProtectSystem=strict" "ReadWritePaths=/var/lib/\${APP_NAME}" "MemoryMax=512M" "EnvironmentFile=/etc/getzeny/\${APP_NAME}.env" "Restart=on-failure" "RestartSec=2" "TimeoutStopSec=15"; do
  grep -Fq "$token" "$SYSTEMD_TPL" || fail "blood-app.service.template missing: $token"
done
pass "Caddy and systemd templates verified"

# ---------------------------------------------------------------------------
# 3. backup-sqlite.sh: WAL backup, .sha256, --verify, tamper fail, --keep 2
# ---------------------------------------------------------------------------
command -v sqlite3 >/dev/null 2>&1 || fail "sqlite3 is required for verify-ops.sh"
TEST_DB="${TMP_ROOT}/app.db"
BACKUP_DIR="${TMP_ROOT}/backups"

sqlite3 "$TEST_DB" "
PRAGMA journal_mode=WAL;
CREATE TABLE items(id INTEGER PRIMARY KEY, name TEXT NOT NULL);
INSERT INTO items(name) VALUES ('alpha'), ('beta'), ('gamma');
" >/dev/null

bk1="$(sh "$BACKUP_SH" --db "$TEST_DB" --dest "$BACKUP_DIR" --keep 2)"
[ -f "$bk1" ] || fail "backup file not created: $bk1"
[ -f "${bk1}.sha256" ] || fail "checksum file not created: ${bk1}.sha256"

verify_out="$(sh "$BACKUP_SH" --verify "$bk1")"
printf '%s\n' "$verify_out" | grep -Fq "integrity=ok" || fail "verify output missing integrity=ok: $verify_out"

row_count="$(sqlite3 "$bk1" "SELECT count(*) FROM items;")"
[ "$row_count" = "3" ] || fail "expected 3 rows in WAL backup, got: $row_count"

# Negative test: corrupt copy must fail --verify
corrupt_bk="${TMP_ROOT}/corrupt.sqlite"
cp "$bk1" "$corrupt_bk"
cp "${bk1}.sha256" "${corrupt_bk}.sha256"
printf 'tampered' >> "$corrupt_bk"
if sh "$BACKUP_SH" --verify "$corrupt_bk" >/dev/null 2>&1; then
  fail "expected --verify to reject tampered backup"
fi

# Create 3 more backups (total 4) with --keep 2 -> only 2 must remain, and sibling prefix app-prod-* must survive
sibling_bk="${BACKUP_DIR}/app-prod-20260101T000000Z-000.sqlite"
cp "$bk1" "$sibling_bk"
cp "${bk1}.sha256" "${sibling_bk}.sha256"

bk2="$(sh "$BACKUP_SH" --db "$TEST_DB" --dest "$BACKUP_DIR" --keep 2)"
bk3="$(sh "$BACKUP_SH" --db "$TEST_DB" --dest "$BACKUP_DIR" --keep 2)"
bk4="$(sh "$BACKUP_SH" --db "$TEST_DB" --dest "$BACKUP_DIR" --keep 2)"

[ -f "$sibling_bk" ] || fail "backup-sqlite.sh pruned sibling prefix backup: $sibling_bk"
rm -f "$sibling_bk" "${sibling_bk}.sha256"

sqlite_count="$(find "$BACKUP_DIR" -maxdepth 1 -name '*.sqlite' | wc -l | tr -d ' ')"
sha_count="$(find "$BACKUP_DIR" -maxdepth 1 -name '*.sqlite.sha256' | wc -l | tr -d ' ')"
[ "$sqlite_count" = "2" ] || fail "expected 2 backups after --keep 2, found: $sqlite_count"
[ "$sha_count" = "2" ] || fail "expected 2 .sha256 files after --keep 2, found: $sha_count"
[ ! -e "$bk1" ] || fail "oldest backup should have been pruned: $bk1"
[ ! -e "$bk2" ] || fail "second oldest backup should have been pruned: $bk2"
[ -f "$bk3" ] || fail "expected bk3 to remain: $bk3"
[ -f "$bk4" ] || fail "expected bk4 to remain: $bk4"

# Fallback mode check: fail closed on non-empty WAL, succeed on checkpointed DB
FB_DB="${TMP_ROOT}/fallback.db"
FB_DIR="${TMP_ROOT}/fallback-backups"
sqlite3 "$FB_DB" "PRAGMA journal_mode=DELETE; CREATE TABLE t(x); INSERT INTO t VALUES (1);" >/dev/null
printf 'uncheckpointed' > "${FB_DB}-wal"
if BACKUP_SQLITE_FORCE_FALLBACK=1 sh "$BACKUP_SH" --db "$FB_DB" --dest "$FB_DIR" >/dev/null 2>&1; then
  fail "expected fallback mode to fail closed when non-empty -wal sidecar exists"
fi
rm -f "${FB_DB}-wal"
fb_bk="$(BACKUP_SQLITE_FORCE_FALLBACK=1 sh "$BACKUP_SH" --db "$FB_DB" --dest "$FB_DIR" 2>/dev/null)"
sh "$BACKUP_SH" --verify "$fb_bk" >/dev/null || fail "fallback backup failed --verify"
pass "backup-sqlite.sh WAL backup, SHA-256 verify, tamper detection, --keep 2 rotation, and fallback safety verified"

# ---------------------------------------------------------------------------
# 4. Helper: pick a free loopback port & build mock Blood app binaries
# ---------------------------------------------------------------------------
command -v python3 >/dev/null 2>&1 || fail "python3 is required for mock HTTP server in verify-ops.sh"
TEST_PORT="$(python3 -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1]); s.close()')"
BASE_URL="http://127.0.0.1:${TEST_PORT}"

make_mock_binary() {
  out_path="$1"
  version_label="$2"
  healthz_code="$3"
  readyz_code="$4"

  cat > "$out_path" <<EOF
#!/bin/sh
set -eu
if [ "\${1:-}" = "--doctor" ] || [ "\${1:-}" = "doctor" ]; then
  printf '{"ok":true,"version":"%s"}\n' "${version_label}"
  exit 0
fi
exec python3 - "${TEST_PORT}" "${healthz_code}" "${readyz_code}" "${version_label}" <<'PYEOF'
import http.server
import socketserver
import sys

port = int(sys.argv[1])
h_code = int(sys.argv[2])
r_code = int(sys.argv[3])
ver = sys.argv[4]

class ReuseTCPServer(socketserver.TCPServer):
    allow_reuse_address = True

class Handler(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path == "/healthz":
            code = h_code
        elif self.path == "/readyz":
            code = r_code
        else:
            code = 200
        body = ('{"version":"' + ver + '","status":' + str(code) + '}').encode("utf-8")
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)
    def log_message(self, format, *args):
        pass

with ReuseTCPServer(("127.0.0.1", port), Handler) as httpd:
    httpd.serve_forever()
PYEOF
EOF
  chmod 0755 "$out_path"
}

BIN_V1="${TMP_ROOT}/demoapp-v1"
BIN_V2_BAD="${TMP_ROOT}/demoapp-v2-bad"
BIN_V3="${TMP_ROOT}/demoapp-v3"
make_mock_binary "$BIN_V1" "v1" 200 200
make_mock_binary "$BIN_V2_BAD" "v2-bad" 200 503
make_mock_binary "$BIN_V3" "v3" 200 200

DEPLOY_BASE="${TMP_ROOT}/opt-demoapp"
DEPLOY_BACKUPS="${TMP_ROOT}/deploy-backups"

# Mock service restarter script that swaps the running background process to current/demoapp
RESTART_SH="${TMP_ROOT}/restart-mock.sh"
cat > "$RESTART_SH" <<EOF
#!/bin/sh
set -eu
if [ -f "${SERVER_PID_FILE}" ]; then
  old_pid="\$(cat "${SERVER_PID_FILE}" 2>/dev/null || true)"
  if [ -n "\$old_pid" ]; then
    kill "\$old_pid" 2>/dev/null || true
    # Wait briefly for port release
    i=0
    while kill -0 "\$old_pid" 2>/dev/null && [ "\$i" -lt 20 ]; do
      sleep 0.1
      i=\$((i + 1))
    done
  fi
fi
"${DEPLOY_BASE}/current/demoapp" serve >/dev/null 2>&1 &
echo "\$!" > "${SERVER_PID_FILE}"
sleep 0.2
EOF
chmod 0755 "$RESTART_SH"

# ---------------------------------------------------------------------------
# 5. deploy-app.sh --dry-run (must not mutate disk)
# ---------------------------------------------------------------------------
dry_out="$(sh "$DEPLOY_SH" \
  --app demoapp \
  --binary "$BIN_V1" \
  --base-dir "$DEPLOY_BASE" \
  --db "$TEST_DB" \
  --backup-dir "$DEPLOY_BACKUPS" \
  --url "$BASE_URL" \
  --restart-cmd "$RESTART_SH" \
  --dry-run)"

printf '%s\n' "$dry_out" | grep -Fq "[dry-run] atomic flip:" || fail "dry-run output missing atomic flip plan"
[ ! -e "${DEPLOY_BASE}/current" ] || fail "dry-run must not create current symlink"
[ ! -d "$DEPLOY_BACKUPS" ] || fail "dry-run must not create backup directory"
pass "deploy-app.sh --dry-run verified (zero mutations)"

# ---------------------------------------------------------------------------
# 6. Live deploy v1 + probe-health.sh JSON verification
# ---------------------------------------------------------------------------
v1_sha="$(sha256sum "$BIN_V1" | awk '{print $1}')"
sh "$DEPLOY_SH" \
  --app demoapp \
  --binary "$BIN_V1" \
  --sha256 "$v1_sha" \
  --base-dir "$DEPLOY_BASE" \
  --db "$TEST_DB" \
  --backup-dir "$DEPLOY_BACKUPS" \
  --url "$BASE_URL" \
  --probe-retries 5 \
  --probe-delay 1 \
  --restart-cmd "$RESTART_SH" >/dev/null

v1_target="$(readlink "${DEPLOY_BASE}/current")"
[ -d "$v1_target" ] || fail "v1 current symlink target does not exist"
[ -f "${v1_target}/demoapp" ] || fail "v1 binary missing in release dir"

probe_json="$(sh "$PROBE_SH" --url "$BASE_URL" --timeout 2 --retries 2)"
python3 -c '
import json, sys
d = json.loads(sys.argv[1])
assert d["ok"] is True, d
assert d["healthz_status"] == 200, d
assert d["readyz_status"] == 200, d
assert isinstance(d["latency_ms"], int) and d["latency_ms"] >= 0, d
' "$probe_json" || fail "probe-health.sh returned invalid healthy JSON: $probe_json"

pre_deploy_bks="$(find "$DEPLOY_BACKUPS" -maxdepth 1 -name '*.sqlite' | wc -l | tr -d ' ')"
[ "$pre_deploy_bks" -ge 1 ] || fail "expected pre-deploy backup to be created"
pass "live deploy v1 + probe-health.sh JSON contract verified"

# ---------------------------------------------------------------------------
# 7. Failed deploy v2 (readyz=503) -> automatic rollback to v1
# ---------------------------------------------------------------------------
if sh "$DEPLOY_SH" \
  --app demoapp \
  --binary "$BIN_V2_BAD" \
  --base-dir "$DEPLOY_BASE" \
  --db "$TEST_DB" \
  --backup-dir "$DEPLOY_BACKUPS" \
  --url "$BASE_URL" \
  --probe-timeout 2 \
  --probe-retries 2 \
  --probe-delay 0 \
  --restart-cmd "$RESTART_SH" >/dev/null 2>&1; then
  fail "expected unhealthy v2 deploy to exit non-zero and roll back"
fi

after_rb_target="$(readlink "${DEPLOY_BASE}/current")"
[ "$after_rb_target" = "$v1_target" ] || fail "rollback did not restore current symlink to v1 (got=$after_rb_target want=$v1_target)"

live_ver="$(curl -sS "${BASE_URL}/" | python3 -c 'import json,sys; print(json.load(sys.stdin)["version"])')"
[ "$live_ver" = "v1" ] || fail "expected live service to be restored to v1 after rollback, got: $live_ver"

sh "$PROBE_SH" --url "$BASE_URL" --timeout 2 --retries 2 >/dev/null || fail "service unhealthy after rollback"
pass "deploy-app.sh automatic rollback on failed health probe verified"

# ---------------------------------------------------------------------------
# 8. Healthy upgrade v1 -> v3 + SHA-256 mismatch guard
# ---------------------------------------------------------------------------
if sh "$DEPLOY_SH" \
  --app demoapp \
  --binary "$BIN_V3" \
  --sha256 "0000000000000000000000000000000000000000000000000000000000000000" \
  --base-dir "$DEPLOY_BASE" \
  --url "$BASE_URL" \
  --restart-cmd "$RESTART_SH" >/dev/null 2>&1; then
  fail "expected mismatched --sha256 to abort deploy"
fi

v3_sha="$(sha256sum "$BIN_V3" | awk '{print $1}')"
sh "$DEPLOY_SH" \
  --app demoapp \
  --binary "$BIN_V3" \
  --sha256 "$v3_sha" \
  --base-dir "$DEPLOY_BASE" \
  --db "$TEST_DB" \
  --backup-dir "$DEPLOY_BACKUPS" \
  --url "$BASE_URL" \
  --probe-retries 5 \
  --probe-delay 1 \
  --restart-cmd "$RESTART_SH" >/dev/null

v3_target="$(readlink "${DEPLOY_BASE}/current")"
[ "$v3_target" != "$v1_target" ] || fail "v3 upgrade did not advance current symlink"
live_ver_v3="$(curl -sS "${BASE_URL}/" | python3 -c 'import json,sys; print(json.load(sys.stdin)["version"])')"
[ "$live_ver_v3" = "v3" ] || fail "expected live service version v3, got: $live_ver_v3"
pass "deploy-app.sh atomic upgrade v1 -> v3 and SHA-256 guard verified"

# ---------------------------------------------------------------------------
# 9. bloodserver templates + deploy-static-edge.sh dry-run & safety guards
# ---------------------------------------------------------------------------
STATIC_SH="${OPS_DIR}/scripts/deploy-static-edge.sh"
VPS_TPL="${OPS_DIR}/bloodserver/spine-deploy.json.template"
EDGE_TPL="${OPS_DIR}/bloodserver/static-edge.json.template"
[ -f "$VPS_TPL" ] || fail "missing $VPS_TPL"
[ -f "$EDGE_TPL" ] || fail "missing $EDGE_TPL"
python3 -c '
import json, sys
vps = json.load(open(sys.argv[1]))
edge = json.load(open(sys.argv[2]))
assert vps["dry_run"] is True and vps["health"]["healthz_path"] == "/healthz" and vps["health"]["readyz_path"] == "/readyz"
assert edge["dry_run"] is True and edge["provider"] == "cloudflare-pages" and edge["require_headers"] is True
' "$VPS_TPL" "$EDGE_TPL" || fail "bloodserver JSON templates invalid"

SITE_DIST="${TMP_ROOT}/site-dist"
mkdir -p "$SITE_DIST"
printf '<!doctype html><html><body><h1>Spine</h1></body></html>\n' > "${SITE_DIST}/index.html"
printf '<?xml version="1.0"?><urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9"></urlset>\n' > "${SITE_DIST}/sitemap.xml"
printf 'User-agent: *\nAllow: /\n' > "${SITE_DIST}/robots.txt"
cat > "${SITE_DIST}/_headers" <<'EOF'
/*
  X-Content-Type-Options: nosniff
  X-Frame-Options: DENY
  Referrer-Policy: strict-origin-when-cross-origin
  Content-Security-Policy: default-src 'self'
EOF

edge_out="$(sh "$STATIC_SH" --dist "$SITE_DIST" --project spine-site --domain spine.example.com --dry-run)"
printf '%s\n' "$edge_out" | grep -Fq "wrangler pages deploy" || fail "static-edge dry-run missing deploy plan"
printf '%s\n' "$edge_out" | grep -Fq "[dry-run]" || fail "static-edge dry-run missing dry-run marker"

# Live execute without --confirm-live must fail closed
if sh "$STATIC_SH" --dist "$SITE_DIST" --project spine-site --execute >/dev/null 2>&1; then
  fail "expected --execute without --confirm-live to fail closed"
fi

# Forbidden sqlite artifact must be rejected
touch "${SITE_DIST}/leak.sqlite"
if sh "$STATIC_SH" --dist "$SITE_DIST" --project spine-site --dry-run >/dev/null 2>&1; then
  fail "expected forbidden .sqlite in dist to be rejected"
fi
rm -f "${SITE_DIST}/leak.sqlite"
pass "bloodserver templates and deploy-static-edge.sh verified"

# ---------------------------------------------------------------------------
# 10. Round 10D regressions: backup-offsite, relative symlink rollback, check-domains hardening
# ---------------------------------------------------------------------------
OFFSITE_SH="${OPS_DIR}/scripts/backup-offsite.sh"
OFFSITE_DIR="${TMP_ROOT}/offsite-backups"
KEY_FILE="${TMP_ROOT}/backup.key"
printf 'test-offsite-passphrase-2026\n' > "$KEY_FILE"
chmod 600 "$KEY_FILE"
mkdir -p "$OFFSITE_DIR"
sibling_off="${OFFSITE_DIR}/app-prod-20260101T000000Z-0001.sqlite.gz.enc"
printf 'sibling-protected' > "$sibling_off"

off_json="$(sh "$OFFSITE_SH" --db "$TEST_DB" --dest "$OFFSITE_DIR" --key-file "$KEY_FILE" --prefix app --keep 1 --verify-restore)"
printf '%s\n' "$off_json" | grep -Fq '"restore_verified":true' || fail "backup-offsite.sh --verify-restore failed: $off_json"
[ -f "$sibling_off" ] || fail "backup-offsite.sh pruned sibling prefix backup: $sibling_off"
pass "backup-offsite.sh compression/encryption, --verify-restore, and prefix isolation verified"

# Relative symlink rollback from a different cwd must NOT delete current symlink
v3_rel="releases/$(basename "$v3_target")"
ln -sfn "$v3_rel" "${DEPLOY_BASE}/current"
if (cd /tmp && sh "$DEPLOY_SH" \
  --app demoapp \
  --binary "$BIN_V2_BAD" \
  --base-dir "$DEPLOY_BASE" \
  --db "$TEST_DB" \
  --backup-dir "$DEPLOY_BACKUPS" \
  --url "$BASE_URL" \
  --probe-timeout 2 \
  --probe-retries 2 \
  --probe-delay 0 \
  --restart-cmd "$RESTART_SH" >/dev/null 2>&1); then
  fail "expected unhealthy v2 deploy over relative symlink to fail and roll back"
fi
[ -L "${DEPLOY_BASE}/current" ] || fail "relative symlink rollback deleted current symlink!"
rel_after="$(readlink "${DEPLOY_BASE}/current")"
[ "$rel_after" = "$v3_rel" ] || fail "expected relative symlink '$v3_rel' restored, got '$rel_after'"
pass "deploy-app.sh relative prev_release symlink rollback verified"

# check-domains.sh rejects leading-hyphen hostname and does not glob-expand '*'
DOMAINS_SH="${OPS_DIR}/scripts/check-domains.sh"
bad_dom_json="$(sh "$DOMAINS_SH" --timeout 1 --json "https://-evil.example.com" || true)"
printf '%s\n' "$bad_dom_json" | grep -Fq '"error":"invalid domain hostname"' || fail "check-domains.sh did not reject leading-hyphen host: $bad_dom_json"
glob_dir="${TMP_ROOT}/glob-test"
mkdir -p "$glob_dir"
touch "${glob_dir}/file-a" "${glob_dir}/file-b"
glob_dom_json="$(cd "$glob_dir" && sh "$DOMAINS_SH" --timeout 1 --json '*' || true)"
printf '%s\n' "$glob_dom_json" | grep -Fq '"domain":"*"' || fail "check-domains.sh glob-expanded '*': $glob_dom_json"
printf '%s\n' "$glob_dom_json" | grep -Fq '"error":"invalid domain hostname"' || fail "check-domains.sh did not reject '*': $glob_dom_json"
pass "check-domains.sh leading-hyphen and set -f globbing guards verified"

printf 'ALL OPS VERIFICATION TESTS PASSED\n'
