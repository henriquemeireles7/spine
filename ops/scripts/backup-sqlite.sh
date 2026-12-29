#!/bin/sh
# Online WAL-safe SQLite backup with SHA-256 checksum, retention rotation, and --verify.
set -eu

KEEP_DEFAULT=14
MODE="backup"
DB_PATH=""
DEST_DIR=""
VERIFY_FILE=""
KEEP="$KEEP_DEFAULT"
PREFIX=""
DRY_RUN=0

usage() {
  cat <<'EOF'
Usage:
  backup-sqlite.sh --db <sqlite-path> --dest <backup-dir> [--keep N] [--prefix NAME] [--dry-run]
  backup-sqlite.sh <sqlite-path> <backup-dir> [--keep N]
  backup-sqlite.sh --verify <backup-file>

Options:
  --db PATH        Source SQLite database file (WAL-safe via sqlite3 .backup)
  --dest DIR       Directory to store timestamped .sqlite backups and .sha256 files
  --keep N         Number of newest backups to retain (default: 14)
  --prefix NAME    Filename prefix (default: basename of --db without extension)
  --verify FILE    Verify SHA-256 checksum and PRAGMA integrity_check on a backup file
  --dry-run        Print planned backup and pruning actions without modifying files
  -h, --help       Show this help message
EOF
}

die() {
  printf 'backup-sqlite error: %s\n' "$1" >&2
  exit 1
}

is_positive_int() {
  case "$1" in
    ''|*[!0-9]*) return 1 ;;
    0) return 1 ;;
    *) return 0 ;;
  esac
}

validate_safe_path() {
  case "$1" in
    *"'"*|*"
"*)
      die "path contains unsupported single quote or newline: $1"
      ;;
  esac
}

compute_sha256() {
  file="$1"
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$file" | awk '{print $1}'
  elif command -v shasum >/dev/null 2>&1; then
    shasum -a 256 "$file" | awk '{print $1}'
  else
    die "neither sha256sum nor shasum is installed; install coreutils to compute checksums"
  fi
}

check_active_writers() {
  db="$1"
  if command -v lsof >/dev/null 2>&1; then
    if lsof -- "$db" >/dev/null 2>&1; then
      return 1
    fi
  elif command -v fuser >/dev/null 2>&1; then
    if fuser "$db" >/dev/null 2>&1; then
      return 1
    fi
  fi
  return 0
}

verify_backup() {
  target="$1"
  [ -f "$target" ] || die "backup file not found: $target"
  [ -r "$target" ] || die "backup file is not readable: $target"

  sha_file="${target}.sha256"
  [ -f "$sha_file" ] || die "checksum file missing: $sha_file"

  expected_hash="$(awk 'NR==1 {print $1}' "$sha_file")"
  [ -n "$expected_hash" ] || die "checksum file is empty or malformed: $sha_file"

  actual_hash="$(compute_sha256 "$target")"
  if [ "$expected_hash" != "$actual_hash" ]; then
    die "SHA-256 mismatch for $target (expected=$expected_hash actual=$actual_hash)"
  fi

  command -v sqlite3 >/dev/null 2>&1 || die "sqlite3 is required for --verify integrity_check"

  if sqlite3 -readonly "$target" "PRAGMA integrity_check;" >/dev/null 2>&1; then
    integrity="$(sqlite3 -readonly "$target" "PRAGMA integrity_check;")"
  else
    integrity="$(sqlite3 "$target" "PRAGMA integrity_check;")"
  fi

  if [ "$integrity" != "ok" ]; then
    die "SQLite PRAGMA integrity_check failed for $target: $integrity"
  fi

  printf 'verify ok: %s sha256=%s integrity=ok\n' "$target" "$actual_hash"
}

prune_old_backups() {
  dir="$1"
  prefix="$2"
  keep="$3"

  count=0
  # Timestamped names (YYYYMMDDTHHMMSSZ-NN) sort lexicographically in chronological order.
  tmp_list="$(mktemp "${TMPDIR:-/tmp}/backup-sqlite-list.XXXXXX")"
  # shellcheck disable=SC2064
  trap 'rm -f "$tmp_list"' EXIT INT TERM

  : > "$tmp_list"
  for f in "$dir"/"${prefix}"-[0-9][0-9][0-9][0-9]*.sqlite; do
    [ -e "$f" ] || continue
    printf '%s\n' "$f" >> "$tmp_list"
  done

  if [ ! -s "$tmp_list" ]; then
    rm -f "$tmp_list"
    trap - EXIT INT TERM
    return 0
  fi

  sort -r "$tmp_list" | while IFS= read -r item; do
    count=$((count + 1))
    if [ "$count" -gt "$keep" ]; then
      if [ "$DRY_RUN" -eq 1 ]; then
        printf '[dry-run] prune %s\n' "$item"
      else
        rm -f "$item" "${item}.sha256"
      fi
    fi
  done

  rm -f "$tmp_list"
  trap - EXIT INT TERM
}

