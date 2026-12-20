#!/bin/sh
# tier_ingest.sh -- focused gate for P5-M4C Task 14 photo-ingest automation.
#
# Native helper gate (no socket/DNS/TLS):
#   - tests/ingest_test.zig: CRC dedupe, sniff-format extension, CRC slot id,
#     ntfy topic validation/https URL/POST body/2xx rule, and std_jpeg EXIF
#     orientation dimensions.
#
# Win9x app gate (Wine is evidence only):
#   - z98wall --ingest accepts PNG/JPEG/GIF/BMP/TGA/PNM, moves each original
#     into COLLECT as IMGnnn.EXT, writes MANIFEST.INI, and sets wall.bmp;
#   - the same bytes twice -> one slot, duplicate moved to INBOX/REJECT;
#   - WebP and >10,000,000 B sources -> INBOX/REJECT with a generic reason;
#   - an EXIF orientation-6 JPEG is accepted (dims swap proven natively);
#   - source constants keep the 24,000,000 B stage budget (10M+8M+6M);
#   - z98res polls COLLECT/INBOX on a 5 s timer, creates INBOX/REJECT, spawns
#     z98wall.exe --ingest per file, survives a nonzero worker exit, and keeps
#     running (crash isolation). No ReadDirectoryChangesW.
#
# Real Win98 tray/menu, real hardware ntfy delivery, and the wall-clock 5 s
# timer on 9x remain PENDING; Wine is evidence only.
#
# Env: ZIG  seed-built zig1_5_clean (default /tmp/p5m4c_work/zig1_5_clean)
#      OUT  scratch dir (default /tmp/p5m4c_ingest)

set -u

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
ROOT="$(cd "$APP_DIR/../../.." && pwd)"
ZIG="${ZIG:-/tmp/p5m4c_work/zig1_5_clean}"
OUT="${OUT:-/tmp/p5m4c_ingest}"
WALL_ENTRY="examples/z98/z98wall/main.zig"
RES_ENTRY="examples/z98/z98res/main.zig"
WALL_EXE="$OUT/z98wall.exe"
RES_EXE="$OUT/z98res.exe"
CROSS="$ROOT/scripts/win32_cross/cross_nocrt.sh"
WALL_SRC="examples/z98/z98wall/main.zig"
WALL_INGEST="examples/z98/z98wall/ingest.zig"
RES_SRC="$OUT/z98res_src.txt"
VIEWFIX="$ROOT/examples/z98/z98view/tests/fixtures"
WALLFIX="$ROOT/examples/z98/z98wall/tests/fixtures"
WINEPREFIX="${WINEPREFIX:-$OUT/wineprefix}"
CASE="$OUT/case"
export WINEPREFIX
export WINEARCH=win32
export WINEDEBUG="${WINEDEBUG:--all}"

PASSES=0
FAILS=0
PENDINGS=0
APP_PID=""
XVFB_PID=""
DISPLAY_NUM=""

pass_case() { printf 'ok   - %s\n' "$1"; PASSES=$((PASSES + 1)); }
fail_case() { printf 'FAIL - %s\n' "$1"; FAILS=$((FAILS + 1)); }
pending_case() { printf 'PENDING - %s\n' "$1"; PENDINGS=$((PENDINGS + 1)); }

stop_app() {
    if [ -n "$APP_PID" ]; then
        kill "$APP_PID" >/dev/null 2>&1 || true
        wait "$APP_PID" >/dev/null 2>&1 || true
        APP_PID=""
    fi
    wineserver -k >/dev/null 2>&1 || true
}

cleanup() {
    stop_app
    if [ -n "$XVFB_PID" ]; then
        kill "$XVFB_PID" >/dev/null 2>&1 || true
        wait "$XVFB_PID" >/dev/null 2>&1 || true
    fi
    if [ -n "$DISPLAY_NUM" ]; then
        rm -f "/tmp/.X${DISPLAY_NUM}-lock" >/dev/null 2>&1 || true
        rm -f "/tmp/.X11-unix/X${DISPLAY_NUM}" >/dev/null 2>&1 || true
    fi
}
trap cleanup EXIT INT TERM

finish() {
    stop_app
    echo
    echo "== tier_ingest summary: $PASSES passed, $FAILS failed, $PENDINGS pending =="
    if [ "$FAILS" -ne 0 ]; then
        echo "TIER_INGEST FAIL"
        exit 1
    fi
    echo "TIER_INGEST PASS"
    exit 0
}

