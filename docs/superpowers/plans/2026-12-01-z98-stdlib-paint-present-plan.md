# Z98 stdlib paint/present performance Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Fix the shared Z98 cell/px paint and present hot paths without optimizing consumer app logic.

**Architecture:** Standalone stdlib plan. Task 0.1 measures and ranks era-correct techniques. Task 0.2 freezes the API/refactor and may reorder later tasks. Implementation then fixes cell text/present/clear, px fill/blit/glyph/present/backend policy, and adapter-only consumer call sites. Closeout runs the full stdlib gate and rotates the seed.

**Tech Stack:** Z98 `sf/src/std_gfx*`, Windows GDI, DirectDraw7 windowed 16bpp, native Z98 test drivers, z9edit and UnderSanded direct-consumer tiers, seed/archive scripts.

**Spec:** `docs/superpowers/specs/2026-12-01-z98-stdlib-paint-present-design.md`

## Global Constraints

- **Stdlib scope only.** No app-level optimization: no z9edit line-dirty/repaint work; no UnderSanded composition/present scheduling/log-band work.
- **Direct-consumer testing only during implementation.** Cell: `gfx_demo/tests/tier_gfx.sh`, `z9edit/tests/tier_edit.sh`, `z9edit/tests/tier_edit_gui.sh`. px: UnderSanded `px_core_test`, `art_test`, `perf_test`, `px_test`. Do not run `TIER_M1`–`TIER_M15` during implementation.
- **Closeout only:** full `scripts/stdlib/verify_stdlib.sh` and seed rotation.
- **Byte-identical:** z9edit save bytes/theme pixels/lexer md5, UnderSanded art/page checksums, terminal dumps, `gfxDumpGrid`.
- **No behavioral changes** to save, RNG, phase, gameplay, content, audio data, or compiler/emitter output.
- **Hardware evidence:** operator P4/Win98 is authoritative for latency/backend. Wine/Xvfb is evidence only.
- **Branch policy:** standalone branch from `zig1_start` at `de2efc98` (M16 partial merge); final integration is `git switch zig1_start && git merge --no-ff <branch>`. Never push.
- **No new Python/converter tooling.** Edit/fastedit only; no sed/awk rewrites.

## Review Focus

- Cell text raster drift: direct GDI text may not match the atlas pixel-for-pixel; z9edit theme goldens must stay exact.
- Present-skip stale window: skipping a clean frame must still force present after focus, resize, occlusion, restore, or first draw.
- Span-write corruption: aligned/unaligned `u32` pair writes must preserve 565 little-endian bytes, clipping, pitch, and key transparency.
- Glyph-run checksum drift: two-pass shadow/foreground order and blank-glyph handling must preserve UnderSanded art checksums.
- DD-vs-GDI transition: a non-565 primary must not silently fall into per-pixel GDI conversion; a real DD failure must still fall back.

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
- [ ] **Step 5: Commit.**

```bash
git add docs/superpowers/specs/2026-12-01-z98-stdlib-paint-present-design.md \
  docs/superpowers/plans/2026-12-01-z98-stdlib-paint-present-plan.md \
  examples/z98/undersanded/NOTES.md
git commit -m "docs(stdlib): paint/present API gate"
```

---

### Task 1: Cell run-based text

**Files:**
- Modify: `sf/src/std_gfx_pal.zig` (`drawText`)
- Modify: `sf/src/std_gfx.zig` only if run plumbing is required.
- Test: direct consumers below.

**Interfaces:**
- Consumes: Task 0.2 frozen text primitive.
- Produces: one run draw per text run; no per-glyph GDI calls in the chosen path.

- [ ] **Step 1: Add a focused test or probe** that counts cell text work for a known z9edit frame and pins the expected run count. If a native counter is impossible, pin it in the direct tier output.
- [ ] **Step 2: Run it and record the current red/high count.**
- [ ] **Step 3: Implement the Task 0.2 text primitive** (direct run `TextOutA`/`ExtTextOutA`, or atlas-backed run) preserving fg/bg pixels and the existing fallback.
- [ ] **Step 4: Run direct cell consumers.**

```bash
ZIG=/tmp/seed151_build/zig1_5_clean OUT=/tmp/stdpaint_t1 sh examples/z98/gfx_demo/tests/tier_gfx.sh
ZIG=/tmp/seed151_build/zig1_5_clean OUT=/tmp/stdpaint_t1 sh examples/z98/z9edit/tests/tier_edit.sh
ZIG=/tmp/seed151_build/zig1_5_clean OUT=/tmp/stdpaint_t1 sh examples/z98/z9edit/tests/tier_edit_gui.sh
```

Expected: all PASS; lexer md5 unchanged; theme/save goldens unchanged.
- [ ] **Step 5: Commit.**

```bash
git add sf/src/std_gfx.zig sf/src/std_gfx_pal.zig
git commit -m "perf(std): run-based cell text"
```

---

### Task 2: Cell present and clear cost

**Files:**
- Modify: `sf/src/std_gfx.zig` (`gfxBeginFrame`, `gfxEndFrame`, `gfxClear`, `gfxFillRect`)
- Modify: `sf/src/std_gfx_pal.zig` (`fillRect`, `endFrame`) as required by 0.2.
- Test: direct cell consumers.

**Interfaces:**
- Consumes: Task 0.2 forced-present rule.
- Produces: clean-frame present skip; clear bounded to `cols*rows`; single fill when `fg == bg`.

- [ ] **Step 1: Add/record a direct test that proves a clean z9edit frame does not present and a dirty frame does.**
- [ ] **Step 2: Implement frame-dirty tracking and the 0.2 force-present path.**
- [ ] **Step 3: Fix clear/fill bounds and same-color border waste.**
- [ ] **Step 4: Run direct cell consumers** with the Task 1 commands. Expected: PASS, save/theme goldens unchanged.
- [ ] **Step 5: Commit.**

