# Shared Presentation Substrate (DDraw) Design

**Date:** 2026-12-20
**Status:** Approved design direction (Approach A: extract and reuse; one plan with hard STOP before D3D7); revised after independent plan review
**Source:** `examples/DDraw.txt`
**Plan:** `docs/superpowers/plans/2026-12-20-ddraw-shared-presentation-plan.md`

## 1. Intent

Move all GUI/TUI/gfx consumers in the repo onto one shared retained presentation substrate instead of each app repainting through immediate-mode GDI. Consequence: `z9edit` and all current UIs become faster, and a later D3D7 presenter can sit behind the same contract without app-specific drawing code.

Direct migration is required: apps/tools/tests move to the shared surface/presenter APIs; old apps are not left permanently on bespoke paint loops. `std_gfx` remains the window/event/theme/backend bridge and legacy compatibility surface.

## 2. Goals

- Extract reusable retained cell and pixel models from working code instead of rewriting from scratch.
- Make every current gfx consumer use the shared substrate directly (cell, pixel, hybrid, RGB32/scaled, and indirect popup consumers).
- Preserve visible UI, goldens, input/event semantics, and fallback behavior unless a change is explicitly approved.
- Provide one damage/presenter/scroll contract with CPU/memory/GDI/DD-software presenters first, then a conditional D3D7 presenter.
- Measure baseline and post-migration performance/memory per app scenario before asking the operator to approve D3D7.
- Freeze/rotate a seed after shared CPU+migration for the Win98/Pentium 4/DirectDraw7 STOP; rotate a second seed only if D3D7 changes stdlib (it does, so v185).

## 3. Non-goals / anti-goals

- No shaders, D3D8+, new rendering APIs beyond D3D7-class pre-transformed quads.
- No visible UI redesign, glyph/theme change, layout change, or editor semantic change.
- No unrelated compiler/stdlib fixes.
- No removal of GDI/memory fallbacks; no forcing pixel/image work through cells.
- No arbitrary-N window API: existing process shape is one cell `Gfx` instance and one pixel `Gfx` instance (standalone or attached), which covers main + QR popup and UnderSanded hybrid.
- No hidden memory-ceiling increase or silent golden/gate/seed rebaseline.
- Anti-goal: shipping D3D7 without operator Win98/P4 measurements and explicit approval.

## 4. Constraints and target profile

- Target hardware for STOP/D3D7: **Windows 98, Pentium 4, DirectDraw7 available**.
- Existing Z98 constraints: C89 emission profile, Win9x/no-CRT cross rules, fixed/static or arena/GPA allocation rules, no threads, no generics/tagged-union payload stores, existing module import conventions.
- Current stdlib is frozen at seed v183. Shared CPU work changes stdlib/apps; seed rotation is required after that phase. New stdlib modules must be added to by-path build/gate counts and `run_gfx_consumers.sh`/fixture lib refresh paths.
- Existing public fields/invariants used by apps/tests (`std_ui.Ui.front/back/widgets/states`, `std_gfx` open/event/dump/test hooks, `std_gfx_px` APIs, fixture/golden bytes) stay compatible unless a migration task explicitly updates a consumer with equivalent behavior.
- App launch/event/theme/clipboard APIs stay in `std_gfx`; apps stop calling direct paint primitives after migration.
- Memory is not capped by a new upfront ceiling: baseline and post-migration high-water (arena+GPA, BSS/RSS) are reported per app; operator judges worth at STOP.

## 5. Approaches considered

1. **A. Extract and reuse (chosen).** Extract cell front/back/diff/run logic from `std_ui` into a pure shared cell surface. Evolve `std_gfx_px`/`std_gfx_px_core` into the shared pixel surface (565 plus additive RGB32/scaled compatibility). Add one presenter/damage/scroll contract. Refactor `std_ui` widget rendering onto the shared cell model. Keep `std_gfx` as window/event/theme/bridge + compatibility. Migrate all consumers directly.
2. **B. New clean modules from scratch.** Cleaner names, but duplicates working code, larger regression surface, slowest benefit.
3. **C. Presenter-only overlay.** Smallest immediate change, but muddy cell/pixel boundaries and still needs a retained cell path for z9edit/direct apps.

## 6. Architecture

### 6.1 Layers and module responsibilities

