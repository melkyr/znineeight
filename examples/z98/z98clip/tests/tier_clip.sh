#!/bin/sh
# tier_clip.sh -- focused gate for examples/z98/z98clip (P5-M4C Task 13).
#
# Windows/Wine evidence only; never a hardware PASS. Checks:
#   - no-CRT cross-build of $OUT/z98clip.exe with the Win9x libraries;
#   - the closed-world 9x import gate;
#   - source assertions: std_shell_clip.filterText is consumed with no local
#     duplicate, default clip_ttl=300 / max 3600, clip_enabled default-off,
#     the resident tray tip, the detached z98res "Share clipboard" entry, and
#     a single resident pump (pollQrWindow + PeekMessage, no GetMessageA,
#     resident.run, or gfxPxWaitEvent);
#   - Wine route/auth: missing and mismatched token -> 403; GET /clip renders
#     the textarea; POST /clip sets the real OS clipboard; a following GET
#     reads it back; only ANSI bytes survive; the 32 KiB cap holds;
#     non-/clip paths are 404 and a path-like POST body is clipboard text, not
#     a file read; the tray tip is logged;
#   - a QR window opens for a short URL and a 1-bit BMP URL-text fallback is
#     written when the URL exceeds the 134-byte QR cap;
#   - OpenClipboard busy: a real window holder makes GET report busy and POST
#     return 503; after release GET reads the pre-held text;
#   - clip_ttl=1 expires, logs `z98clip: ttl expired`, and closes the port;
#   - default-off writes no state/log and opens no listener.
#
# Real Win98 tray/menu, QR scan, clipboard/shell-open, and TTL wall-clock
# remain PENDING; Wine is evidence only, never a hardware PASS.
#
# Env: ZIG  seed-built zig1_5_clean v173 (default /tmp/p5m4c_work/zig1_5_clean)
#      OUT  scratch dir (default /tmp/p5m4c_clip)

set -u

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
ROOT="$(cd "$APP_DIR/../../.." && pwd)"
ZIG="${ZIG:-/tmp/p5m4c_work/zig1_5_clean}"
OUT="${OUT:-/tmp/p5m4c_clip}"
ENTRY="examples/z98/z98clip/main.zig"
EXE="$OUT/z98clip.exe"
CROSS="$ROOT/scripts/win32_cross/cross_nocrt.sh"
CHECK="$ROOT/scripts/win32_cross/check_win9x_imports.sh"
WINEPREFIX="${WINEPREFIX:-$OUT/wineprefix}"
CASE="$OUT/case"
export WINEPREFIX
export WINEARCH=win32
export WINEDEBUG="${WINEDEBUG:--all}"

PASSES=0
FAILS=0
PENDINGS=0
APP_PID=""
HOLD_PID=""
XVFB_PID=""
DISPLAY_NUM=""

pass_case() { echo "ok   - $1"; PASSES=$((PASSES + 1)); }
fail_case() { echo "FAIL - $1"; FAILS=$((FAILS + 1)); }
pending_case() { echo "PENDING - $1"; PENDINGS=$((PENDINGS + 1)); }

stop_app() {
    if [ -n "$APP_PID" ]; then
        kill "$APP_PID" >/dev/null 2>&1 || true
        wait "$APP_PID" >/dev/null 2>&1 || true
        APP_PID=""
    fi
    if [ -n "$HOLD_PID" ]; then
        kill "$HOLD_PID" >/dev/null 2>&1 || true
        wait "$HOLD_PID" >/dev/null 2>&1 || true
        HOLD_PID=""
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
    echo "== tier_clip summary: $PASSES passed, $FAILS failed, $PENDINGS pending =="
    if [ "$FAILS" -ne 0 ]; then
        echo "TIER_CLIP FAIL"
        exit 1
    fi
    echo "TIER_CLIP PASS"
    exit 0
}

