# DDraw D3D7 validation (pending D5 operator validation log)

Status: **PENDING — D5 operator Win98/Pentium 4/DirectDraw7 hardware validation
has not been run yet**. No target hardware result or PASS is claimed. Per
operator ruling 2026-12-22 (Option B), all D3D7 operator hardware validation is
deferred to the single mandatory final D5 validation matrix; D1-D4 commit on
host/headless/forced-fallback checks. Missing or failing D5 evidence remains
STOP-present; never record a fabricated PASS.

Target: Windows 98, Pentium 4, DirectDraw7 (`hardware=win98-p4-dd7`).

## Mandatory D5 operator validation matrix (deferred from D2)

The STOP review (`docs/development/ddraw-stop-review.md`) requires at D5 in the
single final Win98/Pentium 4/DirectDraw7 hardware round:

1. **Single-glyph alignment** — `present_bench --d3d7-align` must pass on the
   operator Win98/Pentium 4/DirectDraw7 machine with pixel-exact 8x16 cell
   output (`present_bench d3d7-align: ok glyph=A 8x16 pixel-exact`, exit 0).
2. **Cell pixel-equivalence** — the batched D3D7 cell presenter must be
   pixel-exact to CPU on the same target: `present_bench --d3d7-cell-check`
   must print `present_bench d3d7-cell-check: ok cells=8x4 pixel-exact`
   (exit 0).
3. **D3D7 cell presenter availability** — windowed D3D7 cell runs on the
   target must report `presenter=d3d7` with `fallback=0` (no unexpected
   fallback); forced/absent-device fallback remains covered by host tests.
4. **Pixel scaling/filter exactness** — `present_bench --d3d7-pixel-check`
   must pass on target for both 565/RGB32 texture update/1:1/damage-rect
   readback (RGB32 uses non-565-representable values and exact 32-bit BGRX
   target readback; 565/cell keep the 16bpp target; target format switch is
   exercised) and nearest (`filter=0`) scales 1..4, rejecting unapproved
   filter 1/2; `present_bench --d3d7-px-wrapper-check` must pass on target for
   wrapper `gfxPxPresent`/`gfxPxPresentRects`/`gfxPxPresentScaled` exact RGB32
   readback, presenter/caps/stats, restore/full-repaint, forced present/update
   failure fallback, and shared attached cell+pixel reuse/resize invalidation;
   unscaled and nearest-scaled output at scales 1..4 must match CPU/GDI
   nearest output pixel-exactly; z9gb framebuffer/readback and
   z98view/undersanded goldens/BMP geometry/esc behavior remain unchanged;
   approved filter is nearest only.
5. **Fallback/restore/scroll** — D3D7 -> glyph/CPU -> GDI -> memory chain,
   transparent fallback on open/device/surface/texture/present failure/loss,
   full repaint on restore/theme/resize/fallback, GPU scroll or full-redraw
   equivalence including overlays/gutter/selection, and preserved existing
   CPU/GDI/memory paths.
6. **Performance/memory vs STOP targets** — D3D7 availability
   `presenter=d3d7 fallback=0`; z9gb `pixel_scale` scales 1/2/3/4 `total_us`
   <= `3,175,866 / 3,257,114 / 3,278,025 / 3,315,534`; z98view `pixel_pan` /
   `pixel_scale` <= `877,245 / 877,692`; D3D7 cell windowed scenarios
   `total_us` <= `min(baseline, shared)` where shared is lower and no
   idle/mouse/theme regression; D3D7 atlas <= 64 KiB CPU; allocations bounded,
   restored and freed on close; target RSS must not exceed baseline legacy by
   more than 1 MiB for z9gb/z98view; record target RSS/BSS/`mem_bytes`.

Missing or failing D5 operator output is STOP-present; do not record a PASS or
claim hardware validation from host/Wine checks.

## Target executable to build for the operator

From the worktree root (fresh seed-built compiler, no-CRT Win9x cross build):

