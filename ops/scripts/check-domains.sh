#!/bin/sh
# Domain HTTPS reachability and TLS certificate expiry monitor.
# Emits structured JSON ready for freewill health probes.
set -eu

WARN_DAYS=14
TIMEOUT=5
JSON_OUT=0
DOMAINS=""

usage() {
  cat <<'EOF'
Usage:
  check-domains.sh [--warn-days N] [--timeout SEC] [--json] <domain> [domain...]

Options:
  --warn-days N    Warn when TLS certificate has fewer than N days remaining (default: 14)
  --timeout SEC    Per-domain connect/read timeout in seconds (default: 5)
  --json           Emit structured JSON ready for freewill health probes
  -h, --help       Show this help message

Examples:
  check-domains.sh --warn-days 14 --json eddy.getzeny.app stucky.getzeny.app
  check-domains.sh https://scaly.getzeny.app

Exit codes:
  0  All domains reachable over HTTPS with TLS cert days_remaining >= warn_days
  1  One or more domains unreachable, expired, or below warn_days threshold
EOF
}

die() {
  printf 'check-domains error: %s\n' "$1" >&2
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

json_escape() {
  printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g' | tr '\n\r\t' '   '
}

parse_int_code() {
  raw="$1"
  cleaned="$(printf '%s' "$raw" | sed 's/^0*//')"
  case "$cleaned" in
    ''|*[!0-9]*) printf '0\n' ;;
    *) printf '%s\n' "$cleaned" ;;
  esac
}

parse_not_after_epoch() {
  not_after="$1"
  [ -n "$not_after" ] || return 1
  if ep="$(date -u -d "$not_after" +%s 2>/dev/null)"; then
    printf '%s\n' "$ep"
    return 0
  fi
  if command -v python3 >/dev/null 2>&1; then
    python3 - "$not_after" <<'PYEOF' 2>/dev/null || return 1
import datetime, email.utils, sys
raw = sys.argv[1].strip()
for fmt in ("%b %d %H:%M:%S %Y %Z", "%b %d %H:%M:%S %Y GMT"):
    try:
        dt = datetime.datetime.strptime(raw, fmt).replace(tzinfo=datetime.timezone.utc)
        print(int(dt.timestamp()))
        sys.exit(0)
    except ValueError:
        pass
sys.exit(1)
PYEOF
    return 0
  fi
  return 1
}

run_with_timeout() {
  sec="$1"
  shift
  if command -v timeout >/dev/null 2>&1; then
    timeout "$sec" "$@"
  else
    "$@"
  fi
}

# Parse CLI arguments
while [ "$#" -gt 0 ]; do
  case "$1" in
    --warn-days)
      [ "$#" -ge 2 ] || die "--warn-days requires a non-negative integer"
      WARN_DAYS="$2"
      shift 2
      ;;
    --timeout)
      [ "$#" -ge 2 ] || die "--timeout requires a positive integer"
      TIMEOUT="$2"
      shift 2
      ;;
    --json)
      JSON_OUT=1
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
      if [ -z "$DOMAINS" ]; then
        DOMAINS="$1"
      else
        DOMAINS="${DOMAINS}
$1"
      fi
      shift
      ;;
  esac
done

[ -n "$DOMAINS" ] || die "at least one domain is required (run with --help)"
is_nonneg_int "$WARN_DAYS" || die "--warn-days must be a non-negative integer (got: $WARN_DAYS)"
is_positive_int "$TIMEOUT" || die "--timeout must be a positive integer (got: $TIMEOUT)"
command -v curl >/dev/null 2>&1 || die "curl is required"
command -v openssl >/dev/null 2>&1 || die "openssl is required"

now_epoch="$(date -u +%s)"
all_ok=1
results_json=""
first_item=1

