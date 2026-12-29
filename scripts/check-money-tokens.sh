#!/bin/sh
# P-01 / G-02: a file that checks a founder approval token for presence must
# also verify it (constant-time match + strength via bloodkit.mcp).
# Prints offending files, then the count on the last line.
# Exit 0 when the count is 0; with --count always exit 0 (for goal measures).
set -u
cd "$(dirname "$0")/.." || exit 2
bad=0
for f in $(grep -rlE 'approval_token\.trim\(\)\.is_empty\(\)|is_blank_str\([a-z_.]*approval_token\)' packages starter-app --include='*.blood' | grep -v '_tests\.blood$' | sort); do
    if ! grep -qE 'constant_time_eq|verify_founder_approval|founder_approval_ok' "$f"; then
        echo "presence-only founder token check: $f"
        bad=$((bad + 1))
    fi
done
echo "$bad"
[ "${1:-}" = "--count" ] && exit 0
[ "$bad" -eq 0 ]
