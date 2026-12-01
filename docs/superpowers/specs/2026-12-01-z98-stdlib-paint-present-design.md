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

- Text rendering moves to one run-based call per line/run. The chosen primitive
  must produce the same pixels as the current atlas path under the z9edit theme
  test; if direct `TextOutA` cannot prove that, 0.2 keeps the atlas but batches
  it at run level.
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

- Direct GDI text may rasterize differently from the atlas; 0.1/0.2 must prove
  pixel identity or retain an atlas-backed run path.
- Present skipping can leave a stale window after occlusion/focus; forced
  present on focus/restore is mandatory.
- `u32` span writes must respect alignment and little-endian 565 order; host
  and target are x86 but tests must pin byte output.
- DD `Blt` conversion behavior on 555/24/32bpp primaries is hardware-dependent;
  keep GDI fallback for actual failure.
- The existing stdlib gate is broad and slow; closeout is the only place it
  runs.
