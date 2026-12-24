#!/bin/sh
# tier_ui_gfx.sh -- Windows cross gate for the app-common ui_gfx adapter.
#
# Builds examples/z98/common/tests/ui_gfx_test.zig as a no-CRT PE32 image with
# scripts/win32_cross/cross_nocrt.sh (user32 + gdi32), checks the Win9x import
# set, runs the deterministic memory-mode token/draw/scroll tests under Wine,
# then runs the same adapter over a real windowed std_gfx backend under Xvfb.
# Finally builds ui_event_test.zig and replays raw keys/wheel/focus/resize plus
# real button-driven splitter/scrollbar drags and the 640x480/800x600/1024x768
# resolution matrix through the live pump to prove the app-event contracts.
# Wine/Xvfb is Linux evidence only; no real Win98 hardware claim.
#
# Env: ZIG  v176 seed-built zig1 (default /tmp/p5m4d_t14b_work/zig1_5_clean)
#      OUT  scratch dir (default /tmp/p5m4d_t15a_ui_gfx)

set -u

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
ROOT="$(cd "$APP_DIR/../../.." && pwd)"
ENTRY="examples/z98/common/tests/ui_gfx_test.zig"
GEOM_TEST="examples/z98/common/tests/ui_geom_test.zig"
EVENT_TEST="examples/z98/common/tests/ui_event_test.zig"
ZIG="${ZIG:-/tmp/p5m4d_t14b_work/zig1_5_clean}"
OUT="${OUT:-/tmp/p5m4d_t15a_ui_gfx}"
CROSS="$ROOT/scripts/win32_cross/cross_nocrt.sh"
CHECK="$ROOT/scripts/win32_cross/check_win9x_imports.sh"
EXE="$OUT/ui_gfx_test.exe"
EVENT_EXE="$OUT/ui_event_test.exe"
WINEPREFIX="${WINEPREFIX:-$OUT/wineprefix}"
export WINEPREFIX
export WINEARCH=win32
export WINEDEBUG="${WINEDEBUG:--all}"

PASSES=0
FAILS=0
XVFB_PID=""
pass_case() { echo "ok   - $1"; PASSES=$((PASSES + 1)); }
fail_case() { echo "FAIL - $1"; FAILS=$((FAILS + 1)); }
finish() {
    echo
    echo "== tier_ui_gfx summary: $PASSES passed, $FAILS failed =="
    if [ "$FAILS" -ne 0 ]; then
        echo "TIER_UI_GFX FAIL"
        exit 1
    fi
    echo "TIER_UI_GFX PASS"
    exit 0
}
cleanup() {
    if [ -n "$XVFB_PID" ]; then kill "$XVFB_PID" 2>/dev/null || true; fi
    wineserver -k >/dev/null 2>&1 || true
}
trap cleanup EXIT INT TERM

if [ ! -x "$ZIG" ]; then
    echo "FAIL: compiler not found: $ZIG"
    echo "      build it: bash scripts/seed/build_from_seed.sh release/seed/zig1-seed.tgz /tmp/p5m4d_t14b_work"
    exit 1
fi
for tool in i686-w64-mingw32-gcc i686-w64-mingw32-objdump file wine Xvfb xdpyinfo; do
    if ! command -v "$tool" >/dev/null 2>&1; then
        echo "FAIL: required host tool not found: $tool"
        exit 1
    fi
done

rm -rf "$OUT"
mkdir -p "$OUT/run" "$OUT/window" "$OUT/geom"
cd "$ROOT" || exit 1

echo "== (0) native ui_geom_test =="
if ! "$ZIG" -fsafe -o "$OUT/geom" "$GEOM_TEST" >"$OUT/geom.zig.log" 2>&1; then
    fail_case "ui_geom_test zig compile (see $OUT/geom.zig.log)"
    tail -40 "$OUT/geom.zig.log" | sed 's/^/       /'
    finish
fi
if ! sh "$OUT/geom/build_target.sh" linux "$OUT/geom/ui_geom_test" >"$OUT/geom.link.log" 2>&1; then
    fail_case "ui_geom_test native link (see $OUT/geom.link.log)"
    tail -40 "$OUT/geom.link.log" | sed 's/^/       /'
    finish
fi
if "$OUT/geom/ui_geom_test" >"$OUT/geom.out" 2>&1 \
    && grep -Fxq "ui_geom_test ok" "$OUT/geom.out"; then
    pass_case "ui_geom_test: remainder/floor/ceiling/work-area fit + std_ui grid identity"
