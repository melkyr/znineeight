# Z98 stdlib paint/present performance Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Fix the shared Z98 cell/px paint and present hot paths without optimizing consumer app logic.

**Architecture:** Standalone stdlib plan. Task 0.1 measures and ranks era-correct techniques. Task 0.2 freezes the API/refactor and may reorder later tasks. Implementation then fixes px span fill/blit, cell present/skip/clear, cell run text, px glyph-run/present/backend policy, and adapter-only consumer call sites. Closeout runs the full stdlib gate and rotates the seed.

**Tech Stack:** Z98 `sf/src/std_gfx*`, Windows GDI, DirectDraw7 windowed 16bpp, native Z98 test drivers, z9edit and UnderSanded direct-consumer tiers, seed/archive scripts.

**Spec:** `docs/superpowers/specs/2026-12-01-z98-stdlib-paint-present-design.md`

## Global Constraints

- **Stdlib scope only.** No app-level optimization: no z9edit line-dirty/repaint work; no UnderSanded composition/present scheduling/log-band work.
- **Direct-consumer testing only during implementation.** Cell: `gfx_demo/tests/tier_gfx.sh`, `z9edit/tests/tier_edit.sh`, `z9edit/tests/tier_edit_gui.sh`. px: UnderSanded `px_core_test`, `art_test`, `perf_test`, `px_test`. Every UnderSanded native driver command must pass `-I sf/src` (Task 0 concern C1). Do not run `TIER_M1`–`TIER_M15` during implementation.
- **Closeout only:** full `scripts/stdlib/verify_stdlib.sh` and seed rotation.
- **Byte-identical:** z9edit save bytes/theme pixels/lexer md5, UnderSanded art/page checksums, terminal dumps, `gfxDumpGrid`.
- **No behavioral changes** to save, RNG, phase, gameplay, content, audio data, or compiler/emitter output.
- **Hardware evidence:** operator P4/Win98 is authoritative for latency/backend. Wine/Xvfb is evidence only.
- **Branch policy:** standalone branch from `zig1_start` at `de2efc98` (M16 partial merge); final integration is `git switch zig1_start && git merge --no-ff <branch>`. Never push.
- **No new Python/converter tooling.** Edit/fastedit only; no sed/awk rewrites.

## Review Focus

- Cell text raster: the target is Win98 `SYSTEM_FIXED_FONT` non-antialiased output. Wine full screenshots may differ from the old color-atlas AA path and that difference is not a gate (IR1); the gates are asserted theme cells, save bytes, lexer md5, grid identity, and operator Win98 hardware sign-off.
- Present-skip stale window: skipping a clean frame must still force present after focus, resize, occlusion/uncover (`WM_PAINT` / non-empty `GetUpdateRect`), restore, or first draw.
- Span-write corruption: aligned/unaligned `u32` pair writes must preserve 565 little-endian bytes, clipping, pitch, and key transparency.
- Glyph-run checksum drift: two-pass shadow/foreground order and blank-glyph handling must preserve UnderSanded art checksums.
- DD-vs-GDI transition: DD only for a 565 primary; non-565 must not rely on DD format conversion and uses GDI (or format-matched staging only if measured); a real DD failure on a 565 primary must still fall back.

---

### Task 0: Preflight

**Files:**
- Modify: `examples/z98/undersanded/NOTES.md`
- Read: `docs/superpowers/specs/2026-12-01-z98-stdlib-paint-present-design.md`, current `sf/src/std_gfx*.zig`, `examples/z98/z9edit`, UnderSanded direct tests.

**Interfaces:**
- Produces: baseline record and direct-consumer command list for all later tasks.

- [ ] **Step 1: Record repo state.** Confirm `zig1_start` contains `de2efc98` (M16 partial closeout); record compiler path/md5 and branch base.
- [ ] **Step 2: Record direct-consumer baseline commands.** Include exact `ZIG`/`OUT` invocation for `tier_gfx.sh`, `tier_edit.sh`, `tier_edit_gui.sh`, and the four UnderSanded native test drivers.
- [ ] **Step 3: Record baseline evidence.** Run the direct tests once; record PASS counts, z9edit lexer md5, UnderSanded art checksum, and any existing hardware `--perf` numbers. Do not run full milestone chains.
- [ ] **Step 4: Freeze the testing policy.** State in NOTES that only direct consumers run during tasks and full stdlib/seed rotation is closeout-only.
- [ ] **Step 5: Commit.**

