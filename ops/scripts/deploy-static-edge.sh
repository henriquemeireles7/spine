#!/bin/sh
# Safe static-edge CDN deployer for Spine `site` profile apps (Cloudflare Pages / static edge).
# Defaults to --dry-run (zero live network mutations). Validates index.html, sitemap.xml,
# robots.txt, security _headers, forbidden DB/secret artifacts, and zero secret patterns.
set -eu

DIST_DIR=""
PROJECT=""
DOMAIN=""
BRANCH="main"
PROVIDER="cloudflare-pages"
DRY_RUN=1
CONFIRM_LIVE=""
REQUIRE_HEADERS=1

usage() {
  cat <<'EOF'
Usage: deploy-static-edge.sh --dist <dir> --project <slug> [options]

Options:
  --dist <dir>              Built static site directory (required)
  --project <slug>          Static edge project slug [a-z0-9-] (required)
  --domain <host>           Optional custom domain for post-deploy probe
  --branch <name>           Deploy branch (default: main)
  --provider <name>         Static edge provider (default: cloudflare-pages)
  --allow-missing-headers   Skip Cloudflare Pages _headers check
  --dry-run                 Validate & print deploy plan only (default)
  --execute                 Enable live upload (requires --confirm-live <slug>)
  --confirm-live <slug>     Explicit confirmation matching --project for live upload
  -h, --help                Show this help
EOF
}

fail() {
  printf 'ERROR: %s\n' "$1" >&2
  exit 1
}

is_safe_slug() {
  case "$1" in
    ""|-*|*[!a-zA-Z0-9._-]*) return 1 ;;
    *) return 0 ;;
  esac
}

is_safe_domain() {
  case "$1" in
    ""|-*|*..*|*[!a-zA-Z0-9.-]*) return 1 ;;
    *.*) return 0 ;;
    *) return 1 ;;
  esac
}

while [ "$#" -gt 0 ]; do
  case "$1" in
    --dist)
      [ "$#" -ge 2 ] || fail "--dist requires a value"
      DIST_DIR="$2"
      shift 2
      ;;
    --project)
      [ "$#" -ge 2 ] || fail "--project requires a value"
      PROJECT="$2"
      shift 2
      ;;
    --domain)
      [ "$#" -ge 2 ] || fail "--domain requires a value"
      DOMAIN="$2"
      shift 2
      ;;
    --branch)
      [ "$#" -ge 2 ] || fail "--branch requires a value"
      BRANCH="$2"
      shift 2
      ;;
    --provider)
      [ "$#" -ge 2 ] || fail "--provider requires a value"
      PROVIDER="$2"
      shift 2
      ;;
    --allow-missing-headers)
      REQUIRE_HEADERS=0
      shift
      ;;
    --dry-run)
      DRY_RUN=1
      shift
      ;;
    --execute)
      DRY_RUN=0
      shift
      ;;
    --confirm-live)
      [ "$#" -ge 2 ] || fail "--confirm-live requires a value"
      CONFIRM_LIVE="$2"
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      fail "unknown argument: $1"
      ;;
  esac
done

[ -n "$DIST_DIR" ] || fail "--dist is required"
[ -n "$PROJECT" ] || fail "--project is required"
is_safe_slug "$PROJECT" || fail "invalid --project slug: $PROJECT"
is_safe_slug "$BRANCH" || fail "invalid --branch name: $BRANCH"
if [ -n "$DOMAIN" ]; then
  is_safe_domain "$DOMAIN" || fail "invalid --domain: $DOMAIN"
fi
if [ "$PROVIDER" != "cloudflare-pages" ]; then
  fail "unsupported static edge provider: $PROVIDER (expected cloudflare-pages)"
fi
[ -d "$DIST_DIR" ] || fail "dist directory not found: $DIST_DIR"

# 1. Required static SEO & entry artifacts
for req_file in index.html sitemap.xml robots.txt; do
  target="${DIST_DIR}/${req_file}"
  [ -s "$target" ] || fail "missing or empty required static artifact: ${target}"
done

# Basic structural sanity on sitemap.xml and robots.txt
grep -Fq "<urlset" "${DIST_DIR}/sitemap.xml" || fail "sitemap.xml missing <urlset element"
grep -Eqi "^User-agent:" "${DIST_DIR}/robots.txt" || fail "robots.txt missing User-agent directive"

# 2. Cloudflare Pages security _headers verification
HEADERS_FILE="${DIST_DIR}/_headers"
if [ "$REQUIRE_HEADERS" -eq 1 ]; then
  [ -s "$HEADERS_FILE" ] || fail "missing required security _headers file: ${HEADERS_FILE}"
  for tok in "/*" "X-Content-Type-Options: nosniff" "X-Frame-Options: DENY" "Referrer-Policy:" "Content-Security-Policy:"; do
    grep -Fq "$tok" "$HEADERS_FILE" || fail "_headers missing required directive: ${tok}"
  done
fi

# 3. Reject forbidden database or credential files in dist_dir
bad_files="$(find "$DIST_DIR" -type f \( \
  -name '*.db' -o -name '*.sqlite' -o -name '*.sqlite3' \
  -o -name '.env' -o -name '*.env' -o -name '*.key' -o -name '*.pem' \
\) 2>/dev/null || true)"
if [ -n "$bad_files" ]; then
  fail "forbidden database or secret artifact found in dist_dir: ${bad_files}"
fi

# 4. Scan static bundle for accidental leaked secrets (patterns built without literal token shapes)
p_sk="sk""_live_"
p_wh="wh""sec_"
p_gh="gh""p_"
p_pk="BEGIN ""PRIVATE KEY"
secret_hits="$(grep -rnE "(${p_sk}|${p_wh}|${p_gh}|${p_pk})" "$DIST_DIR" 2>/dev/null || true)"
if [ -n "$secret_hits" ]; then
  fail "potential secret detected in static dist_dir; aborting deploy"
fi

# 5. Deterministic deploy plan matching bloodserver_deploy.build_site_deploy_plan
printf 'static-edge: validated dist=%s (index.html, sitemap.xml, robots.txt, zero secrets)\n' "$DIST_DIR"
printf 'static-edge: plan: wrangler pages deploy %s --project-name %s --branch %s\n' "$DIST_DIR" "$PROJECT" "$BRANCH"
if [ -n "$DOMAIN" ]; then
  printf 'static-edge: probe: curl -fsSI --max-time 5 https://%s/\n' "$DOMAIN"
fi

if [ "$DRY_RUN" -eq 1 ]; then
  printf '[dry-run] static-edge deploy verified (zero live upload executed)\n'
  exit 0
fi

# Fail-closed live execution gate
if [ "$CONFIRM_LIVE" != "$PROJECT" ]; then
  fail "live upload blocked: pass --confirm-live ${PROJECT} alongside --execute"
fi

command -v wrangler >/dev/null 2>&1 || fail "wrangler CLI not found in PATH"
wrangler pages deploy "$DIST_DIR" --project-name "$PROJECT" --branch "$BRANCH"
if [ -n "$DOMAIN" ]; then
  curl -fsSI --max-time 5 "https://${DOMAIN}/" >/dev/null
fi
printf 'static-edge: live deploy complete for %s\n' "$PROJECT"
