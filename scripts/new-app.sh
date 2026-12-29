#!/bin/sh
# Legacy backward-compatible shell scaffolder for bloodspine's starter-app.
# Canonical CLI: use `spine new` (`packages/cli`, entry `spine.cli.main`) for
# 5-Tier Strict One-Way DAG scaffolding (`site|tool|desktop|saas|ai|media`),
# `add`, `dev`, `doctor`, `bench`, `bundle`, `deploy --dry-run`, `gen`,
# `check-gen`, `check-dag`, and `verify`.
# Usage: ./scripts/new-app.sh <app-slug> "<Display Name>" <target-dir> [--local | --git-tag TAG] [--force]
set -eu

usage() {
  cat >&2 <<'EOF'
Usage: ./scripts/new-app.sh <app-slug> "<Display Name>" <target-dir> [--local | --git-tag TAG] [--force]

Options:
  --local         Vendor local bloodspine packages/* into <target-dir>/packages/ (default, works offline)
  --git-tag TAG   Reference github:henriquemeireles7/bloodspine@TAG in package.blood
  --force         Allow overwriting a non-empty target directory
EOF
}

if [ "$#" -lt 3 ]; then
  usage
  exit 2
fi

APP_SLUG="$1"
DISPLAY_NAME="$2"
TARGET_DIR="$3"
shift 3

MODE="local"
GIT_TAG=""
FORCE=0

while [ "$#" -gt 0 ]; do
  case "$1" in
    --local)
      MODE="local"
      shift
      ;;
    --git-tag)
      if [ "$#" -lt 2 ]; then
        echo "error: --git-tag requires a tag value" >&2
        exit 2
      fi
      MODE="git"
      GIT_TAG="$2"
      shift 2
      ;;
    --git-tag=*)
      MODE="git"
      GIT_TAG="${1#--git-tag=}"
      shift
      ;;
    --force)
      FORCE=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "error: unknown flag: $1" >&2
      usage
      exit 2
      ;;
  esac
done

# Validate <app-slug>: lowercase alnum + '-' or '_', 2..48 chars, starts with alnum
case "$APP_SLUG" in
  ""|*[!a-z0-9_-]*|[!a-z0-9]*|*[!a-z0-9])
    echo "error: invalid app-slug '$APP_SLUG' (must start/end with lowercase alnum and contain only a-z, 0-9, -, _)" >&2
    exit 2
    ;;
esac

if [ "${#APP_SLUG}" -lt 2 ] || [ "${#APP_SLUG}" -gt 48 ]; then
  echo "error: app-slug length must be 2..48 characters" >&2
  exit 2
fi

if [ -z "$DISPLAY_NAME" ]; then
  echo "error: display name must not be empty" >&2
  exit 2
fi

NL='
'
CR=$(printf '\r')
BS='\'
case "$DISPLAY_NAME" in
  *'"'*|*'$'*|*"$BS"*|*'`'*|*"$NL"*|*"$CR"*)
    echo "error: display name must not contain quotes, \$, backslashes, backticks, or newlines" >&2
    exit 2
    ;;
esac

if [ "$MODE" = "git" ]; then
  case "$GIT_TAG" in
    ""|-*|*..*|/*|*/|*//*|*[!A-Za-z0-9._/-]*)
      echo "error: invalid --git-tag '$GIT_TAG' (allowed: [A-Za-z0-9._/-]+, no leading '-', no '..')" >&2
      exit 2
      ;;
  esac
fi

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd -P)
SPINE_ROOT=$(CDPATH= cd -- "$SCRIPT_DIR/.." && pwd -P)
SAFE_IDENT=$(printf '%s' "$APP_SLUG" | tr '-' '_')

if [ ! -d "$SPINE_ROOT/starter-app" ]; then
  echo "error: starter-app/ not found under $SPINE_ROOT" >&2
  exit 1
fi

