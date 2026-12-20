#!/bin/sh
# tier_res_launch.sh -- launch/menu gate for examples/z98/z98res (P5-M4A Task 8).
#
# Windows/Wine evidence only; never a hardware PASS. Checks:
#   - resident.ini [menu.N] entries load into the resident tray menu;
#   - the no-arg worker `z98wall.exe --once` is spawned with cwd = exe dir;
#   - the worker exit code is logged; the 120 s spawn_wait timeout terminates
#     a hung worker and logs the timeout;
#   - a second wall launch while the first is in flight is refused;
#   - `--self-test` spawns no worker;
#   - the wall timer is armed once with 6*60*60*1000 ms after the first launch
#     and a simulated WM_TIMER re-launches the worker;
#   - the drop QR menu action opens the in-process QR window (showQrWindow with
#     the drop token) and never starts a second listener / z98drop process.
#
# The z98wall/z98drop/probe programs are tiny test helpers built by this tier.
# They are evidence instrumentation only, never shipped.
#
# Env: ZIG  seed-built zig1_5_clean (default /tmp/p5m4a_work/zig1_5_clean)
#      OUT  scratch dir (default /tmp/p5m4a_res_launch)

set -u

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
ROOT="$(cd "$APP_DIR/../../.." && pwd)"
ZIG="${ZIG:-/tmp/p5m4a_work/zig1_5_clean}"
OUT="${OUT:-/tmp/p5m4a_res_launch}"
ENTRY="examples/z98/z98res/main.zig"
EXE="$OUT/z98res.exe"
CROSS="$ROOT/scripts/win32_cross/cross_nocrt.sh"
CHECK="$ROOT/scripts/win32_cross/check_win9x_imports.sh"
WINEPREFIX="${WINEPREFIX:-$OUT/wineprefix}"
CASE="$OUT/case"
export WINEPREFIX
export WINEARCH=win32
export WINEDEBUG="${WINEDEBUG:--all}"

WALL_TIMER_MS=21600000

PASSES=0
FAILS=0
APP_PID=""
XVFB_PID=""
DISPLAY_NUM=""

pass_case() { printf 'ok   - %s\n' "$1"; PASSES=$((PASSES + 1)); }
fail_case() { printf 'FAIL - %s\n' "$1"; FAILS=$((FAILS + 1)); }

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
    echo "== tier_res_launch summary: $PASSES passed, $FAILS failed =="
    if [ "$FAILS" -ne 0 ]; then
        echo "TIER_RES_LAUNCH FAIL"
        exit 1
    fi
    echo "TIER_RES_LAUNCH PASS"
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

# wait_exit <pid> <tenths>
wait_exit() {
    p=$1
    n=$2
    i=0
    while [ "$i" -lt "$n" ]; do
        if ! kill -0 "$p" >/dev/null 2>&1; then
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
for tool in i686-w64-mingw32-gcc file timeout wine wineserver winepath Xvfb awk grep sed wc; do
    if ! command -v "$tool" >/dev/null 2>&1; then
        echo "FAIL: required host tool not found: $tool"
        exit 1
    fi
done

rm -rf "$OUT"
mkdir -p "$OUT/case"
cd "$ROOT" || exit 1

# --- Build the app ----------------------------------------------------------
echo "== no-CRT build =="
BUILD_LOG="$OUT/build.log"
ROOT="$ROOT" DUMP_TARGET=-osw \
    EXTRA_LIBS="-luser32 -lshell32 -lwsock32 -ladvapi32 -lgdi32" \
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

echo "== import gate =="
if bash "$CHECK" "$EXE" 9x >"$OUT/imports.log" 2>&1; then
    pass_case "check_win9x_imports.sh 9x PASS"
else
    fail_case "import gate failed (see $OUT/imports.log)"
fi

# --- Test helpers -----------------------------------------------------------
echo "== test helpers =="
cat >"$OUT/fake_proc.c" <<'C'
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
    const char *s;
    const char *e;
    if (!GetCurrentDirectoryA(MAX_PATH, cwd)) cwd[0] = 0;
    snprintf(line, sizeof line, "start cwd=%s argc=%d arg1=%s",
             cwd, argc, argc > 1 ? argv[1] : "-");
    logline(line);
    s = getenv("Z98WALL_SLEEP_MS");
    if (s && atoi(s) > 0) Sleep((DWORD)atoi(s));
    logline("done");
    e = getenv("Z98WALL_EXIT");
    if (e && e[0]) return atoi(e);
    return 0;
}
C

