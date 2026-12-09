#!/bin/sh
# tier_wall_collection.sh -- focused gate for examples/z98/z98wall Task 14.
#
# Native cache/config gate:
#   - tests/cache_test.zig: wall.ini defaults/keys/clamp; MANIFEST.INI exact
#     schema; new slot; duplicate id; eviction (smallest fetched, tie lowest);
#     next rotation; corrupt/truncated manifest; keep=5/max=50; CRC helper.
# Win9x app gate (Wine is evidence only):
#   - collection mode rotates offline, advancing MANIFEST.INI next;
#   - empty/corrupt collection and CRC mismatch keep the last wall.bmp;
#   - unsupported WebP slot is skipped, last wallpaper kept, generic reason;
#   - --folder scans a folder, skips WebP, sets a supported image;
#   - mode=folder and mode=fetch config dispatch (fetch logs unsupported);
#   - keep=50 is accepted;
#   - the Task 13 tier_wall.sh still passes.
#
# Env: ZIG  seed-built zig1_5_clean (default /tmp/p5m3_std/zig1_5_clean)
#      OUT  scratch dir (default /tmp/p5m3_wall)

set -u

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
ROOT="$(cd "$APP_DIR/../../.." && pwd)"
ZIG="${ZIG:-/tmp/p5m3_std/zig1_5_clean}"
OUT="${OUT:-/tmp/p5m3_wall}"
ENTRY="examples/z98/z98wall/main.zig"
CACHE_TEST="examples/z98/z98wall/tests/cache_test.zig"
EXE="$OUT/z98wall.exe"
CT="$OUT/cache/cache_test"
FIXDIR="$APP_DIR/tests/fixtures"
FIX="$FIXDIR/wall.png"
CROSS="$ROOT/scripts/win32_cross/cross_nocrt.sh"
WINEPREFIX="${WINEPREFIX:-$OUT/wineprefix}"
export WINEPREFIX
export WINEARCH=win32
export WINEDEBUG="${WINEDEBUG:--all}"

SET_MSG="z98wall: wallpaper set"

PASSES=0
FAILS=0

pass_case() { echo "ok   - $1"; PASSES=$((PASSES + 1)); }
fail_case() { echo "FAIL - $1"; FAILS=$((FAILS + 1)); }

cleanup() {
    wineserver -k >/dev/null 2>&1 || true
}
trap cleanup EXIT INT TERM

finish() {
    echo
    echo "== tier_wall_collection summary: $PASSES passed, $FAILS failed =="
    if [ "$FAILS" -ne 0 ]; then
        echo "TIER_WALL_COLLECTION FAIL"
        exit 1
    fi
    echo "TIER_WALL_COLLECTION PASS"
    exit 0
}

if [ ! -x "$ZIG" ]; then
    echo "FAIL: compiler not found: $ZIG"
    echo "      build it from seed v166: /tmp/p5m3_std/zig1_5_clean"
    exit 1
fi
for tool in i686-w64-mingw32-gcc file timeout wine wineserver xvfb-run od wc grep cmp tail sed; do
    if ! command -v "$tool" >/dev/null 2>&1; then
        echo "FAIL: required host tool not found: $tool"
        exit 1
    fi
done

rm -rf "$OUT"
mkdir -p "$OUT/cache" "$OUT/cachework" "$OUT/case"
cd "$ROOT" || exit 1

if [ ! -f "$FIX" ]; then
    echo "FAIL: missing committed fixture: $FIX"
    finish
fi

# --- Native cache/config test ----------------------------------------------
echo "== native cache/config test =="
if ! "$ZIG" -ffast -o "$OUT/cache" "$CACHE_TEST" >"$OUT/cache.zig.log" 2>&1; then
    fail_case "cache_test zig compile (see $OUT/cache.zig.log)"
    tail -40 "$OUT/cache.zig.log" | sed 's/^/       /'
    finish
