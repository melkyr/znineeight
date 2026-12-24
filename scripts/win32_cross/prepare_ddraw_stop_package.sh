#!/bin/sh
# prepare_ddraw_stop_package.sh - build a complete DDraw STOP package
# (Task E3 baseline / Task S shared / Task D5 final).
#
# Usage: bash scripts/win32_cross/prepare_ddraw_stop_package.sh <baseline|shared|final> <zig1> <out_dir>
#
# Output (git-ignored under lin_bin/ for the saved packages):
#   <out_dir>/manifest.txt
#   <out_dir>/bin/{z9edit,z9edit_harness,gfx_demo,z98view,z9gb,present_bench}.exe
#   <out_dir>/bin/undersanded/{under.exe,data.z98,sample.txt,assets/...}
#   <out_dir>/data/minimal.gb
#   <out_dir>/fixtures/{edit_smoke.z98,img_big.png}
#   <out_dir>/kit/ (baseline/shared only: full p5_all_kit minus build scratch)
#   final additionally writes README.txt + validate_d5.bat /
#   validate_d5_inner.bat (COMMAND.COM-safe D5 matrix runner, undersanded last),
#   validate_d5_nonunder.bat (safe non-under matrix), validate_d5_under.bat
#   (separate under-only test) and validate_d6_partial.bat (quick D6 partial
#   diagnostics); it omits z9edit.exe and any embedded source kit.
#
# The compiler fixed point f6f7fc8adecc6c38802e2acfa04000aa is verified before
# any build. Every executable must pass the closed-world Win9x import gate and
# the manifest hashes every file except manifest.txt.

set -u

usage() {
    echo "usage: bash scripts/win32_cross/prepare_ddraw_stop_package.sh <baseline|shared|final> <zig1> <out_dir>" >&2
}

if [ "$#" -ne 3 ]; then
    usage
    exit 2
fi

LABEL="$1"
ZIG_ARG="$2"
OUT="$3"

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
CROSS="$ROOT/scripts/win32_cross/cross_nocrt.sh"
CHECK="$ROOT/scripts/win32_cross/check_win9x_imports.sh"
KIT_SCRIPT="$ROOT/scripts/win32_cross/prepare_p5_all_kit.sh"
REFRESH_MANIFEST="$ROOT/scripts/win32_cross/refresh_ddraw_stop_manifest.sh"
SEED_CHANGELOG="$ROOT/release/seed/CHANGELOG.md"
SEED_ARCHIVE="$ROOT/release/seed/zig1-seed.tgz"

fail() {
    echo "PREPARE_DDRAW_STOP_PACKAGE FAIL: $1" >&2
    exit 1
}

write_crlf() {
    while IFS= read -r line; do
        printf '%s\r\n' "$line"
    done
}

case "$LABEL" in
    baseline) SEED="v183" ;;
    shared) SEED="v184" ;;
    final) SEED="v185" ;;
    *) usage; fail "label must be baseline, shared, or final (got '$LABEL')" ;;
esac
[ -n "$OUT" ] || fail "out_dir is required"
case "$OUT" in
    ""|"/"|".") fail "refusing unsafe out_dir: '$OUT'" ;;
esac
[ -x "$ZIG_ARG" ] || fail "compiler not executable: $ZIG_ARG"
ZIG="$(cd "$(dirname "$ZIG_ARG")" && pwd)/$(basename "$ZIG_ARG")"
[ -x "$ZIG" ] || fail "compiler path not executable: $ZIG"

for tool in md5sum sha256sum git i686-w64-mingw32-gcc i686-w64-mingw32-objdump file awk grep; do
    command -v "$tool" >/dev/null 2>&1 || fail "required host tool missing: $tool"
done

if [ -d "$OUT" ] && [ -n "$(ls -A "$OUT" 2>/dev/null)" ]; then
    fail "output directory exists and is not empty (refusing to overwrite): $OUT"
fi

# Verify actual seed provenance from the rotation changelog: archive checksum,
# compiler fixed point, and the compiler's adjacent lib manifest checksum/count.
# The label must match the latest recorded seed; final fails closed until seed
# v185 is actually rotated (no fabricated v185 provenance); baseline/shared
# remain bound to the latest single-seed rotation contract.
[ -f "$SEED_CHANGELOG" ] || fail "seed changelog missing: $SEED_CHANGELOG"
[ -f "$SEED_ARCHIVE" ] || fail "seed archive missing: $SEED_ARCHIVE"
LATEST_SEED="$(grep -m1 -oE 'seed v[0-9]+' "$SEED_CHANGELOG" | awk '{print $2}')"
LATEST_FIXED_POINT="$(grep -m1 '^| fixed point |' "$SEED_CHANGELOG" | grep -oE '[0-9a-f]{32}' | head -1)"
LATEST_LIB_MD5="$(grep -m1 '^| lib manifest |' "$SEED_CHANGELOG" | grep -oE '[0-9a-f]{32}' | head -1)"
LATEST_LIB_COUNT="$(grep -m1 '^| lib manifest |' "$SEED_CHANGELOG" | grep -oE '[0-9]+ std files' | grep -oE '[0-9]+' | head -1)"
LATEST_ARCHIVE_MD5="$(grep -m1 '^| archive md5 |' "$SEED_CHANGELOG" | grep -oE '[0-9a-f]{32}' | head -1)"
[ -n "$LATEST_SEED" ] || fail "cannot parse latest seed label from $SEED_CHANGELOG"
[ -n "$LATEST_FIXED_POINT" ] || fail "cannot parse latest fixed point from $SEED_CHANGELOG"
[ -n "$LATEST_LIB_MD5" ] || fail "cannot parse latest lib manifest md5 from $SEED_CHANGELOG"
[ -n "$LATEST_LIB_COUNT" ] || fail "cannot parse latest lib file count from $SEED_CHANGELOG"
[ -n "$LATEST_ARCHIVE_MD5" ] || fail "cannot parse latest archive md5 from $SEED_CHANGELOG"
if [ "$LATEST_SEED" != "$SEED" ]; then
    fail "label=$LABEL requires seed $SEED but latest rotated seed is $LATEST_SEED; refusing to build/label unverified seed (required seed must be rotated first)"
