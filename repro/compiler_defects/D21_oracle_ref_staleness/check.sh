#!/bin/sh
set -u

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
REPO_ROOT=$(CDPATH= cd -- "$SCRIPT_DIR/../../.." && pwd)
cd "$REPO_ROOT"

PATHS="sf/src sf/docs/tech_docs docs/reference docs/sf"

count=0
for p in $PATHS; do
    [ -d "$p" ] || continue
    n=$(grep -rn '0\.15\.2' "$p" 2>/dev/null | wc -l)
    count=$((count + n))
done

printf 'authoritative oracle: Zig 0.17.1\n'
printf 'stale 0.15.2 references: %d\n' "$count"

if [ "$count" -ne 0 ]; then
    printf 'result: FAIL (stale 0.15.2 references remain)\n'
    exit 1
fi

printf 'result: PASS\n'
exit 0
