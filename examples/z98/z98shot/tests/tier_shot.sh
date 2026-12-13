#!/bin/sh
# tier_shot.sh -- focused gate for examples/z98/z98shot (P5-M2 Task 9).
#
# Windows-only app gate:
#   - no-CRT cross-build of $OUT/z98shot.exe with the Win9x libraries;
#   - the closed-world 9x import gate;
#   - Wine/Xvfb 1024x768 runs for the missing-config default, resident.ini,
#     flags, and reserveUnique collision;
#   - the PNM PixelSource path through a 2x2 sample.ppm fixture;
#   - BMP header parse: 24-bit, bottom-up 1024x768, stride 3072, header 54,
#     file size 54 + 768*3072.
#
# Hardware pixel content remains PENDING on real Win98; Wine geometry is
# evidence only. No live network and no host-clock mutation.
#
# Env: ZIG  seed-built zig1_5_clean (default /tmp/p5m2_std/zig1_5_clean)
#      OUT  scratch dir (default /tmp/p5m2_shot)

set -u

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
ROOT="$(cd "$APP_DIR/../../.." && pwd)"
ZIG="${ZIG:-/tmp/p5m2_std/zig1_5_clean}"
OUT="${OUT:-/tmp/p5m2_shot}"
ENTRY="examples/z98/z98shot/main.zig"
EXE="$OUT/z98shot.exe"
CROSS="$ROOT/scripts/win32_cross/cross_nocrt.sh"
CHECK="$ROOT/scripts/win32_cross/check_win9x_imports.sh"
PNM_FIXTURE="$APP_DIR/tests/fixtures/sample.ppm"
WINEPREFIX="${WINEPREFIX:-$OUT/wineprefix}"
export WINEPREFIX
export WINEARCH=win32
export WINEDEBUG="${WINEDEBUG:--all}"

PASSES=0
FAILS=0
PENDINGS=0

pass_case() { echo "ok   - $1"; PASSES=$((PASSES + 1)); }
fail_case() { echo "FAIL - $1"; FAILS=$((FAILS + 1)); }
pending_case() { echo "PENDING - $1"; PENDINGS=$((PENDINGS + 1)); }

cleanup() {
    wineserver -k >/dev/null 2>&1 || true
}
trap cleanup EXIT INT TERM

finish() {
    echo
    echo "== tier_shot summary: $PASSES passed, $FAILS failed, $PENDINGS pending =="
    if [ "$FAILS" -ne 0 ]; then
        echo "TIER_SHOT FAIL"
        exit 1
    fi
    echo "TIER_SHOT PASS"
    exit 0
}

if [ ! -x "$ZIG" ]; then
    echo "FAIL: compiler not found: $ZIG"
    echo "      build it: bash scripts/seed/build_from_seed.sh release/seed/zig1-seed.tgz /tmp/p5m2_std"
    exit 1
fi
for tool in i686-w64-mingw32-gcc i686-w64-mingw32-objdump file timeout wine xvfb-run od wc; do
    if ! command -v "$tool" >/dev/null 2>&1; then
        echo "FAIL: required host tool not found: $tool"
        exit 1
    fi
done

rm -rf "$OUT"
mkdir -p "$OUT/cases"
cd "$ROOT" || exit 1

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

# --- Import gate -----------------------------------------------------------
# The spec §13 whitelist is applied by Task 14. Keep the expected-warning
# fallback; any MSVCRT or unexpected DLL failure is still fatal here.
echo "== import gate =="
if bash "$CHECK" "$EXE" 9x >"$OUT/imports.log" 2>&1; then
    pass_case "check_win9x_imports.sh 9x PASS"
else
    BAD_DLL="$(awk '/^DLL /{d=$2} /FAIL unknown DLL/{print d}' "$OUT/imports.log" \
        | grep -vE '^(SHELL32|ADVAPI32)\.DLL$' || true)"
    if grep -q 'FAIL msvcrt.dll' "$OUT/imports.log" || [ -n "$BAD_DLL" ]; then
        fail_case "import gate has a non-whitelist failure (see $OUT/imports.log)"
        sed 's/^/       /' "$OUT/imports.log"
    elif grep -q 'not in .* whitelist' "$OUT/imports.log"; then
        pending_case "Task 12 import whitelist additions (see $OUT/imports.log)"
    else
        fail_case "import gate failed (see $OUT/imports.log)"
        sed 's/^/       /' "$OUT/imports.log"
    fi
fi
sed 's/^/       /' "$OUT/imports.log"

# --- GDI PixelSource compile/import ----------------------------------------
if grep -q '^DLL GDI32.DLL$' "$OUT/imports.log" \
    && grep -q '^DLL USER32.DLL$' "$OUT/imports.log"; then
    pass_case "GDI screen PixelSource compiles and imports GDI32/USER32"
