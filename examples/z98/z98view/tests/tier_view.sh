#!/bin/sh
# tier_view.sh -- focused gate for examples/z98/z98view (P5-M3 Task 12).
#
# Windows-only app gate:
#   - no-CRT cross-build of $OUT/z98view.exe with the Win9x GUI libraries;
#   - isolated Wine prefix + Xvfb 1024x768 screen;
#   - six committed tiny fixtures (PNG/JPEG/BMP/GIF/TGA/PNM) copied into a
#     scratch case dir, decoded, saved as 24-bit BMP, and checked for the exact
#     header/dimensions plus the sniff-time `Opening <FORMAT> image...` line;
#   - documented --esc-test hook: open/fit/present then one synthetic Esc exits
#     cleanly;
#   - WebP/AVIF/HEIC/JXL magic -> exact unsupported guidance;
#   - a committed interlaced (Adam7) PNG -> exact unsupported-image-feature
#     guidance, with the same exit behavior;
#   - truncated/unknown magic -> exact unreadable message;
#   - 2,000,001-pixel BMP and >10,000,000 B source -> exact `image too large`
#     (the source cap is checked before the file is allocated or read);
#   - native tests/budget_test.zig: 1600x1200 fit uses <=8,000,000 B scratch and
#     <=24,000,000 B total live image-pipeline bytes.
#
# Codec fixtures own pixel identity (the stdlib KATs); this tier only checks
# BMP geometry/header and app dispatch. Wine pixels are evidence only; real
# Win98 remains the operator gate.
#
# Env: ZIG  seed-built zig1_5_clean (default /tmp/p5m3_std/zig1_5_clean)
#      OUT  scratch dir (default /tmp/p5m3_view)

set -u

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
ROOT="$(cd "$APP_DIR/../../.." && pwd)"
ZIG="${ZIG:-/tmp/p5m3_std/zig1_5_clean}"
OUT="${OUT:-/tmp/p5m3_view}"
ENTRY="examples/z98/z98view/main.zig"
EXE="$OUT/z98view.exe"
FIX="$APP_DIR/tests/fixtures"
CROSS="$ROOT/scripts/win32_cross/cross_nocrt.sh"
WINEPREFIX="${WINEPREFIX:-$OUT/wineprefix}"
export WINEPREFIX
export WINEARCH=win32
export WINEDEBUG="${WINEDEBUG:--all}"

UNSUPPORTED_MSG="unsupported format; convert to PNG/JPEG/GIF/BMP/TGA/PNM"
UNSUPPORTED_FEATURE_MSG="unsupported image feature; convert to a basic non-interlaced PNG, JPEG, or BMP"
UNREADABLE_MSG="unreadable image"
TOO_LARGE_MSG="image too large"
ESC_MSG="z98view: esc-test ok"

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
    echo "== tier_view summary: $PASSES passed, $FAILS failed =="
    if [ "$FAILS" -ne 0 ]; then
        echo "TIER_VIEW FAIL"
        exit 1
    fi
    echo "TIER_VIEW PASS"
    exit 0
}

if [ ! -x "$ZIG" ]; then
    echo "FAIL: compiler not found: $ZIG"
    echo "      build it from seed v165: /tmp/p5m3_std/zig1_5_clean"
    exit 1
fi
for tool in i686-w64-mingw32-gcc file timeout wine xvfb-run od wc grep printf dd; do
    if ! command -v "$tool" >/dev/null 2>&1; then
        echo "FAIL: required host tool not found: $tool"
        exit 1
    fi
done

rm -rf "$OUT"
mkdir -p "$OUT/cases"
cd "$ROOT" || exit 1

for f in img.png img.jpg img.bmp img.gif img.tga img.pnm img_interlaced.png; do
    if [ ! -f "$FIX/$f" ]; then
        echo "FAIL: missing committed fixture: $f"
        finish
    fi
done

# --- Build the no-CRT Win9x executable -------------------------------------
echo "== no-CRT cross-build =="
BUILD_LOG="$OUT/build.log"
ROOT="$ROOT" DUMP_TARGET=-osw \
    EXTRA_LIBS="-luser32 -lgdi32 -lshell32 -ladvapi32" \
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

# check_bmp <file> <expected-width> <expected-height>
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

# --- Wine/Xvfb 1024x768 setup ---------------------------------------------
echo "== Wine/Xvfb 1024x768 setup =="
if xvfb-run -a -s "-screen 0 1024x768x24" wineboot -i >"$OUT/wineboot.log" 2>&1; then
    pass_case "Wine prefix initialized under Xvfb 1024x768"