- `sf/src/std_cell.zig` (new, pure): retained cell surface (`Cell`, `Surface`, `Rect`, `Run`, `DiffSink`, damage/diff/scroll/run coalescing, cell/token dumps). Caller-owned buffers; no heap/platform/widget dependencies.
- `sf/src/std_present.zig` (new, pure): `PresenterKind/Caps/Info/Stats`, fallback selection, glyph-cache slot math, shared `CellSink` contract, pure D3D7 geometry/alpha helpers.
- `sf/src/std_ui.zig`: widget layout/input/modal engine stays; owns cell buffers and uses `std_cell` helpers/views. Additive shared draw path (`uiDrawShared`) for adapter migration; legacy `UiBackend` path remains compatible. Public fields/semantics preserved.
- `examples/z98/common/ui_gfx.zig`: std_ui-to-gfx adapter; migrates to `uiDrawShared`/shared `CellSink` (run-based), no per-cell `gfxDrawText`.
- `sf/src/std_gfx.zig` + PAL (`std_gfx_pal.zig`, `std_gfx_core_pal.zig`, `std_gfx_text_pal.zig`): window/event/theme/clipboard bridge and shared CPU cell presenter. Existing immediate APIs remain compatibility/tests; direct apps use shared cell surface/presenter APIs. Retains DD7 software-blit path, GDI fallback, memory mode; adds precomposited glyph cache for resolved palette cells.
- `sf/src/std_gfx_px_core.zig` / `std_gfx_px.zig`: retained pixel surface/presenter shared by `z98view`, `undersanded`, resident QR popup, `z9gb` (RGB32+scale) and tests. Preserves 565 memory/GDI/DD-software paths; adds additive RGB32 surface and CPU/GDI nearest-neighbor scaling (scale 1..4) for `z9gb` before D3D7; damage/stats/restore/full-repaint contract.
- `sf/src/std_gfx_d3d7_pal.zig` (new, Phase D only): D3D7 device/atlas/quad presenter leaf behind the same presenter contract; dynamic existing `ddraw.dll`/DD7 path; fallback on failure.
- `std_resident_pal.zig`: QR popup uses shared pixel presenter.
- `std_ddraw.zig`: compatibility/probes only; app `z9gb` migrates to shared pixel presenter.

### 6.2 Models, ownership, fallback, scroll

