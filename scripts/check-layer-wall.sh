#!/bin/sh
# Layer 3 libraries cannot consume apps or bind host services.
set -eu
[ -f workspace.blood ] && [ -d packages ] || {
  echo "layer-wall: run from the workspace root" >&2
  exit 1
}
if [ -e .github/workflows ] || [ -L .github/workflows ]; then
  echo "LAYER WALL VIOLATION: .github/workflows is forbidden (use clot merge queue)" >&2
  exit 1
fi

# Match standalone names, dotted package names and Git repo paths.
awk '
  /["\/.](starter[-_]app|decidy|decisions|eddy|unstucky|stucky|yappy|yaptocash|scaly|story|findy|personal[-_][[:alnum:]_-]+|bloodbot|freewill)["\/.]/ {
    print "LAYER WALL VIOLATION: downstream reference in " FILENAME ":" FNR
    failed = 1
  }
  END { if (failed) exit 1 }
' packages/*/package.blood >&2

# A provider block can span lines. End each record at the next closing brace.
find packages -name '*.blood' ! -name '*_tests.blood' -exec awk -v RS='}' '
  /provide[[:space:]]*\{.*std\.sys\.[A-Za-z0-9_]+\.Live/ {
    print "LAYER WALL VIOLATION: host provider in " FILENAME
    failed = 1
  }
  END { if (failed) exit 1 }
' {} + >&2
echo "layer-wall: OK (0 upward/downstream imports, 0 forbidden workflows, 0 Live service_wiring in packages/*)"