if [ -e "$TARGET_DIR" ]; then
  if [ ! -d "$TARGET_DIR" ]; then
    echo "error: target '$TARGET_DIR' exists and is not a directory" >&2
    exit 1
  fi
  TARGET_CANON=$(CDPATH= cd -- "$TARGET_DIR" && pwd -P)
  case "$TARGET_CANON" in
    "/"|"$SPINE_ROOT"|"$SPINE_ROOT/packages"|"$SPINE_ROOT/ops"|"$SPINE_ROOT/starter-app"|"$SPINE_ROOT/scripts")
      echo "error: refusing to scaffold into protected path '$TARGET_CANON'" >&2
      exit 2
      ;;
  esac
  if [ -n "$(ls -A "$TARGET_DIR" 2>/dev/null)" ] && [ "$FORCE" -ne 1 ]; then
    echo "error: target directory '$TARGET_DIR' is non-empty (pass --force to overwrite)" >&2
    exit 1
  fi
fi

mkdir -p "$TARGET_DIR/$APP_SLUG/src" "$TARGET_DIR/scripts"

# Copy starter-app source files
cp -R "$SPINE_ROOT/starter-app/src/." "$TARGET_DIR/$APP_SLUG/src/"

# Copy toolchain, lockfile, ops/, bandage config, and layer-wall script
cp "$SPINE_ROOT/blood-toolchain.toml" "$TARGET_DIR/blood-toolchain.toml"
cp "$SPINE_ROOT/package.lock" "$TARGET_DIR/package.lock"
if [ -f "$SPINE_ROOT/bandage.toml" ]; then
  cp "$SPINE_ROOT/bandage.toml" "$TARGET_DIR/bandage.toml"
fi
if [ -d "$SPINE_ROOT/ops" ]; then
  rm -rf "$TARGET_DIR/ops"
  cp -R "$SPINE_ROOT/ops" "$TARGET_DIR/ops"
fi
if [ -f "$SPINE_ROOT/scripts/check-layer-wall.sh" ]; then
  cp "$SPINE_ROOT/scripts/check-layer-wall.sh" "$TARGET_DIR/scripts/check-layer-wall.sh"
  chmod +x "$TARGET_DIR/scripts/check-layer-wall.sh"
fi

# Escape replacement values for awk/sed safety
esc_display=$(printf '%s' "$DISPLAY_NAME" | sed 's/[\\&|]/\\&/g')

# Copy and adapt clot.json for the generated app
sed "s|starter-app/|$APP_SLUG/|g" "$SPINE_ROOT/clot.json" > "$TARGET_DIR/clot.json"

# Rewrite starter_app identifiers, slug, and display name in all copied .blood files
for f in "$TARGET_DIR/$APP_SLUG/src/"*.blood; do
  [ -f "$f" ] || continue
  sed \
    -e "s|namespace starter_app|namespace $SAFE_IDENT|g" \
    -e "s|APP_SLUG: str = \"starter-app\"|APP_SLUG: str = \"$APP_SLUG\"|g" \
    -e "s|APP_DISPLAY_NAME: str = \"Starter App\"|APP_DISPLAY_NAME: str = \"$esc_display\"|g" \
    -e "s|DEFAULT_PROJECT_ID: str = \"starter-app\"|DEFAULT_PROJECT_ID: str = \"$APP_SLUG\"|g" \
    -e "s|starter-app\\.db|$APP_SLUG.db|g" \
    -e "s|\\.starter-storage|.$APP_SLUG-storage|g" \
    "$f" > "$f.tmp"
  mv "$f.tmp" "$f"
done

BLOODFLOWS_REV="3030efec20bf0e7127bce955c547c50ba7c591fa"
BLOODUI_REV="3cc5bb87a02f8604bd02046450d277276181dd93"

if [ "$MODE" = "local" ]; then
  rm -rf "$TARGET_DIR/packages"
  mkdir -p "$TARGET_DIR/packages"
  for pkg in guard contract observe mcp-kit macos-shell web-core payments otel support ui flows storage connectors notify auth jobs; do
    cp -R "$SPINE_ROOT/packages/$pkg" "$TARGET_DIR/packages/$pkg"
  done

  cat > "$TARGET_DIR/workspace.blood" <<EOF
