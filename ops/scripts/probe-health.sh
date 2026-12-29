#!/bin/sh
# Probe /healthz and /readyz on a Blood app base URL and emit machine-readable JSON.
set -eu

BASE_URL=""
TIMEOUT=3
RETRIES=3
RETRY_DELAY=1
HEALTHZ_PATH="/healthz"
READYZ_PATH="/readyz"

usage() {
  cat <<'EOF'
Usage:
  probe-health.sh --url <base-url> [--timeout SEC] [--retries N] [--retry-delay SEC]
  probe-health.sh <base-url> [--timeout SEC] [--retries N]

Options:
  --url URL            Target base URL (e.g. http://127.0.0.1:8080 or https://eddy.getzeny.app)
  --timeout SEC        Per-request curl timeout in seconds (default: 3)
  --retries N          Total probe attempts before failing (default: 3)
  --retry-delay SEC    Seconds to wait between failed attempts (default: 1)
  --healthz-path PATH  Liveness path (default: /healthz)
  --readyz-path PATH   Readiness path (default: /readyz)
  -h, --help           Show this help message

Output:
  Prints JSON to stdout: {"ok":true,"healthz_status":200,"readyz_status":200,"latency_ms":12}
  Exits 0 when both /healthz and /readyz return HTTP 200; exits 1 otherwise.
EOF
}

die() {
  printf 'probe-health error: %s\n' "$1" >&2
  exit 1
}

is_nonneg_int() {
  case "$1" in
    ''|*[!0-9]*) return 1 ;;
    *) return 0 ;;
  esac
}

is_positive_int() {
  case "$1" in
    ''|*[!0-9]*|0) return 1 ;;
    *) return 0 ;;
  esac
}

now_ms() {
  ms="$(date +%s%3N 2>/dev/null || true)"
  case "$ms" in
    ''|*[!0-9]*)
      if command -v python3 >/dev/null 2>&1; then
        python3 -c 'import time; print(int(time.time() * 1000))'
      else
        printf '%s000\n' "$(date +%s)"
      fi
      ;;
    *)
      printf '%s\n' "$ms"
      ;;
  esac
}

parse_int_code() {
  raw="$1"
  cleaned="$(printf '%s' "$raw" | sed 's/^0*//')"
  case "$cleaned" in
    ''|*[!0-9]*) printf '0\n' ;;
    *) printf '%s\n' "$cleaned" ;;
  esac
}

while [ "$#" -gt 0 ]; do
  case "$1" in
    --url)
      [ "$#" -ge 2 ] || die "--url requires a value"
      BASE_URL="$2"
      shift 2
      ;;
    --timeout)
      [ "$#" -ge 2 ] || die "--timeout requires seconds"
      TIMEOUT="$2"
      shift 2
      ;;
    --retries)
      [ "$#" -ge 2 ] || die "--retries requires a positive integer"
      RETRIES="$2"
      shift 2
      ;;
    --retry-delay)
      [ "$#" -ge 2 ] || die "--retry-delay requires seconds"
      RETRY_DELAY="$2"
      shift 2
      ;;
    --healthz-path)
      [ "$#" -ge 2 ] || die "--healthz-path requires a path"
      HEALTHZ_PATH="$2"
      shift 2
      ;;
    --readyz-path)
      [ "$#" -ge 2 ] || die "--readyz-path requires a path"
      READYZ_PATH="$2"
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    -*)
      die "unknown option: $1 (run with --help)"
      ;;
    *)
      if [ -z "$BASE_URL" ]; then
        BASE_URL="$1"
      else
        die "unexpected positional argument: $1"
      fi
      shift
      ;;
  esac
done

[ -n "$BASE_URL" ] || die "missing --url <base-url> (run with --help)"
command -v curl >/dev/null 2>&1 || die "curl is required to probe HTTP endpoints"
is_positive_int "$TIMEOUT" || die "--timeout must be a positive integer (got: $TIMEOUT)"
is_positive_int "$RETRIES" || die "--retries must be a positive integer (got: $RETRIES)"
is_nonneg_int "$RETRY_DELAY" || die "--retry-delay must be a non-negative integer (got: $RETRY_DELAY)"

# Strip trailing slash from base URL
BASE_URL="${BASE_URL%/}"
healthz_url="${BASE_URL}${HEALTHZ_PATH}"
readyz_url="${BASE_URL}${READYZ_PATH}"

attempt=1
ok="false"
healthz_status=0
readyz_status=0
latency_ms=0

while [ "$attempt" -le "$RETRIES" ]; do
  start_ms="$(now_ms)"
  raw_h="$(curl -s -o /dev/null -w '%{http_code}' --connect-timeout "$TIMEOUT" --max-time "$TIMEOUT" "$healthz_url" 2>/dev/null || printf '000')"
  raw_r="$(curl -s -o /dev/null -w '%{http_code}' --connect-timeout "$TIMEOUT" --max-time "$TIMEOUT" "$readyz_url" 2>/dev/null || printf '000')"
  end_ms="$(now_ms)"

  healthz_status="$(parse_int_code "$raw_h")"
  readyz_status="$(parse_int_code "$raw_r")"
  latency_ms=$((end_ms - start_ms))
  if [ "$latency_ms" -lt 0 ]; then
    latency_ms=0
  fi

  if [ "$healthz_status" -eq 200 ] && [ "$readyz_status" -eq 200 ]; then
    ok="true"
    break
  fi

  if [ "$attempt" -lt "$RETRIES" ] && [ "$RETRY_DELAY" -gt 0 ]; then
    sleep "$RETRY_DELAY"
  fi
  attempt=$((attempt + 1))
done

printf '{"ok":%s,"healthz_status":%s,"readyz_status":%s,"latency_ms":%s}\n' \
  "$ok" "$healthz_status" "$readyz_status" "$latency_ms"

if [ "$ok" = "true" ]; then
  exit 0
fi
exit 1
