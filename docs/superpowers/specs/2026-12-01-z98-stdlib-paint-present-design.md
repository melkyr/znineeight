# Z98 stdlib paint/present performance design

**Status:** approved by the user 2026-12-01. Standalone stdlib plan; not an
Undersanded milestone.

**Spec:** this document.
**Plan:** `docs/superpowers/plans/2026-12-01-z98-stdlib-paint-present-plan.md`.

## 1. Intent

Fix the shared Z98 stdlib paint and present paths that make both z9edit and
Undersanded slow on real Win9x hardware. The stdlib owns the hot loops; the
apps only adopt the resulting APIs. App-level optimization is a separate plan.

The immediate trigger is the M16 hardware pass: overall key-to-screen lag,
second-page repaint lag, and z9edit's slow cell text. The same code path serves
both apps.

## 2. Goals

- Make the cell text path use run-based drawing instead of per-glyph work.
- Avoid presenting when nothing was drawn; make clear cost proportional to the
  actual cell grid.
- Make the px core use row/span operations instead of per-pixel stores for
  fills and blits.
- Add a real glyph-run primitive instead of app-level per-glyph loops.
- Present px damage with one union/one driver call where the app already has
  dirty rectangles.
- Use DirectDraw where it can present; reserve GDI conversion for genuine DD
  failure or an unsupported surface.
- Keep every existing byte/pixel golden identical.

## 3. Non-goals

- z9edit line-dirty repaint and skip-clear work.
- UnderSanded double-background composition, one-present scheduling, log-band
  scheduling, or other app-side simplification.
- Gameplay, save format, RNG, phase, content, audio data, or compiler/emitter
  changes.
- A new renderer, a new windowing backend, or Direct3D.

## 4. Evidence

The audit in NOTES and the M16 hardware session established:

- Cell `pal.drawText` emits two GDI `BitBlt`s per glyph (`std_gfx_pal.zig`
  `drawText`), with an atlas built at open. z9edit already groups runs at the
  app layer, but the stdlib still expands each glyph.
- Cell `pal.endFrame` always presents the full client, even when the caller did
  not draw. z9edit's dirty gate skips `uiPaint`, but not the present.
- `gfxClear` clears `MAX_CELLS` instead of `cols*rows`; `fillRect` emits a
  background fill plus four border fills even when `fg == bg`.
- px `pxCoreFill` and `pxCoreBlitPart` write one pixel at a time through
  `storePixel`; there is no row, span, or 32-bit pair path.
- `pxCoreBlit1bpp` and `pxCoreBlit1bppT` loop every glyph pixel and re-clip per
  cell. UnderSanded's "batched" run helpers still call them once per glyph.
- UnderSanded presents one rect per dirty rectangle and always adds a 640x128
  log band, even when the log did not change.
- GDI fallback is selected by primary format (`!pxPrimaryIs565`), not by an
  actual DD failure; it converts per pixel and calls `StretchDIBits` per rect.
- The hardware `--perf` split is cumulative/truncated and does not identify the
  backend. Absolute numbers are pathological, so the plan must record backend
  identity before trusting them.

## 5. Approaches

**A — stdlib-first shared fix (chosen).** Fix cell/px primitives and present
policy in `sf/src`; adapt direct consumers only enough to compile and preserve
behavior. Then app-specific optimizations remain for a later plan.

**B — consumer-only patches.** Rejected: z9edit and UnderSanded would keep
different local workarounds for the same stdlib defects.

**C — full software-renderer rewrite.** Rejected: too large, high risk, and
outside a performance repair.

## 6. Design decisions

### 6.1 0.1 state-of-the-art audit is a gate

Task 0.1 researches and measures the fastest era-correct techniques before any
product code is written. It must compare at least:

- cell text: current atlas BitBlt, direct `TextOutA`/`ExtTextOutA` per run,
  cached-line text, and any batched glyph-run variant;
- cell present: full `Blt`, dirty-frame skip, present rectangles/rows, and
  restore/focus interaction;
- px fills/blits: per-pixel stores, `u16` span fills, aligned `u32` pair writes,
  row copies, keyed-run copies, and opaque fast paths;
- px glyphs: per-glyph clipping vs one clip per run, blank-glyph skipping,
  two-pass shadow order, and font-table indexing;
- px present: per-rect `Blt`, union present, full present, and `DDBLT_WAIT`;
- DD vs GDI: 565, 555, 16/24/32bpp primaries, `Blt` conversion, clipper and
  screen coordinates, and actual DD failure fallback;
- restore: cell and px lost-surface behavior, full repaint requirement, and
  focus-gained present.

