# present_bench — schema v2 presentation metrics harness (E2 legacy + C6 shared)

Benchmark harness for the DDraw shared-presentation plan. It emits one
schema-v2 `PRESENT_METRIC` TSV line per scenario with the same keys, scenario
names, and order in both modes:

- `--mode legacy` — baseline (seed v183 era) legacy `std_gfx` cell APIs and
  `std_gfx_px` pixel APIs, preserved unchanged for baseline/post comparison.
- `--mode shared` — shared `std_cell` retained surface/`std_present` contract
  through `gfxCellSink`/`gfxPresentCells`/`gfxScrollCells`/`gfxPresenterInfo`/
  `gfxPresenterStats` and the shared RGB32 pixel presenter with
  `gfxPxPresenterInfo`/`gfxPxPresenterStats`/`gfxPxDamage`/`gfxPxPresentScaled`.

## Files

- `examples/z98/common/present_metrics.zig` — pure schema-v2 `Sample`,
  `formatLine`/`parseLine`, exact scenario names/order/expansion, timing
  conversion, FNV-1a hashing, and deterministic scenario models shared with the
  host tests.
- `examples/z98/present_bench/main.zig` — legacy+shared benchmark executable
  `--d3d7-align` single-glyph and `--d3d7-cell-check` batched-cell D3D7
  pixel diagnostics (Windows no-CRT cross target; runs on Win9x or host Wine).
- `examples/z98/present_bench/tests/present_bench_test.zig` — native host pure
  tests (format/parse roundtrip including shared lines/glyph/memory fields,
  malformed rejection, scenario order, pinned model hashes/counts, idle zero
  presents).
- `scripts/stdlib/run_present_metrics.sh` — one-command native test + Win9x
  cross build/import gate + host Wine run for legacy or shared mode.
- `docs/development/ddraw-migration-baseline.md` — recorded host baseline,
  preliminary post-substrate shared host metrics, and operator run commands
  (no Win98 hardware values claimed until the operator runs on target).

## Usage

```text
present_bench [--mode legacy|shared] [--scenario <name|all>] [--frames N]
              [--headless|--windowed] [--verify] [--presenter <kind>]
              [--d3d7-align] [--d3d7-cell-check] [--d3d7-pixel-check]
              [--d3d7-px-wrapper-check] [--d3d7-scroll-check]
```

Defaults: `--mode legacy`, `--scenario all`, `--frames 30`, `--headless`,
no `--verify`, `--presenter auto`.

- `--mode shared` runs the shared cell/pixel scenarios and reports the actual
  presenter selected by `std_gfx`/`std_gfx_px`; there is no shared-mode stub.
- `--scenario` accepts the concrete names below or `all`; `all` expands in the
  canonical order and concrete lines never use the `all` name.
- `--frames N` must be a positive decimal integer.
- `--headless` and `--windowed` are mutually exclusive. Headless always uses
  the memory backends; windowed opens the real window/present path.
- `--verify` compares the production memory dump against the deterministic
  model hash and enforces scenario invariants; mismatches are hard failures.
  Shared cell mode verifies both `std_cell.surfaceDumpCells` and the committed
  `gfxDumpGrid` mirror against the legacy model dump/hash. Shared headless
  pixel mode verifies RGB32 content converted back to 565 against the same
  legacy model hash (`pixel_scale` verifies the shared source surface through
  the nearest scale mapping clipped to the 240x120 viewport).
