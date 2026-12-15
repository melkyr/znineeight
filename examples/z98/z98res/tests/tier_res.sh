#!/bin/sh
# tier_res.sh -- focused gate for examples/z98/z98res (P5-M2 Task 13).
#
# Windows-only app gate:
#   - no-CRT cross-build of $OUT/z98res.exe with the Win9x libraries;
#   - import check: fail on MSVCRT, an unexpected DLL, or a non-Task-13 symbol;
#     only the exact §13 expected additions/ DLLs may be PENDING;
#   - Wine --self-test: 100 task ticks, the 134/135 qrUrlFits vectors, and a
#     deterministic qr.bmp write;
#   - Wine --install / --uninstall around the HKCU Run value;
#   - source assertions: the resident loop uses PeekMessage/MsgWait and polls
#     the QR window before dispatch (never gfxPxWaitEvent), and the wall/menu
#     launcher hooks are present.
#
# Real Win98 tray/menu, QR scan, clipboard/shell-open, shutdown flush, idle CPU,
# the 6-hour wall timer, and the LAN picker remain PENDING; Wine is evidence
# only, never a hardware PASS.
#
# Env: ZIG  seed-built zig1_5_clean (default /tmp/p5m2_std/zig1_5_clean)
#      OUT  scratch dir (default /tmp/p5m2_res)

set -u

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
ROOT="$(cd "$APP_DIR/../../.." && pwd)"
ZIG="${ZIG:-/tmp/p5m2_std/zig1_5_clean}"
OUT="${OUT:-/tmp/p5m2_res}"
ENTRY="examples/z98/z98res/main.zig"
EXE="$OUT/z98res.exe"
CROSS="$ROOT/scripts/win32_cross/cross_nocrt.sh"
CHECK="$ROOT/scripts/win32_cross/check_win9x_imports.sh"
WINEPREFIX="${WINEPREFIX:-$OUT/wineprefix}"
CASE="$OUT/case"
export WINEPREFIX
export WINEARCH=win32
export WINEDEBUG="${WINEDEBUG:--all}"

# Spec §13 additions retained as the expected-PENDING fallback.
EXPECTED_NEW="CreateDirectoryA GetCurrentProcessId GlobalAlloc GlobalFree GlobalLock GlobalUnlock GlobalMemoryStatus GetLastError CreateMutexA GetModuleFileNameA GetModuleHandleA LoadIconA LoadCursorA RegisterClassA CreateWindowExA DefWindowProcA DestroyWindow PostQuitMessage GetMessageA TranslateMessage DispatchMessageA SetForegroundWindow PostMessageA CreatePopupMenu AppendMenuA TrackPopupMenu DestroyMenu SetTimer KillTimer GetClientRect GetSystemMetrics GetDC ReleaseDC FindWindowA DrawIconEx GetWindowLongA SetWindowLongA MessageBoxA GetCursorPos Shell_NotifyIconA ShellExecuteA RegCreateKeyExA RegSetValueExA RegOpenKeyExA RegDeleteValueA RegCloseKey CryptAcquireContextA CryptGenRandom CryptReleaseContext BitBlt CreateCompatibleDC CreateDIBSection DeleteDC DeleteObject SelectObject GdiFlush WSAAsyncSelect gethostname WaitForSingleObject GetExitCodeProcess"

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
    echo "== tier_res summary: $PASSES passed, $FAILS failed, $PENDINGS pending =="
    if [ "$FAILS" -ne 0 ]; then
        echo "TIER_RES FAIL"
        exit 1
    fi
    echo "TIER_RES PASS"
    exit 0
}

if [ ! -x "$ZIG" ]; then
    echo "FAIL: compiler not found: $ZIG"
    echo "      build it: bash scripts/seed/build_from_seed.sh release/seed/zig1-seed.tgz /tmp/p5m2_std"
    exit 1
