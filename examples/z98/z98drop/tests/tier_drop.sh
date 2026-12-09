#!/bin/sh
# tier_drop.sh -- focused gate for examples/z98/z98drop (P5-M2 Task 12).
#
# Windows-only app gate:
#   - no-CRT cross-build of $OUT/z98drop.exe with the Win9x libraries;
#   - the closed-world 9x import gate;
#   - Wine + curl route/auth/upload/traversal/concurrency/list/download smoke;
#   - source/objdump checks: --qr uses resident.open/run + pollQrWindow, the
#     headless path keeps openTest, LAN selection uses std_net.lanAddress, and
#     the 16 KiB body locals are GPA-backed;
#   - Wine --qr: a 53-byte token URL opens the window; a 54-byte long-host /
#     5-digit-port URL logs the reason and writes z98drop-qr.bmp.
#
# Real Win98 networking, throughput, QR scan, and hardware file integrity
# remain PENDING; Wine is evidence only, never a hardware PASS.
#
# Env: ZIG  seed-built zig1_5_clean (default /tmp/p5m2_std/zig1_5_clean)
#      OUT  scratch dir (default /tmp/p5m2_drop)

set -u

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
ROOT="$(cd "$APP_DIR/../../.." && pwd)"
ZIG="${ZIG:-/tmp/p5m2_std/zig1_5_clean}"
OUT="${OUT:-/tmp/p5m2_drop}"
ENTRY="examples/z98/z98drop/main.zig"
EXE="$OUT/z98drop.exe"
CROSS="$ROOT/scripts/win32_cross/cross_nocrt.sh"
CHECK="$ROOT/scripts/win32_cross/check_win9x_imports.sh"
WINEPREFIX="${WINEPREFIX:-$OUT/wineprefix}"
CASE="$OUT/case"
export WINEPREFIX
export WINEARCH=win32
export WINEDEBUG="${WINEDEBUG:--all}"

# Spec §13 import additions retained as the expected-PENDING fallback.
EXPECTED_NEW="CreateDirectoryA GetCurrentProcessId GlobalAlloc GlobalFree GlobalLock GlobalUnlock GlobalMemoryStatus GetLastError CreateMutexA GetModuleFileNameA GetModuleHandleA LoadIconA LoadCursorA RegisterClassA CreateWindowExA DefWindowProcA DestroyWindow PostQuitMessage GetMessageA TranslateMessage DispatchMessageA SetForegroundWindow PostMessageA CreatePopupMenu AppendMenuA TrackPopupMenu DestroyMenu SetTimer KillTimer GetClientRect GetSystemMetrics GetDC ReleaseDC FindWindowA DrawIconEx GetWindowLongA SetWindowLongA MessageBoxA GetCursorPos Shell_NotifyIconA ShellExecuteA RegCreateKeyExA RegSetValueExA RegOpenKeyExA RegDeleteValueA RegCloseKey CryptAcquireContextA CryptGenRandom CryptReleaseContext BitBlt CreateCompatibleDC CreateDIBSection DeleteDC DeleteObject SelectObject GdiFlush WSAAsyncSelect gethostname"
PASSES=0
FAILS=0
PENDINGS=0
APP_PID=""

pass_case() { echo "ok   - $1"; PASSES=$((PASSES + 1)); }
fail_case() { echo "FAIL - $1"; FAILS=$((FAILS + 1)); }
pending_case() { echo "PENDING - $1"; PENDINGS=$((PENDINGS + 1)); }

expect_fixed() {
    LOG=$1
    LINE=$2
    DESC=$3
    if grep -Fxq "$LINE" "$LOG"; then
        pass_case "$DESC"
    else
        fail_case "$DESC (see $LOG)"
    fi
}

expect_re() {
    LOG=$1
    PAT=$2
    DESC=$3
    if grep -Eq "$PAT" "$LOG"; then
        pass_case "$DESC"
    else
        fail_case "$DESC (see $LOG)"
    fi
}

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
}
trap cleanup EXIT INT TERM

