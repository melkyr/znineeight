#!/bin/sh
# tier_view.sh -- focused gate for examples/z98/z98view (P5-M3 Task 12).
#
# Windows-only app gate:
#   - no-CRT cross-build of $OUT/z98view.exe with the Win9x GUI libraries;
#   - isolated Wine prefix + Xvfb 1024x768 screen;
#   - six committed tiny fixtures (PNG/JPEG/BMP/GIF/TGA/PNM) copied into a
#     scratch case dir, decoded, saved as 24-bit BMP, and checked for the exact
#     header/dimensions plus the sniff-time `Opening <FORMAT> image...` line
#     and the chosen `full` decode path;
#   - scaled-decode selection across work areas 640x480..1600x1200: a
#     3000x2000 JPEG picks 1/2, a 4000x3000 JPEG picks 1/4 and compose-upscales,
#     a 4000x2000 JPEG @1600x1200 skips 1/2 because its compose scratch would
#     exceed 8 MB and picks 1/4, a 12000x12000 JPEG (1/8 = 2.25M) exhausts the
#     max-pixel cap with `image too large`, a 1000x800 PNG row-downscales (or
#     full-decodes when the window does not clip it), a 1601x600 PNG uses
#     min(target, source) per axis, and a >2,000,000-pixel PNG streams down;
#     plus a zero/tiny work-area fallback to 640x480 with a logged reason;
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
# Xvfb Screen resolution for run_app; scaled-decode cases set it to the work
# area so the presented window fits the virtual screen.
SCREEN_RES="${SCREEN_RES:-1024x768}"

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

for f in img.png img.jpg img.bmp img.gif img.tga img.pnm img_interlaced.png \
    img_big.jpg img_4x3.jpg img_2x1.jpg img_12000.jpg img_big.png img_mixed.png img_huge.png; do
    if [ ! -f "$FIX/$f" ]; then
        echo "FAIL: missing committed fixture: $f"
        finish
    fi
done

# --- Build the no-CRT Win9x executable -------------------------------------
# EXTRA_CFLAGS=-O2 is the documented shipping optimization for emitted C; the
# row-downscale inner loop is impractical under Wine when compiled -O0.
echo "== no-CRT cross-build =="
BUILD_LOG="$OUT/build.log"
ROOT="$ROOT" DUMP_TARGET=-osw \
    EXTRA_CFLAGS="-O2" \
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

