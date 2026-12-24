#!/bin/sh
# run_present_backend_fixtures.sh — Windows cross/Xvfb-Wine evidence runner for
# the pre-D3D7 cell/px/resident backend fixtures (Task C4).
#
# Wraps the exact NOTES cross-build + import-gate + Xvfb-Wine commands for:
#   win_m2_gdi_gfx_xmod      (no golden; asserts shared cell presenter stats)
#   win_m2_shell_gfx_xmod    (no golden; asserts shared cell presenter stats)
#   win_m3_px_variable_xmod  (no golden; asserts pxvar lines + presenter stats)
#   win_m4a_qr_window_xmod   (expected.txt/expected.rc golden; QR presenter stats)
#   win_m4d_gfx_scroll_xmod  (expected.txt/expected.rc golden; preserves
#                             `ddraw scroll false ok` + shared presenter line)
#   win_m5_px_shared_xmod    (no golden; asserts RGB32/damage/scaled tags)
#
# Env (required): ZIG compiler, OUT scratch dir. The repo root is resolved from
# this script's path. The changed sf/src cell/presenter/gfx modules are copied
# into <exe_dir>/lib/ first (the compiler's sibling lib), mirroring
# run_gfx_consumers.sh.
#
# Exits non-zero on any build/import/run/golden failure.

set -u

if [ -z "${ZIG:-}" ] || [ -z "${OUT:-}" ]; then
    echo "usage: ZIG=<zig1 binary> OUT=<scratch dir> sh scripts/stdlib/run_present_backend_fixtures.sh" >&2
    echo "error: ZIG and OUT are required" >&2
    exit 2
fi

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
export ROOT
cd "$ROOT" || exit 2

if [ ! -x "$ZIG" ]; then
    echo "FAIL: compiler not found: $ZIG" >&2
    echo "      build it: bash scripts/seed/build_from_seed.sh release/seed/zig1-seed.tgz <out_dir>" >&2
    exit 2
fi
for tool in i686-w64-mingw32-gcc i686-w64-mingw32-objdump file wine xvfb-run timeout; do
    if ! command -v "$tool" >/dev/null 2>&1; then
        echo "FAIL: required host tool not found: $tool" >&2
        exit 2
    fi
done

EXE_DIR="$(cd "$(dirname "$ZIG")" && pwd)"
LIB_DIR="$EXE_DIR/lib"
if [ ! -d "$LIB_DIR" ]; then
    echo "FAIL: compiler lib dir not found: $LIB_DIR" >&2
    exit 2
fi

for f in sf/src/std_gfx*.zig sf/src/std_cell.zig sf/src/std_present.zig \
         sf/src/std_gpa.zig sf/src/std_page.zig sf/src/std_page_pal.zig \
         sf/src/std_font8x16.zig sf/src/std_image.zig \
         sf/src/std_qr.zig sf/src/std_shell_clip.zig sf/src/std_clipboard_pal.zig \
         sf/src/std_shell_pal.zig sf/src/std_gdi_capture.zig \
         sf/src/std_gdi_capture_pal.zig sf/src/std_resident.zig \
         sf/src/std_resident_pal.zig sf/src/std_win32_base.zig \
         sf/src/std_win32_gdi.zig sf/src/std_win32_shell.zig; do
    [ -f "$f" ] || continue
    cp "$f" "$LIB_DIR/" || {
        echo "FAIL: could not refresh $LIB_DIR/$(basename "$f")" >&2
        exit 2
    }
done

rm -rf "$OUT"
mkdir -p "$OUT" || exit 2

CROSS="$ROOT/scripts/win32_cross/cross_nocrt.sh"
CHECK="$ROOT/scripts/win32_cross/check_win9x_imports.sh"
PASSES=0
FAILS=0
pass_case() { echo "ok   - $1"; PASSES=$((PASSES + 1)); }
fail_case() { echo "FAIL - $1"; FAILS=$((FAILS + 1)); }
finish() {
    echo
    echo "== present backend fixtures summary: $PASSES passed, $FAILS failed =="
    if [ "$FAILS" -ne 0 ]; then
        echo "PRESENT_BACKEND_FIXTURES FAIL"
        exit 1
    fi
    echo "PRESENT_BACKEND_FIXTURES PASS"
    exit 0
}

