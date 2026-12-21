# present_bench — schema v2 presentation metrics harness (Task E2)

Legacy (seed v183) baseline harness for the DDraw shared-presentation plan.
It emits one schema-v2 `PRESENT_METRIC` TSV line per scenario using the legacy
`std_gfx` cell APIs and `std_gfx_px` pixel APIs. Shared mode is intentionally
not implemented until Task C6.

## Files

- `examples/z98/common/present_metrics.zig` — pure schema-v2 `Sample`,
  `formatLine`/`parseLine`, exact scenario names/order/expansion, timing
  conversion, FNV-1a hashing, and deterministic scenario models shared with the
  host tests.
- `examples/z98/present_bench/main.zig` — legacy benchmark executable (Windows
  no-CRT cross target; runs on Win9x or host Wine).
- `examples/z98/present_bench/tests/present_bench_test.zig` — native host pure
  tests (format/parse roundtrip, malformed rejection, scenario order, pinned
  model hashes/counts, idle zero presents).
- `scripts/stdlib/run_present_metrics.sh` — one-command native test + Win9x
  cross build/import gate + host Wine run.
- `docs/development/ddraw-migration-baseline.md` — recorded host baseline and
  operator run commands (no Win98 hardware values claimed until the operator
  runs the saved baseline executable).

## Usage

```text
present_bench [--mode legacy|shared] [--scenario <name|all>] [--frames N]
              [--headless|--windowed] [--verify] [--presenter <kind>]
```

Defaults: `--mode legacy`, `--scenario all`, `--frames 30`, `--headless`,
no `--verify`, `--presenter auto`.

- `--mode shared` prints `present_bench: shared mode not implemented until C6`
  and exits 2 (pre-C6 behavior).
- `--scenario` accepts the concrete names below or `all`; `all` expands in the
  canonical order and concrete lines never use the `all` name.
- `--frames N` must be a positive decimal integer.
- `--headless` and `--windowed` are mutually exclusive.
- `--verify` compares the production memory dump against the deterministic
  model hash and enforces scenario invariants; mismatches are hard failures.
- `--presenter auto|gdi|glyph|memory|d3d7` is accepted and validated for CLI
  parity with C6. Legacy mode does not override backend selection; it reports
  the actual legacy path documented below. Shared mode will honor the selector
  in C6.
- `PRESENT_HARDWARE` env sets the schema `hardware=` id (default
  `unspecified`). Operator target runs use e.g.
  `PRESENT_HARDWARE=win98-p4-dd7`.

Scenario order (exact):

```text
cell_typing
cell_mouse_move
cell_scroll
cell_full
cell_theme
cell_idle
pixel_pan
pixel_scale
```

Exact schema-v2 line (fields in this order, tab separated):

```text
PRESENT_METRIC	version=2	mode=<legacy|shared>	scenario=<name>	app=<id>	hardware=<id>	presenter=<memory|glyph|gdi|d3d7>	fallback=<0|1>	cells=<u32>	runs=<u32>	presents=<u32>	skips=<u32>	glyph_blits=<u32>	glyph_hits=<u32>	glyph_misses=<u32>	fills=<u32>	scroll_us=<u64>	paint_us=<u64>	present_us=<u64>	total_us=<u64>	mem_bytes=<u64>
```

`app=present_bench` for this harness.

## Script

```sh
ZIG=/path/to/seed-built/zig1_5_clean OUT=/tmp/present_metrics \
  bash scripts/stdlib/run_present_metrics.sh legacy --headless
ZIG=/path/to/seed-built/zig1_5_clean OUT=/tmp/present_metrics \
  bash scripts/stdlib/run_present_metrics.sh legacy --windowed
```

The script builds and runs the native pure tests, cross-builds
`present_bench.exe` through `scripts/win32_cross/cross_nocrt.sh` (Win9x no-CRT
`-osw`, `-luser32 -lgdi32`, default `EXTRA_CFLAGS=-O2`), runs
`check_win9x_imports.sh 9x`, then runs all eight scenarios with `--verify`
under Wine (Xvfb for `--windowed`) and writes lines to `<OUT>/metrics.txt`.
Env: `ZIG`, `OUT` required; `FRAMES` (default 30); `PRESENT_HARDWARE`;
`WINEPREFIX` (default isolated cache prefix); `EXTRA_CFLAGS`.

## Scenario definitions (locked for E2/E3/C6)

All cell scenarios use a 64x20 grid. The base document has a header row
(`z98 present_bench legacy`), deterministic document rows 2..11, and a status
row 19. Prime frame paints the base once, consumes the windowed first-present
flag, and resets work counters before measurement.

- `cell_typing` — one deterministic single-cell edit per frame on row 5 inside
  the 48-cell edit field; changed cells/runs are 1 per frame and always <=20.