check_one_domain() {
  raw_input="$1"
  stripped="${raw_input#https://}"
  stripped="${stripped#http://}"
  host_port="${stripped%%/*}"
  host="${host_port%%:*}"
  port="443"
  case "$host_port" in
    *:*)
      port="${host_port##*:}"
      ;;
  esac

  case "$host" in
    ''|-*|*-|.*|*.|*..*|*[!A-Za-z0-9.-]*)
      item_ok="false"
      status="critical"
      http_status=0
      tls_ok="false"
      days_remaining=-1
      not_after=""
      err_msg="invalid domain hostname"
      ;;
    *)
      case "$port" in
        ''|*[!0-9]*) port="443" ;;
      esac
      raw_http="$(curl -sS -o /dev/null -w '%{http_code}' \
        --connect-timeout "$TIMEOUT" \
        --max-time "$TIMEOUT" \
        "https://${host}:${port}/" 2>/dev/null || printf '000')"
      http_status="$(parse_int_code "$raw_http")"

      cert_out="$(run_with_timeout "$TIMEOUT" openssl s_client -servername "$host" -connect "${host}:${port}" </dev/null 2>/dev/null | openssl x509 -noout -enddate 2>/dev/null || true)"
      not_after="$(printf '%s\n' "$cert_out" | sed -n 's/^notAfter=//p' | head -n 1)"

      tls_ok="false"
      days_remaining=-1
      err_msg=""
      if [ -n "$not_after" ]; then
        if exp_epoch="$(parse_not_after_epoch "$not_after")"; then
          diff_s=$((exp_epoch - now_epoch))
          days_remaining=$((diff_s / 86400))
          tls_ok="true"
        else
          err_msg="failed to parse certificate expiry date"
        fi
      else
        err_msg="tls handshake or certificate read failed"
      fi

      if [ "$http_status" -eq 0 ]; then
        item_ok="false"
        status="critical"
        if [ -z "$err_msg" ]; then
          err_msg="https endpoint unreachable or timed out"
        fi
      elif [ "$tls_ok" != "true" ] || [ "$days_remaining" -lt 0 ]; then
        item_ok="false"
        status="critical"
        if [ -z "$err_msg" ]; then
          err_msg="tls certificate expired"
        fi
      elif [ "$days_remaining" -lt "$WARN_DAYS" ]; then
        item_ok="false"
        status="warn"
        err_msg="tls certificate expires in ${days_remaining} days (< ${WARN_DAYS})"
      elif [ "$http_status" -ge 500 ]; then
        item_ok="false"
        status="critical"
        err_msg="https returned server error ${http_status}"
      else
        item_ok="true"
        status="ok"
      fi
      ;;
  esac

  if [ "$item_ok" != "true" ]; then
    all_ok=0
  fi

  entry="$(printf '{"domain":"%s","ok":%s,"status":"%s","http_status":%s,"tls_ok":%s,"days_remaining":%s,"not_after":"%s","error":"%s"}' \
    "$(json_escape "$host_port")" \
    "$item_ok" \
    "$status" \
    "$http_status" \
    "$tls_ok" \
    "$days_remaining" \
    "$(json_escape "$not_after")" \
    "$(json_escape "$err_msg")")"

  if [ "$first_item" -eq 1 ]; then
    results_json="$entry"
    first_item=0
  else
    results_json="${results_json},${entry}"
  fi

  if [ "$JSON_OUT" -eq 0 ]; then
    printf '%-30s status=%-8s http=%-3s tls_days=%-4s %s\n' \
      "$host_port" "$status" "$http_status" "$days_remaining" "$err_msg"
  fi
}

OLD_IFS="$IFS"
IFS='
'
set -f
for dom in $DOMAINS; do
  IFS="$OLD_IFS"
  [ -n "$dom" ] || { IFS='
'; continue; }
  check_one_domain "$dom"
  IFS='
'
done
set +f
IFS="$OLD_IFS"

overall_ok="true"
if [ "$all_ok" -eq 0 ]; then
  overall_ok="false"
fi

if [ "$JSON_OUT" -eq 1 ]; then
  printf '{"schema":"freewill.domain_probe.v1","ok":%s,"warn_days":%s,"checked_at_s":%s,"results":[%s]}\n' \
    "$overall_ok" "$WARN_DAYS" "$now_epoch" "$results_json"
fi

if [ "$all_ok" -eq 1 ]; then
  exit 0
fi
exit 1
