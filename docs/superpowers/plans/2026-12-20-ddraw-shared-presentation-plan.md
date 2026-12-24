# Shared Presentation Substrate (DDraw) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Move all GUI/TUI/gfx consumers onto one shared retained cell/pixel presentation substrate (CPU first, direct migration), freeze a seed, STOP for operator Win98/Pentium 4/DirectDraw7 measurements, then add the conditional D3D7 presenter.

**Architecture:** Approach A — extract and reuse. Pure `std_cell` retained cell surface and `std_present` presenter/contract helpers; `std_ui` adds a shared draw path over `std_cell`; `std_gfx` stays window/event/theme/bridge plus compatibility and gains the shared cell presenter/glyph cache; `std_gfx_px` evolves into the shared pixel presenter (565 plus additive RGB32/scaled CPU path for `z9gb`); every consumer migrates directly. A hard STOP after the frozen shared-phase seed gates all D3D7 work.

**Tech Stack:** Z98 stdlib/app code (`sf/src/std_*.zig`, `examples/z98/`), C89/Win9x no-CRT cross gates, stdlib fixtures (`repro/mi_matrix/stdlib_*_xmod`), app tiers (`examples/z98/*/tests/tier_*.sh`), Win98/Pentium 4/DirectDraw7 operator measurements.

**Spec:** `docs/superpowers/specs/2026-12-20-ddraw-shared-presentation-design.md` (reads `examples/DDraw.txt`).

## Global Constraints

- Target hardware for STOP/D3D7: Windows 98, Pentium 4, DirectDraw7.
- Direct migration of all current gfx consumers; no consumer left on bespoke paint loops. Capture-only `std_gdi_capture` consumers (`z98wall`, `z98shot`, `pixel_source_win`) are not presentation layers.
- Keep existing observable behavior/goldens/token dumps/screenshots/input/theme/clipboard semantics identical unless explicitly approved in a task. No silent fixture/gate/seed rebaseline.
- Preserve public `std_ui.Ui` fields/semantics (`front/back/widgets/states/dirty_all/cols/rows`), `std_gfx` open/event/theme/clipboard/dump/test hooks, `std_gfx_px` APIs, and stubs. Legacy `UiBackend` path and `gfxScroll` behavior (including `false` on DD7) stay compatible.
- Process shape is one cell `Gfx` plus one pixel `Gfx` (standalone/attached); no arbitrary-N window API. Glyph cache is cell-`Gfx`-owned, lazy 4 MiB `std_gpa.Gpa` allocation (512-byte precomposed 32bpp BGRX entries plus lazy tag state under same owner), freed on close; key uses resolved palette indices; fallback when allocation fails/metrics >8x16 or `Z98_GFX_NO_GLYPH_CACHE=1`.
- Source rules: C89/Win9x/no-CRT, no threads, no generics/tagged-union payload stores, fixed/caller-owned or arena/GPA allocation, no new Win32 owner violations. Use `fastedit` after immediate read for source edits; stage only task files; commit per task.
- **Stdlib test compiler refresh:** after every stdlib edit, build a scratch compiler from the seed archive with current repo `lib/` (`bash scripts/seed/build_from_seed.sh release/seed/zig1-seed.tgz /tmp/ddraw_seed`) and run fixtures/tiers with `/tmp/ddraw_seed/zig1_5_clean`; never use a stale v183 `lib/`.
- Seed: baseline v183. Rotate **seed v184** after Phase C/M before STOP. Rotate **seed v185** in D5 because D3D7 changes frozen stdlib (cancelled if STOP rejects). Task D6 stdlib compatibility changes are folded into the uncommitted v185 rotation in place before D5 final validation (no v186); seed v185 is committed only after D5 target validation passes. Fixed point must stay `f6f7fc8adecc6c38802e2acfa04000aa` unless operator-approved compiler change says otherwise.
- §11 gate counts: after C1 add `std_cell` → `131/130/17/113/95/17/1`; after C2 add `std_present` → `132/131/17/114/96/17/1`; after D1 add `std_gfx_d3d7_pal` → `133/132/17/115/96/18/1`.
- New/updated stdlib fixtures need locally authored `README.md` provenance and intentional `scripts/stdlib/expected_dirs.txt` updates. New `std_gfx_d3d7_pal` also requires `stdlib_present_d3d7_xmod` pure fixture; platform leaf is covered by alignment hardware harness/import gate.
- Presenter chain before D3D7: cell memory/headless, glyph/CPU (DD7 software-blit + GDI fallback); pixel memory/565/RGB32/GDI/DD7-software. After D3D7: D3D7 -> glyph/CPU -> GDI -> memory. Fallback transparent; apps may query info/caps/stats but must not require hardware features. Preserve `Z98_GFX_SOFTWARE=1`, `Z98_GFX_FORCE_DDRAW=1`, and `Z98_GFX_FORCE_TEXT_FALLBACK=1` behavior/test hooks; `Z98_GFX_PRESENTER=auto|gdi|glyph|memory|d3d7` for tests. Existing `std_ui` retains `ch=0` blank/zero/scroll semantics and semantic-token front buffers; blank `' '` convention belongs to new `std_cell` APIs/direct apps.
- Measurement: schema v2 TSV from `present_metrics`; baseline and post-migration captured per app; no hidden memory ceiling; operator judges at STOP. Missing/failed target evidence or missing STOP approval = STOP-present.
- D3D7 thresholds depend on `docs/development/ddraw-stop-review.md`; missing/rejected values are STOP-present. Operator Win98/P4/DD7 D3D7 hardware validation is deferred to D5 single final matrix (operator ruling 2026-12-22, Option B); D1-D4 commit on host/headless/forced-fallback checks.
- Any API/ownership/scope contradiction, missed consumer, unexpected gate/pin/seed movement, or unavailable stop evidence = **STOP-present**; do not improvise.

## Review Focus

1. **No missed consumers/direct paint escapes:** every `std_gfx`/`std_ui`/`std_gfx_px`/`std_ddraw` consumer migrated or explicitly capture-only; grep proves no direct backend draws/glyph raster/app scroll after its task.
2. **Retained-surface/scroll correctness:** single-owner scroll (`surfaceScroll` arrays only; `gfxScrollCells` backend+array once), overlays/gutter/popups equal full repaint after theme/resize/focus/lost/fallback; no double-shift/stale pixels.
3. **Compatibility/goldens/hooks:** `std_ui` fields/dumps, `std_gfx` dumps/GfxWork mirror mapping, `std_gfx_px` attach/restore/damage/RGB32 scaling, and all app goldens stay byte-identical (gfx_demo work assertions explicitly updated to shared mapping; grid golden unchanged).
4. **Memory/fallback/gates:** glyph-cache owner/lifetime/key/failure fallback, hybrid/popup lifetimes, Win9x import/RSS/BSS, C89/pedantic/warn-clean, refreshed scratch compiler libs, valid fixture/tier commands.
5. **STOP/D3D7 honesty:** schema-v2 baseline/shared packages with checksums and all listed apps; no D3D7 edits before STOP PROCEED; D3D7 hardware alignment deferred to D5 single final matrix (operator ruling 2026-12-22, Option B); atlas/alpha/pixel alignment/scroll copy/lost-device/fallback/scaling evidenced on Win98/P4/DD7 at D5.

---

## Phase E — Evaluation and baseline

### Task E1: Migration evaluation and blast-radius lock

**Files:**
- Create: `docs/development/ddraw-migration-evaluation.md`
- Read: spec, `examples/DDraw.txt`, all `examples/z98/` gfx/ui consumers, `sf/src/std_ui.zig`, `std_gfx*.zig`, `std_gfx_px*.zig`, `std_ddraw*.zig`, `std_resident_pal.zig`, `scripts/stdlib/run_gfx_consumers.sh`, test tiers/gates.

**Interfaces:**
- Consumes: current tree at `19af51e0` / seed v183; spec §6.4 consumer list.
- Produces: tracked evaluation report with consumer matrix, call-site blast-radius map, migration waves, golden/test matrix, schema-v2 metric protocol/per-app commands, baseline/shared package layout, risk register, STOP conditions.

- [ ] **Step 1:** Run symbol/import inventory over `examples/z98`, `sf/src`, `scripts`, fixtures for `std_gfx`, `std_ui`, `std_gfx_px`, `std_ddraw`, `ui_gfx`, `gfxDrawText`, `gfxFillRect`, `gfxClear`, `gfxPx*`, `gfxNativeState`, `std_resident` popup. Classify cell/std_ui, direct-cell, pixel, hybrid, capture-only, test/stub; include `pixel_source_win`.
- [ ] **Step 2:** Record exact files/call sites, current tests/tiers/goldens, public fields/test hooks, and migration wave for: z9edit, gfx_demo, qrtool, ui_gfx/ui_app, z98irc, z98gem, z98dav, z98feed, z98epub, z98print, z98view, undersanded, z9gb, std_resident_pal/z98clip/z98drop/z98res, backend fixtures, common tests/stubs. State capture-only exclusions.
- [ ] **Step 3:** Define measurement protocol exacts: schema-v2 TSV fields/scenarios (`cell_typing`, `cell_mouse_move`, `cell_scroll`, `cell_full`, `cell_theme`, `cell_idle`, `pixel_pan`, `pixel_scale`), windowed vs headless rules, per-app harness commands (z9edit, gfx_demo, z98view, undersanded, z9gb + kit), baseline/shared executable package directories/manifests, visual/golden checks, memory reporting (arena+GPA/BSS/RSS notes), operator STOP review template.
- [ ] **Step 4:** Verify report covers every directory hit by Step 1 (small shell assertion comparing grep output to report rows) and required risk/hard-stop/stop sections. `git diff --check`.
- [ ] **Step 5:** Commit: `docs: add DDraw migration evaluation and blast-radius report`.

### Task E2: Present metrics harness schema v2 and benchmark baseline

**Files:**
- Create: `examples/z98/common/present_metrics.zig`, `examples/z98/present_bench/main.zig`, `examples/z98/present_bench/README.md`, `examples/z98/present_bench/tests/present_bench_test.zig`, `scripts/stdlib/run_present_metrics.sh`, `docs/development/ddraw-migration-baseline.md`
- Reuse: `std_time.highRes/highResFreq`, `std_gfx.gfxTestWork/gfxTestWorkReset`, `std_gfx.gfxOpenMemory/gfxOpen`, `std_gfx_px.gfxPxOpenMemory/gfxPxOpen`, local `std_gpa.Gpa` + `std_gpa.gpaStats` where heap is measured.