wait_file() {
    f=$1
    n=$2
    i=0
    while [ "$i" -lt "$n" ]; do
        if [ -f "$f" ]; then return 0; fi
        sleep 0.2
        i=$((i + 1))
    done
    return 1
}

wait_grep() {
    f=$1
    pat=$2
    n=$3
    i=0
    while [ "$i" -lt "$n" ]; do
        if [ -f "$f" ] && grep -Eq "$pat" "$f" 2>/dev/null; then return 0; fi
        sleep 0.2
        i=$((i + 1))
    done
    return 1
}

wait_exit() {
    p=$1
    n=$2
    i=0
    while [ "$i" -lt "$n" ]; do
        if ! kill -0 "$p" >/dev/null 2>&1; then return 0; fi
        sleep 0.2
        i=$((i + 1))
    done
    return 1
}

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

if [ ! -x "$ZIG" ]; then
    echo "FAIL: compiler not found: $ZIG"
    echo "      build it from seed v173: bash scripts/seed/build_from_seed.sh release/seed/zig1-seed.tgz /tmp/p5m4c_work"
    exit 1
fi
for tool in i686-w64-mingw32-gcc i686-w64-mingw32-objdump file timeout wine wineserver winepath Xvfb curl awk grep sed wc od tr; do
    if ! command -v "$tool" >/dev/null 2>&1; then
        echo "FAIL: required host tool not found: $tool"
        exit 1
    fi
done

rm -rf "$OUT"
mkdir -p "$OUT/case"
cd "$ROOT" || exit 1

# --- Build the no-CRT Win9x executable -------------------------------------
echo "== no-CRT cross-build =="
BUILD_LOG="$OUT/build.log"
ROOT="$ROOT" DUMP_TARGET=-osw \
    EXTRA_LIBS="-lwsock32 -luser32 -lshell32 -ladvapi32 -lgdi32" \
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

# --- Import check ----------------------------------------------------------
echo "== import gate =="
if bash "$CHECK" "$EXE" 9x >"$OUT/imports.log" 2>&1; then
    pass_case "check_win9x_imports.sh 9x PASS"
else
    fail_case "import gate failed (see $OUT/imports.log)"
    sed 's/^/       /' "$OUT/imports.log" | head -30
fi
sed 's/^/       /' "$OUT/imports.log"

# --- Source assertions -----------------------------------------------------
echo "== source assertions =="
CLIP_SRC="$APP_DIR/clip.zig"
MAIN_SRC="$APP_DIR/main.zig"
RES_SRC="$OUT/z98res_src.txt"
cat "$ROOT/examples/z98/z98res/main.zig" \
    "$ROOT/examples/z98/z98res/config.zig" \
    "$ROOT/examples/z98/z98res/menu.zig" \
    "$ROOT/examples/z98/z98res/qr.zig" \
    "$ROOT/examples/z98/z98res/ingest.zig" \
    "$ROOT/examples/z98/z98res/supervision.zig" >"$RES_SRC"
if grep -Fq 'std_shell_clip.zig' "$CLIP_SRC" \
    && grep -Fq '.filterText' "$CLIP_SRC" \
    && ! grep -Fq 'fn filterText' "$CLIP_SRC" \
    && ! grep -Fq 'fn filterText' "$MAIN_SRC"; then
    pass_case "clip.zig imports std_shell_clip.filterText with no local duplicate"
else
    fail_case "std_shell_clip.filterText reuse/duplicate check failed"
fi
if grep -Fq 'DEFAULT_TTL_SEC: u32 = 300' "$CLIP_SRC" \
    && grep -Fq 'HARD_MAX_TTL_SEC: u32 = 3600' "$CLIP_SRC"; then
    pass_case "clip_ttl defaults to 300 s with a 3600 s cap"
else
    fail_case "clip_ttl default/cap literals missing"
fi
if grep -Fq 'clip_enabled' "$CLIP_SRC" \
    && grep -Fq 'e.enabled = false' "$CLIP_SRC"; then
    pass_case "clip_enabled default-off config present"
