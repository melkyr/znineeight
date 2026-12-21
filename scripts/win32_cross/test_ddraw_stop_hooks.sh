#!/bin/sh
# test_ddraw_stop_hooks.sh - schema-v2 smoke gate for a DDraw STOP package's
# per-app --present-bench hooks (Task E3).
#
# Usage: bash scripts/win32_cross/test_ddraw_stop_hooks.sh <package_dir>
#
# Host Wine evidence only: uses host-linux-wine-* hardware ids, never claims
# target Win98 data. Verifies schema fields/order, active non-zero presents,
# idle zero presents, pinned content --verify, and production package paths.

set -u

if [ "$#" -ne 1 ]; then
    echo "usage: bash scripts/win32_cross/test_ddraw_stop_hooks.sh <package_dir>" >&2
    exit 2
fi
DIR="$(cd "$1" && pwd)"
TMP="${TMPDIR:-/tmp}/ddraw_stop_hooks_$$"
rm -rf "$TMP"
mkdir -p "$TMP" || exit 2

PASS=0
FAIL=0
pass_case() { echo "ok   - $1"; PASS=$((PASS + 1)); }
fail_case() { echo "FAIL - $1"; FAIL=$((FAIL + 1)); }

for tool in wine xvfb-run timeout grep awk; do
    command -v "$tool" >/dev/null 2>&1 || { echo "FAIL: missing host tool $tool" >&2; exit 2; }
done

HOMEDIR="$TMP/home"
mkdir -p "$HOMEDIR"
printf 'pcm.!default { type null }\nctl.!default { type null }\n' > "$HOMEDIR/.asoundrc"
HOME="$HOMEDIR"
export HOME
WINEPREFIX="${WINEPREFIX:-$HOMEDIR/.wine}"
export WINEPREFIX WINEARCH=win32 WINEDEBUG="${WINEDEBUG:--all}"
wineserver -k >/dev/null 2>&1 || true
timeout 120 xvfb-run -a -s "-screen 0 1024x768x24" wineboot -i >"$TMP/wineboot.log" 2>&1 || true

check_line_set() {
    label="$1"
    log="$2"
    app="$3"
    expected="$4"
    lines="$TMP/lines.txt"
    grep '^PRESENT_METRIC	' "$log" > "$lines" || true
    got="$(awk -F'\t' '/^PRESENT_METRIC\t/{print $4}' "$lines")"
    if [ "$got" = "$expected" ]; then
        pass_case "$label scenario order"
    else
        fail_case "$label scenario order (got: $(printf '%s' "$got" | tr '\n' ' '))"
    fi
    if awk -F'\t' -v app="$app" '
        NF != 21 { bad = 1 }
        $1 != "PRESENT_METRIC" || $2 != "version=2" || $3 != "mode=legacy" || $5 != "app=" app { bad = 1 }
        $7 !~ /^presenter=(memory|glyph|gdi|d3d7)$/ { bad = 1 }
        $8 !~ /^fallback=[01]$/ { bad = 1 }
        $4 ~ /scenario=cell_(idle|mouse_move)$/ {
            if ($9 != "cells=0" || $10 != "runs=0" || $11 != "presents=0") bad = 1
        }
        $4 !~ /scenario=cell_(idle|mouse_move)$/ {
            r = substr($4, 10)
            if (r == "cell_typing" || r == "cell_full" || r == "cell_theme" || r == "pixel_pan" || r == "pixel_scale") {
                if ($11 == "presents=0") bad = 1
            }
        }
        END { exit bad ? 1 : 0 }
    ' "$lines"; then
        pass_case "$label schema fields + invariants"
    else
        fail_case "$label schema fields/invariants"
        sed 's/^/       /' "$lines"
    fi
}

run_headless() {
    app="$1"; exe="$2"; shift 2
    log="$TMP/$app.log"
    if ( cd "$DIR" && PRESENT_HARDWARE=host-linux-wine-headless \
        timeout 120 wine "$DIR/$exe" "$@" ) >"$log" 2>&1; then
        pass_case "$app headless command exited 0"
    else
        fail_case "$app headless command failed (see $log)"
        tail -20 "$log" | sed 's/^/       /'
        return 1
    fi
    return 0
}

# z9edit harness (production modules; fixture beside package).
if run_headless z9edit bin/z9edit_harness.exe --present-bench --headless \
    --mode legacy --scenario all --frames 30 --verify; then
    check_line_set z9edit "$TMP/z9edit.log" z9edit "$(printf '%s\n' scenario=cell_typing scenario=cell_mouse_move scenario=cell_scroll scenario=cell_theme scenario=cell_idle)"
fi