fi
FIXED_POINT="$LATEST_FIXED_POINT"
ZIG_MD5="$(md5sum "$ZIG" | awk '{print $1}')"
[ "$ZIG_MD5" = "$FIXED_POINT" ] || fail "compiler fixed-point mismatch: md5=$ZIG_MD5 want=$FIXED_POINT (seed $SEED)"
ZIG_DIR="$(dirname "$ZIG")"
LIB_DIR="$ZIG_DIR/lib"
[ -d "$LIB_DIR" ] || fail "compiler lib directory missing: $LIB_DIR (seed $SEED verification requires adjacent lib/)"
LIB_COUNT="$(cd "$LIB_DIR" && ls -1 std*.zig 2>/dev/null | LC_ALL=C sort | wc -l | tr -d ' ')"
[ "$LIB_COUNT" -gt 0 ] || fail "compiler lib directory has no std*.zig files: $LIB_DIR"
[ "$LIB_COUNT" = "$LATEST_LIB_COUNT" ] || fail "seed $SEED lib file count mismatch: got $LIB_COUNT want $LATEST_LIB_COUNT"
LIB_MANIFEST_MD5="$(cd "$LIB_DIR" && ls -1 std*.zig | LC_ALL=C sort | xargs md5sum | md5sum | awk '{print $1}')"
[ "$LIB_MANIFEST_MD5" = "$LATEST_LIB_MD5" ] || fail "seed $SEED lib manifest mismatch: got $LIB_MANIFEST_MD5 want $LATEST_LIB_MD5 (compiler/lib not from labeled seed)"
ARCHIVE_MD5="$(md5sum "$SEED_ARCHIVE" | awk '{print $1}')"
[ "$ARCHIVE_MD5" = "$LATEST_ARCHIVE_MD5" ] || fail "seed $SEED archive md5 mismatch: got $ARCHIVE_MD5 want $LATEST_ARCHIVE_MD5"
case "$SEED" in
    v183) SEED_DESC="seed v183 (P5M5 post-audit stdlib batch)" ;;
    v184) SEED_DESC="seed v184 (rotated shared CPU stdlib)" ;;
    v185) SEED_DESC="seed v185 (rotated D3D7 presentation stdlib)" ;;
    *) fail "unknown seed description for $SEED" ;;
esac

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

if [ "$LABEL" != "final" ]; then
    build_exe z9edit examples/z98/z9edit/main.zig \
        "$OUT/bin/z9edit.exe" "-luser32 -lgdi32" "-Wl,--subsystem,windows"
fi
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

if [ "$LABEL" = "final" ]; then
    echo "== final minimal README + COMMAND.COM validation scripts =="
    cat <<'EOF' > "$SCRATCH/README_lf.txt"
DDraw D3D7 final validation package (D5)
========================================
label=final
seed=@@SEED@@
seed description: @@SEED_DESC@@
fixed point: @@FIXED_POINT@@
archive md5: @@ARCHIVE_MD5@@
lib manifest: @@LIB_COUNT@@ std .zig files; md5 @@LIB_MANIFEST_MD5@@
source_head=@@SOURCE_HEAD@@

This is the minimal final D5 benchmark runtime handoff. No source kit is
embedded in this package; the separate slim build/source kit is at
lin_bin/p5_all_kit_v185/. Package contents are manifest.txt, README.txt,
validate_d5.bat, validate_d5_inner.bat, validate_d5_nonunder.bat,
validate_d5_under.bat, validate_d6_partial.bat, bin/ (.exe +
undersanded data/sample/assets), data/ and fixtures/.

Target hardware: Windows 98, Pentium 4, DirectDraw7.
Run from the package root in Win98 COMMAND.COM:

  validate_d5.bat                (full final D5 matrix, undersanded last)
  validate_d5_nonunder.bat       (safe non-under D5 matrix; no undersanded)
  validate_d5_under.bat          (separate final undersanded run only)

For a quick D6 partial diagnostic run (no full matrix):

  validate_d6_partial.bat

validate_d5.bat re-launches COMMAND.COM with /E:4096 and runs
validate_d5_inner.bat so PRESENT_HARDWARE and presenter override set lines
apply even with a small inherited environment. The inner batch runs the D2-D4
and D6 compatibility harness checks, app/windowed D3D7 metrics, forced
glyph/GDI/memory fallback checks, and runs undersanded last (after the final
environment reset) with a crash-risk warning and pause (Dr Watson is optional
if present), then writes outputs plus *_rc.txt (OK/FAIL) files under d5_out\
using goto/label status capture (no %ERRORLEVEL%, no 2>&1, no cmd.exe-only
syntax).
d5_out\env*.txt snapshots show the applied target/presenter variables.
validate_d5_nonunder.bat runs the same safe D5 matrix without any undersanded
command or under-related environment/output. validate_d5_under.bat runs only
the final undersanded test: it sets the same target/presenter overrides plus
Z98_UNDER_DIAG=1, deletes any old root under_boot.txt and under_crash.txt,
warns and pauses (Dr Watson is optional if present; scripts never launch it),
runs undersanded with goto/label rc capture, copies root under_boot.txt to
d5_out\under_boot.txt and root under_crash.txt to d5_out\under_crash.txt if
present after return, and resets env including Z98_UNDER_DIAG=0. With
Z98_UNDER_DIAG=1 under.exe itself appends boot markers to under_boot.txt and
writes under_crash.txt via its SEH crash logger; no marker/crash file is
written when unset.
validate_d6_partial.bat is a quick COMMAND.COM-safe present_bench-only
partial check for --d3d7-align (normal), --d3d7-align and --d3d7-cell-check
with Z98_D3D7_ALPHA_BLEND_DIAG=1, and --d3d7-px-wrapper-check
with Z98_D3D7_ALPHA_BLEND_DIAG=0, writing d5_out\d6_*.txt plus *_rc.txt
(d5_out\d6_env.txt snapshots the environment and appends the blend enable).
Its logs also show the D6R14 runtime-selected A8 atlas / d3d7AtlasSelect
diagnostic. It runs no undersanded command.

Operator under.exe preflight (Dr Watson optional; final undersanded run):
undersanded\under.exe must remain the last D5 test, run only after fix
confidence is established. Explicit warning: do not run under.exe before fix
confidence. Dr Watson is optional if present, not required; scripts never
launch it. If desired, start DRWATSON.EXE manually before
validate_d5_under.bat or full validate_d5.bat. With Z98_UNDER_DIAG=1,
under.exe itself appends boot markers to package-root under_boot.txt and
writes under_crash.txt via its SEH crash logger (no boot/crash file when
unset). Both scripts delete any old root under_boot.txt and under_crash.txt
before the under run and copy them to d5_out\under_boot.txt and
d5_out\under_crash.txt if present after return/crash. If undersanded crashes
or the target needs restart, before restarting/recopying copy package-root
under_boot.txt and under_crash.txt (and C:\WINDOWS\DRWATSON\DRWATSON.LOG if
present) into d5_out\. Dr Watson is diagnostic evidence only, not a fix. Do
not run under.exe before fix confidence; keep under.exe last.