fi
if ! sh "$OUT/cache/build_target.sh" linux "$CT" >"$OUT/cache.link.log" 2>&1; then
    fail_case "cache_test native link (see $OUT/cache.link.log)"
    tail -40 "$OUT/cache.link.log" | sed 's/^/       /'
    finish
fi
if "$CT" selftest "$OUT/cachework" >"$OUT/cache.out" 2>&1 \
    && grep -Fxq "cache_test ok" "$OUT/cache.out"; then
    pass_case "cache_test: config, schema, slots, rotation, eviction, corrupt, CRC"
else
    fail_case "cache_test assertions (see $OUT/cache.out)"
    sed 's/^/       /' "$OUT/cache.out" | head -80
fi

# --- No-CRT Win9x build ----------------------------------------------------
echo "== no-CRT cross-build =="
BUILD_LOG="$OUT/build.log"
ROOT="$ROOT" DUMP_TARGET=-osw \
    EXTRA_LIBS="-luser32 -lgdi32 -lshell32 -ladvapi32 -lwsock32" \
    bash "$CROSS" "$ZIG" "$ENTRY" "$OUT/work" "$EXE" >"$BUILD_LOG" 2>&1
BUILD_RC=$?
tail -3 "$BUILD_LOG" | sed 's/^/       /'
if [ "$BUILD_RC" -eq 0 ] && [ -f "$EXE" ]; then
    pass_case "no-CRT build produced $EXE"
else
    fail_case "no-CRT build failed (rc=$BUILD_RC; see $BUILD_LOG)"
    finish
fi

FILEOUT="$(file "$EXE" 2>/dev/null)"
case "$FILEOUT" in
    *PE32*Intel\ 80386*) pass_case "file: $FILEOUT" ;;
    *) fail_case "not a PE32 i386 executable: ${FILEOUT:-<none>}" ;;
esac

# --- BMP header helpers ----------------------------------------------------
read_u8() {
    od -An -v -tu1 -j "$2" -N 1 "$1" | tr -d ' \n'
}

read_u16() {
    f=$1
    off=$2
    set -- $(od -An -v -tu1 -j "$off" -N 2 "$f")
    echo $(( $1 + $2 * 256 ))
}

read_u32() {
    f=$1
    off=$2
    set -- $(od -An -v -tu1 -j "$off" -N 4 "$f")
    echo $(( $1 + $2 * 256 + $3 * 65536 + $4 * 16777216 ))
}

check_bmp() {
    BF=$1
    WANT_W=$2
    WANT_H=$3
    if [ ! -f "$BF" ]; then
        echo "       missing BMP: $BF"
        return 1
    fi
    if [ "$(read_u8 "$BF" 0)" != "66" ] || [ "$(read_u8 "$BF" 1)" != "77" ]; then
        echo "       bad bfType in $BF"
        return 1
    fi
    WIDTH=$(read_u32 "$BF" 18)
    HEIGHT=$(read_u32 "$BF" 22)
    BPP=$(read_u16 "$BF" 28)
    if [ "$WIDTH" != "$WANT_W" ] || [ "$HEIGHT" != "$WANT_H" ] || [ "$BPP" != "24" ]; then
        echo "       bad BMP geometry/format in $BF (${WIDTH}x${HEIGHT} ${BPP}bpp)"
        return 1
    fi
    return 0
}

make_sentinel() {
    printf 'Z98WALL-SENTINEL\n' >"$1/wall.bmp"
    cp "$1/wall.bmp" "$1/sentinel.bmp"
}

unchanged() {
    cmp -s "$1/wall.bmp" "$1/sentinel.bmp"
}

run_app() {
    adir=$1
    shift
    (
        cd "$adir" && xvfb-run -a -s "-screen 0 1024x768x24" \
            timeout 120 wine "$EXE" "$@"
    ) >"$adir/run.log" 2>&1
}

show_next() {
    "$CT" shownext "$1" 2>/dev/null | tr -d '\n'
}