# wait_grep <file> <extended-re> <tenths>
wait_grep() {
    f=$1
    pat=$2
    n=$3
    i=0
    while [ "$i" -lt "$n" ]; do
        if [ -f "$f" ] && grep -Eq "$pat" "$f" 2>/dev/null; then
            return 0
        fi
        sleep 0.2
        i=$((i + 1))
    done
    return 1
}

if [ ! -x "$ZIG" ]; then
    echo "FAIL: compiler not found: $ZIG"
    exit 1
fi
for tool in i686-w64-mingw32-gcc file timeout wine wineserver winepath Xvfb od wc \
    grep cmp dd head printf awk sed tr; do
    if ! command -v "$tool" >/dev/null 2>&1; then
        echo "FAIL: required host tool not found: $tool"
        exit 1
    fi
done

rm -rf "$OUT"
mkdir -p "$OUT"
cd "$ROOT" || exit 1

for f in img.png img.jpg img.gif img.bmp img.tga img.pnm img_2x1.jpg; do
    if [ ! -f "$VIEWFIX/$f" ]; then
        echo "FAIL: missing fixture: $VIEWFIX/$f"
        finish
    fi
done
if [ ! -f "$WALLFIX/img_big.jpg" ]; then
    echo "FAIL: missing fixture: $WALLFIX/img_big.jpg"
    finish
fi

# --- Build BMP header readers ----------------------------------------------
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

check_wall_bmp() {
    BF=$1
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
    if [ "$WIDTH" != "1024" ] || [ "$HEIGHT" != "768" ] || [ "$BPP" != "24" ]; then
        echo "       bad BMP geometry/format in $BF (${WIDTH}x${HEIGHT} ${BPP}bpp)"
        return 1
    fi
    return 0
}

slot_count() {
    grep -c '^\[[0-9]' "$1" 2>/dev/null || true
}

# --- Native ingest helper --------------------------------------------------
echo "== native ingest helper =="
IT_DIR="$OUT/ingest_test"
mkdir -p "$IT_DIR"
IT="$IT_DIR/ingest_test"
if ! "$ZIG" -fsafe -o "$IT_DIR" \
    examples/z98/z98wall/tests/ingest_test.zig >"$IT_DIR/compile.log" 2>&1; then
    fail_case "ingest_test zig compile (see $IT_DIR/compile.log)"
    tail -30 "$IT_DIR/compile.log" | sed 's/^/       /'
    finish
fi
if ! sh "$IT_DIR/build_target.sh" linux "$IT" >"$IT_DIR/build.log" 2>&1; then
    fail_case "ingest_test native link (see $IT_DIR/build.log)"
    tail -30 "$IT_DIR/build.log" | sed 's/^/       /'
    finish
fi
if "$IT" selftest >"$IT_DIR/selftest.out" 2>&1 \
    && grep -Fxq "ingest_test ok" "$IT_DIR/selftest.out"; then
    N="$(grep -c ' 1$' "$IT_DIR/selftest.out" | tr -d ' ')"
    pass_case "ingest helper: CRC dedupe, extensions, ntfy https POST, $N checks"
else
    fail_case "ingest_test assertions (see $IT_DIR/selftest.out)"
    sed 's/^/       /' "$IT_DIR/selftest.out" | head -60
fi

# EXIF orientation-6 fixture: prepend SOI + APP1(Exif orientation=6) to a
# 4000x2000 JPEG, then prove std_jpeg swaps dimensions to 2000x4000. The app
# ingest case uses a tiny 8x8 EXIF JPEG because the 2-megapixel 1/2-scale
# decode would sit exactly on the 8,000,000 B image-stage boundary.
ORIENT6="$OUT/orient6.jpg"
{
    dd if="$VIEWFIX/img_2x1.jpg" bs=1 count=2 status=none
    printf '\377\341\000\042'
    printf 'Exif\000\000II\052\000\010\000\000\000\001\000\022\001\003\000\001\000\000\000\006\000\000\000\000\000\000\000'
    dd if="$VIEWFIX/img_2x1.jpg" bs=1 skip=2 status=none
} >"$ORIENT6" 2>/dev/null
ORIENT6_SMALL="$OUT/orient6_small.jpg"
{
    dd if="$VIEWFIX/img.jpg" bs=1 count=2 status=none
    printf '\377\341\000\042'
    printf 'Exif\000\000II\052\000\010\000\000\000\001\000\022\001\003\000\001\000\000\000\006\000\000\000\000\000\000\000'
    dd if="$VIEWFIX/img.jpg" bs=1 skip=2 status=none
} >"$ORIENT6_SMALL" 2>/dev/null
D1="$("$IT" dims "$VIEWFIX/img_2x1.jpg" 2>/dev/null)"
D6="$("$IT" dims "$ORIENT6" 2>/dev/null)"
if [ "$D1" = "4000x2000" ] && [ "$D6" = "2000x4000" ]; then
    pass_case "EXIF orientation honored: 4000x2000 -> 2000x4000"
