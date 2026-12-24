#!/bin/sh
# refresh_ddraw_stop_manifest.sh - rewrite a DDraw STOP package manifest with
# Win9x COMMAND.COM-safe target commands and CRLF line endings.
#
# Usage: bash scripts/win32_cross/refresh_ddraw_stop_manifest.sh <package_dir>
#
# The package directory must already contain a manifest.txt with the header
# fields label=, seed=, fixed_point=, compiler=, source_head=. All package
# files except manifest.txt are hashed; target commands are direct executable
# invocations plus one separate target_setup= line (COMMAND.COM has no &&).
#
# Win9x notes:
#   - manifest.txt is CRLF so Notepad and COMMAND.COM-derived tooling read it;
#   - target_setup=set PRESENT_HARDWARE=win98-p4-dd7 is run once per prompt;
#   - command= lines contain no set/&&/||/%ERRORLEVEL%/setlocal/exit /b/
#     goto :eof/2>&1; the operator runs them directly from the package root.

set -u

if [ "$#" -ne 1 ]; then
    echo "usage: bash scripts/win32_cross/refresh_ddraw_stop_manifest.sh <package_dir>" >&2
    exit 2
fi

DIR="$(cd "$1" 2>/dev/null && pwd)" || {
    echo "REFRESH_DDRAW_STOP_MANIFEST FAIL: package directory missing: $1" >&2
    exit 1
}
MAN="$DIR/manifest.txt"
[ -f "$MAN" ] || {
    echo "REFRESH_DDRAW_STOP_MANIFEST FAIL: manifest missing: $MAN" >&2
    exit 1
}

fail() {
    echo "REFRESH_DDRAW_STOP_MANIFEST FAIL: $1" >&2
    exit 1
}

get_field() {
    field="$1"
    awk -v f="$field" '
        index($0, f "=") == 1 {
            sub(/\r$/, "", $0)
            print substr($0, length(f) + 2)
            exit
        }
    ' "$MAN"
}

LABEL="$(get_field label)"
SEED="$(get_field seed)"
FIXED_POINT="$(get_field fixed_point)"
COMPILER="$(get_field compiler)"
SOURCE_HEAD="$(get_field source_head)"
[ -n "$LABEL" ] || fail "manifest header missing label="
[ -n "$SEED" ] || fail "manifest header missing seed="
[ -n "$FIXED_POINT" ] || fail "manifest header missing fixed_point="
[ -n "$COMPILER" ] || fail "manifest header missing compiler="
[ -n "$SOURCE_HEAD" ] || fail "manifest header missing source_head="

case "$LABEL" in
    baseline)
        CMD_MODE="legacy"
        [ "$SEED" = "v183" ] || fail "baseline manifest seed must be v183 (got '$SEED')"
        ;;
    shared)
        CMD_MODE="shared"
        [ "$SEED" = "v184" ] || fail "shared manifest seed must be v184 (got '$SEED')"
        ;;
    final)
        CMD_MODE="shared"
        [ "$SEED" = "v185" ] || fail "final manifest seed must be v185 (got '$SEED')"
        ;;
    *)
        fail "manifest label must be baseline, shared, or final (got '$LABEL')"
        ;;
esac

write_crlf() {
    while IFS= read -r line; do
        printf '%s\r\n' "$line"
    done
}

TMP="${TMPDIR:-/tmp}/ddraw_stop_manifest_$$"
HASHES="$TMP.hashes"
rm -f "$TMP" "$HASHES"
trap 'rm -f "$TMP" "$HASHES"' EXIT

( cd "$DIR" && find . -type f ! -path './manifest.txt' -printf '%P\n' | LC_ALL=C sort ) \
    | while IFS= read -r rel; do
        h="$(cd "$DIR" && sha256sum "$rel" | awk '{print $1}')" || exit 1
        printf '%s  %s\n' "$h" "$rel"
    done > "$HASHES" || fail "hash generation failed"
[ -s "$HASHES" ] || fail "no package files found under $DIR"