- `--presenter auto|gdi|glyph|memory|d3d7` is accepted and validated in both
  modes. Legacy mode does not override backend selection; it reports the actual
  legacy path documented below. Shared windowed cell mode honors a non-`auto`
  value by setting `Z98_GFX_PRESENTER` before `gfxOpen`, then reports the
  actual `gfxPresenterInfo` kind/name and `gfxPresenterFallback(g)` (D2/D4 cell
  chain `d3d7 -> glyph -> gdi -> memory`; D3D7 cell caps `hardware_scroll=true`
  with bounded second-copy target, absent/failed D3D7 falls back with
  `fallback=1`, headless stays `memory`). Shared pixel mode honors the same
  env selector before `gfxPxOpenRgb32` and reports `gfxPxPresenterInfo`/state
  fallback (`memory` headless; `d3d7` with `hardware_scale=true` and
  `hardware_scroll=false` on capable windowed target, else `gdi` fallback with
  `fallback=1` for auto/forced D3D7 absence; explicit `gdi|glyph|memory` keeps
  the pre-D3D7 path).
- `PRESENT_HARDWARE` env sets the schema `hardware=` id (default
  `unspecified`). Operator target runs use e.g.
  `PRESENT_HARDWARE=win98-p4-dd7`.
- `--d3d7-align` runs the Task D1 single-glyph D3D7 alignment diagnostic
  instead of emitting metrics. It opens the cell window, opens
  `std_gfx_d3d7_pal` with the borrowed DirectDraw7/primary, renders one `'A'`
  glyph through a pre-transformed textured quad with the D3D7 atlas/state, DD7
  Blt presents it, reads back the actual `cw×ch` 565 render-target cell
  (target 8×15, host 8×16), and compares it pixel-exactly against CPU pixels
  derived from the same GDI 1bpp mask active subrect. The `'A'` mask rect
  must contain both opaque and transparent pixels; an empty/all-opaque
  degenerate mask fails explicitly rather than passing vacuously. It prints
  `metrics cw=<n> ch=<n> buffer=<bw>x<bh> cell_range=1..8x1..16
  atlas_metrics_ok=<0|1>` before gating. Output
  is `present_bench d3d7-align: ok glyph=A <cw>x<ch> pixel-exact` (exit 0) or
  `unavailable (...)`/`FAIL ...` (exit 1). On mismatch the `FAIL` line keeps
  `mismatches=`/`first=` and appends deterministic fields `mask_on=<n>
  mask_off=<n> got_fg565=<n> got_bg565=<n> got_other=<n>
  first_expected=0x<565> first_got=0x<565> fg565=0x<565> bg565=0x<565>`,
  followed by bounded `present_bench d3d7-align: diag row=<n> mask=<bits>
  got=<565 hex...>` rows. It requires a real DirectDraw7 window; it does not
  emit `PRESENT_METRIC` lines and is not a STOP metric.
  Host Wine/xvfb or target Win98/P4/DD7 execution is evidence only; D1 does
  not claim operator hardware validation (the mandatory D5 validation matrix
  records the required target alignment pass). The harness forces
  `Z98_GFX_PRESENTER=glyph` before
  `gfxOpen` so auto D3D7 selection cannot take the single static leaf handle.
  With `Z98_GFX_D3D7_DIAG=1` (or `Z98_D3D7_ALPHA_BLEND_DIAG=1`), the
  align/glyph setup path also performs diagnostic-only readbacks:
  `ALPHATESTENABLE`, `ALPHAREF`, `ALPHAFUNC`, `ALPHABLENDENABLE`, `SRCBLEND`,
  `DESTBLEND` via `GetRenderState`; stage-0 `COLOROP`, `COLORARG1`,
  `COLORARG2`, `ALPHAOP`, `ALPHAARG1`, `ALPHAARG2` via
  `GetTextureStageState`; and atlas pixel format/pitch/caps via
  `GetSurfaceDesc`. It prints deterministic `d3d7State ...`/`d3d7Atlas ...`
  lines (or `d3d7State Get... hr=...` on readback failure) without changing
  rendering or gating. Setting `Z98_D3D7_ALPHA_BLEND_DIAG=1` switches the
  align/glyph setup to a diagnostic-only alpha blend probe
  (`ALPHATESTENABLE=0`, `ALPHABLENDENABLE=1`, `SRCBLEND=D3DBLEND_SRCALPHA`,
  `DESTBLEND=D3DBLEND_INVSRCALPHA`) instead of alpha test; unset leaves the
  normal alpha-test path unchanged.
  The same two env vars also gate diagnostic-only texture format/binding
  probes during D3D7 open and atlas bind; with both unset, normal output,
  format, render state, and fallback are unchanged. Enumeration logs
  `d3d7Enum idx=<n> pfFlags=0x... pfBitCount=0x... pfRMask=0x... pfGMask=0x...
  pfBMask=0x... pfAMask=0x...` per supported format (capped at 64 entries,
  callback returns `D3DENUMRET_OK`/`D3DENUMRET_CANCEL`; null callback args log
  `d3d7Enum callback failure=null`) followed by `d3d7Enum count=<n> hr=0x...`
  (non-S_OK also logs `d3d7Enum EnumTextureFormats hr=...`). Open-time surface
  readbacks log `d3d7Desc kind=<primary|target|atlas> hr=0x... caps=0x...
  pfFlags=0x... pfBitCount=0x... pfRMask=0x... pfGMask=0x... pfBMask=0x...
  pfAMask=0x... width=0x... height=0x... pitch=0x... alphaBits=0x...`
  (existing `d3d7Atlas ...` lines remain unchanged). A temporary 1024x32
  format/caps matrix probes `a4r4g4b4`, `a8r8g8b8`, `a1r5g5b5` with
  `default`/`video`/`system` caps, logging `d3d7Fmt fmt=<fmt> caps=<caps>
  hr=0x...` plus, when created, the descriptor suffix `caps=0x... pfFlags=0x...
  pfBitCount=0x... pfRMask=0x... pfGMask=0x... pfBMask=0x... pfAMask=0x...
  width=0x... height=0x... pitch=0x... alphaBits=0x...` (GetSurfaceDesc
  failures log `d3d7Fmt fmt=... caps=... GetSurfaceDesc hr=...`; temporary
  surfaces are always released and `s.atlas` is never touched).
  Runtime atlas selection is A8R8G8B8 preferred (128 KiB) with verified
  A4R4G4B4/A1R5G5B5 fallbacks (64 KiB each); per open, each candidate tries
  `default`/`video`/`system` caps, creates a fresh 1024x32 surface, validates
  the returned descriptor, uploads the baked 1bpp mask with the format-specific
  fixup, then runs an actual alpha-render self-test (forced normal alpha test
  independent of `Z98_D3D7_ALPHA_BLEND_DIAG`, bind, clear black, draw glyph
  `'A'` at 0,0 using actual `cw/ch` and white fg, read back the 565 target
  against the baked mask). The first passing candidate is selected; restore
  re-probes/reselects from the retained 4 KiB mask, and if none pass the
  existing `d3d7 -> glyph/CPU -> GDI -> memory` fallback applies with no fake
  D3D7 presenter. With diagnostics enabled, selection logs deterministic
  `d3d7AtlasSelect fmt=<a8r8g8b8|a4r4g4b4|a1r5g5b5>
  caps=<default|video|system> result=ok` or `result=fail
  reason=<create|desc|upload|bind|selftest>` lines (normal output unchanged
  when unset). After atlas `SetTexture(0, s.atlas)` succeeds in align/cell
  paths, the binding probe logs `d3d7Bind stage=0 hr=0x... ptr=0x...
  match=<0|1>`; a non-null returned texture is released after logging and
  probe errors never fail rendering.
