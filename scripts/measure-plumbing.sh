#!/bin/sh
# G-01: lines of local plumbing that a shared package already provides.
# Sums wc -l over scripts/plumbing-files.txt (missing files count 0). Last line = number.
set -u
cd "$(dirname "$0")/.." || exit 2
total=0
for f in $(grep -vE '^\s*(#|$)' scripts/plumbing-files.txt | awk '{print $1}'); do
    [ -f "$f" ] && total=$((total + $(wc -l < "$f")))
done
echo "$total"
