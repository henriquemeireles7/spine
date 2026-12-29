#!/bin/sh
# Encrypted offsite SQLite backup (WAL-safe sqlite3 .backup -> gzip -> AES-256-CBC PBKDF2)
# with SHA-256 manifest, local/S3/R2 upload, and optional --verify-restore round-trip drill.
set -eu

DB_PATH=""
DEST=""
KEY_FILE=""
PASSPHRASE_ENV=""
PREFIX=""
ENDPOINT_URL=""
KEEP=0
VERIFY_RESTORE=0
DRY_RUN=0
PBKDF2_ITER=200000

usage() {
  cat <<'EOF'
Usage:
  backup-offsite.sh <sqlite_db_path> --dest <local_dir_or_s3_uri> [OPTIONS]
  backup-offsite.sh --db <sqlite_db_path> --dest <local_dir_or_s3_uri> [OPTIONS]

Options:
  --db PATH               Source SQLite database file (or pass as first positional arg)
  --dest TARGET           Destination directory or s3://bucket/prefix URI
  --key-file PATH         File containing encryption passphrase (first line used; never passed via argv)
  --passphrase-env VAR    Environment variable name holding encryption passphrase
  --endpoint-url URL      Optional S3-compatible endpoint (e.g. Cloudflare R2)
  --prefix NAME           Backup filename prefix (default: basename of DB without extension)
  --keep N                Retain N newest encrypted backups in local --dest (0 = keep all)
  --verify-restore        Decrypt uploaded archive into a temp file and prove PRAGMA integrity_check == ok
  --dry-run               Print planned encrypted backup & upload actions without modifying files
  -h, --help              Show this help message

Output:
  Prints JSON summary on stdout when completed.
EOF
}

die() {
  printf 'backup-offsite error: %s\n' "$1" >&2
  exit 1
}

is_nonneg_int() {
  case "$1" in
    ''|*[!0-9]*) return 1 ;;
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

json_escape() {
  printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g'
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

file_size_bytes() {
  wc -c < "$1" | tr -d '[:space:]'
}

is_s3_dest() {
  case "$1" in
    s3://*) return 0 ;;
    *) return 1 ;;
  esac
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
      [ "$#" -ge 2 ] || die "--dest requires a local dir or s3:// URI"
      DEST="$2"
      shift 2
      ;;
    --key-file)
      [ "$#" -ge 2 ] || die "--key-file requires a path"
      KEY_FILE="$2"
      shift 2
      ;;
    --passphrase-env)
      [ "$#" -ge 2 ] || die "--passphrase-env requires an env var name"
      PASSPHRASE_ENV="$2"
      shift 2
      ;;
    --endpoint-url)
      [ "$#" -ge 2 ] || die "--endpoint-url requires a URL"
      ENDPOINT_URL="$2"
      shift 2
      ;;
    --prefix)
      [ "$#" -ge 2 ] || die "--prefix requires a value"
      PREFIX="$2"
      shift 2
      ;;
    --keep)
      [ "$#" -ge 2 ] || die "--keep requires a non-negative integer"
      KEEP="$2"
      shift 2
      ;;
    --verify-restore)
      VERIFY_RESTORE=1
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
    -*)
      die "unknown option: $1 (run with --help)"
      ;;
    *)
      if [ -z "$DB_PATH" ]; then
        DB_PATH="$1"
      else
        die "unexpected positional argument: $1"
      fi
      shift
      ;;
  esac
done

[ -n "$DB_PATH" ] || die "missing <sqlite_db_path> (run with --help)"
[ -n "$DEST" ] || die "missing --dest <local_dir_or_s3_uri> (run with --help)"
[ -f "$DB_PATH" ] || die "database file not found: $DB_PATH"
[ -r "$DB_PATH" ] || die "database file is not readable: $DB_PATH"
is_nonneg_int "$KEEP" || die "--keep must be a non-negative integer (got: $KEEP)"

if [ -n "$KEY_FILE" ] && [ -n "$PASSPHRASE_ENV" ]; then
  die "specify only one of --key-file or --passphrase-env"
fi

if [ -z "$KEY_FILE" ] && [ -z "$PASSPHRASE_ENV" ]; then
  if [ "$DRY_RUN" -eq 0 ]; then
    die "encryption key required: pass --key-file PATH or --passphrase-env VAR"
  fi
fi

if [ -n "$KEY_FILE" ]; then
  [ -f "$KEY_FILE" ] || die "key file not found: $KEY_FILE"
  [ -r "$KEY_FILE" ] || die "key file is not readable: $KEY_FILE"
  [ -s "$KEY_FILE" ] || die "key file is empty: $KEY_FILE"
fi