```bash
git add examples/z98/undersanded/NOTES.md
git commit -m "docs(stdlib): paint/present preflight"
```

---

### Task 0.1: State-of-the-art audit

**Files:**
- Create: `docs/superpowers/specs/2026-12-01-z98-gfx-state-of-the-art.md`
- Read: `sf/src/std_gfx.zig`, `sf/src/std_gfx_pal.zig`, `sf/src/std_gfx_px_core.zig`, `sf/src/std_gfx_px.zig`, `examples/z98/z9edit`, `examples/z98/undersanded`, existing perf plan.

**Interfaces:**
- Produces: ranked technique table, backend evidence, and measured recommendations consumed by Task 0.2.

- [ ] **Step 1: Build the current-path matrix.** Document cell text/present/clear and px fill/blit/glyph/present/backend paths with file/symbol references and current call counts.
- [ ] **Step 2: Compare era-correct techniques.** Cover at least: `TextOutA`/`ExtTextOutA` vs atlas BitBlt vs cached line; full present vs clean-skip vs present-rect; per-pixel vs `u16` span vs `u32` pair vs row copy; per-glyph vs glyph-run; DD `Blt` vs GDI `StretchDIBits`; 565/555/24/32bpp primaries; restore/focus.
- [ ] **Step 3: Measure where possible.** Use existing direct-consumer runs, host probes under `/tmp`, and operator `--perf` evidence. Record backend identity; do not treat Wine timing as target timing.
- [ ] **Step 4: Rank recommendations.** For each candidate record expected gain, risk, compatibility, and whether it needs an API change/refactor.
- [ ] **Step 5: Commit.**

```bash
git add docs/superpowers/specs/2026-12-01-z98-gfx-state-of-the-art.md
git commit -m "docs(stdlib): gfx state-of-the-art audit"
```

---

### Task 0.2: API/refactor gate and priority freeze

**Files:**
- Modify: `docs/superpowers/specs/2026-12-01-z98-stdlib-paint-present-design.md`
- Modify: `docs/superpowers/plans/2026-12-01-z98-stdlib-paint-present-plan.md`
- Modify: `examples/z98/undersanded/NOTES.md`

**Interfaces:**
- Produces: exact frozen signatures, behavior changes, task order, and test metrics. Later tasks consume this section.

- [ ] **Step 1: Freeze API shape.** Record exact names/signatures for any new cell force-present helper, px fill/blit/glyph-run/present-rect APIs, and the DD-vs-GDI fallback predicate. Keep old APIs unless 0.1 proves a replacement is required.
- [ ] **Step 2: Freeze refactors.** Record file splits, ownership, and whether any existing helper is removed. No product code in this task.
- [ ] **Step 3: Freeze priorities.** Reorder/replace Tasks 1–7 based on 0.1 evidence. If the findings invalidate the scope or require app-side optimization, STOP-present.
- [ ] **Step 4: Freeze test metrics.** Record exact work-count assertions and direct-consumer commands for each later task.

Canonical direct-consumer command block (frozen; every UnderSanded native
driver needs `-I sf/src` per Task 0 concern C1). Cell tiers need no `-I sf/src`.

```sh
ZIG=/tmp/seed151_build/zig1_5_clean
OUT=/tmp/stdpaint_t1
mkdir -p "$OUT/px_core" "$OUT/art" "$OUT/perf" "$OUT/px"
"$ZIG" -fsafe -W -osl -I sf/src --output-dir "$OUT/px_core" examples/z98/undersanded/tests/px_core_test.zig
sh "$OUT/px_core/build_target.sh" linux "$OUT/px_core/px_core_test"
"$OUT/px_core/px_core_test"
"$ZIG" -fsafe -W -osl -I sf/src --output-dir "$OUT/art" examples/z98/undersanded/tests/art_test.zig
sh "$OUT/art/build_target.sh" linux "$OUT/art/art_test"
"$OUT/art/art_test"
"$ZIG" -fsafe -W -osl -I sf/src --output-dir "$OUT/perf" examples/z98/undersanded/tests/perf_test.zig
sh "$OUT/perf/build_target.sh" linux "$OUT/perf/perf_test"
"$OUT/perf/perf_test"
"$ZIG" -fsafe -W -osl -I sf/src --output-dir "$OUT/px" examples/z98/undersanded/tests/px_test.zig
sh "$OUT/px/build_target.sh" linux "$OUT/px/px_test"
"$OUT/px/px_test"
```

