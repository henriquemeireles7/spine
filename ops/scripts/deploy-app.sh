#!/bin/sh
# Safe zero-downtime atomic deploy helper for Blood apps with preflight doctor,
# pre-deploy WAL SQLite backup, atomic symlink flip, health probe, and auto-rollback.
set -eu

SCRIPT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
BACKUP_SCRIPT="${SCRIPT_DIR}/backup-sqlite.sh"
PROBE_SCRIPT="${SCRIPT_DIR}/probe-health.sh"

APP_NAME=""
BINARY_PATH=""
EXPECTED_SHA256=""
BASE_DIR=""
DB_PATH=""
DB_EXPLICIT=0
BACKUP_DIR=""
KEEP_BACKUPS=14
SERVICE_NAME=""
RESTART_CMD=""
PROBE_URL="http://127.0.0.1:8080"
PROBE_TIMEOUT=3
PROBE_RETRIES=5
PROBE_DELAY=1
DOCTOR_ARG="auto"
SKIP_DOCTOR=0
SKIP_BACKUP=0
DRY_RUN=0

usage() {
  cat <<'EOF'
Usage:
  deploy-app.sh --app <name> --binary <path> [options]

Required:
  --app NAME             App slug (alphanumeric, hyphens, underscores)
  --binary PATH          Path to compiled candidate Blood binary

Options:
  --sha256 HEX           Verify candidate binary matches this SHA-256 hex digest
  --base-dir DIR         Release root directory (default: /opt/getzeny/<app>)
  --db PATH              SQLite DB to back up before deploy (default: /var/lib/<app>/<app>.db if present)
  --backup-dir DIR       Backup directory (default: /var/backups/getzeny/<app>)
  --keep-backups N       Backup retention count (default: 14)
  --service NAME         systemd unit name (default: getzeny-<app>.service)
  --restart-cmd CMD      Custom restart command instead of systemctl restart <service>
  --url BASE_URL         Base URL for probe-health.sh (default: http://127.0.0.1:8080)
  --probe-timeout SEC    Health probe timeout in seconds (default: 3)
  --probe-retries N      Health probe attempts (default: 5)
  --probe-delay SEC      Delay between health probe attempts (default: 1)
  --doctor-arg ARG       Preflight argument for candidate binary (default: auto tries --doctor then doctor)
  --skip-doctor          Skip candidate binary doctor preflight check
  --skip-backup          Skip pre-deploy SQLite backup
  --dry-run              Validate candidate and print all actions without mutating files or services
  -h, --help             Show this help message
EOF
}

die() {
  printf 'deploy-app error: %s\n' "$1" >&2
  exit 1
}

log() {
  printf 'deploy-app: %s\n' "$1"
}

is_positive_int() {
  case "$1" in
    ''|*[!0-9]*|0) return 1 ;;
    *) return 0 ;;
  esac
}

is_nonneg_int() {
  case "$1" in
    ''|*[!0-9]*) return 1 ;;
    *) return 0 ;;
  esac
}

compute_sha256() {
  file="$1"
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$file" | awk '{print $1}'
  elif command -v shasum >/dev/null 2>&1; then
    shasum -a 256 "$file" | awk '{print $1}'
  else
    die "neither sha256sum nor shasum is installed"
  fi
}

run_doctor_preflight() {
  bin="$1"
  if [ "$SKIP_DOCTOR" -eq 1 ]; then
    log "preflight doctor skipped (--skip-doctor)"
    return 0
  fi

  if [ "$DOCTOR_ARG" = "auto" ]; then
    if "$bin" --doctor >/dev/null 2>&1; then
      log "preflight passed: $bin --doctor"
      return 0
    fi
    if "$bin" doctor >/dev/null 2>&1; then
      log "preflight passed: $bin doctor"
      return 0
    fi
    die "preflight failed: candidate binary failed both '--doctor' and 'doctor' checks ($bin)"
  else
    if "$bin" "$DOCTOR_ARG" >/dev/null 2>&1; then
      log "preflight passed: $bin $DOCTOR_ARG"
      return 0
    fi
    die "preflight failed: candidate binary failed '$DOCTOR_ARG' check ($bin)"
  fi
}