else
    fail_case "ui_geom_test assertions (see $OUT/geom.out)"
    sed 's/^/       /' "$OUT/geom.out" | head -60
fi

echo "== (a) no-CRT Windows build =="
ROOT="$ROOT" DUMP_TARGET="-osw" EXTRA_LIBS="-luser32 -lgdi32" \
    bash "$CROSS" "$ZIG" "$ENTRY" "$OUT/work" "$EXE" >"$OUT/build.log" 2>&1
BUILD_RC=$?
tail -3 "$OUT/build.log" | sed 's/^/       /'
if [ "$BUILD_RC" -eq 0 ] && [ -f "$EXE" ]; then
    pass_case "no-CRT build produced ui_gfx_test.exe"
else
    fail_case "no-CRT build failed (rc=$BUILD_RC; see $OUT/build.log)"
    finish
fi
FILEOUT="$(file "$EXE" 2>/dev/null)"
case "$FILEOUT" in
    *PE32*Intel\ 80386*) pass_case "file: $FILEOUT" ;;
    *) fail_case "not a PE32 i386 executable: ${FILEOUT:-<none>}" ;;
esac
if bash "$CHECK" "$EXE" 9x >"$OUT/imports.log" 2>&1; then
    pass_case "check_win9x_imports.sh 9x PASS"
else
    fail_case "check_win9x_imports.sh 9x FAILED (see $OUT/imports.log)"
fi
if i686-w64-mingw32-objdump -p "$EXE" 2>/dev/null | sed -n 's/.*DLL Name: //p' | grep -qx 'USER32.dll'; then
    pass_case "USER32 import present"
else
    fail_case "USER32 import missing"
fi

echo "== (b) Wine memory-mode token/draw/scroll gate =="
if ( cd "$OUT/run" && timeout 120 wine "$EXE" ) >"$OUT/run.log" 2>&1 \
    && grep -Fq "ui_gfx_test ok" "$OUT/run.log" \
    && grep -Fq "token_unknown_16 1" "$OUT/run.log" \
    && grep -Fq "token_unknown_255 1" "$OUT/run.log" \
    && grep -Fq "shared_presenter_info 1" "$OUT/run.log" \
    && grep -Fq "shared_work_map 1" "$OUT/run.log"; then
    pass_case "token mapping + unknown rejection + draw/scroll (memory mode)"
else
    fail_case "memory-mode assertions failed (see $OUT/run.log)"
fi
CONTRAST_OK=$(grep -c "contrast_text 1" "$OUT/run.log" 2>/dev/null || true)
CONTRAST_BAD=$(grep -c "contrast_text 0" "$OUT/run.log" 2>/dev/null || true)
if [ "$CONTRAST_OK" -ge 8 ] && [ "$CONTRAST_BAD" -eq 0 ] \
    && grep -Fq "contrast_link 1" "$OUT/run.log" \
    && grep -Fq "contrast_caret 1" "$OUT/run.log" \
    && grep -Fq "theme_independent_tokens 1" "$OUT/run.log"; then
    pass_case "solarized/white contrast + theme-independent token dump"
else
    fail_case "token/contrast assertions failed (ok=$CONTRAST_OK bad=$CONTRAST_BAD; see $OUT/run.log)"
fi
sed 's/^/       /' "$OUT/run.log" | tail -20

echo "== (c) Xvfb + Wine windowed adapter =="
wineserver -k >/dev/null 2>&1 || true
export WINEPREFIX="$OUT/wineprefix_x"
export WINEARCH=win32
DISPLAY_NUM=":78"
export DISPLAY="$DISPLAY_NUM"
Xvfb "$DISPLAY_NUM" -screen 0 1280x1024x24 -nolisten tcp >"$OUT/window/xvfb.log" 2>&1 &
XVFB_PID=$!
i=0
while [ "$i" -lt 50 ]; do
    if xdpyinfo >/dev/null 2>&1; then break; fi
    sleep 0.1
    i=$((i + 1))
done
if ! xdpyinfo >/dev/null 2>&1; then
    fail_case "Xvfb did not come up on $DISPLAY_NUM"
    finish
fi
pass_case "Xvfb up on $DISPLAY_NUM"
if command -v wineboot >/dev/null 2>&1; then
    timeout 180 wineboot -i >"$OUT/window/wineboot.log" 2>&1 || true
fi
if ( cd "$OUT/window" && timeout 120 wine "$EXE" --window ) >"$OUT/window.log" 2>&1 \
    && grep -Fq "UI_GFX_WINDOW OK" "$OUT/window.log" \
    && grep -Fq "clipboard_set 1" "$OUT/window.log" \
    && grep -Fq "clipboard_get 1" "$OUT/window.log"; then
    pass_case "windowed std_gfx backend + clipboard (Xvfb/Wine)"
