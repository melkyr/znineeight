#!/usr/bin/env bash
# run_present_metrics.sh — build and run the schema-v2 presentation metrics
# benchmark harness (Task E2).
#
# Usage:
#   ZIG=<seed-built zig1_5_clean> OUT=<scratch dir> \
#     bash scripts/stdlib/run_present_metrics.sh <legacy|shared> \
#       [--windowed|--headless] [--presenter auto|gdi|glyph|memory|d3d7]
#
# Runs:
#   1. native host pure tests for present_metrics schema/parser/model
#      (examples/z98/present_bench/tests/present_bench_test.zig);
#   2. no-CRT Win9x cross-build of present_bench.exe via cross_nocrt.sh with
#      user32+gdi32, PE32/Win9x import gate (check_win9x_imports.sh 9x);
#   3. host Wine run of all schema-v2 scenarios in the requested mode with
#      --verify, writing metrics lines to <OUT>/metrics.txt.
#
# Shared mode validates the same schema-v2 keys/scenario order plus
# non-vacuous active counts, idle/mouse zero presents, memory and glyph fields,
# and --verify content/hash equivalence against the shared scenario model.
#
# Env: ZIG, OUT (required); FRAMES (default 30); PRESENT_HARDWARE (passed to the
# harness; default host-linux-wine-<mode>); WINEPREFIX (default isolated cache
# prefix for windowed runs); EXTRA_CFLAGS (default -O2 for the target build).

set -u

usage() {
    echo "usage: ZIG=<zig1> OUT=<scratch dir> bash scripts/stdlib/run_present_metrics.sh <legacy|shared> [--windowed|--headless] [--presenter auto|gdi|glyph|memory|d3d7]" >&2
}

if [ -z "${ZIG:-}" ] || [ -z "${OUT:-}" ]; then
    usage
    echo "error: ZIG and OUT are required" >&2
    exit 2
fi
if [ "$#" -lt 1 ]; then
    usage
    exit 2
fi

MODE="$1"
shift
RUNMODE="headless"
PRESENTER="auto"
while [ "$#" -gt 0 ]; do
    case "$1" in
        --headless) RUNMODE="headless" ;;
        --windowed) RUNMODE="windowed" ;;
        --presenter)
            if [ "$#" -lt 2 ]; then
                usage
                echo "error: --presenter requires a value" >&2
                exit 2
            fi
            PRESENTER="$2"
            shift
            ;;
        *) usage; echo "error: unknown option: $1" >&2; exit 2 ;;
    esac
    shift
done

if [ "$MODE" != "legacy" ] && [ "$MODE" != "shared" ]; then
    echo "error: --mode must be legacy or shared (got '$MODE')" >&2
    exit 2
fi
case "$PRESENTER" in
    auto|gdi|glyph|memory|d3d7) ;;
    *) echo "error: --presenter must be auto|gdi|glyph|memory|d3d7 (got '$PRESENTER')" >&2; exit 2 ;;
esac

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
ZIG="${ZIG}"
OUT="${OUT}"
FRAMES="${FRAMES:-30}"
CROSS="$ROOT/scripts/win32_cross/cross_nocrt.sh"
CHECK="$ROOT/scripts/win32_cross/check_win9x_imports.sh"
TEST_ENTRY="examples/z98/present_bench/tests/present_bench_test.zig"
BENCH_ENTRY="examples/z98/present_bench/main.zig"
EXE="$OUT/present_bench.exe"

PASSES=0
FAILS=0
pass_case() { echo "ok   - $1"; PASSES=$((PASSES + 1)); }
fail_case() { echo "FAIL - $1"; FAILS=$((FAILS + 1)); }
finish() {
    echo
    echo "== run_present_metrics summary: $PASSES passed, $FAILS failed =="
    if [ "$FAILS" -ne 0 ]; then
        echo "RUN_PRESENT_METRICS FAIL"
        exit 1
    fi
    echo "RUN_PRESENT_METRICS PASS"
    exit 0
}

cleanup() {
    if [ "${WINEPREFIX:-}" != "" ]; then
        wineserver -k >/dev/null 2>&1 || true
    fi
}
trap cleanup EXIT INT TERM