atomic_symlink() {
  target="$1"
  link_path="$2"
  link_dir="$(dirname "$link_path")"
  tmp_link="${link_dir}/.current.next.$$"
  rm -f "$tmp_link"
  ln -s "$target" "$tmp_link"
  if mv -Tf "$tmp_link" "$link_path" 2>/dev/null; then
    return 0
  fi
  rm -f "$tmp_link"
  ln -sfn "$target" "$link_path"
}

run_restart() {
  if [ -n "$RESTART_CMD" ]; then
    sh -c "$RESTART_CMD"
  else
    systemctl restart "$SERVICE_NAME"
  fi
}

# Parse CLI arguments
while [ "$#" -gt 0 ]; do
  case "$1" in
    --app)
      [ "$#" -ge 2 ] || die "--app requires a name"
      APP_NAME="$2"
      shift 2
      ;;
    --binary)
      [ "$#" -ge 2 ] || die "--binary requires a path"
      BINARY_PATH="$2"
      shift 2
      ;;
    --sha256)
      [ "$#" -ge 2 ] || die "--sha256 requires a hex digest"
      EXPECTED_SHA256="$2"
      shift 2
      ;;
    --base-dir)
      [ "$#" -ge 2 ] || die "--base-dir requires a directory"
      BASE_DIR="$2"
      shift 2
      ;;
    --db)
      [ "$#" -ge 2 ] || die "--db requires a path"
      DB_PATH="$2"
      DB_EXPLICIT=1
      shift 2
      ;;
    --backup-dir)
      [ "$#" -ge 2 ] || die "--backup-dir requires a directory"
      BACKUP_DIR="$2"
      shift 2
      ;;
    --keep-backups)
      [ "$#" -ge 2 ] || die "--keep-backups requires a positive integer"
      KEEP_BACKUPS="$2"
      shift 2
      ;;
    --service)
      [ "$#" -ge 2 ] || die "--service requires a unit name"
      SERVICE_NAME="$2"
      shift 2
      ;;
    --restart-cmd)
      [ "$#" -ge 2 ] || die "--restart-cmd requires a shell command"
      RESTART_CMD="$2"
      shift 2
      ;;
    --url)
      [ "$#" -ge 2 ] || die "--url requires a base URL"
      PROBE_URL="$2"
      shift 2
      ;;
    --probe-timeout)
      [ "$#" -ge 2 ] || die "--probe-timeout requires seconds"
      PROBE_TIMEOUT="$2"
      shift 2
      ;;
    --probe-retries)
      [ "$#" -ge 2 ] || die "--probe-retries requires a positive integer"
      PROBE_RETRIES="$2"
      shift 2
      ;;
    --probe-delay)
      [ "$#" -ge 2 ] || die "--probe-delay requires seconds"
      PROBE_DELAY="$2"
      shift 2
      ;;
    --doctor-arg)
      [ "$#" -ge 2 ] || die "--doctor-arg requires an argument"
      DOCTOR_ARG="$2"
      shift 2
      ;;
    --skip-doctor)
      SKIP_DOCTOR=1
      shift
      ;;
    --skip-backup)
      SKIP_BACKUP=1
      shift
      ;;
    --dry-run)
      DRY_RUN=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      die "unknown option: $1 (run with --help)"
      ;;
  esac
done

[ -n "$APP_NAME" ] || die "missing --app <name> (run with --help)"
case "$APP_NAME" in
  *[!a-z0-9_-]*|-*|_*|'')
    die "--app must start with [a-z0-9] and contain only [a-z0-9_-] (got: $APP_NAME)"
    ;;
esac