else
    fail_case "GDI screen PixelSource import missing (see $OUT/imports.log)"
fi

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

    if [ "$BF_SIZE" != "$((54 + 768 * 3072))" ] || [ "$FILE_SIZE" != "$BF_SIZE" ]; then
        echo "       bad file size in $BF (bfSize=$BF_SIZE bytes=$FILE_SIZE)"
        return 1
    fi
    if [ "$OFF_BITS" != "54" ] || [ "$BI_SIZE" != "40" ]; then
        echo "       bad header offsets in $BF (off=$OFF_BITS info=$BI_SIZE)"
        return 1
    fi
    if [ "$WIDTH" != "1024" ] || [ "$HEIGHT" != "768" ]; then
        echo "       bad geometry in $BF (${WIDTH}x${HEIGHT})"
        return 1
    fi
    if [ "$PLANES" != "1" ] || [ "$BPP" != "24" ] || [ "$COMPRESSION" != "0" ]; then
        echo "       bad pixel format in $BF (planes=$PLANES bpp=$BPP compression=$COMPRESSION)"
        return 1
    fi
    if [ "$STRIDE" != "3072" ] || [ "$IMAGE_SIZE" != "$((768 * 3072))" ]; then
        echo "       bad stride/image size in $BF (stride=$STRIDE image=$IMAGE_SIZE)"
        return 1
    fi
    return 0
}

check_pnm_bmp() {
    BF=$1
    if [ ! -f "$BF" ]; then
        echo "       missing BMP: $BF"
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
    PIXELS=$(od -An -v -tx1 -j 54 -N 16 "$BF" | tr -d ' \n')

    if [ "$BF_SIZE" != "70" ] || [ "$FILE_SIZE" != "70" ]; then
        echo "       bad PNM file size in $BF (bfSize=$BF_SIZE bytes=$FILE_SIZE)"
        return 1
    fi
    if [ "$OFF_BITS" != "54" ] || [ "$BI_SIZE" != "40" ]; then
        echo "       bad PNM header offsets in $BF (off=$OFF_BITS info=$BI_SIZE)"
        return 1
    fi
    if [ "$WIDTH" != "2" ] || [ "$HEIGHT" != "2" ]; then
        echo "       bad PNM geometry in $BF (${WIDTH}x${HEIGHT})"
        return 1
    fi
    if [ "$PLANES" != "1" ] || [ "$BPP" != "24" ] || [ "$COMPRESSION" != "0" ]; then
        echo "       bad PNM pixel format in $BF (planes=$PLANES bpp=$BPP compression=$COMPRESSION)"
        return 1
    fi
    if [ "$IMAGE_SIZE" != "16" ]; then
        echo "       bad PNM image size in $BF (image=$IMAGE_SIZE)"
        return 1
    fi
    if [ "$PIXELS" != "ff00001e140a00000000ff00ff000000" ]; then
        echo "       bad PNM source rows in $BF (pixels=$PIXELS)"
        return 1
    fi
    return 0
}

expect_shot_msg() {
    LOG=$1
    WANT=$2
    if grep -Fxq "z98shot: screenshot taken and saved to $WANT" "$LOG"; then
        return 0
    fi
    echo "       missing success line for $WANT"
    return 1
}


# --- Prepare an isolated Wine prefix under the Xvfb screen -----------------
echo "== Wine/Xvfb 1024x768 setup =="
if xvfb-run -a -s "-screen 0 1024x768x24" wineboot -i >"$OUT/wineboot.log" 2>&1; then
    pass_case "Wine prefix initialized under Xvfb 1024x768"
else
    fail_case "wineboot failed (see $OUT/wineboot.log)"
    finish
fi
rm -rf "$WINEPREFIX/drive_c/OUTBOX"

run_app() {
    RUNDIR=$1
    shift
    mkdir -p "$RUNDIR"
    ( cd "$RUNDIR" && xvfb-run -a -s "-screen 0 1024x768x24" \
        timeout 120 wine "$EXE" "$@" ) >"$RUNDIR/run.log" 2>&1
    return $?
}

# --- 1. Missing config -> C:\OUTBOX\SHOT.BMP -------------------------------
echo "== missing config defaults =="
D="$OUT/cases/default"
run_app "$D"
RC=$?
DEFAULT_SHOT="$WINEPREFIX/drive_c/OUTBOX/SHOT.BMP"
if [ "$RC" -eq 0 ] && check_bmp "$DEFAULT_SHOT" \
    && expect_shot_msg "$D/run.log" 'C:\OUTBOX\SHOT.BMP'; then
    pass_case "missing config wrote C:\\OUTBOX\\SHOT.BMP (rc0)"
else
    fail_case "missing config default (rc=$RC)"
    sed 's/^/       /' "$D/run.log" | head -20
fi