else
    fail_case "EXIF orientation ($D1 / $D6)"
fi

# --- Source assertions -----------------------------------------------------
echo "== source assertions =="
cat "$ROOT/examples/z98/z98res/main.zig" \
    "$ROOT/examples/z98/z98res/config.zig" \
    "$ROOT/examples/z98/z98res/menu.zig" \
    "$ROOT/examples/z98/z98res/qr.zig" \
    "$ROOT/examples/z98/z98res/ingest.zig" \
    "$ROOT/examples/z98/z98res/supervision.zig" >"$RES_SRC"
if grep -Fq -- '--ingest' "$WALL_SRC" \
    && grep -Fq 'crypto.crc32' "$WALL_SRC" \
    && grep -Fq '"INBOX"' "$WALL_SRC" \
    && grep -Fq '"REJECT"' "$WALL_SRC"; then
    pass_case "z98wall --ingest uses CRC, INBOX, and REJECT"
else
    fail_case "z98wall ingest surface missing"
fi
if grep -Fq 'const SOURCE_CAP: usize = 10000000;' "$WALL_SRC" \
    && grep -Fq 'const IMAGE_BYTES: usize = 8000000;' "$WALL_SRC" \
    && grep -Fq 'const SCRATCH_JPEG_BYTES: usize = 6000000;' "$WALL_SRC"; then
    BUDGET=$((10000000 + 8000000 + 6000000))
    if [ "$BUDGET" -eq 24000000 ]; then
        pass_case "worker keeps 24,000,000 B stage budget (10M+8M+6M)"
    else
        fail_case "stage budget is $BUDGET, expected 24000000"
    fi
else
    fail_case "24,000,000 B stage constants missing"
fi
if grep -Fq 'https://ntfy.sh/' "$WALL_INGEST" \
    && grep -Fq 'tls_http' "$WALL_SRC"; then
    pass_case "optional ntfy uses the shared TLS helper and https://ntfy.sh/"
else
    fail_case "ntfy TLS wiring missing"
fi
if grep -Fq 'INGEST_TIMER_MS: u32 = 5000' "$RES_SRC" \
    && grep -Fq 'INGEST_TIMER_ID: u32 = 4' "$RES_SRC" \
    && grep -Fq 'file_mod.readDir' "$RES_SRC" \
    && grep -Fq '"INBOX"' "$RES_SRC" \
    && grep -Fq '"REJECT"' "$RES_SRC" \
    && grep -Fq 'z98wall.exe' "$RES_SRC" \
    && ! grep -Fq 'ReadDirectoryChangesW' "$RES_SRC"; then
    pass_case "z98res: 5 s ReadDir poll, INBOX/REJECT, no ReadDirectoryChangesW"
else
    fail_case "z98res ingest poll surface missing"
fi
if grep -Fq 'g_ingest_polling' "$RES_SRC" \
    && grep -Fq 'g_ingest_running' "$RES_SRC" \
    && grep -Fq 'spawnIngestWorker' "$RES_SRC" \
    && grep -Fq 'claimAndSpawn' "$RES_SRC" \
    && grep -Fq 'ingestReap' "$RES_SRC" \
    && grep -Fq 'os.CREATE_NO_WINDOW' "$RES_SRC" \
    && grep -Fq '"WORK"' "$RES_SRC"; then
    pass_case "z98res: re-entry guard, one detached claimed worker per tick"
else
    fail_case "z98res detached claimed-worker design missing"
fi
if grep -Fq 'collectionFromPath' "$WALL_SRC" \
    && grep -Fq 'applyWall(g);' "$WALL_SRC"; then
    pass_case "z98wall: collection derived from path and wallpaper applied after save"
else
    fail_case "z98wall path/apply ordering missing"
fi

# --- No-CRT Win9x builds ---------------------------------------------------
echo "== no-CRT cross-build =="
if ! ROOT="$ROOT" DUMP_TARGET=-osw \
    EXTRA_LIBS="-luser32 -lgdi32 -lshell32 -ladvapi32 -lwsock32" \
    bash "$CROSS" "$ZIG" "$WALL_ENTRY" "$OUT/build_wall" "$WALL_EXE" \
    >"$OUT/wall.build.log" 2>&1; then
    fail_case "z98wall no-CRT build (see $OUT/wall.build.log)"
    tail -30 "$OUT/wall.build.log" | sed 's/^/       /'