```sh
ZIG=/tmp/seed151_build/zig1_5_clean OUT=/tmp/stdpaint_t1 sh examples/z98/gfx_demo/tests/tier_gfx.sh
ZIG=/tmp/seed151_build/zig1_5_clean OUT=/tmp/stdpaint_t1 sh examples/z98/z9edit/tests/tier_edit.sh
ZIG=/tmp/seed151_build/zig1_5_clean OUT=/tmp/stdpaint_t1 sh examples/z98/z9edit/tests/tier_edit_gui.sh
```

The frozen work-count and byte assertions are in spec §10.6. Later tasks copy
this block and change only the `OUT` task suffix.
- [ ] **Step 5: Commit.**

```bash
git add docs/superpowers/specs/2026-12-01-z98-stdlib-paint-present-design.md \
  docs/superpowers/plans/2026-12-01-z98-stdlib-paint-present-plan.md \
  examples/z98/undersanded/NOTES.md
git commit -m "docs(stdlib): paint/present API gate"
```

---

### Task 1: px row/span fill and blit

Audit ranks 1–2. Internal core only; no public API change.

**Files:**
- Modify: `sf/src/std_gfx_px_core.zig`
- Test: UnderSanded `px_core_test`, `art_test`.

**Interfaces:**
- Consumes: spec §10.2 frozen row/span behavior and `PxWork` counters.
- Produces: `pxCoreFill` `u32`-pair span rows and `pxCoreBlitPart` per-row key
  scan/copy. Existing signatures and output bytes unchanged.

- [ ] **Step 1: Add tests** in `px_core_test.zig` for an unaligned fill, a
  clipped fill, pitch > `width*2`, an opaque 16x16 sprite, and a keyed 16x16
  sprite. Each case compares full bytes to a test-local per-pixel reference
  loop and asserts the §10.6 counters (`fill_span_rows`, `fill_pixel_rows`,
  `blit_copy_rows`, `blit_scan_rows`).
- [ ] **Step 2: Implement** the aligned `u32` pair fill rows and the per-row
  key-free copy / keyed scan blit. Keep `storePixel`, `pxCoreBlit1bpp`, and
  `pxCoreBlit1bppT` untouched.
- [ ] **Step 3: Run direct px tests.**

```sh
export ROOT="$PWD"
cp sf/src/std_gfx_px_core.zig /tmp/seed151_build/lib/
ZIG=/tmp/seed151_build/zig1_5_clean
OUT=/tmp/stdpaint_t1
mkdir -p "$OUT/px_core" "$OUT/art"
"$ZIG" -fsafe -W -osl -I sf/src --output-dir "$OUT/px_core" examples/z98/undersanded/tests/px_core_test.zig
sh "$OUT/px_core/build_target.sh" linux "$OUT/px_core/px_core_test"
"$OUT/px_core/px_core_test"
"$ZIG" -fsafe -W -osl -I sf/src --output-dir "$OUT/art" examples/z98/undersanded/tests/art_test.zig
sh "$OUT/art/build_target.sh" linux "$OUT/art/art_test"
"$OUT/art/art_test"
```

Expected: PASS; `art_test` checksums unchanged; counters and bytes exactly as
§10.6.
- [ ] **Step 4: Commit.**

```bash
git add sf/src/std_gfx_px_core.zig examples/z98/undersanded/tests/px_core_test.zig
git commit -m "perf(std): px span fill and blit"
```

---

### Task 2: Cell present and clear cost

Audit ranks 3 and 8.

**Files:**
- Modify: `sf/src/std_gfx.zig` (`gfxEndFrame`, `gfxClear`, `gfxFillRect`, new
  `gfxRequestPresent`/`gfxTestWork` affordances)