D6 compatibility: shared DirectDraw open prefers DirectDrawCreateEx +
QueryInterface(IID_IDirect3D7) with legacy DirectDrawCreate/IID_IDirectDraw7
fallback; normal logs show `DirectDrawCreateEx hr=...` +
`QueryInterface(IID_IDirect3D7) hr=...` (or legacy fallback lines). With
Z98_GFX_D3D7_DIAG=1 (set by validate_d5_inner.bat and present_bench), d3d7Open
logs stage + HRESULT diagnostics (QI IDirect3D7, CreateDevice HAL,
SetRenderTarget, device_caps, viewport, CreateSurface, atlas/POT/32bpp gates).
--d3d7-align/--d3d7-cell-check/--d3d7-scroll-check print
`metrics cw=<n> ch=<n> buffer=<bw>x<bh> cell_range=1..8x1..16
atlas_metrics_ok=<0|1>`; D3D7 cell geometry uses actual cw/ch (target 8x15,
host 8x16) within the 8x16 atlas slot. --d3d7-pixel-check exercises POT
texture allocation/actual-dimension UV mapping on POW2 caps, the 565/RGB32
format switch, and 32bpp BGRX render-depth capability gates/fallback.
D3D7 atlas selection is runtime-selected per open: A8R8G8B8 preferred
(<=128 KiB total atlas budget) with verified A4R4G4B4/A1R5G5B5 fallbacks.
Each open validates candidates with CreateSurface, returned surface-desc
checks, and an alpha-render self-test; restore re-probes selection, and if
all candidates fail open falls back cleanly to the existing presenter chain
(d3d7 -> glyph/CPU -> GDI -> memory). With Z98_GFX_D3D7_DIAG=1 logs show
`d3d7AtlasSelect fmt=<a8r8g8b8|a4r4g4b4|a1r5g5b5>
caps=<default|video|system> result=ok` (or `result=fail
reason=<create|desc|upload|bind|selftest>`) per candidate.

The manifest lists the same direct target commands and sha256 checksums for
every package file except manifest.txt. COMMAND.COM note: redirects are simple
> / >> and status uses goto/label.

Required target evidence (PENDING until the operator returns real output):
- d5_out\align_rc.txt, cell_rc.txt, pixel_rc.txt, wrapper_rc.txt, scroll_rc.txt
  contain OK and the matching .txt files contain the pixel-exact ok lines from
  docs/development/ddraw-d3d7-validation.md (target align metrics/ok uses
  actual cw=8,ch=15 -> `ok glyph=A 8x15 pixel-exact`; host 8x16; cell/scroll
  print matching metrics lines and fail on out-of-range metrics).
- App/windowed metric files (z9edit_cell.txt, gfx_demo_cell.txt,
  z98view_pixel.txt, undersanded_cell.txt, z9gb_s1..s4.txt, present_bench_auto.txt,
  present_bench_d3d7.txt) contain hardware=win98-p4-dd7 and the D3D7 cell/pixel
  scenarios report presenter=d3d7 fallback=0. undersanded_cell.txt must also
  contain no VERIFY FAIL line (under.exe is Windows GUI subsystem; some Win98
  COMMAND.COM shells do not wait/capture its exit status in ERRORLEVEL).
- Optional D6 present_bench-only partial diagnostics: d5_out\d6_align_rc.txt,
  d6_align_blend_rc.txt, d6_cell_blend_rc.txt, d6_wrapper_rc.txt contain OK,
  d5_out\d6_env.txt shows the partial env (including appended
  Z98_D3D7_ALPHA_BLEND_DIAG=1), and blend-mode logs include SRCBLEND/DESTBLEND
  state readbacks. validate_d6_partial.bat runs no undersanded command.
- d5_out\shared_d3d7.txt shows shared info kind=d3d7 glyph_cache=0,
  shared fallback=0, shared scroll hash=<hash>, ok - shared scroll
  overlays-gutter-selection, SHARED_TEST OK. shared_glyph.txt and
  shared_gdi.txt must print the same scroll hash and pass; present_bench_memory.txt
  must report presenter=memory fallback=0.
- STOP targets: z9gb pixel_scale scales 1/2/3/4 total_us <= 3,175,866 /
  3,257,114 / 3,278,025 / 3,315,534; z98view pixel_pan/pixel_scale total_us <=
  877,245 / 877,692; D3D7 cell windowed total_us <= min(baseline legacy,
  shared CPU) where shared is lower, with no idle/mouse/theme regression;
  atlas runtime-selected A8R8G8B8 preferred (<=128 KiB total atlas budget)
  with verified A4R4G4B4/A1R5G5B5 fallbacks (per-open CreateSurface/desc/
  alpha-render self-test, restore re-probe, all-fail existing presenter
  fallback); allocations bounded/restored/freed on close; target RSS must not
  exceed baseline legacy by more than 1 MiB for z9gb/z98view.
- Also record target RSS, PE BSS, and per-scenario mem_bytes, as well as package
  label/seed/fixed_point/source_head and any visual observation.

Missing or failing operator output is STOP-present. No target PASS is claimed
by the package or repository until the operator evidence is recorded.
EOF
    sed -e "s|@@SEED@@|$SEED|g" \
        -e "s|@@SEED_DESC@@|$SEED_DESC|g" \
        -e "s|@@FIXED_POINT@@|$FIXED_POINT|g" \
        -e "s|@@ARCHIVE_MD5@@|$ARCHIVE_MD5|g" \
        -e "s|@@LIB_COUNT@@|$LIB_COUNT|g" \
        -e "s|@@LIB_MANIFEST_MD5@@|$LIB_MANIFEST_MD5|g" \
        -e "s|@@SOURCE_HEAD@@|$HEAD_SHA|g" \
        "$SCRATCH/README_lf.txt" | write_crlf > "$OUT/README.txt" \
        || fail "write final README failed"
    cat <<'EOF' | write_crlf > "$OUT/validate_d5.bat" || fail "write validate_d5.bat failed"
@echo off
rem D5 final validation matrix wrapper (label=final seed=v185).
rem Re-launch COMMAND.COM with a 4096-byte environment so target/presenter
rem set lines apply even when the inherited environment space is small.
command.com /E:4096 /C validate_d5_inner.bat
EOF
    cat <<'EOF' | write_crlf > "$OUT/validate_d5_inner.bat" || fail "write validate_d5_inner.bat failed"