else
    pass_case "no-CRT build produced $WALL_EXE"
fi
if ! ROOT="$ROOT" DUMP_TARGET=-osw \
    EXTRA_LIBS="-luser32 -lshell32 -lwsock32 -ladvapi32 -lgdi32" \
    bash "$CROSS" "$ZIG" "$RES_ENTRY" "$OUT/build_res" "$RES_EXE" \
    >"$OUT/res.build.log" 2>&1; then
    fail_case "z98res no-CRT build (see $OUT/res.build.log)"
    tail -30 "$OUT/res.build.log" | sed 's/^/       /'
    finish
fi
pass_case "no-CRT build produced $RES_EXE"

# --- Fake worker for resident crash-isolation test -------------------------
cat >"$OUT/fake_ingest.c" <<'C'
#include <windows.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static void logline(const char *line) {
    char mod[MAX_PATH];
    char dir[MAX_PATH];
    char path[MAX_PATH];
    char *base;
    char *s;
    FILE *f;
    DWORD n = GetModuleFileNameA(NULL, mod, sizeof mod);
    if (n == 0 || n >= sizeof mod) return;
    strcpy(dir, mod);
    s = strrchr(dir, '\\');
    if (s) *s = 0;
    base = strrchr(mod, '\\');
    base = base ? base + 1 : mod;
    snprintf(path, sizeof path, "%s\\%s.calls.log", dir, base);
    f = fopen(path, "a");
    if (!f) return;
    fputs(line, f);
    fputc('\n', f);
    fclose(f);
}

int main(int argc, char **argv) {
    char cwd[MAX_PATH];
    char line[1024];
    const char *a1 = argc > 1 ? argv[1] : "-";
    const char *a2 = argc > 2 ? argv[2] : "-";
    if (!GetCurrentDirectoryA(MAX_PATH, cwd)) cwd[0] = 0;
    snprintf(line, sizeof line, "start cwd=%s argc=%d arg1=%s arg2=%s",
             cwd, argc, a1, a2);
    logline(line);
    if (strstr(a2, "slow")) Sleep(12000);
    if (strstr(a1, "--ingest") && strstr(a2, "crash")) return 7;
    return 0;
}
C
if ! i686-w64-mingw32-gcc -O2 -o "$OUT/fake_z98wall.exe" "$OUT/fake_ingest.c" \
    >"$OUT/fake.build.log" 2>&1; then
    fail_case "fake z98wall build (see $OUT/fake.build.log)"
    finish
fi
pass_case "fake worker built"

# --- Xvfb / Wine setup ------------------------------------------------------
echo "== Xvfb / Wine setup =="
DISPLAY_NUM=$((90 + ($$ % 8)))
while [ -e "/tmp/.X${DISPLAY_NUM}-lock" ]; do
    DISPLAY_NUM=$((DISPLAY_NUM + 1))
done
Xvfb ":${DISPLAY_NUM}" -screen 0 1024x768x24 >"$OUT/xvfb.log" 2>&1 &
XVFB_PID=$!
export DISPLAY=":${DISPLAY_NUM}"
sleep 1
if ! kill -0 "$XVFB_PID" >/dev/null 2>&1; then
    fail_case "Xvfb failed to start (see $OUT/xvfb.log)"
    finish
fi
pass_case "Xvfb display :${DISPLAY_NUM}"
if wineboot -i >"$OUT/wineboot.log" 2>&1; then
    pass_case "Wine prefix initialized"
else
    fail_case "wineboot failed (see $OUT/wineboot.log)"
    finish
fi

run_wall() {
    adir=$1
    shift
    (
        cd "$adir" && timeout 120 wine "$WALL_EXE" "$@"
    ) >"$adir/run.log" 2>&1
}

new_case() {
    D=$1
    rm -rf "$D"
    mkdir -p "$D/COLLECT/INBOX/REJECT"
    cp "$WALL_EXE" "$D/z98wall.exe"
}

# --- All M3 formats: accept, move, manifest, wallpaper ---------------------
echo "== formats =="
D="$CASE/formats"
new_case "$D"
printf 'mode=collection\ncollection=COLLECT\nkeep=10\n' >"$D/wall.ini"
cp "$VIEWFIX/img.png" "$D/COLLECT/INBOX/p.png"
cp "$VIEWFIX/img.jpg" "$D/COLLECT/INBOX/p.jpg"
cp "$VIEWFIX/img.gif" "$D/COLLECT/INBOX/p.gif"
cp "$VIEWFIX/img.bmp" "$D/COLLECT/INBOX/p.bmp"
cp "$VIEWFIX/img.tga" "$D/COLLECT/INBOX/p.tga"
cp "$VIEWFIX/img.pnm" "$D/COLLECT/INBOX/p.pnm"
for f in p.png p.jpg p.gif p.bmp p.tga p.pnm; do
    run_wall "$D" --ingest "COLLECT\\INBOX\\$f"
    RC=$?
    if [ "$RC" -ne 0 ] || ! grep -q 'ingest accept' "$D/run.log"; then
        fail_case "ingest $f (rc=$RC)"
        sed 's/^/       /' "$D/run.log" | head -12
    fi
