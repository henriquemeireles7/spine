#!/bin/sh
# Live DNS email deliverability checker (MX, SPF, DMARC, optional DKIM).
# POSIX sh; gracefully degrades when dig/host is unavailable or DNS is offline.
set -eu

DOMAIN=""
DKIM_SELECTOR=""
JSON_MODE=0
TIMEOUT=4

usage() {
  cat <<'EOF'
Usage:
  check-deliverability.sh <domain> [--dkim-selector SELECTOR] [--json] [--timeout SEC]

Options:
  --dkim-selector SEL  Check TXT record at <SEL>._domainkey.<domain>
  --json               Emit pure machine-readable JSON readiness report
  --timeout SEC        DNS query timeout in seconds (default: 4)
  -h, --help           Show this help message

Exit codes:
  0  Ready (MX present, valid SPF without +all and <=10 lookups, valid DMARC, and valid DKIM if requested)
  1  Not ready or DNS lookup failure
  2  Invalid arguments
EOF
}

die_usage() {
  printf 'check-deliverability error: %s\n' "$1" >&2
  exit 2
}

is_positive_int() {
  case "$1" in
    ''|*[!0-9]*|0) return 1 ;;
    *) return 0 ;;
  esac
}

is_valid_domain() {
  case "$1" in
    ''|-*|*-|.*|*.|*..*|*[!A-Za-z0-9.-]*) return 1 ;;
    *.*) return 0 ;;
    *) return 1 ;;
  esac
}

is_valid_selector() {
  case "$1" in
    ''|-*|*[!A-Za-z0-9._-]*) return 1 ;;
    *) return 0 ;;
  esac
}

json_escape() {
  printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g' | tr '\n\r\t' '   '
}

while [ "$#" -gt 0 ]; do
  case "$1" in
    --dkim-selector)
      [ "$#" -ge 2 ] || die_usage "--dkim-selector requires a selector name"
      DKIM_SELECTOR="$2"
      shift 2
      ;;
    --json)
      JSON_MODE=1
      shift
      ;;
    --timeout)
      [ "$#" -ge 2 ] || die_usage "--timeout requires positive seconds"
      TIMEOUT="$2"
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    -*)
      die_usage "unknown option: $1 (run with --help)"
      ;;
    *)
      if [ -z "$DOMAIN" ]; then
        DOMAIN="$1"
      else
        die_usage "unexpected positional argument: $1"
      fi
      shift
      ;;
  esac
done

[ -n "$DOMAIN" ] || die_usage "missing <domain> (run with --help)"
DOMAIN="$(printf '%s' "$DOMAIN" | tr 'A-Z' 'a-z')"
is_valid_domain "$DOMAIN" || die_usage "invalid domain name: $DOMAIN"
is_positive_int "$TIMEOUT" || die_usage "--timeout must be a positive integer (got: $TIMEOUT)"
if [ -n "$DKIM_SELECTOR" ]; then
  is_valid_selector "$DKIM_SELECTOR" || die_usage "invalid DKIM selector: $DKIM_SELECTOR"
fi

DNS_TOOL="none"
if command -v dig >/dev/null 2>&1; then
  DNS_TOOL="dig"
elif command -v host >/dev/null 2>&1; then
  DNS_TOOL="host"
fi

DNS_ERROR=""

dns_query_txt() {
  qname="$1"
  if [ "$DNS_TOOL" = "dig" ]; then
    raw="$(dig +short +time="$TIMEOUT" +tries=1 TXT "$qname" 2>/dev/null || true)"
    case "$raw" in
      *";; connection timed out"*|*";; communications error"*|*";; no servers"*)
        DNS_ERROR="dns_unreachable"
        printf ''
        return 0
        ;;
    esac
    printf '%s\n' "$raw" | sed 's/^"//; s/"$//; s/" "//g'
  elif [ "$DNS_TOOL" = "host" ]; then
    raw="$(host -W "$TIMEOUT" -t TXT "$qname" 2>/dev/null || true)"
    case "$raw" in
      *"connection timed out"*|*"no servers could be reached"*)
        DNS_ERROR="dns_unreachable"
        printf ''
        return 0
        ;;
    esac
    printf '%s\n' "$raw" | sed -n 's/.*descriptive text "\(.*\)"/\1/p' | sed 's/" "//g'
  fi
}

dns_query_mx() {
  qname="$1"
  if [ "$DNS_TOOL" = "dig" ]; then
    raw="$(dig +short +time="$TIMEOUT" +tries=1 MX "$qname" 2>/dev/null || true)"
    case "$raw" in
      *";; connection timed out"*|*";; communications error"*|*";; no servers"*)
        DNS_ERROR="dns_unreachable"
        printf ''
        return 0
        ;;
    esac
    printf '%s\n' "$raw" | sed '/^$/d'
  elif [ "$DNS_TOOL" = "host" ]; then
    raw="$(host -W "$TIMEOUT" -t MX "$qname" 2>/dev/null || true)"
    case "$raw" in
      *"connection timed out"*|*"no servers could be reached"*)
        DNS_ERROR="dns_unreachable"
        printf ''
        return 0
        ;;
    esac
    printf '%s\n' "$raw" | sed -n 's/.*mail is handled by //p'
  fi
}

mx_ok="false"
mx_count=0
spf_ok="false"
spf_record=""
spf_lookups=0
spf_note="missing_spf"
dmarc_ok="false"
dmarc_record=""
dmarc_policy="missing"
dkim_checked="false"
dkim_ok="true"
dkim_record=""
dkim_note="not_requested"