# --- Wine/Xvfb 1024x768 setup ---------------------------------------------
echo "== Wine/Xvfb 1024x768 setup =="
if xvfb-run -a -s "-screen 0 1024x768x24" wineboot -i >"$OUT/wineboot.log" 2>&1; then
    pass_case "Wine prefix initialized under Xvfb 1024x768"
else
    fail_case "wineboot failed (see $OUT/wineboot.log)"
    finish
fi

# --- Collection: offline rotate + next cursor ------------------------------
echo "== collection offline rotate =="
D="$OUT/case/rotate"
mkdir -p "$D/COLLECT"
cp "$FIX" "$D/COLLECT/IMG000.PNG"
cp "$FIX" "$D/COLLECT/IMG001.PNG"
"$CT" addslot "$D/COLLECT" IMG000.PNG id-0 >"$D/add0.log" 2>&1
"$CT" addslot "$D/COLLECT" IMG001.PNG id-1 >"$D/add1.log" 2>&1
printf 'mode=collection\ncollection=COLLECT\nkeep=5\n' >"$D/wall.ini"
run_app "$D"; RC=$?
if [ "$RC" -eq 0 ] && check_bmp "$D/wall.bmp" 1024 768 \
    && [ "$(show_next "$D/COLLECT")" = "next=1" ]; then
    pass_case "collection: first rotate sets BMP and advances next to 1"
else
    fail_case "collection first rotate (rc=$RC; next=$(show_next "$D/COLLECT"))"
    sed 's/^/       /' "$D/run.log" | head -20
fi
run_app "$D"; RC=$?
if [ "$RC" -eq 0 ] && check_bmp "$D/wall.bmp" 1024 768 \
    && [ "$(show_next "$D/COLLECT")" = "next=2" ]; then
    pass_case "collection: offline rotate advances next to 2"
else
    fail_case "collection second rotate (rc=$RC; next=$(show_next "$D/COLLECT"))"
    sed 's/^/       /' "$D/run.log" | head -20
fi

# --- Empty collection keeps the last wallpaper -----------------------------
echo "== empty collection =="
D="$OUT/case/empty"
mkdir -p "$D/COLLECT"
"$CT" emptymanifest "$D/COLLECT" >"$D/empty.log" 2>&1
printf 'mode=collection\ncollection=COLLECT\nkeep=5\n' >"$D/wall.ini"
make_sentinel "$D"
run_app "$D"; RC=$?
if [ "$RC" -eq 0 ] && unchanged "$D" && grep -q "collection empty" "$D/run.log"; then
    pass_case "empty collection: exit 0, last wallpaper kept, reason logged"
else
    fail_case "empty collection (rc=$RC; see $D/run.log)"
    sed 's/^/       /' "$D/run.log" | head -20
fi

# --- Corrupt manifest keeps the last wallpaper -----------------------------
echo "== corrupt manifest =="
D="$OUT/case/corrupt"
mkdir -p "$D/COLLECT"
"$CT" corrupt "$D/COLLECT" >"$D/corrupt.log" 2>&1
printf 'mode=collection\ncollection=COLLECT\nkeep=5\n' >"$D/wall.ini"
make_sentinel "$D"
run_app "$D"; RC=$?
if [ "$RC" -eq 0 ] && unchanged "$D" && grep -q "manifest unreadable" "$D/run.log"; then
    pass_case "corrupt manifest: exit 0, last wallpaper kept, reason logged"
else
    fail_case "corrupt manifest (rc=$RC; see $D/run.log)"
    sed 's/^/       /' "$D/run.log" | head -20
fi