done
SLOTS="$(slot_count "$D/COLLECT/MANIFEST.INI")"
FILES="$(find "$D/COLLECT" -maxdepth 1 -type f | grep -Ec 'IMG[0-9]{3}\.(PNG|JPG|GIF|BMP|TGA|PNM)$' || true)"
INBOX="$(find "$D/COLLECT/INBOX" -maxdepth 1 -type f | wc -l | tr -d ' ')"
if [ "$SLOTS" = "6" ] && [ "$FILES" = "6" ] && [ "$INBOX" = "0" ] \
    && grep -q '^file=IMG000.PNG$' "$D/COLLECT/MANIFEST.INI" \
    && grep -q '^crc=' "$D/COLLECT/MANIFEST.INI"; then
    pass_case "PNG/JPEG/GIF/BMP/TGA/PNM: 6 slots, originals moved, manifest updated"
else
    fail_case "formats (slots=$SLOTS files=$FILES inbox=$INBOX)"
fi
if check_wall_bmp "$D/wall.bmp"; then
    pass_case "accepted ingest set a 1024x768 24-bit wall.bmp"
else
    fail_case "wall.bmp after ingest"
fi

# --- CRC dedupe ------------------------------------------------------------
echo "== CRC dedupe =="
D="$CASE/dedupe"
new_case "$D"
printf 'mode=collection\ncollection=COLLECT\nkeep=5\n' >"$D/wall.ini"
cp "$VIEWFIX/img.png" "$D/COLLECT/INBOX/one.png"
cp "$VIEWFIX/img.png" "$D/COLLECT/INBOX/dup.png"
run_wall "$D" --ingest 'COLLECT\INBOX\one.png'
run_wall "$D" --ingest 'COLLECT\INBOX\dup.png'
SLOTS="$(slot_count "$D/COLLECT/MANIFEST.INI")"
if [ "$SLOTS" = "1" ] && grep -q 'ingest duplicate' "$D/run.log" \
    && [ -f "$D/COLLECT/INBOX/REJECT/dup.png" ]; then
    pass_case "same CRC twice: one slot, duplicate moved to REJECT"
else
    fail_case "CRC dedupe (slots=$SLOTS)"
    sed 's/^/       /' "$D/run.log" | head -12
fi

# --- WebP reject -----------------------------------------------------------
echo "== WebP reject =="
D="$CASE/webp"
new_case "$D"
printf 'mode=collection\ncollection=COLLECT\nkeep=5\n' >"$D/wall.ini"
printf 'RIFF\000\000\000\000WEBP' >"$D/COLLECT/INBOX/bad.webp"
run_wall "$D" --ingest 'COLLECT\INBOX\bad.webp'
if [ -f "$D/COLLECT/INBOX/REJECT/bad.webp" ] \
    && grep -q 'ingest reject unsupported' "$D/run.log" \
    && [ ! -f "$D/COLLECT/MANIFEST.INI" ]; then
    pass_case "WebP -> REJECT, generic unsupported reason, no collection add"
else
    fail_case "WebP reject"
    sed 's/^/       /' "$D/run.log" | head -12
fi

# --- Oversized reject ------------------------------------------------------
echo "== oversized reject =="
D="$CASE/oversized"
new_case "$D"
printf 'mode=collection\ncollection=COLLECT\nkeep=5\n' >"$D/wall.ini"
head -c 10000001 /dev/zero >"$D/COLLECT/INBOX/huge.jpg"
run_wall "$D" --ingest 'COLLECT\INBOX\huge.jpg'
if [ -f "$D/COLLECT/INBOX/REJECT/huge.jpg" ] \
    && grep -q 'ingest reject oversized' "$D/run.log" \
    && [ ! -f "$D/COLLECT/MANIFEST.INI" ]; then
    pass_case ">10,000,000 B source -> REJECT before decode"
else
    fail_case "oversized reject"
    sed 's/^/       /' "$D/run.log" | head -12
fi

