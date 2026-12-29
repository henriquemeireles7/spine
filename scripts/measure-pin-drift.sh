#!/bin/sh
# G-04: max commits behind main across shared-brick pins (clot.lib excluded:
# it pins the latest release tag by policy, card cl-8d40). Last line = number.
# clot fleet deps exits 1 when any pin is stale; that is data here, not an error.
set -u
cd "$(dirname "$0")/.." || exit 2
json=$(clot fleet deps --repo bloodspine --json 2>/dev/null)
[ -n "$json" ] || { echo "clot fleet deps returned nothing" >&2; exit 2; }
printf '%s' "$json" | jq -e '[.pins[] | select(.upstream != "clot") | .commits_behind // 0] | max // 0'