else
    fail_case "clip_enabled default-off config missing"
fi
if grep -Fq 'resident.trayTip' "$MAIN_SRC" \
    && grep -Fq 'clipboard sharing active' "$MAIN_SRC" \
    && grep -Fq 'z98clip: tray tip' "$MAIN_SRC"; then
    pass_case "visible tray-tip indicator is requested and logged"
else
    fail_case "tray-tip indicator missing"
fi
LOOP_BLOCK="$(grep -A10 '^fn runMessageLoop' "$MAIN_SRC" 2>/dev/null)"
case "$LOOP_BLOCK" in
    *"resident.pollQrWindow(r);"*"while (PeekMessageA"*) LOOP_ORDER=0 ;;
    *) LOOP_ORDER=1 ;;
esac
if [ "$LOOP_ORDER" -eq 0 ] \
    && grep -Fq 'MsgWaitForMultipleObjectsEx' "$MAIN_SRC" \
    && ! grep -Fq 'gfxPxWaitEvent(' "$MAIN_SRC" \
    && ! grep -Fq 'resident.run(' "$MAIN_SRC" \
    && ! grep -Fq 'GetMessageA(' "$MAIN_SRC"; then
    pass_case "single resident pump: pollQrWindow before PeekMessage, no second pump"
else
    fail_case "resident pump structure/order missing"
fi
if grep -Fq 'ID_CLIP' "$RES_SRC" \
    && grep -Fq 'Share clipboard' "$RES_SRC" \
    && grep -Fq 'z98clip.exe' "$RES_SRC" \
    && grep -Fq 'LaunchMode.spawn_detached' "$RES_SRC"; then
    pass_case "z98res has the detached Share clipboard menu entry"
else
    fail_case "z98res detached Share clipboard entry missing"
fi
if ! grep -Eq 'z98drop\.exe|--qr' "$RES_SRC"; then
    pass_case "z98res does not reference z98drop"
else
    fail_case "z98res references z98drop"
fi

# --- Test helpers ----------------------------------------------------------
echo "== test helpers =="
cat >"$OUT/readclip.c" <<'C'
#include <windows.h>
#include <stdio.h>
#include <string.h>

int main(void) {
    HANDLE h;
    char *p;
    DWORD n;
    FILE *f;
    if (!OpenClipboard(NULL)) return 2;
    h = GetClipboardData(CF_TEXT);
    if (!h) { CloseClipboard(); return 3; }
    p = (char *)GlobalLock(h);
    if (!p) { CloseClipboard(); return 4; }
    n = (DWORD)strlen(p);
    f = fopen("readclip.out", "wb");
    if (!f) { GlobalUnlock(h); CloseClipboard(); return 5; }
    if (n) fwrite(p, 1, n, f);
    fclose(f);
    GlobalUnlock(h);
    CloseClipboard();
    return 0;
}
C
cat >"$OUT/holdclip.c" <<'C'
#include <windows.h>
#include <string.h>

static LRESULT CALLBACK WndProc(HWND h, UINT m, WPARAM w, LPARAM l) {
    return DefWindowProcA(h, m, w, l);
}

int main(void) {
    WNDCLASSA wc;
    HWND h;
    int i;
    memset(&wc, 0, sizeof wc);
    wc.lpfnWndProc = WndProc;
    wc.hInstance = GetModuleHandleA(NULL);
    wc.lpszClassName = "Z98ClipHold";
    RegisterClassA(&wc);
    h = CreateWindowExA(0, "Z98ClipHold", "", 0, 0, 0, 0, 0,
                        NULL, NULL, wc.hInstance, NULL);
    if (!h) return 2;
    for (i = 0; i < 100; i++) {
        if (OpenClipboard(h)) break;
        Sleep(100);
    }
    if (i == 100) return 3;
    Sleep(8000);
    CloseClipboard();
    DestroyWindow(h);
    return 0;
}
C
if ! i686-w64-mingw32-gcc -O2 -o "$OUT/readclip.exe" "$OUT/readclip.c" >"$OUT/readclip.log" 2>&1; then
    fail_case "readclip helper build (see $OUT/readclip.log)"
    finish