# --- EXIF orientation-6 JPEG accepted --------------------------------------
echo "== EXIF ingest =="
D="$CASE/exif"
new_case "$D"
printf 'mode=collection\ncollection=COLLECT\nkeep=5\n' >"$D/wall.ini"
cp "$ORIENT6_SMALL" "$D/COLLECT/INBOX/orient.jpg"
run_wall "$D" --ingest 'COLLECT\INBOX\orient.jpg'
if [ -f "$D/COLLECT/IMG000.JPG" ] && grep -q 'ingest accept' "$D/run.log"; then
    pass_case "EXIF orientation-6 JPEG accepted into COLLECT"
else
    fail_case "EXIF ingest"
    sed 's/^/       /' "$D/run.log" | head -12
fi

# --- Collection derived from the file path, not cwd/wall.ini ---------------
echo "== path-derived collection =="
D="$CASE/pathderive"
new_case "$D"
mkdir -p "$D/RIGHT/INBOX/REJECT" "$D/WRONG"
printf 'mode=collection\ncollection=WRONG\nkeep=5\n' >"$D/wall.ini"
cp "$VIEWFIX/img.png" "$D/RIGHT/INBOX/photo.png"
run_wall "$D" --ingest 'RIGHT\INBOX\photo.png'
if [ -f "$D/RIGHT/IMG000.PNG" ] && [ ! -f "$D/WRONG/IMG000.PNG" ]; then
    pass_case "worker derives COLLECT from the INBOX path, not cwd wall.ini"
else
    fail_case "path-derived collection"
    sed 's/^/       /' "$D/run.log" | head -12
fi

# --- Spaces in file names --------------------------------------------------
echo "== spaces in names =="
D="$CASE/spaces"
new_case "$D"
printf 'mode=collection\ncollection=COLLECT\nkeep=5\n' >"$D/wall.ini"
cp "$VIEWFIX/img.png" "$D/COLLECT/INBOX/space photo.png"
run_wall "$D" --ingest 'COLLECT\INBOX\space photo.png'
if [ -f "$D/COLLECT/IMG000.PNG" ] && grep -q 'ingest accept' "$D/run.log"; then
    pass_case "quoted name with a space is accepted"
else
    fail_case "space name ingest"
    sed 's/^/       /' "$D/run.log" | head -12
fi

# --- Move failure must not change the desktop ------------------------------
echo "== move failure =="
D="$CASE/movefail"
new_case "$D"
printf 'mode=collection\ncollection=COLLECT\nkeep=5\n' >"$D/wall.ini"
mkdir -p "$D/COLLECT/IMG000.PNG"
cp "$VIEWFIX/img.png" "$D/COLLECT/INBOX/move.png"
run_wall "$D" --ingest 'COLLECT\INBOX\move.png'
RC=$?
if [ "$RC" -ne 0 ] && grep -q 'ingest move failed' "$D/run.log" \
    && ! grep -q 'wallpaper set' "$D/run.log" \
    && [ -f "$D/COLLECT/INBOX/move.png" ]; then
    pass_case "move failure: old wallpaper kept (no setWallpaper), original retained"
else
    fail_case "move failure order (rc=$RC)"
    sed 's/^/       /' "$D/run.log" | head -20
fi

# --- Manifest save failure must not change the desktop ---------------------
echo "== manifest failure =="
D="$CASE/manifestfail"
new_case "$D"
printf 'mode=collection\ncollection=COLLECT\nkeep=5\n' >"$D/wall.ini"
cp "$VIEWFIX/img.png" "$D/COLLECT/INBOX/first.png"
run_wall "$D" --ingest 'COLLECT\INBOX\first.png'
rm -f "$D/COLLECT/MANIFEST.bk"
mkdir -p "$D/COLLECT/MANIFEST.bk"
cp "$VIEWFIX/img.jpg" "$D/COLLECT/INBOX/second.jpg"
run_wall "$D" --ingest 'COLLECT\INBOX\second.jpg'
RC=$?
SLOTS="$(slot_count "$D/COLLECT/MANIFEST.INI")"
if [ "$RC" -ne 0 ] && grep -q 'manifest unreadable' "$D/run.log" \
    && ! grep -q 'wallpaper set' "$D/run.log" \
    && [ -f "$D/COLLECT/INBOX/second.jpg" ] && [ "$SLOTS" = "1" ] \
    && [ ! -f "$D/COLLECT/IMG001.JPG" ]; then
    pass_case "manifest save failure: old wallpaper kept, move rolled back"
else
    fail_case "manifest failure order (rc=$RC slots=$SLOTS)"
    sed 's/^/       /' "$D/run.log" | head -20
fi