**Interfaces:**
- Consumes: legacy `std_gfx`/`std_gfx_px` paths; no shared-surface code yet.
- Produces: schema v2 `Sample { mode, scenario, app, hardware, presenter, fallback, cells, runs, presents, skips, glyph_blits, glyph_hits, glyph_misses, fills, scroll_us, paint_us, present_us, total_us, mem_bytes }`; `formatLine`/`parseLine`; TSV exact header `PRESENT_METRIC\tversion=2\tmode=...\tscenario=...\tapp=...\thardware=...\tpresenter=...\tfallback=...\tcells=...\truns=...\tpresents=...\tskips=...\tglyph_blits=...\tglyph_hits=...\tglyph_misses=...\tfills=...\tscroll_us=...\tpaint_us=...\tpresent_us=...\ttotal_us=...\tmem_bytes=...`; scenarios exact order `cell_typing|cell_mouse_move|cell_scroll|cell_full|cell_theme|cell_idle|pixel_pan|pixel_scale|all`; `present_bench` flags `--mode legacy|shared`, `--scenario`, `--frames N`, `--headless`, `--windowed`, `--verify`, `--presenter`; shared mode returns not-implemented until C6. Windowed mode measures real present path when display/backend exists; headless uses memory for deterministic count/hash tests.

- [ ] **Step 1:** Write pure tests for exact v2 line format/parse roundtrip, malformed rejection, all scenario names/order, deterministic scenario outputs/hashes, non-vacuous counts, idle 0 presents.
- [ ] **Step 2:** Implement `present_metrics.zig` and legacy bench scenarios using production legacy APIs; cell typing/mouse-move/scroll/full/theme/idle and pixel pan/scale; windowed vs headless paths honest (no fake presenter/fallback values). Report `presenter`/`fallback`/glyph stats from existing hooks or documented legacy defaults when unavailable.
- [ ] **Step 3:** Implement `scripts/stdlib/run_present_metrics.sh` (`ZIG=... OUT=... bash scripts/stdlib/run_present_metrics.sh legacy [--windowed|--headless]`; host build/run + cross-Win9x build via existing `cross_nocrt.sh` pattern and `check_win9x_imports.sh`). Run host scenarios, cross build/import gate.
- [ ] **Step 4:** Save baseline Win98 exe + `manifest.txt` (sha256 + exact run commands) under ignored `lin_bin/ddraw_stop/baseline/`; record host baseline metrics and operator run commands/scenario list in `docs/development/ddraw-migration-baseline.md`. Do not claim hardware numbers until operator runs it.
- [ ] **Step 5:** `git diff --check`; commit: `feat(common): add presentation metrics and baseline benchmark`.

### Task E3: Per-app STOP measurement hooks and baseline package

**Files:**
- Modify: `examples/z98/z9edit/tests/z9edit_harness.zig`, `examples/z98/gfx_demo/main.zig`, `examples/z98/z98view/main.zig`, `examples/z98/undersanded/main.zig`, `examples/z98/z9gb/main.zig`, `examples/z98/present_bench/main.zig` as needed
- Create: `scripts/win32_cross/prepare_ddraw_stop_package.sh`
- Test: existing tiers + new `--present-bench` modes; package manifest verification.

**Interfaces:**
- Consumes: `present_metrics` schema v2; production render paths of each app.
- Produces: each listed app/harness supports deterministic scripted `--present-bench` run emitting schema-v2 lines from its production presentation path (z9edit typing/mouse/scroll/theme/idle; gfx_demo full/idle; z98view pan/scale; undersanded cell+art frame/dirty/full; z9gb scale 1..4). `prepare_ddraw_stop_package.sh <baseline|shared> <zig1> <out_dir>` cross-builds these apps + `present_bench` + kit (v183 baseline or v184 shared), writes `manifest.txt` with sha256/commands; baseline package saved under `lin_bin/ddraw_stop/baseline/`.

- [ ] **Step 1:** Add RED tests/checks for schema-v2 output from each app bench mode (deterministic scenario names/counts/hashes, non-zero active presents, idle 0, production path only), plus manifest hash/command generation.
- [ ] **Step 2:** Add `--present-bench` modes to the named apps/harnesses using production paint/present code (undersanded uses production `main.zig`/windowed app frame path, not the native memory-only `perf_test.zig`; z9gb/z98view/gfx_demo use production windowed entry paths); avoid duplicating renderers; preserve normal CLI behavior/goldens/tiers. Add package script supporting baseline and shared labels/builds.
- [ ] **Step 3:** Build baseline package (apps, present_bench, kit) with seed v183 into `lin_bin/ddraw_stop/baseline/`; verify manifest hashes and Win9x import gates; run host smoke; update baseline doc with package manifest and exact operator commands. Do not overwrite baseline package after Phase C starts.
- [ ] **Step 4:** `git diff --check`; commit: `test(common): add per-app STOP measurement hooks`.

---

## Phase C — Shared CPU substrate

### Task C1: `std_cell` retained cell surface

**Files:**
- Create: `sf/src/std_cell.zig`; fixtures `repro/mi_matrix/stdlib_cell_{surface,diff,scroll,dumps}_xmod/`; docs `sf/docs/std_lib/cell.md`
- Modify: `scripts/stdlib/expected_dirs.txt`, `scripts/stdlib/check_win32_bindings.sh` (§11 counts `131/130/17/113/95/17/1`).

**Interfaces:**
- Consumes: no platform/widget deps; C89-compatible pure code.
- Produces: `Cell { ch:u8, fg:u8, bg:u8, attr:u8 }`, `Rect`, `Run { x:u16, y:u16, len:u16, fg:u8, bg:u8, attr:u8, cells:[]const Cell }`, `Damage`, `DiffSink { ctx:*void, run_fn: fn(*void,*const Run) bool, rect_fn: fn(*void,*const Rect) bool }`, `Surface { cols:u16, rows:u16, front:[]Cell, back:[]Cell, generation:u32, force_all:bool, force_count:u8, force_rects:[32]Rect }`; `surfaceInit`, `surfaceClear` (blank `ch=' ',fg=0,bg=bg,attr=0`), `surfaceFillRect` (blank `ch=' ',fg=fg,bg=bg,attr=0`), `surfaceDrawText`, `surfaceInvalidate`, `surfaceInvalidateAll`, `surfaceScroll`, `surfaceDiffEmit`, `surfaceDiff`, `surfaceCommit`, `surfaceDumpCells`, `surfaceDumpTokens`.

- [ ] **Step 1:** Write RED fixtures for init bounds/caps, blank-cell values/clipping/sanitization, forced-rect overflow→`force_all`, coalesced runs carrying pointer/len/cells chars, vertical scroll ghost/exposed band, commit clearing damage, exact dumps.
- [ ] **Step 2:** Implement `std_cell.zig`; caller owns buffers, no allocation/globals; `Run.cells` aliases contiguous back-surface row slice; `surfaceScroll` only shifts arrays/marks damage, never touches backend.
- [ ] **Step 3:** Capture fixtures/provenance READMEs; add docs; update fixture pin/gate counts. Build fresh scratch compiler with `build_from_seed.sh` after stdlib edits.
- [ ] **Step 4:** Run targeted fixtures fast/safe with refreshed compiler, crosscheck/warn-clean/check_win32_bindings, `git diff --check`.
- [ ] **Step 5:** Commit: `feat(std): add shared retained cell surface`.

### Task C2: `std_present` presenter contract

**Files:**
- Create: `sf/src/std_present.zig`; fixture `repro/mi_matrix/stdlib_present_contract_xmod/`; docs `sf/docs/std_lib/present.md`
- Modify: `scripts/stdlib/expected_dirs.txt`, `scripts/stdlib/check_win32_bindings.sh` (§11 counts `132/131/17/114/96/17/1`).

**Interfaces:**
- Produces: `PresenterKind`, `PresenterCaps`, `PresenterInfo`, `PresenterStats` fields from spec §6.3, `GLYPH_CACHE_SLOTS=8192`, `GLYPH_ENTRY_BYTES=512`, `GLYPH_CACHE_BYTES=4194304`, `glyphSlot(ch:u8,fg:u8,bg:u8) usize`, `presenterName`, `choosePresenter(preferred, available_mask)` bits `1=memory,2=gdi,4=glyph,8=d3d7`, `PresenterStatsReset`, `CellSink { ctx:*void, scroll_fn: fn(*void,*std_cell.Surface,i32,i32,i32,i32,i32) bool, present_fn: fn(*void,*std_cell.Surface) bool }`.

- [ ] **Step 1:** Write RED fixture for fallback chains/masks, stable names/enums, deterministic glyph slots for palette keys/chars and range, constants, stats reset.
- [ ] **Step 2:** Implement pure `std_present.zig` without platform headers/allocation; document palette-key domain and mask bits.
- [ ] **Step 3:** Fixture/provenance/docs/pin/counts; build refreshed scratch compiler; run targeted fast/safe, crosscheck/warn-clean/bindings, `git diff --check`.
- [ ] **Step 4:** Commit: `feat(std): add shared presenter contract`.

### Task C3: Refactor `std_ui` onto `std_cell` and add shared draw path

**Files:**
- Modify: `sf/src/std_ui.zig`, `sf/docs/std_lib/ui.md`
- Test: `repro/mi_matrix/stdlib_ui_*_xmod/`, `examples/z98/common/tests/ui_gfx_test.zig`, `ui_event_test.zig`, `examples/z98/z98dav/tests/tier_dav.sh`.

**Interfaces:**
- Consumes: `std_cell` helpers/views, `std_present.CellSink`.
- Produces: `pub const Cell = std_cell.Cell;` preserving field layout/struct literals; `Ui.front/back/widgets/states/dirty_all/cols/rows` unchanged and existing `ch=0` blank/zero/exposed-scroll/dump semantics preserved (do not normalize `std_ui` cells to `' '`); additive `uiSurfaceView(ui:*Ui,out:*std_cell.Surface) void`, `uiDrawShared(ui:*Ui,now_ms:u32,sink:*const std_present.CellSink) bool`; legacy `uiDraw`/`UiBackend` path preserved. `uiDrawShared` paints back, handles one queued scroll via `sink.scroll_fn` (no own surface shift; sink does arrays+backend once or invalidates), calls `sink.present_fn(surfaceView)` (semantic-token surface; adapter converts to its palette shadow), then syncs dirty/drawn flags; dump/token output reads same semantic front buffers.