# gfx_demo production entry.
if run_headless gfx_demo bin/gfx_demo.exe --present-bench --headless \
    --mode legacy --scenario all --frames 30 --verify; then
    check_line_set gfx_demo "$TMP/gfx_demo.log" gfx_demo "$(printf '%s\n' scenario=cell_full scenario=cell_idle)"
fi

# z98view production renderer with memory presenter (headless determinism).
if run_headless z98view bin/z98view.exe fixtures/img_big.png --present-bench \
    --headless --mode legacy --scenario all --frames 30 --verify; then
    check_line_set z98view "$TMP/z98view.log" z98view "$(printf '%s\n' scenario=pixel_pan scenario=pixel_scale)"
fi

# z9gb headless production framebuffer path.
if run_headless z9gb bin/z9gb.exe --headless --rom data/minimal.gb --scale 1 \
    --frames 60 --present-bench --mode legacy --scenario pixel_scale --verify \
    --fb-out "$TMP/z9gb.fb"; then
    check_line_set z9gb "$TMP/z9gb.log" z9gb "scenario=pixel_scale"
    if awk -F'\t' '$5=="app=z9gb" && $7=="presenter=memory" && $8=="fallback=0" {ok=1} END{exit ok?0:1}' "$TMP/z9gb.log"; then
        pass_case "z9gb headless presenter=memory fallback=0"
    else
        fail_case "z9gb headless presenter/fallback not memory/0"
    fi
    [ -s "$TMP/z9gb.fb" ] && pass_case "z9gb framebuffer written" || fail_case "z9gb framebuffer missing"
fi

# z9gb windowed production path: legacy raw DirectDraw7 mapping must report
# presenter=gdi (documented schema-legacy mapping) and fallback must come from
# the actual std_ddraw_pal software staging query (legal values 0/1; host Wine
# Blt-stretch path normally reports 0).
if ( cd "$DIR" && PRESENT_HARDWARE=host-linux-wine-windowed \
    timeout 180 xvfb-run -a -s "-screen 0 1024x768x24" \
    wine "$DIR/bin/z9gb.exe" --windowed --rom data/minimal.gb --scale 4 \
    --frames 60 --present-bench --mode legacy --scenario pixel_scale \
    --verify --fb-out "$TMP/z9gb_w4.fb" ) >"$TMP/z9gb_windowed.log" 2>&1; then
    pass_case "z9gb windowed command exited 0"
    check_line_set z9gb_windowed "$TMP/z9gb_windowed.log" z9gb "scenario=pixel_scale"
    if awk -F'\t' '
        $5=="app=z9gb" && $7=="presenter=gdi" && ($8=="fallback=0" || $8=="fallback=1") {ok=1}
        END { exit ok ? 0 : 1 }' "$TMP/z9gb_windowed.log"; then
        pass_case "z9gb windowed presenter=gdi + honest fallback flag"
    else
        fail_case "z9gb windowed presenter/fallback fields invalid"
        grep '^PRESENT_METRIC' "$TMP/z9gb_windowed.log" | sed 's/^/       /'
    fi
    [ -s "$TMP/z9gb_w4.fb" ] && pass_case "z9gb windowed framebuffer written" || fail_case "z9gb windowed framebuffer missing"
else
    fail_case "z9gb windowed command failed"
    tail -20 "$TMP/z9gb_windowed.log" | sed 's/^/       /'
fi

# undersanded production windowed entry (data/assets beside under.exe).
if ( cd "$DIR" && PRESENT_HARDWARE=host-linux-wine-windowed \
    timeout 180 xvfb-run -a -s "-screen 0 1024x768x24" \
    wine "$DIR/bin/undersanded/under.exe" --present-bench --windowed \
    --mode legacy --scenario all --frames 30 --verify ) >"$TMP/undersanded.log" 2>&1; then
    pass_case "undersanded windowed command exited 0"
    check_line_set undersanded "$TMP/undersanded.log" undersanded "$(printf '%s\n' scenario=cell_typing scenario=cell_full)"
else
    fail_case "undersanded windowed command failed"
    tail -20 "$TMP/undersanded.log" | sed 's/^/       /'
fi

# present_bench aggregate harness.
if run_headless present_bench bin/present_bench.exe --present-bench \
    --mode legacy --scenario all --headless --frames 30 --verify; then
    pass_case "present_bench headless --present-bench compatibility"
fi

wineserver -k >/dev/null 2>&1 || true
rm -rf "$TMP"
echo
echo "== test_ddraw_stop_hooks summary: $PASS passed, $FAIL failed =="
[ "$FAIL" -eq 0 ] || { echo "TEST_DDRAW_STOP_HOOKS FAIL"; exit 1; }
echo "TEST_DDRAW_STOP_HOOKS PASS"
exit 0