# --- Resident 5 s poll: detached, crash isolation, names -------------------
echo "== resident poll =="
D="$CASE/poll"
rm -rf "$D"
mkdir -p "$D/COLLECT/INBOX/REJECT" "$D/STATE" "$D/OUTBOX"
cp "$RES_EXE" "$D/z98res.exe"
cp "$OUT/fake_z98wall.exe" "$D/z98wall.exe"
printf 'mode=collection\ncollection=COLLECT\nkeep=5\n' >"$D/wall.ini"
printf '[resident]\nautostart=0\nstate_dir=STATE\nlan_ip=\n\n[drop]\nhost=127.0.0.1\nport=%s\ninbox=INBOX\noutbox=OUTBOX\nmax_file_mb=32\nmax_conn=4\n\n[shot]\noutdir=OUTBOX\ndelay=0\ncursor=0\n' \
    "$((21000 + ($$ % 1000)))" >"$D/resident.ini"
printf 'x' >"$D/COLLECT/INBOX/crash.jpg"
printf 'y' >"$D/COLLECT/INBOX/space name.jpg"
LONGNAME="$(printf '%0100d' 0 | tr '0' 'L')"
printf 'z' >"$D/COLLECT/INBOX/$LONGNAME"
CALLS="$D/z98wall.exe.calls.log"
RESLOG="$D/resident.log"
( cd "$D" && exec wine z98res.exe ) >"$D/app.log" 2>&1 &
APP_PID=$!
if wait_grep "$CALLS" 'arg1=--ingest .*crash\.jpg' 140 \
    && wait_grep "$CALLS" 'arg1=--ingest .*space name\.jpg' 140; then
    pass_case "detached 5 s poll spawned one worker per file across ticks"
else
    fail_case "resident did not spawn ingest workers (see $CALLS, $RESLOG)"
    sed 's/^/       /' "$D/app.log" | head -20
fi
if [ -f "$D/COLLECT/INBOX/REJECT/INGEST.BAD" ] \
    && grep -q 'ingest reject name' "$RESLOG"; then
    pass_case "over-long name rejected to REJECT, no silent retry"
else
    fail_case "over-long name was not rejected"
fi
if grep -Fq 'WORK\space name.jpg' "$CALLS"; then
    pass_case "absolute quoted WORK path preserves the space in argv"
else
    fail_case "space name argv missing (see $CALLS)"
    sed 's/^/       /' "$CALLS" 2>/dev/null | head -12
fi
if wait_grep "$RESLOG" '^ingest exit 0$' 100; then
    :
fi
if kill -0 "$APP_PID" >/dev/null 2>&1; then
    pass_case "resident kept running after the crashed worker"
else
    fail_case "resident exited after the crashed worker"
fi
stop_app
if wait_grep "$RESLOG" '^ingest exit 7$' 40 \
    && wait_grep "$RESLOG" '^ingest exit 0$' 40; then
    pass_case "worker crash isolated: exit 7 logged, next worker ran, resident alive"
else
    fail_case "worker crash isolation (see $RESLOG)"
    sed 's/^/       /' "$RESLOG" 2>/dev/null | head -24
fi
INGESTS="$(grep -c 'arg1=--ingest' "$CALLS" 2>/dev/null || true)"
TICKS="$(grep -c '^ingest timer 5000$' "$RESLOG" 2>/dev/null || true)"
if [ "$INGESTS" = "2" ] && [ "$TICKS" -ge "$INGESTS" ]; then
    pass_case "one detached worker per 5 s tick, no duplicate (2 workers, $TICKS ticks)"
else
    fail_case "poll/timer count (ingests=$INGESTS ticks=$TICKS)"
fi
if grep -Fq 'ingest ready' "$RESLOG"; then
    pass_case "resident created COLLECT/INBOX, WORK, and REJECT"
else
    fail_case "ingest init did not log ready"
fi

# --- Slow/hung worker: nonblocking, no duplicate dispatch ------------------
echo "== slow worker =="
D="$CASE/slow"
rm -rf "$D"
mkdir -p "$D/COLLECT/INBOX/REJECT" "$D/STATE" "$D/OUTBOX"
cp "$RES_EXE" "$D/z98res.exe"
cp "$OUT/fake_z98wall.exe" "$D/z98wall.exe"
printf 'mode=collection\ncollection=COLLECT\nkeep=5\n' >"$D/wall.ini"
printf '[resident]\nautostart=0\nstate_dir=STATE\nlan_ip=\n\n[drop]\nhost=127.0.0.1\nport=%s\ninbox=INBOX\noutbox=OUTBOX\nmax_file_mb=32\nmax_conn=4\n\n[shot]\noutdir=OUTBOX\ndelay=0\ncursor=0\n' \
    "$((22000 + ($$ % 1000)))" >"$D/resident.ini"