cat >"$OUT/probe.c" <<'C'
#include <windows.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static HWND find_resident(void) {
    int i;
    for (i = 0; i < 200; i++) {
        HWND h = FindWindowA("Z98ResidentWnd_z98res", NULL);
        if (h) return h;
        Sleep(25);
    }
    return NULL;
}

int main(int argc, char **argv) {
    HWND h;
    int i;
    if (argc < 2) return 2;
    h = find_resident();
    if (!h) { printf("no resident window\n"); return 3; }
    if (strcmp(argv[1], "post-timer") == 0) {
        int count = argc > 2 ? atoi(argv[2]) : 1;
        for (i = 0; i < count; i++) {
            if (!PostMessageA(h, 0x0113, 3, 0)) return 4;
            Sleep(50);
        }
        printf("posted timer\n");
        return 0;
    }
    if (strcmp(argv[1], "post-command") == 0) {
        if (argc < 3) return 2;
        if (!PostMessageA(h, 0x0111, (WPARAM)atoi(argv[2]), 0)) return 4;
        printf("posted command\n");
        return 0;
    }
    if (strcmp(argv[1], "wait-qr") == 0) {
        int tries = argc > 2 ? atoi(argv[2]) : 100;
        for (i = 0; i < tries; i++) {
            HWND q = FindWindowA(NULL, "z98res QR");
            if (q) { printf("qr found\n"); return 0; }
            Sleep(50);
        }
        printf("qr missing\n");
        return 5;
    }
    if (strcmp(argv[1], "wait-qr-gone") == 0) {
        int tries = argc > 2 ? atoi(argv[2]) : 100;
        for (i = 0; i < tries; i++) {
            if (!FindWindowA(NULL, "z98res QR")) {
                printf("qr gone\n");
                return 0;
            }
            Sleep(50);
        }
        printf("qr still open\n");
        return 5;
    }
    if (strcmp(argv[1], "qr-key") == 0) {
        int tries = argc > 2 ? atoi(argv[2]) : 100;
        for (i = 0; i < tries; i++) {
            HWND q = FindWindowA(NULL, "z98res QR");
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
        int tries = argc > 2 ? atoi(argv[2]) : 100;
        for (i = 0; i < tries; i++) {
            HWND q = FindWindowA(NULL, "z98res QR");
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
    return 2;
}
C

if ! i686-w64-mingw32-gcc -O2 -o "$OUT/z98wall.exe" "$OUT/fake_proc.c" >"$OUT/fake_wall.log" 2>&1; then
    fail_case "fake z98wall build (see $OUT/fake_wall.log)"
    finish
fi
if ! i686-w64-mingw32-gcc -O2 -o "$OUT/z98drop.exe" "$OUT/fake_proc.c" >"$OUT/fake_drop.log" 2>&1; then
    fail_case "fake z98drop build (see $OUT/fake_drop.log)"
    finish
fi
if ! i686-w64-mingw32-gcc -O2 -o "$OUT/probe.exe" "$OUT/probe.c" >"$OUT/probe.log" 2>&1; then
    fail_case "probe build (see $OUT/probe.log)"
    finish
fi
pass_case "test helpers built"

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

write_ini() {
    port=$1
    timeout_ms=$2
    cat >"$CASE/resident.ini" <<EOF
[resident]
autostart=0
state_dir=STATE
lan_ip=

[drop]
host=127.0.0.1
port=$port
inbox=INBOX
outbox=OUTBOX
max_file_mb=32
max_conn=4

[shot]
outdir=OUTBOX
delay=0
cursor=0

[menu.0]
label=Refresh wallpaper now
exe=z98wall.exe
args=--once
command_id=108
mode=spawn_wait
timeout_ms=$timeout_ms
singleton=true

[menu.1]
label=Show drop QR
exe=z98res.exe
args=
command_id=109
mode=in_process
timeout_ms=0
singleton=false

[menu.2]
label=Choose LAN address
exe=z98res.exe
args=
command_id=110
mode=in_process
timeout_ms=0
singleton=false
EOF
}

reset_case() {
    port=$1
    timeout_ms=$2
    stop_app
    rm -rf "$CASE"
    mkdir -p "$CASE"
    cp "$EXE" "$CASE/z98res.exe"
    cp "$OUT/z98wall.exe" "$CASE/z98wall.exe"
    cp "$OUT/z98drop.exe" "$CASE/z98drop.exe"
    cp "$OUT/probe.exe" "$CASE/probe.exe"
    write_ini "$port" "$timeout_ms"
}

start_app() {
    sleep_ms=$1
    exit_code=$2
    (
        cd "$CASE" || exit 1
        exec env Z98WALL_SLEEP_MS="$sleep_ms" Z98WALL_EXIT="$exit_code" \
            wine z98res.exe
    ) >"$CASE/app.log" 2>&1 &
    APP_PID=$!
}

run_probe() {
    ( cd "$CASE" && wine probe.exe "$@" ) >"$CASE/probe.log" 2>&1
    rc=$?
    return $rc
}

wall_log="$CASE/z98wall.exe.calls.log"
drop_log="$CASE/z98drop.exe.calls.log"
res_log="$CASE/resident.log"
port=$((21000 + ($$ % 1000)))

# --- Scenario A: spawn/cwd/exit/menu/timer/WM_TIMER/QR ----------------------
echo "== spawn, menu, exit code, timer, WM_TIMER, QR =="
reset_case "$port" 120000
start_app 0 0

if wait_grep "$wall_log" '^start ' 150; then
    pass_case "no-arg z98wall.exe --once spawned"
else
    fail_case "wall worker was not spawned (see $CASE/app.log, $res_log)"
fi

if [ -f "$wall_log" ] && grep -Eq 'argc=2 arg1=--once' "$wall_log"; then
    pass_case "worker command line is the no-arg --once tick"
else
    fail_case "worker argv mismatch (see $wall_log)"
fi

EXPECT_CWD="$(winepath -w "$CASE" 2>/dev/null | tr -d '\r')"
FIRST_CWD="$(sed -n 's/^start cwd=\([^ ]*\) argc=.*/\1/p' "$wall_log" 2>/dev/null | head -1)"
if [ -n "$EXPECT_CWD" ] && [ "$FIRST_CWD" = "$EXPECT_CWD" ]; then
    pass_case "worker cwd = exe dir ($FIRST_CWD)"
else
    fail_case "worker cwd mismatch (got '${FIRST_CWD:-<none>}' want '${EXPECT_CWD:-<none>}')"
fi

if wait_grep "$res_log" '^wall exit 0$' 150; then
    pass_case "worker exit code logged (wall exit 0)"
else
    fail_case "worker exit code not logged (see $res_log)"
fi

if grep -Fxq 'menu count 3' "$res_log" 2>/dev/null; then
    pass_case "resident.ini [menu.0..2] loaded (menu count 3)"
else
    fail_case "resident.ini menu entries did not load (see $res_log)"
fi

if [ "$(grep -Fxc 'wall timer 21600000' "$res_log" 2>/dev/null)" = "1" ]; then
    pass_case "wall timer armed once with 6*60*60*1000 ms"
else
    fail_case "wall timer arm count is not one (see $res_log)"
fi

if run_probe post-timer 1; then
    :
fi
if wait_grep "$wall_log" '^start ' 150 && [ "$(grep -c '^start ' "$wall_log" 2>/dev/null)" -ge 2 ]; then
    pass_case "simulated WM_TIMER re-launched the worker"
else
    fail_case "WM_TIMER did not re-launch the worker (see $wall_log)"
fi
if [ "$(grep -Fxc 'wall timer 21600000' "$res_log" 2>/dev/null)" -ge 2 ]; then
    pass_case "wall timer re-armed after the WM_TIMER launch"
else
    fail_case "wall timer was not re-armed after WM_TIMER (see $res_log)"
fi

if run_probe post-command 109; then
    :
fi
if wait_grep "$res_log" '^qr window$' 100; then
    pass_case "drop QR menu opened the in-process QR window"
else
    fail_case "drop QR menu did not open a window (see $res_log)"
fi
if run_probe wait-qr 120; then
    pass_case "QR window found by caption after the menu action"
else
    fail_case "QR window not found by caption"
fi
if run_probe qr-key 120; then
    :
fi
if run_probe wait-qr-gone 120; then
    pass_case "QR window closed on real WM_KEYDOWN/VK_ESCAPE via pollQrWindow"
else
    fail_case "QR window did not close on Esc"
fi
if run_probe post-command 109; then
    :
fi
if run_probe wait-qr 120; then
    pass_case "QR window reopened for the click close check"
else
    fail_case "QR window did not reopen (see $res_log)"
fi
if run_probe qr-click 120; then
    :
fi
if run_probe wait-qr-gone 120; then
    pass_case "QR window closed on real WM_LBUTTONDOWN via pollQrWindow"
else
    fail_case "QR window did not close on left click"
fi
if [ ! -f "$drop_log" ]; then
    pass_case "no second drop listener / z98drop process started"
else
    fail_case "a z98drop process was started (see $drop_log)"
fi

run_probe post-command 107 >/dev/null 2>&1 || true
if wait_exit "$APP_PID" 100; then
    pass_case "resident exited cleanly on the Exit command"
    APP_PID=""
else
    fail_case "resident did not exit on the Exit command"
fi
if grep -Fxq 'stop' "$res_log" 2>/dev/null; then
    pass_case "resident logged stop"
else
    fail_case "resident did not log stop"
fi
wineserver -k >/dev/null 2>&1 || true

# --- Scenario B: --self-test spawns nothing --------------------------------
echo "== --self-test =="
reset_case $((port + 1)) 120000
rm -f "$wall_log" "$drop_log"
( cd "$CASE" && exec wine z98res.exe --self-test ) >"$CASE/selftest.log" 2>&1
ST_RC=$?
if [ "$ST_RC" -eq 0 ]; then
    pass_case "--self-test exit 0"
else
    fail_case "--self-test (rc=$ST_RC; see $CASE/selftest.log)"
fi
if [ ! -s "$wall_log" ] && [ ! -s "$drop_log" ]; then
    pass_case "--self-test spawned no wall/drop worker"
else
    fail_case "--self-test spawned a worker (see $wall_log / $drop_log)"
fi

# --- Scenario C: timeout terminates the worker -----------------------------
echo "== timeout terminates =="
reset_case $((port + 2)) 1000
start_app 4000 0
if wait_grep "$res_log" '^wall timed out$' 100; then
    pass_case "spawn_wait timeout logged and terminated the worker"
else
    fail_case "wall timeout not logged (see $res_log / $CASE/app.log)"
fi
sleep 4
if grep -q '^start ' "$wall_log" 2>/dev/null && ! grep -q '^done$' "$wall_log" 2>/dev/null; then
    pass_case "timed-out worker was terminated before it completed"
else
    fail_case "timed-out worker completed anyway (see $wall_log)"
fi
run_probe post-command 107 >/dev/null 2>&1 || true
if wait_exit "$APP_PID" 100; then
    pass_case "resident survived the timeout and exited on command"
    APP_PID=""
else
    fail_case "resident did not survive the timeout"
fi
wineserver -k >/dev/null 2>&1 || true

# --- Scenario D: second concurrent wall launch refused ---------------------
echo "== singleton refusal =="
reset_case $((port + 3)) 10000
start_app 3000 0
if run_probe post-timer 4; then
    :
fi
if wait_grep "$res_log" '^wall busy$' 100; then
    pass_case "second wall launch refused while the first is in flight"
else
    fail_case "second wall launch was not refused (see $res_log)"
fi
if wait_grep "$res_log" '^wall exit 0$' 150; then
    pass_case "first wall launch still completed and logged its exit code"
else
    fail_case "first wall launch did not complete (see $res_log)"
fi
STARTS="$(grep -c '^start ' "$wall_log" 2>/dev/null || true)"
if [ "$STARTS" = "1" ]; then
    pass_case "only one wall worker ran during the refusal"
else
    fail_case "wall worker start count is '$STARTS' (want 1)"
fi
run_probe post-command 107 >/dev/null 2>&1 || true
if wait_exit "$APP_PID" 100; then
    APP_PID=""
fi
wineserver -k >/dev/null 2>&1 || true

# --- Source assertions ------------------------------------------------------
echo "== source assertions =="
SRC="$OUT/z98res_src.txt"
cat "$APP_DIR/main.zig" \
    "$APP_DIR/config.zig" \
    "$APP_DIR/menu.zig" \
    "$APP_DIR/qr.zig" \
    "$APP_DIR/ingest.zig" \
    "$APP_DIR/supervision.zig" >"$SRC"
SAMPLE="$APP_DIR/resident.ini.sample"
if grep -Fq 'const WALL_TIMER_MS: u32 = 6 * 60 * 60 * 1000;' "$SRC"; then
    pass_case "main.zig: WALL_TIMER_MS is 6*60*60*1000"
else
    fail_case "main.zig: WALL_TIMER_MS literal missing"
fi
if grep -Fq 'residentMenuLoad' "$SRC" && grep -Fq 'residentLaunch' "$SRC"; then
    pass_case "main.zig: menu loader and resident launcher are used"
else
    fail_case "main.zig: menu loader/launcher missing"
fi
LOOP_BLOCK="$(grep -A8 '^fn runMessageLoop' "$SRC" 2>/dev/null)"
case "$LOOP_BLOCK" in
    *"resident.pollQrWindow(r);"*"while (PeekMessageA"*) LOOP_ORDER=0 ;;
    *) LOOP_ORDER=1 ;;
esac
if [ "$LOOP_ORDER" -eq 0 ] \
    && grep -Fq 'MsgWaitForMultipleObjectsEx' "$SRC" \
    && ! grep -Fq 'gfxPxWaitEvent(' "$SRC" \
    && ! grep -Fq 'resident.run(' "$SRC" \
    && ! grep -Fq 'GetMessageA(' "$SRC"; then
    pass_case "main.zig: pollQrWindow before PeekMessage dispatch, no second pump"
else
    fail_case "main.zig: loop restructure/poll ordering missing"
fi
if grep -Fq 'showQrWindow' "$SRC" && grep -Fq 'drop.tokenSlice' "$SRC"; then
    pass_case "main.zig: drop QR action uses showQrWindow with the drop token"
else
    fail_case "main.zig: in-process QR token action missing"
fi
if ! grep -Eq 'z98drop\.exe|--qr' "$SRC"; then
    pass_case "main.zig: z98res never launches z98drop"
else
    fail_case "main.zig references z98drop"
fi
if grep -Fq 'net.lanCandidates' "$SRC" \
    && grep -Fq 'net.lanAddress' "$SRC" \
    && grep -Fq 'lan_ip' "$SRC"; then
    pass_case "main.zig: LAN picker uses std_net LAN APIs and persists lan_ip"
else
    fail_case "main.zig: LAN picker/lan_ip missing"
fi
if [ -f "$SAMPLE" ] \
    && grep -Fq '[menu.0]' "$SAMPLE" \
    && grep -Fq '[menu.1]' "$SAMPLE" \
    && grep -Fq '[menu.2]' "$SAMPLE" \
    && grep -Fq 'exe=z98wall.exe' "$SAMPLE" \
    && grep -Fq 'args=--once' "$SAMPLE" \
    && grep -Fq 'command_id=108' "$SAMPLE" \
    && grep -Fq 'command_id=109' "$SAMPLE" \
    && grep -Fq 'command_id=110' "$SAMPLE" \
    && grep -Fq 'timeout_ms=120000' "$SAMPLE" \
    && grep -Fq 'mode=spawn_wait' "$SAMPLE" \
    && grep -Fq 'mode=in_process' "$SAMPLE"; then
    pass_case "resident.ini.sample: wall + drop QR + LAN picker menu keys"
else
    fail_case "resident.ini.sample menu keys missing"
fi

finish