finish() {
    stop_app
    echo
    echo "== tier_drop summary: $PASSES passed, $FAILS failed, $PENDINGS pending =="
    if [ "$FAILS" -ne 0 ]; then
        echo "TIER_DROP FAIL"
        exit 1
    fi
    echo "TIER_DROP PASS"
    exit 0
}

if [ ! -x "$ZIG" ]; then
    echo "FAIL: compiler not found: $ZIG"
    echo "      build it: bash scripts/seed/build_from_seed.sh release/seed/zig1-seed.tgz /tmp/p5m2_std"
    exit 1
fi
for tool in i686-w64-mingw32-gcc i686-w64-mingw32-objdump file timeout wine wineserver xvfb-run curl awk grep wc od; do
    if ! command -v "$tool" >/dev/null 2>&1; then
        echo "FAIL: required host tool not found: $tool"
        exit 1
    fi
done

rm -rf "$OUT"
mkdir -p "$OUT"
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

# --- Import gate -----------------------------------------------------------
echo "== import gate =="
if bash "$CHECK" "$EXE" 9x >"$OUT/imports.log" 2>&1; then
    pass_case "check_win9x_imports.sh 9x PASS"
else
    if grep -q 'FAIL msvcrt.dll' "$OUT/imports.log"; then
        fail_case "import gate imported MSVCRT (see $OUT/imports.log)"
    else
        awk '/^DLL /{dll=$2} /^  FAIL /{print dll " " $2}' \
            "$OUT/imports.log" >"$OUT/import_fail.txt"
        UNEXPECTED=""
        while read -r dll name; do
            [ -n "$dll" ] || continue
            expected=0
            if [ "$name" = "unknown" ]; then
                case "$dll" in
                    SHELL32.DLL|ADVAPI32.DLL) expected=1 ;;
                esac
            else
                case " $EXPECTED_NEW " in
                    *" $name "*) expected=1 ;;
                esac
            fi
            if [ "$expected" -eq 0 ]; then
                UNEXPECTED="$UNEXPECTED $dll:$name"
            fi
        done <"$OUT/import_fail.txt"
        if [ -n "$UNEXPECTED" ] || [ ! -s "$OUT/import_fail.txt" ]; then
            fail_case "import gate has non-Task-14 failures:$UNEXPECTED (see $OUT/imports.log)"
        else
            pending_case "Task 14 import whitelist additions (see $OUT/imports.log)"
        fi
    fi
fi
sed 's/^/       /' "$OUT/imports.log"

# --- Wine/Xvfb setup -------------------------------------------------------
echo "== Wine/Xvfb setup =="
if xvfb-run -a wineboot -i >"$OUT/wineboot.log" 2>&1; then
    pass_case "Wine prefix initialized"
else
    fail_case "wineboot failed (see $OUT/wineboot.log)"
    finish
fi

# Tiny Win32 probe: find the z98drop QR caption and post a real
# WM_KEYDOWN/VK_ESCAPE or WM_LBUTTONDOWN to it, then wait for it to disappear.
cat >"$OUT/probe.c" <<'C'
#include <windows.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static HWND find_qr(void) {
    int i;
    for (i = 0; i < 200; i++) {
        HWND q = FindWindowA(NULL, "z98drop QR");
        if (q) return q;
        Sleep(25);
    }
    return NULL;
}

