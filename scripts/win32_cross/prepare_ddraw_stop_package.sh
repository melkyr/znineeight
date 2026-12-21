#!/bin/sh
# prepare_ddraw_stop_package.sh - build a complete DDraw STOP package
# (Task E3 baseline / Task S shared).
#
# Usage: bash scripts/win32_cross/prepare_ddraw_stop_package.sh <baseline|shared> <zig1> <out_dir>
#
# Output (git-ignored under lin_bin/ for the saved packages):
#   <out_dir>/manifest.txt
#   <out_dir>/bin/{z9edit,z9edit_harness,gfx_demo,z98view,z9gb,present_bench}.exe
#   <out_dir>/bin/undersanded/{under.exe,data.z98,sample.txt,assets/...}
#   <out_dir>/data/minimal.gb
#   <out_dir>/fixtures/{edit_smoke.z98,img_big.png}
#   <out_dir>/kit/ (full p5_all_kit minus its build scratch)
#
# The compiler fixed point f6f7fc8adecc6c38802e2acfa04000aa is verified before
# any build. Every executable must pass the closed-world Win9x import gate and
# the manifest hashes every file except manifest.txt.

set -u

usage() {
    echo "usage: bash scripts/win32_cross/prepare_ddraw_stop_package.sh <baseline|shared> <zig1> <out_dir>" >&2
}

if [ "$#" -ne 3 ]; then
    usage
    exit 2
fi

LABEL="$1"
ZIG_ARG="$2"
OUT="$3"
FIXED_POINT="f6f7fc8adecc6c38802e2acfa04000aa"
V183_ARCHIVE_MD5="87cc316158d6f5c59240387a04c43cda"

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
CROSS="$ROOT/scripts/win32_cross/cross_nocrt.sh"
CHECK="$ROOT/scripts/win32_cross/check_win9x_imports.sh"
KIT_SCRIPT="$ROOT/scripts/win32_cross/prepare_p5_all_kit.sh"

fail() {
    echo "PREPARE_DDRAW_STOP_PACKAGE FAIL: $1" >&2
    exit 1
}

case "$LABEL" in
    baseline) SEED="v183" ;;
    shared) SEED="v184" ;;
    *) usage; fail "label must be baseline or shared (got '$LABEL')" ;;
esac
[ -n "$OUT" ] || fail "out_dir is required"
case "$OUT" in
    ""|"/"|".") fail "refusing unsafe out_dir: '$OUT'" ;;
esac
[ -x "$ZIG_ARG" ] || fail "compiler not executable: $ZIG_ARG"
ZIG="$(cd "$(dirname "$ZIG_ARG")" && pwd)/$(basename "$ZIG_ARG")"
[ -x "$ZIG" ] || fail "compiler path not executable: $ZIG"

for tool in md5sum sha256sum git i686-w64-mingw32-gcc i686-w64-mingw32-objdump file awk; do
    command -v "$tool" >/dev/null 2>&1 || fail "required host tool missing: $tool"
done

if [ -d "$OUT" ] && [ -n "$(ls -A "$OUT" 2>/dev/null)" ]; then
    fail "output directory exists and is not empty (refusing to overwrite): $OUT"
fi

ZIG_MD5="$(md5sum "$ZIG" | awk '{print $1}')"
[ "$ZIG_MD5" = "$FIXED_POINT" ] || fail "compiler fixed-point mismatch: md5=$ZIG_MD5 want=$FIXED_POINT"

HEAD_SHA="$(git -C "$ROOT" rev-parse HEAD 2>/dev/null)" || fail "git HEAD unavailable"
[ -n "$HEAD_SHA" ] || fail "empty git HEAD"

SCRATCH="${TMPDIR:-/tmp}/ddraw_stop_pkg_$$"
rm -rf "$SCRATCH"
mkdir -p "$SCRATCH/logs" || fail "scratch mkdir failed"

mkdir -p "$OUT/bin/undersanded" "$OUT/data" "$OUT/fixtures" || fail "package mkdir failed"