The audit produces a ranked recommendations document with expected gains,
risks, and code references. No product code in 0.1.

### 6.2 0.2 API/refactor gate

Task 0.2 converts 0.1 findings into exact API/refactor decisions and may reorder
or replace later tasks. It must freeze:

- exact new function signatures and whether any old API changes behavior;
- whether cell present skipping needs a `gfxRequestPresent`-style force path;
- the px glyph-run input shape (font table, stride, first char, count);
- the px present-rect type and whether present is one union or a list;
- the DD-vs-GDI fallback predicate and state transition;
- the direct-consumer test matrix and closeout commands.

0.2 is docs-only. It amends this spec, the plan, and NOTES before implementation.
If it cannot preserve the contract, STOP-present.

### 6.3 Cell tier

- Text rendering moves to one run-based call per line/run using the atlas mask.
  The pixel target is Win98 `SYSTEM_FIXED_FONT` non-antialiased output. Full
  Wine screenshots may differ from the old color-atlas antialiased path; that
  difference is **not** a gate. The gates are the asserted theme cells, save
  bytes, lexer md5, grid identity, and operator Win98 hardware sign-off. If
  direct `TextOutA` cannot prove that, 0.2 keeps the atlas but batches it at run
  level.
- The frame keeps a `dirty` state set by `gfxClear`, `gfxFillRect`, and
  `gfxDrawText`. `gfxEndFrame` skips the present when clean unless a forced
  present was requested.
- `gfxClear` resets only `cols*rows` cells. `fillRect` emits one fill when
  `fg == bg`; borders remain observable when they differ.
- Existing terminal dumps and `gfxDumpGrid` output stay byte-identical.
- z9edit remains free to full-repaint its grid; line-dirty is an app plan.

### 6.4 px tier

- Fill and blit use row/span operations. The implementation must preserve 565
  bytes, clipping, key transparency, LUT mapping, and pitch handling.
- Glyph runs are a stdlib primitive: clip once per run, index the font table,
  skip blank glyphs where possible, and preserve the two-pass shadow/foreground
  order used by UnderSanded checksums.
- Present accepts the app's existing dirty rectangles, coalesces to one union
  (or one call per non-mergeable group), and issues one DD `Blt` per union.
- Prefer DirectDraw `Blt` for any DD primary that can convert; enter GDI only on
  a real DD present failure or an unsupported surface. The backend transition
  must be observable in the existing evidence/log path.
- Restore and full-repaint behavior remain as currently required.
- UnderSanded's composition/scheduling remains unchanged except for adopting
  the new present/glyph APIs.

### 6.5 Consumers

z9edit and UnderSanded may change only call sites and tiny plumbing required by
the new stdlib APIs. No app-level repaint, cache, layout, or scheduling
optimization. Terminal goldens, save bytes, theme colors, art checksums, and
page checksums remain identical.

## 7. Testing model

During implementation, run only direct consumers of the changed libraries:

- cell stdlib direct consumers:
  - `examples/z98/gfx_demo/tests/tier_gfx.sh`
  - `examples/z98/z9edit/tests/tier_edit.sh`
  - `examples/z98/z9edit/tests/tier_edit_gui.sh`
- px stdlib direct consumers:
  - UnderSanded `tests/px_core_test.zig`
  - UnderSanded `tests/art_test.zig`
  - UnderSanded `tests/perf_test.zig`
  - UnderSanded `tests/px_test.zig`

Do not run full milestone chains (`TIER_M1`–`TIER_M15`) during implementation.
They test indirect content, save, audio, and balance behavior, not the stdlib
paint/present contract.

At closeout only:

- build the seed-test compiler with the current library;
- `scripts/stdlib/verify_stdlib.sh` over the full discovered standard-library
  corpus;
- rotate the seed with `scripts/seed/archive_seed.sh` and update the seed
  records/manifests;
- record the measured results and STOP-present for operator sign-off.

Operator P4/Win98 evidence is authoritative for latency, idle CPU, and backend;
Wine/Xvfb remains evidence-only.

## 8. Acceptance

- Cell and px changes are byte/pixel-identical against direct-consumer goldens.
- Cell clean frames do not present; dirty frames still present.
- px fills/blits/glyphs preserve clipping, key, pitch, LUT, and checksum output.
- Direct tests show a measurable reduction in per-frame calls/work; the exact
  metric is frozen by 0.2.
- Full stdlib gate passes at closeout.
- Seed rotation closes with consistent archive/zip/lib records.
- No app-level optimization or unrelated behavior change.

## 9. Risks