int main(int argc, char **argv) {
    HWND q;
    int i, tries;
    if (argc < 2) return 2;
    if (strcmp(argv[1], "qr-key") == 0) {
        tries = argc > 2 ? atoi(argv[2]) : 120;
        for (i = 0; i < tries; i++) {
            q = FindWindowA(NULL, "z98drop QR");
            if (q) {
                if (!PostMessageA(q, 0x0100, 0x1B, 0)) return 4;
                printf("posted esc\n");
                return 0;
            }
            Sleep(50);
        }
        printf("qr missing\n");
        return 5;
    }
    if (strcmp(argv[1], "qr-click") == 0) {
        tries = argc > 2 ? atoi(argv[2]) : 120;
        for (i = 0; i < tries; i++) {
            q = FindWindowA(NULL, "z98drop QR");
            if (q) {
                if (!PostMessageA(q, 0x0201, 0, 0)) return 4;
                printf("posted click\n");
                return 0;
            }
            Sleep(50);
        }
        printf("qr missing\n");
        return 5;
    }
    if (strcmp(argv[1], "wait-qr") == 0) {
        tries = argc > 2 ? atoi(argv[2]) : 120;
        if (find_qr()) { printf("qr found\n"); return 0; }
        printf("qr missing\n");
        return 5;
    }
    if (strcmp(argv[1], "wait-qr-gone") == 0) {
        tries = argc > 2 ? atoi(argv[2]) : 120;
        for (i = 0; i < tries; i++) {
            if (!FindWindowA(NULL, "z98drop QR")) {
                printf("qr gone\n");
                return 0;
            }
            Sleep(50);
        }
        printf("qr still open\n");
        return 5;
    }
    return 2;
}
C
PROBE="$OUT/probe.exe"
if ! i686-w64-mingw32-gcc -O2 -o "$PROBE" "$OUT/probe.c" >"$OUT/probe.log" 2>&1; then
    fail_case "probe build (see $OUT/probe.log)"
    finish
fi
pass_case "QR close probe built"

# Start the foreground app on a free-ish port; retry a few neighbours if bind
# failed. The app writes drop.state and the listen log before we probe.
start_app() {
    PORT_TRY=$1
    rm -rf "$CASE"
    mkdir -p "$CASE"
    cp "$EXE" "$CASE/z98drop.exe"
    cat >"$CASE/resident.ini" <<EOF
[drop]
host=
port=$PORT_TRY
inbox=INBOX
outbox=OUTBOX
max_file_mb=32
max_conn=4
EOF
    ( cd "$CASE" && exec xvfb-run -a wine z98drop.exe >"$CASE/run.log" 2>&1 ) &
    APP_PID=$!
    n=0
    while [ "$n" -lt 60 ]; do
        if [ -f "$CASE/drop.state" ] \
            && grep -q '^listen$' "$CASE/drop.log" 2>/dev/null \
            && grep -Fq "z98drop: listening on port $PORT_TRY" "$CASE/drop.log" 2>/dev/null; then
            return 0
        fi
        if ! kill -0 "$APP_PID" >/dev/null 2>&1; then
            return 1
        fi
        sleep 0.5
        n=$((n + 1))
    done
    return 1
}

echo "== start z98drop =="
BASE_PORT=$((18000 + ($$ % 1000)))
STARTED=0
TRY=0
while [ "$TRY" -lt 5 ]; do
    PORT=$((BASE_PORT + TRY))
    if start_app "$PORT"; then
        STARTED=1
        break
    fi
    stop_app
    TRY=$((TRY + 1))
done
if [ "$STARTED" -ne 1 ]; then
    fail_case "z98drop did not listen (see $CASE/drop.log and $CASE/run.log)"
    finish
fi
pass_case "z98drop listening on port $PORT"

LISTEN_LINE="z98drop: listening on port $PORT"
expect_fixed "$CASE/run.log" "$LISTEN_LINE" "console: $LISTEN_LINE"
expect_fixed "$CASE/drop.log" "$LISTEN_LINE" "drop.log mirrors: $LISTEN_LINE"

TOKEN="$(sed -n 's/^token=//p' "$CASE/drop.state" | head -1)"
if [ "${#TOKEN}" -eq 22 ] && printf '%s' "$TOKEN" | grep -Eq '^[A-Za-z0-9_-]{22}$'; then
    pass_case "drop.state token is 22-char Base64url ($TOKEN)"
else
    fail_case "bad token in drop.state: '${TOKEN}'"
    finish
fi
BASE_URL="http://127.0.0.1:$PORT"

# --- Route/auth checks -----------------------------------------------------
echo "== routes and token =="
CODE="$(curl --max-time 10 -sS -o "$CASE/form.html" -w '%{http_code}' "$BASE_URL/?t=$TOKEN")"
if [ "$CODE" = "200" ] && grep -q "/upload?t=$TOKEN" "$CASE/form.html"; then
    pass_case "GET / returns the upload form"
