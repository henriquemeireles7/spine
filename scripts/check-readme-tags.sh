#!/bin/sh
# P-03 / G-03: every release tag a README or FRAMEWORK example pins must exist.
# Prints missing tags, then the count on the last line.
# Exit 0 when the count is 0; with --count always exit 0 (for goal measures).
set -u
cd "$(dirname "$0")/.." || exit 2
bad=0
for t in $(grep -hoE '(bloodspine@|--git-tag )v[0-9]+\.[0-9]+\.[0-9]+' README.md FRAMEWORK.md 2>/dev/null | sed -E 's/.*(v[0-9.]+)$/\1/' | sort -u); do
    if ! git rev-parse -q --verify "refs/tags/$t" >/dev/null; then
        echo "README pins missing tag: $t"
        bad=$((bad + 1))
    fi
done
echo "$bad"
[ "${1:-}" = "--count" ] && exit 0
[ "$bad" -eq 0 ]