@echo off
rem D5 final validation matrix inner (label=final seed=v185 hardware=win98-p4-dd7).
rem Run validate_d5.bat from package root; evidence goes under d5_out\.
if not exist d5_out mkdir d5_out
set PRESENT_HARDWARE=win98-p4-dd7
set Z98_GFX_D3D7_DIAG=1
set Z98_GFX_PRESENTER=auto
set Z98_GFX_SOFTWARE=0
set Z98_GFX_FORCE_DDRAW=0
set Z98_GFX_FORCE_TEXT_FALLBACK=0
set Z98_GFX_NO_GLYPH_CACHE=0
echo PRESENT_HARDWARE=%PRESENT_HARDWARE% > d5_out\env.txt
echo Z98_GFX_D3D7_DIAG=%Z98_GFX_D3D7_DIAG% >> d5_out\env.txt
echo Z98_GFX_PRESENTER=%Z98_GFX_PRESENTER% >> d5_out\env.txt
echo Z98_GFX_SOFTWARE=%Z98_GFX_SOFTWARE% >> d5_out\env.txt
echo Z98_GFX_FORCE_DDRAW=%Z98_GFX_FORCE_DDRAW% >> d5_out\env.txt
echo Z98_GFX_FORCE_TEXT_FALLBACK=%Z98_GFX_FORCE_TEXT_FALLBACK% >> d5_out\env.txt
echo Z98_GFX_NO_GLYPH_CACHE=%Z98_GFX_NO_GLYPH_CACHE% >> d5_out\env.txt
bin\present_bench.exe --d3d7-align > d5_out\align.txt
if errorlevel 1 goto f1
echo OK > d5_out\align_rc.txt
goto d1
:f1
echo FAIL > d5_out\align_rc.txt
:d1
bin\present_bench.exe --d3d7-cell-check > d5_out\cell.txt
if errorlevel 1 goto f2
echo OK > d5_out\cell_rc.txt
goto d2
:f2
echo FAIL > d5_out\cell_rc.txt
:d2
bin\present_bench.exe --d3d7-pixel-check > d5_out\pixel.txt
if errorlevel 1 goto f3
echo OK > d5_out\pixel_rc.txt
goto d3
:f3
echo FAIL > d5_out\pixel_rc.txt
:d3
bin\present_bench.exe --d3d7-px-wrapper-check > d5_out\wrapper.txt
if errorlevel 1 goto f4
echo OK > d5_out\wrapper_rc.txt
goto d4
:f4
echo FAIL > d5_out\wrapper_rc.txt
:d4
bin\present_bench.exe --d3d7-scroll-check > d5_out\scroll.txt
if errorlevel 1 goto f5
echo OK > d5_out\scroll_rc.txt
goto d5
:f5
echo FAIL > d5_out\scroll_rc.txt
:d5
bin\present_bench.exe --mode shared --scenario all --windowed --frames 30 --verify > d5_out\present_bench_auto.txt
if errorlevel 1 goto f6
echo OK > d5_out\present_bench_auto_rc.txt
goto d6
:f6
echo FAIL > d5_out\present_bench_auto_rc.txt
:d6
bin\present_bench.exe --mode shared --scenario all --windowed --frames 30 --verify --presenter d3d7 > d5_out\present_bench_d3d7.txt
if errorlevel 1 goto f7
echo OK > d5_out\present_bench_d3d7_rc.txt
goto d7
:f7
echo FAIL > d5_out\present_bench_d3d7_rc.txt
:d7
bin\z9edit_harness.exe --present-bench --windowed --mode shared --scenario all --frames 30 --verify > d5_out\z9edit_cell.txt
if errorlevel 1 goto f8
echo OK > d5_out\z9edit_cell_rc.txt
goto d8
:f8
echo FAIL > d5_out\z9edit_cell_rc.txt
:d8
bin\gfx_demo.exe --present-bench --windowed --mode shared --scenario all --frames 30 --verify > d5_out\gfx_demo_cell.txt
if errorlevel 1 goto f9
echo OK > d5_out\gfx_demo_cell_rc.txt
goto d9
:f9
echo FAIL > d5_out\gfx_demo_cell_rc.txt
:d9
bin\z98view.exe fixtures\img_big.png --present-bench --windowed --mode shared --scenario all --frames 30 --verify > d5_out\z98view_pixel.txt
if errorlevel 1 goto f10
echo OK > d5_out\z98view_pixel_rc.txt
goto d10
:f10
echo FAIL > d5_out\z98view_pixel_rc.txt
:d10

bin\z9gb.exe --windowed --rom data\minimal.gb --scale 1 --frames 60 --present-bench --mode shared --scenario pixel_scale --verify --fb-out d5_out\z9gb_s1.fb > d5_out\z9gb_s1.txt
if errorlevel 1 goto f12
echo OK > d5_out\z9gb_s1_rc.txt
goto d12
:f12
echo FAIL > d5_out\z9gb_s1_rc.txt
:d12
bin\z9gb.exe --windowed --rom data\minimal.gb --scale 2 --frames 60 --present-bench --mode shared --scenario pixel_scale --verify --fb-out d5_out\z9gb_s2.fb > d5_out\z9gb_s2.txt
if errorlevel 1 goto f13
echo OK > d5_out\z9gb_s2_rc.txt
goto d13
:f13
echo FAIL > d5_out\z9gb_s2_rc.txt
:d13
bin\z9gb.exe --windowed --rom data\minimal.gb --scale 3 --frames 60 --present-bench --mode shared --scenario pixel_scale --verify --fb-out d5_out\z9gb_s3.fb > d5_out\z9gb_s3.txt
if errorlevel 1 goto f14
echo OK > d5_out\z9gb_s3_rc.txt
goto d14
:f14
echo FAIL > d5_out\z9gb_s3_rc.txt
:d14
bin\z9gb.exe --windowed --rom data\minimal.gb --scale 4 --frames 60 --present-bench --mode shared --scenario pixel_scale --verify --fb-out d5_out\z9gb_s4.fb > d5_out\z9gb_s4.txt
if errorlevel 1 goto f15
echo OK > d5_out\z9gb_s4_rc.txt
goto d15
:f15
echo FAIL > d5_out\z9gb_s4_rc.txt
:d15
bin\gfx_demo.exe --shared-test > d5_out\shared_d3d7.txt
if errorlevel 1 goto f16
echo OK > d5_out\shared_d3d7_rc.txt
goto d16
:f16
echo FAIL > d5_out\shared_d3d7_rc.txt
:d16
set Z98_GFX_PRESENTER=glyph
echo Z98_GFX_PRESENTER=%Z98_GFX_PRESENTER% > d5_out\env_glyph.txt
bin\gfx_demo.exe --shared-test > d5_out\shared_glyph.txt
if errorlevel 1 goto f17
echo OK > d5_out\shared_glyph_rc.txt
goto d17
:f17
echo FAIL > d5_out\shared_glyph_rc.txt
:d17
set Z98_GFX_PRESENTER=auto
set Z98_GFX_SOFTWARE=1
echo Z98_GFX_SOFTWARE=%Z98_GFX_SOFTWARE% > d5_out\env_gdi.txt
echo Z98_GFX_PRESENTER=%Z98_GFX_PRESENTER% >> d5_out\env_gdi.txt
bin\gfx_demo.exe --shared-test > d5_out\shared_gdi.txt
if errorlevel 1 goto f18
echo OK > d5_out\shared_gdi_rc.txt
goto d18
:f18
echo FAIL > d5_out\shared_gdi_rc.txt
:d18
bin\present_bench.exe --mode shared --scenario all --windowed --frames 30 --verify > d5_out\present_bench_gdi.txt
if errorlevel 1 goto f19
echo OK > d5_out\present_bench_gdi_rc.txt
goto d19
:f19
echo FAIL > d5_out\present_bench_gdi_rc.txt
:d19
set Z98_GFX_SOFTWARE=0
set Z98_GFX_PRESENTER=memory
echo Z98_GFX_PRESENTER=%Z98_GFX_PRESENTER% > d5_out\env_memory.txt
echo Z98_GFX_SOFTWARE=%Z98_GFX_SOFTWARE% >> d5_out\env_memory.txt
bin\present_bench.exe --mode shared --scenario all --headless --frames 30 --verify > d5_out\present_bench_memory.txt
if errorlevel 1 goto f20
echo OK > d5_out\present_bench_memory_rc.txt
goto d20
:f20
echo FAIL > d5_out\present_bench_memory_rc.txt
:d20
set Z98_GFX_SOFTWARE=0
set Z98_GFX_PRESENTER=auto
set Z98_GFX_FORCE_DDRAW=0
set Z98_GFX_FORCE_TEXT_FALLBACK=0
set Z98_GFX_NO_GLYPH_CACHE=0
echo WARNING: under.exe crash risk; do not run before fix confidence.
echo Dr Watson is optional if present; start DRWATSON.EXE manually if desired (script never launches it).
echo under.exe itself writes under_boot.txt (append markers) and under_crash.txt when Z98_UNDER_DIAG=1.
echo After crash/restart copy package-root under_boot.txt and under_crash.txt (if present) to d5_out\.
pause
set Z98_UNDER_DIAG=1
if exist under_boot.txt del under_boot.txt
if exist under_crash.txt del under_crash.txt
bin\undersanded\under.exe --present-bench --windowed --mode shared --scenario all --frames 30 --verify > d5_out\undersanded_cell.txt
if errorlevel 1 goto f21
echo OK > d5_out\undersanded_cell_rc.txt
goto d21
:f21
echo FAIL > d5_out\undersanded_cell_rc.txt
:d21
if exist under_boot.txt copy under_boot.txt d5_out\under_boot.txt
if exist under_crash.txt copy under_crash.txt d5_out\under_crash.txt
set Z98_UNDER_DIAG=0
EOF
    cat <<'EOF' | write_crlf > "$OUT/validate_d5_nonunder.bat" || fail "write validate_d5_nonunder.bat failed"