else
    fail_case "GET / (code=$CODE)"
fi

HEAD_HDR="$CASE/head.h"
CODE="$(curl --max-time 10 -sS -I -o "$HEAD_HDR" -w '%{http_code}' "$BASE_URL/?t=$TOKEN")"
HEAD_CL="$(awk 'tolower($1)=="content-length:"{print $2}' "$HEAD_HDR" | tr -d '\r' | tail -1)"
if [ "$CODE" = "200" ] && [ "$HEAD_CL" = "$(wc -c <"$CASE/form.html" | tr -d ' ')" ]; then
    pass_case "HEAD / has matching Content-Length and no body"
else
    fail_case "HEAD / (code=$CODE content-length=${HEAD_CL:-<none>})"
fi

CODE="$(curl --max-time 10 -sS -o "$CASE/missing.txt" -w '%{http_code}' "$BASE_URL/")"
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
CODE="$(curl --max-time 10 -sS -o "$CASE/mismatch.txt" -w '%{http_code}' "$BASE_URL/?t=$MISMATCH")"
if [ "$CODE" = "403" ]; then
    pass_case "one-char token mismatch -> 403"
else
    fail_case "token mismatch (code=$CODE, want 403)"
fi

# --- Multipart upload + traversal -----------------------------------------
echo "== upload =="
printf 'drop-upload\n' >"$CASE/up.txt"
CODE="$(curl --max-time 15 -sS -o "$CASE/up.status" -w '%{http_code}' \
    -F "file=@$CASE/up.txt;filename=HELLO.TXT" "$BASE_URL/upload?t=$TOKEN")"
if [ "$CODE" = "200" ] && cmp -s "$CASE/up.txt" "$CASE/INBOX/HELLO.TXT"; then
    pass_case "multipart upload landed as INBOX/HELLO.TXT"
else
    fail_case "multipart upload (code=$CODE)"
fi

printf 'traversal-payload\n' >"$CASE/trav.txt"
CODE="$(curl --max-time 15 -sS -o "$CASE/trav.status" -w '%{http_code}' \
    -F "file=@$CASE/trav.txt;filename=../../EVIL.TXT" "$BASE_URL/upload?t=$TOKEN")"
if [ "$CODE" = "200" ] && [ -f "$CASE/INBOX/EVIL.TXT" ] \
    && [ ! -e "$CASE/EVIL.TXT" ] && [ ! -e "$OUT/EVIL.TXT" ] \
    && cmp -s "$CASE/trav.txt" "$CASE/INBOX/EVIL.TXT"; then
    pass_case "path traversal name sanitized inside INBOX"
else
    fail_case "path traversal attempt (code=$CODE; see $CASE/INBOX)"
fi

# --- Concurrent uploads ----------------------------------------------------
echo "== concurrent uploads =="
PIDS=""
i=1
while [ "$i" -le 4 ]; do
    printf 'concurrent-%s\n' "$i" >"$CASE/c$i.txt"
    ( curl --max-time 20 -sS -o /dev/null -w '%{http_code}' \
        -F "file=@$CASE/c$i.txt;filename=CONC$i.TXT" \
        "$BASE_URL/upload?t=$TOKEN" >"$CASE/code$i.txt" ) &
    PIDS="$PIDS $!"
    i=$((i + 1))
done
for p in $PIDS; do
    wait "$p" || true
done
CONC_OK=1
i=1
while [ "$i" -le 4 ]; do
    if [ "$(cat "$CASE/code$i.txt" 2>/dev/null)" != "200" ] \
        || ! cmp -s "$CASE/c$i.txt" "$CASE/INBOX/CONC$i.TXT"; then
        CONC_OK=0
    fi
    i=$((i + 1))
done
if [ "$CONC_OK" -eq 1 ] && ! find "$CASE/INBOX" -name 'PART*.TMP' -print | grep -q .; then
    pass_case "4 concurrent uploads all landed and left no PART*.TMP"