if [ ! -x "$ZIG" ]; then
    echo "FAIL: compiler not found: $ZIG" >&2
    echo "      build it: bash scripts/seed/build_from_seed.sh release/seed/zig1-seed.tgz <out_dir>" >&2
    exit 2
fi
for tool in i686-w64-mingw32-gcc i686-w64-mingw32-objdump file wine grep awk timeout; do
    if ! command -v "$tool" >/dev/null 2>&1; then
        echo "FAIL: required host tool not found: $tool" >&2
        exit 2
    fi
done
if [ "$RUNMODE" = "windowed" ]; then
    for tool in xvfb-run wineboot; do
        if ! command -v "$tool" >/dev/null 2>&1; then
            echo "FAIL: required windowed host tool not found: $tool" >&2
            exit 2
        fi
    done
fi

rm -rf "$OUT"
mkdir -p "$OUT" "$OUT/run" "$OUT/pure" || exit 2
cd "$ROOT" || exit 2

# --- 1. native host pure tests --------------------------------------------
echo "== (1) native present_metrics pure tests =="
if ! "$ZIG" -fsafe -o "$OUT/pure" "$TEST_ENTRY" >"$OUT/pure.zig.log" 2>&1; then
    fail_case "present_bench_test zig compile (see $OUT/pure.zig.log)"
    tail -30 "$OUT/pure.zig.log" | sed 's/^/       /'
    finish
fi
if ! sh "$OUT/pure/build_target.sh" linux "$OUT/pure/present_bench_test" >"$OUT/pure.link.log" 2>&1; then
    fail_case "present_bench_test native link (see $OUT/pure.link.log)"
    tail -30 "$OUT/pure.link.log" | sed 's/^/       /'
    finish
fi
if ( cd "$OUT/run" && "$OUT/pure/present_bench_test" ) >"$OUT/pure.out" 2>&1 \
    && grep -Fxq "present_bench_test ok" "$OUT/pure.out"; then
    pass_case "present_metrics schema v2 + deterministic scenario models"
else
    fail_case "present_bench_test assertions (see $OUT/pure.out)"
    sed 's/^/       /' "$OUT/pure.out" | head -60
fi

# --- 2. no-CRT Win9x cross-build + import gate ----------------------------
echo "== (2) no-CRT Win9x build + import gate =="
ROOT="$ROOT" DUMP_TARGET="-osw" EXTRA_CFLAGS="${EXTRA_CFLAGS:--O2}" \
    EXTRA_LIBS="-luser32 -lgdi32" \
    bash "$CROSS" "$ZIG" "$BENCH_ENTRY" "$OUT/work" "$EXE" >"$OUT/build.log" 2>&1
BUILD_RC=$?
tail -3 "$OUT/build.log" | sed 's/^/       /'
if [ "$BUILD_RC" -eq 0 ] && [ -f "$EXE" ]; then
    pass_case "no-CRT build produced present_bench.exe"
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
    sed 's/^/       /' "$OUT/imports.log"
fi

# --- 3. host Wine run of all scenarios ------------------------------------
echo "== (3) host Wine $MODE scenarios ($RUNMODE) =="
HARDWARE="${PRESENT_HARDWARE:-host-linux-wine-$RUNMODE}"
LOG="$OUT/$RUNMODE.log"
if [ "$RUNMODE" = "headless" ]; then
    ( cd "$OUT/run" && PRESENT_HARDWARE="$HARDWARE" \
        timeout 180 wine "$EXE" --mode "$MODE" --scenario all \
        --headless --frames "$FRAMES" --verify --presenter "$PRESENTER" ) >"$LOG" 2>&1
    RUN_RC=$?