emit_manifest() {
    echo "# DDraw STOP package manifest"
    echo "label=$LABEL"
    echo "seed=$SEED"
    echo "fixed_point=$FIXED_POINT"
    echo "compiler=$COMPILER"
    echo "source_head=$SOURCE_HEAD"
    echo "# Win98 COMMAND.COM: run from package root. Set the target id once per prompt (no trailing space):"
    echo "#   set PRESENT_HARDWARE=win98-p4-dd7"
    echo "# Then run the text after the fourth '|' on each command= line directly (no &&, ||, setlocal, %ERRORLEVEL%, or cmd.exe syntax)."
    echo "target_setup=set PRESENT_HARDWARE=win98-p4-dd7"
    echo "# sha256 over every file except manifest.txt, relative path sorted"
    cat "$HASHES"
    if [ "$LABEL" = "final" ]; then
        echo "# final D5 D3D7 validation package (Win98/Pentium 4/DirectDraw7; no embedded source kit)"
        echo "# Run validate_d5.bat from the package root for COMMAND.COM-safe capture into d5_out;"
        echo "# it also runs forced glyph/GDI/memory presenter fallback checks with set VAR= lines,"
        echo "# with undersanded executed last after the final environment reset."
        echo "# For quick present_bench-only D6 partial diagnostics run validate_d6_partial.bat (writes d5_out\\d6_align*.txt, d6_cell_blend.txt, d6_wrapper.txt, d6_env.txt and *_rc.txt)."
        echo "# exact target operator commands (run from package root; mode=$CMD_MODE):"
        echo "command=present_bench|d3d7_align|$CMD_MODE|windowed|bin\\present_bench.exe --d3d7-align"
        echo "command=present_bench|d3d7_cell_check|$CMD_MODE|windowed|bin\\present_bench.exe --d3d7-cell-check"
        echo "command=present_bench|d3d7_pixel_check|$CMD_MODE|windowed|bin\\present_bench.exe --d3d7-pixel-check"
        echo "command=present_bench|d3d7_px_wrapper_check|$CMD_MODE|windowed|bin\\present_bench.exe --d3d7-px-wrapper-check"
        echo "command=present_bench|d3d7_scroll_check|$CMD_MODE|windowed|bin\\present_bench.exe --d3d7-scroll-check"
        for sc in cell_typing cell_mouse_move cell_scroll cell_theme cell_idle; do
            echo "command=z9edit|$sc|$CMD_MODE|windowed|bin\\z9edit_harness.exe --present-bench --windowed --mode $CMD_MODE --scenario $sc --frames 30 --verify"
        done
        for sc in cell_full cell_idle; do
            echo "command=gfx_demo|$sc|$CMD_MODE|windowed|bin\\gfx_demo.exe --present-bench --windowed --mode $CMD_MODE --scenario $sc --frames 30 --verify"
        done
        for sc in pixel_pan pixel_scale; do
            echo "command=z98view|$sc|$CMD_MODE|windowed|bin\\z98view.exe fixtures\\img_big.png --present-bench --windowed --mode $CMD_MODE --scenario $sc --frames 30 --verify"
        done
        for sc in cell_typing cell_full; do
            echo "command=undersanded|$sc|$CMD_MODE|windowed|bin\\undersanded\\under.exe --present-bench --windowed --mode $CMD_MODE --scenario $sc --frames 30 --verify"
        done
        for scale in 1 2 3 4; do
            echo "command=z9gb|pixel_scale|$CMD_MODE|windowed|bin\\z9gb.exe --windowed --rom data\\minimal.gb --scale $scale --frames 60 --present-bench --mode $CMD_MODE --scenario pixel_scale --verify --fb-out out_s$scale.fb"
        done
        echo "command=present_bench|all|$CMD_MODE|headless|bin\\present_bench.exe --mode $CMD_MODE --scenario all --headless --frames 30 --verify"
        echo "command=present_bench|all|$CMD_MODE|windowed|bin\\present_bench.exe --mode $CMD_MODE --scenario all --windowed --frames 30 --verify"
        echo "command=present_bench|all|$CMD_MODE|windowed_d3d7|bin\\present_bench.exe --mode $CMD_MODE --scenario all --windowed --frames 30 --verify --presenter d3d7"
        echo "command=present_bench|all|$CMD_MODE|windowed_glyph|bin\\present_bench.exe --mode $CMD_MODE --scenario all --windowed --frames 30 --verify --presenter glyph"
        echo "command=present_bench|all|$CMD_MODE|windowed_gdi|bin\\present_bench.exe --mode $CMD_MODE --scenario all --windowed --frames 30 --verify --presenter gdi"
        echo "command=gfx_demo|shared_test|$CMD_MODE|windowed|bin\\gfx_demo.exe --shared-test"
        echo "# host Wine evidence ONLY (never D5 target PASS; host cannot create a D3D7 device):"
        echo "#   PRESENT_HARDWARE=host-linux-wine-headless wine bin/present_bench.exe --mode $CMD_MODE --scenario all --headless --frames 30 --verify"
        echo "#   PRESENT_HARDWARE=host-linux-wine-windowed xvfb-run -a -s \"-screen 0 1024x768x24\" wine bin/present_bench.exe --mode $CMD_MODE --scenario all --windowed --frames 30 --verify"
        echo "# No embedded kit: use the separate slim kit at lin_bin/p5_all_kit_v185/ for source/wrappers."
    else
        echo "# exact target operator commands (Win98/Pentium 4/DirectDraw7; run from package root; mode=$CMD_MODE)"
        for sc in cell_typing cell_mouse_move cell_scroll cell_theme cell_idle; do
            echo "command=z9edit|$sc|$CMD_MODE|headless|bin\\z9edit_harness.exe --present-bench --headless --mode $CMD_MODE --scenario $sc --frames 30"
            echo "command=z9edit|$sc|$CMD_MODE|windowed|bin\\z9edit_harness.exe --present-bench --windowed --mode $CMD_MODE --scenario $sc --frames 30"
        done
        for sc in cell_full cell_idle; do
            echo "command=gfx_demo|$sc|$CMD_MODE|headless|bin\\gfx_demo.exe --present-bench --headless --mode $CMD_MODE --scenario $sc --frames 30"
            echo "command=gfx_demo|$sc|$CMD_MODE|windowed|bin\\gfx_demo.exe --present-bench --windowed --mode $CMD_MODE --scenario $sc --frames 30"
        done
        for sc in pixel_pan pixel_scale; do
            echo "command=z98view|$sc|$CMD_MODE|windowed|bin\\z98view.exe fixtures\\img_big.png --present-bench --windowed --mode $CMD_MODE --scenario $sc --frames 30"
        done
        for sc in cell_typing cell_full; do
            echo "command=undersanded|$sc|$CMD_MODE|windowed|bin\\undersanded\\under.exe --present-bench --windowed --mode $CMD_MODE --scenario $sc --frames 30"
        done
        for scale in 1 2 3 4; do
            echo "command=z9gb|pixel_scale|$CMD_MODE|windowed|bin\\z9gb.exe --windowed --rom data\\minimal.gb --scale $scale --frames 60 --present-bench --mode $CMD_MODE --scenario pixel_scale --verify --fb-out out_s$scale.fb"
        done
        echo "command=present_bench|all|$CMD_MODE|headless|bin\\present_bench.exe --mode $CMD_MODE --scenario all --headless --frames 30 --verify"
        echo "command=present_bench|all|$CMD_MODE|windowed|bin\\present_bench.exe --mode $CMD_MODE --scenario all --windowed --frames 30 --verify"
        echo "# host Wine evidence ONLY (not target hardware; host hardware ids; never STOP data):"
        echo "#   PRESENT_HARDWARE=host-linux-wine-headless wine bin/present_bench.exe --present-bench --mode $CMD_MODE --scenario all --headless --frames 30 --verify"
        echo "#   PRESENT_HARDWARE=host-linux-wine-windowed xvfb-run -a -s \"-screen 0 1024x768x24\" wine bin/present_bench.exe --mode $CMD_MODE --scenario all --windowed --frames 30 --verify"
        echo "#   PRESENT_HARDWARE=host-linux-wine-windowed xvfb-run -a -s \"-screen 0 1024x768x24\" wine bin/z98view.exe fixtures/img_big.png --present-bench --windowed --mode $CMD_MODE --scenario pixel_pan --frames 30"
        echo "#   PRESENT_HARDWARE=host-linux-wine-windowed xvfb-run -a -s \"-screen 0 1024x768x24\" wine bin/undersanded/under.exe --present-bench --windowed --mode $CMD_MODE --scenario cell_typing --frames 30"
        echo "#   PRESENT_HARDWARE=host-linux-wine-windowed xvfb-run -a -s \"-screen 0 1024x768x24\" wine bin/z9gb.exe --windowed --rom data/minimal.gb --scale 1 --frames 60 --present-bench --mode $CMD_MODE --scenario pixel_scale --verify --fb-out out_s1.fb"
        echo "# visual/kit checklist reference (20 prebuilt apps; operator records pass/fail)"
        echo "kit_manifest=kit/manifest.txt"
    fi
}

emit_manifest | write_crlf > "$TMP" || fail "write manifest failed"
mv "$TMP" "$MAN" || fail "install manifest failed"
rm -f "$HASHES"
trap - EXIT
echo "ok   - refreshed $MAN (label=$LABEL seed=$SEED mode=$CMD_MODE CRLF command.com-safe)"
