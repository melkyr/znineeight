#!/bin/sh
# tier_wall.sh -- focused gate for examples/z98/z98wall (P5-M3 Task 13).
#
# Checks:
#   - native tests/compose_test.zig: 640x480, 800x600, 1024x768, 1280x1024,
#     1600x1200 exact screen-sized BMP headers, top-right calendar
#     bounds/title/header/day cells/today disc/credit, and the 1600x1200
#     decoded + screen + one-fit-intermediate <=24,000,000 B stage budget;
#   - no-CRT cross-build of $OUT/z98wall.exe with the Win9x GUI libraries;
#   - `z98wall.exe --once wall.png` and no-arg `--once` (worker tick) under an
#     isolated Wine prefix + Xvfb 1024x768 write a 1024x768 24-bit bottom-up
#     wall.bmp and reach the std_shell.setWallpaper SPI/registry path
#     (TileWallpaper/WallpaperStyle);
#   - source/objdump assertions: no >4 KB stack local remains, gpaDeinit runs
#     through one cleanup helper, and the linked PE .bss is below 2 MiB.
#
# The committed 8x8 tests/fixtures/wall.png is the app's own input. Wine pixels
# are evidence only; the operator gate on real Win98 remains authoritative.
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
COMPOSE="examples/z98/z98wall/tests/compose_test.zig"
EXE="$OUT/z98wall.exe"
FIX="$APP_DIR/tests/fixtures/wall.png"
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
    echo "== tier_wall summary: $PASSES passed, $FAILS failed =="
    if [ "$FAILS" -ne 0 ]; then
        echo "TIER_WALL FAIL"
        exit 1
    fi
    echo "TIER_WALL PASS"
    exit 0
}

if [ ! -x "$ZIG" ]; then
    echo "FAIL: compiler not found: $ZIG"
    echo "      build it from seed v166: /tmp/p5m3_std/zig1_5_clean"
    exit 1
fi
for tool in i686-w64-mingw32-gcc i686-w64-mingw32-size file timeout wine xvfb-run od wc grep awk; do
    if ! command -v "$tool" >/dev/null 2>&1; then
        echo "FAIL: required host tool not found: $tool"
        exit 1
    fi
done

rm -rf "$OUT"
mkdir -p "$OUT/compose" "$OUT/case"
cd "$ROOT" || exit 1

if [ ! -f "$FIX" ]; then
    echo "FAIL: missing committed fixture: $FIX"
    finish
fi

# --- Native compose test ----------------------------------------------------
echo "== native compose test =="
if ! "$ZIG" -ffast -o "$OUT/compose" "$COMPOSE" >"$OUT/compose.zig.log" 2>&1; then
    fail_case "compose_test zig compile (see $OUT/compose.zig.log)"
    tail -40 "$OUT/compose.zig.log" | sed 's/^/       /'
    finish
fi
if ! sh "$OUT/compose/build_target.sh" linux "$OUT/compose/compose_test" \
    >"$OUT/compose.link.log" 2>&1; then
    fail_case "compose_test native link (see $OUT/compose.link.log)"
    tail -40 "$OUT/compose.link.log" | sed 's/^/       /'
    finish
fi
if "$OUT/compose/compose_test" "$OUT/compose/wall.bmp" >"$OUT/compose.out" 2>&1 \
    && grep -Fxq "compose_test ok" "$OUT/compose.out"; then
    pass_case "compose_test: 5 resolutions, BMP geometry, calendar bounds/cells, credit, 24 MB budget"
else
    fail_case "compose_test assertions (see $OUT/compose.out)"
    sed 's/^/       /' "$OUT/compose.out" | head -60
fi

# --- No-CRT Win9x build -----------------------------------------------------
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

# --- Worker/memory source and BSS assertions -------------------------------
echo "== worker/memory assertions =="
MAIN_SRC="examples/z98/z98wall/main.zig"
WALL_SRC="examples/z98/z98wall/wall.zig"
CACHE_SRC="examples/z98/z98wall/cache.zig"

if ! grep -q '\[65536\]u8' "$MAIN_SRC" \
    && ! grep -q 'abs_buf: \[PATH_OUT_BYTES\]' "$MAIN_SRC" \
    && ! grep -q 'row_buf: \[wall.MAX_ROW_BYTES\]' "$MAIN_SRC" \
    && ! grep -q 'var m: cache.Manifest' "$MAIN_SRC"; then
    pass_case "main.zig: 64KiB/4200B/4800B/Manifest locals gone (GPA/arena)"
else
    fail_case "main.zig still declares 64KiB/4200B/4800B/Manifest stack locals"
fi

if ! grep -q '\[MAX_CELL_BYTES\]u8' "$WALL_SRC"; then
    pass_case "wall.zig: 5760B cell snapshot is no longer a stack local"
else
    fail_case "wall.zig still declares a 5760B MAX_CELL_BYTES stack buffer"
fi

if ! grep -q '\[MAX_MANIFEST_BYTES' "$CACHE_SRC"; then
    pass_case "cache.zig: 20KiB+ manifest locals gone (GPA-backed)"
else
    fail_case "cache.zig still declares 20KiB+ manifest stack buffers"
fi

if grep -q 'gpaDeinit' "$MAIN_SRC" \
    && [ "$(grep -c 'os.exit(' "$MAIN_SRC")" -eq 1 ]; then
    pass_case "main.zig: gpaDeinit reached via single cleanup/os.exit helper"
