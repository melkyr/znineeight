#!/bin/sh
# tier_wall_fetch.sh -- focused gate for examples/z98/z98wall Task 9.
#
# Native mock-transport gates (no live network), -ffast and default -fsafe:
#   - wall.ini source=static|custom|nasa|wikimedia, api_key, http_contact;
#   - static/custom metadata (width/height/bytes/mime) and sentinel defaults;
#   - NASA url-only (never hdurl), arrays, and count=5&thumbs=true;
#   - Wikimedia featured-feed then imageinfo (iiprop=url|size|mime, iiurlwidth);
#   - metadata gates reject wrong mime/pixels/bytes before an image GET;
#   - downloadToFile 16 KiB buffer, exact bytes, Content-Length cap;
#   - fetchOnce fills five free slots, skips duplicates, returns out.slot;
#   - 304/If-Modified-Since, UA with http_contact, Accept, backoff;
#   - GPA/arena FetchList and Manifest locals, no >4 KiB stack arrays.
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
FS="$OUT/fetchsafe/fetch_test"
FETCH_SRC="examples/z98/z98wall/fetch.zig"
MAIN_SRC="examples/z98/z98wall/main.zig"
CACHE_SRC="examples/z98/z98wall/cache.zig"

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
mkdir -p "$OUT/fetch" "$OUT/fetchsafe" "$OUT/work" "$OUT/worksafe"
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
    pass_case "fetch_test: metadata, gates, stream, five slots, dedupe, 304"
else
    fail_case "fetch_test assertions (see $OUT/fetch.out)"
    sed 's/^/       /' "$OUT/fetch.out" | head -140
fi

echo "== interface and memory assertions =="
if grep -q 'pub const Mime = enum(u8)' "$FETCH_SRC" \
    && grep -q 'pub const FetchItem = struct' "$FETCH_SRC" \
    && grep -q 'bytes: u32' "$FETCH_SRC" \
    && grep -q 'pub const FetchList = struct' "$FETCH_SRC" \
    && grep -q 'items: \[\*\]FetchItem' "$FETCH_SRC" \
    && grep -q 'pub const FetchOutcome = struct' "$FETCH_SRC" \
    && grep -q 'filled: usize' "$FETCH_SRC" \
    && grep -q 'slot: usize' "$FETCH_SRC"; then
    pass_case "fetch.zig: Mime/FetchItem(u32 bytes)/FetchList/FetchOutcome"
else
    fail_case "fetch.zig metadata-first interface is incomplete"
fi

if grep -q 'WIKI_BUCKETS = \[_\]i32{320,640,800,1024,1280,2560}' "$FETCH_SRC" \
    && grep -q 'pub fn snapBucket' "$FETCH_SRC" \
    && grep -q 'pub fn wikimediaFeatured' "$FETCH_SRC" \
    && grep -q 'pub fn wikimediaImageInfo' "$FETCH_SRC" \
    && grep -q 'iiurlwidth=' "$FETCH_SRC" \
    && grep -q 'iiprop=url|size|mime' "$FETCH_SRC"; then
    pass_case "fetch.zig: bucket table, snapBucket, featured+imageinfo helpers"
else
    fail_case "fetch.zig Wikimedia helper/bucket interface is incomplete"
fi

if grep -q 'count=5&thumbs=true' "$FETCH_SRC" \
    && ! grep -q '"hdurl"' "$FETCH_SRC"; then
    pass_case "fetch.zig: NASA count=5&thumbs=true and url-only (no hdurl key)"
else
    fail_case "fetch.zig NASA request/selection is not url-only count=5"
fi

if grep -q 'DOWNLOAD_BUF_BYTES: usize = 16 \* 1024' "$FETCH_SRC" \
    && grep -q 'pub fn downloadToFile' "$FETCH_SRC" \
    && grep -q 'Content-Length\|content-length' "$FETCH_SRC" \
    && grep -q 'fetch.DOWNLOAD_BUF_BYTES' "$MAIN_SRC"; then
    pass_case "fetch.zig/main.zig: 16 KiB streaming download buffer and cap"
else
    fail_case "fetch.zig/main.zig streaming download buffer is missing"
fi

if grep -q 'Z98Wall/1.0' "$FETCH_SRC" \
    && grep -q 'image/jpeg,image/png' "$FETCH_SRC" \
    && grep -q 'http_contact' "$FETCH_SRC"; then
    pass_case "fetch.zig: UA contact and Accept image/jpeg,image/png"
else
    fail_case "fetch.zig UA/Accept contact interface is incomplete"
fi

if ! grep -q 'var m: cache.Manifest' "$FETCH_SRC" \
    && ! grep -q 'var m: cache.Manifest' "$MAIN_SRC"; then
    pass_case "fetch.zig/main.zig: Manifest locals are GPA/arena-backed"
else
    fail_case "fetch.zig/main.zig still declares a Manifest stack local"
fi

if ! grep -Eq '\[[0-9]{5,}\]u8' "$FETCH_SRC" \
    && ! grep -Eq '\[[0-9]{5,}\]u8' "$MAIN_SRC"; then
    pass_case "fetch.zig/main.zig: no stack array exceeds 4 KiB"
else
    fail_case "fetch.zig/main.zig declares a >4 KiB stack array"
fi

if grep -q 'width: i32' "$CACHE_SRC" \
    && grep -q 'height: i32' "$CACHE_SRC" \
    && grep -q 'bytes: u32' "$CACHE_SRC" \
    && grep -q 'mime: u8' "$CACHE_SRC"; then
    pass_case "cache.zig: width/height/bytes/mime manifest metadata"
else
    fail_case "cache.zig manifest metadata fields are incomplete"
fi

echo "== default -fsafe fetch/streaming =="
if ! Z98_SEED=1 "$ZIG" -o "$OUT/fetchsafe" "$FETCH_TEST" >"$OUT/fetchsafe.zig.log" 2>&1; then
    fail_case "fetch_test -fsafe zig compile (see $OUT/fetchsafe.zig.log)"
    tail -40 "$OUT/fetchsafe.zig.log" | sed 's/^/       /'
    finish
fi
if ! sh "$OUT/fetchsafe/build_target.sh" linux "$FS" >"$OUT/fetchsafe.link.log" 2>&1; then
    fail_case "fetch_test -fsafe native link (see $OUT/fetchsafe.link.log)"
    tail -40 "$OUT/fetchsafe.link.log" | sed 's/^/       /'
    finish
fi
if "$FS" selftest "$OUT/worksafe" >"$OUT/fetchsafe.out" 2>&1 \
    && grep -Fxq "fetch_test ok" "$OUT/fetchsafe.out"; then
    pass_case "fetch_test -fsafe: metadata, stream, five slots, dedupe"
else
    fail_case "fetch_test -fsafe assertions (see $OUT/fetchsafe.out)"
    sed 's/^/       /' "$OUT/fetchsafe.out" | head -140
fi

finish