# --- CRC mismatch slot is skipped ------------------------------------------
echo "== CRC mismatch =="
D="$OUT/case/crc"
mkdir -p "$D/COLLECT"
cp "$FIX" "$D/COLLECT/IMG000.PNG"
"$CT" addbadcrc "$D/COLLECT" IMG000.PNG id-bad >"$D/add.log" 2>&1
printf 'mode=collection\ncollection=COLLECT\nkeep=5\n' >"$D/wall.ini"
make_sentinel "$D"
run_app "$D"; RC=$?
if [ "$RC" -eq 0 ] && unchanged "$D" && grep -q "unreadable image" "$D/run.log"; then
    pass_case "CRC mismatch: slot skipped, last wallpaper kept, reason logged"
else
    fail_case "CRC mismatch (rc=$RC; see $D/run.log)"
    sed 's/^/       /' "$D/run.log" | head -20
fi

# --- Missing slot continues to the next slot in the same run ---------------
echo "== missing slot =="
D="$OUT/case/missing"
mkdir -p "$D/COLLECT"
cp "$FIX" "$D/COLLECT/IMG000.PNG"
cp "$FIX" "$D/COLLECT/IMG001.PNG"
"$CT" addslot "$D/COLLECT" IMG000.PNG id-missing >"$D/add0.log" 2>&1
"$CT" addslot "$D/COLLECT" IMG001.PNG id-good >"$D/add1.log" 2>&1
rm -f "$D/COLLECT/IMG000.PNG"
printf 'mode=collection\ncollection=COLLECT\nkeep=5\n' >"$D/wall.ini"
make_sentinel "$D"
run_app "$D"; RC=$?
if [ "$RC" -eq 0 ] && check_bmp "$D/wall.bmp" 1024 768 \
    && grep -q "cannot read image" "$D/run.log" \
    && [ "$(show_next "$D/COLLECT")" = "next=2" ]; then
    pass_case "missing slot: skipped in-run, next valid slot sets BMP, next=2"
else
    fail_case "missing slot (rc=$RC; next=$(show_next "$D/COLLECT"))"
    sed 's/^/       /' "$D/run.log" | head -20
fi

# --- Unsupported WebP collection slot --------------------------------------
echo "== unsupported WebP slot =="
D="$OUT/case/webp"
mkdir -p "$D/COLLECT"
printf 'RIFF\000\000\000\000WEBP' >"$D/COLLECT/IMG000.WEB"
"$CT" addslot "$D/COLLECT" IMG000.WEB id-webp >"$D/add.log" 2>&1
printf 'mode=collection\ncollection=COLLECT\nkeep=5\n' >"$D/wall.ini"
make_sentinel "$D"
run_app "$D"; RC=$?
if [ "$RC" -eq 0 ] && unchanged "$D" && grep -q "unsupported format" "$D/run.log"; then
    pass_case "WebP slot: skipped, last wallpaper kept, generic reason logged"
else
    fail_case "WebP slot (rc=$RC; see $D/run.log)"
    sed 's/^/       /' "$D/run.log" | head -20
fi

# --- --folder success and config folder mode -------------------------------
echo "== --folder scan =="
D="$OUT/case/folder-cli"
mkdir -p "$D/PICS"
cp "$FIX" "$D/PICS/wall.png"
make_sentinel "$D"
run_app "$D" --folder PICS; RC=$?
if [ "$RC" -eq 0 ] && check_bmp "$D/wall.bmp" 1024 768 && grep -Fxq "$SET_MSG" "$D/run.log"; then
    pass_case "--folder PICS: scans supported image and sets wallpaper"
else
    fail_case "--folder success (rc=$RC; see $D/run.log)"
    sed 's/^/       /' "$D/run.log" | head -20
fi

D="$OUT/case/folder-config"
mkdir -p "$D/PICS"
cp "$FIX" "$D/PICS/wall.png"
printf 'mode=folder\nfolder=PICS\nkeep=5\n' >"$D/wall.ini"
make_sentinel "$D"
run_app "$D"; RC=$?
if [ "$RC" -eq 0 ] && check_bmp "$D/wall.bmp" 1024 768 && grep -Fxq "$SET_MSG" "$D/run.log"; then
    pass_case "wall.ini mode=folder selects folder mode"