@echo off
rem D5 final safe non-under validation matrix (label=final seed=v185 hardware=win98-p4-dd7).
rem Runs no final under command or under diagnostics; run from package root.
if not exist d5_out mkdir d5_out
set PRESENT_HARDWARE=win98-p4-dd7
set Z98_GFX_D3D7_DIAG=1
set Z98_GFX_PRESENTER=auto
set Z98_GFX_SOFTWARE=0
set Z98_GFX_FORCE_DDRAW=0
set Z98_GFX_FORCE_TEXT_FALLBACK=0
set Z98_GFX_NO_GLYPH_CACHE=0
echo PRESENT_HARDWARE=%PRESENT_HARDWARE% > d5_out\env.txt
echo Z98_GFX_D3D7_DIAG=%Z98_GFX_D3D7_DIAG% >> d5_out\env.txt
echo Z98_GFX_PRESENTER=%Z98_GFX_PRESENTER% >> d5_out\env.txt
echo Z98_GFX_SOFTWARE=%Z98_GFX_SOFTWARE% >> d5_out\env.txt
echo Z98_GFX_FORCE_DDRAW=%Z98_GFX_FORCE_DDRAW% >> d5_out\env.txt
echo Z98_GFX_FORCE_TEXT_FALLBACK=%Z98_GFX_FORCE_TEXT_FALLBACK% >> d5_out\env.txt
echo Z98_GFX_NO_GLYPH_CACHE=%Z98_GFX_NO_GLYPH_CACHE% >> d5_out\env.txt
bin\present_bench.exe --d3d7-align > d5_out\align.txt
if errorlevel 1 goto f1
echo OK > d5_out\align_rc.txt
goto d1
:f1
echo FAIL > d5_out\align_rc.txt
:d1
bin\present_bench.exe --d3d7-cell-check > d5_out\cell.txt
if errorlevel 1 goto f2
echo OK > d5_out\cell_rc.txt
goto d2
:f2
echo FAIL > d5_out\cell_rc.txt
:d2
bin\present_bench.exe --d3d7-pixel-check > d5_out\pixel.txt
if errorlevel 1 goto f3
echo OK > d5_out\pixel_rc.txt
goto d3
:f3
echo FAIL > d5_out\pixel_rc.txt
:d3
bin\present_bench.exe --d3d7-px-wrapper-check > d5_out\wrapper.txt
if errorlevel 1 goto f4
echo OK > d5_out\wrapper_rc.txt
goto d4
:f4
echo FAIL > d5_out\wrapper_rc.txt
:d4
bin\present_bench.exe --d3d7-scroll-check > d5_out\scroll.txt
if errorlevel 1 goto f5
echo OK > d5_out\scroll_rc.txt
goto d5
:f5
echo FAIL > d5_out\scroll_rc.txt
:d5
bin\present_bench.exe --mode shared --scenario all --windowed --frames 30 --verify > d5_out\present_bench_auto.txt
if errorlevel 1 goto f6
echo OK > d5_out\present_bench_auto_rc.txt
goto d6
:f6
echo FAIL > d5_out\present_bench_auto_rc.txt
:d6
bin\present_bench.exe --mode shared --scenario all --windowed --frames 30 --verify --presenter d3d7 > d5_out\present_bench_d3d7.txt
if errorlevel 1 goto f7
echo OK > d5_out\present_bench_d3d7_rc.txt
goto d7
:f7
echo FAIL > d5_out\present_bench_d3d7_rc.txt
:d7
bin\z9edit_harness.exe --present-bench --windowed --mode shared --scenario all --frames 30 --verify > d5_out\z9edit_cell.txt
if errorlevel 1 goto f8
echo OK > d5_out\z9edit_cell_rc.txt
goto d8
:f8
echo FAIL > d5_out\z9edit_cell_rc.txt
:d8
bin\gfx_demo.exe --present-bench --windowed --mode shared --scenario all --frames 30 --verify > d5_out\gfx_demo_cell.txt
if errorlevel 1 goto f9
echo OK > d5_out\gfx_demo_cell_rc.txt
goto d9
:f9
echo FAIL > d5_out\gfx_demo_cell_rc.txt
:d9
bin\z98view.exe fixtures\img_big.png --present-bench --windowed --mode shared --scenario all --frames 30 --verify > d5_out\z98view_pixel.txt
if errorlevel 1 goto f10
echo OK > d5_out\z98view_pixel_rc.txt
goto d10
:f10
echo FAIL > d5_out\z98view_pixel_rc.txt
:d10

