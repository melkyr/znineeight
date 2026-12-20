#!/bin/sh
# emit_httpgit.sh -- emit the z9git smart-HTTP entry with the seed-built zig1.
#
# Regression for the private top-level MAX_LEN collision with std_slhdsa:
# emitting httpgit.zig must reach C generation and write the httpgit_*.c
# translation unit. The emitted C is not built or run here.
#
# Env: ZIG  seed-built zig1_5_clean (required)
#      OUT  scratch dir (default /tmp/p5m4c_httpgit_emit)

set -u

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../../../.." && pwd)"
ZIG="${ZIG:-}"
OUT="${OUT:-/tmp/p5m4c_httpgit_emit}"

if [ -z "$ZIG" ]; then
    echo "FAIL: ZIG is not set"
    exit 1
fi

if [ ! -x "$ZIG" ]; then
    echo "FAIL: compiler not found: $ZIG"
    exit 1
fi

rm -rf "$OUT"
mkdir -p "$OUT"

cd "$ROOT" || exit 1

if ! timeout 300 "$ZIG" -osw -o "$OUT" examples/z98/z9git/httpgit.zig; then
    echo "FAIL: httpgit.zig emit"
    exit 1
fi

if ! ls "$OUT"/httpgit_*.c >/dev/null 2>&1; then
    echo "FAIL: no httpgit_*.c emitted in $OUT"
    exit 1
fi

echo "httpgit emit PASS"