else
    fail_case "concurrent uploads (see $CASE/INBOX)"
fi

# --- Console status lines --------------------------------------------------
echo "== console status =="
UP_BYTES="$(wc -c <"$CASE/up.txt" | tr -d ' ')"
expect_re "$CASE/run.log" '^z98drop: connection accepted \([0-9]+/4\)$' \
    "console: connection accepted (<active>/4)"
expect_re "$CASE/drop.log" '^z98drop: connection accepted \([0-9]+/4\)$' \
    "drop.log mirrors: connection accepted"
expect_re "$CASE/run.log" '^z98drop: upload request \([0-9]+ bytes\)$' \
    "console: upload request (<Content-Length> bytes)"
expect_fixed "$CASE/run.log" 'z98drop: receiving file "HELLO.TXT"' \
    "console: receiving file HELLO.TXT"
expect_re "$CASE/run.log" "^z98drop: saved \"HELLO.TXT\" \\($UP_BYTES bytes\\), [0-9]+ KB/s\$" \
    "console: saved HELLO.TXT ($UP_BYTES bytes), <N> KB/s"
expect_re "$CASE/drop.log" "^z98drop: saved \"HELLO.TXT\" \\($UP_BYTES bytes\\), [0-9]+ KB/s\$" \
    "drop.log mirrors: saved HELLO.TXT ($UP_BYTES bytes), <N> KB/s"


# --- Outbox list/download --------------------------------------------------
echo "== outbox list/download =="
{
    printf 'BM'
    printf '\072\000\000\000'
    printf '\000\000\000\000'
    printf '\066\000\000\000'
    printf '\050\000\000\000'
    printf '\001\000\000\000'
    printf '\001\000\000\000'
    printf '\001\000'
    printf '\030\000'
    printf '\000\000\000\000'
    printf '\004\000\000\000'
    printf '\000\000\000\000'
    printf '\000\000\000\000'
    printf '\000\000\000\000'
    printf '\000\000\000\000'
    printf '\000\000\000\000'
} >"$CASE/OUTBOX/SHOT.BMP"

CODE="$(curl --max-time 10 -sS -o "$CASE/list.html" -w '%{http_code}' \
    "$BASE_URL/shots?t=$TOKEN")"
if [ "$CODE" = "200" ] && grep -q 'SHOT.BMP' "$CASE/list.html"; then
    pass_case "GET /shots lists SHOT.BMP"
else
    fail_case "GET /shots (code=$CODE)"
fi

CODE="$(curl --max-time 10 -sS -o "$CASE/got.bmp" -D "$CASE/got.h" -w '%{http_code}' \
    "$BASE_URL/shots/SHOT.BMP?t=$TOKEN")"
if [ "$CODE" = "200" ] && cmp -s "$CASE/OUTBOX/SHOT.BMP" "$CASE/got.bmp" \
    && grep -qi '^Content-Type: image/bmp' "$CASE/got.h"; then
    pass_case "GET /shots/SHOT.BMP served image/bmp bytes"
else
    fail_case "GET /shots/SHOT.BMP (code=$CODE)"
fi

CODE="$(curl --max-time 10 -sS -I -o "$CASE/shothead.h" -w '%{http_code}' \
    "$BASE_URL/shots/SHOT.BMP?t=$TOKEN")"
SHOT_CL="$(awk 'tolower($1)=="content-length:"{print $2}' "$CASE/shothead.h" | tr -d '\r' | tail -1)"
if [ "$CODE" = "200" ] && [ "$SHOT_CL" = "$(wc -c <"$CASE/OUTBOX/SHOT.BMP" | tr -d ' ')" ]; then
    pass_case "HEAD /shots/SHOT.BMP has matching Content-Length"
else
    fail_case "HEAD /shots/SHOT.BMP (code=$CODE content-length=${SHOT_CL:-<none>})"
fi

CODE="$(curl --max-time 10 -sS --path-as-is -o /dev/null -w '%{http_code}' \
    "$BASE_URL/shots/../../WINDOWS/WIN.INI?t=$TOKEN")"