else
    fail_case "windowed adapter failed (see $OUT/window.log)"
fi
sed 's/^/       /' "$OUT/window.log" | tail -20

echo "== (d) forced-GDI windowed parity (Z98_GFX_SOFTWARE=1) =="
if ( cd "$OUT/window" && Z98_GFX_SOFTWARE=1 timeout 120 wine "$EXE" --window ) >"$OUT/window_gdi.log" 2>&1 \
    && grep -Fq "UI_GFX_WINDOW OK" "$OUT/window_gdi.log" \
    && grep -Fq "clipboard_set 1" "$OUT/window_gdi.log" \
    && grep -Fq "clipboard_get 1" "$OUT/window_gdi.log" \
    && grep -Fq "gfx: backend=gdi" "$OUT/window_gdi.log"; then
    pass_case "forced-GDI windowed adapter + clipboard (Z98_GFX_SOFTWARE=1)"
else
    fail_case "forced-GDI windowed parity failed (see $OUT/window_gdi.log)"
fi
sed 's/^/       /' "$OUT/window_gdi.log" | tail -20

echo "== (e) raw input / wheel / focus / resize replay =="
ROOT="$ROOT" DUMP_TARGET="-osw" EXTRA_LIBS="-luser32 -lgdi32" \
    bash "$CROSS" "$ZIG" "$EVENT_TEST" "$OUT/event_work" "$EVENT_EXE" >"$OUT/event_build.log" 2>&1
EVENT_RC=$?
if [ "$EVENT_RC" -eq 0 ] && [ -f "$EVENT_EXE" ] \
    && bash "$CHECK" "$EVENT_EXE" 9x >"$OUT/event_imports.log" 2>&1; then
    pass_case "ui_event_test.exe build + Win9x imports"
else
    fail_case "ui_event_test.exe build/imports failed (rc=$EVENT_RC; see $OUT/event_build.log)"
    tail -20 "$OUT/event_build.log" | sed 's/^/       /'
fi
if ( cd "$OUT/window" && timeout 120 wine "$EVENT_EXE" ) >"$OUT/event.log" 2>&1 \
    && grep -Fq "UI_EVENT_OK" "$OUT/event.log" \
    && grep -Fq "ctrl_s_shortcut 1" "$OUT/event.log" \
    && grep -Fq "ctrl_s_no_leak 1" "$OUT/event.log" \
    && grep -Fq "wheel_target 1" "$OUT/event.log" \
    && grep -Fq "splitter_drag 1" "$OUT/event.log" \
    && grep -Fq "scrollbar_drag 1" "$OUT/event.log" \
    && grep -Fq "focus_in_caret_token 1" "$OUT/event.log" \
    && grep -Fq "resize_actual_grid 1" "$OUT/event.log" \
    && grep -Fq "no_clipped_panes 1" "$OUT/event.log" \
    && grep -Fq "delete_key_code 1" "$OUT/event.log" \
    && grep -Fq "delete_edits 1" "$OUT/event.log" \
    && grep -Fq "matrix_640x480_fit 1" "$OUT/event.log" \
    && grep -Fq "matrix_640x480_clamp 1" "$OUT/event.log" \
    && grep -Fq "matrix_640x480_no_clip 1" "$OUT/event.log" \
    && grep -Fq "matrix_640x480_clear 1" "$OUT/event.log" \
    && grep -Fq "matrix_800x600_fit 1" "$OUT/event.log" \
    && grep -Fq "matrix_800x600_clamp 1" "$OUT/event.log" \
    && grep -Fq "matrix_800x600_no_clip 1" "$OUT/event.log" \
    && grep -Fq "matrix_800x600_remainder 1" "$OUT/event.log" \
    && grep -Fq "matrix_1024x768_fit 1" "$OUT/event.log" \
    && grep -Fq "matrix_1024x768_clamp 1" "$OUT/event.log" \
    && grep -Fq "matrix_1024x768_no_clip 1" "$OUT/event.log" \
    && grep -Fq "matrix_1024x768_remainder 1" "$OUT/event.log"; then
    pass_case "raw key/wheel/focus/resize + splitter/scrollbar drag replay (Xvfb/Wine)"
    pass_case "resolution matrix 640x480/800x600/1024x768 fit/clamp/no-clip/paint"
else
    fail_case "raw input replay failed (see $OUT/event.log)"
    sed 's/^/       /' "$OUT/event.log" | tail -40
fi

finish