- `--d3d7-cell-check` runs the Task D2 batched cell pixel-equivalence
  diagnostic instead of metrics. It opens the cell window (also forcing
  `Z98_GFX_PRESENTER=glyph` before `open`), borrows the window DirectDraw7/
  primary into `std_gfx_d3d7_pal`, builds an 8x4 `std_cell.Surface` with mixed
  backgrounds, spaces, invalid-ish punctuation and multiple palette fg/bg
  combinations (including same-row same-bg runs that exercise background
  merging), force-invalidates all cells, renders through
  `d3d7CellBegin`/`d3d7CellRuns`/`d3d7CellEnd`, reads back the actual
  `8*cw` by `4*ch` 565 render target (host 64x64, target 64x60), and compares
  every pixel with the CPU expectation derived from the same GDI glyph mask
  active subrect and palette (background for spaces, fg on opaque mask bits,
  bg on transparent bits). Output is
  `present_bench d3d7-cell-check: ok cells=8x4 pixel-exact` (exit 0) or
  `unavailable (...)`/`FAIL ...` (exit 1). On mismatch the `FAIL` line keeps
  the `mismatches=`/`cell=`/`pixel=` prefix and appends deterministic fields
  `mismatch_fg=<n> mismatch_bg=<n> first_expected=0x<565> first_got=0x<565>
  first_char=0x<byte> first_bg=<idx> first_fg=<idx> first_bg565=0x<565>
  first_fg565=0x<565>`, followed by bounded `present_bench d3d7-cell-check:
  diag cell=<cx>,<cy> row=<n> mask=<bits> got=<565 hex...>` rows for the
  first mismatching cell; it emits no `PRESENT_METRIC` lines.