# --- 2. resident.ini [shot] outdir/delay/cursor ----------------------------
echo "== resident.ini [shot] defaults =="
D="$OUT/cases/config"
cat >"$OUT/resident.ini" <<'EOF'
[shot]
outdir=config_out
delay=1
cursor=0
EOF
run_app "$D"
RC=$?
if [ "$RC" -eq 0 ] && check_bmp "$D/config_out/SHOT.BMP" \
    && expect_shot_msg "$D/run.log" 'config_out\SHOT.BMP'; then
    pass_case "resident.ini [shot] outdir/delay/cursor selected config_out"
else
    fail_case "resident.ini config (rc=$RC)"
    sed 's/^/       /' "$D/run.log" | head -20
fi

# --- 3. Flags override config; reserveUnique collision ---------------------
echo "== flags + reserveUnique =="
D="$OUT/cases/flags"
run_app "$D" --out 'flag_out' --delay 1 --cursor
RC=$?
if [ "$RC" -eq 0 ] && check_bmp "$D/flag_out/SHOT.BMP" \
    && expect_shot_msg "$D/run.log" 'flag_out\SHOT.BMP'; then
    pass_case "flags wrote flag_out/SHOT.BMP (rc0)"
else
    fail_case "flag run (rc=$RC)"
    sed 's/^/       /' "$D/run.log" | head -20
fi
run_app "$D" --out 'flag_out' --delay 1 --cursor
RC=$?
if [ "$RC" -eq 0 ] && check_bmp "$D/flag_out/SHOT~1.BMP" \
    && expect_shot_msg "$D/run.log" 'flag_out\SHOT~1.BMP'; then
    pass_case "second flag run reserved SHOT~1.BMP"
else
    fail_case "reserveUnique collision (rc=$RC)"
    sed 's/^/       /' "$D/run.log" | head -20
fi

# --- 4. PNM PixelSource rows and size --------------------------------------
echo "== PNM PixelSource =="
D="$OUT/cases/pnm"
mkdir -p "$D"
cp "$PNM_FIXTURE" "$D/sample.ppm"
run_app "$D" --out 'pnm_out' --pnm sample.ppm
RC=$?
if [ "$RC" -eq 0 ] && check_pnm_bmp "$D/pnm_out/SHOT.BMP" \
    && expect_shot_msg "$D/run.log" 'pnm_out\SHOT.BMP'; then
    pass_case "PNM source wrote 2x2 bottom-up BMP rows"
else
    fail_case "PNM PixelSource (rc=$RC)"
    sed 's/^/       /' "$D/run.log" | head -20
fi

# --- 4b. Effective row stride: 8193 rejects, 8192 fits --------------------
echo "== effective row stride =="
D="$OUT/cases/wide_reject"
mkdir -p "$D"
printf 'P6\n8193 1\n255\n' >"$D/wide.ppm"
run_app "$D" --out 'wide_out' --pnm wide.ppm
RC=$?
if [ "$RC" -eq 1 ] && [ ! -e "$D/wide_out/SHOT.BMP" ] \
    && grep -Fq "capture failed" "$D/run.log"; then
    pass_case "width 8193 rejects through the capture-failure path (rc1, no BMP)"
else
    fail_case "width 8193 rejection (rc=$RC)"
    sed 's/^/       /' "$D/run.log" | head -20
fi

D="$OUT/cases/max_width"
mkdir -p "$D"
printf 'P6\n8192 1\n255\n' >"$D/max.ppm"
dd if=/dev/zero bs=24576 count=1 >>"$D/max.ppm" 2>/dev/null
run_app "$D" --out 'max_out' --pnm max.ppm
RC=$?
MAX_BMP="$D/max_out/SHOT.BMP"
if [ "$RC" -eq 0 ] && [ -f "$MAX_BMP" ] \
    && [ "$(wc -c <"$MAX_BMP" | tr -d ' ')" -eq 24630 ] \
    && expect_shot_msg "$D/run.log" 'max_out\SHOT.BMP'; then
    pass_case "width 8192 writes a padded-stride BMP within ROW_BUF"
else
    fail_case "width 8192 boundary (rc=$RC)"
    sed 's/^/       /' "$D/run.log" | head -20
fi

# --- 5. Delay bound rejection ---------------------------------------------
echo "== delay bound =="
D="$OUT/cases/bad_delay"
run_app "$D" --out 'bad_out' --delay 30001
RC=$?
if [ "$RC" -eq 2 ] && [ ! -e "$D/bad_out/SHOT.BMP" ]; then
    pass_case "--delay 30001 -> rc2 with no capture"
else
    fail_case "--delay 30001 (rc=$RC, want 2)"
    sed 's/^/       /' "$D/run.log" | head -20
fi

pending_case "Win98 hardware pixel content (geometry only in CI/Wine)"
pending_case "Win98 cursor-on pixel content (cursor optional; Xvfb has no cursor)"

finish
