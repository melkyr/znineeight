#!/bin/sh
# run_gfx_consumers.sh — one FAST command for the direct stdlib paint/present
# consumers (spec §10.6 Task 6).
#
# Runs ONLY the Task 5 direct-consumer matrix:
#   cell: gfx_demo/tier_gfx.sh, z9edit/tier_edit.sh, z9edit/tier_edit_gui.sh
#   px:   UnderSanded px_core_test, art_test, perf_test, px_test (-I sf/src)
#
# Env (required, nothing else): ZIG compiler, OUT scratch dir.
# The repo root is resolved from this script's own path, so a /tmp invocation
# still builds the worktree sources. Before the cell tiers, the changed
# sf/src/std_gfx*.zig files are copied into <exe_dir>/lib/ (the compiler's
# sibling lib), because cell tiers resolve std_gfx from there.
#
# Exits non-zero on any nonzero consumer exit or any `FAIL -` line.

set -u

if [ -z "${ZIG:-}" ] || [ -z "${OUT:-}" ]; then
    echo "usage: ZIG=<zig1 binary> OUT=<scratch dir> sh scripts/stdlib/run_gfx_consumers.sh" >&2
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

EXE_DIR="$(cd "$(dirname "$ZIG")" && pwd)"
LIB_DIR="$EXE_DIR/lib"
if [ ! -d "$LIB_DIR" ]; then
    echo "FAIL: compiler lib dir not found: $LIB_DIR" >&2
    exit 2
fi

# Standard pre-cell-test lib refresh: cell tiers resolve std_gfx from
# <exe_dir>/lib, so the worktree stdlib must land there first.
for f in sf/src/std_gfx*.zig sf/src/std_cell.zig sf/src/std_present.zig \
         sf/src/std_ui.zig sf/src/std_ddraw.zig sf/src/std_ddraw_pal.zig \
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

mkdir -p "$OUT" || exit 2

PASSES=0
FAILS=0
LOG_DIR="$(mktemp -d "${TMPDIR:-/tmp}/stdpaint_consumers.XXXXXX")" || exit 2

report_consumer() {
    name="$1"
    rc="$2"
    log="$LOG_DIR/$name.log"
    sed 's/^/   /' "$log"
    if [ "$rc" -eq 0 ] && ! grep -q 'FAIL - ' "$log"; then
        echo "PASS - $name"
        PASSES=$((PASSES + 1))
    else
        echo "FAIL - $name (rc=$rc)"
        FAILS=$((FAILS + 1))
    fi
}

run_cell() {
    name="$1"
    script="$2"
    log="$LOG_DIR/$name.log"
    echo "== $name =="
    ROOT="$ROOT" ZIG="$ZIG" OUT="$OUT" sh "$script" >"$log" 2>&1
    report_consumer "$name" "$?"
}

run_px() {
    t="$1"
    d="$2"
    log="$LOG_DIR/$t.log"
    echo "== $t =="
    mkdir -p "$OUT/$d"
    "$ZIG" -fsafe -W -osl -I sf/src --output-dir "$OUT/$d" \
        "examples/z98/undersanded/tests/$t.zig" >"$log" 2>&1
    rc=$?
    if [ "$rc" -eq 0 ]; then
        sh "$OUT/$d/build_target.sh" linux "$OUT/$d/$t" >>"$log" 2>&1
        rc=$?
    fi
    if [ "$rc" -eq 0 ]; then
        "$OUT/$d/$t" >>"$log" 2>&1
        rc=$?
    fi
    report_consumer "$t" "$rc"
}

echo "== repo root: $ROOT =="
echo "== compiler:  $ZIG =="
echo "== scratch:   $OUT =="
echo "== lib:       $LIB_DIR =="
echo

run_cell tier_gfx examples/z98/gfx_demo/tests/tier_gfx.sh
run_cell tier_edit examples/z98/z9edit/tests/tier_edit.sh
run_cell tier_edit_gui examples/z98/z9edit/tests/tier_edit_gui.sh

run_px px_core_test px_core
run_px art_test art
run_px perf_test perf
run_px px_test px

echo
echo "== direct-consumer summary: $PASSES passed, $FAILS failed =="
if [ "$FAILS" -ne 0 ]; then
    echo "logs: $LOG_DIR"
    echo "DIRECT_CONSUMERS FAIL"
    exit 1
fi
rm -rf "$LOG_DIR"
echo "DIRECT_CONSUMERS PASS"
exit 0