if [ "$CODE" = "404" ]; then
    pass_case "outbox traversal attempt -> 404"
else
    fail_case "outbox traversal attempt (code=$CODE, want 404)"
fi

# --- Shots-list arena reuse ------------------------------------------------
# readDir allocates every entry name into the 64 KiB shared arena. Create
# enough outbox entries that a missing reset truncates the listing well before
# the loop ends, then require every entry on the final response.
echo "== shots-list arena reuse =="
i=0
while [ "$i" -lt 120 ]; do
    NAME="$(printf 'F%03d.BMP' "$i")"
    printf 'BM' >"$CASE/OUTBOX/$NAME"
    i=$((i + 1))
done
STRESS_OK=1
i=0
while [ "$i" -lt 160 ]; do
    CODE="$(curl --max-time 10 -sS -o "$CASE/stress.html" -w '%{http_code}' \
        "$BASE_URL/shots?t=$TOKEN")"
    if [ "$CODE" != "200" ]; then
        STRESS_OK=0
        break
    fi
    i=$((i + 1))
done
STRESS_ENTRIES="$(grep -c '<li>' "$CASE/stress.html" 2>/dev/null || true)"
if [ "$STRESS_OK" -eq 1 ] && [ "$STRESS_ENTRIES" = "121" ] \
    && grep -q 'SHOT.BMP' "$CASE/stress.html" \
    && grep -q 'F119.BMP' "$CASE/stress.html"; then
    pass_case "160 repeated /shots keep all 121 outbox entries"
else
    fail_case "repeated /shots lost entries (entries=${STRESS_ENTRIES:-<none>})"
fi

# --- Outbox 8.3 collision name --------------------------------------------
# std_path83.reserveUnique emits names like SHOT~1.BMP. The listing/download
# path must preserve `~` rather than sanitize it to `_`.
echo "== outbox 8.3 collision =="
cp "$CASE/OUTBOX/SHOT.BMP" "$CASE/OUTBOX/SHOT~1.BMP"
CODE="$(curl --max-time 10 -sS -o "$CASE/collision-list.html" -w '%{http_code}' \
    "$BASE_URL/shots?t=$TOKEN")"
if [ "$CODE" = "200" ] && grep -q 'SHOT~1.BMP' "$CASE/collision-list.html"; then
    pass_case "GET /shots lists SHOT~1.BMP"
else
    fail_case "GET /shots collision name (code=$CODE)"
fi

CODE="$(curl --max-time 10 -sS -o "$CASE/collision.bmp" -D "$CASE/collision.h" -w '%{http_code}' \
    "$BASE_URL/shots/SHOT~1.BMP?t=$TOKEN")"
if [ "$CODE" = "200" ] && cmp -s "$CASE/OUTBOX/SHOT~1.BMP" "$CASE/collision.bmp" \
    && grep -qi '^Content-Type: image/bmp' "$CASE/collision.h"; then
    pass_case "GET /shots/SHOT~1.BMP served image/bmp bytes"
else
    fail_case "GET /shots/SHOT~1.BMP (code=$CODE)"
fi

# --- Final state -----------------------------------------------------------
if grep -q '^up=6$' "$CASE/drop.state"; then
    pass_case "drop.state up counter = 6"
else
    fail_case "drop.state up counter wrong: $(grep '^up=' "$CASE/drop.state" || true)"
fi

# --- QR host mode source assertions ----------------------------------------
echo "== QR host mode source =="
DROP_SRC="examples/z98/z98drop/drop.zig"
QR_SRC="examples/z98/z98drop/main.zig"

if grep -Fq 'resident.open(' "$QR_SRC" \
    && grep -Fq 'resident.openTest(' "$QR_SRC" \
    && grep -Fq 'showQrWindow' "$QR_SRC" \
    && grep -Fq 'pollQrWindow' "$QR_SRC" \
    && grep -Fq 'timerSet' "$QR_SRC"; then
    pass_case "main.zig: --qr uses resident.open, headless keeps openTest, QR is polled"
else
    fail_case "main.zig: real resident QR host or headless openTest missing"
