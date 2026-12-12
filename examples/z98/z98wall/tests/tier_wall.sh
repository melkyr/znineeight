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
#     through one cleanup helper, and the linked PE .bss is below 2 MiB;
#   - scaled decode at the screen target across 640x480..1600x1200: a
#     3000x2000 JPEG picks 1/2, a 4000x3000 JPEG picks 1/4 and compose-upscales,
#     a 4000x2000 JPEG @1600x1200 skips 1/2 (compose scratch 9.6 MB) and picks
#     1/4, a 12000x12000 JPEG is `image too large` (not out of memory), a
#     1000x800 PNG row-downscales (or full-decodes when the screen does not
#     clip it), and a 1601x1250 (>2M) PNG streams down; each case asserts the
#     exact screen-sized BMP plus the logged `z98wall: scale=...` /
#     `z98wall: png-downscale=WxH` path.
#
# The committed 8x8 tests/fixtures/wall.png is the app's own input; the scaled
# cases use committed JPEG/PNG fixtures copied from z98view. Wine pixels are
# evidence only; the operator gate on real Win98 remains authoritative.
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
for tool in i686-w64-mingw32-gcc i686-w64-mingw32-size file timeout wine wineserver xvfb-run od wc grep awk; do
    if ! command -v "$tool" >/dev/null 2>&1; then
        echo "FAIL: required host tool not found: $tool"
        exit 1
    fi
done

rm -rf "$OUT"
mkdir -p "$OUT/compose" "$OUT/case"
cd "$ROOT" || exit 1

for f in wall.png img_big.jpg img_4x3.jpg img_2x1.jpg img_12000.jpg \
    img_big.png img_huge.png; do
    if [ ! -f "$FIXDIR/$f" ]; then
        echo "FAIL: missing committed fixture: $FIXDIR/$f"
        finish
    fi
done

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
# EXTRA_CFLAGS=-O2 is the documented shipping optimization for emitted C; the
# PNG row-downscale inner loop is impractical under Wine when compiled -O0.
ROOT="$ROOT" DUMP_TARGET=-osw \
    EXTRA_CFLAGS="-O2" \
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

expect_line() {
    LOG=$1
    WANT=$2
    if grep -Fxq "$WANT" "$LOG"; then
        return 0
    fi
    echo "       missing expected line: $WANT"
    return 1
}

# run_screen <dir> <WxH> <args...>: run the app under an isolated Xvfb screen.
run_screen() {
    RUNDIR=$1
    SCREEN=$2
    shift 2
    mkdir -p "$RUNDIR"
    # A persistent wineserver keeps the first X display's screen metrics; drop
    # it so GetSystemMetrics sees this case's Xvfb screen.
    wineserver -k >/dev/null 2>&1 || true
    ( cd "$RUNDIR" && xvfb-run -a -s "-screen 0 ${SCREEN}x24" \
        timeout 120 wine "$EXE" "$@" ) >"$RUNDIR/run.log" 2>&1
    return $?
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

# --- Scaled decode selection -----------------------------------------------
# Screen target comes from GetSystemMetrics, so each case runs under an Xvfb
# screen of that exact size. The composed BMP is always the screen rectangle.
echo "== scaled decode: 3000x2000 JPEG -> scale=1/2 =="
for wa in 640x480 800x600 1024x768 1280x1024 1600x1200; do
    ww=${wa%x*}
    wh=${wa#*x}
    D="$OUT/cases/scale_jpeg_half_$wa"
    mkdir -p "$D"
    cp "$FIXDIR/img_big.jpg" "$D/input.jpg"
    run_screen "$D" "$wa" --once input.jpg
    RC=$?
    if [ "$RC" -eq 0 ] && check_bmp "$D/wall.bmp" "$ww" "$wh" \
        && expect_line "$D/run.log" "z98wall: scale=1/2" \
        && grep -Fxq "$SET_MSG" "$D/run.log"; then
        pass_case "3000x2000 JPEG @$wa -> scale=1/2, ${ww}x${wh} BMP"
    else
        fail_case "3000x2000 JPEG @$wa scale 1/2 (rc=$RC)"
        sed 's/^/       /' "$D/run.log" | head -20
    fi
done

echo "== scaled decode: 4000x3000 JPEG -> scale=1/4 =="
for wa in 640x480 800x600 1024x768 1280x1024 1600x1200; do
    ww=${wa%x*}
    wh=${wa#*x}
    D="$OUT/cases/scale_jpeg_quarter_$wa"
    mkdir -p "$D"
    cp "$FIXDIR/img_4x3.jpg" "$D/input.jpg"
    run_screen "$D" "$wa" --once input.jpg
    RC=$?
    if [ "$RC" -eq 0 ] && check_bmp "$D/wall.bmp" "$ww" "$wh" \
        && expect_line "$D/run.log" "z98wall: scale=1/4" \
        && grep -Fxq "$SET_MSG" "$D/run.log"; then
        pass_case "4000x3000 JPEG @$wa -> scale=1/4, ${ww}x${wh} BMP"
    else
        fail_case "4000x3000 JPEG @$wa scale 1/4 (rc=$RC)"
        sed 's/^/       /' "$D/run.log" | head -20
    fi
done

echo "== scaled decode: 1000x800 PNG row-downscale =="
for wa in 640x480 800x600 1024x768 1280x1024 1600x1200; do
    ww=${wa%x*}
    wh=${wa#*x}
    case "$wa" in
        640x480) png_exp="z98wall: png-downscale=640x480" ;;
        800x600) png_exp="z98wall: png-downscale=800x600" ;;
        1024x768) png_exp="z98wall: png-downscale=1000x768" ;;
        *) png_exp="z98wall: scale=full" ;;
    esac
    D="$OUT/cases/scale_png_$wa"
    mkdir -p "$D"
    cp "$FIXDIR/img_big.png" "$D/input.png"
    run_screen "$D" "$wa" --once input.png
    RC=$?
    if [ "$RC" -eq 0 ] && check_bmp "$D/wall.bmp" "$ww" "$wh" \
        && expect_line "$D/run.log" "$png_exp" \
        && grep -Fxq "$SET_MSG" "$D/run.log"; then
        pass_case "1000x800 PNG @$wa -> $png_exp, ${ww}x${wh} BMP"
    else
        fail_case "1000x800 PNG @$wa row downscale (rc=$RC)"
        sed 's/^/       /' "$D/run.log" | head -20
    fi