bin\z9gb.exe --windowed --rom data\minimal.gb --scale 1 --frames 60 --present-bench --mode shared --scenario pixel_scale --verify --fb-out d5_out\z9gb_s1.fb > d5_out\z9gb_s1.txt
if errorlevel 1 goto f12
echo OK > d5_out\z9gb_s1_rc.txt
goto d12
:f12
echo FAIL > d5_out\z9gb_s1_rc.txt
:d12
bin\z9gb.exe --windowed --rom data\minimal.gb --scale 2 --frames 60 --present-bench --mode shared --scenario pixel_scale --verify --fb-out d5_out\z9gb_s2.fb > d5_out\z9gb_s2.txt
if errorlevel 1 goto f13
echo OK > d5_out\z9gb_s2_rc.txt
goto d13
:f13
echo FAIL > d5_out\z9gb_s2_rc.txt
:d13
bin\z9gb.exe --windowed --rom data\minimal.gb --scale 3 --frames 60 --present-bench --mode shared --scenario pixel_scale --verify --fb-out d5_out\z9gb_s3.fb > d5_out\z9gb_s3.txt
if errorlevel 1 goto f14
echo OK > d5_out\z9gb_s3_rc.txt
goto d14
:f14
echo FAIL > d5_out\z9gb_s3_rc.txt
:d14
bin\z9gb.exe --windowed --rom data\minimal.gb --scale 4 --frames 60 --present-bench --mode shared --scenario pixel_scale --verify --fb-out d5_out\z9gb_s4.fb > d5_out\z9gb_s4.txt
if errorlevel 1 goto f15
echo OK > d5_out\z9gb_s4_rc.txt
goto d15
:f15
echo FAIL > d5_out\z9gb_s4_rc.txt
:d15
bin\gfx_demo.exe --shared-test > d5_out\shared_d3d7.txt
if errorlevel 1 goto f16
echo OK > d5_out\shared_d3d7_rc.txt
goto d16
:f16
echo FAIL > d5_out\shared_d3d7_rc.txt
:d16
set Z98_GFX_PRESENTER=glyph
echo Z98_GFX_PRESENTER=%Z98_GFX_PRESENTER% > d5_out\env_glyph.txt
bin\gfx_demo.exe --shared-test > d5_out\shared_glyph.txt
if errorlevel 1 goto f17
echo OK > d5_out\shared_glyph_rc.txt
goto d17
:f17
echo FAIL > d5_out\shared_glyph_rc.txt
:d17
set Z98_GFX_PRESENTER=auto
set Z98_GFX_SOFTWARE=1
echo Z98_GFX_SOFTWARE=%Z98_GFX_SOFTWARE% > d5_out\env_gdi.txt
echo Z98_GFX_PRESENTER=%Z98_GFX_PRESENTER% >> d5_out\env_gdi.txt
bin\gfx_demo.exe --shared-test > d5_out\shared_gdi.txt
if errorlevel 1 goto f18
echo OK > d5_out\shared_gdi_rc.txt
goto d18
:f18
echo FAIL > d5_out\shared_gdi_rc.txt
:d18
bin\present_bench.exe --mode shared --scenario all --windowed --frames 30 --verify > d5_out\present_bench_gdi.txt
if errorlevel 1 goto f19
echo OK > d5_out\present_bench_gdi_rc.txt
goto d19
:f19
echo FAIL > d5_out\present_bench_gdi_rc.txt
:d19
set Z98_GFX_SOFTWARE=0
set Z98_GFX_PRESENTER=memory
echo Z98_GFX_PRESENTER=%Z98_GFX_PRESENTER% > d5_out\env_memory.txt
echo Z98_GFX_SOFTWARE=%Z98_GFX_SOFTWARE% >> d5_out\env_memory.txt
bin\present_bench.exe --mode shared --scenario all --headless --frames 30 --verify > d5_out\present_bench_memory.txt
if errorlevel 1 goto f20
echo OK > d5_out\present_bench_memory_rc.txt
goto d20
:f20
echo FAIL > d5_out\present_bench_memory_rc.txt
:d20
set Z98_GFX_SOFTWARE=0
set Z98_GFX_PRESENTER=auto
set Z98_GFX_FORCE_DDRAW=0
set Z98_GFX_FORCE_TEXT_FALLBACK=0
set Z98_GFX_NO_GLYPH_CACHE=0
EOF
    cat <<'EOF' | write_crlf > "$OUT/validate_d5_under.bat" || fail "write validate_d5_under.bat failed"
@echo off
rem D5 final under-only validation (label=final seed=v185 hardware=win98-p4-dd7).
rem WARNING: under.exe can crash the target. This script never launches Dr. Watson.
rem Dr Watson is optional if present; run only after fix confidence.
rem under.exe itself writes under_boot.txt (append markers) and under_crash.txt when Z98_UNDER_DIAG=1.
rem After crash/restart copy package-root under_boot.txt and under_crash.txt (if present) to d5_out\.
if not exist d5_out mkdir d5_out
echo WARNING: under.exe crash risk; do not run before fix confidence.
echo Dr Watson is optional if present; start DRWATSON.EXE manually if desired (script never launches it).
echo under.exe itself writes under_boot.txt (append markers) and under_crash.txt when Z98_UNDER_DIAG=1.
echo After crash/restart copy package-root under_boot.txt and under_crash.txt (if present) to d5_out\.
pause
set PRESENT_HARDWARE=win98-p4-dd7
set Z98_GFX_D3D7_DIAG=1
set Z98_GFX_PRESENTER=auto
set Z98_GFX_SOFTWARE=0
set Z98_GFX_FORCE_DDRAW=0
set Z98_GFX_FORCE_TEXT_FALLBACK=0
set Z98_GFX_NO_GLYPH_CACHE=0
set Z98_UNDER_DIAG=1
if exist under_boot.txt del under_boot.txt
if exist under_crash.txt del under_crash.txt
bin\undersanded\under.exe --present-bench --windowed --mode shared --scenario all --frames 30 --verify > d5_out\undersanded_cell.txt
if errorlevel 1 goto f1
echo OK > d5_out\undersanded_cell_rc.txt
goto d1
:f1
echo FAIL > d5_out\undersanded_cell_rc.txt
:d1
if exist under_boot.txt copy under_boot.txt d5_out\under_boot.txt
if exist under_crash.txt copy under_crash.txt d5_out\under_crash.txt
set PRESENT_HARDWARE=
set Z98_GFX_D3D7_DIAG=0
set Z98_GFX_PRESENTER=auto
set Z98_GFX_SOFTWARE=0
set Z98_GFX_FORCE_DDRAW=0
set Z98_GFX_FORCE_TEXT_FALLBACK=0
set Z98_GFX_NO_GLYPH_CACHE=0
set Z98_UNDER_DIAG=0
EOF
    cat <<'EOF' | write_crlf > "$OUT/validate_d6_partial.bat" || fail "write validate_d6_partial.bat failed"