fi
if ! i686-w64-mingw32-gcc -O2 -o "$OUT/holdclip.exe" "$OUT/holdclip.c" >"$OUT/holdclip.log" 2>&1; then
    fail_case "holdclip helper build (see $OUT/holdclip.log)"
    finish
fi
pass_case "clipboard test helpers built"

# --- Xvfb / Wine setup -----------------------------------------------------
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

write_ini() {
    dir=$1
    port=$2
    ttl=$3
    enabled=$4
    host=$5
    cat >"$dir/resident.ini" <<EOF
[resident]
autostart=0
state_dir=STATE
lan_ip=

[clip]
clip_enabled=$enabled
clip_ttl=$ttl
host=$host
port=$port
EOF
}

reset_case() {
    stop_app
    rm -rf "$CASE"
    mkdir -p "$CASE"
    cp "$EXE" "$CASE/z98clip.exe"
    cp "$OUT/readclip.exe" "$CASE/readclip.exe"
    cp "$OUT/holdclip.exe" "$CASE/holdclip.exe"
}

start_app() {
    dir=$1
    ( cd "$dir" || exit 1; exec wine z98clip.exe ) >"$dir/run.log" 2>&1 &
    APP_PID=$!
}

read_clip() {
    dir=$1
    out=$2
    rm -f "$dir/readclip.out"
    ( cd "$dir" && wine readclip.exe ) >/dev/null 2>"$dir/readclip.err"
    if [ -f "$dir/readclip.out" ]; then
        cp "$dir/readclip.out" "$out"
    else
        : >"$out"
    fi
}

port_base=$((22000 + ($$ % 800)))

# --- Default off -----------------------------------------------------------
echo "== default off =="
reset_case
write_ini "$CASE" $((port_base + 7)) 300 0 ""
( cd "$CASE" && exec timeout 30 wine z98clip.exe ) >"$CASE/off.log" 2>&1
OFF_RC=$?
if [ "$OFF_RC" -eq 0 ] && [ ! -f "$CASE/clip.state" ] && [ ! -f "$CASE/clip.log" ]; then
    pass_case "clip_enabled=0 exits 0 with no listener/state/log"
else
    fail_case "default-off behavior (rc=$OFF_RC; see $CASE/off.log)"
    ls -la "$CASE" | sed 's/^/       /'
fi

# --- Long-URL BMP fallback -------------------------------------------------
echo "== >134 URL BMP fallback =="
reset_case
LONGHOST="$(awk 'BEGIN{for(i=0;i<120;i++)printf "a"}')"
LONG_PORT=$((port_base + 6))
write_ini "$CASE" "$LONG_PORT" 30 1 "$LONGHOST"
start_app "$CASE"
if wait_file "$CASE/clip.state" 150 && wait_grep "$CASE/clip.log" '^z98clip: listening on port ' 150; then
    pass_case "long-host z98clip started on port $LONG_PORT"
else
    fail_case "long-host z98clip did not start (see $CASE/clip.log)"
fi
if wait_grep "$CASE/clip.log" '^z98clip: qr url too long$' 150 \
    && wait_file "$CASE/z98clip-qr.bmp" 150; then
    pass_case ">134 URL selected the BMP fallback"
else
    fail_case ">134 URL fallback did not run (see $CASE/clip.log)"
