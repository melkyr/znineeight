#!/bin/sh
# run_pause_probe.sh — M12 Task 3 Wine evidence for pause-on-focus.
#
# EVIDENCE ONLY: this script is not part of the native gate. It builds the
# committed tests/pause_probe.zig as a Windows PE32, then under Xvfb+Wine it
# forces gfxTestFocus(false/true) and proves focus_lost/focus_gained reach the
# real loop_gfx.nextWindowInput wrapper and drive pause_flow (pause, no
# auto-resume, C-only resume). If Wine/Xvfb (or the seed compiler) is absent it
# prints a LOUD skip and exits 0.
#
# Env: ZIG compiler (default /tmp/seed151_build/zig1_5_clean)
#      OUT scratch dir (default /tmp/m12_pause_probe)
#      WINEPREFIX defaults under $HOME (never /tmp)

set -u

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../../../.." && pwd)"
ZIG="${ZIG:-/tmp/seed151_build/zig1_5_clean}"
OUT="${OUT:-/tmp/m12_pause_probe}"
CROSS="$ROOT/scripts/win32_cross/cross_nocrt.sh"
ENTRY="examples/z98/undersanded/tests/pause_probe.zig"

rm -rf "$OUT"
mkdir -p "$OUT"

if [ ! -x "$ZIG" ]; then
    echo "EVIDENCE-SKIP: pause probe compiler missing at $ZIG (not built)"
    exit 0
fi
if [ ! -f "$CROSS" ]; then
    echo "EVIDENCE-SKIP: cross harness missing at $CROSS"
    exit 0
fi

ROOT="$ROOT" \
DUMP_TARGET="-osw" \
EXTRA_LIBS="-luser32 -lgdi32 -lwinmm" \
    bash "$CROSS" "$ZIG" "$ENTRY" "$OUT/work" "$OUT/pause_probe.exe" \
    >"$OUT/build.log" 2>&1
if [ $? -ne 0 ] || [ ! -f "$OUT/pause_probe.exe" ]; then
    echo "EVIDENCE-FAIL: pause probe did not build (see $OUT/build.log)"
    tail -20 "$OUT/build.log" | sed 's/^/       /'
    exit 1
fi
echo "ok   - pause_probe.exe built (no-CRT, -osw, user32+gdi32+winmm)"

MISSING=""
for tool in wine wineserver Xvfb xdpyinfo; do
    command -v "$tool" >/dev/null 2>&1 || MISSING="$MISSING $tool"
done
if [ -n "$MISSING" ]; then
    echo "EVIDENCE-SKIP: LOUD SKIP — pause probe Wine/Xvfb run not executed (missing:$MISSING)"
    echo "operator-hardware: run pause_probe.exe on Win98 and confirm 'PAUSEPROBE ok'"
    exit 0
fi
if [ -z "${HOME:-}" ]; then
    echo "EVIDENCE-SKIP: LOUD SKIP — pause probe Wine prefix needs \$HOME (unset)"
    exit 0
fi

export WINEARCH=win32
export WINEDEBUG="${WINEDEBUG:--all}"
export WINEPREFIX="$HOME/.cache/m12_pause_probe_wineprefix"
mkdir -p "$WINEPREFIX"
wineserver -k >/dev/null 2>&1 || true

DISPLAY_NUM=":89"
export DISPLAY="$DISPLAY_NUM"
Xvfb "$DISPLAY_NUM" -screen 0 1024x768x24 -nolisten tcp \
    >"$OUT/xvfb.log" 2>&1 &
XVFB_PID=$!
i=0
while [ "$i" -lt 50 ]; do
    if xdpyinfo >/dev/null 2>&1; then break; fi
    sleep 0.1
    i=$((i + 1))
done
if ! xdpyinfo >/dev/null 2>&1; then
    kill "$XVFB_PID" 2>/dev/null || true
    wait "$XVFB_PID" 2>/dev/null || true
    echo "EVIDENCE-FAIL: Xvfb did not come up on $DISPLAY_NUM (see $OUT/xvfb.log)"
    exit 1
fi

timeout 180 wineboot -i >"$OUT/wineboot.log" 2>&1 || true
( cd "$OUT" && timeout 120 wine ./pause_probe.exe </dev/null ) >"$OUT/probe.log" 2>&1
PROBE_RC=$?

kill "$XVFB_PID" 2>/dev/null || true
wait "$XVFB_PID" 2>/dev/null || true
wineserver -k >/dev/null 2>&1 || true

if [ "$PROBE_RC" -eq 0 ] \
    && grep -q 'PAUSEPROBE focus_lost=1' "$OUT/probe.log" \
    && grep -q 'PAUSEPROBE paused=1' "$OUT/probe.log" \
    && grep -q 'PAUSEPROBE focus_gained=1' "$OUT/probe.log" \
    && grep -q 'PAUSEPROBE no_auto_resume=1' "$OUT/probe.log" \
    && grep -q 'PAUSEPROBE c_only_resume=1' "$OUT/probe.log" \
    && grep -q 'PAUSEPROBE ok' "$OUT/probe.log"; then
    echo "EVIDENCE-PASS: pause probe focus_lost/gained delivered and drove pause_flow (log $OUT/probe.log)"
else
    echo "EVIDENCE-FAIL: pause probe rc=$PROBE_RC (see $OUT/probe.log)"
    tail -20 "$OUT/probe.log" | sed 's/^/       /'
    exit 1
fi
exit 0