- Cell model: `Cell { ch:u8, fg:u8, bg:u8, attr:u8 }`; values are palette indices 0..15 at presentation time (semantic token→palette conversion happens in `ui_gfx` adapter before presenter/cache; existing `std_gfx` direct surfaces use palette indices). Front/back caller-owned arrays, forced damage rects, horizontal diff runs, vertical row scroll, deterministic dumps. New shared cell APIs use blank cells `ch=' '`, `attr=0`; `surfaceClear(s,bg)` sets `fg=0,bg=bg`; `surfaceFillRect(...,fg,bg)` sets blank cells `fg=fg,bg=bg`. Existing `std_ui` preserves its current `ch=0` blank/zero/exposed-scroll convention and dump goldens; it uses `std_cell` diff/run/scroll helpers without changing its painting/blank-cell semantics.
- `std_cell.Run { x:u16, y:u16, len:u16, fg:u8, bg:u8, attr:u8, cells:[]const Cell }`; `cells` aliases the contiguous back-surface row slice, valid until the next paint/mutation; presenters consume synchronously. `DiffSink` callbacks receive `*const Run`/`*const Rect`.
- Pixel model: shared pixel surface with RGB565 (existing) and additive RGB32 formats; `PixelFormat = enum(u8){ rgb565, rgb32 }`; damage/present/restore/full-repaint; CPU/GDI nearest scaling for RGB32 scale 1..4 preserves `z9gb`. Layer rule (operator ruling 2026-12-21, Option A): pure pixel core/math owns no memory canvas/heap/platform backing; the pixel facade/wrapper owns lazy GPA or caller-owned memory backing; generic Win32/DDraw surface helpers live in core PAL; cell `std_gfx`/`std_gfx_pal` must not import pixel PAL/core.
- Process shape: one cell `Gfx` instance and one pixel `Gfx` instance per process. Pixel may be standalone (`z98view`, QR popup) or attached to the cell window (`undersanded` hybrid, `gfxPxAttach`). Hybrid window presents either cell layer or attached pixel layer per frame (per existing app mode logic); switching layers/modes forces full invalidation; no simultaneous alpha composition promised. QR popup can coexist with a cell main window using the separate pixel instance.
- Glyph cache: cell-presenter owned, opened lazily on first windowed cell present and freed on cell `gfxClose`; process-wide sharing beyond the cell instance is not promised (pixel glyph paths stay pixel-owned). `GLYPH_CACHE_SLOTS=8192`, `GLYPH_ENTRY_BYTES=512`, byte size 4 MiB; lazy `std_gpa.Gpa` allocation with explicit owner (including lazy tag state under the same owner, freed on close); allocation failure or `Z98_GFX_NO_GLYPH_CACHE=1` forces existing atlas/run fallback. Cache key `(ch, palette_fg, palette_bg)` where chars 32..126 and palette 0..15; cache only when cell metrics `cw<=8 && ch<=16`, otherwise fallback. Invalidate on open/theme/close; not edit/scroll. `present_bench`/stats report hit/miss rate; threshold measured rather than hardcoded without evidence.
- D3D7 atlas is separate from CPU precomposed cache: one-time GDI mask bake (CPU mask remains 4 KiB) into a 1024x32 runtime-selected atlas (256 8x16 slots with 95 ASCII used), white RGB with alpha from mask, point filtered/no mips, vertex diffuse supplies fg color and background quads use bg. Preferred/default format is `A8R8G8B8` (128 KiB, RGBA 8:8:8:8, masks R`0x00FF0000` G`0x0000FF00` B`0x000000FF` A`0xFF000000`); verified fallbacks are `A4R4G4B4` (64 KiB, masks R`0x0F00` G`0x00F0` B`0x000F` A`0xF000`) and `A1R5G5B5` (64 KiB, masks R`0x7C00` G`0x03E0` B`0x001F` A`0x8000`). Per open, perform `CreateSurface`, validate the returned surface desc, and run an actual alpha-render self-test (on/off texels, bind, alpha-tested quad, offscreen readback) before selecting one format per open; re-probe on restore/loss. If no candidate passes, disable the D3D7 cell path and use the existing glyph/CPU -> GDI -> memory fallback with honest fallback reporting; no color-key. CPU cache remains precomposed 32bpp BGRX for fast memcpy; both derive from the same GDI glyph mask/metrics.
- Presenter chains: pre-D3D7 cell memory/headless, glyph/CPU (DD7 software-blit + GDI fallback); pixel memory/DD7-software/GDI. After D3D7: D3D7 -> glyph/CPU -> GDI -> memory. Startup selection plus transparent runtime fallback on open/device/surface failure; existing `Z98_GFX_SOFTWARE=1`, `Z98_GFX_FORCE_DDRAW=1`, and `Z98_GFX_FORCE_TEXT_FALLBACK=1` behavior/test hooks are preserved; optional `Z98_GFX_PRESENTER=auto|gdi|glyph|memory|d3d7` for tests. Apps may query presenter info/caps/stats; correctness must not require hardware features.
- Retained backing/invalidation: `std_cell.Surface` has `generation:u32`; `gfxPresentCells` compares it with the cell `Gfx` presenter generation. `gfxInvalidateAll(g)` increments generation; resize/theme/focus-restore/surface-loss/fallback calls it, so any surface presented afterward is fully invalidated and repainted. Legacy immediate APIs keep their behavior; `gfxScroll` on DD7 continues returning false for compatibility.
- Scroll ownership: single owner per stage. `std_cell.surfaceScroll` shifts caller surface front/back ghost rows and forces exposed band only; it never touches a backend. `gfxScrollCells(g, surface, rect, dy)` asks the presenter backend to shift output once; on success it calls `surfaceScroll` once; on failure it invalidates/forces full redraw without shifting. `std_ui.uiDrawShared` uses this via `CellSink.scroll_fn`; legacy `UiBackend` path keeps existing behavior. Every optimization must equal full repaint including cursor/selection/bracket/gutter overlays.
- D3D7 device: one static D3D7 device/presenter state per process matching existing Gfx singletons; `D3d7Config { hwnd:*void, ddraw7:*void, primary:*void, client_w:u32, client_h:u32, atlas_w:u16, atlas_h:u16 }`; device via existing dynamic `ddraw.dll` `DirectDrawCreate` -> `IDirectDraw7::QueryInterface(IID_IDirect3D7)` -> `CreateDevice(IID_IDirect3DHALDevice, offscreen 16bpp 565 render target)`; present uses DD7 `Blt` offscreen->primary under existing `DDSCL_NORMAL` discipline (no Flip/back buffer/CoInitialize). D3D7 render target cannot be sampled while written; GPU scroll uses a second offscreen copy target/surface when available within presenter budget, else full redraw/CPU fallback. Atlas/vertex formats: pre-transformed `XYZRHW|DIFFUSE|TEX1` 28-byte vertices, alpha test not blend; flush bounded vertex batches. Pixel D3D7 textures use approved 565/RGB32 texture formats; RGB32 pixel presentation keeps a 32bpp BGRX source texture and uses a primary-matched render target within the same static D3D7 state (16bpp 565 when the primary is 565; 32bpp BGRX when the primary is 32bpp), presented by direct same-format Blt with no system-memory staging or VRAM readback; cell/RGB565 keep the 16bpp 565 target; RGB32 non-565-representable exactness is verified on an unpresented 32bpp BGRX offscreen target and the presented 32bpp-texture->565-target/primary path is verified separately; hardware bilinear scaling filter approved at STOP.
- Legacy compatibility bridge: `gfxPresentCells` mirrors last committed surface chars into legacy `GfxState.cells` (clipped to grid) so `gfxDumpGrid` remains truthful for migrated direct apps. Fixed `GfxWork` mirror mapping: `presents = PresenterStats.presents`; `clean_skips = PresenterStats.clean_skips`; `forced_presents = PresenterStats.forced_presents`; `fill_calls = PresenterStats.fill_calls`; `text_runs = PresenterStats.cell_runs`; `text_uploads = PresenterStats.glyph_cache_misses` (each miss bakes/uploads a cache entry); `text_glyph_blits = PresenterStats.glyph_blits`; `text_bg_fills = 0` (legacy reserved zero; shared backgrounds counted via `fill_calls`). `gfx_demo` work assertions are updated to this documented mapping while its grid golden stays byte-identical. `std_ui`/token dumps read their own front buffers unchanged (semantic tokens); `ui_gfx` adapter owns GPA-allocated palette shadow cell buffers (`front`/`back`, max UI_MAX_CELLS each) converted from the semantic surface before shared presentation, freed by `ui_gfx.close`; dumps still read Ui semantic front.