fi

LOOP_BLOCK="$(grep -A8 '^fn runQrLoop' "$QR_SRC" 2>/dev/null)"
case "$LOOP_BLOCK" in
    *"resident.pollQrWindow(r);"*"while (PeekMessageA"*) LOOP_ORDER=0 ;;
    *) LOOP_ORDER=1 ;;
esac
if [ "$LOOP_ORDER" -eq 0 ] \
    && grep -Fq 'MsgWaitForMultipleObjectsEx' "$QR_SRC" \
    && ! grep -Fq 'gfxPxWaitEvent(' "$QR_SRC" \
    && ! grep -Fq 'resident.run(' "$QR_SRC" \
    && ! grep -Fq 'GetMessageA(' "$QR_SRC"; then
    pass_case "main.zig: pollQrWindow before PeekMessage dispatch, no second pump"
else
    fail_case "main.zig: QR loop restructure/poll ordering missing"
fi

if grep -Fq 'net.lanAddress' "$QR_SRC" \
    && grep -Fq 'net.lanCandidates' "$QR_SRC" \
    && ! grep -Fq 'shell.lanAddress' "$QR_SRC"; then
    pass_case "main.zig: LAN selection uses std_net.lanAddress/lanCandidates (not std_shell)"
else
    fail_case "main.zig: LAN selection must use std_net, not std_shell"
fi

if grep -Fq '/?t=' "$QR_SRC" && grep -Fq 'tokenSlice' "$QR_SRC"; then
    pass_case "main.zig: QR URL carries /?t= and the persisted token"
else
    fail_case "main.zig: QR URL builder does not embed the token"
fi

if ! grep -Fq 'gfxPxWaitEvent(' "$QR_SRC" \
    && ! grep -Fq 'GetMessageA(' "$QR_SRC" \
    && ! grep -Fq 'gfxPxWaitEvent(' "$DROP_SRC"; then
    pass_case "QR host: no second GetMessage pump or gfxPxWaitEvent"
else
    fail_case "QR host added a second message pump"
fi

if ! grep -Eq 'var body: \[BODY_CAP\]u8' "$DROP_SRC" \
    && grep -Fq 'gpaAlloc' "$DROP_SRC"; then
    pass_case "drop.zig: 16 KiB body locals are GPA-backed (no stack array)"
else
    fail_case "drop.zig still declares a 16 KiB body stack local"
fi

# --- QR host runtime: 53-byte window, 54-byte BMP fallback -----------------
echo "== QR host runtime =="
stop_app
read_u8() {
    od -An -v -tu1 -j "$2" -N 1 "$1" | tr -d ' \n'
}
if ! grep -Fq 'qr window' "$CASE/drop.log" \
    && ! grep -Eq '^z98drop: (download|sent)' "$CASE/drop.log"; then
    pass_case "normal mode keeps openTest (no QR or download/sent line)"
else
    fail_case "normal mode unexpectedly entered QR mode or added a download/sent line"
fi

wait_for_line() {
    WLOG=$1
    WPAT=$2
    WN=0
    while [ "$WN" -lt 160 ]; do
        if grep -Fq "$WPAT" "$WLOG" 2>/dev/null; then
            return 0
        fi
        if ! kill -0 "$APP_PID" >/dev/null 2>&1; then
            return 1
        fi
        sleep 0.25
        WN=$((WN + 1))
    done
    return 1
}

wait_for_file() {
    WFILE=$1
    WN=0
    while [ "$WN" -lt 160 ]; do
        if [ -s "$WFILE" ]; then
            return 0
        fi
        if ! kill -0 "$APP_PID" >/dev/null 2>&1; then
            return 1
        fi
        sleep 0.25
        WN=$((WN + 1))
    done
    return 1
}