- Modify: `sf/src/std_gfx_pal.zig` (dirty/force state, counters, `fillRect`,
  `endFrame`, focus/resize force)
- Modify: `examples/z98/gfx_demo/main.zig` and
  `examples/z98/gfx_demo/tests/tier_gfx.sh` (new `--present-test` only)
- Test path: `examples/z98/z9edit/main.zig` (`--theme-paint` pump/force,
  test-only) and `examples/z98/z9edit/tests/tier_edit_gui.sh` only if needed.
- Test: direct cell consumers.

**Interfaces:**
- Consumes: spec §10.1 frozen `gfxRequestPresent`, `GfxWork`, and present
  predicate.
- Produces: clean-frame present skip; clear bounded to `cols*rows`; one fill
  when `fg == bg`; forced present on focus/resize/restore.

- [ ] **Step 1: Add `gfx_demo --present-test`** (windowed) asserting the exact
  §10.6 sequence and `fill_calls`, including both `gfxFillRect(fg==bg)` (+1)
  and `gfxFillRect(fg!=bg)` (+5); wire it into `tier_gfx.sh`.
- [ ] **Step 2: Implement** frame-dirty tracking, the `gfxRequestPresent` force
  path, pump force on focus gained/resize, `gfxCellRestore` force, the
  `cols*rows` clear, and the `fg == bg` single fill. Keep all existing public
  signatures. The product library has no implicit startup/time-based force.
  Test-only plumbing: the z9edit `--theme-paint` hold loop pumps the real
  window and calls `gfxRequestPresent` on each held frame so the tier captures
  a mapped frame; the normal z9edit loop is unchanged.
- [ ] **Step 3: Run direct cell consumers.**

```sh
cp sf/src/std_gfx.zig sf/src/std_gfx_pal.zig /tmp/seed151_build/lib/
ROOT="$PWD" ZIG=/tmp/seed151_build/zig1_5_clean OUT=/tmp/stdpaint_t2 sh examples/z98/gfx_demo/tests/tier_gfx.sh
ROOT="$PWD" ZIG=/tmp/seed151_build/zig1_5_clean OUT=/tmp/stdpaint_t2 sh examples/z98/z9edit/tests/tier_edit.sh
ROOT="$PWD" ZIG=/tmp/seed151_build/zig1_5_clean OUT=/tmp/stdpaint_t2 sh examples/z98/z9edit/tests/tier_edit_gui.sh
```

Expected: all PASS; lexer md5 `dcc81009e9a36c86e4d90e104c439871`; save bytes
`974243c97df614039f01da3b86c67b3c` across themes; theme screenshots unchanged;
`--present-test` PASS.
- [ ] **Step 4: Commit.**

```bash
git add sf/src/std_gfx.zig sf/src/std_gfx_pal.zig examples/z98/gfx_demo/main.zig examples/z98/gfx_demo/tests/tier_gfx.sh examples/z98/z9edit/main.zig
git commit -m "perf(std): cell present and clear fast path"
```

---

### Task 3: Cell run-based text

Audit rank 4. Atlas-mask run compositor (spec §10.1), not unproven direct text.

**Files:**
- Modify: `sf/src/std_gfx_pal.zig` (`drawText`, atlas snapshot, run DIB)
- Modify: `examples/z98/gfx_demo/main.zig` and
  `examples/z98/gfx_demo/tests/tier_gfx.sh` (new `--text-test` only)
- Test: direct cell consumers.

**Interfaces:**
- Consumes: spec §10.1 frozen run compositor and `GfxWork` text counters.
- Produces: one `StretchDIBits` per text run; zero per-glyph GDI calls on the
  fast path; atlas-backed fallback preserved.

- [ ] **Step 1: Add `gfx_demo --text-test`** asserting the §10.6 40-character
  counters and grid identity; wire it into `tier_gfx.sh`. Also run the same
  windowed test with the test-only `Z98_GFX_FORCE_TEXT_FALLBACK=1` switch and
  assert `text_runs == 0`, `text_uploads == 0`, `text_glyph_blits == 2*len`
  (80), `text_bg_fills == 0`, and grid identity.