Workspace {
    members: [
        "packages/guard",
        "packages/contract",
        "packages/observe",
        "packages/mcp-kit",
        "packages/macos-shell",
        "packages/web-core",
        "packages/payments",
        "packages/otel",
        "packages/support",
        "packages/ui",
        "packages/flows",
        "packages/storage",
        "packages/connectors",
        "packages/notify",
        "packages/auth",
        "packages/jobs",
        "$APP_SLUG"
    ]
    toolchain: "0.0.23"
    grants: [
        Grant { via: ["bloodkit.otel_sink", "bloodkit.vault"], caps: [.Fs, .Random] }
        Grant { via: ["bloodkit.http", "tls"], caps: [.Fs] }
        Grant { via: ["bloodkit.http", "tls.io"], caps: [.Fs, .Net] }
    ]
}
EOF

  cat > "$TARGET_DIR/$APP_SLUG/package.blood" <<EOF
Package {
    name: "$SAFE_IDENT"
    version: "0.1.0"
    entry: "$SAFE_IDENT.main"
    caps: [.Fs, .Env, .Stdio, .Clock, .Process, .Net, .Random, .Scheduler]
    deps: [
        Dep { name: "bsqlite", source: .Blood, caps: [.Clock, .Fs, .Stdio] }
        Dep { name: "bloodflows.core", source: .Git { url: "https://github.com/henriquemeireles7/bloodflows.git", rev: "$BLOODFLOWS_REV", path: "packages/core" }, caps: [] }
        Dep { name: "bloodui.site", source: .Git { url: "https://github.com/henriquemeireles7/bloodui.git", rev: "$BLOODUI_REV", path: "packages/site" }, caps: [] }
        Dep { name: "getzeny.guard", caps: [] }
        Dep { name: "getzeny.contract", caps: [] }
        Dep { name: "getzeny.observe", caps: [.Fs, .Env, .Stdio, .Clock, .Net, .Random] }
        Dep { name: "getzeny.flows", caps: [.Fs, .Clock, .Random, .Stdio] }
        Dep { name: "getzeny.web_core", caps: [.Fs, .Env, .Stdio, .Clock, .Net, .Random, .Scheduler] }
        Dep { name: "getzeny.auth", caps: [.Fs, .Env, .Stdio, .Clock, .Net, .Random, .Scheduler] }
        Dep { name: "getzeny.jobs", caps: [.Fs, .Env, .Stdio, .Clock, .Net, .Random, .Scheduler] }
        Dep { name: "getzeny.payments", caps: [.Fs, .Env, .Stdio, .Clock, .Process, .Net, .Random, .Scheduler] }
        Dep { name: "getzeny.storage", caps: [.Fs, .Env, .Stdio, .Clock, .Net, .Random, .Scheduler] }
        Dep { name: "getzeny.connectors", caps: [.Fs, .Env, .Stdio, .Clock, .Process, .Net, .Random, .Scheduler] }
        Dep { name: "getzeny.notify", caps: [.Fs, .Env, .Stdio, .Clock, .Process, .Net, .Random, .Scheduler] }
        Dep { name: "getzeny.mcp_kit", caps: [.Fs, .Env, .Stdio, .Clock] }
        Dep { name: "getzeny.ui", caps: [.Fs, .Stdio] }
        Dep { name: "getzeny.otel", caps: [.Fs, .Env, .Stdio, .Clock, .Net, .Random] }
        Dep { name: "getzeny.support", caps: [.Fs, .Env, .Stdio, .Clock, .Net, .Random] }
        Dep { name: "getzeny.macos_shell", caps: [.Fs, .Env, .Stdio, .Process, .Clock] }
    ]
}
EOF
else
  REPO_URL="https://github.com/henriquemeireles7/spine.git"
  cat > "$TARGET_DIR/workspace.blood" <<EOF
Workspace {
    members: [
        "$APP_SLUG"
    ]
    toolchain: "0.0.23"
    grants: [
        Grant { via: ["bloodkit.otel_sink", "bloodkit.vault"], caps: [.Fs, .Random] }
        Grant { via: ["bloodkit.http", "tls"], caps: [.Fs] }
        Grant { via: ["bloodkit.http", "tls.io"], caps: [.Fs, .Net] }
    ]
}
EOF

  cat > "$TARGET_DIR/$APP_SLUG/package.blood" <<EOF