### 6.3 Shared contracts

`std_cell.Surface` (caller-backed):
- `surfaceInit(surface, front, back, cols, rows) bool`: validates `cols*rows` fits both slices; resets buffers/force state/generation.
- `surfaceClear(surface, bg)` / `surfaceFillRect(surface, x,y,w,h,fg,bg)` / `surfaceDrawText(surface, x,y,text,fg,bg)` write `back` with clipping and ASCII sanitization matching current behavior; blank cell values pinned in §6.2.
- `surfaceInvalidate(surface, x,y,w,h)` records forced damage (max 32 rects; overflow→`force_all`); `surfaceInvalidateAll(surface)`.
- `surfaceScroll(surface, x,y,w,h,dy,bg) bool`: shifts both front/back ghost rows inside clipped rect, fills/forces exposed band, returns false on invalid geometry; caller paints exposed content before diff; no backend calls.
- `DiffSink { ctx:*void, run_fn: fn(*void,*const Run) bool, rect_fn: fn(*void,*const Rect) bool }`; `surfaceDiffEmit(surface, sink) bool`; `surfaceDiff(surface, runs[], rects[], out:*Damage) bool` collector; `surfaceCommit(surface)` copies back→front and clears forced damage.
- `surfaceDumpCells`/`surfaceDumpTokens` match `std_ui` formatting for compatibility.

`std_present`:
- `PresenterKind = enum(u8){ memory, glyph, gdi, d3d7 }`, `PresenterCaps { hardware_scroll, hardware_scale, glyph_cache }`, `PresenterInfo { kind, caps, name }`, `PresenterStats { presents, clean_skips, forced_presents, changed_cells, cell_runs, glyph_blits, glyph_cache_hits, glyph_cache_misses, fill_calls, scroll_calls, scroll_ok, pixel_rects, present_ticks }`.
- `choosePresenter(preferred, available_mask)` fallback bits `1=memory,2=gdi,4=glyph,8=d3d7`; `glyphSlot(ch,fg,bg)` deterministic final palette-key index; constants pinned above.
- `CellSink { ctx:*void, scroll_fn: fn(*void,*std_cell.Surface,i32,i32,i32,i32,i32) bool, present_fn: fn(*void,*std_cell.Surface) bool }`; used by `std_ui.uiDrawShared` and adapters.
- Pure D3D7 helpers in `std_present`: runtime-selected atlas packing/format helpers for A8R8G8B8 (preferred, masks R`0x00FF0000` G`0x0000FF00` B`0x000000FF` A`0xFF000000`), A4R4G4B4 (masks R`0x0F00` G`0x00F0` B`0x000F` A`0xF000`) and A1R5G5B5 (masks R`0x7C00` G`0x03E0` B`0x001F` A`0x8000`) conversions from 1bpp GDI masks, returned-desc validation/alpha-render self-test helpers, vertex/quad coordinate helpers, and fallback/selection helpers; testable on host.