- Direct GDI text may rasterize differently from the atlas; 0.1/0.2 retain the
  atlas-backed run path. The pixel target is Win98 `SYSTEM_FIXED_FONT`
  non-antialiased output; Wine color-atlas antialias halos are an accepted
  screenshot difference (IR1), not a gate.
- Present skipping can leave a stale window after occlusion/focus; forced
  present on focus/restore is mandatory.
- `u32` span writes must respect alignment and little-endian 565 order; host
  and target are x86 but tests must pin byte output.
- DD `Blt` conversion behavior on 555/24/32bpp primaries is hardware-dependent;
  keep GDI fallback for actual failure.
- The existing stdlib gate is broad and slow; closeout is the only place it
  runs.

## 10. Task 0.2 frozen API/refactor gate (2026-12-01)

Task 0.2 is docs-only. This section is the binding freeze consumed literally by
Tasks 1–7. The 0.1 audit did not invalidate the scope and did not require
app-side optimization, so this plan proceeds. No product code is changed here.

### 10.1 Frozen cell API (std_gfx.zig / std_gfx_pal.zig)

All existing public signatures stay unchanged: `gfxBeginFrame`, `gfxEndFrame`,
`gfxClear`, `gfxFillRect`, `gfxDrawText`, `gfxCellRestore`, `gfxSetTheme`, and
every PAL entry (`beginFrame`, `endFrame`, `fillRect`, `drawText`).

New additive cell API:

```zig
pub fn gfxRequestPresent(g: *Gfx) void
```

Forces the next `gfxEndFrame` to present even when the frame is clean. Windowed
only; a memory Gfx ignores it. Cleared after a successful present.

New additive test affordances (used by the direct-consumer tier):

```zig
pub const GfxWork = struct {
    presents: u32,
    clean_skips: u32,
    forced_presents: u32,
    fill_calls: u32,
    text_runs: u32,
    text_uploads: u32,
    text_glyph_blits: u32,
    text_bg_fills: u32,
};
pub fn gfxTestWork(g: *Gfx, out: *GfxWork) void
pub fn gfxTestWorkReset(g: *Gfx) void
```

Counters live in `std_gfx_pal` module globals (not `State`), reset in
`pal.open`/`pal.clearState`; `gfxTestWork` copies them out.

Frozen cell behavior:

- `gfxClear`, `gfxFillRect`, and `gfxDrawText` mark the frame dirty when they
  draw on a windowed Gfx.
- `gfxClear` clears only `cols*rows` cells (not `MAX_CELLS`) and still clears
  the grid in memory mode. `resizeGrid` keeps re-initialising the whole
  `MAX_CELLS` grid, so shrink-then-grow remains blank.
- `gfxFillRect` emits one background `FillRect` and no border fills when
  `fg == bg`. When `fg != bg` it keeps the current 1 background + 4 one-pixel
  border fills EXCEPT when `pw <= 2` or `ph <= 2`, where the current code emits
  only the background fill (1). `fill_calls` counts the GDI `FillRect`s
  actually emitted (normally 1 for `fg == bg` and 5 for `fg != bg`; 1 for a
  tiny `fg != bg` rect).
- `gfxEndFrame` presents iff `frame_dirty or present_forced or first_present`;
  otherwise it releases the DD back DC (or GDI binding) and skips only the
  driver present. A skip returns true and increments `clean_skips`.
- A successful present clears `frame_dirty`, `present_forced`, and
  `first_present`; a failed present keeps them set for retry. A minimized/0x0
  client remains a no-op present.
- The PAL pump sets `present_forced` on focus gained, on resize, and on
  `WM_PAINT`/`WM_ERASEBKGND` with a non-empty `GetUpdateRect` (checked before
  dispatch, since `DefWindowProc` validates the region), so occlusion/uncover
  also repaints; the skip policy is correct for z9edit (which does not call
  `gfxCellRestore`) and for UnderSanded. `gfxCellRestore` sets
  `present_forced` on every windowed call (lost or not) so
  focus-gained/restore always repaints.
- `gfxRequestPresent` is the only explicit force path. There is no implicit
  startup or time-based force; `first_present` is the only startup present and
  the predicate above is unchanged.

Cell text primitive (frozen): keep the atlas, batch at run level. This is the
0.1 audit §3.1 cached-line option, using the atlas mask bits as the raster
source instead of a per-frame direct-text proof.

- At open/theme rebuild, snapshot the 1bpp mask atlas into a CPU DIB via
  `GetDIBits`; the snapshot is rebuilt whenever the atlas is rebuilt. No
  per-frame readback.