# PNG IHDR width/height are big-endian.
read_u32_be() {
    f=$1
    off=$2
    set -- $(od -An -v -tu1 -j "$off" -N 4 "$f")
    echo $(( $1 * 16777216 + $2 * 65536 + $3 * 256 + $4 ))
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

# check_bench_log <log> <mode> <presenter|auto> <frames> <fallback> [hardware]
check_bench_log() {
    BLOG=$1
    BMODE=$2
    BPRES=$3
    BFRAMES=$4
    BFALLBACK=$5
    BHW=${6:-}
    awk -F '\t' -v mode="$BMODE" -v pres="$BPRES" -v fr="$BFRAMES" \
        -v fb="$BFALLBACK" -v hw="$BHW" '
        $1 != "PRESENT_METRIC" { next }
        {
            if ($2 != "version=2" || $3 != ("mode=" mode)) bad = 1
            if (NF != 21) bad = 1
            if ($4 != "scenario=pixel_pan" && $4 != "scenario=pixel_scale") bad = 1
            if ($5 != "app=z98view") bad = 1
            if ($6 !~ /^hardware=/) bad = 1
            if (hw != "" && $6 != ("hardware=" hw)) bad = 1
            if (pres == "auto") {
                if (!(($7 == "presenter=gdi" && $8 == "fallback=1") ||
                      ($7 == "presenter=d3d7" && $8 == "fallback=0"))) bad = 1
            } else {
                if ($7 != ("presenter=" pres)) bad = 1
                if (fb != "any" && $8 != ("fallback=" fb)) bad = 1
                if (fb == "any" && $8 !~ /^fallback=[01]$/) bad = 1
            }
            if ($9 != "cells=0" || $10 != "runs=0" || $11 != ("presents=" fr)) bad = 1
            if ($12 != "skips=0") bad = 1
            n++
            if (n == 1 && $4 != "scenario=pixel_pan") bad = 1
            if (n == 2 && $4 != "scenario=pixel_scale") bad = 1
        }
        END { if (n != 2) bad = 1; exit bad ? 1 : 0 }
    ' "$BLOG"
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
    ( cd "$RUNDIR" && xvfb-run -a -s "-screen 0 ${SCREEN_RES}x24" \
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
        && expect_line "$D/run.log" "full" \
        && expect_line "$D/run.log" "$ESC_MSG"; then
        pass_case "$kind: decode -> 8x8 24-bit BMP, full path, --esc-test exit 0"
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
    && expect_line "$D/run.log" "full" \
    && expect_line "$D/run.log" "$ESC_MSG"; then
    pass_case "--fit: decode -> 8x8 24-bit BMP, full path, --esc-test exit 0"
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

# --- 8. Scaled decode selection -------------------------------------------
# The window target is min(source, work area) capped at 1600x1200. Every work
# area below is <=1600x1200 and <= the source, so the saved BMP is exactly the
# work-area rectangle. --work-area is the documented test seam; it bypasses
# SPI_GETWORKAREA so the tier can pin each window target.
echo "== scaled decode selection =="
OLD_SCREEN="$SCREEN_RES"
for wa in 640x480 800x600 1024x768 1280x1024 1600x1200; do
    ww=${wa%x*}
    wh=${wa#*x}
    SCREEN_RES="$wa"

    # 3000x2000 JPEG: 1/2 is the first scale that covers and fits 2M.
    D="$OUT/cases/scale_jpeg_half_$wa"
    mkdir -p "$D"
    cp "$FIX/img_big.jpg" "$D/input.jpg"
    run_app "$D" "input.jpg" --work-area "$wa" --save "out.bmp" --esc-test
    RC=$?
    if [ "$RC" -eq 0 ] && check_bmp "$D/out.bmp" "$ww" "$wh" \
        && expect_line "$D/run.log" "jpeg-scale=1/2" \
        && expect_line "$D/run.log" "$ESC_MSG"; then
        pass_case "3000x2000 JPEG @$wa -> jpeg-scale=1/2, ${ww}x${wh} BMP"
    else
        fail_case "3000x2000 JPEG @$wa scale 1/2 (rc=$RC)"
        sed 's/^/       /' "$D/run.log" | head -20
    fi

    # 4000x3000 JPEG: full/1/2 exceed 2M; 1/4 is the least reduction that fits
    # and compose-upscales when it does not cover the window.
    D="$OUT/cases/scale_jpeg_quarter_$wa"
    mkdir -p "$D"
    cp "$FIX/img_4x3.jpg" "$D/input.jpg"
    run_app "$D" "input.jpg" --work-area "$wa" --save "out.bmp" --esc-test
    RC=$?
    if [ "$RC" -eq 0 ] && check_bmp "$D/out.bmp" "$ww" "$wh" \
        && expect_line "$D/run.log" "jpeg-scale=1/4" \
        && expect_line "$D/run.log" "$ESC_MSG"; then
        pass_case "4000x3000 JPEG @$wa -> jpeg-scale=1/4, ${ww}x${wh} BMP"
    else
        fail_case "4000x3000 JPEG @$wa scale 1/4 (rc=$RC)"
        sed 's/^/       /' "$D/run.log" | head -20
    fi

    # 1000x800 PNG: row-downscale while an axis shrinks; full decode once the
    # window target no longer clips the source. 1024x768 clips only height, so
    # the destination is min(target, source) per axis (1000x768).
    case "$wa" in
        640x480) png_exp="png-downscale=640x480"; png_w=640; png_h=480 ;;
        800x600) png_exp="png-downscale=800x600"; png_w=800; png_h=600 ;;
        1024x768) png_exp="png-downscale=1000x768"; png_w=1000; png_h=768 ;;
        *) png_exp="full"; png_w=1000; png_h=800 ;;
    esac
    D="$OUT/cases/scale_png_$wa"
    mkdir -p "$D"
    cp "$FIX/img_big.png" "$D/input.png"
    run_app "$D" "input.png" --work-area "$wa" --save "out.bmp" --esc-test
    RC=$?
    if [ "$RC" -eq 0 ] && check_bmp "$D/out.bmp" "$png_w" "$png_h" \
        && expect_line "$D/run.log" "$png_exp" \
        && expect_line "$D/run.log" "$ESC_MSG"; then
        pass_case "1000x800 PNG @$wa -> $png_exp, ${png_w}x${png_h} BMP"
    else
        fail_case "1000x800 PNG @$wa row downscale (rc=$RC)"
        sed 's/^/       /' "$D/run.log" | head -20
    fi
done
SCREEN_RES="$OLD_SCREEN"