- `cell_mouse_move` — deterministic non-drag cursor path over cells
  (`present_metrics.mouseMoveCell`). Headless models the same cell path;
  windowed posts each scripted move through `gfxTestMouse`, polls/dispatches it
  through `gfxPollEvent`, and verifies the expected `mouse_move` cell/pixel
  coordinates. No draw; zero changed cells/runs/presents (clean skip frames).
  Mouse event post/poll/dispatch cost is included in `paint_us`.
- `cell_scroll` — one upward wheel notch (`dy=-3`, 60x10 region at 2,2) per
  frame with three deterministic exposed lines; verifies the result is
  equivalent to the model full grid (legacy DDraw scroll returns false and the
  harness repaints the full model grid, matching std_ui's fallback rule).
- `cell_full` — full 64x20 clear + header + 10 document rows + status repaint
  each frame with a changing `status: full f=<frame>` line.
- `cell_theme` — full repaint each frame while cycling `white`, `solarized`,
  `dark` (frame `% 3`); the grid/dump is theme-independent.
- `cell_idle` — idle begin/end frames with no draw; zero presents/changed cells.
- `pixel_pan` — 240x120 legacy 565 viewport over a deterministic 320x240
  indexed source sprite via `gfxPxBlitPart` with scripted pan offsets; each
  frame locks, blits the viewport, unlocks, and presents 1:1.
- `pixel_scale` — nearest-neighbor scale 1..4 (cycling by frame) of a
  deterministic source region into the locked 240x120 legacy 565 surface, then
  1:1 present. Legacy has no scaled-present API before C5/C6; the harness
  performs the deterministic CPU expansion and uses the production legacy
  lock/unlock/present path. Shared mode replaces this with
  `gfxPxPresentScaled` in C6.

## Honest legacy reporting

No fields are fabricated; legacy fallbacks lacking public stats hooks are
documented here:

- **Headless (memory)** — `presenter=memory`, `fallback=0`. `presents` counts
  scripted present submissions to the memory backend (memory `gfxEndFrame` is a
  no-op; idle/mouse emit 0); `skips` counts idle/mouse clean-skip frames
  (mouse_move still advances the modeled cursor path per frame);
  `runs`/`cells` are the scripted text runs/changed cells; `fills` uses the
  legacy FillRect call weights (clear=1, bg-only fill=1, bordered fg!=bg
  fill=5); glyph fields are 0 because the memory path has no glyph rasterizer
  or cache. `--verify` compares `gfxDumpGrid`/`gfxPxDump` hashes with the pure
  model.
- **Windowed cell** — real `gfxOpen` window and present path. `presents`,
  `skips`, `runs`, `fills`, `glyph_blits`, and `glyph_misses` come from the
  existing `gfxTestWork` hooks after the prime/reset (`glyph_misses` uses its
  pinned mirror proxy `text_uploads`); `glyph_hits=0` (no legacy glyph cache);
  `cells` is the scripted changed-cell count. `presenter=glyph` with
  `fallback=0` when the DDraw primary/glyph-atlas path is active;
  `presenter=gdi` with `fallback=1` when `gfxNativeState(g).primary` is null
  (GDI backend/forced `Z98_GFX_SOFTWARE=1`). `--verify` compares the windowed
  `gfxDumpGrid` against the pure model dump.
- **Windowed pixel** — real `gfxPxOpen` standalone window (`--verify` content
  hash is not comparable because legacy has no windowed pixel readback; the
  run still enforces present-count invariants). `presents` counts scripted
  `gfxPxPresent` calls; `presenter=gdi` is the documented legacy default for
  the 1:1 Blt/GDI pixel path, and   `fallback` is read from the pixel state's
  `fallback` flag after the run (1 when the legacy GDI fallback is active).
  Cell fields and glyph/fill counts are 0; pixel work is measured in `paint_us`
  and `present_us`.

## Metrics and memory definitions

- `scroll_us`: summed time in `gfxScroll` calls (0 otherwise).
- `paint_us`: begin-frame + draw/fill/scroll-exposed/full repaint time; for
  pixels, lock + blit/scale + unlock time.
- `present_us`: `gfxEndFrame` or `gfxPxPresent` time.
- `total_us`: whole measured scenario loop (includes scripted model updates).
- `mem_bytes`: high-water live bytes requested from the local
  `std_gpa.Gpa` (`gpaConfigTarget32`, `gpaStats` small+medium+large) for the
  harness model workspace: 3840 B for cell model cells; 77312 B for the pixel
  image index + LUT. It intentionally excludes legacy `std_gfx`/`std_gfx_px`
  static BSS surfaces/atlases; report BSS/RSS separately at STOP.

Headless timings/counts are determinism evidence only, never Win98 STOP
performance or memory claims. Windowed target commands must run on the
operator Win98/P4/DD7 machine with `PRESENT_HARDWARE` set and a real display;
see `docs/development/ddraw-migration-baseline.md`.