- `pal.drawText` keeps its signature. For each run chunk it composes an opaque
  bottom-up 32bpp BI_RGB DIB from the snapshot mask: `paletteRgb` returns
  COLORREF `0x00BBGGRR`, so write each pixel as bytes `[B,G,R,0]` =
  `[(c>>16)&255, (c>>8)&255, c&255, 0]` (the same BGR byte order the existing
  24bpp `pxGdiPresent565` expansion uses), with MSB = leftmost and the same
  sanitize/`?` substitution. It then issues exactly one `StretchDIBits` for the
  run rect. The DIB covers the background, so no separate `FillRect` is needed.
- If the snapshot or upload is unavailable/fails (or `cw > 8`, `ch > 16`,
  `TEXT_CHUNK*cw > 2048`), fall back to the existing per-glyph atlas loop, and
  if the atlas DCs are missing, to the existing one-call `TextOutA` path.
- Pixel identity targets Win98 `SYSTEM_FIXED_FONT` non-antialiased raster (same
  atlas mask bits, same palette RGB), so this satisfies §6.3 without an
  unproven direct-text raster. Wine's old color-atlas path renders grayscale
  antialias halos; full-screenshot differences from that path are accepted and
  are not a gate (operator ruling IR1).
- Frozen counters: a successful run path is `text_runs += 1`,
  `text_uploads += 1`, `text_bg_fills += 0`, `text_glyph_blits += 0`; the
  fallback increments `text_glyph_blits` by 2 per glyph as today.
  `text_bg_fills` is reserved and always zero: the run compositor carries the
  background inside its DIB and the per-glyph fallback emits no separate
  background fill.

### 10.2 Frozen px API (std_gfx_px_core.zig / std_gfx_px.zig)

All existing public signatures stay unchanged: `pxCoreFill`, `pxCoreBlit`,
`pxCoreBlitPart`, `pxCoreBlit1bpp`, `pxCoreBlit1bppT`, `pxCoreDump`,
`pxCoreBar`, `gfxPxOpen*`, `gfxPxLock`/`gfxPxUnlock`, `gfxPxFill`, `gfxPxBlit`,
`gfxPxBlitPart`, `gfxPxPresent`, `gfxPxRestore`, `gfxPxNeedsFullRepaint`,
`gfxPxClearFullRepaint`. `storePixel` and the per-glyph blits are not removed
(compatibility + equivalence oracle).

New additive core types/functions:

```zig
pub const PxRect = struct { x: i32, y: i32, w: i32, h: i32 };

pub const GlyphFont = struct {
    bits: [*]const u8,   // glyph 0, row 0; MSB = leftmost pixel
    glyph_bytes: u32,    // bytes per glyph (== h when w <= 8)
    first_char: u8,      // first table code (32 for the art font)
    count: u32,          // table entries (95)
    w: i32,              // glyph advance/width (8)
    h: i32,              // glyph height (16)
};

pub fn pxCoreGlyphRun(sf: *Surface, dx: i32, dy: i32, text: []const u8,
    font: *const GlyphFont, fg: u16, bg: u16) void
pub fn pxCoreGlyphRunT(sf: *Surface, dx: i32, dy: i32, text: []const u8,
    font: *const GlyphFont, fg: u16) void

pub fn pxCoreCoalesceRects(rects: []const PxRect, out: []PxRect,
    full_w: i32, full_h: i32) i32

pub const PxWork = struct {
    fill_span_rows: u32,
    fill_pixel_rows: u32,
    blit_copy_rows: u32,
    blit_scan_rows: u32,
    glyph_run_calls: u32,
    glyph_run_cells: u32,
    glyph_single_calls: u32,
};
pub fn pxCoreWorkReset() void
pub fn pxCoreWorkGet() PxWork
```

Counter semantics (frozen):

- `fill_span_rows`: visible destination rows `pxCoreFill` wrote through the
  aligned span/pair path (rows touched, not pixels). A 0/1-pixel head or odd
  tail stored with `storePixel` still counts as a span row.
- `fill_pixel_rows`: reserved and always zero — `pxCoreFill` has no per-pixel
  fallback body; a 0/1-pixel head or odd tail stored with `storePixel` still
  counts as a span row. Head/tail single-pixel stores do not increment it.
- `blit_copy_rows`: visible destination rows `pxCoreBlitPart`/`pxCoreBlit`
  wrote through the key-free LUT-expand + pair-copy path.
- `blit_scan_rows`: visible destination rows written through the per-pixel
  key/LUT path; a row with any key pixel uses scan for that whole row.
- `glyph_run_calls`: `pxCoreGlyphRun*` entry calls (one per run, including an
  empty-text call).