- [ ] **Step 2: Implement** the bottom-up 1bpp mask snapshot at atlas
  build/theme rebuild, the opaque 32bpp run DIB, the one-call upload, the
  `cw`/`ch`/chunk guard fallback, and the test-only forced-fallback switch
  (read at open, exact `"1"`, default off). `pal.drawText` keeps its signature.
- [ ] **Step 3: Run direct cell consumers.**

```sh
cp sf/src/std_gfx.zig sf/src/std_gfx_pal.zig /tmp/seed151_build/lib/
ROOT="$PWD" ZIG=/tmp/seed151_build/zig1_5_clean OUT=/tmp/stdpaint_t3 sh examples/z98/gfx_demo/tests/tier_gfx.sh
ROOT="$PWD" ZIG=/tmp/seed151_build/zig1_5_clean OUT=/tmp/stdpaint_t3 sh examples/z98/z9edit/tests/tier_edit.sh
ROOT="$PWD" ZIG=/tmp/seed151_build/zig1_5_clean OUT=/tmp/stdpaint_t3 sh examples/z98/z9edit/tests/tier_edit_gui.sh
```

Expected: all PASS; normal `--text-test` counters 1/1/0/0; forced fallback
counters 0/0/80; grid identity; lexer md5 `dcc81009e9a36c86e4d90e104c439871`;
save bytes `974243c97df614039f01da3b86c67b3c`; asserted theme cells unchanged.
Full Wine screenshot differences from the old color-atlas AA path are accepted
per IR1 and are not a gate; operator Win98 hardware sign-off remains required.
- [ ] **Step 4: Commit.**

```bash
git add sf/src/std_gfx_pal.zig examples/z98/gfx_demo/main.zig examples/z98/gfx_demo/tests/tier_gfx.sh
git commit -m "perf(std): run-based cell text"
```

---

### Task 4: px glyph run, present union, DD-vs-GDI

Audit ranks 5–7.

**Files:**
- Modify: `sf/src/std_gfx_px_core.zig` (glyph run, coalesce, counters)
- Modify: `sf/src/std_gfx_px.zig` (present union, fallback predicate, logs)
- Modify: `sf/src/std_gfx_pal.zig` (present helper if required)
- Test: UnderSanded `px_core_test`, `art_test`, `perf_test`, `px_test`.

**Interfaces:**
- Consumes: spec §10.2–§10.3 frozen `PxRect`, `GlyphFont`, glyph-run,
  `pxCoreCoalesceRects`, `gfxPxPresentRects`, format-gated present predicate,
  log line.
- Produces: one run call per text row; one present per merged rect; DD only for
  a 565 primary, GDI for non-565, with real-failure GDI fallback for 565.

- [ ] **Step 1: Add tests** for glyph-run byte-equivalence (all ASCII, clipped
  offsets, solid/transparent), blank-glyph skip, the §10.6 glyph counter
  examples, and the exact `pxCoreCoalesceRects` cases. Do not change app call
  sites in this task.
- [ ] **Step 2: Implement** the core glyph-run, pure coalesce, wrapper
  `gfxPxGlyphRun*`/`gfxPxPresentRects`, format-gated bind/restore (DD only for
  a 565 primary; GDI for non-565), the bind-time backend log, and the one-time
  `gfxPx: backend=gdi` transition log for a real 565 DD failure. Keep
  `gfxPxPresent` and all old APIs.
- [ ] **Step 3: Run direct px tests.**

```sh
ZIG=/tmp/seed151_build/zig1_5_clean
OUT=/tmp/stdpaint_t4
mkdir -p "$OUT/px_core" "$OUT/art" "$OUT/perf" "$OUT/px"
"$ZIG" -fsafe -W -osl -I sf/src --output-dir "$OUT/px_core" examples/z98/undersanded/tests/px_core_test.zig
sh "$OUT/px_core/build_target.sh" linux "$OUT/px_core/px_core_test"
"$OUT/px_core/px_core_test"
"$ZIG" -fsafe -W -osl -I sf/src --output-dir "$OUT/art" examples/z98/undersanded/tests/art_test.zig
sh "$OUT/art/build_target.sh" linux "$OUT/art/art_test"
"$OUT/art/art_test"
"$ZIG" -fsafe -W -osl -I sf/src --output-dir "$OUT/perf" examples/z98/undersanded/tests/perf_test.zig
sh "$OUT/perf/build_target.sh" linux "$OUT/perf/perf_test"
"$OUT/perf/perf_test"
"$ZIG" -fsafe -W -osl -I sf/src --output-dir "$OUT/px" examples/z98/undersanded/tests/px_test.zig
sh "$OUT/px/build_target.sh" linux "$OUT/px/px_test"
"$OUT/px/px_test"
```