- [ ] **Step 1:** Add focused assertions for unchanged front/back diff runs, scroll ghost/exposed behavior, dirty_all/theme, dumps; add a memory `CellSink` test for `uiDrawShared` (changed runs/scroll single-shift/present/commit/dirty flags).
- [ ] **Step 2:** Replace private diff/scroll/cell/dump helpers with `std_cell` views/helpers; implement `uiSurfaceView`/`uiDrawShared` without adding allocation or changing Ui arrays/fields; keep legacy uiDraw backend behavior identical.
- [ ] **Step 3:** Run all `stdlib_ui_*` fixtures fast/safe with refreshed compiler, `tier_ui_gfx.sh`, `tier_dav.sh`; goldens unchanged. Update docs; `git diff --check`.
- [ ] **Step 4:** Commit: `refactor(ui): render on shared cell surface`.

### Task C4: Shared CPU cell presenter, glyph cache, `std_gfx` bridge, backend fixture runner

**Files:**
- Modify: `sf/src/std_gfx.zig`, `std_gfx_pal.zig`, `std_gfx_core_pal.zig`, `std_gfx_text_pal.zig`, `sf/docs/std_lib/gfx.md`
- Create: `scripts/stdlib/run_present_backend_fixtures.sh`
- Test: `examples/z98/gfx_demo/tests/tier_gfx.sh`, `examples/z98/common/tests/tier_ui_gfx.sh`, `ui_event_test.zig`, `ui_gfx_test.zig`, manual Win fixtures via new runner (`win_m3_px_variable_xmod`, `win_m4a_qr_window_xmod`, `win_m4d_gfx_scroll_xmod`), new cell/presenter tests.

**Interfaces:**
- Consumes: `std_cell`, `std_present`, existing DD7 software/GDI/memory PAL/text atlas, `std_gpa.Gpa` owner, existing `std_gfx`/`std_gfx_px` split.
- Produces additive `std_gfx`: `gfxPresenterInfo`, `gfxPresenterStats`, `gfxPresentCells(g,surface)`, `gfxScrollCells(g,surface,x,y,w,h,dy) bool`, `gfxInvalidateAll(g)`, `gfxCellSink(g,out:*std_present.CellSink)`. Existing `std_gfx` calls/`gfxScroll` behavior/dumps remain compatible. `gfxPresentCells` checks surface generation vs presenter generation → force invalidation; diffs/commits/presents selected cell presenter; mirrors committed chars into legacy `GfxState.cells` for `gfxDumpGrid`. Exact `GfxWork` mirror mapping: `presents=PresenterStats.presents`, `clean_skips=PresenterStats.clean_skips`, `forced_presents=PresenterStats.forced_presents`, `fill_calls=PresenterStats.fill_calls`, `text_runs=PresenterStats.cell_runs`, `text_uploads=PresenterStats.glyph_cache_misses`, `text_glyph_blits=PresenterStats.glyph_blits`, `text_bg_fills=0`. `gfxScrollCells`: calls backend scroll once; on success calls `surfaceScroll` once; on failure invalidates/forces full rect without shifting. Legacy `gfxScroll` unchanged (DD7 still false). Glyph cache cell-owned lazy 4 MiB GPA (512-byte precomposed 32bpp BGRX entries plus lazy tag state under same owner), palette-key direct-mapped, 8x16 max (fallback existing atlas/run if metrics exceed or `Z98_GFX_NO_GLYPH_CACHE=1`), freed on close, invalidated theme/open/close; stats expose hit/miss/blits. Preserve env hooks `Z98_GFX_SOFTWARE=1`, `Z98_GFX_FORCE_DDRAW=1`, `Z98_GFX_FORCE_TEXT_FALLBACK=1` plus `Z98_GFX_PRESENTER` selection as spec.

- [ ] **Step 1:** Write RED tests/fixtures for presenter info/stats defaults, changed run cells/glyph counts, idle 0 presents, generation invalidation on theme/resize/`gfxInvalidateAll`, scroll single-shift/fallback equivalence, dump mirror/exact `GfxWork` field mapping above, glyph cache fallback (force fail env) and cache invalidation, and compatibility of existing env hooks (`Z98_GFX_SOFTWARE`, `Z98_GFX_FORCE_DDRAW`, `Z98_GFX_FORCE_TEXT_FALLBACK`).
- [ ] **Step 2:** Refactor PAL state to host presenter kind/caps/stats and run-based cell draw. Add lazy GPA glyph cache in text PAL using `std_present.glyphSlot`/entry max 512B; precompose once as 32bpp BGRX, bulk copy rows, preserve existing atlas/run fallback and legacy counters; keep legacy immediate path behavior/tests unchanged.
- [ ] **Step 3:** Implement `gfxPresentCells`/`gfxScrollCells`/`gfxCellSink`/info/stats/invalidate/mirroring; preserve legacy `gfxScroll` (`win_m4d` expectation `ddraw scroll false ok` unchanged). Add backend fixture runner wrapping exact NOTES cross-build/Xvfb-Wine commands; update `run_gfx_consumers.sh` lib-copy list (`std_cell`, `std_present`, `std_gpa`, etc.).
- [ ] **Step 4:** Update docs; build refreshed scratch compiler; run `tier_gfx.sh`, `tier_ui_gfx.sh`, backend fixture runner, targeted fixtures fast/safe, cross/import/warn gates; `git diff --check`.
- [ ] **Step 5:** Commit: `feat(gfx): add shared CPU cell presenter and glyph cache`.

### Task C5: Shared pixel presenter, additive RGB32 and pre-D3D7 CPU scaling

**Files:**
- Modify: `sf/src/std_gfx_px.zig`, `std_gfx_px_core.zig`, `std_gfx_px_pal.zig`, `std_gfx.zig`, `std_gfx_pal.zig`, `std_gfx_core_pal.zig`, `sf/docs/std_lib/gfx.md`
- Test: host pure fixture `repro/mi_matrix/stdlib_px_core_damage_xmod/` (new; pin; imports only `std_gfx_px_core` because `std_gfx_px` imports Windows PAL and cannot run under host `run_fixtures.sh`), Windows cross fixture `repro/mi_matrix/win_m5_px_shared_xmod/` + NOTES (runner in `run_present_backend_fixtures.sh`, no expected_dirs pin), `win_m3_px_variable_xmod` via runner, `win_m4a_qr_window_xmod` via runner, `examples/z98/z98view/tests/tier_view.sh`, `examples/z98/undersanded/tests/perf_test.zig`/`px_test.zig`, z9gb source compatibility tests. Operator-ratified C5 correction (Option A): generic DDraw surface helpers live in core PAL; cell facade must not import px PAL/core; pure px core owns no canvas/heap; wrapper owns lazy GPA/caller-owned memory backing; no PRE_BSS rebaseline.

**Interfaces:**
- Consumes: existing `Surface`/`PxRect`/565/memory/GDI/DD7-software paths; `std_present` stats/info; `PixelFormat = enum(u8){ rgb565, rgb32 }`.
- Produces additive `gfxPxPresenterInfo`, `gfxPxPresenterStats`, `gfxPxDamage(g,x,y,w,h)`, `gfxPxWindowHandle(g) *void` (native HWND; null/0 memory), `gfxPxOpenRgb32Memory(w,h)`, `gfxPxOpenRgb32(title,w,h)`, `gfxPxRgb32Lock(g) ?[]u32`, `gfxPxRgb32Unlock(g) void` (32-bit `0x00RRGGBB` lane matching existing ddraw pixels), `gfxPxPresentScaled(g, scale:u8, filter:u8) bool` for scale 1..4 using CPU/GDI/DD7-software nearest scaling (filter `0=nearest`, reserved bilinear for D3D7), plus existing 565 APIs unchanged. 640x480 memory/1600x1200 view limits, attach/standalone, restore/full-repaint/dumps preserved; D3D7 kind unavailable until D.

- [ ] **Step 1:** Write RED host fixture for pure core damage coalesce/overflow, stats, RGB32 core fill/clip/layout, scaled geometry helpers; write Windows cross fixture for wrapper `gfxPxOpenRgb32`/RGB32 lock/unlock/`gfxPxWindowHandle`/`gfxPxPresentScaled` 1..4 memory/GDI/Wine paths + presenter info no D3D7. Retain existing 565 expectations.
- [ ] **Step 2:** Implement stats/info/damage and RGB32/scaled present path; keep existing 565/GDI/DD paths, attach/standalone, lost/restore semantics; preserve `Z98_GFX_FORCE_DDRAW`/`Z98_GFX_FORCE_TEXT_FALLBACK` env behavior; DDraw scroll compatibility unchanged.
- [ ] **Step 3:** Update docs/pins/NOTES/backend runner; build refreshed scratch compiler; run host fixture + Windows fixture via runner + undersanded px/perf tests + `tier_view.sh`; no golden changes. `git diff --check`.
- [ ] **Step 4:** Commit: `refactor(px): share pixel surface presenter and RGB32 scaling`.

### Task C6: Shared benchmark mode and host post-substrate baseline

**Files:**
- Modify: `examples/z98/present_bench/main.zig`, `examples/z98/present_bench/tests/present_bench_test.zig`, `README.md`, `scripts/stdlib/run_present_metrics.sh`
- Test: host benchmark both modes; `tier_gfx.sh` smoke.

**Interfaces:**
- Consumes: `std_cell`, `std_present`, `gfxPresentCells`/`gfxCellSink`, `gfxPresenterStats/Info`, `gfxPxPresenterStats/Damage`, RGB32/scaled API.
- Produces: `--mode shared` schema-v2 scenarios using shared cell/pixel APIs, same keys/scenario names as legacy; `--verify` content/hash equivalence where comparable; reports presenter kind/fallback/glyph stats/memory. Legacy mode remains.

- [ ] **Step 1:** Write RED tests asserting shared mode prints all v2 keys/scenarios, active scenarios non-zero, idle zero presents, `--verify` hash matches equivalent legacy content, glyph/memory fields present.
- [ ] **Step 2:** Implement shared mode; update runbook with `--windowed/--headless` and mode commands.
- [ ] **Step 3:** Build refreshed scratch compiler; run host benchmark both modes and targeted fixture/gate checks; record preliminary host shared metrics in baseline doc (not operator STOP numbers); `git diff --check`.
- [ ] **Step 4:** Commit: `test(common): add shared presentation benchmark mode`.