printf 's' >"$D/COLLECT/INBOX/slow.png"
CALLS="$D/z98wall.exe.calls.log"
RESLOG="$D/resident.log"
( cd "$D" && exec wine z98res.exe ) >"$D/app.log" 2>&1 &
APP_PID=$!
if wait_grep "$CALLS" 'arg1=--ingest .*slow\.png' 100; then
    pass_case "slow worker started"
else
    fail_case "slow worker did not start"
fi
if wait_grep "$RESLOG" '^ingest busy$' 120; then
    pass_case "next 5 s tick logged busy while the slow worker ran"
else
    fail_case "resident did not log ingest busy"
    sed 's/^/       /' "$RESLOG" 2>/dev/null | head -20
fi
SLOW_CALLS="$(grep -c 'arg1=--ingest' "$CALLS" 2>/dev/null || true)"
if [ "$SLOW_CALLS" = "1" ] && kill -0 "$APP_PID" >/dev/null 2>&1; then
    pass_case "no duplicate dispatch and resident stayed responsive"
else
    fail_case "slow worker duplicate/responsiveness (calls=$SLOW_CALLS)"
fi
stop_app

# --- Writable base != exe dir: absolute base path, correct cwd -------------
echo "== base fallback =="
D="$CASE/fallback"
ro="$D/ro"
rm -rf "$D"
mkdir -p "$ro"
cp "$RES_EXE" "$ro/z98res.exe"
cp "$OUT/fake_z98wall.exe" "$ro/z98wall.exe"
mkdir -p "$ro/Z98WTEST.TMP"
WINBASE="$(WINEPREFIX="$WINEPREFIX" WINEARCH=win32 WINEDEBUG=-all \
    wine cmd /c echo %TEMP% 2>/dev/null | tr -d '\r\n')"
base="$(winepath -u "$WINBASE" 2>/dev/null)"
CALLS="$ro/z98wall.exe.calls.log"
if [ -n "$WINBASE" ] && [ -n "$base" ] && [ -d "$base" ]; then
    rm -rf "$base/COLLECT" "$base/STATE" "$base/OUTBOX" \
        "$base/resident.ini" "$base/wall.ini" "$base/resident.log"
    mkdir -p "$base/COLLECT/INBOX/REJECT" "$base/STATE" "$base/OUTBOX"
    printf 'mode=collection\ncollection=COLLECT\nkeep=5\n' >"$base/wall.ini"
    printf '[resident]\nautostart=0\nstate_dir=STATE\nlan_ip=\n\n[drop]\nhost=127.0.0.1\nport=%s\ninbox=INBOX\noutbox=OUTBOX\nmax_file_mb=32\nmax_conn=4\n\n[shot]\noutdir=OUTBOX\ndelay=0\ncursor=0\n' \
        "$((23000 + ($$ % 1000)))" >"$base/resident.ini"
    printf 'f' >"$base/COLLECT/INBOX/fallback.png"
    RESLOG="$base/resident.log"
    ( cd "$ro" && exec wine z98res.exe ) >"$ro/app.log" 2>&1 &
    APP_PID=$!
    if wait_grep "$CALLS" 'arg1=--ingest .*fallback\.png' 120; then
        pass_case "fallback base poll found the collection in the writable TEMP base"
    else
        fail_case "fallback base did not poll (see $ro/app.log, $RESLOG)"
        sed 's/^/       /' "$ro/app.log" | head -20
    fi
    if grep -Fq "cwd=$WINBASE" "$CALLS" \
        && grep -Fq "arg2=$WINBASE\\COLLECT\\INBOX\\WORK\\fallback.png" "$CALLS"; then
        pass_case "worker cwd and absolute WORK path both use the writable base"
    else
        fail_case "worker used the wrong base/cwd (WINBASE=$WINBASE)"
        sed 's/^/       /' "$CALLS" 2>/dev/null | head -12
    fi
    if [ -d "$base/COLLECT/INBOX/WORK" ] && grep -Fq 'ingest ready' "$RESLOG"; then
        pass_case "poller created COLLECT/INBOX/WORK under the writable base"
    else
        fail_case "writable-base ingest dirs missing"
    fi
    stop_app
else
    fail_case "could not resolve the Wine TEMP fallback base"
fi

pending_case "real Win98 tray/menu and wall-clock 5 s polling"
pending_case "real-hardware ntfy delivery over TLS"

finish