Expected: all PASS; art checksum `0x8e103355`; perf shape
`perf frames=4 p50=2ms p95=4ms p99=4ms`; §10.6 counters. Format-gated evidence
by inspection: a 565 primary binds `gfxPx: backend=ddraw`, a non-565 primary
binds `gfxPx: backend=gdi` and uses the 32bpp BGRX GDI present
(`SetDIBitsToDevice`, `StretchDIBits` fallback), and a real 565 DD failure still
logs the one-time transition. Host has no 555/24/32 primary, so this is
operator-hardware evidence, not a host gate.
- [ ] **Step 4: Commit.**

```bash
git add sf/src/std_gfx_px_core.zig sf/src/std_gfx_px.zig sf/src/std_gfx_pal.zig examples/z98/undersanded/tests/px_core_test.zig
git commit -m "perf(std): px glyph runs and present policy"
```

---

### Task 5: Direct-consumer API adoption

**Files:**
- Modify: `examples/z98/undersanded/render_art.zig` (glyph-run call sites)
- Modify: `examples/z98/undersanded/frame_gfx.zig` (present-union call site)
- Modify: `examples/z98/undersanded/tests/art_test.zig` (`renderPage` run-count
  assertions)
- Modify: `examples/z98/z9edit/{main.zig,ui.zig}` only if required by a changed
  stdlib API.
- No app optimization.

**Interfaces:**
- Consumes: Tasks 1–4 APIs.
- Produces: consumers keep current behavior and goldens using the new calls.

- [ ] **Step 1: Replace only call sites.** `drawRunOpaque`/`drawRunTransparent`
  call `pxCoreGlyphRun`/`pxCoreGlyphRunT` with the frozen `GlyphFont` built from
  `font8x16.GLYPHS`; `frame_gfx` collects the same log-band + dirty rects and
  makes one `gfxPxPresentRects` call. The log band may merge into the union
  (touching-only; present order does not affect pixels). Keep `frame_gfx`'s
  existing `gfxPxNeedsFullRepaint` check and `gfxPxClearFullRepaint` call after
  a full present. Add the `art_test` `renderPage` run-count assertions from
  §10.6. Do not change dirty collection, composition, or paint policy. z9edit
  needs no change unless a signature forces it.
- [ ] **Step 2: Run the full direct-consumer matrix.**

```sh
cp sf/src/std_gfx.zig sf/src/std_gfx_pal.zig /tmp/seed151_build/lib/
ROOT="$PWD" ZIG=/tmp/seed151_build/zig1_5_clean OUT=/tmp/stdpaint_t5 sh examples/z98/gfx_demo/tests/tier_gfx.sh
ROOT="$PWD" ZIG=/tmp/seed151_build/zig1_5_clean OUT=/tmp/stdpaint_t5 sh examples/z98/z9edit/tests/tier_edit.sh
ROOT="$PWD" ZIG=/tmp/seed151_build/zig1_5_clean OUT=/tmp/stdpaint_t5 sh examples/z98/z9edit/tests/tier_edit_gui.sh
ZIG=/tmp/seed151_build/zig1_5_clean
OUT=/tmp/stdpaint_t5
mkdir -p "$OUT/px_core" "$OUT/art" "$OUT/perf" "$OUT/px"
"$ZIG" -fsafe -W -osl -I sf/src --output-dir "$OUT/px_core" examples/z98/undersanded/tests/px_core_test.zig
sh "$OUT/px_core/build_target.sh" linux "$OUT/px_core/px_core_test"
"$OUT/px_core/px_core_test"
"$ZIG" -fsafe -W -osl -I sf/src --output-dir "$OUT/art" examples/z98/undersanded/tests/art_test.zig
sh "$OUT/art/build_target.sh" linux "$OUT/art/art_test"
"$OUT/art/art_test"
"$ZIG" -fsafe -W -osl -I sf/src --output-dir "$OUT/perf" examples/z98/undersanded/tests/perf_test.zig
sh "$OUT/perf/build_target.sh" linux "$OUT/perf/perf_test"
"$OUT/perf/perf_test"
"$ZIG" -fsafe -W -osl -I sf/src --output-dir "$OUT/px" examples/z98/undersanded/tests/px_test.zig
sh "$OUT/px/build_target.sh" linux "$OUT/px/px_test"
"$OUT/px/px_test"
```