if [ -n "$PASSPHRASE_ENV" ]; then
  case "$PASSPHRASE_ENV" in
    *[!A-Za-z0-9_]*|[0-9]*|'')
      die "invalid --passphrase-env identifier: $PASSPHRASE_ENV"
      ;;
  esac
  eval "env_val=\"\${${PASSPHRASE_ENV}:-}\""
  if [ -z "$env_val" ] && [ "$DRY_RUN" -eq 0 ]; then
    die "passphrase environment variable $PASSPHRASE_ENV is unset or empty"
  fi
fi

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
rand_tag="$(printf '%04x' "$(( $$ % 65536 ))")"
archive_name="${PREFIX}-${stamp}-${rand_tag}.sqlite.gz.enc"
manifest_name="${archive_name}.manifest.json"
sha_name="${archive_name}.sha256"

validate_safe_path "$DB_PATH"
validate_safe_path "$DEST"

if [ "$DRY_RUN" -eq 1 ]; then
  dest_clean="${DEST%/}"
  printf '[dry-run] snapshot (WAL-safe): sqlite3 %s -> temp snapshot\n' "$DB_PATH"
  printf '[dry-run] encrypt (gzip + AES-256-CBC PBKDF2 iter=%s) -> %s/%s\n' "$PBKDF2_ITER" "$dest_clean" "$archive_name"
  printf '[dry-run] manifest + sha256 -> %s/%s\n' "$dest_clean" "$manifest_name"
  if [ "$VERIFY_RESTORE" -eq 1 ]; then
    printf '[dry-run] verify-restore: decrypt + gunzip + PRAGMA integrity_check\n'
  fi
  exit 0
fi

command -v sqlite3 >/dev/null 2>&1 || die "sqlite3 is required for WAL-safe online snapshots"
command -v gzip >/dev/null 2>&1 || die "gzip is required"
command -v openssl >/dev/null 2>&1 || die "openssl is required for AES-256-CBC encryption"

umask 077
WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/backup-offsite.XXXXXX")"
cleanup() {
  rm -rf "$WORK_DIR"
}
trap cleanup EXIT INT TERM

if [ -n "$KEY_FILE" ]; then
  OPENSSL_PASS_ARG="file:${KEY_FILE}"
else
  OPENSSL_PASS_ARG="env:${PASSPHRASE_ENV}"
fi

snap_path="${WORK_DIR}/snapshot.sqlite"
enc_path="${WORK_DIR}/${archive_name}"
manifest_path="${WORK_DIR}/${manifest_name}"
sha_path="${WORK_DIR}/${sha_name}"

validate_safe_path "$snap_path"
sqlite3 -cmd ".timeout 5000" "$DB_PATH" ".backup '${snap_path}'"
[ -s "$snap_path" ] || die "snapshot produced empty database file"

plain_sha256="$(compute_sha256 "$snap_path")"
plain_bytes="$(file_size_bytes "$snap_path")"

gz_path="${WORK_DIR}/snapshot.sqlite.gz"
gzip -c "$snap_path" > "$gz_path"
[ -s "$gz_path" ] || die "compressed snapshot is empty"
openssl enc -aes-256-cbc -pbkdf2 -iter "$PBKDF2_ITER" -salt -pass "$OPENSSL_PASS_ARG" -in "$gz_path" -out "$enc_path"
rm -f "$gz_path"
[ -s "$enc_path" ] || die "encrypted backup archive is empty"

enc_sha256="$(compute_sha256 "$enc_path")"
enc_bytes="$(file_size_bytes "$enc_path")"

printf '%s  %s\n' "$enc_sha256" "$archive_name" > "$sha_path"
cat > "$manifest_path" <<EOF
{
  "schema": "bloodspine.offsite_backup.v1",
  "filename": "$(json_escape "$archive_name")",
  "timestamp_utc": "${stamp}",
  "cipher": "aes-256-cbc",
  "kdf": "pbkdf2",
  "pbkdf2_iter": ${PBKDF2_ITER},
  "compression": "gzip",
  "plaintext_sha256": "${plain_sha256}",
  "plaintext_bytes": ${plain_bytes},
  "encrypted_sha256": "${enc_sha256}",
  "encrypted_bytes": ${enc_bytes}
}
EOF

upload_s3_file() {
  src="$1"
  uri="$2"
  if command -v aws >/dev/null 2>&1; then
    if [ -n "$ENDPOINT_URL" ]; then
      aws --endpoint-url "$ENDPOINT_URL" s3 cp "$src" "$uri" --only-show-errors
    else
      aws s3 cp "$src" "$uri" --only-show-errors
    fi
  elif command -v rclone >/dev/null 2>&1; then
    rclone copyto "$src" "$uri"
  else
    die "uploading to s3:// requires aws CLI or rclone"
  fi
}