---

## Phase M — Direct migration of all consumers

### Task M1: Migrate `ui_gfx` and all `std_ui` apps via `uiDrawShared`

**Files:**
- Modify: `examples/z98/common/ui_gfx.zig`, `ui_gfx_test.zig` if needed; app close paths in `examples/z98/{z98irc,z98gem,z98dav,z98feed,z98epub,z98print}` to call `ui_gfx.close` before `gfxClose`.
- Test: `tier_ui_gfx.sh`, `tier_dav.sh`, `tier_feed.sh`, `tier_epub.sh`, `tier_irc.sh`, `tier_gem.sh`, `tier_print.sh`, `tier_common.sh`.

**Interfaces:**
- Consumes: `std_ui.uiDrawShared`/`uiSurfaceView` (semantic-token surface), `std_present.CellSink`, `gfxCellSink`, `std_cell`; `std_gpa.Gpa` allocation.
- Produces: `ui_gfx.Adapter` owns GPA-allocated palette shadow cell buffers (`front`/`back`, `UI_MAX_CELLS` max each = 32 KiB total) and a `std_cell.Surface` view; `ui_gfx.init` allocates shadow, `ui_gfx.close(adapter)` frees it; on each shared present adapter maps semantic `ui` surface back cells through `tokenToPalette(active theme)` into shadow back, forces full invalidation on first draw/theme/resize/generation mismatch, calls `gfxPresentCells` on shadow, preserving Ui semantic front for dumps. No per-cell `gfxDrawText`; clear/theme/scroll/invalidation routed shared; all std_ui apps share substrate; memory measured; goldens unchanged.

- [ ] **Step 1:** Extend `ui_gfx_test` assertions for shared path: no per-cell primitive, changed run counts, semantic-token→palette shadow mapping including white/panel, scroll single-shift, theme full invalidation, shadow alloc/free, exact dumps reading Ui semantic front.
- [ ] **Step 2:** Refactor `ui_gfx` to own shadow buffers and use `CellSink`/`uiDrawShared`; add `init` allocation/`close` free and update named app close paths; preserve `Adapter` public fields/API; remove per-cell `gfxDrawText` loop. Keep legacy `UiBackend` path available for old unit tests if needed.
- [ ] **Step 3:** Build refreshed scratch compiler; run common tier + named app tiers with existing goldens fast/safe; import/memory gates; grep no `gfxDrawText` in `ui_gfx`; `git diff --check`.
- [ ] **Step 4:** Commit: `refactor(common): present std_ui through shared substrate`.

### Task M2: Migrate `z9edit` directly

**Files:**
- Modify: `examples/z98/z9edit/ui.zig`, `app.zig`, `tests/z9edit_harness.zig` (bench hook already from E3), tests/docs.
- Test: `tier_edit.sh`, `tier_edit_gui.sh`, z9edit `--present-bench`.

**Interfaces:**
- Consumes: `std_cell.Surface`, `gfxPresentCells`, `gfxScrollCells`, `gfxPresenterInfo/Stats`, existing lexer/buffer/event/theme/save APIs.
- Produces: z9edit paints retained cell surface; dirty only on actual state change (mouse move only dragging; key handler reports change); theme/resize/scroll/full invalidation correct; no `gfxDrawText/FillRect/Clear` paint loop; optional per-line lexer/ident cache only if baseline shows material lex cost (invalidated by buffer edit gen/ident rebuild).

- [ ] **Step 1:** Add assertions for non-drag mouse zero presents/changed cells, keystroke ≤20 changed cells, scroll full-equivalence, theme force-all, save golden unchanged; validate `--present-bench` schema v2 outputs.
- [ ] **Step 2:** Replace direct paint calls with `std_cell` operations + shared present/scroll; remove dead run batching; fix dirty gating; add lexer/ident cache only if evidence requires, else document decision.
- [ ] **Step 3:** Build refreshed scratch compiler; run `tier_edit.sh` (lexer md5/core no-gfx/compile RSS) + `tier_edit_gui.sh` (save/theme/idle/forced-GDI/import), preserve screenshots/golden; run bench. `git diff --check`.
- [ ] **Step 4:** Commit: `refactor(z9edit): render through shared retained surface`.

### Task M3: Migrate `gfx_demo`, `qrtool`, common cell consumers/tests

**Files:**
- Modify: `examples/z98/gfx_demo/main.zig`, `examples/z98/qrtool/main.zig`, `examples/z98/common/tests/ui_event_test.zig`, `ui_gfx_test.zig`, `examples/z98/common/tests/stubs/std_gfx.zig` as needed, `docs` if notes change.
- Test: `tier_gfx.sh`, `tier_qr.sh`, `tier_common.sh`, `tier_ui_gfx.sh`, gfx_demo `--present-bench`.

**Interfaces:**
- Consumes: shared cell surface/presenter; legacy `gfxDumpGrid`/`GfxWork` mirror mapping from C4.
- Produces: gfx_demo/qrtool use retained surface/presenter; gfx_demo grid golden byte-identical; work assertions explicitly updated to documented shared mirror mapping; qrtool `--show` via shared path; stubs/tests reflect additive APIs.

- [ ] **Step 1:** Add/retain tests for gfx_demo grid golden, shared work mapping, text/scroll behavior, qrtool matrix, common event/adapter tests.
- [ ] **Step 2:** Migrate gfx_demo painting/smoke paths and qrtool show path; update stubs/tests for additive APIs; keep legacy immediate API tests where still used.
- [ ] **Step 3:** Build refreshed scratch compiler; run tiers/goldens/import/forced-GDI/RSS; bench; `git diff --check`.
- [ ] **Step 4:** Commit: `refactor(examples): migrate direct cell consumers`.

### Task M4: Migrate `z98view` pixel path

**Files:**
- Modify: `examples/z98/z98view/main.zig`, `tests/budget_test.zig`, `README.md` if notes change.
- Test: `tier_view.sh`, native `budget_test`, z98view `--present-bench`.

**Interfaces:**
- Consumes: shared pixel presenter (`gfxPx*`, info/stats/damage/restore); capture metrics boundary unchanged.
- Produces: z98view uses shared pixel surface/presenter for open/lock/blit/present/poll; damage/stats/restore preserved; budget/geometry/goldens unchanged.

- [ ] **Step 1:** Add tier/budget assertions for presenter info/stats/damage and unchanged BMP geometry/esc behavior; validate bench hook schema/pixel scenarios.
- [ ] **Step 2:** Migrate z98view presentation calls to shared pixel APIs; preserve decode/capture/budget.
- [ ] **Step 3:** Build refreshed scratch compiler; run `tier_view.sh`, budget test, import/cross gates, bench; `git diff --check`.
- [ ] **Step 4:** Commit: `refactor(z98view): use shared pixel presenter`.

### Task M5: Migrate `undersanded` hybrid cell+pixel path

**Files:**
- Modify: `examples/z98/undersanded/app.zig`, `frame_gfx.zig`, `loop_gfx.zig`, `render_art.zig`, `assets.zig`, tests/perf hooks/docs as needed.
- Test: `px_core_test.zig`, `art_test.zig`, `perf_test.zig`, `px_test.zig`, `tier_m15_balance.sh` relevant chain, `build.sh`, undersanded `--present-bench`.

**Interfaces:**
- Consumes: shared cell presenter/surface; shared pixel presenter (`gfxPxAttach`-equivalent) for attached surface and art/page draws; explicit per-layer damage.
- Produces: hybrid mode switches between cell layer and attached pixel layer per frame with full invalidation on layer/size/theme/restore/fallback; no simultaneous alpha composition; golden dumps/art checksum/perf shape unchanged; no direct cell paint/backend bypass.

- [ ] **Step 1:** Add/retain tests for cell/pixel layer transitions, attached restore/fallback, full/dirty present equivalence, golden dump/art checksum, bench schema.
- [ ] **Step 2:** Migrate cell/pixel presentation in app/frame/loop; migrate art/page draws to shared pixel surface APIs where addressing window/present surfaces; preserve pure core math/goldens.
- [ ] **Step 3:** Build refreshed scratch compiler; run host px/art/perf tests, build, relevant tiers/import/goldens, bench; `git diff --check`.
- [ ] **Step 4:** Commit: `refactor(undersanded): use shared cell and pixel substrate`.

### Task M6: Remaining consumers (`z9gb`, resident QR popups, fixtures/gates)

**Files:**
- Modify: `examples/z98/z9gb/platform/win32.zig`, `examples/z98/z9gb/main.zig`, tests/probes as needed; `sf/src/std_resident_pal.zig`; backend fixtures `win_m2_gdi_gfx_xmod`, `win_m2_shell_gfx_xmod`, `win_m3_px_variable_xmod`, `win_m4a_qr_window_xmod`, `win_m4d_gfx_scroll_xmod` only if expectations require additive updates; `scripts/stdlib/run_gfx_consumers.sh`; docs.
- Test: z9gb `tier_smoke.sh`, `tier_dmg.sh`, `tier_cgb.sh`, `tier_win32.sh`, `tier_perf.sh`; `tier_clip.sh`, `tier_drop.sh`, `tier_res.sh`, `tier_res_launch.sh`, `tier_ingest.sh`; `tier_feed.sh`, `tier_common.sh`, `tier_qr.sh`; backend fixture runner (`win_m2/m3/m4a/m4d`); z9gb `--present-bench`.

**Interfaces:**
- Consumes: shared RGB32+scaled pixel presenter for z9gb framebuffer scale 1..4; `gfxPxWindowHandle(g)` for z9gb DInput/DSound native HWND; shared pixel presenter for resident QR popup; legacy `std_ddraw` compatibility/probes only.
- Produces: z9gb and QR popup direct shared presentation; z9gb scale/readback and framebuffer goldens preserved; backend fixtures assert shared presenter kind/stats plus numeric expectations; `run_gfx_consumers.sh` refreshes all new modules; grep proves no migrated app direct backend drawing.