- `--d3d7-pixel-check` runs the Task D3 pixel texture/update/scaling/readback
  diagnostic instead of metrics. It opens the cell window (forcing
  `Z98_GFX_PRESENTER=glyph`), borrows DirectDraw7/primary into
  `std_gfx_d3d7_pal`, and runs `rgb565` -> `rgb32` -> `rgb565` target-format
  switching: cell/RGB565 use the 16bpp 565 target, while RGB32 selects a
  presented target matching the primary format (16bpp 565 on a 565 primary or
  32bpp BGRX on a 32bpp primary). RGB32 inputs are non-565-representable
  arbitrary 24-bit values. On a 16bpp 565 primary, presented 32bpp
  texture->565 target/primary output is checked against
  `rgb565FromRgb32(pixCheck32/Alt32)` exactly, and the unpresented 32bpp BGRX
  exactness helper (`d3d7PixelReadUnpresented32`, temporary unpresented 32bpp
  target with production target/state/viewport restored) separately verifies
  exact non-565 values for 1:1, damage and nearest scales 1..4; on a 32bpp
  primary the presented target is 32bpp BGRX and is checked exactly via
  `d3d7ReadTarget32` (RGB lanes masked `0x00FFFFFF`). 565 readback uses
  `d3d7ReadTarget`. Dynamic pixel textures
  try managed creation in order: `TEXTURE`, `TEXTURE|3DDEVICE`,
  `TEXTURE|SYSTEMMEMORY`, `TEXTURE|3DDEVICE|SYSTEMMEMORY` (each with
  `DDSCAPS2_TEXTUREMANAGE`), then non-managed `TEXTURE|3DDEVICE` fallback.
  It creates textures with a
  padded source pitch, updates a deterministic non-POT 10x5 pattern (forcing
  POT texture allocation and actual-texture-dimension UV mapping when caps
  require POW2), presents 1:1 and reads back pixel-exactly, republishes a
  patched sub-rect through a damage-rect present and verifies outside pixels
  are retained, presents
  nearest-scaled quads for scales 1..4 and compares every scaled pixel to
  `src[x/scale,y/scale]`, rejects unapproved filters 1/2 and invalid texture
  format 2, and destroys/recreates textures per format. After each 1:1
  present (565 and RGB32, before the damage patch), diagnostic-only primary
  client readback (`d3d7ReadPrimaryClient` of the clipped 10x5 client region
  at 0,0, 16bpp 565 primary locked readonly at the screen client origin,
  row stride 20) prints
  `present_bench d3d7-primary: fmt=<565|rgb32> w=<n> h=<n> mismatch=<n>
  first=<x>,<y> got=0x<565> want=0x<565> p00got=0x<565> p00want=0x<565>
  p10got=0x<565> p10want=0x<565>` where w/h are the clipped readback region
  dimensions (or `readback=failed`); RGB32 primary presentation uses the
  primary-matched target and one direct same-format target->primary Blt (no
  intermediate staging surface or VRAM readback) so the diagnostic is expected to show
  `fmt=rgb32 ... mismatch=0` on a 565 target. Primary readback is
  diagnostic/display-only (mismatches do not fail the check; target and
  unpresented 32bpp exactness readbacks remain the gates). Output is
  `present_bench d3d7-pixel-check: ok formats=565,rgb32 scales=1..4 pixel-exact`
  (exit 0) or `unavailable (...)`/`FAIL ...` (exit 1); it emits no
  `PRESENT_METRIC` lines and requires a real DirectDraw7 device (D5 target).
