#!/bin/sh
# tier_win32.sh — z9gb Win32 backend tier.
#
# Task 1 scope: build the Win32-only std_ddraw compatibility probe through the
# no-CRT mingw harness with -osw, pass the closed-world 9x import gate (no
# static DDRAW.DLL), and run the real exe under Wine/Xvfb at --scale 2 --frames
# 1. The windowed framebuffer checksum must equal the headless source checksum
# and the first pixel must be the solid probe colour 0x00123456.
#
# M6 adds the shared RGB32+scaled pixel presenter probe (scale 1..4 readback +
# presenter kind/stats), migrates the DInput/DSound probes to gfxPxWindowHandle,
# and asserts the production win32 backend uses std_gfx_px rather than
# std_ddraw.
#
# Task 5 adds section (d): build the real z9gb CLI with -osw, pass the 9x import
# gate with no static DSOUND.DLL/DINPUT8.DLL, run --windowed for 120 frames
# under Wine, check rss_kb, and require the windowed framebuffer to match a
# headless run over the same ROM/frame count. `--smoke` runs only section (d).
#
# Task 6 adds section (e): the named homebrew 2048.gb Wine performance
# evidence. It builds an -O2 no-CRT Win32 z9gb, runs --windowed --frames 600
# with audio on under Wine, and measures the rendered-frame window with a QPC
# launcher. `--perf` runs only section (e). Missing/hash-mismatched ROM is
# SKIP/FAIL. Wine fps is evidence only and never fails this tier; the
# authoritative gate is host headless in tier_perf.sh. Wine numbers are Wine
# evidence, never Win98.
#
# Env: ZIG       compiler (first positional arg, else $ZIG, else seed path)
#      OUT       scratch dir (default /tmp/z9gb_tier_win32)
#      Z9GB_ROM_DIR ROM root (default /tmp/z9gb_roms, else testdata/roms)
#
# Exits non-zero on any failure.

set -u

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
Z9DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
ROOT="$(cd "$Z9DIR/../../.." && pwd)"
ZIG="${ZIG:-/tmp/z9gb_p2_seed/zig1_5_clean}"
SMOKE_ONLY=0
PERF_ONLY=0
for arg in "$@"; do
    case "$arg" in
        --smoke) SMOKE_ONLY=1 ;;
        --perf) PERF_ONLY=1 ;;
        *) ZIG="$arg" ;;
    esac
done
OUT="${OUT:-/tmp/z9gb_tier_win32}"
CROSS="$ROOT/scripts/win32_cross/cross_nocrt.sh"
CHECK="$ROOT/scripts/win32_cross/check_win9x_imports.sh"

PASSES=0
FAILS=0
SKIPS=0
pass_case() { echo "ok   - $1"; PASSES=$((PASSES + 1)); }
fail_case() { echo "FAIL - $1"; FAILS=$((FAILS + 1)); }
skip_case() { echo "SKIP - $1"; SKIPS=$((SKIPS + 1)); }

if [ ! -x "$ZIG" ]; then
    echo "FAIL: compiler not found: $ZIG"
    exit 1
fi
for tool in i686-w64-mingw32-gcc i686-w64-mingw32-objdump file md5sum od wine xvfb-run timeout; do
    if ! command -v "$tool" >/dev/null 2>&1; then
        echo "FAIL: required host tool not found: $tool"
        exit 1
    fi
done

rm -rf "$OUT"
mkdir -p "$OUT"

if [ -n "${Z9GB_ROM_DIR:-}" ]; then
    ROM_DIR="$Z9GB_ROM_DIR"
elif [ -d /tmp/z9gb_roms ]; then
    ROM_DIR=/tmp/z9gb_roms
elif [ -d "$Z9DIR/testdata/roms" ]; then
    ROM_DIR="$Z9DIR/testdata/roms"
else
    ROM_DIR=/tmp/z9gb_roms
fi

if [ "$SMOKE_ONLY" -eq 0 ] && [ "$PERF_ONLY" -eq 0 ]; then

echo "== (a) std_ddraw Win32 probe =="
if OUT="$OUT/ddraw" ZIG="$ZIG" sh "$SCRIPT_DIR/run_ddraw_probe.sh" "$ZIG" \
    >"$OUT/ddraw_probe.log" 2>&1; then
    pass_case "run_ddraw_probe.sh PASS"
else
    fail_case "run_ddraw_probe.sh FAILED (see $OUT/ddraw_probe.log)"
fi
sed 's/^/       /' "$OUT/ddraw_probe.log"

EXE="$OUT/ddraw/ddraw_probe.exe"
if [ -f "$EXE" ]; then
    if bash "$CHECK" "$EXE" 9x >"$OUT/imports.log" 2>&1; then
        pass_case "check_win9x_imports.sh 9x PASS (tier re-check)"
    else
        fail_case "check_win9x_imports.sh 9x FAILED (see $OUT/imports.log)"
    fi
    DLLS="$(i686-w64-mingw32-objdump -p "$EXE" 2>/dev/null \
        | sed -n 's/.*DLL Name: //p' | tr -d '\r' | tr '[:lower:]' '[:upper:]' | sort -u)"
    if echo "$DLLS" | grep -qx 'DDRAW.DLL'; then
        fail_case "DDRAW.DLL imported (must be loaded dynamically)"
    else
        pass_case "no DDRAW.DLL import (loaded dynamically)"
    fi