Expected: all PASS; §10.6 `renderPage` counters with `glyph_single_calls == 0`;
`art_fight_checksum=0x8e103355`; perf shape unchanged; all cell goldens
unchanged.
- [ ] **Step 3: Commit.**

```bash
git add examples/z98/z9edit examples/z98/undersanded
git commit -m "refactor(examples): adopt stdlib paint APIs"
```

---

### Task 6: Direct-consumer runner + app performance tracking

**Files:**
- Create: `scripts/stdlib/run_gfx_consumers.sh`
- Modify: `docs/superpowers/plans/2026-11-17-example-performance-program.md`
- Modify: `examples/z98/undersanded/NOTES.md`

**Interfaces:**
- Produces: one FAST command for direct stdlib consumers (with `-I sf/src`);
  UnderSanded app-perf tracking entries in the existing performance program (no
  app optimization).

- [ ] **Step 1: Add `scripts/stdlib/run_gfx_consumers.sh`.** Contract: `ZIG`
  and `OUT` are required env vars (no other env); the script resolves the repo
  root from its own path, `cd`s there, runs only the Task 5 cell/px consumers
  with `-I sf/src` on the native drivers, and fails on any `FAIL -` or nonzero
  consumer exit. It performs the standard pre-cell-test lib refresh (copy the
  changed `sf/src/std_gfx*.zig` files into `<exe_dir>/lib/`) and exports
  `ROOT` as the resolved repo root for the cell tiers, so a `/tmp` invocation
  still builds the worktree sources.
- [ ] **Step 2: Run it from repo root and `/tmp`; Expected: PASS both.**

```sh
# from repo root
ROOT="$PWD" ZIG=/tmp/seed151_build/zig1_5_clean OUT=/tmp/stdpaint_t6 sh scripts/stdlib/run_gfx_consumers.sh

# from /tmp (absolute script path; the script resolves repo root itself)
cd /tmp
ZIG=/tmp/seed151_build/zig1_5_clean OUT=/tmp/stdpaint_t6 sh /workspace/znineeight/.worktrees/stdlib-paint-present/scripts/stdlib/run_gfx_consumers.sh
```
- [ ] **Step 3: Add UnderSanded paint/present tracking to the existing
  performance program** (baseline fields, operator metrics, separate from this
  stdlib plan). Do not add app optimization tasks here.
- [ ] **Step 4: Commit.**

```bash
git add scripts/stdlib/run_gfx_consumers.sh \
  docs/superpowers/plans/2026-11-17-example-performance-program.md \
  examples/z98/undersanded/NOTES.md
git commit -m "test(stdlib): direct consumer runner + app perf tracking"
```

---

### Task 7: Closeout — full stdlib gate + seed rotation

**Files:**
- Modify: `scripts/seed/archive_seed.sh` (package every current `sf/src/std*.zig` dynamically; commit this fix first)
- Modify: `release/seed/zig1-seed.tgz`, `release/seed/zig1_seed_w9.zip`, `release/seed/CHANGELOG.md`
- Modify: `README.md`, `docs/sf/QUICK_REF.md` current-seed records
- Modify: `examples/z98/undersanded/NOTES.md`

**Interfaces:**
- Consumes: Tasks 1–6; current `sf/src` library.
- Produces: full stdlib gate evidence and a rotated seed carrying the current `lib/`.