fi
for tool in i686-w64-mingw32-gcc i686-w64-mingw32-objdump file timeout wine wineserver xvfb-run awk grep wc od; do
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

# --- Import check ----------------------------------------------------------
echo "== import check =="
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

# --- Resident loop and wall/menu source assertions -------------------------
echo "== resident loop / wall source =="
SRC="$OUT/z98res_src.txt"
cat "$ROOT/examples/z98/z98res/main.zig" \
    "$ROOT/examples/z98/z98res/config.zig" \
    "$ROOT/examples/z98/z98res/menu.zig" \
    "$ROOT/examples/z98/z98res/qr.zig" \
    "$ROOT/examples/z98/z98res/ingest.zig" \
    "$ROOT/examples/z98/z98res/supervision.zig" >"$SRC"
SAMPLE="examples/z98/z98res/resident.ini.sample"
if grep -Fq 'MsgWaitForMultipleObjectsEx' "$SRC" \
    && grep -Fq 'PeekMessageA' "$SRC" \
    && grep -Fq 'pollQrWindow' "$SRC" \
    && ! grep -Fq 'gfxPxWaitEvent(' "$SRC"; then
    pass_case "resident loop: PeekMessage/MsgWait + pollQrWindow, no gfxPxWaitEvent"
else
    fail_case "resident loop restructure or QR polling missing"
fi
if grep -Fq 'residentMenuLoad' "$SRC" \
    && grep -Fq 'residentLaunch' "$SRC" \
    && grep -Fq 'WALL_TIMER_MS: u32 = 6 * 60 * 60 * 1000' "$SRC"; then
    pass_case "wall launcher and 6-hour timer present"
else
    fail_case "wall launcher/timer missing"
fi
if [ -f "$SAMPLE" ] \
    && grep -Fq '[menu.0]' "$SAMPLE" \
    && grep -Fq '[menu.1]' "$SAMPLE" \
    && grep -Fq '[menu.2]' "$SAMPLE"; then
    pass_case "resident.ini.sample has wall + drop QR + LAN picker menus"
else
    fail_case "resident.ini.sample menu sections missing"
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

check_qr_bmp() {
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
    STRIDE=$(((WIDTH * 1 + 31) / 32 * 4))

    if [ "$OFF_BITS" != "62" ] || [ "$BI_SIZE" != "40" ]; then
        echo "       bad header offsets in $BF (off=$OFF_BITS info=$BI_SIZE)"
        return 1
    fi
    if [ "$WIDTH" != "196" ] || [ "$HEIGHT" != "196" ]; then
        echo "       bad QR geometry in $BF (${WIDTH}x${HEIGHT})"
        return 1
    fi
    if [ "$PLANES" != "1" ] || [ "$BPP" != "1" ] || [ "$COMPRESSION" != "0" ]; then
        echo "       bad QR pixel format in $BF (planes=$PLANES bpp=$BPP compression=$COMPRESSION)"
        return 1
    fi
    if [ "$STRIDE" != "28" ] || [ "$IMAGE_SIZE" != "5488" ]; then
        echo "       bad QR stride/image size in $BF (stride=$STRIDE image=$IMAGE_SIZE)"
        return 1
    fi
    if [ "$BF_SIZE" != "5550" ] || [ "$FILE_SIZE" != "$BF_SIZE" ]; then
        echo "       bad QR file size in $BF (bfSize=$BF_SIZE bytes=$FILE_SIZE)"
        return 1
    fi
    return 0
}

# --- Wine setup ------------------------------------------------------------
echo "== Wine/Xvfb setup =="
if xvfb-run -a -s "-screen 0 1024x768x24" wineboot -i >"$OUT/wineboot.log" 2>&1; then
    pass_case "Wine prefix initialized"
else
    fail_case "wineboot failed (see $OUT/wineboot.log)"
    finish
fi