fi
BMPF="$CASE/z98clip-qr.bmp"
if [ -f "$BMPF" ] \
    && [ "$(read_u8 "$BMPF" 0)" = "66" ] && [ "$(read_u8 "$BMPF" 1)" = "77" ] \
    && [ "$(read_u32 "$BMPF" 14)" = "40" ] \
    && [ "$(read_u16 "$BMPF" 28)" = "1" ] \
    && [ "$(read_u32 "$BMPF" 30)" = "0" ] \
    && [ "$(read_u32 "$BMPF" 22)" = "16" ]; then
    W=$(read_u32 "$BMPF" 18)
    if [ "$W" -gt 196 ]; then
        pass_case "fallback is a 1-bit URL-text BMP (${W}x16)"
    else
        fail_case "fallback width too small (${W}x16)"
    fi
else
    fail_case "fallback BMP header invalid"
fi
stop_app

# --- Functional server -----------------------------------------------------
echo "== routes, token, GET/POST =="
reset_case
PORT=$((port_base + 0))
write_ini "$CASE" "$PORT" 120 1 "127.0.0.1"
start_app "$CASE"
STARTED=0
i=0
while [ "$i" -lt 150 ]; do
    if [ -f "$CASE/clip.state" ] \
        && grep -q '^z98clip: listening on port ' "$CASE/clip.log" 2>/dev/null; then
        STARTED=1
        break
    fi
    if ! kill -0 "$APP_PID" >/dev/null 2>&1; then break; fi
    sleep 0.2
    i=$((i + 1))
done
if [ "$STARTED" -eq 1 ]; then
    pass_case "z98clip listening on port $PORT"
else
    fail_case "z98clip did not listen (see $CASE/clip.log and $CASE/run.log)"
    finish
fi

TOKEN="$(sed -n 's/^token=//p' "$CASE/clip.state" | head -1)"
if [ "${#TOKEN}" -eq 22 ] && printf '%s' "$TOKEN" | grep -Eq '^[A-Za-z0-9_-]{22}$'; then
    pass_case "clip.state token is 22-char Base64url ($TOKEN)"
else
    fail_case "bad token in clip.state: '${TOKEN}'"
fi
BASE_URL="http://127.0.0.1:$PORT"

CODE="$(curl --max-time 10 -sS -o "$CASE/page.html" -w '%{http_code}' "$BASE_URL/clip?t=$TOKEN")"
if [ "$CODE" = "200" ] && grep -Fq '<textarea name="text"' "$CASE/page.html"; then
    pass_case "GET /clip renders the textarea page"
else
    fail_case "GET /clip (code=$CODE)"
fi

CODE="$(curl --max-time 10 -sS -o "$CASE/missing.txt" -w '%{http_code}' "$BASE_URL/clip")"
if [ "$CODE" = "403" ]; then
    pass_case "missing token -> 403"
else
    fail_case "missing token (code=$CODE, want 403)"
fi

FIRST="$(printf '%s' "$TOKEN" | cut -c1)"
REST="$(printf '%s' "$TOKEN" | cut -c2-)"
case "$FIRST" in
    A) ALT="B" ;;
    *) ALT="A" ;;
esac
MISMATCH="$ALT$REST"
CODE="$(curl --max-time 10 -sS -o "$CASE/mismatch.txt" -w '%{http_code}' "$BASE_URL/clip?t=$MISMATCH")"
if [ "$CODE" = "403" ]; then
    pass_case "one-char token mismatch -> 403"
else
    fail_case "token mismatch (code=$CODE, want 403)"
fi

printf 'hello clip\n' >"$CASE/set.txt"
CODE="$(curl --max-time 15 -sS -o "$CASE/post.html" -w '%{http_code}' \
    --data-binary @"$CASE/set.txt" "$BASE_URL/clip?t=$TOKEN")"
if [ "$CODE" = "200" ]; then
    pass_case "POST /clip accepted the clipboard text"
else
    fail_case "POST /clip (code=$CODE)"
fi
read_clip "$CASE" "$CASE/got1.bin"
if cmp -s "$CASE/set.txt" "$CASE/got1.bin"; then
    pass_case "POST stored the exact clipboard text"
else
    fail_case "POST clipboard mismatch (see $CASE/got1.bin)"