else
    fail_case "ddraw_probe.exe missing"
fi

if grep -q '^DDRAW_PROBE PASS$' "$OUT/ddraw_probe.log" 2>/dev/null; then
    pass_case "probe marker DDRAW_PROBE PASS"
else
    fail_case "probe marker DDRAW_PROBE PASS missing"
fi

if grep -q '^[[:space:]]*readback scale=2 PASS' "$OUT/ddraw_probe.log" 2>/dev/null \
    && grep -q '^[[:space:]]*readback scale=4 PASS' "$OUT/ddraw_probe.log" 2>/dev/null; then
    pass_case "legacy std_ddraw readback at scale 2 and 4 (GDI GetPixel)"
else
    fail_case "legacy std_ddraw readback at scale 2/4 missing or failed"
fi

echo
echo "== (a2) shared RGB32+scaled pixel presenter probe =="
if OUT="$OUT/gfx_px" ZIG="$ZIG" sh "$SCRIPT_DIR/run_gfx_px_probe.sh" "$ZIG" \
    >"$OUT/gfx_px_probe.log" 2>&1; then
    pass_case "run_gfx_px_probe.sh PASS"
else
    fail_case "run_gfx_px_probe.sh FAILED (see $OUT/gfx_px_probe.log)"
fi
sed 's/^/       /' "$OUT/gfx_px_probe.log"
PEXE="$OUT/gfx_px/gfx_px_probe.exe"
if [ -f "$PEXE" ]; then
    if bash "$CHECK" "$PEXE" 9x >"$OUT/gfx_px_imports.log" 2>&1; then
        pass_case "check_win9x_imports.sh 9x PASS (gfx px)"
    else
        fail_case "check_win9x_imports.sh 9x FAILED (see $OUT/gfx_px_imports.log)"
    fi
else
    fail_case "gfx_px_probe.exe missing"
fi
if grep -q '^GFX_PX_PROBE PASS$' "$OUT/gfx_px_probe.log" 2>/dev/null; then
    pass_case "probe marker GFX_PX_PROBE PASS"
else
    fail_case "probe marker GFX_PX_PROBE PASS missing"
fi
if grep -q '^[[:space:]]*pxprobe scale=1 PASS' "$OUT/gfx_px_probe.log" 2>/dev/null \
    && grep -q '^[[:space:]]*pxprobe scale=2 PASS' "$OUT/gfx_px_probe.log" 2>/dev/null \
    && grep -q '^[[:space:]]*pxprobe scale=3 PASS' "$OUT/gfx_px_probe.log" 2>/dev/null \
    && grep -q '^[[:space:]]*pxprobe scale=4 PASS' "$OUT/gfx_px_probe.log" 2>/dev/null; then
    pass_case "shared RGB32 scale 1..4 readback + presenter stats"
else
    fail_case "shared RGB32 scale 1..4 readback/stats missing or failed"
fi

echo
echo "== (a3) z9gb shared presenter wiring source =="
Z9GB_WIN32_SRC="$Z9DIR/platform/win32.zig"
if grep -Fq 'std_gfx_px.zig' "$Z9GB_WIN32_SRC" \
    && grep -Fq 'gfxPxOpenRgb32' "$Z9GB_WIN32_SRC" \
    && grep -Fq 'gfxPxRgb32Lock' "$Z9GB_WIN32_SRC" \
    && grep -Fq 'gfxPxDamage' "$Z9GB_WIN32_SRC" \
    && grep -Fq 'gfxPxPresentScaled' "$Z9GB_WIN32_SRC" \
    && grep -Fq 'gfxPxWindowHandle' "$Z9GB_WIN32_SRC" \
    && grep -Fq 'gfxPxPollEvent' "$Z9GB_WIN32_SRC" \
    && ! grep -Fq 'std_ddraw_pal' "$Z9GB_WIN32_SRC" \
    && ! grep -Fq '@import("std_ddraw' "$Z9GB_WIN32_SRC"; then
    pass_case "win32.zig uses shared RGB32+scaled presenter and gfxPxWindowHandle"
else
    fail_case "win32.zig missing shared presenter wiring or still imports std_ddraw"
fi
if grep -Fq 'gfxPxWindowHandle' "$SCRIPT_DIR/run_dinput_probe.sh" \
    && grep -Fq 'gfxPxWindowHandle' "$SCRIPT_DIR/run_dsound_probe.sh"; then
    pass_case "DInput/DSound probes wire gfxPxWindowHandle"
else
    fail_case "DInput/DSound probe gfxPxWindowHandle wiring missing"
fi

echo
echo "== (b) std_dinput Win32 probe =="
if OUT="$OUT/dinput" ZIG="$ZIG" sh "$SCRIPT_DIR/run_dinput_probe.sh" "$ZIG" \
    >"$OUT/dinput_probe.log" 2>&1; then
    pass_case "run_dinput_probe.sh PASS"
else
    fail_case "run_dinput_probe.sh FAILED (see $OUT/dinput_probe.log)"
fi
sed 's/^/       /' "$OUT/dinput_probe.log"