rm -rf "$CASE"
mkdir -p "$CASE"
cp "$EXE" "$CASE/z98res.exe"
cat >"$CASE/resident.ini" <<'EOF'
[resident]
autostart=0
state_dir=STATE

[drop]
host=127.0.0.1
port=8080
inbox=INBOX
outbox=OUTBOX
max_file_mb=32
max_conn=4

[shot]
outdir=OUTBOX
delay=0
cursor=0
EOF

# --- Self-test + deterministic QR write -----------------------------------
echo "== --self-test and qr.bmp =="
(
    cd "$CASE" && exec xvfb-run -a -s "-screen 0 1024x768x24" \
        timeout 120 wine z98res.exe --self-test
) >"$CASE/selftest.log" 2>&1
SELFTEST_RC=$?
if [ "$SELFTEST_RC" -eq 0 ]; then
    pass_case "--self-test exit 0 (100 ticks, 134/135 qrUrlFits vectors)"
else
    fail_case "--self-test (rc=$SELFTEST_RC; see $CASE/selftest.log)"
    sed 's/^/       /' "$CASE/selftest.log" | head -20
fi

if check_qr_bmp "$CASE/qr.bmp"; then
    pass_case "qr.bmp is a 196x196 1-bit BMP (5550 bytes)"
else
    fail_case "qr.bmp validation failed"
fi

if grep -vE 'X connection to .* broken|explicit kill or server shutdown' \
    "$CASE/selftest.log" | grep -q .; then
    fail_case "self-test wrote to stdout/stderr (see $CASE/selftest.log)"
else
    pass_case "self-test wrote no stdout/stderr (Xvfb teardown noise ignored)"
fi

# --- Run-key install/uninstall --------------------------------------------
echo "== Run-key install/uninstall =="
REG_PATH='HKCU\Software\Microsoft\Windows\CurrentVersion\Run'
(
    cd "$CASE" && exec xvfb-run -a -s "-screen 0 1024x768x24" \
        timeout 60 wine z98res.exe --install
) >"$CASE/install.log" 2>&1
INSTALL_RC=$?
QUERY="$(cd "$CASE" && xvfb-run -a -s "-screen 0 1024x768x24" \
    wine reg query "$REG_PATH" /v z98res 2>&1)"
if [ "$INSTALL_RC" -eq 0 ] && printf '%s' "$QUERY" \
    | grep -qE 'REG_SZ[[:space:]]+"[A-Za-z]:\\.*z98res\.exe"[[:space:]]*$'; then
    pass_case "--install wrote the quoted absolute Run value"
else
    fail_case "--install or Run query (rc=$INSTALL_RC; output=${QUERY:-<none>})"
fi

(
    cd "$CASE" && exec xvfb-run -a -s "-screen 0 1024x768x24" \
        timeout 60 wine z98res.exe --uninstall
) >"$CASE/uninstall.log" 2>&1
UNINSTALL_RC=$?
QUERY2="$(cd "$CASE" && xvfb-run -a -s "-screen 0 1024x768x24" \
    wine reg query "$REG_PATH" /v z98res 2>&1)"
QUERY2_RC=$?
if [ "$UNINSTALL_RC" -eq 0 ] && [ "$QUERY2_RC" -ne 0 ] \
    && ! printf '%s' "$QUERY2" | grep -q 'z98res.exe'; then
    pass_case "--uninstall removed the Run value"
else
    fail_case "--uninstall or post-query (uninstall=$UNINSTALL_RC query=$QUERY2_RC)"
fi

pending_case "Win98 tray icon/menu and single-instance surfacing"
pending_case "Win98 phone QR scan, clipboard copy, and shell-open"
pending_case "Win98 WM_QUERYENDSESSION flush and WM_ENDSESSION tray removal"
pending_case "Win98 100-tick idle CPU and capture-to-outbox"
pending_case "Win98 6-hour wall timer and process-per-run worker"
pending_case "Win98 LAN picker persistence and in-process drop QR window"

finish