@echo off
rem D6 present_bench-only partial diagnostics (label=d6_partial hardware=win98-p4-dd7).
rem Run from package root. Writes evidence into d5_out\.
if not exist d5_out mkdir d5_out
set PRESENT_HARDWARE=win98-p4-dd7
set Z98_GFX_D3D7_DIAG=1
set Z98_GFX_PRESENTER=auto
set Z98_GFX_SOFTWARE=0
set Z98_GFX_FORCE_DDRAW=0
set Z98_GFX_FORCE_TEXT_FALLBACK=0
set Z98_GFX_NO_GLYPH_CACHE=0
set Z98_D3D7_ALPHA_BLEND_DIAG=0
echo PRESENT_HARDWARE=%PRESENT_HARDWARE% > d5_out\d6_env.txt
echo Z98_GFX_D3D7_DIAG=%Z98_GFX_D3D7_DIAG% >> d5_out\d6_env.txt
echo Z98_GFX_PRESENTER=%Z98_GFX_PRESENTER% >> d5_out\d6_env.txt
echo Z98_GFX_SOFTWARE=%Z98_GFX_SOFTWARE% >> d5_out\d6_env.txt
echo Z98_GFX_FORCE_DDRAW=%Z98_GFX_FORCE_DDRAW% >> d5_out\d6_env.txt
echo Z98_GFX_FORCE_TEXT_FALLBACK=%Z98_GFX_FORCE_TEXT_FALLBACK% >> d5_out\d6_env.txt
echo Z98_GFX_NO_GLYPH_CACHE=%Z98_GFX_NO_GLYPH_CACHE% >> d5_out\d6_env.txt
echo Z98_D3D7_ALPHA_BLEND_DIAG=%Z98_D3D7_ALPHA_BLEND_DIAG% >> d5_out\d6_env.txt
bin\present_bench.exe --d3d7-align > d5_out\d6_align.txt
if errorlevel 1 goto f1
echo OK > d5_out\d6_align_rc.txt
goto d1
:f1
echo FAIL > d5_out\d6_align_rc.txt
:d1
set Z98_D3D7_ALPHA_BLEND_DIAG=1
echo Z98_D3D7_ALPHA_BLEND_DIAG=1 >> d5_out\d6_env.txt
bin\present_bench.exe --d3d7-align > d5_out\d6_align_blend.txt
if errorlevel 1 goto f2
echo OK > d5_out\d6_align_blend_rc.txt
goto d2
:f2
echo FAIL > d5_out\d6_align_blend_rc.txt
:d2
bin\present_bench.exe --d3d7-cell-check > d5_out\d6_cell_blend.txt
if errorlevel 1 goto f3
echo OK > d5_out\d6_cell_blend_rc.txt
goto d3
:f3
echo FAIL > d5_out\d6_cell_blend_rc.txt
:d3
set Z98_D3D7_ALPHA_BLEND_DIAG=0
bin\present_bench.exe --d3d7-px-wrapper-check > d5_out\d6_wrapper.txt
if errorlevel 1 goto f4
echo OK > d5_out\d6_wrapper_rc.txt
goto d4
:f4
echo FAIL > d5_out\d6_wrapper_rc.txt
:d4
set PRESENT_HARDWARE=
set Z98_GFX_D3D7_DIAG=0
set Z98_GFX_PRESENTER=auto
set Z98_GFX_SOFTWARE=0
set Z98_GFX_FORCE_DDRAW=0
set Z98_GFX_FORCE_TEXT_FALLBACK=0
set Z98_GFX_NO_GLYPH_CACHE=0
set Z98_D3D7_ALPHA_BLEND_DIAG=0
EOF

else
    # Full 20-app kit into kit/ (kit script removes/rebuilds KIT itself).
    echo "== build kit =="
    if ! KIT_SEED_LABEL="$SEED" KIT_SEED_DESC="$SEED_DESC" ZIG="$ZIG" KIT="$OUT/kit" \
        bash "$KIT_SCRIPT" >"$SCRATCH/logs/kit.log" 2>&1; then
        tail -60 "$SCRATCH/logs/kit.log" >&2
        fail "kit build failed"
    fi
    rm -rf "$OUT/kit/.build" || fail "remove kit build scratch"
    [ -f "$OUT/kit/manifest.txt" ] || fail "kit manifest missing"
    [ -f "$OUT/kit/README.txt" ] || fail "kit README missing"
    [ -f "$OUT/kit/src/README.txt" ] || fail "kit src README missing"
    grep -Fq "Compiler: $SEED_DESC fixed point" "$OUT/kit/README.txt" \
        || fail "kit README seed label mismatch (want '$SEED_DESC')"
    grep -Fq "$SEED_DESC" "$OUT/kit/src/README.txt" \
        || fail "kit src README seed label mismatch (want '$SEED_DESC')"
    KIT_ROWS="$(awk -F'|' '!/^#/ && NF >= 6 {n++} END{print n+0}' "$OUT/kit/manifest.txt")"
    [ "$KIT_ROWS" -eq 20 ] || fail "kit manifest app count=$KIT_ROWS (want 20)"
fi

# Win9x closed-world import gate on every shipped executable.
echo "== Win9x import gates =="
IMPORT_COUNT=0
if [ "$LABEL" = "final" ]; then
    EXE_LIST="$OUT/bin/z9edit_harness.exe $OUT/bin/gfx_demo.exe $OUT/bin/z98view.exe $OUT/bin/z9gb.exe $OUT/bin/present_bench.exe $OUT/bin/undersanded/under.exe"
else
    EXE_LIST="$OUT/bin/z9edit.exe $OUT/bin/z9edit_harness.exe $OUT/bin/gfx_demo.exe $OUT/bin/z98view.exe $OUT/bin/z9gb.exe $OUT/bin/present_bench.exe $OUT/bin/undersanded/under.exe"
fi
for exe in $EXE_LIST; do
    [ -f "$exe" ] || fail "missing executable for import gate: $exe"
    bash "$CHECK" "$exe" 9x >"$SCRATCH/logs/import_$(basename "$exe").log" 2>&1 \
        || { cat "$SCRATCH/logs/import_$(basename "$exe").log" >&2; fail "Win9x import gate failed: $exe"; }
    IMPORT_COUNT=$((IMPORT_COUNT + 1))
done
if [ "$LABEL" != "final" ]; then
    while IFS='|' read -r app milestone entry prebuilt rest; do
        case "$app" in ''|'#'*) continue ;; esac
        kexe="$OUT/kit/$prebuilt"
        [ -f "$kexe" ] || fail "kit prebuilt missing: $prebuilt"
        bash "$CHECK" "$kexe" 9x >"$SCRATCH/logs/import_kit_$app.log" 2>&1 \
            || { cat "$SCRATCH/logs/import_kit_$app.log" >&2; fail "kit Win9x import gate failed: $app"; }
        IMPORT_COUNT=$((IMPORT_COUNT + 1))
    done < "$OUT/kit/manifest.txt"
fi
echo "ok   - $IMPORT_COUNT executables passed check_win9x_imports.sh 9x"

# Manifest: write provenance header, then refresh helper emits CRLF
# COMMAND.COM-safe target_setup/command lines, sorted sha256 list, host comments.
{
    echo "# DDraw STOP package manifest"
    echo "label=$LABEL"
    echo "seed=$SEED"
    echo "fixed_point=$FIXED_POINT"
    echo "compiler=$ZIG (md5 $ZIG_MD5; fixed point verified; seed $SEED archive md5 $ARCHIVE_MD5; lib manifest md5 $LIB_MANIFEST_MD5 ($LIB_COUNT std files); verified against release/seed/CHANGELOG.md)"
    echo "source_head=$HEAD_SHA"
} > "$OUT/manifest.txt" || fail "write manifest header failed"
bash "$REFRESH_MANIFEST" "$OUT" || fail "manifest refresh failed"