- `glyph_run_cells`: non-blank glyph cells whose cell rect intersects the
  surface (blank and wholly-outside glyphs excluded).
- `glyph_single_calls`: legacy `pxCoreBlit1bpp*` entry calls.

New additive wrapper API (re-exports `PxRect`/`GlyphFont`):

```zig
pub fn gfxPxGlyphRun(g: *Gfx, x: i32, y: i32, text: []const u8,
    font: *const GlyphFont, fg: u16, bg: u16) void
pub fn gfxPxGlyphRunT(g: *Gfx, x: i32, y: i32, text: []const u8,
    font: *const GlyphFont, fg: u16) void
pub fn gfxPxPresentRects(g: *Gfx, rects: []const PxRect) void
```

`gfxPxGlyphRun*` are additive forward-API wrappers (lock/mem-only guards over
the same core entry points). This plan tests the core directly
(`px_core_test`) and UnderSanded adopts the core, so the wrappers have no
separate test; they exist for future external consumers. `gfxPxPresentRects`
is exercised by the adopted px consumers.

Frozen px behavior:

- `pxCoreGlyphRun*` clips once per run, indexes `font.bits` by
  `(code - first_char) * glyph_bytes`, substitutes `?` (63) for out-of-range
  codes exactly like the cell path, and advances by `font.w`. A glyph is
  *wholly outside* when its cell rect has no visible pixel; it is *blank* when
  all `glyph_bytes` row bytes are zero (independent of clipping). Both are
  skipped with no per-cell work. Transparent writes fg on set bits only. Solid
  first fills the visible run rect with bg using span rows (this internal fill
  does not touch the `fill_*` counters), then writes fg on set bits; this
  reproduces per-glyph `pxCoreBlit1bpp` byte-for-byte while still skipping
  blank cells. Output must be byte-identical to calling `pxCoreBlit1bpp*` once
  per glyph at the same positions. It is single-color: the app keeps its
  existing shadow-then-foreground two-call order.
- `pxCoreFill` writes each clipped row with an aligned `u32` pair span
  (little-endian 565, low u16 = left pixel), handling a 0/1-pixel head and an
  odd tail; `storePixel` is not used in the row body. Clipping and bytes are
  unchanged.
- `pxCoreBlitPart` clips once per call and scans each row for `s.key`. A
  key-free row is expanded through the LUT into a static 565 scratch row and
  copied with `u32` pair writes (`blit_copy_rows`); a key-containing row keeps
  the exact per-pixel key/LUT/store loop (`blit_scan_rows`). `Sprite` is
  unchanged; no pre-expanded 565 sprite API is added.
- `pxCoreCoalesceRects` is pure. It ignores zero/negative w/h rects, seeds
  `out` with inputs up to `out.len` (merges are deferred while seeding), then
  merges any touching pair (inclusive
  `a.x <= b.x+b.w && b.x <= a.x+a.w`, same for y) and repeats until stable. If
  an input cannot be merged and `out` is full, it writes
  `out[0] = {0,0,full_w,full_h}` and returns 1. This mirrors the app's current
  `coalesceRects`.
- `gfxPxPresentRects` coalesces into a static `[33]PxRect` (the app's
  `MAX_PRESENT=32` dirty rects plus the log band; 33 merged groups maximum, and
  `>33` non-mergeable groups becomes one full rect) via
  `pxCoreCoalesceRects` and presents each merged rect once. Coalescing is
  touching-only; the log band may merge into the union. Present order does not
  affect pixel output. If `gfxPxNeedsFullRepaint(g)` is set, it presents
  `(0,0,w,h)` once instead; the caller keeps its existing check and clears the
  flag after a full present. A memory Gfx is a no-op. Failure logging reuses
  `warnPresent`.
- `gfxPxPresent(x,y,w,h)` keeps its signature and presents that one rect (it
  may call the same single-rect helper); existing behavior is unchanged.

### 10.3 Frozen DD-vs-GDI predicate and transition

- `bind` sets `s.fallback = @ptrToInt(pst.primary) == 0 or
  !pal.pxPrimaryIs565(pst.primary)`: DirectDraw present is used only for a 565
  primary (`F800/07E0/001F`); a non-565 primary binds straight to GDI. The
  format-based gate is restored.
- `pxPrimaryIs565` is retained and is the format predicate, not merely a
  diagnostic.