fi
CODE="$(curl --max-time 10 -sS -o "$CASE/read.html" -w '%{http_code}' "$BASE_URL/clip?t=$TOKEN")"
if [ "$CODE" = "200" ] && grep -Fq 'hello clip' "$CASE/read.html"; then
    pass_case "GET reads the stored clipboard back"
else
    fail_case "GET after POST (code=$CODE)"
fi

# ANSI filter: control and high-bit bytes are dropped.
printf 'A\001B\002C\177D\200E' >"$CASE/ansi.txt"
curl --max-time 15 -sS -o /dev/null --data-binary @"$CASE/ansi.txt" "$BASE_URL/clip?t=$TOKEN"
read_clip "$CASE" "$CASE/got_ansi.bin"
printf 'ABCDE' >"$CASE/ansi_want.bin"
if cmp -s "$CASE/ansi_want.bin" "$CASE/got_ansi.bin"; then
    pass_case "ANSI filter drops control/high-bit bytes"
else
    fail_case "ANSI filter mismatch (see $CASE/got_ansi.bin)"
fi

# 32 KiB cap.
awk 'BEGIN{for(i=0;i<40000;i++)printf "X"}' >"$CASE/big.txt"
CODE="$(curl --max-time 20 -sS -o /dev/null -w '%{http_code}' \
    --data-binary @"$CASE/big.txt" "$BASE_URL/clip?t=$TOKEN")"
read_clip "$CASE" "$CASE/got_big.bin"
BIG_LEN="$(wc -c <"$CASE/got_big.bin" | tr -d ' ')"
if [ "$CODE" = "200" ] && [ "$BIG_LEN" = "32768" ]; then
    pass_case "32 KiB cap stores exactly 32768 bytes"
else
    fail_case "32 KiB cap (code=$CODE len=${BIG_LEN:-<none>})"
fi

# Only /clip exists; a path-like POST body is text, never a file read.
CODE="$(curl --max-time 10 -sS --path-as-is -o /dev/null -w '%{http_code}' \
    "$BASE_URL/clip/../../WINDOWS/WIN.INI?t=$TOKEN")"
if [ "$CODE" = "404" ]; then
    pass_case "path traversal-style route -> 404"
else
    fail_case "path-like route (code=$CODE, want 404)"
fi
CODE="$(curl --max-time 10 -sS -o /dev/null -w '%{http_code}' "$BASE_URL/file?t=$TOKEN")"
if [ "$CODE" = "404" ]; then
    pass_case "unknown route -> 404"
else
    fail_case "unknown route (code=$CODE, want 404)"
fi
printf 'C:\\WINDOWS\\WIN.INI' >"$CASE/pathbody.txt"
curl --max-time 15 -sS -o /dev/null --data-binary @"$CASE/pathbody.txt" "$BASE_URL/clip?t=$TOKEN"
read_clip "$CASE" "$CASE/got_path.bin"
if cmp -s "$CASE/pathbody.txt" "$CASE/got_path.bin"; then
    pass_case "path-like POST body stored as clipboard text (no file read)"
else
    fail_case "path-like POST body was not stored as text"
fi

if grep -Fq 'z98clip: tray tip' "$CASE/clip.log" 2>/dev/null; then
    pass_case "visible tray-tip indicator logged"
else
    fail_case "tray-tip indicator not logged (see $CASE/clip.log)"
fi
if grep -Fq 'z98clip: qr window' "$CASE/clip.log" 2>/dev/null; then
    pass_case "short URL opened the QR window"
else
    fail_case "QR window path not logged (see $CASE/clip.log)"
fi