download_s3_file() {
  uri="$1"
  dst="$2"
  if command -v aws >/dev/null 2>&1; then
    if [ -n "$ENDPOINT_URL" ]; then
      aws --endpoint-url "$ENDPOINT_URL" s3 cp "$uri" "$dst" --only-show-errors
    else
      aws s3 cp "$uri" "$dst" --only-show-errors
    fi
  elif command -v rclone >/dev/null 2>&1; then
    rclone copyto "$uri" "$dst"
  else
    die "downloading from s3:// requires aws CLI or rclone"
  fi
}

prune_local_backups() {
  dir="$1"
  prefix="$2"
  keep="$3"
  [ "$keep" -gt 0 ] || return 0
  list_file="${WORK_DIR}/prune.list"
  : > "$list_file"
  for f in "$dir"/"${prefix}"-[0-9][0-9][0-9][0-9]*.sqlite.gz.enc; do
    [ -e "$f" ] || continue
    printf '%s\n' "$f" >> "$list_file"
  done
  [ -s "$list_file" ] || return 0
  count=0
  sort -r "$list_file" | while IFS= read -r item; do
    count=$((count + 1))
    if [ "$count" -gt "$keep" ]; then
      rm -f "$item" "${item}.sha256" "${item}.manifest.json"
    fi
  done
}

dest_clean="${DEST%/}"
dest_archive="${dest_clean}/${archive_name}"
dest_manifest="${dest_clean}/${manifest_name}"
dest_sha="${dest_clean}/${sha_name}"

if is_s3_dest "$DEST"; then
  upload_s3_file "$enc_path" "$dest_archive"
  upload_s3_file "$sha_path" "$dest_sha"
  upload_s3_file "$manifest_path" "$dest_manifest"
else
  mkdir -p "$dest_clean"
  cp "$enc_path" "${dest_archive}.tmp.$$"
  mv -f "${dest_archive}.tmp.$$" "$dest_archive"
  cp "$sha_path" "${dest_sha}.tmp.$$"
  mv -f "${dest_sha}.tmp.$$" "$dest_sha"
  cp "$manifest_path" "${dest_manifest}.tmp.$$"
  mv -f "${dest_manifest}.tmp.$$" "$dest_manifest"
  prune_local_backups "$dest_clean" "$PREFIX" "$KEEP"
fi

restore_verified="false"
if [ "$VERIFY_RESTORE" -eq 1 ]; then
  verify_dir="${WORK_DIR}/verify"
  mkdir -p "$verify_dir"
  verify_enc="${verify_dir}/${archive_name}"
  verify_db="${verify_dir}/restored.sqlite"

  if is_s3_dest "$DEST"; then
    download_s3_file "$dest_archive" "$verify_enc"
  else
    cp "$dest_archive" "$verify_enc"
  fi

  verify_enc_sha="$(compute_sha256 "$verify_enc")"
  if [ "$verify_enc_sha" != "$enc_sha256" ]; then
    die "verify-restore encrypted SHA-256 mismatch (expected=$enc_sha256 actual=$verify_enc_sha)"
  fi

  verify_gz="${verify_dir}/restored.sqlite.gz"
  openssl enc -d -aes-256-cbc -pbkdf2 -iter "$PBKDF2_ITER" -pass "$OPENSSL_PASS_ARG" -in "$verify_enc" -out "$verify_gz"
  [ -s "$verify_gz" ] || die "verify-restore decrypted archive is empty"
  gzip -dc "$verify_gz" > "$verify_db"
  rm -f "$verify_gz"
  [ -s "$verify_db" ] || die "verify-restore decrypted database is empty"

  verify_plain_sha="$(compute_sha256 "$verify_db")"
  if [ "$verify_plain_sha" != "$plain_sha256" ]; then
    die "verify-restore plaintext SHA-256 mismatch (expected=$plain_sha256 actual=$verify_plain_sha)"
  fi

  if sqlite3 -readonly "$verify_db" "PRAGMA integrity_check;" >/dev/null 2>&1; then
    integrity="$(sqlite3 -readonly "$verify_db" "PRAGMA integrity_check;")"
  else
    integrity="$(sqlite3 "$verify_db" "PRAGMA integrity_check;")"
  fi
  if [ "$integrity" != "ok" ]; then
    die "verify-restore PRAGMA integrity_check failed: $integrity"
  fi
  restore_verified="true"
fi

printf '{"ok":true,"backup_file":"%s","manifest_file":"%s","encrypted_sha256":"%s","plaintext_sha256":"%s","encrypted_bytes":%s,"restore_verified":%s}\n' \
  "$(json_escape "$dest_archive")" \
  "$(json_escape "$dest_manifest")" \
  "$enc_sha256" \
  "$plain_sha256" \
  "$enc_bytes" \
  "$restore_verified"