DEXE="$OUT/dinput/dinput_probe.exe"
if [ -f "$DEXE" ]; then
    if bash "$CHECK" "$DEXE" 9x >"$OUT/dinput_imports.log" 2>&1; then
        pass_case "check_win9x_imports.sh 9x PASS (dinput)"
    else
        fail_case "check_win9x_imports.sh 9x FAILED (see $OUT/dinput_imports.log)"
    fi
    DDLLS="$(i686-w64-mingw32-objdump -p "$DEXE" 2>/dev/null \
        | sed -n 's/.*DLL Name: //p' | tr -d '\r' | tr '[:lower:]' '[:upper:]' | sort -u)"
    if echo "$DDLLS" | grep -qx 'DINPUT8.DLL'; then
        fail_case "DINPUT8.DLL imported (must be loaded dynamically)"
    else
        pass_case "no DINPUT8.DLL import (loaded dynamically)"
    fi
else
    fail_case "dinput_probe.exe missing"
fi

if grep -q '^DINPUT_PROBE PASS$' "$OUT/dinput_probe.log" 2>/dev/null; then
    pass_case "probe marker DINPUT_PROBE PASS"
else
    fail_case "probe marker DINPUT_PROBE PASS missing"
fi

if grep -Eq '^[[:space:]]*dinput=(ok|fallback)$' "$OUT/dinput_probe.log" 2>/dev/null; then
    pass_case "dinput backend line (ok or fallback)"
else
    fail_case "dinput backend line missing"
fi

echo
echo "== (c) std_dsound Win32 probe =="
if OUT="$OUT/dsound" ZIG="$ZIG" sh "$SCRIPT_DIR/run_dsound_probe.sh" "$ZIG" \
    >"$OUT/dsound_probe.log" 2>&1; then
    pass_case "run_dsound_probe.sh PASS"
else
    fail_case "run_dsound_probe.sh FAILED (see $OUT/dsound_probe.log)"
fi
sed 's/^/       /' "$OUT/dsound_probe.log"

SEXE="$OUT/dsound/dsound_probe.exe"
if [ -f "$SEXE" ]; then
    if bash "$CHECK" "$SEXE" 9x >"$OUT/dsound_imports.log" 2>&1; then
        pass_case "check_win9x_imports.sh 9x PASS (dsound)"
    else
        fail_case "check_win9x_imports.sh 9x FAILED (see $OUT/dsound_imports.log)"
    fi
    SDLLS="$(i686-w64-mingw32-objdump -p "$SEXE" 2>/dev/null \
        | sed -n 's/.*DLL Name: //p' | tr -d '\r' | tr '[:lower:]' '[:upper:]' | sort -u)"
    if echo "$SDLLS" | grep -qx 'DSOUND.DLL'; then
        fail_case "DSOUND.DLL imported (must be loaded dynamically)"
    else
        pass_case "no DSOUND.DLL import (loaded dynamically)"
    fi
else
    fail_case "dsound_probe.exe missing"
fi

if grep -q '^DSOUND_PROBE PASS$' "$OUT/dsound_probe.log" 2>/dev/null; then
    pass_case "probe marker DSOUND_PROBE PASS"
else
    fail_case "probe marker DSOUND_PROBE PASS missing"
fi

if grep -Eq '^[[:space:]]*backend=(1|2) queued=[0-9]+$' "$OUT/dsound_probe.log" 2>/dev/null; then
    pass_case "dsound backend line (DirectSound or waveOut fallback)"
else
    fail_case "dsound backend line missing"
fi

if grep -q '^[[:space:]]*UNDERRUN_PASS$' "$OUT/dsound_probe.log" 2>/dev/null; then
    pass_case "DirectSound long-stall underrun regression PASS"
else
    fail_case "DirectSound long-stall underrun regression missing"
fi

if grep -q '^[[:space:]]*STRESS_PASS$' "$OUT/dsound_probe.log" 2>/dev/null; then
    pass_case "waveOut busy-buffer stress regression PASS"
else
    fail_case "waveOut busy-buffer stress regression missing"
fi

fi # SMOKE_ONLY == 0

if [ "$PERF_ONLY" -eq 0 ]; then

echo
echo "== (d) z9gb Win32 windowed smoke =="
Z9GB_DIR="$OUT/z9gb"
Z9GB_EXE="$Z9GB_DIR/z9gb.exe"
mkdir -p "$Z9GB_DIR"

if ROOT="$ROOT" EXTRA_LIBS="-luser32 -lgdi32 -lwinmm" \
    DUMP_TARGET="-osw -I $ROOT/sf/src" \
    bash "$CROSS" "$ZIG" examples/z98/z9gb/main.zig "$Z9GB_DIR/work" "$Z9GB_EXE" \
    >"$OUT/z9gb_build.log" 2>&1 && [ -f "$Z9GB_EXE" ]; then
    pass_case "z9gb no-CRT -osw build produced z9gb.exe"
else
    fail_case "z9gb no-CRT -osw build failed (see $OUT/z9gb_build.log)"
fi
tail -5 "$OUT/z9gb_build.log" 2>/dev/null | sed 's/^/       /'