else
    fail_case "wineboot failed (see $OUT/wineboot.log)"
    finish
fi

run_app() {
    RUNDIR=$1
    shift
    mkdir -p "$RUNDIR"
    ( cd "$RUNDIR" && xvfb-run -a -s "-screen 0 1024x768x24" \
        timeout 120 wine "$EXE" "$@" ) >"$RUNDIR/run.log" 2>&1
    return $?
}

# --- 1. Decode + save + synthetic Esc for all six formats ------------------
echo "== decode/save/Esc per format =="
for spec in png:img.png jpg:img.jpg bmp:img.bmp gif:img.gif tga:img.tga pnm:img.pnm; do
    kind=${spec%%:*}
    file=${spec#*:}
    case "$kind" in
        png) OPEN_MSG="Opening PNG image..." ;;
        jpg) OPEN_MSG="Opening JPEG image..." ;;
        bmp) OPEN_MSG="Opening BMP image..." ;;
        gif) OPEN_MSG="Opening GIF image..." ;;
        tga) OPEN_MSG="Opening TGA image..." ;;
        pnm) OPEN_MSG="Opening PNM image..." ;;
    esac
    D="$OUT/cases/$kind"
    mkdir -p "$D"
    cp "$FIX/$file" "$D/input.$kind"
    run_app "$D" "input.$kind" --save "out.bmp" --esc-test
    RC=$?
    if [ "$RC" -eq 0 ] && check_bmp "$D/out.bmp" 8 8 \
        && expect_line "$D/run.log" "$OPEN_MSG" \
        && expect_line "$D/run.log" "$ESC_MSG"; then
        pass_case "$kind: decode -> 8x8 24-bit BMP, --esc-test exit 0"
    else
        fail_case "$kind: decode/save/Esc (rc=$RC)"
        sed 's/^/       /' "$D/run.log" | head -20
    fi
done

# --- 2. --fit path ---------------------------------------------------------
echo "== --fit =="
D="$OUT/cases/fit"
mkdir -p "$D"
cp "$FIX/img.jpg" "$D/input.jpg"
run_app "$D" "input.jpg" --fit --save "fit.bmp" --esc-test
RC=$?
if [ "$RC" -eq 0 ] && check_bmp "$D/fit.bmp" 8 8 \
    && expect_line "$D/run.log" "Opening JPEG image..." \
    && expect_line "$D/run.log" "$ESC_MSG"; then
    pass_case "--fit: decode -> 8x8 24-bit BMP, --esc-test exit 0"
else
    fail_case "--fit decode/save/Esc (rc=$RC)"
    sed 's/^/       /' "$D/run.log" | head -20
fi

# --- 3. WebP/AVIF/HEIC/JXL exact unsupported guidance ----------------------
echo "== unsupported magic =="
D="$OUT/cases/unsupported"
mkdir -p "$D"
printf 'RIFF\000\000\000\000WEBP' >"$D/x.webp"
printf '\000\000\000\014ftypavif' >"$D/x.avif"
printf '\000\000\000\014ftypheic' >"$D/x.heic"
printf '\000\000\000\014JXL ' >"$D/x.jxl"
for f in x.webp x.avif x.heic x.jxl; do
    run_app "$D" "$f" --esc-test
    RC=$?
    if [ "$RC" -ne 0 ] && expect_line "$D/run.log" "$UNSUPPORTED_MSG"; then
        pass_case "$f -> rc$RC, exact unsupported message"
    else
        fail_case "$f unsupported dispatch (rc=$RC)"
        sed 's/^/       /' "$D/run.log" | head -20
    fi
    rm -f "$D/run.log"
done

# --- 4. Interlaced (Adam7) PNG -> unsupported image feature ----------------
echo "== unsupported image feature =="
D="$OUT/cases/interlaced"
mkdir -p "$D"
cp "$FIX/img_interlaced.png" "$D/input.png"
run_app "$D" "input.png" --esc-test
RC=$?
if [ "$RC" -ne 0 ] \
    && expect_line "$D/run.log" "Opening PNG image..." \
    && expect_line "$D/run.log" "$UNSUPPORTED_FEATURE_MSG"; then
    pass_case "interlaced PNG -> rc$RC, exact unsupported image feature message"
else
    fail_case "interlaced PNG unsupported-feature dispatch (rc=$RC)"
    sed 's/^/       /' "$D/run.log" | head -20
fi