# --- OpenClipboard busy path ----------------------------------------------
echo "== OpenClipboard busy path =="
printf 'busy probe' >"$CASE/busyprobe.txt"
curl --max-time 15 -sS -o /dev/null --data-binary @"$CASE/busyprobe.txt" "$BASE_URL/clip?t=$TOKEN"
( cd "$CASE" && exec wine holdclip.exe ) >"$CASE/hold.log" 2>&1 &
HOLD_PID=$!
BUSY_GOT=0
i=0
while [ "$i" -lt 100 ]; do
    CODE="$(curl --max-time 3 -sS -o "$CASE/busy.html" -w '%{http_code}' "$BASE_URL/clip?t=$TOKEN" 2>/dev/null)"
    if [ "$CODE" = "200" ] && grep -Fq 'Clipboard busy' "$CASE/busy.html"; then
        BUSY_GOT=1
        break
    fi
    sleep 0.2
    i=$((i + 1))
done
if [ "$BUSY_GOT" -eq 1 ]; then
    pass_case "GET reports clipboard busy while another window holds it"
else
    fail_case "GET never reported clipboard busy (see $CASE/busy.html)"
fi
CODE="$(curl --max-time 5 -sS -o "$CASE/busyset.html" -w '%{http_code}' \
    --data-binary @"$CASE/busyprobe.txt" "$BASE_URL/clip?t=$TOKEN" 2>/dev/null)"
if [ "$CODE" = "503" ]; then
    pass_case "POST while clipboard busy -> 503"
else
    fail_case "POST while busy (code=$CODE, want 503)"
fi
wait "$HOLD_PID" >/dev/null 2>&1 || true
HOLD_PID=""
RELEASED=0
i=0
while [ "$i" -lt 60 ]; do
    read_clip "$CASE" "$CASE/got_release.bin"
    if cmp -s "$CASE/busyprobe.txt" "$CASE/got_release.bin"; then
        RELEASED=1
        break
    fi
    sleep 0.2
    i=$((i + 1))
done
if [ "$RELEASED" -eq 1 ]; then
    pass_case "clipboard readable again after release"
else
    fail_case "clipboard not readable after release (see $CASE/got_release.bin)"
fi
stop_app

# --- TTL expiry ------------------------------------------------------------
echo "== TTL expiry =="
reset_case
TTL_PORT=$((port_base + 1))
write_ini "$CASE" "$TTL_PORT" 1 1 "127.0.0.1"
start_app "$CASE"
TTL_STARTED=0
i=0
while [ "$i" -lt 100 ]; do
    if [ -f "$CASE/clip.log" ] && grep -q '^z98clip: listening on port ' "$CASE/clip.log" 2>/dev/null; then
        TTL_STARTED=1
        break
    fi
    if ! kill -0 "$APP_PID" >/dev/null 2>&1; then break; fi
    sleep 0.2
    i=$((i + 1))
done
if [ "$TTL_STARTED" -eq 1 ]; then
    pass_case "clip_ttl=1 server started"
else
    fail_case "clip_ttl=1 server did not start (see $CASE/clip.log)"
fi
if wait_exit "$APP_PID" 100; then
    pass_case "clip_ttl=1 expired and exited"
    APP_PID=""
else
    fail_case "clip_ttl=1 did not exit"
fi
if grep -Fq 'z98clip: ttl expired' "$CASE/clip.log" 2>/dev/null; then
    pass_case "TTL expiry logged"
else
    fail_case "TTL expiry not logged (see $CASE/clip.log)"
fi
CODE="$(curl --max-time 2 -sS -o /dev/null -w '%{http_code}' "http://127.0.0.1:$TTL_PORT/clip?t=x" 2>/dev/null || true)"
if [ "$CODE" = "000" ] || [ -z "$CODE" ]; then
    pass_case "TTL expiry closed the listener"
else
    fail_case "listener still answered after TTL (code=$CODE)"
fi
wineserver -k >/dev/null 2>&1 || true

pending_case "Win98 tray icon and menu visibility"
pending_case "Win98 real phone QR scan and clipboard paste"
pending_case "Win98 real 300 s wall-clock TTL"
pending_case "Win98 detach/restart lifecycle from z98res"

finish