```sh
bash scripts/seed/build_from_seed.sh release/seed/zig1-seed.tgz /tmp/ddraw_seed_D4
ROOT=$PWD DUMP_TARGET="-osw" EXTRA_CFLAGS="-O2" EXTRA_LIBS="-luser32 -lgdi32" \
  bash scripts/win32_cross/cross_nocrt.sh /tmp/ddraw_seed_D4/zig1_5_clean \
  examples/z98/present_bench/main.zig /tmp/d4_target_work \
  /tmp/d4_target_out/present_bench.exe
bash scripts/win32_cross/check_win9x_imports.sh \
  /tmp/d4_target_out/present_bench.exe 9x
```

The resulting `present_bench.exe` is a PE32 i386 Win9x executable importing
only `GDI32.DLL`, `KERNEL32.DLL`, and `USER32.DLL` (ddraw.dll is loaded
dynamically); it is the current D2/D3/D4 reference harness artifact for the
D5 validation matrix (the final D5 package adds the remaining validation-matrix
commands).

## Current D2/D3/D4 reference harness commands for the D5 matrix

Run from a `COMMAND.COM`-safe directory containing `present_bench.exe` (simple
stdout redirects only; no cmd.exe-only status expansion or merged stderr
redirect; `set` value has no trailing space):

```bat
present_bench.exe --d3d7-align > d2_align.txt
if errorlevel 1 echo FAIL > d2_align_rc.txt
if not errorlevel 1 echo OK > d2_align_rc.txt

present_bench.exe --d3d7-cell-check > d2_cell.txt
if errorlevel 1 echo FAIL > d2_cell_rc.txt
if not errorlevel 1 echo OK > d2_cell_rc.txt

present_bench.exe --d3d7-pixel-check > d3_pixel.txt
if errorlevel 1 echo FAIL > d3_pixel_rc.txt
if not errorlevel 1 echo OK > d3_pixel_rc.txt

present_bench.exe --d3d7-px-wrapper-check > d3_wrapper.txt
if errorlevel 1 echo FAIL > d3_wrapper_rc.txt
if not errorlevel 1 echo OK > d3_wrapper_rc.txt

present_bench.exe --d3d7-scroll-check > d4_scroll.txt
if errorlevel 1 echo FAIL > d4_scroll_rc.txt
if not errorlevel 1 echo OK > d4_scroll_rc.txt

set PRESENT_HARDWARE=win98-p4-dd7
present_bench.exe --mode shared --scenario all --windowed --frames 30 --verify > d2_metrics.txt
if errorlevel 1 echo FAIL > d2_metrics_rc.txt
if not errorlevel 1 echo OK > d2_metrics_rc.txt

present_bench.exe --mode shared --scenario all --windowed --frames 30 --verify --presenter d3d7 > d2_metrics_d3d7.txt
if errorlevel 1 echo FAIL > d2_metrics_d3d7_rc.txt
if not errorlevel 1 echo OK > d2_metrics_d3d7_rc.txt
```

Expected target output:

- `d2_align.txt`: `present_bench d3d7-align: ok glyph=A 8x16 pixel-exact`;
  `d2_align_rc.txt` contains `OK`.
- `d2_cell.txt`: `present_bench d3d7-cell-check: ok cells=8x4 pixel-exact`;
  `d2_cell_rc.txt` contains `OK`.
- `d3_pixel.txt`:
  `present_bench d3d7-pixel-check: ok formats=565,rgb32 scales=1..4 pixel-exact`;
  `d3_pixel_rc.txt` contains `OK`.
- `d3_wrapper.txt`:
  `present_bench d3d7-px-wrapper-check: ok presenter=d3d7 exact-rgb32 shared-reuse fallback-full-repaint`;
  `d3_wrapper_rc.txt` contains `OK`.
- `d4_scroll.txt`:
  `present_bench d3d7-scroll-check: ok scroll=cell-overlays-gutter-selection pixel-exact fallback=full-repaint`;
  `d4_scroll_rc.txt` contains `OK`.