# Compose-scratch accounting: 4000x2000 @1600x1200 has 1/2 = 2000x1000, whose
# FILL compose intermediate is 2400x1000*4 = 9,600,000 B > the 8 MB fit
# scratch. Selection must reject 1/2 and take 1/4 (intermediate 4.8 MB).
echo "== scaled decode compose scratch =="
D="$OUT/cases/scale_jpeg_2x1"
mkdir -p "$D"
cp "$FIX/img_2x1.jpg" "$D/input.jpg"
SCREEN_RES=1600x1200
run_app "$D" "input.jpg" --work-area 1600x1200 --save "out.bmp" --esc-test
RC=$?
SCREEN_RES="$OLD_SCREEN"
if [ "$RC" -eq 0 ] && check_bmp "$D/out.bmp" 1600 1200 \
    && expect_line "$D/run.log" "jpeg-scale=1/4" \
    && expect_line "$D/run.log" "$ESC_MSG"; then
    pass_case "4000x2000 JPEG @1600x1200 -> jpeg-scale=1/4 (1/2 scratch 9.6 MB)"
else
    fail_case "4000x2000 JPEG @1600x1200 compose-scratch selection (rc=$RC)"
    sed 's/^/       /' "$D/run.log" | head -20
fi

# Max-pixel exhaustion is `image too large`, not `out of memory`: 12000x12000
# at 1/8 is 1500x1500 = 2,250,000 > 2,000,000, so no scale can decode.
echo "== scaled decode max-pixel exhaustion =="
D="$OUT/cases/scale_jpeg_12000"
mkdir -p "$D"
cp "$FIX/img_12000.jpg" "$D/input.jpg"
SCREEN_RES="$OLD_SCREEN"
run_app "$D" "input.jpg" --save "out.bmp" --esc-test
RC=$?
if [ "$RC" -ne 0 ] && expect_line "$D/run.log" "Opening JPEG image..." \
    && expect_line "$D/run.log" "image too large" \
    && ! grep -Fq "out of memory" "$D/run.log" \
    && [ ! -f "$D/out.bmp" ]; then
    pass_case "12000x12000 JPEG (1/8 = 2.25M) -> image too large"
else
    fail_case "12000x12000 JPEG max-pixel exhaustion (rc=$RC)"
    sed 's/^/       /' "$D/run.log" | head -20
fi

# Mixed-axis: source wider than the window but already shorter on the other
# axis. Pass min(target, source) per axis (1600x1200 -> 1600x600) and stay
# under the 2M output cap.
echo "== scaled decode mixed-axis PNG =="
D="$OUT/cases/scale_png_mixed"
mkdir -p "$D"
cp "$FIX/img_mixed.png" "$D/input.png"
SCREEN_RES=1600x1200
run_app "$D" "input.png" --work-area 1600x1200 --save "out.bmp" --esc-test
RC=$?
SCREEN_RES="$OLD_SCREEN"
if [ "$RC" -eq 0 ] && check_bmp "$D/out.bmp" 1600 600 \
    && expect_line "$D/run.log" "png-downscale=1600x600" \
    && expect_line "$D/run.log" "$ESC_MSG"; then
    pass_case "1601x600 PNG -> png-downscale=1600x600, 1600x600 BMP"
else
    fail_case "1601x600 PNG mixed-axis row downscale (rc=$RC)"
    sed 's/^/       /' "$D/run.log" | head -20
fi

# >2,000,000-pixel PNG: a full decode is over the app cap, so the app must
# stream row-downscale it (1601x1250 = 2,001,250 px). The IHDR is read straight
# from the committed fixture to prove the source exceeds the cap.
echo "== scaled decode >2M PNG =="
HUGE_W=$(read_u32_be "$FIX/img_huge.png" 16)
HUGE_H=$(read_u32_be "$FIX/img_huge.png" 20)
D="$OUT/cases/scale_png_huge"
mkdir -p "$D"
cp "$FIX/img_huge.png" "$D/input.png"
SCREEN_RES=1600x1200
run_app "$D" "input.png" --work-area 1600x1200 --save "out.bmp" --esc-test
RC=$?
SCREEN_RES="$OLD_SCREEN"
if [ "$((HUGE_W * HUGE_H))" -gt 2000000 ] && [ "$RC" -eq 0 ] \
    && check_bmp "$D/out.bmp" 1600 1200 \
    && expect_line "$D/run.log" "png-downscale=1600x1200" \
    && expect_line "$D/run.log" "$ESC_MSG"; then
    pass_case "${HUGE_W}x${HUGE_H} PNG ($((HUGE_W * HUGE_H)) px > 2M) -> streaming png-downscale=1600x1200"