else
    fail_case "config folder mode (rc=$RC; see $D/run.log)"
    sed 's/^/       /' "$D/run.log" | head -20
fi

# --- --folder with only WebP keeps last wallpaper --------------------------
echo "== --folder unsupported =="
D="$OUT/case/folder-webp"
mkdir -p "$D/PICS"
printf 'RIFF\000\000\000\000WEBP' >"$D/PICS/bad.webp"
make_sentinel "$D"
run_app "$D" --folder PICS; RC=$?
if [ "$RC" -eq 0 ] && unchanged "$D" && grep -q "unsupported format" "$D/run.log"; then
    pass_case "--folder WebP: skipped, last wallpaper kept, generic reason logged"
else
    fail_case "--folder WebP (rc=$RC; see $D/run.log)"
    sed 's/^/       /' "$D/run.log" | head -20
fi

# --- mode=fetch parses but logs unsupported --------------------------------
echo "== mode=fetch =="
D="$OUT/case/fetch"
mkdir -p "$D"
printf 'mode=fetch\nkeep=5\nmanifest_url=http://example/\n' >"$D/wall.ini"
make_sentinel "$D"
run_app "$D"; RC=$?
if [ "$RC" -eq 0 ] && unchanged "$D" && grep -q "fetch unsupported" "$D/run.log"; then
    pass_case "mode=fetch: parsed, logs unsupported, last wallpaper kept"
else
    fail_case "mode=fetch (rc=$RC; see $D/run.log)"
    sed 's/^/       /' "$D/run.log" | head -20
fi

# --- keep=50 accepted ------------------------------------------------------
echo "== keep=50 =="
D="$OUT/case/keep50"
mkdir -p "$D/COLLECT"
cp "$FIX" "$D/COLLECT/IMG000.PNG"
"$CT" addslot "$D/COLLECT" IMG000.PNG id-0 >"$D/add.log" 2>&1
printf 'mode=collection\ncollection=COLLECT\nkeep=50\n' >"$D/wall.ini"
run_app "$D"; RC=$?
if [ "$RC" -eq 0 ] && check_bmp "$D/wall.bmp" 1024 768; then
    pass_case "keep=50 accepted (max clamp)"
else
    fail_case "keep=50 (rc=$RC; see $D/run.log)"
    sed 's/^/       /' "$D/run.log" | head -20
fi

# --- Collection slot uses the scaled decode path ---------------------------
echo "== collection scaled decode =="
D="$OUT/case/scale"
mkdir -p "$D/COLLECT"
cp "$FIXDIR/img_big.jpg" "$D/COLLECT/IMG000.JPG"
"$CT" addslot "$D/COLLECT" IMG000.JPG id-scale >"$D/add.log" 2>&1
printf 'mode=collection\ncollection=COLLECT\nkeep=5\n' >"$D/wall.ini"
run_app "$D"; RC=$?
if [ "$RC" -eq 0 ] && check_bmp "$D/wall.bmp" 1024 768 \
    && grep -Fxq "z98wall: scale=1/2" "$D/run.log" \
    && grep -Fxq "$SET_MSG" "$D/run.log"; then
    pass_case "collection 3000x2000 JPEG @1024x768 -> scale=1/2, BMP set"
else
    fail_case "collection scaled decode (rc=$RC; see $D/run.log)"
    sed 's/^/       /' "$D/run.log" | head -20
fi

# --- Task 13 regression ----------------------------------------------------
echo "== Task 13 regression =="
if OUT="$OUT/task13" ZIG="$ZIG" sh "$SCRIPT_DIR/tier_wall.sh" \
    >"$OUT/task13.log" 2>&1 && grep -q "TIER_WALL PASS" "$OUT/task13.log"; then
    pass_case "tier_wall.sh still PASS"
else
    fail_case "tier_wall.sh regression (see $OUT/task13.log)"
    tail -30 "$OUT/task13.log" | sed 's/^/       /'
fi

finish