# --- 5. Truncated/unknown magic -> unreadable image -----------------------
echo "== unreadable magic =="
D="$OUT/cases/unreadable"
mkdir -p "$D"
printf '\211PNG\r\n\032\n' >"$D/truncated.png"
printf '\377\330\377' >"$D/truncated.jpg"
printf 'not an image\n' >"$D/unknown.bin"
for f in truncated.png truncated.jpg unknown.bin; do
    case "$f" in
        truncated.png) OPEN_MSG="Opening PNG image..." ;;
        truncated.jpg) OPEN_MSG="Opening JPEG image..." ;;
        *) OPEN_MSG="Opening image..." ;;
    esac
    run_app "$D" "$f" --esc-test
    RC=$?
    if [ "$RC" -ne 0 ] && expect_line "$D/run.log" "$OPEN_MSG" \
        && expect_line "$D/run.log" "$UNREADABLE_MSG"; then
        pass_case "$f -> rc$RC, exact unreadable message"
    else
        fail_case "$f unreadable dispatch (rc=$RC)"
        sed 's/^/       /' "$D/run.log" | head -20
    fi
    rm -f "$D/run.log"
done

# --- 6. 2,000,001-pixel BMP -> image too large -----------------------------
# The reader's pixel-count check fires before it validates the pixel array, so
# a valid 54-byte BI_RGB header with width*height = 2,000,001 is enough.
echo "== too-large pixels =="
D="$OUT/cases/too_large"
mkdir -p "$D"
printf '\102\115\066\000\000\000\000\000\000\000\066\000\000\000\050\000\000\000\201\204\036\000\001\000\000\000\001\000\030\000' >"$D/too_large.bmp"
dd if=/dev/zero bs=1 count=24 >>"$D/too_large.bmp" 2>/dev/null
PIX_W=$(read_u32 "$D/too_large.bmp" 18)
PIX_H=$(read_u32 "$D/too_large.bmp" 22)
run_app "$D" "too_large.bmp" --esc-test
RC=$?
if [ "$RC" -ne 0 ] && [ "$((PIX_W * PIX_H))" = "2000001" ] \
    && expect_line "$D/run.log" "$TOO_LARGE_MSG"; then
    pass_case "2,000,001-pixel BMP -> rc$RC, exact image too large message"
else
    fail_case "2,000,001-pixel BMP TooLarge dispatch (rc=$RC, ${PIX_W}x${PIX_H})"
    sed 's/^/       /' "$D/run.log" | head -20
fi

# --- 7. >10,000,000 B source -> image too large ----------------------------
# 10,000,001+ bytes; the app must reject by size before reading the payload.
echo "== too-large source =="
D="$OUT/cases/source_cap"
mkdir -p "$D"
dd if=/dev/zero of="$D/big.bin" bs=1000001 count=10 2>/dev/null
BIG_SIZE=$(wc -c <"$D/big.bin" | tr -d ' ')
run_app "$D" "big.bin" --esc-test
RC=$?
if [ "$RC" -ne 0 ] && [ "$BIG_SIZE" -gt 10000000 ] \
    && expect_line "$D/run.log" "$TOO_LARGE_MSG"; then
    pass_case ">10,000,000 B source ($BIG_SIZE B) -> rc$RC, exact image too large message"
else
    fail_case ">10,000,000 B source cap (rc=$RC, bytes=$BIG_SIZE)"
    sed 's/^/       /' "$D/run.log" | head -20
fi

# --- 8. Native fit budget: scratch <=8 MB, live <=24 MB --------------------
echo "== fit budget (native) =="
BUDGET="examples/z98/z98view/tests/budget_test.zig"
mkdir -p "$OUT/bin"
if ! "$ZIG" -ffast -o "$OUT/bin" "$BUDGET" >"$OUT/budget.zig.log" 2>&1; then
    fail_case "budget_test zig compile (see $OUT/budget.zig.log)"
    tail -40 "$OUT/budget.zig.log" | sed 's/^/       /'
elif ! sh "$OUT/bin/build_target.sh" linux "$OUT/bin/budget_test" >"$OUT/budget.link.log" 2>&1; then
    fail_case "budget_test native link (see $OUT/budget.link.log)"
    tail -40 "$OUT/budget.link.log" | sed 's/^/       /'
elif "$OUT/bin/budget_test" >"$OUT/budget.out" 2>&1 \
    && grep -Fxq "budget_test ok" "$OUT/budget.out"; then
    pass_case "budget_test: 1600x1200 fit scratch <=8,000,000 B, live <=24,000,000 B"
else
    fail_case "budget_test assertions (see $OUT/budget.out)"
    sed 's/^/       /' "$OUT/budget.out" | head -40
fi

finish