- Native `IDirectDrawSurface7::Blt` is a blitter, not a format converter; it
  does not reliably convert 565 -> 24/32bpp. Hardware evidence on P4/Win98
  (1024x768): a 16-bit primary normal run works; a 24/32-bit primary normal run
  produces black/white, duplicated/garbled output, and an unresponsive system;
  the cell `Z98_GFX_SOFTWARE=1` fallback at 32-bit works; the OWC exe under Wine
  at 24-bit is healthy and responsive (LORE->DOCK, close rc=0). Therefore DD
  565 -> 24/32 conversion is not a supported present path.
- Present for each merged rect: if `!fallback`, call `pal.pxPresentRect`. On
  `hr == 0`, success. On `DDERR_SURFACELOST` (and not already restored), mark
  lost, `gfxPxRestore`, retry once. On any remaining non-zero hr, set
  `fallback = true`, log exactly once `gfxPx: backend=gdi` (module flag
  `g_fallback_logged`), and present this and remaining rects through
  `pal.pxGdiPresent565`. A GDI present failure still logs via `warnPresent`.
- `gfxPxRestore` re-arms the same format gate after restoring the primary
  (`fallback = true` when there is no primary or the primary is not 565).
  `needs_full_repaint` is unchanged and authoritative.
- `gfxPxOpen`/`gfxPxAttach` log exactly one backend line at bind:
  `gfxPx: backend=gdi` when the format gate selects GDI, else
  `gfxPx: backend=ddraw`. `g_fallback_logged` is set to the bind fallback, so a
  non-565 bind does not log a second transition, while a later DD failure on a
  565 primary still logs the one-time `gfxPx: backend=gdi` transition (evidence
  only; no timing claim).
- `pxGdiPresent565` converts 565 -> a 32bpp BI_RGB BGRX bottom-up DIB (4-byte
  stride, 640*4*480 max buffer), two pixels per `u32`-store iteration plus an
  odd tail, and presents 1:1 with `SetDIBitsToDevice`; `StretchDIBits` is the
  fallback. Clipping and error returns are unchanged.

### 10.4 Frozen refactors and ownership

- No file splits. No existing helper is removed. `std_gfx_px_core.zig` stays
  pure (no Windows/pal/gfx imports); `std_gfx_px.zig` owns lock/present/backend;
  `std_gfx_pal.zig` owns Windows/GDI/DD and the cell atlas/run compositor;
  `std_gfx.zig` owns the cell grid/public API.
- New state lives in the module that owns it: cell counters in `std_gfx_pal`
  globals; px counters in `std_gfx_px_core` globals; the cell run DIB and mask
  snapshot in `std_gfx_pal` static buffers (bounded by the frozen cw/ch guard).
- Apps change only call sites: UnderSanded `render_art.drawRunOpaque`/
  `drawRunTransparent` call the core glyph-run; `frame_gfx` replaces its
  per-rect present loop with one `gfxPxPresentRects` over the same collected
  rects (log band still included and may merge; present order does not affect
  pixels) and keeps its existing `gfxPxNeedsFullRepaint` check plus
  `gfxPxClearFullRepaint` call after a full present. z9edit needs no call-site
  change for text or present (it already uses `gfxDrawText`/`gfxEndFrame`); it
  does not need to call `gfxRequestPresent` because the pump forces on
  focus/resize.
- No app repaint/cache/layout/scheduling optimization. The app's
  `coalesceRects`/`dirtyRects` collection stays; present coalescing moves into
  the stdlib API.

### 10.5 Frozen priorities

Task order is the audit's risk-adjusted order, grouped to keep the original
seven-task shape:

1. px span fill + row/span blit (audit ranks 1–2; no API change).
2. cell present skip/force + clear/fill cleanup (audit ranks 3, 8).
3. cell run text (audit rank 4; atlas-mask run compositor, §10.1).
4. px glyph run + present coalescing + format-gated present (DD only for 565;
   GDI otherwise) (audit ranks 5–7).
5. direct-consumer API adoption.
6. direct-consumer runner + app performance tracking.
7. closeout (full stdlib gate + seed rotation).

No task is dropped or replaced by app-side work.

### 10.6 Frozen test metrics

The canonical direct-consumer command block is in plan Task 0.2 Step 4; every
UnderSanded native driver command includes `-I sf/src` (Task 0 concern C1).
Cell tiers resolve `std_gfx` from `<exe_dir>/lib`, so the standard pre-cell-test
step is to copy the changed stdlib files into the test compiler lib, then run
the tiers from the worktree root with `ROOT="$PWD"`:

```sh
cp sf/src/std_gfx.zig sf/src/std_gfx_pal.zig /tmp/seed151_build/lib/
ROOT="$PWD" ZIG=/tmp/seed151_build/zig1_5_clean OUT=/tmp/stdpaint_t2 sh examples/z98/gfx_demo/tests/tier_gfx.sh
ROOT="$PWD" ZIG=/tmp/seed151_build/zig1_5_clean OUT=/tmp/stdpaint_t2 sh examples/z98/z9edit/tests/tier_edit.sh
ROOT="$PWD" ZIG=/tmp/seed151_build/zig1_5_clean OUT=/tmp/stdpaint_t2 sh examples/z98/z9edit/tests/tier_edit_gui.sh
```

`ROOT="$PWD"` is required so `scripts/win32_cross/cross_nocrt.sh` does not
silently build the primary checkout. Copy any other changed `sf/src/std_gfx*.zig`
files into the lib as well.

- Task 1 (px fill/blit): `px_core_test` + `art_test`.
  - `pxCoreFill(0,0,640,480)`: `fill_span_rows == 480`, `fill_pixel_rows == 0`,
    bytes equal to the current per-pixel output.
  - `pxCoreFill(1,0,5,3)`: `fill_span_rows == 3`, `fill_pixel_rows == 0`.
  - `pxCoreFill(-3,-2,10,6)`: 4 visible rows -> `fill_span_rows == 4`,
    `fill_pixel_rows == 0`.
  - `pxCoreFill(-1000,0,10,6)`: fully clipped -> both counters `0`.
  - opaque 16x16 `pxCoreBlitPart` fully visible: `blit_copy_rows == 16`,
    `blit_scan_rows == 0`, bytes equal to a per-pixel reference.
  - opaque 16x16 at `dy = -2`: 14 visible rows -> `blit_copy_rows == 14`,
    `blit_scan_rows == 0`.
  - keyed 16x16 (every row contains a key pixel): `blit_scan_rows == 16`,
    `blit_copy_rows == 0`; at `dy = -2` -> `blit_scan_rows == 14`.
  - `art_test` checksums unchanged.
- Task 2 (cell present/clear): three cell tiers. `gfx_demo --present-test`
  (new, run by `tier_gfx.sh`) resets `GfxWork`, drains startup/focus events,
  then asserts this exact cumulative sequence: first Begin/End `presents=1`;
  clean Begin/End `presents=1, clean_skips=1`; `gfxRequestPresent`+Begin/End
  `presents=2`; `gfxClear`+Begin/End `presents=3, fill_calls=1`;
  `gfxCellRestore`+Begin/End `presents=4`; `gfxFillRect(fg==bg)`+Begin/End
  `presents=5, fill_calls=2`; `gfxFillRect(fg!=bg)`+Begin/End `presents=6,
  fill_calls=7`. Grid dump is unchanged. z9edit lexer md5, save bytes, and
  theme pixels are unchanged. The z9edit `--theme-paint` test path pumps the
  real window and explicitly calls `gfxRequestPresent` on each held frame
  before the tier screenshot; this is test-only plumbing (normal z9edit loop
  and product force semantics unchanged). Occlusion/uncover is not
  deterministically reproducible under the provided Wine/Xvfb harness, so it
  has no automated tier: operator Win98 check — cover then uncover the window
  and confirm the next clean frame presents (no stale client) via
  `forced_presents` or the visible repaint.
- Task 3 (cell text): three cell tiers. Normal `gfx_demo --text-test` asserts
  after a 40-character `gfxDrawText`: `text_runs == 1`, `text_uploads == 1`,
  `text_glyph_blits == 0`, `text_bg_fills == 0`, plus grid identity against the
  atlas-less memory path. The test-only `Z98_GFX_FORCE_TEXT_FALLBACK=1` switch
  (read once at open, exact `"1"`, default off) makes the run path decline; the
  same windowed test then asserts `text_runs == 0`, `text_uploads == 0`,
  `text_glyph_blits == 2*len` (80 for the 40-character string),
  `text_bg_fills == 0`, and the identical grid. The gates are the asserted
  theme cells, z9edit save bytes, lexer md5, grid identity, and operator Win98
  hardware sign-off. Full Wine screenshot pixel differences from the old
  color-atlas antialiased path are accepted per IR1 and are not a gate.