else
    fail_case "main.zig: gpaDeinit not reached or direct os.exit call remains"
fi

BSS_DEC="$(i686-w64-mingw32-size "$EXE" 2>/dev/null | awk 'NR==2 {print $3}')"
if [ -n "$BSS_DEC" ] && [ "$BSS_DEC" -lt 2097152 ]; then
    pass_case "PE .bss $BSS_DEC B < 2 MiB (no multi-MB image BSS)"
else
    fail_case "PE .bss is missing or multi-MB (${BSS_DEC:-<none>} B)"
fi

# --- BMP header helpers -----------------------------------------------------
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
    BF_SIZE=$(read_u32 "$BF" 2)
    OFF_BITS=$(read_u32 "$BF" 10)
    BI_SIZE=$(read_u32 "$BF" 14)
    WIDTH=$(read_u32 "$BF" 18)
    HEIGHT=$(read_u32 "$BF" 22)
    PLANES=$(read_u16 "$BF" 26)
    BPP=$(read_u16 "$BF" 28)
    COMPRESSION=$(read_u32 "$BF" 30)
    IMAGE_SIZE=$(read_u32 "$BF" 34)
    FILE_SIZE=$(wc -c <"$BF" | tr -d ' ')
    STRIDE=$(((WIDTH * 24 + 31) / 32 * 4))

    if [ "$WIDTH" != "$WANT_W" ] || [ "$HEIGHT" != "$WANT_H" ]; then
        echo "       bad geometry in $BF (${WIDTH}x${HEIGHT}, want ${WANT_W}x${WANT_H})"
        return 1
    fi
    if [ "$OFF_BITS" != "54" ] || [ "$BI_SIZE" != "40" ]; then
        echo "       bad header offsets in $BF (off=$OFF_BITS info=$BI_SIZE)"
        return 1
    fi
    if [ "$PLANES" != "1" ] || [ "$BPP" != "24" ] || [ "$COMPRESSION" != "0" ]; then
        echo "       bad pixel format in $BF (planes=$PLANES bpp=$BPP compression=$COMPRESSION)"
        return 1
    fi
    if [ "$STRIDE" != "$(((WANT_W * 24 + 31) / 32 * 4))" ] \
        || [ "$IMAGE_SIZE" != "$((STRIDE * WANT_H))" ] \
        || [ "$BF_SIZE" != "$((54 + IMAGE_SIZE))" ] \
        || [ "$FILE_SIZE" != "$BF_SIZE" ]; then
        echo "       bad size fields in $BF (bfSize=$BF_SIZE bytes=$FILE_SIZE image=$IMAGE_SIZE)"
        return 1
    fi
    return 0
}

# --- Wine/Xvfb 1024x768 setup ----------------------------------------------
echo "== Wine/Xvfb 1024x768 setup =="
if xvfb-run -a -s "-screen 0 1024x768x24" wineboot -i >"$OUT/wineboot.log" 2>&1; then
    pass_case "Wine prefix initialized under Xvfb 1024x768"
else
    fail_case "wineboot failed (see $OUT/wineboot.log)"
    finish
fi

# --- --once image -> screen-sized BMP + SPI/registry path -------------------
echo "== --once wallpaper =="
D="$OUT/case"
cp "$FIX" "$D/wall.png"
rm -f "$D/wall.bmp"
(
    cd "$D" && xvfb-run -a -s "-screen 0 1024x768x24" \
        timeout 120 wine "$EXE" --once wall.png
) >"$D/run.log" 2>&1
RC=$?
if [ "$RC" -eq 0 ] && grep -Fxq "$SET_MSG" "$D/run.log" \
    && check_bmp "$D/wall.bmp" 1024 768; then
    pass_case "--once: 1024x768 24-bit wall.bmp, wallpaper set exit 0"
else
    fail_case "--once wallpaper (rc=$RC; see $D/run.log)"
    sed 's/^/       /' "$D/run.log" | head -20
fi

# --- no-arg --once: one configured worker tick -----------------------------
echo "== --once configured tick =="
T="$OUT/case/once-tick"
mkdir -p "$T/PICS"
cp "$FIX" "$T/PICS/wall.png"
printf 'mode=folder\nfolder=PICS\nkeep=5\n' >"$T/wall.ini"
rm -f "$T/wall.bmp"
(
    cd "$T" && xvfb-run -a -s "-screen 0 1024x768x24" \
        timeout 120 wine "$EXE" --once
) >"$T/run.log" 2>&1
RC=$?
if [ "$RC" -eq 0 ] && grep -Fxq "$SET_MSG" "$T/run.log" \
    && check_bmp "$T/wall.bmp" 1024 768; then
    pass_case "--once (no image): one configured tick sets BMP and exits 0"
else
    fail_case "--once configured tick (rc=$RC; see $T/run.log)"
    sed 's/^/       /' "$T/run.log" | head -20
fi

REGLOG="$D/registry.log"
xvfb-run -a -s "-screen 0 1024x768x24" \
    wine reg query "HKCU\\Control Panel\\Desktop" >"$REGLOG" 2>&1
if grep -q 'TileWallpaper.*REG_SZ.*0' "$REGLOG" \
    && grep -q 'WallpaperStyle.*REG_SZ.*0' "$REGLOG"; then
    pass_case "registry: TileWallpaper=0 WallpaperStyle=0 (std_shell.setWallpaper)"
else
    fail_case "registry wallpaper style not applied (see $REGLOG)"
    sed 's/^/       /' "$REGLOG" | head -20
fi

finish