if [ -f "$Z9GB_EXE" ]; then
    ZFILE="$(file "$Z9GB_EXE" 2>/dev/null)"
    case "$ZFILE" in
        *PE32*Intel\ 80386*) pass_case "z9gb file: $ZFILE" ;;
        *) fail_case "z9gb is not a PE32 i386 executable: ${ZFILE:-<none>}" ;;
    esac
    if bash "$CHECK" "$Z9GB_EXE" 9x >"$OUT/z9gb_imports.log" 2>&1; then
        pass_case "check_win9x_imports.sh 9x PASS (z9gb)"
    else
        fail_case "check_win9x_imports.sh 9x FAILED (see $OUT/z9gb_imports.log)"
    fi
    sed 's/^/       /' "$OUT/z9gb_imports.log"
    ZDLLS="$(i686-w64-mingw32-objdump -p "$Z9GB_EXE" 2>/dev/null \
        | sed -n 's/.*DLL Name: //p' | tr -d '\r' | tr '[:lower:]' '[:upper:]' | sort -u)"
    echo "$ZDLLS" | sed 's/^/       DLL /'
    if echo "$ZDLLS" | grep -qx 'DSOUND.DLL'; then
        fail_case "z9gb imports DSOUND.DLL (must be loaded dynamically)"
    else
        pass_case "z9gb has no DSOUND.DLL import (loaded dynamically)"
    fi
    if echo "$ZDLLS" | grep -qx 'DINPUT8.DLL'; then
        fail_case "z9gb imports DINPUT8.DLL (must be loaded dynamically)"
    else
        pass_case "z9gb has no DINPUT8.DLL import (loaded dynamically)"
    fi
    if echo "$ZDLLS" | grep -qx 'DDRAW.DLL'; then
        fail_case "z9gb imports DDRAW.DLL (must be loaded dynamically)"
    else
        pass_case "z9gb has no DDRAW.DLL import (loaded dynamically)"
    fi
else
    fail_case "z9gb file checks skipped (build produced no exe)"
fi