build_exe() {
    name="$1"
    entry="$2"
    exe="$3"
    libs="$4"
    ldflags="$5"
    echo "== build $name =="
    if ! ROOT="$ROOT" DUMP_TARGET="-osw" EXTRA_CFLAGS="-O2" \
        EXTRA_LIBS="$libs" EXTRA_LDFLAGS="$ldflags" \
        bash "$CROSS" "$ZIG" "$entry" "$SCRATCH/work_$name" "$exe" \
        >"$SCRATCH/logs/$name.log" 2>&1; then
        tail -30 "$SCRATCH/logs/$name.log" >&2
        fail "build failed: $name"
    fi
    [ -f "$exe" ] || fail "build produced no exe: $name"
}

build_exe z9edit examples/z98/z9edit/main.zig \
    "$OUT/bin/z9edit.exe" "-luser32 -lgdi32" "-Wl,--subsystem,windows"
build_exe z9edit_harness examples/z98/z9edit/tests/z9edit_harness.zig \
    "$OUT/bin/z9edit_harness.exe" "-luser32 -lgdi32" ""
build_exe gfx_demo examples/z98/gfx_demo/main.zig \
    "$OUT/bin/gfx_demo.exe" "-luser32 -lgdi32" ""
build_exe z98view examples/z98/z98view/main.zig \
    "$OUT/bin/z98view.exe" "-luser32 -lgdi32 -lshell32 -ladvapi32" ""
build_exe z9gb examples/z98/z9gb/main.zig \
    "$OUT/bin/z9gb.exe" "-luser32 -lgdi32 -lwinmm" ""
build_exe present_bench examples/z98/present_bench/main.zig \
    "$OUT/bin/present_bench.exe" "-luser32 -lgdi32" ""
build_exe undersanded examples/z98/undersanded/main.zig \
    "$OUT/bin/undersanded/under.exe" "-luser32 -lgdi32 -lwinmm" "-Wl,--subsystem,windows"

# Stage runtime content and fixtures.
cp "$ROOT/examples/z98/undersanded/data.z98" "$OUT/bin/undersanded/data.z98" || fail "copy data.z98"
cp "$ROOT/examples/z98/undersanded/tests/fixtures/sample.txt" "$OUT/bin/undersanded/sample.txt" || fail "copy sample.txt"
cp -R "$ROOT/examples/z98/undersanded/assets" "$OUT/bin/undersanded/assets" || fail "copy undersanded assets"
[ -f "$OUT/bin/undersanded/assets/assets.man" ] || fail "staged assets.man missing"
[ -f "$OUT/bin/undersanded/assets/out/bg_a.zsp" ] || fail "staged out/bg_a.zsp missing"
[ -f "$OUT/bin/undersanded/assets/audio/ambient.wav" ] || fail "staged audio/ambient.wav missing"
cp "$ROOT/examples/z98/z9gb/testdata/synth/minimal.gb" "$OUT/data/minimal.gb" || fail "copy minimal.gb"
cp "$ROOT/examples/z98/z9edit/tests/fixtures/edit_smoke.z98" "$OUT/fixtures/edit_smoke.z98" || fail "copy edit_smoke.z98"
cp "$ROOT/examples/z98/z98view/tests/fixtures/img_big.png" "$OUT/fixtures/img_big.png" || fail "copy img_big.png"

# Full 20-app kit into kit/ (kit script removes/rebuilds KIT itself).
echo "== build kit =="
if ! ZIG="$ZIG" KIT="$OUT/kit" bash "$KIT_SCRIPT" >"$SCRATCH/logs/kit.log" 2>&1; then
    tail -60 "$SCRATCH/logs/kit.log" >&2
    fail "kit build failed"
fi
rm -rf "$OUT/kit/.build" || fail "remove kit build scratch"
[ -f "$OUT/kit/manifest.txt" ] || fail "kit manifest missing"
[ -f "$OUT/kit/README.txt" ] || fail "kit README missing"
[ -f "$OUT/kit/cookbook.md" ] || fail "kit cookbook missing"
KIT_ROWS="$(awk -F'|' '!/^#/ && NF >= 6 {n++} END{print n+0}' "$OUT/kit/manifest.txt")"
[ "$KIT_ROWS" -eq 20 ] || fail "kit manifest app count=$KIT_ROWS (want 20)"