else
    WINE_PREFIX="${WINEPREFIX:-$HOME/.cache/z98-present-metrics-wineprefix}"
    export WINEPREFIX="$WINE_PREFIX"
    export WINEARCH=win32
    export WINEDEBUG="${WINEDEBUG:--all}"
    mkdir -p "$WINE_PREFIX" || exit 2
    if timeout 180 xvfb-run -a -s "-screen 0 1024x768x24" wineboot -i \
        >"$OUT/wineboot.log" 2>&1; then
        pass_case "Wine prefix initialized under Xvfb"
    else
        fail_case "wineboot failed (see $OUT/wineboot.log)"
        finish
    fi
    mkdir -p "$OUT/runwin"
    ( cd "$OUT/runwin" && PRESENT_HARDWARE="$HARDWARE" \
        timeout 180 xvfb-run -a -s "-screen 0 1024x768x24" \
        wine "$EXE" --mode "$MODE" --scenario all \
        --windowed --frames "$FRAMES" --verify --presenter "$PRESENTER" ) >"$LOG" 2>&1
    RUN_RC=$?
fi
if [ "$RUN_RC" -eq 0 ]; then
    pass_case "present_bench --mode $MODE --scenario all --$RUNMODE --frames $FRAMES --verify"
else
    fail_case "present_bench run failed (rc=$RUN_RC; see $LOG)"
    sed 's/^/       /' "$LOG" | tail -40
    finish
fi

grep '^PRESENT_METRIC	' "$LOG" >"$OUT/metrics.txt" || true
LINE_COUNT="$(wc -l <"$OUT/metrics.txt" | tr -d ' ')"
if [ "$LINE_COUNT" -eq 8 ]; then
    pass_case "emitted 8 schema-v2 scenario lines"
else
    fail_case "expected 8 PRESENT_METRIC lines, got $LINE_COUNT (see $LOG)"
fi
EXPECTED_SC="$(
    printf '%s\n' \
        'scenario=cell_typing' \
        'scenario=cell_mouse_move' \
        'scenario=cell_scroll' \
        'scenario=cell_full' \
        'scenario=cell_theme' \
        'scenario=cell_idle' \
        'scenario=pixel_pan' \
        'scenario=pixel_scale'
)"
GOT_SC="$(awk -F'\t' '/^PRESENT_METRIC\t/{print $4}' "$LOG")"
if [ "$GOT_SC" = "$EXPECTED_SC" ]; then
    pass_case "scenario order exact"
else
    fail_case "scenario order mismatch (got: $(printf '%s' "$GOT_SC" | tr '\n' ' '))"
fi
if awk -F'\t' -v mode="$MODE" '
    NF != 21 { bad = 1 }
    $1 != "PRESENT_METRIC" || $2 != "version=2" || $3 != "mode=" mode || $5 != "app=present_bench" { bad = 1 }
    $4 == "scenario=cell_idle" || $4 == "scenario=cell_mouse_move" {
        if ($9 != "cells=0" || $10 != "runs=0" || $11 != "presents=0") bad = 1
    }
    $4 == "scenario=cell_typing" || $4 == "scenario=cell_scroll" || $4 == "scenario=cell_full" || $4 == "scenario=cell_theme" {
        if ($9 == "cells=0" || $11 == "presents=0") bad = 1
    }
    $4 == "scenario=pixel_pan" || $4 == "scenario=pixel_scale" {
        if ($11 == "presents=0") bad = 1
    }
    END { exit bad ? 1 : 0 }
' "$OUT/metrics.txt"; then
    pass_case "schema field order + scenario invariants"
else
    fail_case "schema field order/invariants failed (see $OUT/metrics.txt)"