if [ -x /usr/bin/time ]; then
    Z9GB_HOME="$Z9GB_DIR/home"
    mkdir -p "$Z9GB_HOME"
    printf 'pcm.!default { type null }\nctl.!default { type null }\n' >"$Z9GB_HOME/.asoundrc"
    HOME="$Z9GB_HOME"
    export HOME
    WINEPREFIX="$Z9GB_DIR/wineprefix"
    export WINEPREFIX
    WINEARCH=win32
    export WINEARCH
    WINEDEBUG="${WINEDEBUG:--all}"
    export WINEDEBUG
    wineserver -k >/dev/null 2>&1 || true
    wineboot -u >"$OUT/z9gb_wineboot.log" 2>&1 || true
    wine reg add 'HKCU\Software\Wine\Drivers' /v Audio /t REG_SZ /d alsa /f >/dev/null 2>&1 || true

    ROM="$Z9DIR/testdata/synth/minimal.gb"
    WIN_FB_OFF="$Z9GB_DIR/windowed_off.fb"
    WIN_FB_ON="$Z9GB_DIR/windowed_on.fb"
    WIN_FB="$WIN_FB_OFF"
    HEAD_FB="$Z9GB_DIR/headless.fb"
    LOG_OFF="$OUT/z9gb_windowed_off.log"
    LOG_ON="$OUT/z9gb_windowed_on.log"
    Z9GB_OK=0
    ATTEMPT=1
    while [ "$ATTEMPT" -le 3 ]; do
        rm -f "$WIN_FB_OFF"
        if timeout 300 /usr/bin/time -f '%M' -o "$OUT/z9gb_rss.txt" \
            xvfb-run -a -s "-screen 0 1024x768x24" \
            wine "$Z9GB_EXE" --windowed --no-dynarec --scale 2 --frames 120 --rom "$ROM" --fb-out "$WIN_FB_OFF" \
            >"$LOG_OFF" 2>&1 \
            && [ -s "$WIN_FB_OFF" ]; then
            Z9GB_OK=1
            break
        fi
        ATTEMPT=$((ATTEMPT + 1))
        wineserver -k >/dev/null 2>&1 || true
    done
    if [ "$Z9GB_OK" = "1" ]; then
        pass_case "z9gb --windowed --no-dynarec --frames 120 exited 0 (attempt $ATTEMPT)"
    else
        fail_case "z9gb --windowed --no-dynarec --frames 120 failed after $ATTEMPT attempts (see $LOG_OFF)"
    fi
    sed 's/^/       /' "$LOG_OFF" 2>/dev/null || true
    INPUT_LINES="$(grep -Ec '^z9gb: input=(dinput8|fallback) audio=(dsound|waveout)' "$LOG_OFF" 2>/dev/null)"
    if [ "$INPUT_LINES" = "1" ]; then
        pass_case "z9gb --no-dynarec startup backend line (input/audio)"
    else
        fail_case "z9gb --no-dynarec startup backend line missing or repeated (count=${INPUT_LINES:-0})"
    fi

    Z9GB_ON_OK=0
    ATTEMPT=1
    while [ "$ATTEMPT" -le 3 ]; do
        rm -f "$WIN_FB_ON"
        if timeout 300 xvfb-run -a -s "-screen 0 1024x768x24" \
            wine "$Z9GB_EXE" --windowed --dynarec --scale 2 --frames 120 --rom "$ROM" --fb-out "$WIN_FB_ON" \
            >"$LOG_ON" 2>&1 \
            && [ -s "$WIN_FB_ON" ]; then
            Z9GB_ON_OK=1
            break
        fi
        ATTEMPT=$((ATTEMPT + 1))
        wineserver -k >/dev/null 2>&1 || true
    done
    if [ "$Z9GB_ON_OK" = "1" ]; then
        pass_case "z9gb --windowed --dynarec --frames 120 exited 0 (attempt $ATTEMPT)"
    else
        fail_case "z9gb --windowed --dynarec --frames 120 failed after $ATTEMPT attempts (see $LOG_ON)"
    fi
    sed 's/^/       /' "$LOG_ON" 2>/dev/null || true
    INPUT_LINES="$(grep -Ec '^z9gb: input=(dinput8|fallback) audio=(dsound|waveout)' "$LOG_ON" 2>/dev/null)"
    if [ "$INPUT_LINES" = "1" ]; then
        pass_case "z9gb --dynarec startup backend line (input/audio)"
    else
        fail_case "z9gb --dynarec startup backend line missing or repeated (count=${INPUT_LINES:-0})"
    fi
    if grep -q '^dynarec=on blocks=' "$LOG_ON"; then
        ON_BLOCKS="$(sed -n 's/^dynarec=on blocks=\([0-9]*\) executed=\([0-9]*\).*/\1/p' "$LOG_ON")"
        ON_EXEC="$(sed -n 's/^dynarec=on blocks=\([0-9]*\) executed=\([0-9]*\).*/\2/p' "$LOG_ON")"
        if [ -n "$ON_BLOCKS" ] && [ "$ON_BLOCKS" -gt 0 ] && [ -n "$ON_EXEC" ] && [ "$ON_EXEC" -gt 0 ]; then
            pass_case "z9gb windowed dynarec anti-vacuous blocks=$ON_BLOCKS executed=$ON_EXEC"
        else
            fail_case "z9gb windowed dynarec anti-vacuous counters"
        fi
    else
        fail_case "z9gb windowed dynarec=on counter line missing"
    fi


    NOAUDIO_LOG="$OUT/z9gb_noaudio.log"
    NOAUDIO_OK=0
    ATTEMPT=1
    while [ "$ATTEMPT" -le 3 ]; do
        if timeout 120 xvfb-run -a -s "-screen 0 1024x768x24" \
            env WINEDLLOVERRIDES="dsound=d" \
            wine "$Z9GB_EXE" --windowed --no-audio --scale 1 --frames 1 --rom "$ROM" \
            >"$NOAUDIO_LOG" 2>&1; then
            NOAUDIO_OK=1
            break
        fi
        ATTEMPT=$((ATTEMPT + 1))
        wineserver -k >/dev/null 2>&1 || true
    done
    if [ "$NOAUDIO_OK" = "1" ]; then
        pass_case "z9gb --windowed --no-audio open smoke with dsound disabled (attempt $ATTEMPT)"
    else
        fail_case "z9gb --windowed --no-audio open failed after $ATTEMPT attempts (see $NOAUDIO_LOG)"
    fi
    sed 's/^/       /' "$NOAUDIO_LOG" 2>/dev/null || true
    NOAUDIO_LINES="$(grep -Ec '^z9gb: input=(dinput8|fallback) audio=off$' "$NOAUDIO_LOG" 2>/dev/null)"
    if [ "$NOAUDIO_LINES" = "1" ]; then
        pass_case "z9gb --no-audio reports audio=off"
    else
        fail_case "z9gb --no-audio startup line missing or wrong (count=${NOAUDIO_LINES:-0})"
    fi
    wineserver -k >/dev/null 2>&1 || true

    if [ -f "$WIN_FB_OFF" ] && [ "$(stat -c %s "$WIN_FB_OFF")" = "92160" ] \
        && [ -f "$WIN_FB_ON" ] && [ "$(stat -c %s "$WIN_FB_ON")" = "92160" ]; then
        pass_case "windowed off/on framebuffers are 92160 bytes"
    else
        fail_case "windowed off/on framebuffer missing or not 92160 bytes"
    fi
    if [ -f "$WIN_FB_OFF" ] && [ -f "$WIN_FB_ON" ]; then
        WIN_OFF_MD5="$(md5sum "$WIN_FB_OFF" | cut -d' ' -f1)"
        WIN_ON_MD5="$(md5sum "$WIN_FB_ON" | cut -d' ' -f1)"
        echo "       windowed --no-dynarec md5 $WIN_OFF_MD5"
        echo "       windowed --dynarec md5 $WIN_ON_MD5"
        if [ "$WIN_OFF_MD5" = "$WIN_ON_MD5" ]; then
            pass_case "windowed framebuffer hash parity (--no-dynarec vs --dynarec)"
        else
            fail_case "windowed framebuffer hash parity (--no-dynarec vs --dynarec)"
        fi
    fi

    RSS="$(tr -d '[:space:]' <"$OUT/z9gb_rss.txt" 2>/dev/null)"
    case "$RSS" in
        ''|*[!0-9]*)
            fail_case "rss_kb is not a positive integer: ${RSS:-<none>}"
            ;;
        *)
            if [ "$RSS" -gt 0 ]; then
                pass_case "rss_kb=$RSS"
            else
                fail_case "rss_kb is not positive: $RSS"
            fi
            ;;
    esac

    wineserver -k >/dev/null 2>&1 || true
    if [ -x "$Z9GB_EXE" ] && timeout 120 wine "$Z9GB_EXE" \
        --headless --frames 120 --rom "$ROM" --fb-out "$HEAD_FB" \
        >"$OUT/z9gb_headless.log" 2>&1; then
        pass_case "z9gb --headless --frames 120 reference exited 0"
    else
        fail_case "z9gb --headless reference failed (see $OUT/z9gb_headless.log)"
    fi
    sed 's/^/       /' "$OUT/z9gb_headless.log" 2>/dev/null || true

    if [ -f "$WIN_FB" ] && [ -f "$HEAD_FB" ]; then
        WIN_MD5="$(md5sum "$WIN_FB" | cut -d' ' -f1)"
        HEAD_MD5="$(md5sum "$HEAD_FB" | cut -d' ' -f1)"
        echo "       windowed md5 $WIN_MD5"
        echo "       headless md5 $HEAD_MD5"
        if [ "$WIN_MD5" = "$HEAD_MD5" ]; then
            pass_case "windowed framebuffer matches headless (same ROM/frame)"
        else
            fail_case "windowed framebuffer differs from headless (same ROM/frame)"
        fi
    else
        fail_case "framebuffer comparison skipped (missing dump)"
    fi
    wineserver -k >/dev/null 2>&1 || true

    echo
    echo "== (d2) z9gb --present-bench schema + scale 1..4 =="
    BENCH_DIR="$OUT/z9gb_bench"
    mkdir -p "$BENCH_DIR"
    BENCH_HEAD_FB="$BENCH_DIR/headless.fb"
    if timeout 120 wine "$Z9GB_EXE" --headless --rom "$ROM" --scale 1 \
        --frames 60 --present-bench --mode shared --scenario pixel_scale \
        --verify --no-audio --fb-out "$BENCH_HEAD_FB" \
        >"$BENCH_DIR/headless.log" 2>&1; then
        pass_case "z9gb --present-bench headless shared exit 0"
    else
        fail_case "z9gb --present-bench headless shared failed (see $BENCH_DIR/headless.log)"
    fi
    if awk -F'\t' '
        NF == 21 && $1 == "PRESENT_METRIC" && $2 == "version=2" \
        && $3 == "mode=shared" && $4 == "scenario=pixel_scale" \
        && $5 == "app=z9gb" && $7 == "presenter=memory" \
        && $8 == "fallback=0" && $11 == "presents=60" { ok = 1 }
        END { exit ok ? 0 : 1 }
    ' "$BENCH_DIR/headless.log" 2>/dev/null; then
        pass_case "z9gb headless shared bench schema (memory presents=60)"
    else
        fail_case "z9gb headless shared bench schema mismatch"
        grep '^PRESENT_METRIC' "$BENCH_DIR/headless.log" 2>/dev/null | sed 's/^/       /'
    fi
    if [ -f "$BENCH_HEAD_FB" ] && [ "$(stat -c %s "$BENCH_HEAD_FB")" = "92160" ]; then
        pass_case "z9gb shared bench headless framebuffer 92160 bytes"
    else
        fail_case "z9gb shared bench headless framebuffer missing/wrong size"
    fi
    BENCH_HEAD_MD5="$(md5sum "$BENCH_HEAD_FB" 2>/dev/null | cut -d' ' -f1)"
    BS_OK=1
    for bs in 1 2 3 4; do
        BFB="$BENCH_DIR/windowed_s$bs.fb"
        BLOG="$BENCH_DIR/windowed_s$bs.log"
        BENCH_W_OK=0
        B_ATTEMPT=1
        while [ "$B_ATTEMPT" -le 3 ]; do
            rm -f "$BFB"
            if timeout 180 xvfb-run -a -s "-screen 0 1024x768x24" \
                wine "$Z9GB_EXE" --windowed --rom "$ROM" --scale "$bs" \
                --frames 60 --present-bench --mode shared --scenario pixel_scale \
                --verify --no-audio --fb-out "$BFB" >"$BLOG" 2>&1 \
                && [ -s "$BFB" ]; then
                BENCH_W_OK=1
                break
            fi
            B_ATTEMPT=$((B_ATTEMPT + 1))
            wineserver -k >/dev/null 2>&1 || true
        done
        if [ "$BENCH_W_OK" -eq 1 ]; then
            pass_case "z9gb --present-bench windowed shared scale=$bs exit 0 (attempt $B_ATTEMPT)"
        else
            fail_case "z9gb --present-bench windowed shared scale=$bs failed after $B_ATTEMPT attempts (see $BLOG)"
            BS_OK=0
            continue
        fi
        if awk -F'\t' '
            NF == 21 && $1 == "PRESENT_METRIC" && $2 == "version=2" \
            && $3 == "mode=shared" && $4 == "scenario=pixel_scale" \
            && $5 == "app=z9gb" \
            && (($7 == "presenter=gdi" && ($8 == "fallback=0" || $8 == "fallback=1")) \
                || ($7 == "presenter=d3d7" && $8 == "fallback=0")) \
            && $11 == "presents=60" { ok = 1 }
            END { exit ok ? 0 : 1 }
        ' "$BLOG" 2>/dev/null; then
            pass_case "z9gb shared bench scale=$bs schema (gdi/d3d7 presents=60)"
        else
            fail_case "z9gb shared bench scale=$bs schema mismatch"
            grep '^PRESENT_METRIC' "$BLOG" 2>/dev/null | sed 's/^/       /'
            BS_OK=0
        fi
        if [ -f "$BFB" ] && [ "$(stat -c %s "$BFB")" = "92160" ]; then
            BMD5="$(md5sum "$BFB" | cut -d' ' -f1)"
            if [ "$BMD5" = "$BENCH_HEAD_MD5" ]; then
                pass_case "z9gb shared bench scale=$bs framebuffer matches headless"
            else
                fail_case "z9gb shared bench scale=$bs framebuffer differs from headless"
                BS_OK=0
            fi
        else
            fail_case "z9gb shared bench scale=$bs framebuffer missing/wrong size"
            BS_OK=0
        fi
        wineserver -k >/dev/null 2>&1 || true
    done
    if [ "$BS_OK" -eq 1 ]; then
        pass_case "z9gb --present-bench shared scales 1..4 verified"
    fi