```bash
git add sf/src/std_gfx.zig sf/src/std_gfx_pal.zig
git commit -m "perf(std): cell present and clear fast path"
```

---

### Task 3: px row/span fill and blit

**Files:**
- Modify: `sf/src/std_gfx_px_core.zig`
- Test: UnderSanded `px_core_test`, `art_test`.

**Interfaces:**
- Produces: `pxCoreFill` and `pxCoreBlitPart` fast paths; optional internal span helpers frozen by 0.2.

- [ ] **Step 1: Add/record a test that exercises unaligned spans, left/right clipping, pitch > width*2, keyed transparency, and LUT mapping.**
- [ ] **Step 2: Implement row/span fill and opaque/keyed blit fast paths** without changing output bytes.
- [ ] **Step 3: Run direct px tests.**

```bash
ZIG=/tmp/seed151_build/zig1_5_clean
OUT=/tmp/stdpaint_t3
"$ZIG" -fsafe -W -osl --output-dir "$OUT/px_core" examples/z98/undersanded/tests/px_core_test.zig
sh "$OUT/px_core/build_target.sh" linux "$OUT/px_core/px_core_test"
"$OUT/px_core/px_core_test"
"$ZIG" -fsafe -W -osl --output-dir "$OUT/art" examples/z98/undersanded/tests/art_test.zig
sh "$OUT/art/build_target.sh" linux "$OUT/art/art_test"
"$OUT/art/art_test"
```

Expected: PASS; art checksum unchanged.
- [ ] **Step 4: Commit.**

```bash
git add sf/src/std_gfx_px_core.zig
git commit -m "perf(std): px span fill and blit"
```

---

### Task 4: px glyph run, present union, DD-vs-GDI

**Files:**
- Modify: `sf/src/std_gfx_px_core.zig` (glyph-run primitive)
- Modify: `sf/src/std_gfx_px.zig` (present API, fallback policy)
- Modify: `sf/src/std_gfx_pal.zig` (present/fallback helper as required)
- Test: UnderSanded `art_test`, `perf_test`, `px_test`.

**Interfaces:**
- Consumes: Task 0.2 frozen glyph-run and present-rect signatures.
- Produces: one run call per text row; one present call per damage union; DD-first fallback policy.

- [ ] **Step 1: Add/record tests for run clipping, blank glyphs, two-pass shadow order, dirty-rect union, and non-565 backend selection.**
- [ ] **Step 2: Implement the glyph-run primitive and route direct consumers through it only where API adoption requires.**
- [ ] **Step 3: Implement present union and DD-first/GDI-on-failure policy.**
- [ ] **Step 4: Run direct px tests** with Task 3 commands plus `perf_test` and `px_test`; Expected: PASS; art checksum unchanged.
- [ ] **Step 5: Commit.**

```bash
git add sf/src/std_gfx_px_core.zig sf/src/std_gfx_px.zig sf/src/std_gfx_pal.zig
git commit -m "perf(std): px glyph runs and present policy"
```

---

### Task 5: Direct-consumer API adoption

**Files:**
- Modify: `examples/z98/z9edit/{main.zig,ui.zig}` only if required by a changed stdlib API.
- Modify: `examples/z98/undersanded/{render_art.zig,frame_gfx.zig}` only if required by a changed stdlib API.
- No app optimization.

**Interfaces:**
- Consumes: Tasks 1–4 APIs.
- Produces: consumers keep their current behavior and goldens using the new stdlib calls.

- [ ] **Step 1: Replace old call sites with the frozen APIs; do not change scheduling, composition, or paint policy.**
- [ ] **Step 2: Run direct consumer matrix.** Cell tiers plus UnderSanded `px_core_test`, `art_test`, `perf_test`, `px_test`. Expected: PASS; all goldens byte-identical.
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
- Produces: one FAST command for direct stdlib consumers; UnderSanded app-perf tracking entries in the existing performance program (no app optimization).

- [ ] **Step 1: Add `scripts/stdlib/run_gfx_consumers.sh`** that runs only the direct cell/px consumers with `ZIG`/`OUT` and fails on any `FAIL -`.
- [ ] **Step 2: Run it from repo root and `/tmp`; Expected: PASS both.
- [ ] **Step 3: Add UnderSanded paint/present tracking to the existing performance program** (baseline fields, operator metrics, separate from this stdlib plan). Do not add app optimization tasks here.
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
- [ ] **Step 3: Run the direct-consumer runner once more** (`scripts/stdlib/run_gfx_consumers.sh`). Expected: PASS.
- [ ] **Step 4: Rotate the seed.**
```bash
bash scripts/seed/archive_seed.sh /tmp/stdpaint_close/zig1_5_clean /tmp/stdpaint_close/gen \
  release/seed/zig1-seed.tgz --update-changelog \
  --win9x-zip release/seed/zig1_seed_w9.zip
```
Record archive md5, zip md5, gen counts, lib manifest md5, fixed point.
- [ ] **Step 5: Update seed records** (CHANGELOG, README, QUICK_REF, NOTES) with exact md5s and the reason `stdlib paint/present`. If the fixed point did not move, state that explicitly.
- [ ] **Step 6: Commit + STOP-present for operator sign-off.**

```bash
git add release/seed/zig1-seed.tgz release/seed/zig1_seed_w9.zip \
  release/seed/CHANGELOG.md README.md docs/sf/QUICK_REF.md \
  examples/z98/undersanded/NOTES.md
git commit -m "chore(seed): rotate stdlib paint/present"
```

**Gate:** direct consumers green; full `STDLIB GATE OK`; seed archive/zip/lib records consistent; no app optimization; no push.