# Verify manifest checksums and file coverage immediately. Strip CR for host
# sha256sum/grep/awk parsing; the manifest itself remains CRLF for Win9x.
MAN_LF="$SCRATCH/manifest_lf.txt"
tr -d '\r' < "$OUT/manifest.txt" > "$MAN_LF" || fail "manifest CRLF normalization failed"
HASH_CHECK="$SCRATCH/hash_check.txt"
grep -E '^[0-9a-f]{64}  ' "$MAN_LF" > "$HASH_CHECK" || true
[ -s "$HASH_CHECK" ] || fail "manifest has no sha256 lines"
( cd "$OUT" && sha256sum -c "$HASH_CHECK" ) >"$SCRATCH/logs/sha_check.log" 2>&1 \
    || { tail -20 "$SCRATCH/logs/sha_check.log" >&2; fail "manifest sha256 verification failed"; }
FILE_CHECK="$SCRATCH/file_check.txt"
( cd "$OUT" && find . -type f ! -path './manifest.txt' -printf '%P\n' | LC_ALL=C sort ) > "$FILE_CHECK"
grep -E '^[0-9a-f]{64}  ' "$MAN_LF" | awk '{print $2}' | LC_ALL=C sort > "$SCRATCH/manifest_paths.txt"
cmp -s "$FILE_CHECK" "$SCRATCH/manifest_paths.txt" \
    || fail "manifest file list mismatch"

if [ "$LABEL" = "final" ]; then
    [ -f "$OUT/README.txt" ] || fail "final README missing"
    [ -f "$OUT/validate_d5.bat" ] || fail "final validation wrapper missing"
    [ -f "$OUT/validate_d5_inner.bat" ] || fail "final validation inner missing"
    [ -f "$OUT/validate_d5_nonunder.bat" ] || fail "final non-under validation script missing"
    [ -f "$OUT/validate_d5_under.bat" ] || fail "final under validation script missing"
    [ -f "$OUT/validate_d6_partial.bat" ] || fail "final D6 partial validation script missing"
    grep -Fq 'command.com /E:4096 /C validate_d5_inner.bat' "$OUT/validate_d5.bat" \
        || fail "final validation wrapper missing large-environment re-launch"
    grep -Fq 'if errorlevel 1 goto f1' "$OUT/validate_d5_inner.bat" \
        || fail "final validation inner missing goto/label status capture"
    if grep -Eq 'under\.exe|undersanded|Z98_UNDER_DIAG|under_diag|under_boot' "$OUT/validate_d5_nonunder.bat"; then
        fail "final non-under validation script must not reference undersanded/under diagnostics"
    fi
    grep -Fq 'set Z98_UNDER_DIAG=1' "$OUT/validate_d5_under.bat" \
        || fail "final under validation script missing Z98_UNDER_DIAG=1"
    grep -Fq 'pause' "$OUT/validate_d5_under.bat" \
        || fail "final under validation script missing manual pause"
    grep -Fq 'Dr Watson is optional if present' "$OUT/validate_d5_under.bat" \
        || fail "final under validation script missing Dr Watson optional wording"
    grep -Fq 'if exist under_boot.txt del under_boot.txt' "$OUT/validate_d5_under.bat" \
        || fail "final under validation script missing old under_boot delete"
    grep -Fq 'if exist under_crash.txt del under_crash.txt' "$OUT/validate_d5_under.bat" \
        || fail "final under validation script missing old under_crash delete"
    grep -Fq 'if exist under_boot.txt copy under_boot.txt d5_out\under_boot.txt' "$OUT/validate_d5_under.bat" \
        || fail "final under validation script missing under_boot copy"
    grep -Fq 'if exist under_crash.txt copy under_crash.txt d5_out\under_crash.txt' "$OUT/validate_d5_under.bat" \
        || fail "final under validation script missing under_crash copy"
    grep -Fq 'bin\undersanded\under.exe --present-bench --windowed --mode shared --scenario all --frames 30 --verify > d5_out\undersanded_cell.txt' "$OUT/validate_d5_under.bat" \
        || fail "final under validation script missing under command"
    grep -Fq 'Dr Watson is optional if present' "$OUT/validate_d5_inner.bat" \
        || fail "final validation inner missing Dr Watson optional wording"
    grep -Fq 'if exist under_crash.txt del under_crash.txt' "$OUT/validate_d5_inner.bat" \
        || fail "final validation inner missing old under_crash delete"
    grep -Fq 'if exist under_crash.txt copy under_crash.txt d5_out\under_crash.txt' "$OUT/validate_d5_inner.bat" \
        || fail "final validation inner missing under_crash copy"
    grep -Fq 'if errorlevel 1 goto f1' "$OUT/validate_d6_partial.bat" \
        || fail "final D6 partial validation script missing align goto/label status capture"
    grep -Fq 'if errorlevel 1 goto f4' "$OUT/validate_d6_partial.bat" \
        || fail "final D6 partial validation script missing wrapper goto/label status capture"
    grep -Fq 'set Z98_D3D7_ALPHA_BLEND_DIAG=1' "$OUT/validate_d6_partial.bat" \
        || fail "final D6 partial validation script missing alpha blend probe enable"
    grep -Fq 'bin\present_bench.exe --d3d7-align > d5_out\d6_align_blend.txt' "$OUT/validate_d6_partial.bat" \
        || fail "final D6 partial validation script missing blend align run"
    grep -Fq 'bin\present_bench.exe --d3d7-cell-check > d5_out\d6_cell_blend.txt' "$OUT/validate_d6_partial.bat" \
        || fail "final D6 partial validation script missing blend cell run"
    grep -Fq 'bin\present_bench.exe --d3d7-px-wrapper-check > d5_out\d6_wrapper.txt' "$OUT/validate_d6_partial.bat" \
        || fail "final D6 partial validation script missing wrapper run"
    if grep -Eq 'under\.exe|undersanded|Z98_UNDER_DIAG|under_diag|under_boot' "$OUT/validate_d6_partial.bat"; then
        fail "final D6 partial validation script must not reference undersanded/under diagnostics"
    fi
    [ ! -e "$OUT/kit" ] || fail "final package must not embed a source kit"
    [ ! -e "$OUT/bin/z9edit.exe" ] || fail "final package should contain benchmark runtime only (z9edit.exe present)"
else
    KIT_PRE="$(find "$OUT/kit/prebuilt" -maxdepth 2 -name '*.exe' -type f | wc -l | tr -d ' ')"
    [ "$KIT_PRE" -eq 20 ] || fail "kit prebuilt exe count=$KIT_PRE (want 20)"
fi

echo "ok   - manifest sha256/file coverage verified ($(wc -l < "$HASH_CHECK" | tr -d ' ') files)"
echo "ok   - package label=$LABEL seed=$SEED fixed_point=$FIXED_POINT"
echo "PREPARE_DDRAW_STOP_PACKAGE PASS: $OUT"
rm -rf "$SCRATCH"
exit 0