else
    fail_case "/usr/bin/time unavailable; cannot check rss_kb"
fi

fi # PERF_ONLY == 0

echo
echo "== (e) homebrew 2048.gb Wine performance evidence =="
if [ "$SMOKE_ONLY" -eq 0 ]; then
ROM=""
for cand in "$ROM_DIR/2048.gb" "$ROM_DIR/homebrew/2048.gb"; do
    if [ -f "$cand" ]; then ROM="$cand"; break; fi
done
if [ -z "$ROM" ]; then
    skip_case "2048.gb under $ROM_DIR"
else
    rom_ok=1
    want="$(awk '$2 == "2048.gb" { print $1; exit }' \
        "$Z9DIR/testdata/roms/manifest.sha256" 2>/dev/null)"
    rom_bytes="$(stat -c %s "$ROM" 2>/dev/null)"
    if [ "$rom_bytes" != "32768" ]; then
        rom_ok=0
        fail_case "2048.gb is ${rom_bytes:-<none>} bytes, expected 32768"
    elif command -v sha256sum >/dev/null 2>&1 && [ -n "$want" ]; then
        got="$(sha256sum "$ROM" | cut -d' ' -f1)"
        if [ "$got" != "$want" ]; then
            rom_ok=0
            fail_case "2048.gb sha256 mismatch (got $got, want $want)"
        fi
    fi

    PERF_DIR="$OUT/perf"
    PERF_EXE="$PERF_DIR/z9gb_o2.exe"
    mkdir -p "$PERF_DIR"
    cat >"$PERF_DIR/gcc_o2.sh" <<'SH'