- [ ] **Step 1:** Add/adjust tests for z9gb RGB32 lock/fill/present/scale 1..4/readback, HWND accessor wiring for DInput/DSound, QR dialog draw/poll/close via shared presenter, backend fixture expectations; bench schema.
- [ ] **Step 2:** Migrate z9gb and resident QR popup; use `gfxPxWindowHandle` for native device init; keep `std_ddraw` only compatibility/probe; update fixture outputs only for additive/contractual changes and document `std_ddraw` status; ensure popup consumers z98clip/drop/res tests included.
- [ ] **Step 3:** Build refreshed scratch compiler; run all listed tiers, backend runner, import gates, bench; final direct-call grep; `git diff --check`.
- [ ] **Step 4:** Commit: `refactor(gfx): migrate remaining consumers and popup paths`.

---

## Phase S — Freeze and STOP

### Task S1: Freeze shared-phase seed v184, docs, gates, STOP packages, post metrics

**Files:**
- Modify: `sf/docs/std_lib/{cell,present,gfx,ui}.md`, `docs/sf/QUICK_REF.md`, `release/seed/CHANGELOG.md`, `scripts/stdlib/expected_dirs.txt`, `scripts/stdlib/check_win32_bindings.sh` (verify `132/131/17/114/96/17/1`), `scripts/stdlib/run_gfx_consumers.sh`, `scripts/win32_cross/prepare_p5_all_kit.sh` labels, `docs/development/ddraw-migration-post.md`
- Test: full verification matrix (stdlib fast/safe, crosscheck/bindings, fuzz/perf, compiler gates, all consumer tiers, `run_gfx_consumers.sh`, import gates, seed rebuild).

**Interfaces:**
- Consumes: completed shared substrate + all migrations; seed v183 build-from-seed; baseline package from E3.
- Produces: frozen seed v184 archive/zip/manifest/CHANGELOG/fixed point; `lin_bin/ddraw_stop/shared_v184/` with frozen p5_all_kit + extra app executables (`z9edit`, `gfx_demo`, `z98view`, `undersanded`, `z9gb`, `present_bench`) + `manifest.txt` sha256/commands; post-migration host metrics and `docs/development/ddraw-migration-post.md`.

- [ ] **Step 1:** Run full Phase C/M verification matrix using refreshed scratch compiler; check fixture pin/gate counts/import/RSS/BSS (z98print BSS cap; z9edit/gfx_demo compile/runtime RSS). Unexpected movement = STOP-present; no silent rebaseline.
- [ ] **Step 2:** Build fresh seed C output from repo root using current seed v183; rotate v184 via `scripts/seed/archive_seed.sh <zig1> <gen_dir> release/seed/zig1-seed.tgz --update-changelog --win9x-zip release/seed/zig1_seed_w9.zip`; verify fixed point `f6f7fc8a…` and v184 package includes new modules; update CHANGELOG/QUICK_REF/kit labels/counts.
- [ ] **Step 3:** Generate v184 kit into `lin_bin/p5_all_kit/` and build extra app shared executables via `prepare_ddraw_stop_package.sh shared <v184-zig> <out>` into `lin_bin/ddraw_stop/shared_v184/`; include checksums/run commands; verify baseline package untouched; record post host metrics/operator commands in post doc.
- [ ] **Step 4:** Post-rotation verification (`build_from_seed` fixed point/two-hop, targeted fixtures/gates, kit/app import gate); `git diff --check`.
- [ ] **Step 5:** Commit: `chore(seed): rotate seed v184 for shared presentation substrate`.

### Task S2: HARD STOP — operator Win98/Pentium 4/DirectDraw7 decision

**Files:**
- Create/fill: `docs/development/ddraw-stop-review.md`
- Consumes: E1 protocol, `lin_bin/ddraw_stop/baseline/` manifest, `lin_bin/ddraw_stop/shared_v184/` manifest, v184 kit, baseline/post docs.

**Interfaces:**
- Produces: operator-completed record with target profile (Win98/P4/DD7), schema-v2 baseline vs shared per-app/scenario metrics (z9edit, gfx_demo, z98view, undersanded, z9gb, benchmark, kit visual checks), memory/RSS/BSS notes, operator worth/memory judgment, explicit `PROCEED` or `STOP`, and approved D3D7 performance/correctness/scaling-filter targets if proceeding.

- [ ] **Step 1:** Hand operator exact baseline/shared package manifests and commands; require same-target full scenario/visual matrix including all listed apps and kit smoke.
- [ ] **Step 2:** Record operator data/judgment in `docs/development/ddraw-stop-review.md`; if missing/incomplete/`STOP`, mark STOP-present and end plan (no Phase D, no v185).
- [ ] **Step 3:** If `PROCEED`, verify D3D7 targets/fallback/filter criteria are explicit and non-ambiguous; commit `docs: record DDraw shared-phase hardware measurement and STOP decision`. Phase D remains blocked until this task approval.

---

## Phase D — Conditional D3D7 presenter (only after S2 PROCEED)

### Task D1: D3D7 device/atlas core, pure helpers/fixture, and alignment harness

**Files:**
- Create: `sf/src/std_gfx_d3d7_pal.zig`; fixture `repro/mi_matrix/stdlib_present_d3d7_xmod/` + provenance README; alignment harness additions in `examples/z98/present_bench/` (`--d3d7-align`)
- Modify: `sf/src/std_present.zig` (pure D3D7 helpers), `scripts/stdlib/expected_dirs.txt`, `scripts/stdlib/check_win32_bindings.sh` (§11 counts `133/132/17/115/96/18/1`), `scripts/win32_cross/check_win9x_imports.sh` only if a new legitimate import is required (prefer existing dynamic `ddraw.dll`), docs `sf/docs/std_lib/{gfx,present}.md`, tests.

**Interfaces:**
- Consumes: S2-approved targets/fallback criteria; existing manual COM/vtable/DD7 patterns (`std_gfx_core_pal`, `std_ddraw_pal`); `std_present` contracts.
- Produces: pure `std_present` helpers for runtime-selected atlas packing/format conversion from 1bpp GDI masks: A8R8G8B8 (preferred, masks R`0x00FF0000` G`0x0000FF00` B`0x000000FF` A`0xFF000000`), A4R4G4B4 (masks R`0x0F00` G`0x00F0` B`0x000F` A`0xF000`) and A1R5G5B5 (masks R`0x7C00` G`0x03E0` B`0x001F` A`0x8000`); returned-desc validation/alpha-render self-test helpers; quad/vertex coordinate helpers; selection/fallback helpers. `std_gfx_d3d7_pal`: `D3d7Error = error{ Unavailable, DeviceFailed, SurfaceFailed, OutOfMemory }`, `D3d7Config { hwnd:*void, ddraw7:*void, primary:*void, client_w:u32, client_h:u32, atlas_w:u16, atlas_h:u16 }`, `D3d7 = struct { opaque:*D3d7State }`, `d3d7Open(cfg:*const D3d7Config) D3d7Error!D3d7`, `d3d7Close`, `d3d7Lost`, `d3d7Restore`. Single static D3D7 state per process; device via dynamic `ddraw.dll` `DirectDrawCreate` -> `IDirectDraw7::QueryInterface(IID_IDirect3D7)` -> `CreateDevice(IID_IDirect3DHALDevice, 16bpp 565 offscreen render target)` under `DDSCL_NORMAL`; present via DD7 Blt offscreen->primary (no Flip/back buffer/CoInitialize); one-time GDI mask bake (CPU mask remains 4 KiB) to 1024x32 runtime-selected luminance-alpha glyph atlas (256 8x16 slots with 95 ASCII used; preferred A8R8G8B8 128 KiB; verified A4R4G4B4/A1R5G5B5 64 KiB fallbacks); per-open `CreateSurface` + returned-desc validation + actual alpha-render self-test (on/off texels, bind, alpha-tested quad, offscreen readback) before selecting one format per open; re-probe on restore/loss; no color-key; if no candidate passes disable D3D7 cell and use existing glyph/CPU -> GDI -> memory fallback with honest fallback; manual COM GUID/vtable constants; host/cross guarded. `--d3d7-align` harness compares single CPU glyph/render-target output vs D3D7.

- [ ] **Step 1:** Write RED pure fixture/tests for D3D7 helpers: runtime-selected atlas format packing/masks (A8 preferred; A4/A1 fallbacks) exact pixels/strides/edge clipping, returned-desc validation/alpha-render self-test/fallback selection, quad/single-glyph coordinate alignment math, device availability/fallback selection/status, resource cleanup/error mapping; add `--d3d7-align` harness.
- [ ] **Step 2:** Implement pure helpers in `std_present` + fixture/provenance/docs/pin. Implement `std_gfx_d3d7_pal` leaf with static state/COM definitions/dynamic DD7 path/runtime-selected atlas format selection with returned-desc validation + actual alpha-render self-test/re-probe on restore-loss/lost/restore/fallback; no app API changes; keep hardware calls isolated.
- [ ] **Step 3:** Update counts/gates/import whitelist only as authorized; build host/cross targets; run pure fixture fast/safe, `check_win9x_imports`, warn/cross gates; `git diff --check`.
- [ ] **Step 4:** Commit: `feat(gfx): add D3D7 device and atlas core`.

### Task D2: D3D7 cell quad presenter

**Files:**
- Modify: `sf/src/std_gfx_d3d7_pal.zig`, `std_gfx_pal.zig`, `std_gfx_core_pal.zig`, `std_gfx.zig`, `sf/docs/std_lib/gfx.md`, `examples/z98/present_bench/main.zig`, tests/tiers, validation doc.
- Test: pure/fallback host tests, forced-fallback tiers (`tier_gfx.sh`, common/UI tiers), D3D7 host alignment fixtures/harness, cell token/pixel equivalence; record target D5 requirements.

**Interfaces:**
- Consumes: D1 device/atlas/alignment harness; `std_cell.Run` carrying `cells` chars; operator-approved gates in stop review; presenter selection/fallback.
- Produces: `d3d7CellBegin(d:D3d7) bool`, `d3d7CellRuns(d:D3d7, runs:[]const std_cell.Run, cols:u16, rows:u16) bool`, `d3d7CellEnd(d:D3d7) bool`; background merged runs + glyph pre-transformed textured quads (`XYZRHW|DIFFUSE|TEX1`, 28-byte vertices, point filter/no mips, alpha test, bounded vertex flush, palette fg/bg diffuse); fallback on device/texture/present failure/loss; startup selection/env force; token goldens identical; cell D3D7 pixel-exact vs CPU on same target. **D5 validation:** single-glyph alignment and batched cell pixel-exactness harnesses are recorded in `docs/development/ddraw-d3d7-validation.md` for mandatory operator Win98/P4/DD7 validation at D5; D2 commits on host/headless/forced-fallback checks (operator ruling 2026-12-22, Option B).