- `--d3d7-px-wrapper-check` runs the Task D3 wrapper integration diagnostic
  instead of metrics. With `Z98_GFX_PRESENTER=d3d7`, it opens a standalone
  RGB32 pixel window through `gfxPxOpenRgb32` (which opens D3D7 once at the
  fixed px client size without a pre-resize cell D3D7 instance), verifies
  `d3d7` presenter info/caps/fallback/stats, drives `gfxPxPresent` (1:1),
  `gfxPxPresentRects` (coalesced damage rect) and `gfxPxPresentScaled`
  (nearest 2x) with primary-matched presented-target verification (565
  conversion on a 565 primary or exact 32bpp on a 32bpp primary) plus
  unpresented 32bpp BGRX exactness verification for non-565 RGB32 values,
  exercises `gfxPxTestRestore`/`gfxPxRestore`
  forced full repaint, forces present failure (undersized leaf texture) and
  update failure (`d3d7PixelDestroy`) to verify transparent GDI fallback +
  full repaint, and opens a cell D3D7 window with `gfxPxAttach` to verify
  shared attached 565 reuse, cell-resize external shared-state invalidation,
  fallback full repaint, and that closing the pixel does not close the shared
  cell D3D7 state. Output is
  `present_bench d3d7-px-wrapper-check: ok presenter=d3d7 exact-rgb32 shared-reuse fallback-full-repaint`
  (exit 0) or `unavailable (...)`/`FAIL ...` (exit 1); no `PRESENT_METRIC`
  lines; requires a real DirectDraw7 device (D5 target).
- `--d3d7-scroll-check` runs the Task D4 GPU scroll/fallback diagnostic instead
  of metrics. It opens a cell window (forcing `Z98_GFX_PRESENTER=glyph`),
  borrows DirectDraw7/primary into `std_gfx_d3d7_pal`, renders a 12x8 pattern
  with absolute gutter/overlay/selection cells, scrolls up 3 cells through
  `d3d7CellScroll` plus a single `std_cell.surfaceScroll`, repaints only the
  exposed rows and absolute overlays, and compares target pixels exactly
  against the CPU mask/palette expectation and a fresh full-repaint cell
  surface. It repeats with a clipped subrect scroll, verifies invalid scroll
  geometry leaves no stale pixels after forced repaint, then opens a D3D7 cell
  wrapper to verify `gfxScrollCells`/scroll counters, `gfxCellRestore` full
  repaint, and forced-leaf-loss fallback through the CPU chain with full
  repaint equivalence. Scroll/clip geometry follows the actual `cw/ch` metrics
  (target 8x15, host 8x16). Leaf scroll uses a client-sized VRAM 565
  offscreen-plain `scroll_stage` (created via the VRAM 565 offscreen
  `makeTarget` helper) and two pure hardware DD7 `Blt`s (target source rect to
  stage, then stage source rect to target destination rect, with the target
  unbound/rebound around them), budgeted by the POT-rounded client footprint.
  Output:
  `present_bench d3d7-scroll-check: ok scroll=cell-overlays-gutter-selection pixel-exact fallback=full-repaint`
  (exit 0) or honest `unavailable`/`FAIL` (exit 1); no `PRESENT_METRIC` lines;
  requires a real DirectDraw7 device (D5 target).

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
ZIG=/path/to/refreshed/zig1_5_clean OUT=/tmp/present_metrics \
  bash scripts/stdlib/run_present_metrics.sh legacy --headless