# Win9x closed-world import gate on every shipped executable.
echo "== Win9x import gates =="
IMPORT_COUNT=0
for exe in \
    "$OUT/bin/z9edit.exe" "$OUT/bin/z9edit_harness.exe" \
    "$OUT/bin/gfx_demo.exe" "$OUT/bin/z98view.exe" \
    "$OUT/bin/z9gb.exe" "$OUT/bin/present_bench.exe" \
    "$OUT/bin/undersanded/under.exe"; do
    [ -f "$exe" ] || fail "missing executable for import gate: $exe"
    bash "$CHECK" "$exe" 9x >"$SCRATCH/logs/import_$(basename "$exe").log" 2>&1 \
        || { cat "$SCRATCH/logs/import_$(basename "$exe").log" >&2; fail "Win9x import gate failed: $exe"; }
    IMPORT_COUNT=$((IMPORT_COUNT + 1))
done
while IFS='|' read -r app milestone entry prebuilt rest; do
    case "$app" in ''|'#'*) continue ;; esac
    kexe="$OUT/kit/$prebuilt"
    [ -f "$kexe" ] || fail "kit prebuilt missing: $prebuilt"
    bash "$CHECK" "$kexe" 9x >"$SCRATCH/logs/import_kit_$app.log" 2>&1 \
        || { cat "$SCRATCH/logs/import_kit_$app.log" >&2; fail "kit Win9x import gate failed: $app"; }
    IMPORT_COUNT=$((IMPORT_COUNT + 1))
done < "$OUT/kit/manifest.txt"
echo "ok   - $IMPORT_COUNT executables passed check_win9x_imports.sh 9x"

# Manifest: header, sorted sha256 list (every file except manifest.txt),
# target commands (Win98/P4/DD7, no host Wine mislabeled), host notes comments.
MAN_TMP="$SCRATCH/manifest.txt"
{
    echo "# DDraw STOP package manifest"
    echo "label=$LABEL"
    echo "seed=$SEED"
    echo "fixed_point=$FIXED_POINT"
    if [ "$SEED" = "v183" ]; then
        echo "compiler=$ZIG (md5 $ZIG_MD5; fixed point verified; seed v183 archive md5 $V183_ARCHIVE_MD5)"
    else
        echo "compiler=$ZIG (md5 $ZIG_MD5; fixed point verified; seed $SEED rotated lib)"
    fi
    echo "source_head=$HEAD_SHA"
    echo "# sha256 over every file except manifest.txt, relative path sorted"
    ( cd "$OUT" && find . -type f ! -path './manifest.txt' -printf '%P\n' | LC_ALL=C sort ) \
        | while IFS= read -r rel; do
            h="$(cd "$OUT" && sha256sum "$rel" | awk '{print $1}')"
            printf '%s  %s\n' "$h" "$rel"
        done
    echo "# exact target operator commands (Win98/Pentium 4/DirectDraw7; run from package root)"
    for sc in cell_typing cell_mouse_move cell_scroll cell_theme cell_idle; do
        echo "command=z9edit|$sc|legacy|headless|set PRESENT_HARDWARE=win98-p4-dd7&&bin\\z9edit_harness.exe --present-bench --headless --mode legacy --scenario $sc --frames 30"
        echo "command=z9edit|$sc|legacy|windowed|set PRESENT_HARDWARE=win98-p4-dd7&&bin\\z9edit_harness.exe --present-bench --windowed --mode legacy --scenario $sc --frames 30"
    done
    for sc in cell_full cell_idle; do
        echo "command=gfx_demo|$sc|legacy|headless|set PRESENT_HARDWARE=win98-p4-dd7&&bin\\gfx_demo.exe --present-bench --headless --mode legacy --scenario $sc --frames 30"
        echo "command=gfx_demo|$sc|legacy|windowed|set PRESENT_HARDWARE=win98-p4-dd7&&bin\\gfx_demo.exe --present-bench --windowed --mode legacy --scenario $sc --frames 30"
    done
    for sc in pixel_pan pixel_scale; do
        echo "command=z98view|$sc|legacy|windowed|set PRESENT_HARDWARE=win98-p4-dd7&&bin\\z98view.exe fixtures\\img_big.png --present-bench --windowed --mode legacy --scenario $sc --frames 30"
    done
    for sc in cell_typing cell_full; do
        echo "command=undersanded|$sc|legacy|windowed|set PRESENT_HARDWARE=win98-p4-dd7&&bin\\undersanded\\under.exe --present-bench --windowed --mode legacy --scenario $sc --frames 30"
    done
    for scale in 1 2 3 4; do
        echo "command=z9gb|pixel_scale|legacy|windowed|set PRESENT_HARDWARE=win98-p4-dd7&&bin\\z9gb.exe --windowed --rom data\\minimal.gb --scale $scale --frames 60 --present-bench --mode legacy --scenario pixel_scale --verify --fb-out out_s$scale.fb"
    done
    echo "command=present_bench|all|legacy|headless|set PRESENT_HARDWARE=win98-p4-dd7&&bin\\present_bench.exe --mode legacy --scenario all --headless --frames 30 --verify"
    echo "command=present_bench|all|legacy|windowed|set PRESENT_HARDWARE=win98-p4-dd7&&bin\\present_bench.exe --mode legacy --scenario all --windowed --frames 30 --verify"
    echo "# host Wine evidence ONLY (not target hardware; host hardware ids; never STOP data):"
    echo "#   PRESENT_HARDWARE=host-linux-wine-headless wine bin/present_bench.exe --present-bench --mode legacy --scenario all --headless --frames 30 --verify"
    echo "#   PRESENT_HARDWARE=host-linux-wine-windowed xvfb-run -a -s \"-screen 0 1024x768x24\" wine bin/present_bench.exe --mode legacy --scenario all --windowed --frames 30 --verify"
    echo "#   PRESENT_HARDWARE=host-linux-wine-windowed xvfb-run -a -s \"-screen 0 1024x768x24\" wine bin/z98view.exe fixtures/img_big.png --present-bench --windowed --mode legacy --scenario pixel_pan --frames 30"
    echo "#   PRESENT_HARDWARE=host-linux-wine-windowed xvfb-run -a -s \"-screen 0 1024x768x24\" wine bin/undersanded/under.exe --present-bench --windowed --mode legacy --scenario cell_typing --frames 30"
    echo "#   PRESENT_HARDWARE=host-linux-wine-windowed xvfb-run -a -s \"-screen 0 1024x768x24\" wine bin/z9gb.exe --windowed --rom data/minimal.gb --scale 1 --frames 60 --present-bench --mode legacy --scenario pixel_scale --verify --fb-out out_s1.fb"
    echo "# visual/kit checklist reference (20 prebuilt apps; operator records pass/fail)"
    echo "kit_manifest=kit/manifest.txt"
} > "$MAN_TMP" || fail "write manifest failed"
mv "$MAN_TMP" "$OUT/manifest.txt" || fail "install manifest failed"