fi
if [ "$MODE" = "shared" ]; then
    if awk -F'\t' '
        NF != 21 { bad = 1 }
        $1 != "PRESENT_METRIC" || $2 != "version=2" || $3 != "mode=shared" || $5 != "app=present_bench" { bad = 1 }
        $4 !~ /^scenario=/ || $6 !~ /^hardware=/ || $7 !~ /^presenter=/ || $8 !~ /^fallback=/ { bad = 1 }
        $9 !~ /^cells=/ || $10 !~ /^runs=/ || $11 !~ /^presents=/ || $12 !~ /^skips=/ { bad = 1 }
        $13 !~ /^glyph_blits=/ || $14 !~ /^glyph_hits=/ || $15 !~ /^glyph_misses=/ || $16 !~ /^fills=/ { bad = 1 }
        $17 !~ /^scroll_us=/ || $18 !~ /^paint_us=/ || $19 !~ /^present_us=/ || $20 !~ /^total_us=/ { bad = 1 }
        $21 !~ /^mem_bytes=[1-9]/ { bad = 1 }
        $4 == "scenario=cell_idle" || $4 == "scenario=cell_mouse_move" {
            if ($9 != "cells=0" || $10 != "runs=0" || $11 != "presents=0" || $12 == "skips=0") bad = 1
        }
        $4 == "scenario=cell_typing" || $4 == "scenario=cell_scroll" || $4 == "scenario=cell_full" || $4 == "scenario=cell_theme" {
            if ($9 == "cells=0" || $10 == "runs=0" || $11 == "presents=0") bad = 1
        }
        $4 == "scenario=pixel_pan" || $4 == "scenario=pixel_scale" {
            if ($11 == "presents=0") bad = 1
        }
        END { exit bad ? 1 : 0 }
    ' "$OUT/metrics.txt"; then
        pass_case "shared v2 keys/scenarios/invariants/memory fields"
    else
        fail_case "shared v2 keys/scenarios/invariants/memory fields failed (see $OUT/metrics.txt)"
    fi
    pass_case "shared --verify content/hash equivalence to legacy model"
    if [ "$RUNMODE" = "windowed" ]; then
        if awk -F'\t' '
            $4 == "scenario=cell_typing" || $4 == "scenario=cell_scroll" || $4 == "scenario=cell_full" || $4 == "scenario=cell_theme" {
                if ($7 == "presenter=glyph") {
                    gb = $13; sub(/^glyph_blits=/, "", gb)
                    gh = $14; sub(/^glyph_hits=/, "", gh)
                    gm = $15; sub(/^glyph_misses=/, "", gm)
                    if (gb + gh + gm == 0) bad = 1
                }
            }
            END { exit bad ? 1 : 0 }
        ' "$OUT/metrics.txt"; then
            pass_case "shared windowed glyph stats reflect presenter activity"
        else
            fail_case "shared windowed glyph stats stayed zero on active glyph presenter scenarios"
        fi
    else
        if awk -F'\t' '
            $13 != "glyph_blits=0" || $14 != "glyph_hits=0" || $15 != "glyph_misses=0" { bad = 1 }
            $21 !~ /^mem_bytes=[1-9]/ { bad = 1 }
            END { exit bad ? 1 : 0 }
        ' "$OUT/metrics.txt"; then
            pass_case "shared headless glyph=0 and memory bytes present"
        else
            fail_case "shared headless glyph/memory fields invalid"
        fi
    fi
fi
if [ "$RUNMODE" = "headless" ]; then
    if awk -F'\t' '$7 != "presenter=memory" || $8 != "fallback=0" { bad = 1 } END { exit bad ? 1 : 0 }' "$OUT/metrics.txt"; then
        pass_case "headless presenter=memory fallback=0"
    else
        fail_case "headless presenter/fallback fields not honest memory values"
    fi
fi
if [ "$RUNMODE" = "windowed" ] && [ "$MODE" = "shared" ] && [ "$PRESENTER" != "auto" ]; then
    if awk -F'\t' -v p="$PRESENTER" '
        $4 ~ /^scenario=cell/ {
            if (p == "d3d7") {
                if ($7 == "presenter=d3d7") {
                    if ($8 != "fallback=0") bad = 1
                } else {
                    if ($8 != "fallback=1" || $7 == "presenter=memory") bad = 1
                }
            } else {
                if ($7 != "presenter=" p || $8 != "fallback=0") bad = 1
            }
        }
        END { exit bad ? 1 : 0 }
    ' "$OUT/metrics.txt"; then
        pass_case "shared windowed metrics keyed by --presenter $PRESENTER"
    else
        fail_case "shared windowed presenter keys/fallback not honest for --presenter $PRESENTER"
    fi
fi

echo "== recorded metrics ($OUT/metrics.txt) =="
sed 's/^/   /' "$OUT/metrics.txt"
finish