# Parse CLI arguments
while [ "$#" -gt 0 ]; do
  case "$1" in
    --db)
      [ "$#" -ge 2 ] || die "--db requires a path"
      DB_PATH="$2"
      shift 2
      ;;
    --dest)
      [ "$#" -ge 2 ] || die "--dest requires a directory"
      DEST_DIR="$2"
      shift 2
      ;;
    --keep)
      [ "$#" -ge 2 ] || die "--keep requires a positive integer"
      KEEP="$2"
      shift 2
      ;;
    --prefix)
      [ "$#" -ge 2 ] || die "--prefix requires a value"
      PREFIX="$2"
      shift 2
      ;;
    --verify)
      [ "$#" -ge 2 ] || die "--verify requires a backup file path"
      MODE="verify"
      VERIFY_FILE="$2"
      shift 2
      ;;
    --dry-run)
      DRY_RUN=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    -*)
      die "unknown option: $1 (run with --help)"
      ;;
    *)
      if [ -z "$DB_PATH" ]; then
        DB_PATH="$1"
      elif [ -z "$DEST_DIR" ]; then
        DEST_DIR="$1"
      else
        die "unexpected positional argument: $1"
      fi
      shift
      ;;
  esac
done

if [ "$MODE" = "verify" ]; then
  verify_backup "$VERIFY_FILE"
  exit 0
fi

[ -n "$DB_PATH" ] || die "missing --db <sqlite-path> (run with --help)"
[ -n "$DEST_DIR" ] || die "missing --dest <backup-dir> (run with --help)"
[ -f "$DB_PATH" ] || die "database file not found: $DB_PATH"
[ -r "$DB_PATH" ] || die "database file is not readable: $DB_PATH"
is_positive_int "$KEEP" || die "--keep must be a positive integer (got: $KEEP)"

if [ -z "$PREFIX" ]; then
  base_name="$(basename "$DB_PATH")"
  PREFIX="${base_name%.*}"
  [ -n "$PREFIX" ] || PREFIX="database"
fi

case "$PREFIX" in
  *[!A-Za-z0-9._-]*)
    die "--prefix contains invalid characters: $PREFIX"
    ;;
esac

stamp="$(date -u +%Y%m%dT%H%M%SZ)"
seq=0
if [ -d "$DEST_DIR" ]; then
  for existing in "$DEST_DIR"/"${PREFIX}-${stamp}"-*.sqlite; do
    [ -e "$existing" ] || continue
    base_ex="$(basename "$existing" .sqlite)"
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
[ "$seq" -lt 1000 ] || die "too many backups created in the same second in $DEST_DIR"
seq_padded="$(printf '%03d' "$seq")"
backup_file="${DEST_DIR}/${PREFIX}-${stamp}-${seq_padded}.sqlite"

validate_safe_path "$DB_PATH"
validate_safe_path "$backup_file"

if [ "$DRY_RUN" -eq 1 ]; then
  printf '[dry-run] backup %s -> %s (keep=%s)\n' "$DB_PATH" "$backup_file" "$KEEP"
  if [ -d "$DEST_DIR" ]; then
    prune_old_backups "$DEST_DIR" "$PREFIX" "$KEEP"
  fi
  exit 0
fi

umask 077
mkdir -p "$DEST_DIR"

tmp_backup="${backup_file}.tmp.$$"
validate_safe_path "$tmp_backup"
cleanup_tmp() {
  rm -f "$tmp_backup"
}
trap cleanup_tmp EXIT INT TERM

if command -v sqlite3 >/dev/null 2>&1 && [ "${BACKUP_SQLITE_FORCE_FALLBACK:-0}" != "1" ]; then
  sqlite3 -cmd ".timeout 5000" "$DB_PATH" ".backup '${tmp_backup}'"
else
  printf 'backup-sqlite warning: sqlite3 unavailable; running lock-checked fallback\n' >&2
  if ! check_active_writers "$DB_PATH"; then
    die "sqlite3 is missing and active process holds $DB_PATH open; install sqlite3 for online WAL backups"
  fi
  if [ -s "${DB_PATH}-wal" ]; then
    die "sqlite3 is missing and non-empty WAL sidecar exists (${DB_PATH}-wal); checkpoint DB or install sqlite3"
  fi
  if command -v flock >/dev/null 2>&1; then
    lock_file="${DEST_DIR}/.${PREFIX}.backup.lock"
    flock -x "$lock_file" cp -p "$DB_PATH" "$tmp_backup"
  else
    cp -p "$DB_PATH" "$tmp_backup"
  fi
fi

mv -f "$tmp_backup" "$backup_file"
trap - EXIT INT TERM

sha_value="$(compute_sha256 "$backup_file")"
printf '%s  %s\n' "$sha_value" "$(basename "$backup_file")" > "${backup_file}.sha256"

prune_old_backups "$DEST_DIR" "$PREFIX" "$KEEP"

printf '%s\n' "$backup_file"