#!/bin/sh
exec i686-w64-mingw32-gcc -O2 "$@"
SH
    chmod +x "$PERF_DIR/gcc_o2.sh"

    if CROSS_GCC="$PERF_DIR/gcc_o2.sh" \
        ROOT="$ROOT" EXTRA_LIBS="-luser32 -lgdi32 -lwinmm" \
        DUMP_TARGET="-osw -I $ROOT/sf/src" \
        bash "$CROSS" "$ZIG" examples/z98/z9gb/main.zig \
        "$PERF_DIR/work" "$PERF_EXE" >"$PERF_DIR/build.log" 2>&1 \
        && [ -f "$PERF_EXE" ]; then
        pass_case "2048 perf: z9gb -O2 no-CRT Win32 build"
    else
        fail_case "2048 perf: Win32 -O2 build failed (see $PERF_DIR/build.log)"
        tail -10 "$PERF_DIR/build.log" 2>/dev/null | sed 's/^/       /'
    fi

    cat >"$PERF_DIR/qpc_launch.c" <<'C'
#include <windows.h>
#include <stdio.h>
#include <string.h>

int main(int argc, char **argv) {
    char cmd[4096];
    size_t n = 0;
    int i;
    STARTUPINFOA si;
    PROCESS_INFORMATION pi;
    LARGE_INTEGER f, t0, t1;
    HWND h = NULL;
    DWORD spins = 0;
    DWORD rc = 0;
    double sec;
    if (argc < 2) return 2;
    cmd[0] = 0;
    for (i = 1; i < argc; i++) {
        const char *a = argv[i];
        size_t al = strlen(a);
        size_t j;
        if (n + al + 4 >= sizeof(cmd)) return 2;
        if (i > 1) cmd[n++] = ' ';
        cmd[n++] = '"';
        for (j = 0; j < al; j++) {
            if (a[j] == '"') cmd[n++] = '\\';
            cmd[n++] = a[j];
        }
        cmd[n++] = '"';
        cmd[n] = 0;
    }
    memset(&si, 0, sizeof(si));
    si.cb = sizeof(si);
    if (!CreateProcessA(NULL, cmd, NULL, NULL, FALSE, 0, NULL, NULL,
                        &si, &pi)) {
        printf("QPC_FOUND=0 CREATE_FAIL=%lu\n", (unsigned long)GetLastError());
        return 3;
    }
    QueryPerformanceFrequency(&f);
    while (!h && spins < 60000) {
        h = FindWindowA("z98gfxwnd", NULL);
        if (!h) Sleep(1);
        spins++;
    }
    if (!h) {
        TerminateProcess(pi.hProcess, 1);
        WaitForSingleObject(pi.hProcess, 1000);
        CloseHandle(pi.hThread);
        CloseHandle(pi.hProcess);
        printf("QPC_FOUND=0 QPC_WAIT_MS=%lu\n", (unsigned long)spins);
        return 4;
    }
    QueryPerformanceCounter(&t0);
    WaitForSingleObject(pi.hProcess, INFINITE);
    QueryPerformanceCounter(&t1);
    GetExitCodeProcess(pi.hProcess, &rc);
    CloseHandle(pi.hThread);
    CloseHandle(pi.hProcess);
    sec = (double)(t1.QuadPart - t0.QuadPart) / (double)f.QuadPart;
    printf("QPC_FOUND=1 QPC_WAIT_MS=%lu QPC_SECONDS=%.6f CHILD_RC=%lu\n",
           (unsigned long)spins, sec, (unsigned long)rc);
    return 0;
}
C

    if i686-w64-mingw32-gcc -O2 -o "$PERF_DIR/qpc_launch.exe" \
        "$PERF_DIR/qpc_launch.c" >"$PERF_DIR/qpc_build.log" 2>&1; then
        pass_case "2048 perf: QPC launcher built"
    else
        fail_case "2048 perf: QPC launcher build failed"
        tail -10 "$PERF_DIR/qpc_build.log" | sed 's/^/       /'
    fi

    if [ -f "$PERF_EXE" ] && [ -f "$PERF_DIR/qpc_launch.exe" ] \
        && [ "$rom_ok" = "1" ]; then
        PERF_HOME="$PERF_DIR/home"
        mkdir -p "$PERF_HOME"
        printf 'pcm.!default { type null }\nctl.!default { type null }\n' \
            >"$PERF_HOME/.asoundrc"
        HOME="$PERF_HOME"
        export HOME
        WINEPREFIX="$PERF_DIR/wineprefix"
        export WINEPREFIX
        WINEARCH=win32
        export WINEARCH
        WINEDEBUG="${WINEDEBUG:--all}"
        export WINEDEBUG
        wineserver -k >/dev/null 2>&1 || true
        xvfb-run -a -s "-screen 0 1024x768x24" wineboot -u \
            >"$PERF_DIR/wineboot.log" 2>&1 || true
        wine reg add 'HKCU\Software\Wine\Drivers' /v Audio /t REG_SZ /d alsa /f \
            >/dev/null 2>&1 || true

        timeout 300 /usr/bin/time -f 'wall=%e cpu_user=%U cpu_sys=%S rss_kb=%M' \
            -o "$PERF_DIR/time.txt" \
            xvfb-run -a -s "-screen 0 1024x768x24" \
            wine "$PERF_EXE" --windowed --scale 2 --frames 600 --audio \
            --rom "$ROM" --fb-out "$PERF_DIR/2048.fb" \
            >"$PERF_DIR/windowed.log" 2>&1
        timed_rc=$?
        if [ "$timed_rc" -eq 0 ] && [ -s "$PERF_DIR/2048.fb" ]; then
            pass_case "2048 perf: Wine --windowed --frames 600 exit 0 with framebuffer"
        else
            fail_case "2048 perf: Wine --windowed --frames 600 failed (rc=$timed_rc)"
        fi

        timeout 300 xvfb-run -a -s "-screen 0 1024x768x24" \
            wine "$PERF_DIR/qpc_launch.exe" "$PERF_EXE" \
            --windowed --scale 2 --frames 600 --audio \
            --rom "$ROM" --fb-out "$PERF_DIR/2048_qpc.fb" \
            >"$PERF_DIR/qpc.log" 2>&1
        qpc_rc=$?
        qpc_sec="$(sed -n 's/.*QPC_SECONDS=\([0-9][0-9.]*\).*/\1/p' \
            "$PERF_DIR/qpc.log" | tail -1)"
        qpc_child_rc="$(sed -n 's/.*CHILD_RC=\([0-9][0-9]*\).*/\1/p' \
            "$PERF_DIR/qpc.log" | tail -1)"
        fps="$(awk -v s="${qpc_sec:-0}" \
            'BEGIN { if (s + 0 > 0) printf "%.3f", 600 / s; else print "0" }')"
        time_line="$(cat "$PERF_DIR/time.txt" 2>/dev/null)"
        echo "       wine_windowed fps=$fps qpc_seconds=${qpc_sec:-none} child_rc=${qpc_child_rc:-none} $time_line"
        echo "       (Wine evidence only; not Win98 hardware)"
        if [ "$qpc_rc" -ne 0 ] || [ -z "$qpc_sec" ]; then
            fail_case "2048 perf: QPC window timing missing (rc=$qpc_rc)"
        elif [ -z "$qpc_child_rc" ]; then
            fail_case "2048 perf: QPC child exit status missing (rc=$qpc_rc)"
        elif [ "$qpc_child_rc" -ne 0 ]; then
            fail_case "2048 perf: QPC child exited $qpc_child_rc"
        else
            pass_case "2048 perf: Wine windowed sustained $fps fps (evidence only; host headless is the gate)"
        fi
        wineserver -k >/dev/null 2>&1 || true
    fi
fi
fi # SMOKE_ONLY == 0

echo
echo "== tier_win32 summary: $PASSES passed, $FAILS failed, $SKIPS skipped =="
if [ "$FAILS" -ne 0 ]; then
    echo "TIER_WIN32 FAIL"
    exit 1
fi
if [ "$SKIPS" -ne 0 ]; then
    echo "TIER_WIN32 SKIP"
    exit 77
fi
echo "TIER_WIN32 PASS"
exit 0
