#!/bin/sh
# tier_wall_resident.sh -- focused gate for examples/z98/z98wall Task 16.
#
# Resident integration (spec §8.5): `z98wall --resident` registers one hourly
# task through std_resident and, under the Wine/self-test harness, runs a single
# synchronous tick that exercises the decode/compose/set path without claiming a
# tray, window, or mutex (std_resident.openTest, never std_resident.open).
#
# Checks:
#   - no-CRT cross-build of $OUT/z98wall.exe with the Win9x libraries including
#     -lwsock32 (the HTTPS fetch adapter pulls std_net/Winsock);
#   - `z98wall.exe --resident` under an isolated Wine prefix + Xvfb 1024x768
#     runs the once tick (wall.ini mode=folder -> PICS/wall.png), exits 0,
#     writes a 1024x768 24-bit bottom-up wall.bmp, and reaches
#     std_shell.setWallpaper (TileWallpaper/WallpaperStyle).
#
# Real z98res hosting and the tray message loop remain PENDING from M2; Wine is
# evidence only, never a hardware PASS.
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
    echo "== tier_wall_resident summary: $PASSES passed, $FAILS failed, $PENDINGS pending =="
    if [ "$FAILS" -ne 0 ]; then
        echo "TIER_WALL_RESIDENT FAIL"
        exit 1
    fi
    echo "TIER_WALL_RESIDENT PASS"
    exit 0
}

if [ ! -x "$ZIG" ]; then
    echo "FAIL: compiler not found: $ZIG"
    echo "      build it from seed v166: /tmp/p5m3_std/zig1_5_clean"
    exit 1
fi
for tool in i686-w64-mingw32-gcc file timeout wine wineserver xvfb-run od wc grep tail sed; do
    if ! command -v "$tool" >/dev/null 2>&1; then
        echo "FAIL: required host tool not found: $tool"
        exit 1
    fi
done

rm -rf "$OUT"
mkdir -p "$OUT/case"
cd "$ROOT" || exit 1

if [ ! -f "$FIX" ]; then
    echo "FAIL: missing committed fixture: $FIX"
    finish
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
    pass_case "no-CRT build produced $EXE (links -lwsock32)"
else
    fail_case "no-CRT build failed (rc=$BUILD_RC; see $BUILD_LOG)"
    finish
fi

FILEOUT="$(file "$EXE" 2>/dev/null)"
case "$FILEOUT" in
    *PE32*Intel\ 80386*) pass_case "file: $FILEOUT" ;;
    *) fail_case "not a PE32 i386 executable: ${FILEOUT:-<none>}" ;;
esac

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
    WIDTH=$(read_u32 "$BF" 18)
    HEIGHT=$(read_u32 "$BF" 22)
    BPP=$(read_u16 "$BF" 28)
    if [ "$WIDTH" != "$WANT_W" ] || [ "$HEIGHT" != "$WANT_H" ] || [ "$BPP" != "24" ]; then
        echo "       bad BMP geometry/format in $BF (${WIDTH}x${HEIGHT} ${BPP}bpp)"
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

# --- --resident once tick -> screen-sized BMP + SPI/registry path ----------
echo "== --resident once tick =="
D="$OUT/case"
mkdir -p "$D/PICS"
cp "$FIX" "$D/PICS/wall.png"
printf 'mode=folder\nfolder=PICS\nkeep=5\n' >"$D/wall.ini"
rm -f "$D/wall.bmp"
(
    cd "$D" && xvfb-run -a -s "-screen 0 1024x768x24" \
        timeout 120 wine "$EXE" --resident
) >"$D/run.log" 2>&1
RC=$?
if [ "$RC" -eq 0 ] && grep -Fxq "$SET_MSG" "$D/run.log" \
    && check_bmp "$D/wall.bmp" 1024 768; then
    pass_case "--resident: once tick sets a 1024x768 24-bit wall.bmp, exit 0"
else
    fail_case "--resident once tick (rc=$RC; see $D/run.log)"
    sed 's/^/       /' "$D/run.log" | head -20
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

# No tray claim: --resident exits via the once tick (openTest), so the process
# terminates on its own within the timeout rather than blocking in a tray
# message loop. The build links the resident PAL (no new DLL), but no window,
# tray, or mutex is created by this path.
pending_case "z98res hourly hosting + tray message loop (real Win98, M2 PENDING)"

finish