# Verify manifest checksums and file coverage immediately.
HASH_CHECK="$SCRATCH/hash_check.txt"
grep -E '^[0-9a-f]{64}  ' "$OUT/manifest.txt" > "$HASH_CHECK" || true
[ -s "$HASH_CHECK" ] || fail "manifest has no sha256 lines"
( cd "$OUT" && sha256sum -c "$HASH_CHECK" ) >"$SCRATCH/logs/sha_check.log" 2>&1 \
    || { tail -20 "$SCRATCH/logs/sha_check.log" >&2; fail "manifest sha256 verification failed"; }
FILE_CHECK="$SCRATCH/file_check.txt"
( cd "$OUT" && find . -type f ! -path './manifest.txt' -printf '%P\n' | LC_ALL=C sort ) > "$FILE_CHECK"
grep -E '^[0-9a-f]{64}  ' "$OUT/manifest.txt" | awk '{print $2}' | LC_ALL=C sort > "$SCRATCH/manifest_paths.txt"
cmp -s "$FILE_CHECK" "$SCRATCH/manifest_paths.txt" \
    || fail "manifest file list mismatch"
KIT_PRE="$(find "$OUT/kit/prebuilt" -maxdepth 2 -name '*.exe' -type f | wc -l | tr -d ' ')"
[ "$KIT_PRE" -eq 20 ] || fail "kit prebuilt exe count=$KIT_PRE (want 20)"

echo "ok   - manifest sha256/file coverage verified ($(wc -l < "$HASH_CHECK" | tr -d ' ') files)"
echo "ok   - package label=$LABEL seed=$SEED fixed_point=$FIXED_POINT"
echo "PREPARE_DDRAW_STOP_PACKAGE PASS: $OUT"
rm -rf "$SCRATCH"
exit 0