- [ ] **Step 1:** Add tests/metrics for selection/fallback, vertex batch bounds/flush, alpha/quad geometry, unchanged token dumps; add bench presenter selection for D3D7.
- [ ] **Step 2:** Implement batching/state/atlas alpha/fallback behind presenter; cap/flush vertices; force full invalidation on restore/theme/resize/fallback; keep CPU/glyph/GDI/memory fallbacks.
- [ ] **Step 3:** Run host/headless/forced-fallback tiers, cross/import gates; record remaining operator alignment + cell pixel-equivalence requirements for D5; `git diff --check`.
- [ ] **Step 4:** Commit: `feat(gfx): add D3D7 cell quad presenter`.

### Task D3: D3D7 pixel presenter and hardware scaling

**Files:**
- Modify: `sf/src/std_gfx_d3d7_pal.zig`, `sf/src/std_gfx_px.zig`, `std_gfx_px_pal.zig`, `std_gfx_px_core.zig`, `examples/z98/present_bench/main.zig`, `sf/docs/std_lib/gfx.md`, tests/tiers, validation doc.
- Test: `tier_view.sh`, undersanded `px_core_test`/`art_test`/`perf_test`/`px_test`, relevant tiers/goldens, present bench pixel scenarios.

**Interfaces:**
- Consumes: D1/D2 device/atlas/presenter; existing 565/RGB32 surfaces, damage/restore/full-repaint; STOP-approved pixel filter/scaling targets.
- Produces: `d3d7PixelCreate(d:D3d7, format:u8, w:u32, h:u32) bool`, `d3d7PixelUpdate(d:D3d7, pixels:[]const u8, pitch:u32) bool`, `d3d7PixelPresent(d:D3d7, x:i32, y:i32, w:i32, h:i32, sx:i32, sy:i32, sw:i32, sh:i32, filter:u8) bool`, `d3d7PixelDestroy(d:D3d7) void`. `format` uses shared `PixelFormat` values (`rgb565`, `rgb32`); textures match approved 565/RGB32 formats; RGB32 presentation keeps a 32bpp BGRX source texture and uses a primary-matched render target in the same static D3D7 state (16bpp 565 when the primary is 565; 32bpp BGRX when the primary is 32bpp), presented by direct same-format Blt with no system-memory staging or VRAM readback (RGB565/cell keep the 16bpp 565 target; switch/recreate target when format/primary changes); RGB32 non-565-representable exactness is verified on an unpresented 32bpp BGRX offscreen target, with presented 32bpp-texture->565-target/primary exactness checked separately; 1:1 and scaled quad path with approved filter; damage/rect present; lost/restore/fallback to existing CPU/GDI paths; `gfxPxPresenterInfo/Stats` report D3D7/caps; unscaled/nearest exact, scaled matches approved filter rule.

- [ ] **Step 1:** Add RED tests/metrics for presenter selection/fallback, 1:1 geometry/damage equivalence, scaled geometry/filter rule, RGB32/565 texture update/readback including non-565-representable RGB32 exact values on an unpresented 32bpp BGRX offscreen target, separate presented 32bpp-texture->565-target/primary exactness on 16bpp primary, restore full-repaint, z98view/undersanded/bench metrics.
- [ ] **Step 2:** Implement D3D7 pixel textures/surfaces/update/present/presentRects/scaling/loss/fallback and primary-matched target selection for presented RGB32 (16bpp 565 on 565 primary; 32bpp BGRX on 32bpp primary) with direct same-format Blt and no system-memory staging/VRAM readback; keep an unpresented 32bpp BGRX offscreen exactness path and verify presented 32bpp-texture->565-target/primary exactness separately; preserve CPU/GDI/memory paths and API behavior.
- [ ] **Step 3:** Run z98view tier/budget, undersanded px/art/perf tests/tiers, bench pixel scenarios, cross/import gates; record operator hardware validation requirement.
- [ ] **Step 4:** Commit: `feat(gfx): add D3D7 pixel presenter`.

### Task D4: D3D7 GPU scroll, lost-device/fallback integration, host gates

**Files:**
- Modify: `sf/src/std_gfx_d3d7_pal.zig`, `std_gfx_pal.zig`, `std_gfx_core_pal.zig`, `std_gfx.zig`, `std_gfx_px*.zig`, `examples/z98/present_bench/main.zig`, tests/tiers/docs/validation.
- Test: full `scripts/stdlib/run_gfx_consumers.sh`, all affected app tiers, present bench matrix with forced CPU/GDI/D3D7 where hardware present, fixture/gate suite.

**Interfaces:**
- Consumes: D2/D3 presenters; shared scroll/damage contract; fallback/lost rules; STOP-approved targets.
- Produces: `d3d7CellScroll(d:D3d7,x:i32,y:i32,w:i32,h:i32,dy:i32) bool`; GPU cell/pixel scroll via second offscreen copy/render target when available within presenter budget, else full-redraw/CPU fallback; lost-device/presenter fallback transparent + full-repaint safe; overwrite/overlays/gutter/selection equal full repaint; presenters interchangeable under token/pixel checks; metrics report kind/fallback/counters; no mandatory app-specific branches.

- [ ] **Step 1:** Add tests for scroll equivalence cells/pixels/overlays/gutter/selection, forced loss/restore/fallback chains, presenter interchange hashes, bench metrics keyed by presenter.
- [ ] **Step 2:** Implement D3D7 scroll copy/target swap or fallback and lost/fallback integration; ensure no sampling a bound render target and no stale pixels.
- [ ] **Step 3:** Run full consumer matrix, targeted tiers, fixtures/gates, present bench all scenarios; document remaining operator hardware checks for D5; `git diff --check`.
- [ ] **Step 4:** Commit: `feat(gfx): add D3D7 scroll and fallback integration`.

### Task D6: DDraw7 capability bootstrap and metric-driven D3D7 cells (inserted before final D5 validation)

**Operator ruling amendment 2026-12-23 (D6R13 — runtime-selected D3D7 atlas formats):** replace the fixed A4R4G4B4/64 KiB atlas assumption in D1/D6 with runtime-selected cell atlas formats: A8R8G8B8 preferred/default (128 KiB, RGBA 8:8:8:8), verified A4R4G4B4 (64 KiB) and A1R5G5B5 (64 KiB) fallbacks, per-open CreateSurface + returned-desc validation + actual alpha-render self-test (on/off texels, bind, alpha-tested quad, offscreen readback) before selection, one selected format per open, re-probe on restore/loss, no color-key, and 4 KiB CPU mask; if no candidate passes, disable D3D7 cell and use the existing glyph/CPU -> GDI -> memory fallback with honest fallback. D6R11 target probe showed atlas binding correct but explicit video-memory create for A4/A1 fails `DDERR_INVALIDPIXELFORMAT` while A8 default/video create succeeds in local video memory. Implementation requires this runtime validation/self-test and fallback chain; no fixed-format assumption is permitted.

**Files:**
- Modify: `sf/src/std_gfx_core_pal.zig`, `sf/src/std_gfx_d3d7_pal.zig`, `sf/src/std_present.zig`, `sf/src/std_gfx_pal.zig`, `sf/src/std_gfx.zig`, `sf/src/std_gfx_px*.zig` if capability/cell metadata requires, `examples/z98/present_bench/main.zig`, `examples/z98/present_bench/tests/present_bench_test.zig`, `examples/z98/present_bench/README.md`, `repro/mi_matrix/stdlib_present_d3d7_xmod/`, affected backend fixtures/log expectations (`win_m4a_qr_window_xmod`, `win_m4d_gfx_scroll_xmod`) and tiers (`tier_gfx.sh`, `tier_edit_gui.sh`), `sf/docs/std_lib/{gfx,present}.md`, `docs/development/ddraw-d3d7-validation.md`, plan/spec/STOP docs. Reuse prior uncommitted diagnostics where present.
- Test: focused only — `stdlib_present_d3d7_xmod` fast/safe; v185 in-place re-rotation closure + targeted fixture with new compiler; Windows cross `present_bench` + import gate; bindings/warn-clean/strict-C89 touched fixture/diff-check; affected log fixtures/tier_gfx/tier_edit_gui. No full 539/fuzz/perf/all-consumer/kit suite unless touched/needed.

**Interfaces:**
- Consumes: D1-D4 presenter/atlas/scroll contracts; target probe evidence (Win98SE 16bpp565 GeForce2 DX8.1: DirectDrawCreate→QI IDirect3D7 E_NOINTERFACE; DirectDrawCreateEx→IDirect3D7 S_OK, HAL CreateDevice S_OK, RenderBitDepth 16/32, MaxTexture 2048, POW2 texture caps; GDI fixed metrics cw=8/ch=15).
- Produces:
  - Capability-based DirectDraw7 acquisition in shared DDraw open and D3D7 owned path: dynamically resolve `DirectDrawCreateEx` and `DirectDrawCreate`; prefer Ex (request `IID_IDirectDraw7`) and verify QI `IDirect3D7`; if unavailable/fails/QI fails, release and fallback to `DirectDrawCreate`+QI IDirectDraw7+QI IDirect3D7. Use one selected IDirectDraw7 object for coop/primary/clipper/back/target/device; no OS/DX/GPU version checks; honest chosen-path logs.
  - Runtime capability gates: actual HAL `CreateDevice` on 565 target (not EnumDevices alone); primary-matched render-target format support and 32bpp BGRX offscreen target/format support for RGB32 exactness; required texture formats and `D3DPTEXTURECAPS_POW2`/`NONPOW2CONDITIONAL`/MaxTexture limits, with POT allocation + UV mapping for D3D7 pixel textures where required (e.g. 160×144→256×256, 1600×1200→2048×2048) or transparent fallback if limits/budget fail; runtime-selected D3D7 cell atlas format gates with A8R8G8B8 preferred/default (128 KiB, RGBA 8:8:8:8, masks R`0x00FF0000` G`0x0000FF00` B`0x000000FF` A`0xFF000000`) and verified A4R4G4B4 (64 KiB, masks R`0x0F00` G`0x00F0` B`0x000F` A`0xF000`) / A1R5G5B5 (64 KiB, masks R`0x7C00` G`0x03E0` B`0x001F` A`0x8000`) fallbacks: per-open `CreateSurface` + returned-desc validation + actual alpha-render self-test (on/off texels, bind, alpha-tested quad, offscreen readback) before selection, one format per open, re-probe on restore/loss, no color-key, CPU mask 4 KiB; if no candidate passes disable D3D7 cell and use existing glyph/CPU -> GDI -> memory fallback with honest fallback; preserve fallback chain.
  - Metric-driven D3D7 cell geometry: actual `cw/ch` from Gfx/GDI (target 8x15, host 8x16), supported range fitting the 8x16 atlas slot (`1<=cw<=8`, `1<=ch<=16`); use actual metrics in atlas active UV subrect, cell quads, viewport/clip/scroll planner/rects/rows, alignment/cell/scroll harnesses and tests; fallback outside range; 8x16 behavior preserved when actual metrics are 8x16.
  - Extend `D3d7Config`/callers and pure helpers for cell metrics and capability/POT state (additive fields/helpers; update all callers/tests/docs); update expected harness output/log fixture/tier text explicitly.