[ -n "$BINARY_PATH" ] || die "missing --binary <path> (run with --help)"
[ -f "$BINARY_PATH" ] || die "candidate binary not found: $BINARY_PATH"
[ -x "$BINARY_PATH" ] || die "candidate binary is not executable (chmod +x): $BINARY_PATH"

[ -x "$BACKUP_SCRIPT" ] || [ -f "$BACKUP_SCRIPT" ] || die "missing backup helper: $BACKUP_SCRIPT"
[ -x "$PROBE_SCRIPT" ] || [ -f "$PROBE_SCRIPT" ] || die "missing probe helper: $PROBE_SCRIPT"

is_positive_int "$KEEP_BACKUPS" || die "--keep-backups must be a positive integer"
is_positive_int "$PROBE_TIMEOUT" || die "--probe-timeout must be a positive integer"
is_positive_int "$PROBE_RETRIES" || die "--probe-retries must be a positive integer"
is_nonneg_int "$PROBE_DELAY" || die "--probe-delay must be a non-negative integer"

[ -n "$BASE_DIR" ] || BASE_DIR="/opt/getzeny/${APP_NAME}"
[ -n "$BACKUP_DIR" ] || BACKUP_DIR="/var/backups/getzeny/${APP_NAME}"
[ -n "$SERVICE_NAME" ] || SERVICE_NAME="getzeny-${APP_NAME}.service"
if [ "$DB_EXPLICIT" -eq 0 ]; then
  DB_PATH="/var/lib/${APP_NAME}/${APP_NAME}.db"
fi

# 1. Verify optional SHA-256 digest before doing anything else
actual_sha256="$(compute_sha256 "$BINARY_PATH")"
if [ -n "$EXPECTED_SHA256" ]; then
  expected_norm="$(printf '%s' "$EXPECTED_SHA256" | tr 'A-Z' 'a-z')"
  if [ "$actual_sha256" != "$expected_norm" ]; then
    die "candidate binary SHA-256 mismatch (expected=$expected_norm actual=$actual_sha256)"
  fi
  log "verified binary sha256=${actual_sha256}"
fi

# 2. Run read-only doctor preflight check on candidate binary
run_doctor_preflight "$BINARY_PATH"

# 3. Inspect current symlink for rollback target
releases_dir="${BASE_DIR}/releases"
current_link="${BASE_DIR}/current"
prev_release=""
prev_release_check=""
if [ -L "$current_link" ]; then
  prev_release="$(readlink "$current_link")"
  case "$prev_release" in
    /*) prev_release_check="$prev_release" ;;
    *) prev_release_check="${BASE_DIR}/${prev_release}" ;;
  esac
fi

stamp="$(date -u +%Y%m%dT%H%M%SZ)"
seq=0
if [ -d "$releases_dir" ]; then
  for existing in "$releases_dir"/"${stamp}"-*; do
    [ -e "$existing" ] || continue
    base_ex="$(basename "$existing")"
    suffix="${base_ex##*-}"
    case "$suffix" in
      ''|*[!0-9]*) continue ;;
    esac
    val="$(printf '%s' "$suffix" | sed 's/^0*//')"
    [ -n "$val" ] || val=0
    if [ "$val" -ge "$seq" ]; then
      seq=$((val + 1))
    fi
  done
fi
[ "$seq" -lt 1000 ] || die "too many releases created in the same second in $releases_dir"
seq_padded="$(printf '%03d' "$seq")"
release_id="${stamp}-${seq_padded}"
release_dir="${releases_dir}/${release_id}"

# Determine whether backup will run
do_backup=0
if [ "$SKIP_BACKUP" -eq 0 ]; then
  if [ -f "$DB_PATH" ]; then
    do_backup=1
  elif [ "$DB_EXPLICIT" -eq 1 ]; then
    die "requested --db file does not exist: $DB_PATH"
  fi
fi