`std_gfx` additive APIs (existing calls preserved):
- `gfxPresenterInfo(g)`, `gfxPresenterStats(g,out)`, `gfxPresentCells(g,surface)`, `gfxScrollCells(g,surface,x,y,w,h,dy) bool`, `gfxInvalidateAll(g)`; `gfxCellSink(g, out:*std_present.CellSink)`.
- `gfxShow` legacy `gfxDumpGrid`/`GfxWork` mirror behavior from §6.2.

`std_gfx_px` additive APIs (existing calls preserved):
- `gfxPxPresenterInfo(g)`, `gfxPxPresenterStats(g,out)`, `gfxPxDamage(g,x,y,w,h)`, `gfxPxWindowHandle(g) *void` (native HWND for z9gb DInput/DSound; null/0 in memory mode);
- RGB32/scaled CPU path: `gfxPxOpenRgb32Memory(w,h)`, `gfxPxOpenRgb32(title,w,h)`, `gfxPxRgb32Lock(g) ?[]u32`, `gfxPxRgb32Unlock(g) void`, `gfxPxPresentScaled(g,scale:u8,filter:u8) bool` (nearest CPU/GDI/DD7-software, scale 1..4; memory mode supported for tests). Existing 565 surface APIs remain.

`std_gfx_d3d7_pal` (Phase D; selected static singleton):
- `D3d7Error`, `D3d7Config` above, `D3d7 { opaque:*D3d7State }`; `d3d7Open(cfg:*const D3d7Config) D3d7Error!D3d7`, `d3d7Close(d:D3d7)`, `d3d7Lost(d) bool`, `d3d7Restore(d) bool`;
- cell: `d3d7CellBegin(d) bool`, `d3d7CellRuns(d, runs:[]const std_cell.Run, cols:u16, rows:u16) bool`, `d3d7CellScroll(d,x,y,w,h,dy) bool`, `d3d7CellEnd(d) bool`;
- pixel: `d3d7PixelCreate(d, format:u8, w:u32, h:u32) bool`, `d3d7PixelUpdate(d, pixels:[]const u8, pitch:u32) bool`, `d3d7PixelPresent(d,x,y,w,h,sx,sy,sw,sh,filter:u8) bool`, `d3d7PixelDestroy(d)`.
- Exact COM GUID/vtable slot constants follow manual COM pattern of `std_gfx_core_pal`/`std_ddraw_pal`; no new DLL import expected (ddraw.dll already dynamic).

### 6.4 Scope / consumer inventory

Directly migrate:
- Cell/std_ui adapter: `common/ui_gfx.zig`, `ui_app.zig`, `z98irc`, `z98gem`, `z98dav`, `z98feed`, `z98epub`, `z98print`.
- Direct cell: `z9edit`, `gfx_demo`, `qrtool --show`, common tests/stubs, backend fixtures.
- Pixel: `z98view`, `z9gb` (raw `std_ddraw`→shared RGB32+scaled pixel presenter), `std_resident_pal` QR window and indirect popup consumers `z98clip`/`z98drop`/`z98res`; `z98feed` popup path.
- Hybrid: `undersanded` (cell+attached pixel), plus any confirmed by evaluation.
- Capture-only (not presentation): `std_gdi_capture` consumers `z98wall`, `z98shot`, `pixel_source_win`.

Early evaluation confirms every symbol hit and updates waves if any consumer is missed.

## 7. Plan shape and hard STOP