- [ ] **Step 1:** Write RED tests/fixtures for DirectDraw7 acquisition selection/legacy fallback, runtime-selected atlas format packing/masks/self-test/fallback selection (A8 preferred; A4/A1 fallbacks; all-fail fallback), metric-driven cell geometry/UV/scroll for 8x15+8x16, POT texture sizing/UV/caps/fallback, capability gates, and updated log expectations.
- [ ] **Step 2:** Implement compatibility bootstrap/capability gates/POT texture path/metric cell geometry; preserve CPU/glyph/GDI/memory fallbacks, legacy behavior, and no system-specific branches.
- [ ] **Step 3:** Re-rotate v185 in place from v184 changelog baseline after stdlib changes (no v186; fixed point unchanged; update CHANGELOG/QUICK_REF/provenance uncommitted for D5); run focused verification above; update pending D5 validation expected outputs; `git diff --check`.
- [ ] **Step 4:** Commit source/tests/docs: `feat(gfx): support DirectDrawCreateEx and metric-driven D3D7 cells` (do not commit seed v185 until D5 target PASS; leave D5 seed/package/final-validation artifacts for D5 commit).

### Task D6R-DIAG: Under crash diagnostic fixes and handoff (completed 2026-12-23; prerequisite to I1)

**Status:** complete (diagnostic-only; no target PASS). Commits: `3cf2692f6` (SEH crash logger + append markers), `47f20abdc` (late SEH rearm, EBP stack walk/module resolution, fine scene/cell markers), `4b2fdb84e`+`100521f07` (`w_sfdbg` self-debugger + handle-close fix); uncommitted handoff `w_diag` artifacts (D6R30/D6R31) include `w_mrks.exe`, `w_sfdbg.exe`, CRLF `run_w_mrks.bat`/`run_w_sfdbg.bat`/`README_DIAG.txt`.
**Files:** `examples/z98/undersanded/{app.zig,under_diag.zig,frame_gfx.zig,cell_layer.zig,w_sfdbg.zig,README.md}`, `scripts/win32_cross/check_win9x_imports.sh` (`SetErrorMode`), diagnostic `lin_bin/**/w_diag/` artifacts.
**Evidence:** `w_mrks` `under_crash.txt`: `exception=0xe06d7363`, fault `C:\WINDOWS\SYSTEM\D3DIM700.DLL+0x25a1b`, stack `bt2=0x004c929a` = `W_MRKS.EXE+0xc929a` in `d3d7CellBegin` immediately after `SetRenderTarget` (`sf/src/std_gfx_d3d7_pal.zig:2296`); last marker `cell_paint_before_present_cells`, no `cell_present_ok`; glyph presenter passes; fresh `w_sfdbg` run reproduces same marker stop with D3D7 `CreateDevice HAL` S_OK but debug event exception not logged. No target PASS claimed.

### Task I1: Frame-DC ownership and D3D7 cell-present crash investigation (inserted before D5)

**Files:**
- Read-only audit of `sf/src/std_gfx_core_pal.zig`, `sf/src/std_gfx.zig`, `sf/src/std_gfx_pal.zig`, `sf/src/std_gfx_d3d7_pal.zig`, `examples/z98/undersanded/cell_layer.zig`, `examples/z98/undersanded/frame_gfx.zig`, `examples/z98/common/ui_gfx.zig`, `examples/z98/present_bench/main.zig`, `examples/z98/gfx_demo/main.zig`, `examples/z98/z9edit/ui.zig`, `examples/z98/qrtool/main.zig`, and every `gfxBeginFrame`/`gfxClear`/`gfxEndFrame`/`gfxPresentCells`/`abortFrame`/`beginSharedFrame`/`releaseFrameDc` caller in `sf/src` and `examples/z98`.
- Output report `.superpowers/sdd/2026-12-20-ddraw-shared-presentation-plan/task-I1-report.md`; docs updates only if required by findings. No source/renderer fix in I1.

**Interfaces:**
- Consumes: D6R-DIAG evidence above; existing ownership primitives `gfxBeginFrame` acquires `st.hdc`, `gfxEndFrame` releases+presents, `abortFrame` releases without presenting, `beginSharedFrame` accepts already-open `st.hdc`, `releaseFrameDc` close cleanup; known unmatched acquires in `undersanded/cell_layer.beginFull` and `common/ui_gfx.fullSurfaceClear`; candidate central D3D7 release `pal.abortFrame(&s.st)` before `presentCellsD3d7` in `gfxPresentCells`.
- Produces: exhaustive matrix of every frame-DC acquire/release path and ownership state; confirmation whether identified unmatched patterns are the only patterns requiring remediation, or whether other patterns (stdlib APIs, GUI libraries, callers, docs/tests/gates) can/should be remediated; explicit recommendation for F1 with file/line evidence; HARD STOP and present to operator if another defect, contradiction, or scope expansion is found. No source commits; no target/under run.

- [ ] **Step 1:** Enumerate/classify all frame-DC acquisitions/releases and shared-presenter call paths; include mixed legacy/shared, GDI/DDraw, theme/full-clear, error/fallback, and `ui_gfx`/other GUI library callers.
- [ ] **Step 2:** Verify the captured under crash path and whether `abortFrame` in the D3D7 branch restores the documented ownership contract without behavior/stat regressions; identify any other unmatched/hidden patterns that require F1 remediation.
- [ ] **Step 3:** Write I1 report with only-pattern determination and exact F1 scope/recommendation; stop for operator approval before F1.

### Task F1: Frame-DC ownership and D3D7 cell-present crash remediation (after I1; inserted before D5)

**Files:**
- Modify only files authorized by I1 findings/operator ruling (candidate `sf/src/std_gfx.zig`, `sf/src/std_gfx_core_pal.zig`/`std_gfx_pal.zig` and confirmed caller sites such as `examples/z98/common/ui_gfx.zig` or `examples/z98/undersanded/cell_layer.zig` if I1 finds they need caller-side remediation), focused tests/tiers/docs, seed v185/package artifacts if stdlib changes, validation/STOP docs.
- Test: focused ownership regression tests/source checks/fixtures; `run_present_metrics.sh shared --headless`; Win9x cross/import gates; fresh compiler/seed closure; package verify/hooks; fresh-boot target under-only test and D5 matrix as authorized.

**Interfaces:**
- Consumes: I1 report + operator ruling; D6R-DIAG evidence; existing `abortFrame`/`beginSharedFrame`/`gfxEndFrame` ownership contract.
- Produces: minimal approved fix for confirmed frame-DC ownership violation(s) (candidate: release legacy frame DC via existing `pal.abortFrame(&s.st)` before D3D7 `presentCellsD3d7`; apply only other I1-authorized pattern remediations), no unrelated behavior/stat changes; focused regression coverage and docs; seed v185 re-rotation/package refresh if stdlib changed; fresh-boot target under test with warning/no modal/fake PASS. Keep under last and preserve evidence; no target run until fix confidence and explicit warning.

- [ ] **Step 1:** Add RED contract checks/tests for the I1-authorized ownership patterns (D3D7 cell present releases legacy frame DC; any additional approved caller/API patterns); preserve existing glyph/CPU/GDI/memory behavior.
- [ ] **Step 2:** Implement only I1-authorized fix(es); verify no legacy present/stats/API behavior changes; update docs minimally.
- [ ] **Step 3:** Run host/headless/import/seed/package checks sequentially; re-rotate seed v185/rebuild package only if stdlib changed; preserve main evidence.
- [ ] **Step 4:** Fresh-boot P4 under-only verification (and approved D5 matrix) with explicit crash warning; record evidence honestly; no target PASS claim until required evidence; commit source/docs per SDD, leave seed/D5 artifacts uncommitted until D5 PASS.
Operator ruling 2026-12-23 (F1 extension after I1): approve I1 only-pattern determination and extend F1 scope items 1-3, source limited to `sf/src/std_gfx.zig`: (1) D3D7 `gfxPresentCells` releases any open legacy frame DC via `pal.abortFrame(&s.st)` before `presentCellsD3d7`; (2) release open legacy DC on D3D7 `gfxPresentCells` early invalid/empty-surface returns; (3) release open legacy DC on D3D7 `gfxScrollCells` before `pal.scrollBackend`/`d3d7CellScroll`. No caller edits (`cell_layer.zig`/`ui_gfx.zig`), no `std_gfx_pal.zig`/`std_gfx_core_pal.zig` changes; docs/tests/seed-v185/package refresh/target-under validation per F1 plan; no target PASS until evidence.

### Task I2: D5 target evidence/FPS report update and undersanded verify failure investigation (inserted before D5; operator ruling 2026-12-23)

Operator ruling 2026-12-23 (D5 target math/performance): record target evidence and FPS math in `docs/development/ddraw-d3d7-validation.md`; where results are pixel-accurate and D3D7 is faster than the legacy baseline (real first version), performance is good enough; remaining shared/D3D7 overhead (idle/mouse/z9gb scale1/gfx_demo overhead etc.) is deferred to a future overhead-investigation case. Proceed to investigate the undersanded `VERIFY FAIL presenter stats zero presents` blocker; no source fix until operator approval of I2 recommendation.