# Dry-run prints complete execution plan without mutating disk or services
if [ "$DRY_RUN" -eq 1 ]; then
  printf '[dry-run] app=%s release=%s sha256=%s\n' "$APP_NAME" "$release_id" "$actual_sha256"
  if [ "$do_backup" -eq 1 ]; then
    printf '[dry-run] pre-deploy backup: sh %s --db %s --dest %s --keep %s\n' \
      "$BACKUP_SCRIPT" "$DB_PATH" "$BACKUP_DIR" "$KEEP_BACKUPS"
  else
    printf '[dry-run] pre-deploy backup: skipped (no database at %s)\n' "$DB_PATH"
  fi
  printf '[dry-run] stage release: mkdir -p %s && cp %s %s/%s && chmod 0755 %s/%s\n' \
    "$release_dir" "$BINARY_PATH" "$release_dir" "$APP_NAME" "$release_dir" "$APP_NAME"
  printf '[dry-run] atomic flip: %s -> %s (previous=%s)\n' \
    "$current_link" "$release_dir" "${prev_release:-none}"
  if [ -n "$RESTART_CMD" ]; then
    printf '[dry-run] restart: %s\n' "$RESTART_CMD"
  else
    printf '[dry-run] restart: systemctl restart %s\n' "$SERVICE_NAME"
  fi
  printf '[dry-run] probe: sh %s --url %s --timeout %s --retries %s --retry-delay %s\n' \
    "$PROBE_SCRIPT" "$PROBE_URL" "$PROBE_TIMEOUT" "$PROBE_RETRIES" "$PROBE_DELAY"
  printf '[dry-run] rollback plan on probe failure: restore %s -> %s and restart\n' \
    "$current_link" "${prev_release:-<remove>}"
  exit 0
fi

# 4. Pre-deploy SQLite WAL backup
if [ "$do_backup" -eq 1 ]; then
  backup_out="$(sh "$BACKUP_SCRIPT" --db "$DB_PATH" --dest "$BACKUP_DIR" --keep "$KEEP_BACKUPS")"
  log "pre-deploy backup created: ${backup_out}"
fi

# 5. Stage immutable release directory
mkdir -p "$release_dir"
cp -p "$BINARY_PATH" "${release_dir}/${APP_NAME}"
chmod 0755 "${release_dir}/${APP_NAME}"
printf '%s  %s\n' "$actual_sha256" "$APP_NAME" > "${release_dir}/${APP_NAME}.sha256"

# 6. Atomically flip current symlink -> new release
atomic_symlink "$release_dir" "$current_link"
log "symlink flipped: ${current_link} -> ${release_dir}"

# 7. Restart service and verify live health; roll back automatically on failure
rollback_deploy() {
  reason="$1"
  printf 'deploy-app: FAILED (%s); initiating automatic rollback\n' "$reason" >&2
  if [ -n "$prev_release" ] && [ -d "$prev_release_check" ]; then
    atomic_symlink "$prev_release" "$current_link"
    log "rolled back symlink: ${current_link} -> ${prev_release}"
    if run_restart; then
      rb_probe="$(sh "$PROBE_SCRIPT" --url "$PROBE_URL" --timeout "$PROBE_TIMEOUT" --retries "$PROBE_RETRIES" --retry-delay "$PROBE_DELAY" || true)"
      log "post-rollback health probe: ${rb_probe}"
    else
      printf 'deploy-app: CRITICAL rollback restart failed\n' >&2
    fi
  else
    rm -f "$current_link"
    printf 'deploy-app: no previous release to roll back to; removed %s\n' "$current_link" >&2
  fi
  exit 1
}

if ! run_restart; then
  rollback_deploy "service restart failed"
fi

probe_out=""
if probe_out="$(sh "$PROBE_SCRIPT" --url "$PROBE_URL" --timeout "$PROBE_TIMEOUT" --retries "$PROBE_RETRIES" --retry-delay "$PROBE_DELAY")"; then
  log "deploy succeeded: release=${release_id} health=${probe_out}"
  exit 0
else
  log "health probe failed: ${probe_out}"
  rollback_deploy "health probe failed"
fi