- [ ] **Step 1: Build the seed-test compiler.**
```bash
bash scripts/seed/build_from_seed.sh release/seed/zig1-seed.tgz /tmp/stdpaint_close
cp sf/src/std_*.zig /tmp/stdpaint_close/lib/
```
Record hop1/hop2 and fixed point.
- [ ] **Step 2: Run the full standard-library gate.**
```bash
bash scripts/stdlib/verify_stdlib.sh /tmp/stdpaint_close/zig1_5_clean
```
Expected: `STDLIB GATE OK`.
- [ ] **Step 3: Run the direct-consumer runner once more.** Expected: PASS.

```sh
ROOT="$PWD" ZIG=/tmp/stdpaint_close/zig1_5_clean OUT=/tmp/stdpaint_t7 sh scripts/stdlib/run_gfx_consumers.sh
```
The runner performs the standard pre-cell-test lib refresh from `sf/src/` before
running the cell tiers; `ROOT="$PWD"` keeps worktree runs from building the
primary checkout.
- [ ] **Step 4: Rotate the seed.**

`scripts/seed/archive_seed.sh` was amended (Task 7 operator ruling) to package
every current `sf/src/std*.zig` dynamically in `LC_ALL=C` sorted order instead
of the stale 65-name hard-coded list. The archive `lib/` therefore carries 69
files (`std.zig` + 68 `std_*.zig`), including the previously omitted
`std_audio.zig`, `std_audio_core.zig`, `std_gfx_px.zig`, and
`std_gfx_px_core.zig`. Commit the script fix first (`fix(seed): package current
std set`), then rotate:

```bash
bash scripts/seed/archive_seed.sh /tmp/stdpaint_close/zig1_5_clean /tmp/stdpaint_close/gen \
  release/seed/zig1-seed.tgz --update-changelog \
  --win9x-zip release/seed/zig1_seed_w9.zip
```
Record archive md5, zip md5, gen counts, lib manifest md5, fixed point.

Verify the rotated seed's `lib/` actually carries the updated stdlib:

```sh
rm -rf /tmp/stdpaint_seedcheck && mkdir -p /tmp/stdpaint_seedcheck
tar -xzf release/seed/zig1-seed.tgz -C /tmp/stdpaint_seedcheck \
  zig1-seed/lib/std_gfx.zig zig1-seed/lib/std_gfx_pal.zig \
  zig1-seed/lib/std_gfx_px.zig zig1-seed/lib/std_gfx_px_core.zig
for f in std_gfx.zig std_gfx_pal.zig std_gfx_px.zig std_gfx_px_core.zig; do
  cmp "sf/src/$f" "/tmp/stdpaint_seedcheck/zig1-seed/lib/$f" || exit 1
done
md5sum sf/src/std_gfx.zig sf/src/std_gfx_pal.zig sf/src/std_gfx_px.zig sf/src/std_gfx_px_core.zig
```

All four in-archive files must be byte-identical to `sf/src/`; absent files
fail the check. Also verify the archive and Win9x zip `lib/` each contain
exactly the current `sf/src/std*.zig` set (69 files) and that all 69 are
byte-identical, including `std_audio.zig` and `std_audio_core.zig`.
- [ ] **Step 5: Update seed records** (CHANGELOG, README, QUICK_REF, NOTES) with exact md5s and the reason `stdlib paint/present`. If the fixed point did not move, state that explicitly.
- [ ] **Step 6: Commit + STOP-present for operator sign-off.** The sign-off
  includes the operator Win98 hardware check of the non-AA `SYSTEM_FIXED_FONT`
  text target; Wine full-screenshot AA differences are recorded as accepted
  (IR1) and are not a gate.

```bash
git add release/seed/zig1-seed.tgz release/seed/zig1_seed_w9.zip \
  release/seed/CHANGELOG.md README.md docs/sf/QUICK_REF.md \
  examples/z98/undersanded/NOTES.md \
  docs/superpowers/plans/2026-12-01-z98-stdlib-paint-present-plan.md \
  docs/superpowers/specs/2026-12-01-z98-stdlib-paint-present-design.md
git commit -m "chore(seed): rotate stdlib paint/present"
```

**Gate:** direct consumers green; full `STDLIB GATE OK`; seed archive/zip/lib records consistent; no app optimization; no push.