Package {
    name: "$SAFE_IDENT"
    version: "0.1.0"
    entry: "$SAFE_IDENT.main"
    caps: [.Fs, .Env, .Stdio, .Clock, .Process, .Net, .Random, .Scheduler]
    deps: [
        Dep { name: "bsqlite", source: .Blood, caps: [.Clock, .Fs, .Stdio] }
        Dep { name: "bloodflows.core", source: .Git { url: "https://github.com/henriquemeireles7/bloodflows.git", rev: "$BLOODFLOWS_REV", path: "packages/core" }, caps: [] }
        Dep { name: "bloodui.site", source: .Git { url: "https://github.com/henriquemeireles7/bloodui.git", rev: "$BLOODUI_REV", path: "packages/site" }, caps: [] }
        Dep { name: "getzeny.guard", source: .Git { url: "$REPO_URL", tag: "$GIT_TAG", path: "packages/guard" }, caps: [] }
        Dep { name: "getzeny.contract", source: .Git { url: "$REPO_URL", tag: "$GIT_TAG", path: "packages/contract" }, caps: [] }
        Dep { name: "getzeny.observe", source: .Git { url: "$REPO_URL", tag: "$GIT_TAG", path: "packages/observe" }, caps: [.Fs, .Env, .Stdio, .Clock, .Net, .Random] }
        Dep { name: "getzeny.flows", source: .Git { url: "$REPO_URL", tag: "$GIT_TAG", path: "packages/flows" }, caps: [.Fs, .Clock, .Random, .Stdio] }
        Dep { name: "getzeny.web_core", source: .Git { url: "$REPO_URL", tag: "$GIT_TAG", path: "packages/web-core" }, caps: [.Fs, .Env, .Stdio, .Clock, .Net, .Random, .Scheduler] }
        Dep { name: "getzeny.auth", source: .Git { url: "$REPO_URL", tag: "$GIT_TAG", path: "packages/auth" }, caps: [.Fs, .Env, .Stdio, .Clock, .Net, .Random, .Scheduler] }
        Dep { name: "getzeny.jobs", source: .Git { url: "$REPO_URL", tag: "$GIT_TAG", path: "packages/jobs" }, caps: [.Fs, .Env, .Stdio, .Clock, .Net, .Random, .Scheduler] }
        Dep { name: "getzeny.payments", source: .Git { url: "$REPO_URL", tag: "$GIT_TAG", path: "packages/payments" }, caps: [.Fs, .Env, .Stdio, .Clock, .Process, .Net, .Random, .Scheduler] }
        Dep { name: "getzeny.storage", source: .Git { url: "$REPO_URL", tag: "$GIT_TAG", path: "packages/storage" }, caps: [.Fs, .Env, .Stdio, .Clock, .Net, .Random, .Scheduler] }
        Dep { name: "getzeny.connectors", source: .Git { url: "$REPO_URL", tag: "$GIT_TAG", path: "packages/connectors" }, caps: [.Fs, .Env, .Stdio, .Clock, .Process, .Net, .Random, .Scheduler] }
        Dep { name: "getzeny.notify", source: .Git { url: "$REPO_URL", tag: "$GIT_TAG", path: "packages/notify" }, caps: [.Fs, .Env, .Stdio, .Clock, .Process, .Net, .Random, .Scheduler] }
        Dep { name: "getzeny.mcp_kit", source: .Git { url: "$REPO_URL", tag: "$GIT_TAG", path: "packages/mcp-kit" }, caps: [.Fs, .Env, .Stdio, .Clock] }
        Dep { name: "getzeny.ui", source: .Git { url: "$REPO_URL", tag: "$GIT_TAG", path: "packages/ui" }, caps: [.Fs, .Stdio] }
        Dep { name: "getzeny.otel", source: .Git { url: "$REPO_URL", tag: "$GIT_TAG", path: "packages/otel" }, caps: [.Fs, .Env, .Stdio, .Clock, .Net, .Random] }
        Dep { name: "getzeny.support", source: .Git { url: "$REPO_URL", tag: "$GIT_TAG", path: "packages/support" }, caps: [.Fs, .Env, .Stdio, .Clock, .Net, .Random] }
        Dep { name: "getzeny.macos_shell", source: .Git { url: "$REPO_URL", tag: "$GIT_TAG", path: "packages/macos-shell" }, caps: [.Fs, .Env, .Stdio, .Process, .Clock] }
    ]
}
EOF
fi

echo "new-app: created '$DISPLAY_NAME' ($SAFE_IDENT) in $TARGET_DIR (mode=$MODE)"