**Files:**
- Update `docs/development/ddraw-d3d7-validation.md` with F1 under target evidence, full D5 target matrix results, FPS/per-frame math, baseline/shared comparison, pixel-accuracy status, operator good-enough/deferred-overhead ruling, and current STOP-present status/no target PASS.
- Output report `.superpowers/sdd/2026-12-20-ddraw-shared-presentation-plan/task-I2-report.md` containing the undersanded verify failure root-cause analysis and exact minimal F2 fix recommendation.
- Read-only investigation for undersanded; no source/test/script/seed/package edits, no commit, no target/under run.

**Interfaces:**
- Consumes: target evidence in `/workspace/znineeight/lin_bin/ddrawstop/final_v185/d5_out` and `d5_out_onlyunder`; baseline `/workspace/znineeight/lin_bin/ddrawstop/baseline/00.txt` and shared `/workspace/znineeight/lin_bin/ddrawstop/shared_v184/00.txt`; STOP targets; D5 validation criteria; F1 commit/evidence.
- Produces: updated validation report with actual numbers/analysis; undersanded root cause confirmed with exact file/line evidence; minimal F2 scope/tests/docs/seed-package/target-rerun implications; HARD STOP for operator approval before F2.

- [ ] **Step 1:** Record F1 under target evidence and full D5 results/FPS math in validation doc, comparing each scenario to baseline legacy and shared CPU; list pixel-exact checks, passes, and remaining failures (`present_bench_gdi`, cell/z9gb speed exceptions, undersanded verify failure, D5 pending/no PASS).
- [ ] **Step 2:** Investigate `undersanded: VERIFY FAIL presenter stats zero presents` read-only: confirm exact root cause/file lines, confirm F1 crash markers/no `under_crash.txt`, and propose minimal authorized F2 fix scope, tests/docs, seed/package refresh, and fresh-boot target rerun.
- [ ] **Step 3:** Write `task-I2-report.md` with findings/recommendation; stop for operator approval before any F2 source change.

### Task F2: Undersanded path-aware presenter reporting fix (operator-approved I2 Option 1; inserted before D5)

Operator ruling 2026-12-23 (I2 Option 1 approval): fix undersanded presenter reporting only in `examples/z98/undersanded/frame_gfx.zig` so `presenterName`, `presenterFallback`, and `presenterStats` follow the path that actually presented (cell when no attached px exists or the cell path presented; attached px only when the pixel path presented). Preserve rendering behavior, `pxFrameOk`, geometry, stdlib/PAL, and existing source-shape strings; no `app.zig`/stdlib/seed rotation changes. Add focused RED/GREEN test coverage and minimal README update; rebuild final_v185 package for updated under.exe preserving evidence; fresh-boot target under-only rerun remains operator-pending with warning/no target PASS claim. D5 remains STOP-present until target evidence and separate present_bench_gdi decision.

**Files:**
- Source: `examples/z98/undersanded/frame_gfx.zig` only.
- Tests: `examples/z98/undersanded/tests/px_test.zig` focused source/pure contract check.
- Docs: minimal `examples/z98/undersanded/README.md`; update `docs/development/ddraw-d3d7-validation.md` F2 status/package evidence pending target (uncommitted).
- Seed/package: no stdlib change → no seed v185 re-rotation; rebuild `final_v185` package from post-F2 source with final source_head, install worktree/main preserving evidence dirs and `w_diag`; verify/hooks.

**Interfaces:**
- Consumes: I2 report + operator approval; F1 crash-fixed under markers/no under_crash; target evidence `d5_out`/`d5_out_onlyunder`.
- Produces: path-aware presenter info/fallback/stats routing; focused regression coverage; package refresh; target under rerun pending operator; no target PASS claim.

- [ ] **Step 1:** Add RED contract/source check for path-aware presenter reporting; run pre-fix to show expected fail.
- [ ] **Step 2:** Implement Option 1 in `frame_gfx.zig`, preserve existing source-shape strings/rendering; update README minimally.
- [ ] **Step 3:** Run focused tests, headless metrics/under build+Win9x import gate, fresh seed fixed-point closure check, package rebuild/verify 48/0/hooks 24/0 sequentially; preserve main evidence; commit only source/test/README.
- [ ] **Step 4:** Stop for operator fresh-boot target under rerun with warning/no target PASS; record pending status honestly.

### Task F2R: Under verify path-aware hash/checks extension and present_bench_gdi waiver (operator-approved; inserted before D5)

Operator ruling 2026-12-23: (1) waive/discard `present_bench_gdi` pixel portion as a validation-harness limitation (forced GDI/software has no DDraw standalone pixel window for `gfxPxOpenRgb32`; six GDI cell scenarios passed; not a D3D7 objective failure; document the gap, no GDI pixel-window implementation required). (2) approve F2 extension for path-aware undersanded verify: actual presented path determines hash source and expected hash (cell path hashes cell grid/`gfxDumpGrid` against correct cell-path expected hash; pixel path keeps attached pixel surface hash/constants), and pixel-only checks (`damage_count`, `gfxPxNeedsFullRepaint`) run only on the pixel path. Derive/pin correct cell-path expected hashes deterministically; do not reuse pixel-path constants for cell path. If correct cell hashes cannot be established deterministically, HARD STOP/report.

**Files:**
- Source allowed: `examples/z98/undersanded/frame_gfx.zig`, `app.zig`, `bench_support.zig` only as needed; no stdlib/PAL/seed changes.
- Tests: `examples/z98/undersanded/tests/px_test.zig` (focused source/pure path/hash check); docs: `examples/z98/undersanded/README.md`, `docs/development/ddraw-d3d7-validation.md` (uncommitted; include present_bench_gdi waiver).
- Package: rebuild final_v185 package with updated under.exe at final source_head preserving evidence/w_diag; verify 48/0 hooks 24/0; no seed rotation.

**Interfaces:**
- Consumes: F2 commit d4ee2bd62, I2/F2 reports, target evidence, operator rulings above.
- Produces: path-aware verify hash/checks, correct cell expected hashes or HARD STOP, focused tests/docs, package refresh, target under rerun pending operator; no target PASS claim.

- [ ] **Step 1:** Add RED focused tests/source checks for actual-path hash selection, cell/pixel expected hashes, and pixel-only check gating.
- [ ] **Step 2:** Implement minimal F2R changes; derive/pin correct cell-path expected hash values deterministically and document basis; keep pixel path behavior/constants unchanged; update README/validation doc including present_bench_gdi waiver.
- [ ] **Step 3:** Run focused tests, metrics/under cross+import, seed fixed-point check, package rebuild/verify/hooks sequentially; preserve evidence; commit only source/test/README.
- [ ] **Step 4:** Stop for operator fresh-boot under-only target rerun with warning; no target PASS until evidence; D5 STOP-present.

### Task D5: D3D7 final validation, docs, and required seed v185

**Files:**
- Modify: `sf/docs/std_lib/gfx.md` final D3D7 behavior/fallback/presenters/filters/limits, `docs/sf/QUICK_REF.md`, `release/seed/CHANGELOG.md`, `scripts/win32_cross/prepare_p5_all_kit.sh` labels and minimal kit generation, `scripts/win32_cross/prepare_ddraw_stop_package.sh`, `scripts/win32_cross/refresh_ddraw_stop_manifest.sh`, `scripts/win32_cross/verify_ddraw_stop_package.sh` (authorized final-v185 validation package mode/commands/provenance), gate counts/fixture pins as needed, `docs/development/ddraw-d3d7-validation.md`.
- Test: full stdlib verify/crosscheck/bindings, fuzz/perf, all consumer tiers, seed build-from-seed/fixed point, kit import gate, operator Win98/P4/DD7 validation per STOP-approved targets.

**Interfaces:**
- Consumes: completed D1-D4 + D6; operator Win98/P4/DD7; approved targets. Since D3D7 changes frozen stdlib (`std_gfx_d3d7_pal`/presenter integration), v185 rotation is required; D6 re-rotates v185 in place from its stdlib changes before this final validation; if Phase D is cancelled at S2, this task and v185 do not run.
- Produces: final docs/seed v185, minimal final v185 bench package at ignored `lin_bin/ddraw_stop/final_v185/` (mode `final`, seed v185, fail-closed provenance/checksums, benchmark runtime only: needed `.exe`/ini/config/data/fixtures/assets + manifest/README/COMMAND.COM-safe validation script; no full source kit embedded), slim final kit generated by `prepare_p5_all_kit.sh` (prebuilt apps + ini/config + CRLF README + OWC/MSVC/MinGW compilation source/wrappers + per-app README; no tests/fixtures/cookbook or unused duplicate copies), operator-recorded hardware validation: D3D7 cell alignment/pixel-exactness, pixel scaling/filter, fallback/restore, scroll, performance/memory vs approved targets.

- [ ] **Step 1:** Build final seed C output; rotate v185 via `scripts/seed/archive_seed.sh ... --update-changelog --win9x-zip ...`; verify fixed point `f6f7fc8a…` and v185 package includes new modules; update QUICK_REF/CHANGELOG/kit labels/counts/gates.
- [ ] **Step 2:** Build final v185 minimal bench package (`prepare_ddraw_stop_package.sh final <v185-zig> <out>`) and slim final kit; operator runs mandatory Win98/P4/DD7 validation matrix recorded in `docs/development/ddraw-d3d7-validation.md` (presenters/fallback alignment, scaling, scroll, perf/memory vs STOP targets). Missing/failing hardware evidence = STOP-present; never claim PASS.
- [ ] **Step 3:** Run full verification/gates/fixture pin/diff-check; record final results/deferred items/READMEs/review report if workflow requires.
- [ ] **Step 4:** Commit: `chore(seed): rotate seed v185 for D3D7 presentation`. Stop; do not push.
Operator ruling 2026-12-23 (D5 closeout): accept post-F2R target undersanded stats (`undersanded_cell.txt`: rc OK, no VERIFY FAIL, cell_typing total_us=129618/cells=33/presents=30, cell_full total_us=524888/cells=72000/presents=30, presenter=d3d7 fallback=0); waive the direct-run evidence caveats (`hardware=unspecified`, no under_boot/under_crash markers) as script/set env omission error; use stats and close out D5. Combined with prior performance/deferred-overhead ruling and present_bench_gdi waiver, D5 is ACCEPTED/CLOSED; commit seed v185/D5 docs/scripts now. F1/F2/F2R remain implemented and host-verified; target under direct stats accepted. No fabricated results.