if [ "$DNS_TOOL" = "none" ]; then
  DNS_ERROR="no_dns_tool_found_install_dig_or_host"
else
  mx_out="$(dns_query_mx "$DOMAIN")"
  if [ -n "$mx_out" ]; then
    mx_count="$(printf '%s\n' "$mx_out" | wc -l | tr -d ' ')"
    if [ "$mx_count" -gt 0 ]; then
      mx_ok="true"
    fi
  fi

  txt_root="$(dns_query_txt "$DOMAIN")"
  spf_record="$(printf '%s\n' "$txt_root" | grep -i '^v=spf1' | head -n 1 || true)"
  if [ -n "$spf_record" ]; then
    spf_plus_all=0
    set -f
    for tok in $spf_record; do
      low="$(printf '%s' "$tok" | tr 'A-Z' 'a-z')"
      case "$low" in
        +all|all) spf_plus_all=1 ;;
        include:*|a|a:*|a/*|+a|+a:*|~a|-a|mx|mx:*|mx/*|+mx|+mx:*|~mx|-mx|ptr|ptr:*|exists:*|redirect=*)
          spf_lookups=$((spf_lookups + 1))
          ;;
      esac
    done
    set +f
    if [ "$spf_plus_all" -eq 1 ]; then
      spf_ok="false"
      spf_note="reject_plus_all"
    elif [ "$spf_lookups" -gt 10 ]; then
      spf_ok="false"
      spf_note="exceeds_10_dns_lookups"
    else
      spf_ok="true"
      spf_note="ok"
    fi
  fi

  txt_dmarc="$(dns_query_txt "_dmarc.${DOMAIN}")"
  dmarc_record="$(printf '%s\n' "$txt_dmarc" | grep -i '^v=DMARC1' | head -n 1 || true)"
  if [ -n "$dmarc_record" ]; then
    dmarc_policy="$(printf '%s' "$dmarc_record" | tr ';' '\n' | sed 's/^[[:space:]]*//; s/[[:space:]]*$//' | grep -i '^p=' | head -n 1 | cut -d= -f2 | tr 'A-Z' 'a-z' || true)"
    case "$dmarc_policy" in
      reject|quarantine|none) dmarc_ok="true" ;;
      *) dmarc_policy="invalid"; dmarc_ok="false" ;;
    esac
  fi

  if [ -n "$DKIM_SELECTOR" ]; then
    dkim_checked="true"
    dkim_ok="false"
    txt_dkim="$(dns_query_txt "${DKIM_SELECTOR}._domainkey.${DOMAIN}")"
    dkim_record="$(printf '%s\n' "$txt_dkim" | grep -i 'p=' | head -n 1 || true)"
    if [ -n "$dkim_record" ]; then
      pval="$(printf '%s' "$dkim_record" | tr ';' '\n' | sed 's/^[[:space:]]*//; s/[[:space:]]*$//' | grep -i '^p=' | head -n 1 | cut -d= -f2- | tr -d ' ' || true)"
      if [ -n "$pval" ]; then
        dkim_ok="true"
        dkim_note="ok"
      else
        dkim_note="empty_public_key"
      fi
    else
      dkim_note="missing_dkim_record"
    fi
  fi
fi

ready="false"
if [ -z "$DNS_ERROR" ] && [ "$mx_ok" = "true" ] && [ "$spf_ok" = "true" ] && [ "$dmarc_ok" = "true" ] && [ "$dkim_ok" = "true" ]; then
  ready="true"
fi

json_payload="$(printf '{"domain":"%s","ready":%s,"dns_tool":"%s","dns_error":"%s","mx":{"ok":%s,"count":%s},"spf":{"ok":%s,"lookups":%s,"note":"%s","record":"%s"},"dmarc":{"ok":%s,"policy":"%s","record":"%s"},"dkim":{"checked":%s,"ok":%s,"selector":"%s","note":"%s"}}' \
  "$(json_escape "$DOMAIN")" \
  "$ready" \
  "$(json_escape "$DNS_TOOL")" \
  "$(json_escape "$DNS_ERROR")" \
  "$mx_ok" \
  "$mx_count" \
  "$spf_ok" \
  "$spf_lookups" \
  "$(json_escape "$spf_note")" \
  "$(json_escape "$spf_record")" \
  "$dmarc_ok" \
  "$(json_escape "$dmarc_policy")" \
  "$(json_escape "$dmarc_record")" \
  "$dkim_checked" \
  "$dkim_ok" \
  "$(json_escape "$DKIM_SELECTOR")" \
  "$(json_escape "$dkim_note")")"

if [ "$JSON_MODE" -eq 1 ]; then
  printf '%s\n' "$json_payload"
else
  printf 'Deliverability check for %s (tool=%s): ready=%s\n' "$DOMAIN" "$DNS_TOOL" "$ready"
  printf '  MX:    ok=%s (records=%s)\n' "$mx_ok" "$mx_count"
  printf '  SPF:   ok=%s (lookups=%s, note=%s)\n' "$spf_ok" "$spf_lookups" "$spf_note"
  printf '  DMARC: ok=%s (policy=%s)\n' "$dmarc_ok" "$dmarc_policy"
  if [ "$dkim_checked" = "true" ]; then
    printf '  DKIM:  ok=%s (selector=%s, note=%s)\n' "$dkim_ok" "$DKIM_SELECTOR" "$dkim_note"
  fi
  if [ -n "$DNS_ERROR" ]; then
    printf '  DNS:   error=%s\n' "$DNS_ERROR"
  fi
  printf '%s\n' "$json_payload"
fi

if [ "$ready" = "true" ]; then
  exit 0
fi
exit 1