else
    fail_case ">2M PNG streaming row downscale (rc=$RC, ${HUGE_W}x${HUGE_H})"
    sed 's/^/       /' "$D/run.log" | head -20
fi

# Zero/tiny work area: fall back to 640x480 and log the reason.
echo "== scaled decode tiny work area =="
for wa in 0x0 8x8; do
    D="$OUT/cases/scale_tiny_$wa"
    mkdir -p "$D"
    cp "$FIX/img_big.jpg" "$D/input.jpg"
    SCREEN_RES=1024x768
    run_app "$D" "input.jpg" --work-area "$wa" --save "out.bmp" --esc-test
    RC=$?
    if [ "$RC" -eq 0 ] && check_bmp "$D/out.bmp" 640 480 \
        && expect_line "$D/run.log" "work area too small; using 640x480" \
        && expect_line "$D/run.log" "jpeg-scale=1/2" \
        && expect_line "$D/run.log" "$ESC_MSG"; then
        pass_case "work area $wa -> fallback 640x480, jpeg-scale=1/2"
    else
        fail_case "work area $wa fallback (rc=$RC)"
        sed 's/^/       /' "$D/run.log" | head -20
    fi
done
SCREEN_RES="$OLD_SCREEN"

# --- 9. Native fit budget: scratch <=8 MB, live <=24 MB --------------------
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
    && grep -Fxq "budget_test ok" "$OUT/budget.out" \
    && grep -Fxq "presenter_info 1" "$OUT/budget.out" \
    && grep -Fxq "presenter_stats_zero 1" "$OUT/budget.out" \
    && grep -Fxq "damage_coalesce 1" "$OUT/budget.out" \
    && grep -Fxq "present_scaled 1" "$OUT/budget.out" \
    && grep -Fxq "damage_cleared 1" "$OUT/budget.out" \
    && grep -Fxq "presenter_stats_present 1" "$OUT/budget.out"; then
    pass_case "budget_test: fit scratch<=8MB/live<=24MB + presenter info/stats/damage"
else
    fail_case "budget_test assertions (see $OUT/budget.out)"
    sed 's/^/       /' "$OUT/budget.out" | head -40
fi

# --- 10. Shared pixel bench schema/pixel scenarios -------------------------
echo "== shared pixel bench schema/pixel scenarios =="
PRESENT_HARDWARE=win98-p4-dd7
export PRESENT_HARDWARE
for mode in legacy shared; do
    D="$OUT/cases/bench_headless_$mode"
    mkdir -p "$D"
    cp "$FIX/img_big.png" "$D/input.png"
    run_app "$D" "input.png" --present-bench --headless --mode "$mode" \
        --scenario all --frames 30 --verify
    RC=$?
    if [ "$RC" -eq 0 ] && check_bench_log "$D/run.log" "$mode" memory 30 0 win98-p4-dd7; then
        pass_case "z98view --present-bench headless --mode $mode: schema + pan/scale verify"
    else
        fail_case "z98view headless bench --mode $mode (rc=$RC)"
        sed 's/^/       /' "$D/run.log" | tail -20
    fi
done

D="$OUT/cases/bench_windowed_shared"
mkdir -p "$D"
cp "$FIX/img_big.png" "$D/input.png"
run_app "$D" "input.png" --present-bench --windowed --mode shared \
    --scenario all --frames 5 --verify
RC=$?
if [ "$RC" -eq 0 ] && check_bench_log "$D/run.log" shared auto 5 any win98-p4-dd7; then
    pass_case "z98view --present-bench windowed shared: schema + pan/scale"
else
    fail_case "z98view windowed shared bench (rc=$RC)"
    sed 's/^/       /' "$D/run.log" | tail -20
fi
unset PRESENT_HARDWARE

# --- 11. Shared pixel restore/full-repaint from idle loss ------------------
echo "== shared pixel restore/full-repaint =="
D="$OUT/cases/restore_test"
mkdir -p "$D"
cp "$FIX/img.png" "$D/input.png"
run_app "$D" "input.png" --restore-test
RC=$?
if [ "$RC" -eq 0 ] && expect_line "$D/run.log" "z98view: restore-test ok"; then
    pass_case "z98view --restore-test: idle loss -> restore -> forced full repaint"
else
    fail_case "z98view restore-test (rc=$RC)"
    sed 's/^/       /' "$D/run.log" | tail -20
fi

finish