One plan:
1. **E — Evaluation/baseline:** migration evaluation/blast-radius report; metrics harness schema v2; per-app STOP measurement hooks and baseline executable manifest/package (z9edit, gfx_demo, z98view, undersanded, z9gb, benchmark, plus kit). Baseline built with seed v183 and preserved outside source under ignored `lin_bin/ddraw_stop/baseline/` with checksums/commands.
2. **C — Shared CPU substrate:** `std_cell`, `std_present`, `std_ui` shared path, `std_gfx` cell presenter/glyph cache/bridge, `std_gfx_px` shared pixel/presenter + RGB32/scaled path, shared bench mode, backend fixture runner.
3. **M — Direct migration:** all consumers above; z9edit dirty/token work; gfx_demo/qrtool; z98view; undersanded; z9gb; resident QR popups; backend fixtures/tests; each migration task records baseline/post metrics evidence.
4. **S — Freeze/STOP:** docs/gates/fixtures updated; frozen **seed v184** rotated and kit + extra app STOP executables built into `lin_bin/ddraw_stop/shared_v184/` with manifest/checksums; **HARD STOP**: operator runs baseline vs shared on Win98/P4/DD7 with schema-v2 metrics + visual checks for all listed apps, supplies data, decides worth/memory and D3D7 targets. No D3D7 implementation before approval.
5. **D — Conditional D3D7:** device/atlas core + alignment fixture; cell quad presenter; pixel/scaling presenter; GPU scroll/fallback/restore; final validation/docs and **seed v185** rotation (required because D3D7 changes frozen stdlib); operator Win98/P4/DD7 hardware validation deferred to D5 single final matrix (operator ruling 2026-12-22, Option B), with D1-D4 host/headless/forced-fallback checks and per-task commits.

If operator rejects continue, plan ends after S; D3D7 and v185 are cancelled.

## 8. Success criteria and measurement

Baseline/post schema v2 per scenario: exact field order `PRESENT_METRIC\tversion=2\tmode=<legacy|shared>\tscenario=<name>\tapp=<id>\thardware=<id>\tpresenter=<kind>\tfallback=<0|1>\tcells=<u32>\truns=<u32>\tpresents=<u32>\tskips=<u32>\tglyph_blits=<u32>\tglyph_hits=<u32>\tglyph_misses=<u32>\tfills=<u32>\tscroll_us=<u64>\tpaint_us=<u64>\tpresent_us=<u64>\ttotal_us=<u64>\tmem_bytes=<u64>`; exact scenario order `cell_typing`, `cell_mouse_move`, `cell_scroll`, `cell_full`, `cell_theme`, `cell_idle`, `pixel_pan`, `pixel_scale`. Per-app captures cover z9edit, gfx_demo, z98view, undersanded, z9gb and kit apps/visual checks; windowed target runs measure real GDI/DDraw present cost, headless runs verify counts/hashes.

Correctness gates: existing goldens/token dumps/screenshots preserved; all presenters share token golden text checks; D3D7 cell output pixel-exact vs CPU on same machine; pixel unscaled/nearest exact; scaled uses STOP-approved filter; legacy `GfxWork`/`gfxDumpGrid` mapping tested; all consumers migrated; Win9x import gate; full stdlib/fixture/tier gates; no direct app backend draw/glyph raster/scroll.

STOP acceptance: frozen v184 kit + baseline/shared executables/manifests; operator data/visual checks; explicit PROCEED/STOP and approved D3D7 targets; if PROCEED D1-D4 commit on host/headless/forced-fallback checks; D5 operator hardware validation mandatory (single final matrix; operator ruling 2026-12-22, Option B).

## 9. Risks and hard stops

Risks: `std_ui` internals/fields used directly; DD7/GDI/theme/glyph cache semantics; RGB32 scaling compatibility; hybrid layer switching; static singleton/lifetime; Win9x import/RSS/BSS gates; D3D7 alignment/alpha/lost surfaces/scroll copies.

Hard stops: unapproved golden/behavior change; missed consumer; failed C89/Win9x/gate; memory/perf cost rejected at STOP; missing/failing operator hardware evidence; unapproved fixture/gate/seed rebaseline; contradiction in API/ownership/scope.

## 10. Decisions settled

