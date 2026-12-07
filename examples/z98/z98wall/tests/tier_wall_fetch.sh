#!/bin/sh
# tier_wall_fetch.sh -- focused gate for examples/z98/z98wall Task 15.
#
# Native mock-transport gate (no live network):
#   - wall.ini source=static|custom|nasa|wikimedia and api_key (default DEMO_KEY);
#   - static/custom {"images":[{id,url,title,credit}]} parse, optional fields,
#     unknown fields ignored, missing field and truncated JSON rejection;
#   - NASA APOD mapping (date/url/hdurl/title/copyright, skip non-image) and
#     Wikimedia featured image mapping (url/title/credit);
#   - request URL building plus If-Modified-Since/304 and User-Agent;
#   - new/duplicate id, bad CRC refresh, 10,000,000 B download cap;
#   - in-memory backoff 1h -> 3h -> 6h -> 12h transitions.
#
# Env: ZIG  seed-built zig1_5_clean (default /tmp/p5m3_std/zig1_5_clean)
#      OUT  scratch dir (default /tmp/p5m3_wall)

set -u

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
ROOT="$(cd "$APP_DIR/../../.." && pwd)"
ZIG="${ZIG:-/tmp/p5m3_std/zig1_5_clean}"
OUT="${OUT:-/tmp/p5m3_wall}"
FETCH_TEST="examples/z98/z98wall/tests/fetch_test.zig"
FT="$OUT/fetch/fetch_test"

PASSES=0
FAILS=0

pass_case() { echo "ok   - $1"; PASSES=$((PASSES + 1)); }
fail_case() { echo "FAIL - $1"; FAILS=$((FAILS + 1)); }

finish() {
    echo
    echo "== tier_wall_fetch summary: $PASSES passed, $FAILS failed =="
    if [ "$FAILS" -ne 0 ]; then
        echo "TIER_WALL_FETCH FAIL"
        exit 1
    fi
    echo "TIER_WALL_FETCH PASS"
    exit 0
}

if [ ! -x "$ZIG" ]; then
    echo "FAIL: compiler not found: $ZIG"
    echo "      build it from seed v166: /tmp/p5m3_std/zig1_5_clean"
    exit 1
fi
for tool in grep tail sed; do
    if ! command -v "$tool" >/dev/null 2>&1; then
        echo "FAIL: required host tool not found: $tool"
        exit 1
    fi
done

rm -rf "$OUT"
mkdir -p "$OUT/fetch" "$OUT/work"
cd "$ROOT" || exit 1

echo "== native mock-transport test =="
if ! "$ZIG" -ffast -o "$OUT/fetch" "$FETCH_TEST" >"$OUT/fetch.zig.log" 2>&1; then
    fail_case "fetch_test zig compile (see $OUT/fetch.zig.log)"
    tail -40 "$OUT/fetch.zig.log" | sed 's/^/       /'
    finish
fi
if ! sh "$OUT/fetch/build_target.sh" linux "$FT" >"$OUT/fetch.link.log" 2>&1; then
    fail_case "fetch_test native link (see $OUT/fetch.link.log)"
    tail -40 "$OUT/fetch.link.log" | sed 's/^/       /'
    finish
fi
if "$FT" selftest "$OUT/work" >"$OUT/fetch.out" 2>&1 \
    && grep -Fxq "fetch_test ok" "$OUT/fetch.out"; then
    pass_case "fetch_test: adapters, config, 304, CRC, cap, backoff"
else
    fail_case "fetch_test assertions (see $OUT/fetch.out)"
    sed 's/^/       /' "$OUT/fetch.out" | head -120
fi

finish