- Task 4 (px glyph/present/DD): four px drivers. No app call-site change yet.
  - `px_core_test`: glyph-run byte-equivalence for every ASCII 32..126 at
    offsets including negative/clipped, solid and transparent, vs the per-glyph
    reference. Counter examples (8-pixel advance): `"AB C"` (4 bytes, one
    blank space) unclipped -> `glyph_run_calls == 1`, `glyph_run_cells == 3`,
    `glyph_single_calls == 0`; `"    "` (all blank) -> `glyph_run_cells == 0`;
    wholly off-surface (`dx = -1000`) -> `glyph_run_cells == 0`; `"ABC"` at
    `dx = -16` -> A and B wholly outside, C visible -> `glyph_run_cells == 1`.
    `glyph_run_cells` is never `text.len` when the run contains blank or
    wholly-outside glyphs.
  - `px_core_test`: exact `pxCoreCoalesceRects` cases: adjacent rows -> 1 rect;
    disjoint rows -> 2; adjacent columns -> 1; 40 disjoint 1x1 with cap 32 -> 1
    full rect; zero/negative ignored -> 0.
  - `art_test`, `px_test`, `perf_test`: unchanged output/checksums (the app
    still uses the per-glyph and per-rect calls until Task 5).
  - Format-gated present/transition: code inspection plus the bind-time backend
    log. A 565 primary binds `gfxPx: backend=ddraw`; a non-565 primary binds
    `gfxPx: backend=gdi` and never enters DD format conversion. A real DD
    failure on a 565 primary still logs the one-time `gfxPx: backend=gdi`
    transition. Host has no 555/24/32 primary, so non-565 hardware behavior is
    operator evidence only (the generated mingw kit is a build artifact, not a
    pixel gate), not a gate.
- Task 5 (adoption): full matrix. After the call-site change, `art_test`
  `renderPage` full 80x30 with background -> `glyph_run_calls == 60` (shadow +
  fg, 2 per row) and `glyph_run_cells == 2 * N`; without background ->
  `glyph_run_calls == 30` (1 per row) and `glyph_run_cells == N`; where `N` is
  the test-computed non-blank visible cell count for that screen (blank glyphs
  excluded, so `N <= 2400`). `glyph_single_calls == 0`. `frame_gfx` keeps its
  `gfxPxNeedsFullRepaint` check and
  `gfxPxClearFullRepaint` call after a full present, and may include the log
  band in the same `gfxPxPresentRects` list (touching-only merge; present
  order does not affect pixels). `px_test` `art_fight_checksum=0x8e103355` and
  `perf_shape` unchanged; cell tiers unchanged. Non-565 primaries present
  through the optimized GDI BGRX path (`SetDIBitsToDevice`, `StretchDIBits`
  fallback); host checksums cover the 565 core, so non-565 correctness is
  operator-hardware evidence, not a host pixel gate.
- Task 6 (runner): `scripts/stdlib/run_gfx_consumers.sh` runs Task 5's matrix
  with `-I sf/src` and fails on any `FAIL -`. Contract: `ZIG` and `OUT` are
  required env vars (no other env); the script resolves the repo root from its
  own path, `cd`s there, and uses repo-root-relative consumer paths. The runner
  also performs the standard pre-cell-test lib refresh (`cp` changed
  `sf/src/std_gfx*.zig` into `<exe_dir>/lib/`) and runs cell tiers with
  `ROOT="$PWD"`. Exact commands are in plan Task 6 Step 2 (repo root and
  `/tmp`).
- Task 7 (closeout): full `STDLIB GATE OK`, seed rotation records; exact runner
  invocation with the closeout compiler is in plan Task 7 Step 3. Closeout must
  verify the rotated seed's `lib/` actually carries the updated stdlib by
  comparing the md5 of `std_gfx.zig`, `std_gfx_pal.zig`, `std_gfx_px.zig`, and
  `std_gfx_px_core.zig` inside `release/seed/zig1-seed.tgz` against `sf/src/`.
  `scripts/seed/archive_seed.sh` packages every current `sf/src/std*.zig`
  dynamically in `LC_ALL=C` sorted order (operator Task 7 ruling), so the
  archive and Win9x zip libs carry 69 files (`std.zig` + 68 `std_*.zig`,
  including `std_audio.zig`, `std_audio_core.zig`, `std_gfx_px.zig`, and
  `std_gfx_px_core.zig`); closeout verifies the full 69-file set is
  byte-identical, not only the four gfx files.
  Closeout also records the operator Win98 hardware sign-off for the non-AA
  `SYSTEM_FIXED_FONT` text target and the accepted Wine full-screenshot AA
  difference (IR1); those Wine diffs are not a gate.

### 10.7 No STOP-present

0.1 did not invalidate scope; no app-side optimization is required. The cell
text identity risk is closed by the atlas-mask run compositor targeting Win98
`SYSTEM_FIXED_FONT` non-antialiased raster, not by unproven direct
`ExtTextOutA`; Wine color-atlas AA screenshot differences are accepted (IR1)
and are not a gate. No product code is changed by 0.2.