build_fixture() {
    name="$1"
    entry="$2"
    libs="$3"
    exe="$OUT/$name.exe"
    log="$OUT/$name.build.log"
    if ! ROOT="$ROOT" DUMP_TARGET="-osw" EXTRA_LIBS="$libs" \
        bash "$CROSS" "$ZIG" "$entry" "$OUT/work_$name" "$exe" >"$log" 2>&1 \
        || [ ! -f "$exe" ]; then
        fail_case "$name no-CRT cross build (see $log)"
        tail -20 "$log" | sed 's/^/       /'
        return 1
    fi
    pass_case "$name no-CRT cross build"
    if bash "$CHECK" "$exe" 9x >"$OUT/$name.imports.log" 2>&1; then
        pass_case "$name Win9x import gate"
    else
        fail_case "$name Win9x import gate (see $OUT/$name.imports.log)"
        sed 's/^/       /' "$OUT/$name.imports.log"
        return 1
    fi
    return 0
}

run_fixture() {
    name="$1"
    exe="$OUT/$name.exe"
    prefix="$OUT/prefix_$name"
    run_dir="$OUT/run_$name"
    mkdir -p "$prefix" "$run_dir" || return 2
    ( cd "$run_dir" && WINEPREFIX="$prefix" WINEARCH=win32 WINEDEBUG=-all \
        timeout 180 xvfb-run -a wine "$exe" ) \
        >"$OUT/$name.out" 2>"$OUT/$name.err"
    rc=$?
    WINEPREFIX="$prefix" wineserver -k >/dev/null 2>&1 || true
    return "$rc"
}

compare_golden() {
    name="$1"
    dir="$2"
    if ! cmp -s "$OUT/$name.out" "$dir/expected.txt"; then
        fail_case "$name stdout matches expected.txt"
        diff -u "$dir/expected.txt" "$OUT/$name.out" 2>/dev/null | sed -n '1,30p' | sed 's/^/       /'
        return 1
    fi
    want_rc="$(tr -d '\r\n' <"$dir/expected.rc")"
    if [ "$RUN_RC" != "$want_rc" ]; then
        fail_case "$name exit code $want_rc (got $RUN_RC)"
        return 1
    fi
    pass_case "$name stdout + exit code match golden"
    return 0
}

echo "== repo root: $ROOT =="
echo "== compiler:  $ZIG =="
echo "== scratch:   $OUT =="
echo

# --- win_m2_gdi_gfx_xmod ----------------------------------------------------
M2G="repro/mi_matrix/win_m2_gdi_gfx_xmod"
echo "== win_m2_gdi_gfx_xmod =="
if build_fixture win_m2_gdi_gfx_xmod "$M2G/main.zig" "-luser32 -lgdi32"; then
    run_fixture win_m2_gdi_gfx_xmod
    RUN_RC=$?
    if [ "$RUN_RC" -eq 0 ]; then
        pass_case "win_m2_gdi_gfx_xmod exit 0"
    else
        fail_case "win_m2_gdi_gfx_xmod exit 0 (rc=$RUN_RC; see $OUT/win_m2_gdi_gfx_xmod.out)"
    fi
    if grep -qx 'gfx shared presenter=memory presents=1 cells=3 runs=1' \
        "$OUT/win_m2_gdi_gfx_xmod.out" 2>/dev/null \
        && grep -qx 'gfx wheel lines=3' "$OUT/win_m2_gdi_gfx_xmod.out" 2>/dev/null \
        && grep -qx 'gdi_gfx ok' "$OUT/win_m2_gdi_gfx_xmod.out" 2>/dev/null; then
        pass_case "win_m2_gdi_gfx_xmod shared presenter kind/stats + capture/wheel"
    else
        fail_case "win_m2_gdi_gfx_xmod output mismatch (see $OUT/win_m2_gdi_gfx_xmod.out)"
        sed 's/^/       /' "$OUT/win_m2_gdi_gfx_xmod.out" | tail -30
    fi
fi

# --- win_m2_shell_gfx_xmod --------------------------------------------------
M2S="repro/mi_matrix/win_m2_shell_gfx_xmod"
echo "== win_m2_shell_gfx_xmod =="
if build_fixture win_m2_shell_gfx_xmod "$M2S/main.zig" "-luser32 -lshell32 -ladvapi32 -lgdi32"; then
    run_fixture win_m2_shell_gfx_xmod
    RUN_RC=$?
    if [ "$RUN_RC" -eq 0 ]; then
        pass_case "win_m2_shell_gfx_xmod exit 0"
    else
        fail_case "win_m2_shell_gfx_xmod exit 0 (rc=$RUN_RC; see $OUT/win_m2_shell_gfx_xmod.out)"
    fi
    if grep -qx 'gfx shared presenter=memory presents=1 cells=3 runs=1' \
        "$OUT/win_m2_shell_gfx_xmod.out" 2>/dev/null \
        && grep -qx 'gfx wheel lines=3' "$OUT/win_m2_shell_gfx_xmod.out" 2>/dev/null \
        && grep -q '^exe=' "$OUT/win_m2_shell_gfx_xmod.out" 2>/dev/null \
        && grep -q '^writable=' "$OUT/win_m2_shell_gfx_xmod.out" 2>/dev/null; then
        pass_case "win_m2_shell_gfx_xmod shared presenter kind/stats + shell dirs/wheel"
    else
        fail_case "win_m2_shell_gfx_xmod output mismatch (see $OUT/win_m2_shell_gfx_xmod.out)"
        sed 's/^/       /' "$OUT/win_m2_shell_gfx_xmod.out" | tail -30
    fi