ZIG=/path/to/refreshed/zig1_5_clean OUT=/tmp/present_metrics \
  bash scripts/stdlib/run_present_metrics.sh legacy --windowed
ZIG=/path/to/refreshed/zig1_5_clean OUT=/tmp/present_metrics \
  bash scripts/stdlib/run_present_metrics.sh shared --headless
ZIG=/path/to/refreshed/zig1_5_clean OUT=/tmp/present_metrics \
  bash scripts/stdlib/run_present_metrics.sh shared --windowed
ZIG=/path/to/refreshed/zig1_5_clean OUT=/tmp/present_metrics \
  bash scripts/stdlib/run_present_metrics.sh shared --windowed --presenter d3d7
```

`--presenter auto|gdi|glyph|memory|d3d7` forwards the presenter selector to
the harness (shared windowed cell metrics must be keyed by the requested
presenter, or report honest `fallback=1` for an unavailable D3D7).

`--headless` needs only host `wine`. `--windowed` additionally needs
`xvfb-run` and `wineboot` and initializes an isolated Win32 Wine prefix (or
`WINEPREFIX` if supplied).

The script builds and runs the native pure tests, cross-builds
`present_bench.exe` through `scripts/win32_cross/cross_nocrt.sh` (Win9x no-CRT
`-osw`, `-luser32 -lgdi32`, default `EXTRA_CFLAGS=-O2`), runs
`check_win9x_imports.sh 9x`, then runs all eight scenarios with `--verify`
under Wine (Xvfb for `--windowed`) and writes lines to `<OUT>/metrics.txt`.
Both modes validate exact 21-field schema-v2 order/scenario order/invariants;
shared mode additionally asserts all v2 keys, active non-zero cells/runs/
presents, idle/mouse zero presents, non-zero `mem_bytes`, headless glyph zeros,
and windowed glyph presenter activity. Env: `ZIG`, `OUT` required; `FRAMES`
(default 30); `PRESENT_HARDWARE`; `WINEPREFIX` (default isolated cache prefix);
`EXTRA_CFLAGS`.

## Scenario definitions (locked for E2/E3/C6)

All cell scenarios use a 64x20 grid. The base document has a header row
(`z98 present_bench legacy`), deterministic document rows 2..11, and a status
row 19. Prime frame paints the base once, consumes the windowed first-present
flag, and resets work counters before measurement.

- `cell_typing` — one deterministic single-cell edit per frame on row 5 inside
  the 48-cell edit field; changed cells/runs are 1 per frame and always <=20.
  Shared mode paints the edit through `std_cell.surfaceDrawText` and presents
  the retained surface diff (one changed cell/run per frame).
- `cell_mouse_move` — deterministic non-drag cursor path over cells
  (`present_metrics.mouseMoveCell`). Headless models the same cell path;
  windowed posts each scripted move through `gfxTestMouse`, polls/dispatches it
  through `gfxPollEvent`, and verifies the expected `mouse_move` cell/pixel
  coordinates. No draw; zero changed cells/runs/presents (clean skip frames).
  Mouse event post/poll/dispatch cost is included in `paint_us`.
- `cell_scroll` — one upward wheel notch (`dy=-3`, 60x10 region at 2,2) per
  frame with three deterministic exposed lines; verifies the result is
  equivalent to the model full grid. Legacy DDraw scroll returns false and the
  harness repaints the full model grid, matching std_ui's fallback rule.
  Shared mode calls the `CellSink`/`gfxScrollCells` single-owner scroll; memory
  succeeds and forces only the exposed band, while DDraw returns false and the
  harness repaints the model scroll rect without shifting the surface.
- `cell_full` — full 64x20 clear + header + 10 document rows + status repaint
  each frame with a changing `status: full f=<frame>` line. Shared mode paints
  the full surface and force-invalidates all cells each frame so the presenter
  sees full-frame run load rather than only retained-diff changes.
- `cell_theme` — full repaint each frame while cycling `white`, `solarized`,
  `dark` (frame `% 3`); the grid/dump is theme-independent. Shared mode calls
  `gfxSetTheme`, whose presenter-generation bump force-invalidates the retained
  surface.
- `cell_idle` — idle present frames with no draw; zero presents/changed cells
  and clean-skip `skips` frames (both modes).
- `pixel_pan` — 240x120 viewport over a deterministic 320x240 indexed source
  with scripted pan offsets. Legacy locks/blits the 565 surface via
  `gfxPxBlitPart` then 1:1 presents. Shared mode locks the RGB32 surface,
  writes `0x00RRGGBB`-expanded palette pixels, records `gfxPxDamage`, unlocks,
  and calls `gfxPxPresentScaled(g,1,0)` (nearest identity). Headless `--verify`
  converts RGB32 back to 565 and compares the legacy model pan hash.
- `pixel_scale` — nearest-neighbor scale 1..4 (cycling by frame) of a
  deterministic source region into the 240x120 viewport. Legacy performs the
  deterministic CPU expansion into the locked 565 surface then 1:1 presents.
  Shared mode fills the RGB32 surface with the unscaled source viewport at the
  scripted offset, then uses `gfxPxPresentScaled(g,scale,0)` (nearest CPU/GDI/
  DD7-software path); the 240x120 viewport clip of the scaled output matches
  the legacy nearest result. Headless `--verify` checks that scaled mapping
  hash against the legacy model hash.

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
  `gfxPxPresent` calls; `presenter`/`fallback` come from
  `gfxPxPresenterInfo`/the shared pixel state after the run (`d3d7` with
  `fallback=0` on capable target, else `gdi`; `fallback=1` when auto/forced
  D3D7 is unavailable or the legacy GDI band fallback is active). Cell fields
  and glyph/fill counts are 0; pixel work is measured in `paint_us` and
  `present_us`.

## Honest shared reporting

Shared mode has no fabricated counters; all fields come from the shared
presenter state or the deterministic model:

- **Presenter/fallback** — `presenter` is `gfxPresenterInfo(g).name` for cell
  scenarios (`memory` headless; `d3d7` on capable windowed target, else
  `glyph`/`gdi`) and `gfxPxPresenterInfo(g).name` for pixel scenarios
  (`memory` headless; `d3d7` on capable windowed target, else `gdi`). Cell
  `fallback` is `gfxPresenterFallback(g)` (selection/runtime D3D7 or GDI
  fallback), so an absent/failed D3D7 reports `fallback=1`; pixel `fallback`
  is the overall `GfxState.fallback` flag published by the shared pixel
  presenter after bind/run (0 headless; 1 when auto/forced D3D7 is unavailable
  or the legacy GDI fallback is active). Headless cell and pixel stay
  `presenter=memory fallback=0`.
- **Cell counts** — `cells`=`PresenterStats.changed_cells`,
  `runs`=`PresenterStats.cell_runs`, `presents`=`PresenterStats.presents`,
  `skips`=`PresenterStats.clean_skips`, `fills`=`PresenterStats.fill_calls`,
  `glyph_blits`=`PresenterStats.glyph_blits`,
  `glyph_hits`=`PresenterStats.glyph_cache_hits`,
  `glyph_misses`=`PresenterStats.glyph_cache_misses`. D3D7 cell presentation
  reports merged background fill spans in `fills`, non-space glyph quads in
  `glyph_blits`, and zero CPU glyph-cache hits/misses. `PresenterStats`
  `scroll_calls`/`scroll_ok` report the single backend scroll attempted by
  `gfxScrollCells` (D3D7 GPU scroll when available, exposed-band repaint; CPU
  fallback otherwise). Counts are retained-diff/presenter results and can
  differ from legacy scripted weights (for example memory shared counts run
  fills; windowed DDraw `cell_scroll` force-invalidates the requested rect and
  reports the fallback repaint run count; D3D7 cell scroll succeeds through
  the bounded second offscreen copy target and repaints only exposed/overlay
  cells). Memory mode
  has no glyph rasterizer/cache, so glyph_blits/hits/misses are zero. Windowed
  glyph presenter reports actual cache hits/misses/blits. With a forced
  GDI/fallback presenter (no glyph-cache path), `glyph_blits` and `glyph_hits`
  stay zero, but `glyph_misses` can be non-zero because the existing atlas/run
  fallback records text-run uploads in `PresenterStats.glyph_cache_misses`
  (`statsAddTextRun`); for example `--presenter gdi` `cell_typing` reports
  `glyph_blits=0 glyph_hits=0 glyph_misses=5` over 5 frames. Run-path uploads
  are likewise counted as misses when `Z98_GFX_NO_GLYPH_CACHE=1` selects the
  atlas/run fallback.
- **Pixel counts** — `presents`=`PresenterStats.presents` from
  `gfxPxPresenterStats`; `skips`, cell fields, fills and glyph fields are zero.
  Both shared pixel scenarios call `gfxPxDamage` each frame and present through
  the RGB32/scaled API, so memory and windowed report non-zero presents from
  the shared stats (no manual scripted present count).
- **Glyph cache implementation** — the windowed cell presenter owns a lazy
  4 MiB `std_gpa.Gpa` glyph cache (8192 slots × 512 B precomposed 32bpp BGRX
  entries, plus lazy tag state under the same owner) allocated on first
  windowed shared present and freed on cell `gfxClose`; it is not in the
  harness-local `Gpa` below. `Z98_GFX_NO_GLYPH_CACHE=1` or metrics >8x16 use
  the existing atlas/run fallback and change the reported glyph counters/caps.

## Metrics and memory definitions

- `scroll_us`: summed time in legacy `gfxScroll` or shared
  `CellSink.scroll_fn`/`gfxScrollCells` calls (0 otherwise).
- `paint_us`: legacy begin-frame + draw/fill/scroll-exposed/full repaint time,
  or shared surface paint/theme/scroll-exposed/fallback repaint time; for
  pixels, lock + paint/blit/scale-expansion + unlock time. Shared mouse-move
  windowed event post/poll/dispatch cost is included in `paint_us`.
- `present_us`: legacy `gfxEndFrame`/`gfxPxPresent`, or shared
  `gfxPresentCells`/`gfxPxPresentScaled`/clean-skip present time.
- `total_us`: whole measured scenario loop (includes scripted model updates).
- `mem_bytes`: live bytes requested from the local `std_gpa.Gpa`
  (`gpaConfigTarget32`, `gpaStats` small+medium+large) for the harness
  workspace. Legacy cell 3840 B (model cells); legacy pixel 77312 B (image
  index + LUT). Shared cell 14080 B at 64x20 (3840 B model + 5120 B front +
  5120 B back `std_cell.Cell` surfaces); shared pixel 1024 B (256-entry RGB32
  lookup table). It intentionally excludes legacy/shared static BSS surfaces/
  atlases/fixed pixel canvases and the cell-owned lazy 4 MiB glyph cache;
  report BSS/RSS and presenter-owned cache separately at STOP.

Headless timings/counts are determinism evidence only, never Win98 STOP
performance or memory claims. Windowed target commands must run on the
operator Win98/P4/DD7 machine with `PRESENT_HARDWARE` set and a real display;
see `docs/development/ddraw-migration-baseline.md`.
