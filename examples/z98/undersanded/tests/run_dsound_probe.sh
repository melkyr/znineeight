#!/bin/sh
# run_dsound_probe.sh — M12 DirectSound SLOW evidence (spec §31, §34).
#
# EVIDENCE ONLY: this script is never part of the native gate. It cross-builds
# tests/dsound_probe.zig as a Win32 PE32, stages the committed WAVs beside it,
# and under Wine exercises audio open / WAV load / play / stop / replay /
# SetVolume on the static buffers. Markers are deterministic. If Wine, the
# seed compiler, or a DirectSound device is absent it prints a LOUD skip and
# exits 0 (audio is never fatal).
#
# Env: ZIG compiler (default /tmp/seed151_build/zig1_5_clean)
#      OUT scratch dir (default /tmp/m12_dsound_probe)
#      WINEPREFIX defaults under $HOME (never /tmp)

set -u

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
UNDDIR="$(cd "$SCRIPT_DIR/.." && pwd)"
ROOT="$(cd "$UNDDIR/../../.." && pwd)"
ZIG="${ZIG:-/tmp/seed151_build/zig1_5_clean}"
OUT="${OUT:-/tmp/m12_dsound_probe}"
CROSS="$ROOT/scripts/win32_cross/cross_nocrt.sh"
ENTRY="examples/z98/undersanded/tests/dsound_probe.zig"

rm -rf "$OUT"
mkdir -p "$OUT"

if [ ! -x "$ZIG" ]; then
    echo "EVIDENCE-SKIP: dsound probe compiler missing at $ZIG (not built)"
    exit 0
fi
if [ ! -f "$CROSS" ]; then
    echo "EVIDENCE-SKIP: cross harness missing at $CROSS"
    exit 0
fi

ROOT="$ROOT" \
DUMP_TARGET="-osw" \
EXTRA_LIBS="-lwinmm" \
    bash "$CROSS" "$ZIG" "$ENTRY" "$OUT/work" "$OUT/dsound_probe.exe" \
    >"$OUT/build.log" 2>&1
if [ $? -ne 0 ] || [ ! -f "$OUT/dsound_probe.exe" ]; then
    echo "EVIDENCE-FAIL: dsound probe did not build (see $OUT/build.log)"
    tail -20 "$OUT/build.log" | sed 's/^/       /'
    exit 1
fi
echo "ok   - dsound_probe.exe built (no-CRT, -osw, winmm)"

cp -R "$UNDDIR/assets" "$OUT/assets" || {
    echo "EVIDENCE-FAIL: could not stage assets/audio beside the probe"
    exit 1
}

if ! command -v wine >/dev/null 2>&1; then
    echo "EVIDENCE-SKIP: LOUD SKIP — dsound probe Wine run not executed (wine missing)"
    echo "operator-hardware: run dsound_probe.exe on Win98 and confirm 'DSPROBE ok'"
    exit 0
fi
if [ -z "${HOME:-}" ]; then
    echo "EVIDENCE-SKIP: LOUD SKIP — dsound probe Wine prefix needs \$HOME (unset)"
    exit 0
fi

export WINEARCH=win32
export WINEDEBUG="${WINEDEBUG:--all}"
export WINEPREFIX="$HOME/.cache/m12_dsound_probe_wineprefix"
mkdir -p "$WINEPREFIX"
wineserver -k >/dev/null 2>&1 || true

timeout 180 wineboot -i >"$OUT/wineboot.log" 2>&1 || true
( cd "$OUT" && timeout 120 wine ./dsound_probe.exe </dev/null ) >"$OUT/probe.log" 2>&1
PROBE_RC=$?

wineserver -k >/dev/null 2>&1 || true

if grep -q '^DSPROBE skip no-device$' "$OUT/probe.log"; then
    echo "EVIDENCE-SKIP: LOUD SKIP — dsound probe found no DirectSound device (log $OUT/probe.log)"
    echo "operator-hardware: run dsound_probe.exe on Win98 and confirm 'DSPROBE ok'"
    exit 0
fi

if [ "$PROBE_RC" -eq 0 ] \
    && grep -q '^DSPROBE open=1$' "$OUT/probe.log" \
    && grep -q '^DSPROBE load=bosskill$' "$OUT/probe.log" \
    && grep -q '^DSPROBE replay=hit$' "$OUT/probe.log" \
    && grep -q '^DSPROBE play=ambient$' "$OUT/probe.log" \
    && grep -q '^DSPROBE stop=ambient$' "$OUT/probe.log" \
    && grep -q '^DSPROBE volume=0$' "$OUT/probe.log" \
    && grep -q '^DSPROBE close=1$' "$OUT/probe.log" \
    && grep -q '^DSPROBE ok$' "$OUT/probe.log"; then
    echo "EVIDENCE-PASS: dsound probe open/load/play/stop/replay/volume (log $OUT/probe.log)"
else
    echo "EVIDENCE-FAIL: dsound probe rc=$PROBE_RC (see $OUT/probe.log)"
    tail -20 "$OUT/probe.log" | sed 's/^/       /'
    exit 1
fi
exit 0