fi

# --- win_m3_px_variable_xmod ------------------------------------------------
M3="repro/mi_matrix/win_m3_px_variable_xmod"
echo "== win_m3_px_variable_xmod =="
if build_fixture win_m3_px_variable_xmod "$M3/main.zig" "-luser32 -lgdi32"; then
    run_fixture win_m3_px_variable_xmod
    RUN_RC=$?
    if [ "$RUN_RC" -eq 0 ]; then
        pass_case "win_m3_px_variable_xmod exit 0"
    else
        fail_case "win_m3_px_variable_xmod exit 0 (rc=$RUN_RC; see $OUT/win_m3_px_variable_xmod.out)"
    fi
    M3_OK=1
    for wh in 800x600 1024x768; do
        for tag in open fill present gdi band dump-memory-only close; do
            grep -qx "pxvar $tag $wh" "$OUT/win_m3_px_variable_xmod.out" || M3_OK=0
        done
        grep -qx "pxvar presenter gdi $wh" "$OUT/win_m3_px_variable_xmod.out" || M3_OK=0
        grep -qx "pxvar stats presents=1 rects=1 $wh" "$OUT/win_m3_px_variable_xmod.out" || M3_OK=0
    done
    grep -qx 'px variable ok' "$OUT/win_m3_px_variable_xmod.out" || M3_OK=0
    if [ "$M3_OK" -eq 1 ]; then
        pass_case "win_m3_px_variable_xmod pxvar lines + presenter kind/stats + ok"
    else
        fail_case "win_m3_px_variable_xmod pxvar output mismatch (see $OUT/win_m3_px_variable_xmod.out)"
        sed 's/^/       /' "$OUT/win_m3_px_variable_xmod.out" | tail -30
    fi
fi

# --- win_m4a_qr_window_xmod -------------------------------------------------
M4A="repro/mi_matrix/win_m4a_qr_window_xmod"
echo "== win_m4a_qr_window_xmod =="
if build_fixture win_m4a_qr_window_xmod "$M4A/main.zig" "-luser32 -lgdi32 -lshell32 -ladvapi32"; then
    run_fixture win_m4a_qr_window_xmod
    RUN_RC=$?
    compare_golden win_m4a_qr_window_xmod "$M4A" || true
fi

# --- win_m4d_gfx_scroll_xmod ------------------------------------------------
M4D="repro/mi_matrix/win_m4d_gfx_scroll_xmod"
echo "== win_m4d_gfx_scroll_xmod =="
if build_fixture win_m4d_gfx_scroll_xmod "$M4D/main.zig" "-luser32 -lgdi32"; then
    run_fixture win_m4d_gfx_scroll_xmod
    RUN_RC=$?
    compare_golden win_m4d_gfx_scroll_xmod "$M4D" || true
    grep -qx 'ddraw scroll false ok' "$OUT/win_m4d_gfx_scroll_xmod.out" \
        || fail_case "win_m4d_gfx_scroll_xmod preserves ddraw scroll false ok"
fi

# --- win_m5_px_shared_xmod --------------------------------------------------
M5="repro/mi_matrix/win_m5_px_shared_xmod"
echo "== win_m5_px_shared_xmod =="
if build_fixture win_m5_px_shared_xmod "$M5/main.zig" "-luser32 -lgdi32"; then
    run_fixture win_m5_px_shared_xmod
    RUN_RC=$?
    if [ "$RUN_RC" -eq 0 ]; then
        pass_case "win_m5_px_shared_xmod exit 0"
    else
        fail_case "win_m5_px_shared_xmod exit 0 (rc=$RUN_RC; see $OUT/win_m5_px_shared_xmod.out)"
    fi
    M5_OK=1
    for tag in "memory ok" "windowed ok" "scaled ok" "gdi readback ok" "ok"; do
        grep -qx "pxshared $tag" "$OUT/win_m5_px_shared_xmod.out" || M5_OK=0
    done
    if [ "$M5_OK" -eq 1 ]; then
        pass_case "win_m5_px_shared_xmod RGB32/damage/scaled tags"
    else
        fail_case "win_m5_px_shared_xmod output mismatch (see $OUT/win_m5_px_shared_xmod.out)"
        sed 's/^/       /' "$OUT/win_m5_px_shared_xmod.out" | tail -30
    fi
fi

finish