start_qr() {
    QCASE=$1
    QHOST=$2
    QPORT=$3
    rm -rf "$QCASE"
    mkdir -p "$QCASE"
    cp "$EXE" "$QCASE/z98drop.exe"
    cat >"$QCASE/resident.ini" <<EOF
[resident]
lan_ip=

[drop]
host=$QHOST
port=$QPORT
inbox=INBOX
outbox=OUTBOX
max_file_mb=32
max_conn=4
EOF
    ( cd "$QCASE" && exec xvfb-run -a -s "-screen 0 1024x768x24" \
        wine z98drop.exe --qr >"$QCASE/run.log" 2>&1 ) &
    APP_PID=$!
}

run_probe() {
    ( cd "$OUT" && xvfb-run -a wine "$PROBE" "$@" ) >"$OUT/probe.log" 2>&1
}

# 53 bytes = 34 + 14-char host + 5-digit port.
Q53DIR="$OUT/qr53"
start_qr "$Q53DIR" 192.168.100.10 54321
if wait_for_line "$Q53DIR/drop.log" "z98drop: qr window"; then
    Q53TOKEN="$(sed -n 's/^token=//p' "$Q53DIR/drop.state" | head -1)"
    Q53LINE="$(grep -F 'z98drop: qr url http://' "$Q53DIR/drop.log" | tail -1)"
    Q53URL="${Q53LINE#z98drop: qr url }"
    if [ "$Q53URL" = "http://192.168.100.10:54321/?t=$Q53TOKEN" ] \
        && [ "${#Q53URL}" -eq 53 ]; then
        pass_case "53-byte QR URL contains the token and opens the window"
    else
        fail_case "53-byte QR URL mismatch (len=${#Q53URL}, url='$Q53URL')"
    fi
    if run_probe wait-qr 120 \
        && run_probe qr-key 120 \
        && run_probe wait-qr-gone 120; then
        pass_case "QR window closed on real WM_KEYDOWN/VK_ESCAPE via pollQrWindow"
    else
        fail_case "QR window did not close on Esc (see $OUT/probe.log)"
    fi
else
    fail_case "53-byte QR URL did not open a window (see $Q53DIR/drop.log)"
fi
stop_app

# Left-click close on a fresh QR window.
QCLICKDIR="$OUT/qrclick"
start_qr "$QCLICKDIR" 192.168.100.11 54323
if wait_for_line "$QCLICKDIR/drop.log" "z98drop: qr window" \
    && run_probe wait-qr 120; then
    if run_probe qr-click 120 && run_probe wait-qr-gone 120; then
        pass_case "QR window closed on real WM_LBUTTONDOWN via pollQrWindow"
    else
        fail_case "QR window did not close on left click (see $OUT/probe.log)"
    fi
else
    fail_case "click-close QR scenario did not open a window"
fi
stop_app

# 54 bytes = 34 + 15-char host + 5-digit port; falls back to the local BMP.
Q54DIR="$OUT/qr54"
start_qr "$Q54DIR" 192.168.100.100 54322
if wait_for_line "$Q54DIR/drop.log" "z98drop: qr url too long"; then
    Q54TOKEN="$(sed -n 's/^token=//p' "$Q54DIR/drop.state" | head -1)"
    Q54LINE="$(grep -F 'z98drop: qr url http://' "$Q54DIR/drop.log" | tail -1)"
    Q54URL="${Q54LINE#z98drop: qr url }"
    Q54BMP="$Q54DIR/z98drop-qr.bmp"
    if [ "${#Q54URL}" -eq 54 ] && wait_for_file "$Q54BMP" \
        && [ "$(read_u8 "$Q54BMP" 0)" = "66" ] \
        && [ "$(read_u8 "$Q54BMP" 1)" = "77" ] \
        && ! grep -Fq 'z98drop: qr window' "$Q54DIR/drop.log"; then
        pass_case "54-byte QR URL logs reason and writes z98drop-qr.bmp"
    else
        fail_case "54-byte QR BMP fallback failed (len=${#Q54URL})"
    fi
else
    fail_case "54-byte QR URL did not log the BMP fallback reason"
fi
stop_app

pending_case "Win98 hardware upload/download integrity and throughput"
pending_case "Win98 real-network token/auth behavior"
pending_case "Win98 standalone z98drop QR scan and window Esc/click"

finish