done

# 4000x2000 @1600x1200: 1/2 = 2000x1000 fits max_px but its FILL compose
# intermediate is 2400x1000*4 = 9,600,000 B > the 8 MB fit scratch, so the
# selection takes 1/4 (intermediate 4.8 MB).
echo "== scaled decode: compose scratch accounting =="
D="$OUT/cases/scale_jpeg_2x1"
mkdir -p "$D"
cp "$FIXDIR/img_2x1.jpg" "$D/input.jpg"
run_screen "$D" 1600x1200 --once input.jpg
RC=$?
if [ "$RC" -eq 0 ] && check_bmp "$D/wall.bmp" 1600 1200 \
    && expect_line "$D/run.log" "z98wall: scale=1/4" \
    && grep -Fxq "$SET_MSG" "$D/run.log"; then
    pass_case "4000x2000 JPEG @1600x1200 -> scale=1/4 (1/2 scratch 9.6 MB)"
else
    fail_case "4000x2000 JPEG @1600x1200 compose-scratch selection (rc=$RC)"
    sed 's/^/       /' "$D/run.log" | head -20
fi

# 12000x12000 at 1/8 is 1500x1500 = 2,250,000 > 2,000,000, so no scale can
# decode: too large, never out of memory. The app keeps the last wallpaper and
# exits 0 without writing wall.bmp.
echo "== scaled decode: max-pixel exhaustion =="
D="$OUT/cases/scale_jpeg_12000"
mkdir -p "$D"
cp "$FIXDIR/img_12000.jpg" "$D/input.jpg"
rm -f "$D/wall.bmp"
run_screen "$D" 1024x768 --once input.jpg
RC=$?
if [ "$RC" -eq 0 ] && expect_line "$D/run.log" "z98wall: image too large; keeping last wallpaper" \
    && ! grep -Fq "out of memory" "$D/run.log" \
    && [ ! -f "$D/wall.bmp" ]; then
    pass_case "12000x12000 JPEG (1/8 = 2.25M) -> image too large, no BMP"
else
    fail_case "12000x12000 JPEG max-pixel exhaustion (rc=$RC)"
    sed 's/^/       /' "$D/run.log" | head -20
fi

# 1601x1250 = 2,001,250 px > the 2M app cap, so the PNG must row-downscale;
# a full decode would be rejected.
echo "== scaled decode: >2M PNG row-downscale =="
D="$OUT/cases/scale_png_huge"
mkdir -p "$D"
cp "$FIXDIR/img_huge.png" "$D/input.png"
run_screen "$D" 1600x1200 --once input.png
RC=$?
if [ "$RC" -eq 0 ] && check_bmp "$D/wall.bmp" 1600 1200 \
    && expect_line "$D/run.log" "z98wall: png-downscale=1600x1200" \
    && grep -Fxq "$SET_MSG" "$D/run.log"; then
    pass_case "1601x1250 PNG (2,001,250 px > 2M) -> png-downscale=1600x1200"
else
    fail_case ">2M PNG row downscale (rc=$RC)"
    sed 's/^/       /' "$D/run.log" | head -20
fi

finish