- `d2_metrics.txt` / `d2_metrics_d3d7.txt`: eight schema-v2
  `PRESENT_METRIC` lines in canonical scenario order; `d2_metrics_rc.txt` and
  `d2_metrics_d3d7_rc.txt` contain `OK`; cell scenarios with
  `presenter=d3d7` and `fallback=0`.

## Evidence to record at D5 (operator output only)

- [ ] D5 single-glyph alignment: `d2_align.txt` output and `d2_align_rc.txt`
      recorded below.
- [ ] D5 batched cell pixel-equivalence: `d2_cell.txt` output and
      `d2_cell_rc.txt` recorded below.
- [ ] D5 D3D7 cell presenter metrics: `d2_metrics.txt` /
      `d2_metrics_d3d7.txt` lines showing `presenter=d3d7 fallback=0` for cell
      scenarios plus `d2_metrics_rc.txt` / `d2_metrics_d3d7_rc.txt`.
- [ ] D5 D3D7 pixel texture/scaling check: `d3_pixel.txt` output and
      `d3_pixel_rc.txt` recorded below.
- [ ] D5 D3D7 pixel wrapper integration check: `d3_wrapper.txt` output and
      `d3_wrapper_rc.txt` recorded below (format-matched 32bpp RGB32 target,
      exact RGB32 readback, wrapper present/rects/scaled, presenter/caps/stats,
      restore/full-repaint, forced present/update fallback, shared attached
      cell+pixel reuse/resize invalidation).
- [ ] D5 D3D7 GPU scroll/fallback check: `d4_scroll.txt` output and
      `d4_scroll_rc.txt` recorded below (pixel-exact shifted cells, clipped
      subrect, overlays/gutter/selection equal full repaint, invalid-scroll
      no-stale repaint, wrapper scroll counters/restore full repaint, forced
      leaf-loss fallback full repaint; POT 565 copy texture updated via
      offscreen-plain staging Blt + Lock/Upload with POT UVs/budget).
- [ ] D5 pixel scaling/filter exactness evidence (nearest scale 1..4 vs
      CPU/GDI nearest; z9gb/z98view/undersanded goldens/readback unchanged;
      D3D7 pixel presenter target metrics `presenter=d3d7 fallback=0`).
- [ ] D5 fallback/restore/scroll evidence (D3D7 -> glyph/CPU -> GDI -> memory,
      forced/absent-device fallback, full repaint, GPU scroll/fallback parity).
- [ ] D5 performance/memory vs STOP targets evidence (STOP target thresholds,
      RSS/BSS/`mem_bytes`, atlas <= 64 KiB CPU, bounded/restored/freed
      allocations).
- [ ] D5 package/source record: hardware id `win98-p4-dd7`, final executable
      sha256, source HEAD/worktree state, and any visual/screenshot
      observation requested by the operator.

### Operator output log (to be filled at D5; pending)

```text
(pending — no target output recorded)
```

## Current recorded status

- D2/D3/D4 implementation is committed on host/headless/forced-fallback checks
  only (operator ruling 2026-12-22, Option B); D5 hardware validation is
  pending. D3 adds `--d3d7-pixel-check` (565/RGB32 texture update,
  1:1/damage exact readback with non-565 RGB32 values on a format-matched
  32bpp BGRX target, nearest scales 1..4, filter rejection) and
  `--d3d7-px-wrapper-check` (wrapper present/rects/scaled, presenter/caps/stats,
  restore/full-repaint, forced present/update failure fallback, shared attached
  cell+pixel reuse/resize invalidation). D4 adds `--d3d7-scroll-check`
  (GPU second-copy-target scroll equivalence including overlays/gutter/
  selection, clipped subrect, invalid-scroll no-stale repaint, wrapper scroll
  counters, restore full repaint, forced leaf-loss fallback full repaint) and
  the `hardware_scroll` cell cap; no target hardware evidence is claimed yet.
- Host Linux/Wine-only checks cannot create a D3D7 device in this container;
  they are compile/import/forced-fallback evidence only, not Win98/P4/DD7
  validation. No PASS is claimed here.