- Approach A extract/reuse; direct migration all consumers; one plan with hard STOP.
- Process model one cell + one pixel Gfx (standalone/attached); QR popup uses pixel instance; no arbitrary-N window API.
- Existing DD7 software path retained pre-D3D7; legacy `gfxScroll` behavior preserved; shared scroll single-owner via `gfxScrollCells`.
- Glyph cache cell-owned lazy GPA 4 MiB (512-byte 32bpp BGRX entries plus lazy tag state), final palette key, 8x16 max, allocation-failure/theme/open/close handling; D3D7 uses separate runtime-selected luminance-alpha atlas (preferred A8R8G8B8 128 KiB; verified A4R4G4B4/A1R5G5B5 64 KiB fallbacks; per-open CreateSurface + returned-desc validation + actual alpha render self-test; one selected format per open; re-probe on restore/loss; existing glyph/CPU -> GDI -> memory fallback if none pass; no color-key; CPU mask 4 KiB) + vertex diffuse. Operator ruling 2026-12-21: Option B preserves exact 24-bit theme colors and bulk-copy semantics with existing 32bpp cell output.
- `std_ui` shared path via `uiDrawShared`/`CellSink`; legacy `UiBackend` remains compatible.
- Pixel model adds RGB32 + CPU/GDI nearest scaling for z9gb pre-STOP.
- Legacy dump/GfxWork mirror mapping pinned; gfx_demo work assertions updated explicitly, grid golden unchanged.
- Measurement schema v2 + per-app baseline/shared packages/manifests under `lin_bin/ddraw_stop/`; operator STOP decision.
- Seed v184 after shared CPU phase; seed v185 required in D5 because D3D7 changes stdlib (cancelled if STOP).
- Operator ruling 2026-12-22 (Option B): defer all D3D7 operator Win98/P4/DD7 hardware validation to D5 single final matrix; remove D2 pre-batching hardware gate; missing/failing D5 evidence remains STOP-present.
- Operator ruling 2026-12-22 (Option A, D3; presented-target rule amended 2026-12-23): originally kept the 16bpp 565 offscreen target for cell/RGB565 and used a format-matched 32bpp BGRX offscreen target for RGB32 pixel presentation; the 2026-12-23 amendment below changes the presented RGB32 target to primary-matched format with direct same-format Blt.
- Operator ruling 2026-12-22 (D5 final package/kit): authorized minimal updates to DDraw STOP package/verify/refresh scripts for mode `final`/seed v185 at ignored `lin_bin/ddraw_stop/final_v185/`; final bench handoff is minimal benchmark runtime (needed `.exe`/ini/config/data/fixtures/assets + manifest/README/COMMAND.COM-safe validation script, no full source kit embedded); kit generator emits slim kit (prebuilt apps + ini/config + CRLF README + OWC/MSVC/MinGW compilation source/wrappers + per-app README; no tests/fixtures/cookbook/unused duplicate copies).
- Operator ruling 2026-12-22 (Task D6 compatibility; target-gate wording amended 2026-12-23): use capability-based DirectDraw7 acquisition (prefer DirectDrawCreateEx + QI IDirect3D7, fallback legacy DirectDrawCreate+QI; no OS/DX/GPU checks), runtime HAL/primary-matched-render-target/32bpp-offscreen-exactness/texture/POT capability gates/fallback, and metric-driven D3D7 cell geometry from actual GDI cell metrics within the 8x16 atlas-slot range; D6 stdlib changes re-rotate uncommitted v185 in place (no v186; seed v185 committed only after D5 target PASS); focused verification only.
- Operator ruling 2026-12-23 (D6R13 atlas formats): authorize runtime-selected D3D7 cell atlas formats with A8R8G8B8 preferred/default (128 KiB), verified A4R4G4B4 and A1R5G5B5 fallbacks (64 KiB each), per-open CreateSurface + returned-desc validation + actual alpha render self-test, one selected format per open, re-probe on restore/loss, existing glyph/CPU -> GDI -> memory fallback if all fail, no color-key, and 4 KiB CPU mask. D6R11 target probe showed atlas binding correct but explicit video-memory create for A4/A1 fails DDERR_INVALIDPIXELFORMAT while A8 default/video create succeeds in local video memory.
- Operator ruling 2026-12-23 (Option A amendment, D3): amend the 2026-12-22 presented RGB32 target rule: keep the 32bpp BGRX RGB32 source texture, but match the presented D3D7 render target to the primary format (16bpp 565 when the primary is 565; 32bpp BGRX when the primary is 32bpp) and present by direct same-format Blt with no system-memory staging or VRAM readback; cell/RGB565 keep the 16bpp 565 target. Verify non-565-representable RGB32 exactness on an unpresented 32bpp BGRX offscreen target and separately verify the presented 32bpp-texture->565-target/primary path.
- Operator ruling 2026-12-23 (under D3D7 cell-present crash diagnostics and I1/F1 tasks): record D6R-DIAG diagnostic fixes/evidence (under SEH/append markers, late rearm/stack walk, w_sfdbg, w_diag handoff; `0xe06d7363` in `D3DIM700.DLL` at `SetRenderTarget` from `d3d7CellBegin` after `gfxBeginFrame`-held frame DC), insert Task I1 frame-DC ownership pattern audit before Task F1 remediation and D5; no target PASS claimed and D5 target gate remains STOP-present.
- Operator ruling 2026-12-23 (F1 extension after I1): accept I1 only-pattern determination (unmatched legacy frame-DC release gap in `gfxPresentCells` D3D7 branch, manifested by `cell_layer.beginFull` and `ui_gfx.fullSurfaceClear`) and authorize F1 source scope limited to `sf/src/std_gfx.zig` items 1-3: (1) release open legacy frame DC via existing `pal.abortFrame(&s.st)` before D3D7 `presentCellsD3d7`; (2) release open legacy DC on D3D7 `gfxPresentCells` early invalid/empty-surface returns; (3) release open legacy DC on D3D7 `gfxScrollCells` before `pal.scrollBackend`/`d3d7CellScroll`. No caller edits (`cell_layer.zig`/`ui_gfx.zig`) and no `std_gfx_pal.zig`/`std_gfx_core_pal.zig` changes; docs/tests/seed-v185/package refresh and fresh-boot target under validation remain per F1 plan with no target PASS claim until evidence.
- Operator ruling 2026-12-23 (D5 target math/performance): record D5 target evidence and FPS math in `docs/development/ddraw-d3d7-validation.md`; where results are pixel-accurate and D3D7 is faster than the legacy baseline (real first version), performance is good enough; remaining shared/D3D7 overhead (idle/mouse/z9gb scale1/gfx_demo overhead etc.) is deferred to a future overhead-investigation case. Add Task I2 to record the report and investigate the undersanded `VERIFY FAIL presenter stats zero presents` blocker; no F2 source fix until operator approval of I2 recommendation; D5 target gate remains STOP-present, no target PASS claimed, seed/package artifacts remain uncommitted until D5 PASS.
- Operator ruling 2026-12-23 (I2 Option 1 approval / F2): approve path-aware undersanded presenter reporting in `examples/z98/undersanded/frame_gfx.zig` only (presenterName/Fallback/Stats follow actual presented path; cell when cell layer presented/attached px not presenting; pixel only when pixel presented), focused tests/README, rebuild final_v185 package with updated under.exe preserving evidence, no stdlib/seed rotation; fresh-boot target under rerun remains operator-pending/no target PASS; D5 remains STOP-present pending target evidence and separate present_bench_gdi decision.
- Operator ruling 2026-12-23 (F2 verify extension + present_bench_gdi waiver): waive/discard `present_bench_gdi` pixel portion as validation-harness limitation (forced GDI/software cannot open standalone `gfxPxOpenRgb32` requiring DDraw/D3D7; GDI cell fallback passed; not D3D7 objective failure; document gap). Approve F2R path-aware undersanded verify: hash source/expected hash and pixel-only checks follow actual presented path; cell path uses correct cell-grid expected hash (not pixel-path constants); no stdlib/seed rotation; package rebuild and target under rerun pending operator; no target PASS; D5 STOP-present until target evidence.
- Operator ruling 2026-12-23 (D5 closeout): accept post-F2R target undersanded stats (`undersanded_cell.txt`: rc OK, no `VERIFY FAIL`, `cell_typing total_us=129618/cells=33/presents=30`, `cell_full total_us=524888/cells=72000/presents=30`, `presenter=d3d7 fallback=0`); waive direct-run evidence caveats (`hardware=unspecified`, no under_boot/under_crash markers) as script/set env omission error; use stats and close out D5. With prior performance/deferred-overhead ruling and present_bench_gdi waiver, D5 is ACCEPTED/CLOSED; commit seed v185/D5 docs/scripts now; no fabricated results.
- Evaluation tasks lock migration path/blast radius/success metrics before implementation waves.

## 11. Left to the implementation plan

Exact task-level files/signatures/tests/commands, gate-count/fixture updates, benchmark/app hook implementation, COM vtable constants/device/atlas/scroll algorithms, and STOP-approved D3D7 thresholds. Any missing D3D7 target/evidence is STOP-present.
