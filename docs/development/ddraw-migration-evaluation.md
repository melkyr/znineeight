# DDraw Shared Presentation Migration Evaluation and Blast-Radius Lock

Status: E1 evaluation complete (evaluation/report only; no source behavior changes).
Plan: `docs/superpowers/plans/2026-12-20-ddraw-shared-presentation-plan.md`, Task E1.
Spec: `docs/superpowers/specs/2026-12-20-ddraw-shared-presentation-design.md`.
Source material: `examples/DDraw.txt` (read from workspace root `/workspace/znineeight/examples/DDraw.txt`; the worktree does not track this source file).
Execution base: HEAD `47a0daed5` (preflight ruling: plan-brief base line `19af51e0` is stale; both are seed v183 lineage; inventory uses current HEAD).
Seed baseline: v183 verified; archive md5 `87cc316158d6f5c59240387a04c43cda`; fixed point `f6f7fc8adecc6c38802e2acfa04000aa`.

This report is the migration evaluation and blast-radius lock for Phase E. It does not
implement the shared substrate or migrate any consumer. It records the complete symbol/import
inventory, consumer classifications, exact call-site map, existing tests/goldens/hooks,
migration waves, schema-v2 measurement protocol, baseline/shared package layout, risk register,
and STOP conditions. Any consumer missed here or any contradiction discovered during later work
is STOP-present per the plan and spec.

## 1. Scope, Binding Rules, and Classification Rules

Binding rules used for this evaluation:

- Direct migration applies to every current presentation consumer: cell/std_ui adapter apps,
  direct-cell apps, pixel apps, hybrid apps, and indirect resident QR popup consumers.
- Capture-only `std_gdi_capture` consumers (`z98wall`, `z98shot`, `pixel_source_win`) are not
  presentation layers and are excluded from migration. `z98view` also imports
  `std_gdi_capture` only for work-area/screen-metric queries; `z98view` itself is a pixel
  presentation consumer and migrates in M4.
- Preserve public `std_ui.Ui` fields/semantics, `std_gfx` hooks/APIs, `std_gfx_px` APIs, legacy
  `UiBackend`, legacy `gfxScroll` (including false on DD7), stubs, and observable
  behavior/goldens/token dumps/screenshots/input/theme/clipboard semantics unless explicitly
  approved.
- Process shape is one cell `Gfx` plus one pixel `Gfx` (standalone or attached). No arbitrary-N
  window API. Resident QR popup uses the separate pixel instance alongside the resident cell-less
  process.
- Missing consumer, API/ownership/scope contradiction, unexpected gate/fixture/seed movement, or
  unavailable required evidence = STOP-present. Do not improvise.

Classification labels used below:

| Label | Meaning |
|---|---|
| cell/std_ui | Paints semantic `std_ui` cells through `common/ui_gfx.zig` `UiBackend` today; migrates to `uiDrawShared`/shared cell sink. |
| direct-cell | Calls `std_gfx` cell primitives (`gfxClear`/`gfxFillRect`/`gfxDrawText`) directly; migrates to `std_cell.Surface` + shared cell presenter. |
| pixel | Calls `std_gfx_px` or raw `std_ddraw` pixel presentation; migrates to shared pixel surface/presenter (with RGB32+scaled path for z9gb). |
| hybrid | Same process uses a cell `Gfx` window plus an attached pixel `Gfx`; migrates both layers with explicit layer switching/invalidation. |
| popup-indirect | Presentation happens indirectly through `std_resident.showQrWindow`/`pollQrWindow`/`closeQrWindow` and `std_resident_pal` `gfxPx*` QR window; migrates the shared pixel popup path. |
| capture-only | Captures or screen-size queries through `std_gdi_capture`; not a presentation layer; excluded. |
| test/stub | Test harness, pure fixture, or compile stub; preserves compatibility and updates only for additive contracts. |
| gate/tooling | Scripts and import/binding gates that must include new modules/fixtures. |

## 2. Step 1 — Symbol/Import Inventory

### 2.1 Inventory command

Search roots: `examples/z98`, `sf/src`, `scripts`, `repro` (fixtures), `stdlib_test`, `tests`.
Search symbols/regex (case-sensitive, excluding `.git`):

```sh
PAT='std_gfx|std_ui|std_gfx_px|std_ddraw|ui_gfx|gfxDrawText|gfxFillRect|gfxClear|gfxPx|gfxNativeState|std_resident|showQrWindow|pollQrWindow|closeQrWindow|pixel_source_win'
grep -rlE --exclude-dir=.git "$PAT" examples/z98 sf/src scripts repro stdlib_test tests | sort
```

Result at HEAD `47a0daed5`: 189 matching files across 66 matching directories. `stdlib_test`
and `tests` had zero hits for this exact inventory set; all hits are under `examples/z98`,
`sf/src`, `scripts`, and `repro/mi_matrix`. `pixel_source_win` is included explicitly in the
regex and appears in `examples/z98/common/pixel_source_win.zig` and
`examples/z98/z98shot/shot.zig`.

### 2.2 Consumer matrix (required named consumers)

| Consumer | Classification | Migration wave | Primary files | Current presentation entry | Required migration outcome |
|---|---|---|---|---|---|
| `ui_gfx` / `ui_app` / common UI helpers | cell/std_ui | M1 | `examples/z98/common/ui_gfx.zig`, `ui_app.zig`, `ui_geom.zig`, `ui_replay.zig`, `ui_settings.zig` | `ui_gfx.backend` -> `std_ui.uiDraw` -> per-cell `gfxDrawText`; `drawFrame` clear policy | Own GPA palette shadow, use `uiDrawShared`/`CellSink`, no per-cell draw; add `close`; keep `Ui` semantic front/dumps, adapter public API, settings/replay behavior |
| `z98irc` | cell/std_ui | M1 | `examples/z98/z98irc/{ui,main,session}.zig` | `ui_gfx.drawFrame`; `gfxOpen`; replay uses `gfxOpenMemory` + `uiDumpCells` | Migrate via shared `ui_gfx`; close shadow before `gfxClose`; preserve replay/screen/help/theme/clipboard |
| `z98gem` | cell/std_ui | M1 | `examples/z98/z98gem/{ui,render,main}.zig` | `ui_gfx.drawFrame`; `gfxOpen`/`gfxOpenMemory` | Same M1 adapter migration; preserve replay, theme persistence, help, paint count, memory mode |
| `z98dav` | cell/std_ui | M1 | `examples/z98/z98dav/{ui,app,main}.zig` | `std_ui.uiDraw` through `ui_gfx.backend`; `ui_gfx.drawFrame` | Same M1 adapter migration; preserve token-grid/screen goldens and replay |
| `z98feed` | cell/std_ui + popup-indirect | M1 (UI) / M6 (popup) | `examples/z98/z98feed/{ui,app,main,refresh}.zig` | `std_ui.uiDraw` via `ui_gfx.backend`; reader loop polls resident QR | M1 for UI; M6 for resident QR popup path; preserve goldens/replay and BMP fallback |
| `z98epub` | cell/std_ui | M1 | `examples/z98/z98epub/{ui,app,main}.zig` | `std_ui.uiDraw` via `ui_gfx.backend`; `ui_gfx.drawFrame` | Same M1 adapter migration; preserve token-grid/screen goldens and replay |
| `z98print` | cell/std_ui | M1 | `examples/z98/z98print/app.zig`, `tests/z98print_harness.zig` | `ui_gfx.drawFrame`; harness `gfxOpenMemory` + `std_ui.uiDraw` | Same M1 adapter migration; preserve BSS cap (`PRE_BSS=35431968`), help/screen/token goldens, harness flags |
| `z9edit` | direct-cell | M2 | `examples/z98/z9edit/{ui,app}.zig`, `tests/z9edit_harness.zig` | `gfxClear`/`gfxFillRect`/`gfxDrawText` in `uiPaint`; `gfxBeginFrame`/`gfxEndFrame` | Retained `std_cell.Surface`, shared present/scroll, dirty-on-change, no direct paint calls; preserve save/theme/idle/screenshots and add typing/mouse/scroll bench |
| `gfx_demo` | direct-cell | M3 | `examples/z98/gfx_demo/main.zig`, `tests/tier_gfx.sh`, `tests/golden/grid.txt` | Direct `gfxClear`/`gfxFillRect`/`gfxDrawText`; `--smoke`; `--present-test`/`--text-test` work hooks | Shared cell surface/presenter; grid golden byte-identical; update work assertions to pinned shared mirror mapping; bench full/idle |
| `qrtool` | direct-cell (Windows `--show` only; 24x40) | M3 | `examples/z98/qrtool/main.zig`, `tests/qr_core_test.zig`, `tests/tier_qr.sh` | Conditional `std_gfx` import on Windows; `gfxOpen`/`gfxClear`/`gfxDrawText` for `--show` | Shared cell path for `--show`; preserve native headless core tests/BMP behavior and Windows-only message |
| `z98view` | pixel | M4 | `examples/z98/z98view/main.zig`, `tests/budget_test.zig`, `tests/tier_view.sh` | `std_gfx_px`: `gfxPxOpen`, `gfxPxLock/Unlock`, `gfxPxPresent`, poll/wait; `std_gfx` Event type; `std_gdi_capture` screen metrics only | Shared pixel presenter/damage/info/stats/restore; preserve decode/BMP geometry/esc/work-area budgets; bench pan/scale |
| `undersanded` | hybrid (cell + attached pixel) | M5 | `examples/z98/undersanded/{app,frame_gfx,loop_gfx,main,main_console,assets,render_art,render_term,geometry}.zig`, `tests/*` | `std_gfx` cell window plus `gfxPxAttach`; core px rendering; explicit dirty/full paths | Shared cell surface/presenter and shared pixel surface/presenter; explicit layer switch/full invalidation; preserve dumps/art checksum/perf shape; bench full/dirty production frame |
| `z9gb` | pixel (raw `std_ddraw`) | M6 | `examples/z98/z9gb/platform/win32.zig`, `main.zig`, `tests/run_ddraw_probe.sh`, `run_dinput_probe.sh`, `run_dsound_probe.sh`, `tier_win32.sh` | `ddrawOpen`/`ddrawPresent`/`ddrawSetScale`/`ddrawWindow`/`ddrawPoll`/`ddrawClose`; DInput/DSound use window handle | Shared RGB32+scaled pixel presenter (`scale` 1..4) and `gfxPxWindowHandle` for DInput/DSound; legacy `std_ddraw` compatibility/probes only; preserve framebuffer hashes/readback |
| `std_resident_pal` / QR popup | pixel/popup-indirect | M6 | `sf/src/std_resident_pal.zig`, `sf/src/std_resident.zig` | `qrDraw` uses `gfxPxLock/Fill/GlyphRun/Unlock/Present`; `qrShow` `gfxPxOpen`; `qrPoll` `gfxPxPollEvent`; `qrClose` `gfxPxClose` | Use shared pixel presenter for QR window/draw/present; preserve non-blocking poll/semantics and pure `renderQrDib` |
| `z98clip` | popup-indirect | M6 | `examples/z98/z98clip/main.zig` | `resident.showQrWindow` / `pollQrWindow` / resident loop | Consumer of shared QR popup; preserve fallback BMP, logs, close-on-Esc/click |
| `z98drop` | popup-indirect | M6 | `examples/z98/z98drop/main.zig`, `drop.zig` | `resident.showQrWindow` / `pollQrWindow`; `--qr` loop | Consumer of shared QR popup; preserve `--qr`/headless split, probe behavior |
| `z98res` | popup-indirect | M6 | `examples/z98/z98res/{main,menu,qr,supervision,ingest}.zig` | `dropQrShow` -> `showQrWindow`; supervision polls QR | Consumer of shared QR popup; preserve tray/menu/launch behavior |
| Backend fixtures | test/stub | M6 (C4/C5 runners) | `repro/mi_matrix/win_m2_gdi_gfx_xmod`, `win_m2_shell_gfx_xmod`, `win_m3_px_variable_xmod`, `win_m4a_qr_window_xmod`, `win_m4d_gfx_scroll_xmod` | Windows compile/link/Wine evidence for gfx/px/resident popup/scroll | Update additive expectations only where required by shared presenter; preserve legacy `ddraw scroll false ok`; add backend fixture runner in C4 |
| Common tests/stubs | test/stub | M3 (C3/C4/C5 as applicable) | `examples/z98/common/tests/*`, `tests/stubs/std_gfx.zig` | `ui_gfx_test`, `ui_event_test`, `ui_replay_test`, `ui_settings_test`, `ui_geom_test`, `tier_ui_gfx.sh`, `tier_common.sh` | Keep target-neutral stub compatible with additive APIs; preserve event/adapter/token/clipboard tests; update stubs for additive symbols only |
| `z98wall` | capture-only | excluded (not migrated) | `examples/z98/z98wall/main.zig`, tests | `std_gdi_capture.screenMetrics` for wallpaper target size; `std_resident` service task (not a popup) | Exclude from presentation migration; do not change behavior |
| `z98shot` | capture-only | excluded (not migrated) | `examples/z98/z98shot/shot.zig`, `main.zig`, tests | `std_gdi_capture` screen capture + `pixel_source_win` + `drawCursor` | Exclude from presentation migration; keep screenshot/BMP/budget behavior |
| `pixel_source_win` | capture-only helper | excluded (not migrated) | `examples/z98/common/pixel_source_win.zig` | `std_gdi_capture.screen` adapter | Exclude from presentation migration; keep PNM/capture semantics |

No other presentation consumer was found in `examples/z98`, `sf/src`, `scripts`, or fixtures.
`z98irc/session.zig` uses `std_gfx` only for event polling/wait; `z98feed/refresh.zig` uses
`std_resident` for the background refresh service, not presentation. `qrtool`/`z98view` use
`std_gdi_capture` only for screen metrics/capture boundary; their presentation classification is
per the matrix above.

### 2.3 Every Step 1 directory hit (coverage lock)

The following table lists every directory returned by the Step 1 grep (66 directories).
The E1 shell assertion requires every directory from the grep list to appear in this table.

| Directory | Classification / role | Wave |
|---|---|---|
| `examples/z98/common` | cell/std_ui adapter (`ui_gfx`, `ui_app`, geom/replay/settings) + capture-only helper (`pixel_source_win`) | M1 / M3; capture excluded |
| `examples/z98/common/tests` | common cell/std_ui/event/replay/settings tests and `tier_common.sh`/`tier_ui_gfx.sh` | M3 (C3/C4 dependencies) |
| `examples/z98/common/tests/stubs` | target-neutral `std_gfx` stub for native tests | M3 |
| `examples/z98/gfx_demo` | direct-cell app `main.zig`, README | M3 |
| `examples/z98/gfx_demo/tests` | `tier_gfx.sh`, work/golden checks | M3 |
| `examples/z98/gfx_demo/tests/golden` | committed grid golden `grid.txt` | M3 |
| `examples/z98/qrtool` | direct-cell Windows `--show` path + README/WIN98 docs | M3 |
| `examples/z98/qrtool/tests` | qrtool core/tier tests | M3 |
| `examples/z98/undersanded` | hybrid cell+pixel app and rendering modules | M5 |
| `examples/z98/undersanded/tests` | px/perf/art/golden/tier tests and M16 kit script | M5 |
| `examples/z98/z98clip` | resident clipboard app, indirect QR popup consumer | M6 |
| `examples/z98/z98clip/tests` | `tier_clip.sh` | M6 |
| `examples/z98/z98dav` | cell/std_ui WebDAV commander app | M1 |
| `examples/z98/z98dav/tests` | commander test + `tier_dav.sh` | M1 |
| `examples/z98/z98dav/tests/fixtures/golden` | semantic screen/token goldens and provenance README | M1 |
| `examples/z98/z98drop` | resident drop app, indirect QR popup consumer | M6 |
| `examples/z98/z98drop/tests` | `tier_drop.sh` | M6 |
| `examples/z98/z98epub` | cell/std_ui EPUB reader app | M1 |
| `examples/z98/z98epub/tests` | `reader_ui_test.zig`, `tier_epub.sh` | M1 |
| `examples/z98/z98epub/tests/fixtures` | EPUB fixtures used by reader/UI tests | M1 |
| `examples/z98/z98epub/tests/fixtures/golden` | library/reader/help/toc screen+token goldens | M1 |
| `examples/z98/z98feed` | cell/std_ui feed reader app + resident QR popup path + service refresh | M1 (cell) / M6 (popup) |
| `examples/z98/z98feed/tests` | feed/reader tests + `tier_feed.sh` | M1 / M6 |
| `examples/z98/z98feed/tests/fixtures` | feed HTTP fixtures | M1 / M6 |
| `examples/z98/z98feed/tests/fixtures/golden` | main/help/add/confirm screen+token goldens | M1 |
| `examples/z98/z98gem` | cell/std_ui Gemini browser app (`ui.zig` owns `gfxOpen`) | M1 |
| `examples/z98/z98gem/tests` | replay/live tests and tiers | M1 |
| `examples/z98/z98irc` | cell/std_ui IRC client app (`session.zig` event pump) | M1 |
| `examples/z98/z98irc/tests` | replay harness and `tier_irc.sh` | M1 |
| `examples/z98/z98print` | cell/std_ui IPP print app | M1 |
| `examples/z98/z98print/tests` | harness/tier tests (`PRE_BSS` cap, screen/token checks) | M1 |
| `examples/z98/z98res` | resident tray hub, indirect QR popup consumer | M6 |
| `examples/z98/z98res/tests` | resident/launch tiers | M6 |
| `examples/z98/z98shot` | capture-only screenshot app | excluded |
| `examples/z98/z98view` | pixel image-viewer app | M4 |
| `examples/z98/z98view/tests` | budget test, fixtures, `tier_view.sh` | M4 |
| `examples/z98/z98wall` | capture-only wallpaper app (`std_gdi_capture` screen metrics; resident service non-popup) | excluded |
| `examples/z98/z98wall/tests` | wallpaper/resident tiers and compose test | excluded (capture-only) |
| `examples/z98/z9edit` | direct-cell editor (`ui.zig` paint loop) | M2 |
| `examples/z98/z9edit/tests` | harness, GUI/core tiers, fixture golden | M2 |
| `examples/z98/z9gb` | pixel app with raw `std_ddraw`; probe scripts in tree listing | M6 |
| `examples/z98/z9gb/platform` | Win32 platform backend using `std_ddraw` | M6 |
| `examples/z98/z9gb/tests` | ddraw/dinput/dsound probes and `tier_win32.sh` | M6 |
| `repro/mi_matrix/owc_injected_proto_prefix_xmod` | fixture NOTES mention `std_resident_pal` only; no presentation code | test/stub docs (no migration) |
| `repro/mi_matrix/stdlib_image_font_blend_xmod` | fixture NOTES mention `std_gfx_pal` only; no presentation code | test/stub docs (no migration) |
| `repro/mi_matrix/stdlib_qr_dib_xmod` | pure `std_resident.renderQrDib` caller-buffer fixture | M6 regression (keep unchanged) |
| `repro/mi_matrix/stdlib_resident_dispatch_xmod` | pure `std_resident` dispatch fixture | M6 regression (keep unchanged) |
| `repro/mi_matrix/stdlib_resident_launch_xmod` | pure `std_resident` launch fixture | M6 regression (keep unchanged) |
| `repro/mi_matrix/stdlib_ui_flags_panic_xmod` | `std_ui` invalid-flags panic fixture | C3/M1 regression |
| `repro/mi_matrix/stdlib_ui_pager_xmod` | `std_ui` pager model fixture | C3/M1 regression |
| `repro/mi_matrix/stdlib_ui_progress_xmod` | `std_ui` progress/model + `ui_app` fixture | C3/M1 regression |
| `repro/mi_matrix/stdlib_ui_qr_order_xmod` | `std_ui`/`std_qr` import-order fixture | C3/M1 regression |
| `repro/mi_matrix/stdlib_ui_table_xmod` | `std_ui` table model fixture | C3/M1 regression |
| `repro/mi_matrix/stdlib_ui_tree_xmod` | `std_ui` tree model fixture | C3/M1 regression |
| `repro/mi_matrix/stdlib_ui_xmod` | `std_ui` full contract fixture | C3/M1 regression |
| `repro/mi_matrix/win_m2_gdi_gfx_xmod` | Windows `std_gdi_capture` + `std_gfx` TU fixture | C4/M6 backend fixture |
| `repro/mi_matrix/win_m2_resident_xmod` | Windows `std_resident` open/tray/menu fixture | M6 regression (keep unchanged) |
| `repro/mi_matrix/win_m2_shell_gfx_xmod` | Windows `std_shell` + `std_gfx` TU fixture | C4/M6 backend fixture |
| `repro/mi_matrix/win_m2_shell_resident_xmod` | Windows `std_resident` + `std_shell` fixture | M6 regression (keep unchanged) |
| `repro/mi_matrix/win_m3_px_variable_xmod` | Windows variable-size `gfxPxOpen`/banded GDI fixture | C5/M6 backend fixture |
| `repro/mi_matrix/win_m4a_qr_window_xmod` | Windows resident QR popup fixture (`expected.txt`) | M6 backend fixture |
| `repro/mi_matrix/win_m4a_resident_launch_xmod` | Windows resident launcher fixture | M6 regression (keep unchanged) |
| `repro/mi_matrix/win_m4d_gfx_scroll_xmod` | Windows gfx scroll fixture (memory/GDI/DDraw false expectation) | C4/M6 backend fixture |
| `scripts/stdlib` | `run_gfx_consumers.sh`, `check_win32_bindings.sh` gates | C/M/S verification gates |
| `scripts/win32_cross` | `check_win9x_imports.sh` closed-world import gate | M/S verification gates |
| `sf/src` | stdlib gfx/ui/px/ddraw/resident/core implementations and PALs | C1-C5 / M6 |

### 2.4 Symbol-level hit summary (implementation library)

| Library area | Files | Notes |
|---|---|---|
| Cell/public facade | `sf/src/std_gfx.zig`, `std_gfx_pal.zig`, `std_gfx_core_pal.zig`, `std_gfx_text_pal.zig`, `std_gfx_clip_pal.zig` | Existing APIs, `GfxWork`, test hooks, env hooks preserved; additive shared APIs in C4; `c89_emit.zig` emits DDraw/GDI flags for any gfx module |
| UI | `sf/src/std_ui.zig`, `std_ui_keys.zig` | Preserve `Ui` fields/dumps/`ch=0` semantics; additive `uiSurfaceView`/`uiDrawShared` in C3; legacy `UiBackend`/`uiDraw` remains |
| Pixel | `sf/src/std_gfx_px.zig`, `std_gfx_px_core.zig`, `std_gfx_px_pal.zig` | Preserve 565/memory/GDI/DD-software/attach/restore/dump; add RGB32/scaled/info/stats/damage/window handle in C5 |
| Raw DDraw | `sf/src/std_ddraw.zig`, `std_ddraw_pal.zig` | Compatibility/probes only after M6; z9gb no longer calls it in production |
| Capture/import shared GDI | `sf/src/std_win32_gdi.zig`, `std_gdi_capture_pal.zig` | Shared GDI owner surface; contains `std_gfx` comment references; not a presentation migration target |
| Resident/popup | `sf/src/std_resident.zig`, `std_resident_pal.zig`, `std_net.zig` | Popup PAL uses `gfxPx*`; `std_net` references `std_resident_pal` prelude only; `std_resident` pure dispatch/launch and `renderQrDib` preserved |
| Bindings/emission | `sf/src/c89_emit.zig`, `sf/src/std_ui_keys.zig`, `std_win32_gdi.zig` | Emit/flag plumbing and shared keys/GDI owner; check with C89/Win9x/import gates |

## 3. Step 2 — Call-Site Blast-Radius Map

Line numbers are from HEAD `47a0daed5`. Paths are relative to repo root.

### 3.1 `z9edit` (M2, direct-cell)

- Production paint loop: `examples/z98/z9edit/ui.zig:778` (gutter), `:788`/`:799`/`:856`
  (token runs), `:886` (cursor), `:892` (`gfxFillRect` status), `:936` (status text), `:988`
  (`gfxClear` full paint). `paintGutter`/`paintTokens`/`paintCursor`/`paintStatus`/
  `uiPaint` are the direct call sites; `runChar` is the run batching helper to remove/replace.
- Frame/lifecycle: `examples/z98/z9edit/app.zig:209,212,216` (`gfxBeginFrame`/`gfxEndFrame`
  around `ui.uiPaint`), `:320` (`gfxOpen`), `:314` (`gfxClose`); theme API
  `examples/z98/z9edit/app.zig:169`, `examples/z98/z9edit/ui.zig:493-502`; title/clipboard
  `ui.zig:195,419,425`; `gfxBufferSize`/`gfxCharSize`: `ui.zig:950-953`.
- Harness/test calls: `examples/z98/z9edit/tests/z9edit_harness.zig:27,33,39,49,89,92,133,139,
  144-150,169,174,181-190,197-211,216-234,293-337,343-365,382-413,428-462,477-508`,
  `--theme-test`/`--theme-paint`/`--idle-test` around `:374-508`, usage `:511-548`.
- Existing tests/gates/goldens: `tier_edit.sh` (six core drivers, lexer dump 3x md5, zero gfx
  imports in core modules, compile RSS < 16 MB); `tier_edit_gui.sh` (no-CRT GUI/CUI builds,
  Win9x import gate, forced-GDI `Z98_GFX_SOFTWARE=1`, screenshot/READY, `edit_smoke.expected`
  save bytes 2x, theme-paint screenshots, F2 cycle `THEMETEST OK`, idle repaint screenshots,
  runtime RSS); `tests/fixtures/edit_smoke.z98` and `tests/fixtures/edit_smoke.expected`.
- Public/test hooks to preserve: existing harness flags/usage, `UiState` opacity,
  `uiTestScroll`, paint-gate helpers, save/theme/clipboard/event behavior; production binary
  must continue rejecting removed test flags.
- Wave M2: retained cell surface/present/diff/scroll; dirty only on real change (mouse move only
  dragging; key handler reports change); full invalidation on theme/resize/scroll/fallback;
  optional lexer/ident cache only if measured.

### 3.2 `gfx_demo` (M3, direct-cell)

- Production paint: `examples/z98/gfx_demo/main.zig:133-177` (`gfxClear`/`gfxFillRect`/
  `gfxDrawText`); cursor/fill/status lines included. Window/headless mode selection at
  `:685` (`gfxOpenMemory`) / `:692` (`gfxOpen`).
- Work/test paths: `--present-test`/`--text-test`/`--theme-test`/`--live-smoke` dispatch
  `:612-643`, `:703`; present test `:405-479`; text test `:558-605`; lifecycle `gfxClose`
  `:705,728,743,783,806,821,828,843,849`.
- Existing tests/gates/goldens: `tests/golden/grid.txt` (protected byte-identical grid golden),
  `tier_gfx.sh` checks compile/runtime RSS, PE32/import gate (no static DDRAW/MSVCRT), wheel
  mapping, theme memory cycle, headless `--smoke 30 --dump-grid` grid golden, Xvfb/Wine window
  smoke/READY/screenshots, backend marker and DDraw HRESULT log, glyph atlas evidence, resize
  1:1 presents, live minimize/restore/close, `--present-test` exact cumulative work sequence,
  `--text-test` run/fallback work and grid equivalence.
- `GfxWork`/shared mapping: current `present-test` checks `presents`, `clean_skips`,
  `fill_calls`; current `text-test` checks `text_runs`, `text_uploads`, `text_glyph_blits`,
  `text_bg_fills`. C4 shared mirror mapping changes assertions explicitly (per spec §6.2):
  `presents=PresenterStats.presents`, `clean_skips=PresenterStats.clean_skips`,
  `forced_presents=PresenterStats.forced_presents`, `fill_calls=PresenterStats.fill_calls`,
  `text_runs=PresenterStats.cell_runs`, `text_uploads=PresenterStats.glyph_cache_misses`,
  `text_glyph_blits=PresenterStats.glyph_blits`, `text_bg_fills=0`; grid golden unchanged.
- Public/test hooks: `gfxOpenMemory`, `gfxOpen`, `gfxDumpGrid`, `gfxTestWork`/
  `gfxTestWorkReset`, `gfxRequestPresent`, `gfxSetTheme`/`gfxGetTheme`, env
  `Z98_GFX_SOFTWARE=1`, `Z98_GFX_FORCE_DDRAW=1` compatibility, and
  `Z98_GFX_FORCE_TEXT_FALLBACK=1` (current tier explicitly exercises forced-GDI and text fallback).

### 3.3 `qrtool` (M3, direct-cell Windows-only `--show`)

- `examples/z98/qrtool/main.zig:28` conditional `std_gfx` import; show path:
  `gfxOpen` `:127`, `gfxBeginFrame` `:148`, `gfxClear` `:152`, `gfxDrawText` `:166`,
  `gfxEndFrame` `:169`, `gfxClose` `:179`.
- Existing tests/gates: `tests/qr_core_test.zig` (QR matrices, renderMono(4)); `tier_qr.sh`
  builds native qrtool/core without `std_gfx`, checks HELLO BMP golden/parse, length boundaries,
  and native rejection/Windows-only message for `--show` (line 232-238). No cell-window golden
  currently; migration must preserve native path and Windows-only behavior.
- Wave M3: shared cell path for `--show`; keep conditional import folding so Linux build does
  not pull Win32 PAL.

### 3.4 `ui_gfx` / `ui_app` / common UI (M1, cell/std_ui)

- Adapter: `examples/z98/common/ui_gfx.zig` imports `std_gfx`/`std_ui` (`:13-14`), defines
  `Adapter` (`:114`), `init` (`:117-127`), `backend` (`:216-228`), `drawFrame` (`:235-238`),
  `setTheme` (`:248-253`), palette token map (`:136-152`), clear/begin (`:154-163`), rect
  (`:176-178`), draw loop (`:181-192`), scroll (`:195-197`), clipboard/title (`:199-213`).
  Current draw emits one `gfxDrawText` per cell; scroll calls `gfxScroll`.
- `ui_app.zig` contains shared modal/help/attention/confirm wiring over `std_ui` only (no direct
  gfx calls); `ui_geom.zig` imports `std_ui` for grid limits/identity; `ui_replay.zig` imports
  `std_gfx` only for `gfx.Event` mapping; `ui_settings.zig` imports `std_gfx` only for `Theme`.
- Existing tests/gates: `tier_ui_gfx.sh` builds `ui_gfx_test.zig`/`ui_geom_test.zig`/
  `ui_event_test.zig` no-CRT, Win9x imports, memory token map/draw/scroll/theme/unknown-token
  and clipboard, real windowed backend under Xvfb/Wine, event/pump/focus/resize matrices;
  `tier_common.sh` runs native `ui_geom_test`, `ui_settings_test`, `ui_replay_test`,
  `pixel_source_test` (capture-only PNM) with `tests/stubs/std_gfx.zig`.
- Public fields/APIs: `Adapter` public fields/API and helper functions (`init`, `backend`,
  `drawFrame`, `requestClear`, `setTheme`, `applyTheme`, `getTheme`, `fitGrid`, `clampGrid`,
  `startupGrid`/`startupGeom`, `applySettings`, settings load/save, clipboard/title). M1 adds
  `ui_gfx.close(adapter)` for GPA shadow lifetime and updates all named app close paths.
- Wave M1: `Adapter` owns GPA palette shadow (`front`/`back` max `UI_MAX_CELLS` = 32 KiB total)
  and `std_cell.Surface`; maps semantic cells through active theme palette; no per-cell
  `gfxDrawText`; theme/first-draw/resize/generation mismatch full invalidation; Ui semantic
  front/dumps unchanged.

### 3.5 `z98irc` (M1, cell/std_ui)

- `examples/z98/z98irc/ui.zig:121` (`ui_gfx.init`), `:133` (`ui_gfx.backend`), `:137`
  (`applySettings`), `:608` (`drawFrame`), `:921` (`fitGrid`), `:140-141`
  (`closeWindow` -> `gfxClose`).
- `main.zig:15-16` gfx/ui_gfx imports, `:112` (`gfxOpen`), `:117` (`startupGeom`), `:120`
  (`gfxSetClientSize`), close via `ui.closeWindow`.
- `session.zig:11` imports `std_gfx`; event poll/wait `:479-480`, `:513`, `:526-527`.
- Existing tests/gates: `tests/z98irc_replay.zig` builds with stub/real modules, `gfxOpenMemory`
  at `:635-640`, `ui.initGfx`, `dumpCells` `:552-555`; `tier_irc.sh` builds producer + replay
  no-CRT, Win9x imports, replays events, checks screen/transcript/RLE/token-ish assertions,
  help/theme/clipboard/history/modal cases. No committed screen golden file; deterministic
  replay assertions and screen dump are protected behavior.
- Wave M1: same adapter migration; preserve session event polling, screen dump, settings,
  help, modal, clipboard, Unicode fold, replay behavior.

### 3.6 `z98gem` (M1, cell/std_ui)

- `examples/z98/z98gem/ui.zig:10-14` imports; adapter init `:1289-1296` (windowed) and
  `:1303-1307` (memory); `drawFrame` `:561`, `:1251`; theme set `:714-718`; backend
  `:1228`; fitGrid `:796`; close `:1313-1314`. `render.zig:11,233-247` uses semantic
  `std_ui.Cell` tokens only. `main.zig` bootstrap calls `ui.openWindow`/`runInteractive`/
  `closeDisplay` only.
- Existing tests/gates: `tests/gem_replay.zig` (`gfxOpenMemory(100,40)` `:636`;
  production modules + screen dump `:400-403`; paint count `:243`; screen assertions);
  `tests/gem_live.zig`; `tier_gem.sh` builds production/replay no-CRT, Win9x imports, replays
  events, checks screen/status/paint/theme/help/TOFU etc.; `tier_gem_live.sh` live targets.
  No committed screen golden; deterministic replay/paint count/theme behavior protected.
- Wave M1: same adapter migration; preserve paint count (`paintCount`), memory mode, theme
  persistence, replay, help/modal/TOFU semantics.

### 3.7 `z98dav` (M1, cell/std_ui)

- `examples/z98/z98dav/ui.zig:1498` calls `std_ui.uiDraw` directly using `ui_gfx.backend`
  provided by `main.zig`; `app.zig` is std_ui event/state only.
- `main.zig:27-28` imports; theme cycle `:201-204`; drawFrame `:216,236,244,260`; `gfxOpen`
  `:222`; adapter init `:225`; `ui_gfx.backend` `:229`; setTheme `:230`; `fitGrid` `:253`;
  `gfxClose` `:262`.
- Existing tests/gates: `tests/dav_test.zig`, `tests/commander_test.zig` (uses
  `tests/stubs` include for native), `tier_dav.sh` builds fast/safe commander tests and
  compares committed `golden/{main,help}.{screen,tokens}` byte-identically (provenance in
  `tests/fixtures/golden/README.md`); transport/CLI/redaction checks.
- Wave M1: same adapter migration; keep direct `std_ui.uiDraw` path working through shared
  backend or switch to `uiDrawShared` via adapter; preserve all four goldens.

### 3.8 `z98feed` (M1 cell/std_ui; M6 popup-indirect)

- `examples/z98/z98feed/ui.zig:1058` calls `std_ui.uiDraw` via adapter from `main.zig`.
- `main.zig:19-20` imports; theme cycle `:391-397`; `gfxOpen` `:407`; adapter init `:413`;
  `ui_gfx.backend` `:417`; setTheme `:420`; drawFrame `:422,434,450`; resident poll
  `:424,432,448`; close `:452`.
- `app.zig:643-660` `defaultQrShow`/`defaultQrPoll` call `resident.showQrWindow`/
  `pollQrWindow` with BMP fallback; `showQr` `:1005-1023`; `app.zig:12-16` imports
  `std_ui`/`std_resident`; `refresh.zig:7` uses `std_resident` for background service.
- Existing tests/gates: `tests/feed_test.zig`, `tests/reader_test.zig` (imports stub
  `std_gfx`? Uses `-I examples/z98/common/tests/stubs` in tier), `tier_feed.sh` runs fast/safe
  reader tests, compares committed `golden/{main,help,add,confirm}.{screen,tokens}`
  (`tests/fixtures/golden/README.md`), feed/store/refresh/CLI checks, reader golden/metrics.
- Wave M1 UI + M6 popup: preserve reader goldens, event/pager/search/modal/theme/refresh;
  resident popup uses shared pixel path, BMP fallback unchanged.

### 3.9 `z98epub` (M1, cell/std_ui)

- `examples/z98/z98epub/ui.zig:1523` calls `std_ui.uiDraw`; `app.zig` std_ui state only.
- `main.zig:12,15` imports; theme cycle `:364-367`; `gfxOpen` `:379`; adapter init `:384`;
  `ui_gfx.backend` `:389`; setTheme `:398`; drawFrame `:400,410,428`; fitGrid `:422`;
  close `:431`.
- Existing tests/gates: `tests/epub_test.zig`, `tests/reader_ui_test.zig`, `tier_epub.sh`
  fast/safe reader/library/import tests, committed `golden/{library,reader,help,toc}.{screen,
  tokens}` (`tests/fixtures/golden/README.md`), import caps/peak metrics, CLI checks.
- Wave M1: same adapter migration; preserve all 8 goldens, metrics, modals, TOC, progress.

### 3.10 `z98print` (M1, cell/std_ui)

- `examples/z98/z98print/app.zig:11-15` imports; adapter init `:1986-1992` (attach) and
  `:2129-2135` (open); `ui_gfx.drawFrame` `:1453`; `ui_gfx.backend` `:1939`; theme/persistence
  `:1951,1983,2063`; fitGrid `:2029,2170`; `gfxOpen` `:2133`; `gfxSetClientSize` `:2138`;
  `gfxClose` `:2000,2178`; harness `tests/z98print_harness.zig` imports `std_gfx`/`std_ui` and
  uses `gfxOpenMemory(100,40)` `:822` + draw/dump screens/tokens.
- Existing tests/gates: `tier_print.sh` builds print_test/production/harness no-CRT, Win9x
  imports, production BSS cap `PRE_BSS=35431968` (line 40, checked lines 165-179), replay/CLI
  redaction/IPP/PNG/JPEG/PNM/PS/PWG/TOFU/progress/cancel cases, harness screen/token
  assertions and help open/close/focus restore (lines 867-1005). Runtime-generated
  screen/token text is checked; no committed screen golden file in tree, so preserve exact
  text/token checks and BSS cap.
- Wave M1: same adapter migration; preserve BSS cap, help/screen/token assertions, harness flags.

### 3.11 `z98view` (M4, pixel)

- `examples/z98/z98view/main.zig:45-47` imports `std_gdi_capture` (screen metrics only),
  `std_gfx_px`, `std_gfx` (Event types); `present` `:469-497` (`gfxPxLock` `:470`,
  `gfxPxUnlock` `:472,496`, `gfxPxPresent` `:497`); pump `:528-538` (`gfxPxPollEvent` `:535`,
  `gfxPxWaitEvent` `:538`); open/close `:676-683` (`gfxPxOpen` `:676`, `gfxPxClose` `:679,683`).
  `gfxPxPresent` currently presents full target; no pan/zoom UI today; bench will script
  production render/present for pixel_pan/pixel_scale.
- `std_gdi_capture` uses: `normalizeWorkArea` `:277`, `workArea` `:285-291` (`cap.screenMetrics`),
  `targetDims` `:318`; not presentation capture.
- Existing tests/gates: `tests/budget_test.zig` (native, no std_gfx; stage budgets <=8 MB
  scratch/<=24 MB live), `tier_view.sh` builds no-CRT, Win9x imports, six image formats,
  BMP header/dim geometry, `--fit`, `--esc-test`, unsupported/truncated/oversize errors,
  scaled decode/work-area matrix, no committed screenshot pixel goldens (codec KATs own pixel
  identity; BMP geometry and log strings gated).
- Public hooks/APIs to preserve: `gfxPxOpenMemory`, `gfxPxDump`, `gfxPxOpen`, `gfxPxLock`,
  `gfxPxUnlock`, `gfxPxPresent`, `gfxPxRestore`, `gfxPxNeedsFullRepaint`,
  `gfxPxClearFullRepaint`, `gfxPxTestRestore`, `gfxPxClose`, `gfxPxPollEvent`,
  `gfxPxWaitEvent`, `gfxPxAttach`, plus `--fit`/`--save`/`--esc-test`/`--work-area` CLI.
- Wave M4: migrate to shared pixel presenter/damage/info/stats/restore; preserve budget,
  BMP geometry, `--esc-test`, error strings, Win9x imports; add bench pan/scale.

### 3.12 `undersanded` (M5, hybrid cell + attached pixel)

- Cell layer: `examples/z98/undersanded/main.zig:11` `gfxOpen("UNDERSANDED",80,30)`, close `:31`;
  `app.zig:19-20` imports `std_gfx`/`std_gfx_px`; console path `app.zig:168-171`
  (`gfxBeginFrame`/`gfxClear`/`gfxDrawText`/`gfxEndFrame`); `gfxNativeState(g).hwnd` for audio
  `:213`; `gfxPxAttach(g)` `:216`; `gfxPxClose` `:233`; theme `:207`; `main_console.zig:6`
  imports `std_gfx` (headless console gfxOpenMemory path).
- Hybrid frame/pixel layer: `frame_gfx.zig:12-13` imports; cell boot/frame
  `:101-113` (`gfxBeginFrame`/`gfxClear`/`gfxDrawText`/`gfxEndFrame`); pixel present/full/dirty
  `:145,153` (`gfxPxPresent`), `:194-222` (lock/dirty/full/unlock), `:248` (`gfxPxPresentRects`),
  `:251` (`gfxPxClearFullRepaint`), `:270-274`, `:287-292`, `:321-330`, `:349-372`, `:385`
  (`gfxPxNeedsFullRepaint`), `:417,444,459` (`gfxPxRestore`); `loop_gfx.zig:14-15` imports
  and `:193,275` (`gfxPxRestore`).
- Core/art: `render_art.zig:25`, `assets.zig:21`, `zsp.zig:1` import `std_gfx_px_core.zig`
  (pure core; keep goldens/unmodified math); `render_term.zig` comments mention `gfxDrawText`
  per row but no direct call in this file (console/terminal dump is model-owned).
- Tests/gates: `tests/px_core_test.zig`, `art_test.zig`, `perf_test.zig`, `px_test.zig`
  (also nested in `tier_m9_px.sh` and `tier_m10_assets.sh`); `tier_m9_px.sh` pins
  `fixtures/art_fight.golden` checksum `0x8e103355` with mutation non-vacuity, native
  `undtool_native` M8 `dump_grid_*.golden` (16 screens/fixture set), perf shape
  `perf_log.golden`; `tier_m10_assets.sh` pins assets/decoded sprite goldens and nested M9;
  `run_px_probe.sh`, `pause_probe.zig`, `options_test.zig`, `boat_test.zig`, `score_test.zig`,
  `prepare_m16_kit.sh`, `build.sh` (under.exe/undtool.exe/undtool.nix, sample/data/assets
  staging), `tests/tier_m2_fight.sh`, `tests/pause_flow_test.zig`, `audio_flow_test.zig`.
  Existing `app.zig` has `--perf`/`perfLine`/`perfIdleLine`/`perfSplitLine` hooks.
- Wave M5: shared cell surface/presenter for cell HUD pages and shared pixel presenter for
  attached 640x480 art surface; explicit per-layer damage; layer switch/mode/theme/size/restore/
  fallback forces full invalidation; no simultaneous alpha composition; preserve dumps/checksum/
  perf shape; production `main.zig` bench hook (`--present-bench`, not `perf_test.zig`).

### 3.13 `z9gb` (M6, pixel / raw std_ddraw)

- `examples/z98/z9gb/platform/win32.zig:20` imports `std_ddraw`; `win32Open` `:63`
  `ddrawOpen`, `:67` `ddrawWindow` (passed to DInput `:70` and DSound `:73`), close `:69,76`;
  `win32Present` `:115` `ddrawPresent`; `win32Poll` `:138-139` `ddrawPoll`; `win32Close` `:194`
  `ddrawClose`. `main.zig:23-30` selects Win32/headless platform; windowed `--scale` 1..4
  parsing `:398-489`, open `:545`, frame loop `:607`, `--fb-out` `:644-646`.
- Probes/tests: `tests/run_ddraw_probe.sh:61` imports `std_ddraw.zig`, opens/presents/polls/
  window/setScale/close at lines `:233-275`, readback checks scale 2/4; `run_dinput_probe.sh:64`
  and `run_dsound_probe.sh:66` use `std_ddraw` window + present/close; `tier_win32.sh` builds
  probes and production z9gb (Win9x import gate), runs scale-2 windowed vs headless framebuffer
  comparison (`:296-438`), readback checks `run_ddraw_probe.sh` (`:81-120`), perf evidence
  (`:590-603`); `tier_smoke.sh`, `tier_dmg.sh`, `tier_cgb.sh`, `tier_perf.sh`, `tier_dynarec.sh`,
  `tier_audio.sh`, `measure_rss.sh`, `run_acid2.sh`, `run_blargg.sh`, `run_cgb_acid2.sh`,
  `run_cgb_interrupt_time.sh`, `run_cgb_sound.sh`, `run_mooneye.sh`.
- Goldens/fixtures: `testdata/golden/dmg-acid2.fb`/`cgb-acid2.fb` + `.sha256`, synthetic
  minimal ROM `testdata/synth/minimal.gb` (32 KiB), `testdata/roms/manifest.sha256`.
- Public APIs to preserve: `std_ddraw` `Ddraw`, `DdrawError`, `DdrawEvent`, `ddrawOpen`,
  `ddrawPresent`, `ddrawPoll`, `ddrawSetScale`, `ddrawWindow`, `ddrawClose` stay
  compatibility/probe surface; z9gb production migrates to shared RGB32+scaled pixel presenter
  and uses `gfxPxWindowHandle(g)` for DInput/DSound.
- Wave M6: RGB32 surface + nearest scaling 1..4; preserve framebuffer/readback hashes, Win9x
  imports (no static DDRAW), DInput/DSound window behavior, perf shape.

### 3.14 `std_resident_pal` / `z98clip` / `z98drop` / `z98res` (M6, popup-indirect)

- `sf/src/std_resident_pal.zig`: `qrDraw` `:352-395` (`gfxPxLock` `:358`, `gfxPxUnlock`
  `:360,391`, `gfxPxFill` `:366,377`, `gfxPxGlyphRun` `:390`, `gfxPxPresent` `:392`);
  `qrShow` `:402-425` (`gfxPxOpen` `:412`, `gfxPxClose` `:415`, handle stored);
  `qrPoll` `:429-456` (`gfxPxPollEvent` `:436`); `qrClose` `:459-466` (`gfxPxClose` `:463`).
- `sf/src/std_resident.zig`: `showQrWindow` `:316-326`, `pollQrWindow` `:328-332`,
  `closeQrWindow` `:334-336`; `renderQrDib` `:279-314` pure, budget `:271`; launcher/menu
  unaffected.
- `examples/z98/z98clip/main.zig`: imports resident `:21`, `showQr` `:187-204` calls
  `resident.showQrWindow` `:198` with BMP fallback; `runMessageLoop` `:209-...` polls
  `pollQrWindow` `:211`; close `:236`.
- `examples/z98/z98drop/main.zig`: imports resident `:16`; task tick polls `:148`;
  `showQr` `:231-252` calls `resident.showQrWindow` `:247`; `runQrLoop` `:273-...` polls
  `:275`; close `:294`.
- `examples/z98/z98res`: `qr.zig:74-93` `dropQrShow` calls `showQrWindow` `:88`;
  `menu.zig:284` invokes `dropQrShow`; `supervision.zig:106,116` polls `pollQrWindow`;
  `main.zig:124-167` resident open/menu/timer/close; `ingest.zig:9` resident task.
- Tests/gates: `tier_clip.sh` (Win9x import, resident loop no `resident.run`, QR/BMP,
  close/poll source checks), `tier_drop.sh` (Win9x import, probe creates QR caption, Esc/click
  close, `--qr` source structure), `tier_res.sh` (import, `--self-test`, qr.bmp,
  QR vectors), `tier_res_launch.sh` (resident launch/menu/QR reopen/close, source structure);
  backend fixture `win_m4a_qr_window_xmod` (expected.txt; QR open/poll/close via
  `showQrWindow`/`pollQrWindow`/`closeQrWindow` lines `:69,95,104,117,127,130`);
  `stdlib_qr_dib_xmod` pure DIB fixture.
- Wave M6: QR popup uses shared pixel presenter; preserve single resident loop/no nested pump,
  caption/draw/close on Esc/click/close, BMP fallback for URL too long/failure, pure DIB output.

### 3.15 Backend fixtures and common tests/stubs (M3/M6 + C gates)

- `repro/mi_matrix/win_m2_gdi_gfx_xmod/main.zig`: imports `std_gdi_capture` `:12`,
  `std_gfx` `:13`; `gfxWheelLines` `:35`, `gfxOpenMemory(4,1)` `:38`, `gfxClear(g,8)` `:39`,
  `gfxDumpGrid` `:40`, `gfxClose` `:42`. Combined TU compile/link/import fixture; keep
  capture boundary, update only additive gfx expectations.
- `repro/mi_matrix/win_m2_shell_gfx_xmod/main.zig`: `std_shell` `:11`, `std_gfx` `:12`,
  wheel helper `:23-24`; compile/link/import fixture; no paint path.
- `repro/mi_matrix/win_m3_px_variable_xmod/main.zig`: `std_gfx_px` `:15`, `std_gfx_pal` `:16`;
  `gfxPxOpen` `:88`, lock `:91`, unlock `:93`, present `:96`, `pxGdiPresent565` evidence
  `:99-101`, `gfxPxDump` `:127`, close `:130`; variable window/banded GDI fixture.
- `repro/mi_matrix/win_m4a_qr_window_xmod/main.zig`: `std_resident` `:14`, poll loop `:69`,
  show/poll Esc/click/close `:95-130`; `expected.txt` includes backend markers and lifecycle.
- `repro/mi_matrix/win_m4d_gfx_scroll_xmod/main.zig`: `std_gfx` `:18`; `fill4`/`fillRows`
  `:61-74`, memory scroll `:91-101`, GDI resize/scroll `:106-141`, DDraw scroll false/grid
  unchanged `:145-154` (must remain `ddraw scroll false ok`); `expected.txt` `:1-?`.
- `repro/mi_matrix/stdlib_ui_xmod` etc.: pure `std_ui` contract/model fixtures (`stdlib_ui_xmod`,
  pager/progress/table/tree/flags-panic/qr-order) exercising `Ui`, `UiBackend`, draw/dumps,
  input/models; `stdlib_ui_progress_xmod` imports `examples/z98/common/ui_app.zig` (`:10`).
- `repro/mi_matrix/stdlib_resident_*`, `stdlib_qr_dib_xmod`, `win_m2_resident_xmod`,
  `win_m2_shell_resident_xmod`, `win_m4a_resident_launch_xmod`: resident dispatch/launch/DIB
  regressions; no presentation rendering except `renderQrDib`; keep unchanged unless additive
  API contract demands; run in M6 regression.
- Common tests/stubs:
  - `examples/z98/common/tests/stubs/std_gfx.zig`: target-neutral `Theme`, `EventKind`, `Event`
    mirror (lines 1-31); used by `ui_settings_test`, `ui_replay_test`, commander/reader native
    tests via `-I`; must remain compatible with additive API (fields/variants preserved).
  - `ui_gfx_test.zig`: `std_gfx`/`std_ui`/`ui_gfx` imports `:8-10`; memory/windowed adapter,
    token/contrast/theme/draw/scroll/clipboard checks `:129-303`; `gfxOpenMemory` `:298`,
    `gfxOpen` `:291`.
  - `ui_event_test.zig`: imports `std_gfx` `:15`, `std_gfx_pal` `:16`, `ui_gfx` `:17`;
    live pump/windowed event/focus/resize/drag matrix; `gfxNativeState` `:367`; `gfxTestFocus`
    `:370,491,494,516`; `ui_gfx.drawFrame` `:336`; `std_ui.uiDraw` `:503,525`; `gfxOpen` `:593`.
  - `ui_replay_test.zig`: `tests/stubs` stub import `std_gfx` `:12`; event parser/mapping only.
  - `ui_settings_test.zig`: stub `std_gfx` `:14`; theme enum persistence only.
  - `ui_geom_test.zig`: `std_ui` only `:9`; grid identity.
  - `tier_ui_gfx.sh` builds/tests UI adapter/event fixtures and Win9x imports; `tier_common.sh`
    builds native common tests with stub include `-I tests/stubs` (line 57, 169).
- `scripts/stdlib/run_gfx_consumers.sh`: refreshes `<exe_dir>/lib` with current
  `std_gfx*.zig`, font/image/qr/shell clipboard/gdi/resident modules (lines 47-65), runs
  `tier_gfx.sh`, `tier_edit.sh`, `tier_edit_gui.sh`, and undersanded px tests (lines 113-120);
  C4/C5/M tasks must add `std_cell.zig`, `std_present.zig`, `std_gpa.zig` and any new modules to
  the refresh list and CI matrix.
- `scripts/stdlib/check_win32_bindings.sh`: frozen §5/§6/§7 owner/signature/header gate and
  §11 module counts at lines 388-410 (`std files 130`, `std_*.zig 129`, reexports 17,
  by-path 112, public/core 94, PAL 17, data 1). C1 adds `std_cell` -> `131/130/17/113/95/17/1`;
  C2 adds `std_present` -> `132/131/17/114/96/17/1`; D1 adds `std_gfx_d3d7_pal` ->
  `133/132/17/115/96/18/1` (plan §11). No unplanned count changes.
- `scripts/win32_cross/check_win9x_imports.sh`: closed-world PE import gate; allowed DLLs
  `KERNEL32`, `WINMM`, `WSOCK32`, `DDRAW` (`DirectDrawCreate` only, dynamic load), `GDI32`,
  `USER32`, `SHELL32`, `ADVAPI32`; no MSVCRT on 9x; lists GDI/USER32/DDRAW imports already used
  by gfx/px. New shared modules must remain within this gate and emit no new forbidden imports.

### 3.16 Public fields, APIs, and test hooks that remain pinned

- `std_ui.Ui` public fields/semantics: `backend`, `arena`, `widgets[64]`, `states[64]`,
  `front[4000]`, `back[4000]`, `widget_count`, `focus`, `cols`, `rows`, `dirty_all`, `drawn`,
  `scroll_x/y/w/h/dy`, `modal_count`, `modals[2]`, `now_ms`, `last_activity_ms`, `unmapped`,
  `unmapped_seen[16]`, `unmapped_seen_n`, `attention_id`, `attention_on`
  (`sf/src/std_ui.zig:334-370`). Cell layout `Cell { ch, fg, bg, attr }` and `ch=0` blank/zero/
  exposed-scroll/dump semantics preserved; `UiBackend` fields and legacy `uiDraw` stay
  compatible. Additive C3: `Cell = std_cell.Cell`, `uiSurfaceView`, `uiDrawShared`; dumps
  `uiDumpCells`, `uiDumpTokens`, `uiDumpTree` remain semantic-front readers.
- `std_gfx` public surface preserved: `Color`, `Theme`, `EventKind`, `Event`, `GfxError`,
  `Gfx`, `gfxOpen`, `gfxOpenMemory`, `gfxWheelLines`, `gfxEventFromRaw`, `gfxPollEvent`,
  `gfxWaitEvent`, `gfxSetClientSize`, `gfxTestResize/Minimize/Restore/Close/Key/Mouse/Focus`,
  `gfxBeginFrame`, `gfxEndFrame`, `GfxWork`, `gfxTestWork`, `gfxTestWorkReset`,
  `gfxRequestPresent`, `gfxClear`, `gfxFillRect`, `gfxScroll`, `gfxDrawText`, `gfxCharSize`,
  `gfxBufferSize`, `gfxDumpGrid`, `gfxClipboardSet/Get`, `gfxClose`, `gfxShowError`,
  `gfxSetTitle`, `gfxSetTheme/GetTheme`, `gfxNativeState`, `gfxCellRestore` (see
  `sf/src/std_gfx.zig`). Additive C4 APIs do not remove any of these; env hooks preserved:
  `Z98_GFX_SOFTWARE=1`, `Z98_GFX_FORCE_DDRAW=1` (existing alias behavior), and
  `Z98_GFX_FORCE_TEXT_FALLBACK=1`; optional `Z98_GFX_PRESENTER=auto|gdi|glyph|memory|d3d7`
  for tests per spec; `Z98_GFX_NO_GLYPH_CACHE=1` forces glyph-cache fallback.
- `std_gfx_px` public surface preserved (`sf/src/std_gfx_px.zig`): `PxError`, `Surface`,
  `Sprite`, `Bar`, `PxRect`, `GlyphFont`, `Gfx`, `MAX_PX_W`, `MAX_PX_H`, `gfxPxOpenMemory`,
  `gfxPxDump`, `gfxPxOpen`, `gfxPxAttach`, `gfxPxLock`, `gfxPxUnlock`, `gfxPxFill`,
  `gfxPxBlit`, `gfxPxBlitPart`, `gfxPxGlyphRun`, `gfxPxGlyphRunT`, `gfxPxPresent`,
  `gfxPxPresentRects`, `gfxPxRestore`, `gfxPxNeedsFullRepaint`, `gfxPxClearFullRepaint`,
  `gfxPxTestRestore`, `gfxPxClose`, `gfxPxPollEvent`, `gfxPxWaitEvent`; core
  `std_gfx_px_core` public types/functions (`Surface`, `Sprite`, `Bar`, `PxRect`,
  `GlyphFont`, `PxWork`, limits 640x480/1600x1200, `pxCore*`, memory/dump/fill/blit) preserved.
  Additive C5 APIs: `gfxPxPresenterInfo`, `gfxPxPresenterStats`, `gfxPxDamage`,
  `gfxPxWindowHandle`, `gfxPxOpenRgb32Memory`, `gfxPxOpenRgb32`, `gfxPxRgb32Lock`,
  `gfxPxRgb32Unlock`, `gfxPxPresentScaled` (scale 1..4; filter 0=nearest, reserved bilinear
  for D3D7).
- `std_ddraw` public surface preserved as compatibility/probes: `DdrawError`, `DdrawEvent`,
  `Ddraw`, `ddrawOpen`, `ddrawPresent`, `ddrawPoll`, `ddrawSetScale`, `ddrawWindow`, `ddrawClose`.
  `std_ddraw_pal` exported `State`, `Event`, `open`, `close`, `window`, `setScale`, `present`,
  `poll`, limits preserved; no new DLL import.
- `std_resident` popup API preserved: `renderQrDib`, `QR_DIB_MAX_BYTES = 512*4*512`,
  `showQrWindow`, `pollQrWindow`, `closeQrWindow`; resident PAL `qrShow`, `qrPoll`, `qrClose`
  preserve non-blocking behavior and backend/event semantics.
- Stub/API test hooks for compatibility: `examples/z98/common/tests/stubs/std_gfx.zig`
  `Theme`/`EventKind`/`Event` layout; `GfxWork` field names/types; `gfx_px` `PxWork` and
  `pxCore*` test counters; fixture expectations in `repro/mi_matrix/win_m4a_qr_window_xmod/
  expected.txt`, `win_m4d_gfx_scroll_xmod/expected.txt`, and all `expected.txt` fixtures.

## 4. Step 3 — Measurement Protocol, Packages, and STOP Review

### 4.1 Schema-v2 TSV protocol (exact)

Every schema-v2 sample is one line, tab-separated, with exact field order and `key=value`
tokens (no spaces inside values):

```text
PRESENT_METRIC	version=2	mode=<legacy|shared>	scenario=<name>	app=<id>	hardware=<id>	presenter=<kind>	fallback=<0|1>	cells=<u32>	runs=<u32>	presents=<u32>	skips=<u32>	glyph_blits=<u32>	glyph_hits=<u32>	glyph_misses=<u32>	fills=<u32>	scroll_us=<u64>	paint_us=<u64>	present_us=<u64>	total_us=<u64>	mem_bytes=<u64>
```

Literal field order (`\t` separated): `PRESENT_METRIC`, `version=2`, `mode`, `scenario`, `app`,
`hardware`, `presenter`, `fallback`, `cells`, `runs`, `presents`, `skips`, `glyph_blits`,
`glyph_hits`, `glyph_misses`, `fills`, `scroll_us`, `paint_us`, `present_us`, `total_us`,
`mem_bytes`. `mode` is `legacy` or `shared`; `presenter` is one of `memory|glyph|gdi|d3d7`
(or legacy honest default when unavailable, documented, never fabricated); `fallback` is
`0|1` (true if fallback occurred/presenter is fallback); `skips` maps clean skips/idle clean
skips; `fills` maps fill calls; timings are microseconds; `mem_bytes` is high-water measured
heap/arena+GPA bytes for the run (see §4.8).

Scenario names and canonical order:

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

`all` is accepted by CLI as an alias that emits all applicable scenarios in the order above
(not a scenario name in TSV lines unless the tool's documented `all` behavior expands; concrete
lines use exact names above). Each scenario has deterministic scripted steps and emits one
schema-v2 line; no fake presenter/fallback values. Expected invariants to gate: active cell
scenarios emit non-zero changed cells/runs/presents as applicable; non-drag `cell_mouse_move`
emits zero changed cells and zero presents; `cell_idle` emits zero presents; `pixel_play`/
`pixel_pan`/`pixel_scale` emit non-zero present/paint work on production path; legacy and shared
content/hash equivalence checked where comparable (`--verify`).

Scenario definitions (locked for E2/E3/C6):

| Scenario | Semantic steps | Primary apps |
|---|---|---|
| `cell_typing` | Deterministic single-character/short-line edit with cell diff; keystroke changed cells ≤20 target, present/glyph work measured. | z9edit; undersanded dirty cell update |
| `cell_mouse_move` | Mouse move without dragging over cells; zero changed cells/presents. | z9edit |
| `cell_scroll` | One wheel notch (3 lines) / one-row scroll; full-repaint equivalence checked; shared scroll single-owner counters. | z9edit |
| `cell_full` | Full cell redraw after resize/theme/full invalidation/layer switch or production full frame; includes hybrid full cell+art frame where applicable. | gfx_demo; undersanded; cell-only smoke/bench |
| `cell_theme` | Theme cycle (white/solarized/dark/white) forcing full invalidation; goldens/dumps unchanged. | z9edit |
| `cell_idle` | Idle frames with no input/damage; zero presents and zero changed cells. | z9edit, gfx_demo (and present_bench) |
| `pixel_pan` | Production pixel present/pan update over decoded image/surface; lock/present/damage measured, no per-pixel rerender when comparable. | z98view |
| `pixel_scale` | Production pixel scaled present scale 1..4 (nearest pre-STOP; z9gb each scale 1/2/3/4); framebuffer/readback exactness. | z98view scale seam; z9gb scale 1..4 |

Per-app covered scenario matrix (required STOP captures):

| App/harness | Required schema-v2 scenarios | Notes |
|---|---|---|
| `z9edit_harness.exe` | `cell_typing`, `cell_mouse_move`, `cell_scroll`, `cell_theme`, `cell_idle` | Production `uiPaint`/event-step/theme path; deterministic fixture `edit_smoke.z98`; cell_full via full invalidation covered by theme/resize assertions/golden. |
| `gfx_demo.exe` | `cell_full`, `cell_idle` | Production `paint`/move/resize/theme path; grid golden byte-identical; work mirror mapping. |
| `z98view.exe` | `pixel_pan`, `pixel_scale` | Production decode/present/pump path; image fixture; pan/scale scripted without duplicating renderer; BMP geometry/esc behavior unchanged. |
| `under.exe` (undersanded) | `cell_full`, `cell_typing` | Production `main.zig`/`loop_gfx`/`frame_gfx` frame path (not native `perf_test.zig`); full cell+art frame and dirty cell update; layer switch/restore full invalidation. |
| `z9gb.exe` | `pixel_scale` (runs for scale 1,2,3,4; plus `pixel_pan` if production pan path exists) | Production Win32 windowed path `--windowed --scale N --frames N --rom <minimal.gb>`; framebuffer/readback exact; headless production `--fb-out` hash/count verification. |
| `present_bench.exe` | all applicable scenarios in exact order (`cell_typing`, `cell_mouse_move`, `cell_scroll`, `cell_full`, `cell_theme`, `cell_idle`, `pixel_pan`, `pixel_scale`) | Legacy mode E2; shared mode C6; `--verify` content/hash equivalence; honest presenter/fallback/stats/glyph/memory fields. |
| Kit apps/visual checks | Visual checks per kit manifest/cookbook; no fake schema lines | Full `p5_all_kit` 20-app visual/launch smoke on target; record pass/fail per app. |

### 4.2 Windowed vs headless rules

- **Windowed target runs (authoritative STOP data):** Run on Win98/Pentium 4/DirectDraw7 with a
  real display/backend. Measure real GDI/DDraw/CPU present cost, actual presenter kind/fallback,
  real glyph/skia work, actual surface restore/scale path, and process memory. Record `hardware`
  as the operator target id (e.g. `win98-p4-dd7`). Must be production paint/present path; no
  synthetic fake present timing.
- **Headless runs (CI/determinism only):** Use memory backend / `gfxOpenMemory` /
  `gfxPxOpenMemory` / pure renderer output where that production path supports memory.
  Verify scenario order, counts, hashes, token/grid dumps, idle zero presents, scroll
  equivalence, and `--verify` content/hash equality. Never claim STOP performance/memory
  numbers from headless runs; `presenter=memory` is honest in those lines.
- **Windowed-only production entries:** `undersanded` GUI `main.zig`, `z98view` windowed open,
  and `z9gb --windowed` are windowed production paths. Their STOP schema captures must be
  windowed on the target (unless the app has an honest memory mode that drives the same
  production frame code; it must report that mode honestly). Headless build/count/hash checks
  may use `present_bench --headless`, existing production headless modes (`z9gb --headless
  --fb-out`), or pure model dumps, but must not fabricate windowed presenter/cost data.
  Missing required windowed scenario data at STOP = STOP-present.
- **Presenter/fallback honesty:** `presenter` must come from `gfxPresenterInfo`/
  `gfxPxPresenterInfo` or documented legacy defaults; `fallback=1` when GDI/memory fallback is
  active; `Z98_GFX_SOFTWARE=1`/forced-GDI and `Z98_GFX_PRESENTER` test runs must report the
  selected presenter accurately. Fixed environment (`Z98_GFX_FORCE_DDRAW`, `Z98_GFX_SOFTWARE`,
  `Z98_GFX_FORCE_TEXT_FALLBACK`, `Z98_GFX_NO_GLYPH_CACHE`) is recorded with the command.

### 4.3 Per-app harness commands (exact target contract for E3)

E3 must implement deterministic scripted `--present-bench` modes using production
paint/present code and preserve normal CLI behavior/goldens/tiers. The canonical invocation
grammar is:

```text
<exe> --present-bench --mode <legacy|shared> --scenario <name|all>
      [--frames <N>] [--headless|--windowed] [--presenter <auto|gdi|glyph|memory|d3d7>]
      [--verify] [app-specific production args]
```

Windowed commands wrap `wine` with Xvfb on host or run directly on Win98 target. Package
relative commands (from `<out_dir>`):

```sh
# z9edit harness (production modules), fixture edit_smoke.z98
# Headless determinism/count check:
wine bin/z9edit_harness.exe --present-bench --headless --mode legacy --scenario cell_typing --frames 30
wine bin/z9edit_harness.exe --present-bench --headless --mode legacy --scenario cell_mouse_move --frames 30
wine bin/z9edit_harness.exe --present-bench --headless --mode legacy --scenario cell_scroll --frames 30
wine bin/z9edit_harness.exe --present-bench --headless --mode legacy --scenario cell_theme --frames 30
wine bin/z9edit_harness.exe --present-bench --headless --mode legacy --scenario cell_idle --frames 30
# Windowed target (authoritative; replace legacy with shared after M2/C6):
xvfb-run -a -s "-screen 0 1024x768x24" wine bin/z9edit_harness.exe \
  --present-bench --windowed --mode legacy --scenario cell_typing --frames 30
# Run the same for cell_mouse_move, cell_scroll, cell_theme, cell_idle (and shared mode post-migration).

# gfx_demo production entry
wine bin/gfx_demo.exe --present-bench --headless --mode legacy --scenario cell_full --frames 30
wine bin/gfx_demo.exe --present-bench --headless --mode legacy --scenario cell_idle --frames 30
xvfb-run -a -s "-screen 0 1024x768x24" wine bin/gfx_demo.exe \
  --present-bench --windowed --mode legacy --scenario cell_full --frames 30
# plus cell_idle windowed; replace mode legacy with shared post-migration.

# z98view production entry (windowed production path; image fixture in case dir)
xvfb-run -a -s "-screen 0 1024x768x24" wine bin/z98view.exe fixtures/img_big.png \
  --present-bench --windowed --mode legacy --scenario pixel_pan --frames 30
xvfb-run -a -s "-screen 0 1024x768x24" wine bin/z98view.exe fixtures/img_big.png \
  --present-bench --windowed --mode legacy --scenario pixel_scale --frames 30
# Headless count/hash only if production memory path drives same renderer; otherwise omit/fail closed.

# undersanded production GUI frame path (data.z98/sample.txt/assets beside exe)
xvfb-run -a -s "-screen 0 1024x768x24" wine bin/undersanded/under.exe \
  --present-bench --windowed --mode legacy --scenario cell_typing --frames 30
xvfb-run -a -s "-screen 0 1024x768x24" wine bin/undersanded/under.exe \
  --present-bench --windowed --mode legacy --scenario cell_full --frames 30
# Use production main.zig/loop_gfx/frame_gfx, never native memory-only perf_test.zig.

# z9gb production Win32 entry with deterministic synthetic ROM, scale 1..4
wine bin/z9gb.exe --windowed --rom data/minimal.gb --scale 1 --frames 60 \
  --present-bench --mode legacy --scenario pixel_scale --verify --fb-out out_s1.fb
# repeat --scale 2, 3, 4; headless production count/hash:
wine bin/z9gb.exe --headless --rom data/minimal.gb --scale 1 --frames 60 \
  --fb-out headless_s1.fb
# (bench flags may be appended to production args; preserve existing CLI and output)

# present_bench aggregate (both modes; legacy E2, shared C6)
wine bin/present_bench.exe --mode legacy --scenario all --headless --frames 30
xvfb-run -a -s "-screen 0 1024x768x24" wine bin/present_bench.exe \
  --mode legacy --scenario all --windowed --frames 30
wine bin/present_bench.exe --mode legacy --scenario all --headless --verify
# after C6: --mode shared; after M migrations, app commands use --mode shared.

# kit manifest/package verification and visual smoke + kit apps
( cd <out_dir> && tr -d '\r' < manifest.txt | awk '/^[0-9a-f]{64}  /' > /tmp/ddraw_stop_sha256 && \
  sha256sum -c /tmp/ddraw_stop_sha256 )
awk -F'|' '!/^#/ && NF >= 6 {print $4}' kit/manifest.txt   # list all 20 prebuilt app EXEs
# For each kit prebuilt app: (cd kit/prebuilt/<app> && wine <app>.exe <fast command from
# kit/cookbook.md>); operator records screen/visual result and baseline-vs-shared match.
# Kit apps are the 20 manifest rows: z98time, qrtool, z98res, z98drop, z98shot, z98view,
# z98wall, z98zip, z98tls, tls_demo, z98arch, z98sky, z98up, z98clip, z98gem, z98irc,
# z98print, z98dav, z98feed, z98epub.
```

Notes locked for E3:

- `--present-bench` must not alter existing normal CLI behavior, production flag rejection
  checks (e.g., `tier_edit_gui.sh` production negative flag check; `tier_pass`/`tier_gem`/etc.
  removed-flag checks), or golden/tier output. For z9edit, production binary remains free of
  test flags; bench runs through `z9edit_harness.exe` (plus production `z9edit.exe` in package
  for visual smoke). Package includes both.
- `z9edit` fixture `examples/z98/z9edit/tests/fixtures/edit_smoke.z98` (or package copy beside
  harness); `gfx_demo` uses internal scripted paint; `z98view` image fixture (package copy of
  `img_big.png` or `img.png`); undersanded data/assets staged beside `under.exe`; z9gb
  synthetic ROM `minimal.gb` in `data/`.
- Each app bench emits schema-v2 lines on stdout (or a documented output file with exact
  commands in manifest); all scenario lines include exact field order. Normal outputs required
  by existing tiers (`READY`, `THEME`, `PRESENT_TEST OK`, `TEXT_TEST OK`, etc.) remain unchanged
  when not in bench mode.
- `--verify` checks content/hash equivalence between legacy and shared where comparable
  (cell dumps/tokens, framebuffer hashes, pixel dumps); `--verify` failures are hard failures,
  not warnings.

### 4.4 Baseline/shared executable package directories and manifests

Package script created in E3: `scripts/win32_cross/prepare_ddraw_stop_package.sh
<baseline|shared> <zig1> <out_dir>`. Output directories are git-ignored under `lin_bin/`:

- Baseline (seed v183; frozen at E3, never overwritten after Phase C starts):
  `lin_bin/ddraw_stop/baseline/`
- Shared (seed v184; built in S1 from rotated seed v184):
  `lin_bin/ddraw_stop/shared_v184/`

Exact package layout (same shape for baseline and shared):

```text
<out_dir>/
  manifest.txt                 # label, seed, fixed point, compiler, sha256 + exact commands
  bin/
    z9edit.exe                 # production GUI visual smoke (normal CLI only)
    z9edit_harness.exe         # --present-bench harness (production modules)
    gfx_demo.exe               # production + --present-bench
    z98view.exe                # production + --present-bench
    z9gb.exe                   # production + --present-bench
    present_bench.exe          # schema-v2 benchmark harness
    undersanded/
      under.exe                # production GUI + --present-bench
      data.z98
      sample.txt
      assets/                  # assets.man, out/*.zsp, audio/*.wav (runtime content)
  data/
    minimal.gb                 # z9gb deterministic synthetic ROM copy (examples/z98/z9gb/testdata/synth/minimal.gb)
  fixtures/
    edit_smoke.z98             # z9edit bench/visual fixture copy
    img_big.png                # z98view bench/visual fixture copy (or img.png)
  kit/                         # full p5_all_kit generated by scripts/win32_cross/prepare_p5_all_kit.sh
    README.txt
    cookbook.md
    manifest.txt               # app|milestone|source_entry|prebuilt_exe|source_dir|prebuilt_dir
    prebuilt/<app>/<app>.exe + configs/samples/tests/
    src/<app>/                 # emitted C/H + wrappers + tests
```

`manifest.txt` exact contract:

```text
# DDraw STOP package manifest
label=<baseline|shared>
seed=<v183|v184>
fixed_point=f6f7fc8adecc6c38802e2acfa04000aa
compiler=<absolute path and version/fixed-point verification line>
source_head=<git HEAD used to build>
# Win98 COMMAND.COM setup line (run once per prompt; no trailing space); manifest is CRLF
target_setup=set PRESENT_HARDWARE=win98-p4-dd7
# sha256 over every file except manifest.txt, relative path sorted
<64-hex-sha256>  <relative-path>
# exact operator commands per app/scenario (same commands as §4.3, with baseline/shared mode)
# COMMAND.COM-safe: direct executable invocation, no set/&&/||/cmd.exe-only syntax
command=<app>|<scenario>|<mode>|<windowed|headless>|<exact command line>
# visual/kit checklist reference
kit_manifest=kit/manifest.txt
```

Baseline/Shared package rules:

- Baseline uses seed v183 compiler/kit fixed point `f6f7fc8adecc6c38802e2acfa04000aa`; shared
  uses seed v184 after S1 rotation. Package generation must fail on seed/fixed-point mismatch,
  missing app/kit artifact, or Win9x import gate failure.
- Baseline package is immutable after Phase C starts; S1 builds shared into a separate path and
  verifies baseline checksums unchanged. No package writes outside `lin_bin/ddraw_stop/` and
  build scratch.
- Manifest includes sha256 for all executables/kit files (no silent exclusion); operator can
  verify with `sha256sum -c`/equivalent on target or host. Exact commands include working
  directory assumptions (undersanded content beside exe; kit app folders).
- `present_bench` app id values: `z9edit`, `gfx_demo`, `z98view`, `undersanded`, `z9gb`,
  `present_bench`, `kit`; `hardware` id operator-supplied target label; `mode` exact
  `legacy|shared`.

### 4.5 Visual and golden checks (protected matrix)

| Consumer | Protected checks/goldens | Migration gate evidence |
|---|---|---|
| z9edit | `tests/fixtures/edit_smoke.expected` save bytes; `READY`/screenshot/theme-paint/`THEMETEST OK`/idle screenshots; runtime/compile RSS; lexer md5 3x; no gfx in core | `tier_edit.sh`, `tier_edit_gui.sh`, `--present-bench`; screenshots remain visually equivalent/approved (no silent rebaseline) |
| gfx_demo | `tests/golden/grid.txt` byte-identical; wheel/theme/live/present/text work assertions per updated mapping | `tier_gfx.sh`; grid golden unchanged; work assertions explicitly documented mapping |
| qrtool | Native QR matrix/BMP golden, `--show` Windows-only behavior; no committed cell window golden | `tier_qr.sh`; Windows `--show` smoke/visual evidence on target |
| ui_gfx/common | `ui_gfx_test` token/theme/contrast/draw/scroll/clipboard; `ui_event_test` pump/focus/resize/drag; `ui_settings`/`ui_replay`/`ui_geom`; token dumps semantic-front | `tier_ui_gfx.sh`, `tier_common.sh`; dumps token goldens unchanged |
| z9edit harness | `THEMETEST OK`, `PRESENT`? (gfx_demo has work hooks), save/theme/idle, clip/ctrl/key/wheel | `tier_edit_gui.sh`; no behavior drift |
| z98irc | Replay transcript/screen/RLE/help/theme/history/modal assertions; no committed screen golden | `tier_irc.sh`; screen/token assertions unchanged |
| z98gem | Replay/screen/paint count/theme/help/TOFU assertions; memory path | `tier_gem.sh`, `tier_gem_live.sh`; unchanged |
| z98dav | `commander_test` fast/safe + committed `main/help.screen/.tokens` | `tier_dav.sh`; byte-identical fast/safe goldens |
| z98feed | `reader_test` fast/safe + committed `main/help/add/confirm.screen/.tokens`; cache/peak metrics | `tier_feed.sh`; byte-identical fast/safe goldens |
| z98epub | `reader_ui_test` fast/safe + committed `library/reader/help/toc.screen/.tokens`; peak/cap metrics | `tier_epub.sh`; byte-identical fast/safe goldens |
| z98print | Harness screen/token assertions, help/focus/TOFU, runtime BSS cap `PRE_BSS=35431968` | `tier_print.sh`; BSS <= cap, screen/token checks unchanged |
| z98view | BMP header/dim geometry, format/error/`--esc-test` logs, budget test <=24MB/8MB, codec KATs own pixels | `tier_view.sh`, `budget_test`; geometry/log/esc unchanged; bench schema |
| undersanded | `art_fight.golden` checksum `0x8e103355` + non-vacuity, M8 `dump_grid_*.golden`, `perf_log.golden`, decoded asset goldens, `px_*` tests | `tier_m9_px.sh`, `tier_m10_assets.sh`, px/art/perf tests; unchanged + bench schema |
| z9gb | `dmg-acid2.fb`/`cgb-acid2.fb` sha256, scale-2 windowed vs headless fb compare, readback scale 2/4, perf shape/metrics | `tier_smoke/dmg/cgb/win32/perf/dynarec/audio`; framebuffer/readback unchanged + scale bench |
| Resident popups | `win_m4a_qr_window_xmod/expected.txt`; tier close/Esc/click/BMP fallback; `stdlib_qr_dib_xmod` pure DIB | `tier_clip/drop/res/res_launch`, fixture runner; unchanged |
| Fixtures/backend | `win_m2_gdi_gfx_xmod`, `win_m2_shell_gfx_xmod`, `win_m3_px_variable_xmod`, `win_m4a_qr_window_xmod`, `win_m4d_gfx_scroll_xmod` `expected.txt`/NOTES; `stdlib_*_xmod`; Win9x import gates | `run_fixtures.sh` + new `run_present_backend_fixtures.sh`, `check_win9x_imports.sh 9x`, `check_win32_bindings.sh` |
| Kit | `p5_all_kit/manifest.txt` 20 apps; `cookbook.md` smoke/field checks; source wrappers OWC/MinGW/MSVC; kit manifest verification | Baseline/shared kit visual smoke per operator STOP checklist; no false hardware claim |

Visual checks on target (operator): launch each package extra app and each of the 20 kit
prebuilt apps, capture/compare key screen/golden behavior per cookbook (theme cycle, help/modal,
scroll/edit, image view/save, QR popup open/close, z9gb scale 1..4, undersanded pages/art/audio)
and record screenshots/notes. Baseline vs shared visible output must match unless an explicitly
approved change exists; any unexpected visual delta = STOP-present.

### 4.6 Memory reporting (arena+GPA/BSS/RSS)

- Report per app/scenario baseline vs shared: (a) arena+GPA high-water bytes, using
  `std_gpa.gpaStats` / local `Gpa` owner accounting where available; (b) struct/static BSS
  size from emitted PE (`i686-w64-mingw32-size`/`objdump .bss`; preserve z98print
  `PRE_BSS=35431968` gate); (c) runtime RSS/high-water from `/usr/bin/time -v` on host
  (Wine-inclusive; explicitly caveated) and operator OS measurement on Win98 target (document
  tool/command); (d) glyph-cache allocation visibility: lazy 2 MiB GPA (`8192 * 256`) appears
  in GPA high-water/RSS when active and is freed on cell `gfxClose`; report cache hit/miss and
  fallback (`Z98_GFX_NO_GLYPH_CACHE=1`/allocation failure/metrics >8x16).
- `mem_bytes` in schema v2 is the measured high-water heap/arena+GPA bytes for that run when
  instrumented; if only RSS/BSS is available, record the actual value and method in the STOP
  review notes, never invent a lower number. Existing stage budgets/peaks (z98view <=24 MB live/
  <=8 MB scratch, z98epub peaks <=5 MB, z98feed cache budget, z98print BSS cap, z9edit/gfx_demo
  compile/runtime RSS gates) remain gates; no hidden new ceiling.
- Report struct/static memory, arena/GPA, BSS, and RSS separately; note that host RSS includes
  Wine/loader overhead and target Win98 measurements are authoritative per spec §4/§8.

### 4.7 Operator STOP review template (`docs/development/ddraw-stop-review.md`)

E3/S2/S3 use this template; missing/incomplete fields = STOP-present (no Phase D/v185).

```markdown
# DDraw STOP review
Target: Windows 98, Pentium 4, DirectDraw7 (hardware=<id>)
Packages: baseline manifest sha256/date: <...>; shared_v184 manifest sha256/date: <...>
Verification: sha256 checks, Win9x import gates, kit manifest, fixed point f6f7fc8a...

## Metrics matrix (paste schema-v2 lines or attach files)
| App | Scenario | Mode | Windowed/Headless | Line / artifact | Pass/notes |
... all required apps/scenarios from §4.1 ...

Missing target/scenario data: <list or NONE>

## Visual/golden checks
| App/kit | Command/check | Baseline result | Shared result | Match/approved delta |
... z9edit, gfx_demo, z98view, undersanded, z9gb, present_bench, 20 kit apps/visual checks ...

## Memory
| App | arena+GPA high-water | BSS | RSS (host/target method) | glyph cache active/hit/miss | notes |
... baseline vs shared; no hidden cap; operator judgment ...

## Worth / decision
Operator judgment on perceived/measured worth and memory tradeoff: <text>
Decision: PROCEED | STOP
If STOP: plan ends after S (no Phase D, no v185).
If PROCEED:
  Approved D3D7 performance/memory targets: <explicit values/evidence basis>
  Approved pixel scaling filter (nearest/bilinear) and correctness criteria: <...>
  Required alignment fixture acceptance on this hardware: <...>
  Operator hardware validation requirement for D5: mandatory
Sign-off: <operator/date>
```

### 4.8 Stop decision gates

- S2 hard stop: no Phase D code/fixture/seed v185 until `ddraw-stop-review.md` records
  complete same-target baseline vs shared schema-v2 metrics, visual checks, memory judgment,
  explicit `PROCEED`, and approved D3D7 targets/filter. Any missing/rejected value or STOP =
  STOP-present/end plan.
- D1 alignment checkpoint must pass on operator hardware before D2 batching commit; missing
  evidence = STOP-present.
- D5 mandatory operator hardware validation; never claim PASS from host/Wine alone.

## 5. Migration Waves (locked order and prerequisites)

| Wave | Task | Consumers | Prerequisites / gates |
|---|---|---|---|
| W0 | C1 `std_cell` | pure retained cell surface helper/fixtures (`stdlib_cell_{surface,diff,scroll,dumps}_xmod`) | fixture pins + §11 counts `131/130/17/113/95/17/1`; refreshed scratch compiler |
| W0 | C2 `std_present` | presenter contract/constants/fallbacks/glyph slots/fixture | `stdlib_present_contract_xmod`; counts `132/131/17/114/96/17/1` |
| W0 | C3 `std_ui` shared path | std_ui fixture suite + `ui_gfx_test`/`ui_event_test`/`tier_dav` | legacy `UiBackend`/dumps unchanged; `uiSurfaceView`/`uiDrawShared` tests |
| W0 | C4 shared CPU cell presenter/glyph cache/bridge | `std_gfx` + fixture runner; `tier_gfx`, `tier_ui_gfx`, backend fixtures | `GfxWork` mirror mapping, glyph-cache owner/fallback, import/RSS gates |
| W0 | C5 shared pixel presenter/RGB32/scale | `std_gfx_px*`; px/art/perf/view/backend fixtures | `stdlib_px_core_damage_xmod`, `win_m5_px_shared_xmod`; existing 565/attach/restore preserved |
| W0 | C6 shared benchmark mode | `present_bench` `--mode shared`, `run_present_metrics.sh` | schema-v2 legacy/shared parity/`--verify`; no hardware claims before S2 |
| M1 | Migrate `ui_gfx` + std_ui apps | common/ui_gfx, ui_app; z98irc, z98gem, z98dav, z98feed UI, z98epub, z98print; common tests/stubs | `tier_ui_gfx`, `tier_common`, `tier_irc`, `tier_gem`, `tier_dav`, `tier_feed`, `tier_epub`, `tier_print`; goldens/token dumps unchanged; `ui_gfx.close` in close paths; no per-cell draw |
| M2 | Migrate `z9edit` | z9edit ui/app/harness | `tier_edit`, `tier_edit_gui`, save/theme/idle/screenshots, dirty gates, bench |
| M3 | Migrate `gfx_demo`, `qrtool`, common cell tests | gfx_demo, qrtool `--show`, ui_event/ui_gfx tests/stubs | `tier_gfx`, `tier_qr`, `tier_common`, `tier_ui_gfx`; grid golden unchanged; work mapping; stub additive APIs |
| M4 | Migrate `z98view` | z98view pixel path | `tier_view`, budget test, import/cross, bench pan/scale; geometry/BMP/esc unchanged |
| M5 | Migrate `undersanded` | undersanded cell+pixel hybrid | `px_core/art/perf/px_test`, M9/M10/ M15 chain/build, goldens/checksum/perf, bench; layer transition/full invalidation |
| M6 | Migrate remaining consumers and popups | z9gb, std_resident_pal QR popup, z98clip/z98drop/z98res, z98feed popup, backend fixtures, `run_gfx_consumers.sh` | z9gb tiers/probes, resident tiers, backend fixture runner, grep no direct backend draws/glyph raster/app scroll; legacy `std_ddraw` probes only |
| S | Freeze/STOP | docs/gates/seed v184/kit/packages/post metrics/operator review | full matrix + rotated v184 + baseline/shared packages/manifests + operator PROCEED/STOP |
| D | Conditional D3D7 | only after S2 PROCEED | D1 alignment first, D2-D5, v185; cancelled on STOP |

Dependency notes: M1 depends on C3/C4/C6; M2 on C1/C4/C6; M3 on C1/C4/C6; M4 on C5/C6;
M5 on C4/C5/C6; M6 on C4/C5/C6; all migrations complete before S1 freeze. Capture-only
`z98wall`/`z98shot`/`pixel_source_win` are not assigned a migration wave and remain unchanged.

## 6. Risk Register

| Risk | Impact | Mitigation / gate | Stop trigger |
|---|---|---|---|
| Missed consumer or hidden direct paint/backend/glyph/scroll call | UI bypasses shared substrate, regression/incomplete migration | Step 1 directory/symbol lock; migration tasks grep for direct backend draws/glyph raster/app scroll; fixture/tier coverage; every consumer has an assigned wave | Any missed consumer or direct escape found = STOP-present |
| `std_ui` fields/internals used directly by apps/tests | Public API/golden break | Preserve `Ui` fields/layout/`ch=0`/dump semantics; `uiSurfaceView`/`uiDrawShared` additive; keep `UiBackend` | Field/semantic contradiction or golden change = STOP-present |
| DD7/GDI/theme/cache semantics drift | Visual/golden regressions, wrong fallback | Preserve DD7-software/GDI/memory chain, theme invalidation, forced-GDI/text-fallback hooks; 2 MiB glyph cache owner/key/lifetime/fallback; dumps goldens | Unapproved behavior/golden/theme change or fallback failure = STOP-present |
| RGB32/scaling compatibility for z9gb | Wrong colors/hash/scale 1..4 | Preserve 565 and 0x00RRGGBB lane; nearest CPU/GDI/DD-software pre-STOP; readback/golden checks; STOP-approved filter for D3D7 | Scaling/hash mismatch or missing filter approval = STOP-present |
| Hybrid layer switching / popup lifetime | Stale pixels, wrong z-order/lifetime, double window | Spec one cell + one pixel Gfx; explicit layer switch full invalidation; QR popup uses separate pixel instance; no arbitrary-N API; close/restore tests | Ownership/scope mismatch or missed popup = STOP-present |
| Static singleton/lifetime and process-shape violations | Cross-instance corruption, leak, double close | Keep existing static singleton contracts; glyph cache freed on cell close; shadow buffers freed by `ui_gfx.close`; resident popup non-blocking single loop | New window/instance model or lifetime contradiction = STOP-present |
| Win9x import/RSS/BSS gates | Binary fails on target or memory regression | Closed-world `check_win9x_imports.sh 9x`, dynamic ddraw only, no MSVCRT; binding count gate; z98print BSS cap; z9edit/gfx_demo RSS; memory reporting per app | Failed C89/Win9x/import/gate or unexpected BSS/RSS movement = STOP-present |
| Fixture/gate/seed drift | Hidden rebaseline or missing provenance | Existing fixtures/goldens unchanged except documented additive expectations; new fixtures need README/provenance + `expected_dirs.txt`; fixed point `f6f7fc8a...`; seed v183 baseline/v184 shared/v185 D5 | Unapproved fixture/gate/seed rebaseline or fixed-point move = STOP-present |
| Measurement dishonesty/insufficient evidence | Wrong STOP/D3D7 decision | Schema-v2 exact fields/order; windowed target authoritative; headless only counts/hashes; presenter/fallback honest; checksums/manifests; operator template | Missing/failed operator hardware evidence or incomplete STOP review = STOP-present |
| D3D7 alignment/alpha/lost-surface/scroll-copy bugs | Golden divergence/crash after approval | Pure helpers + alignment fixture before D2 batching; D3D7 separate atlas; CPU/GDI/memory fallbacks; hardware validation D5 | Alignment checkpoint failure or missing hardware evidence = STOP-present |
| Memory/perf cost rejected at STOP | Wasted D3D7 phase | Report arena+GPA/BSS/RSS per app baseline vs shared; operator judges worth with no hidden cap; no D3D7 before PROCEED | Operator rejects cost or values incomplete = STOP-present |
| API/ownership/scope contradiction discovered during migration | Unsafe improvisation | Stop and report specifics; do not widen scope or invent behavior | Any contradiction = STOP-present |

## 7. Hard Stops and STOP Conditions

Hard stops (spec §9/plan constraints):

1. Unapproved golden/behavior change (including token dumps, screenshots, save bytes,
   grid/art/framebuffer goldens, input/theme/clipboard semantics).
2. Missed consumer or direct app backend draw/glyph raster/app scroll left on bespoke path.
3. Failed C89/Win9x/no-CRT/import/binding-count gate, unexpected BSS/RSS movement, or broken
   fixture pin/provenance.
4. Memory/perf cost rejected at STOP, or baseline/post metrics missing/incomplete.
5. Missing/failing operator Win98/P4/DD7 hardware evidence, missing S2 PROCEED, missing
   approved D3D7 targets/filter, or failed D1 alignment checkpoint.
6. Unapproved fixture/gate/seed rebaseline or fixed-point movement (must stay
   `f6f7fc8adecc6c38802e2acfa04000aa` unless operator-approved compiler change).
7. API/ownership/scope contradiction (including extra window/process shape, `std_ui`/`std_gfx`/
   `std_gfx_px` compatibility break, missing required APIs, or capture-only consumer pulled into
   migration).

STOP-present protocol: when any hard stop, missed consumer, contradiction, or unavailable/
missing required evidence is found, report `BLOCKED`/`STOP-present` with exact file/line/command
evidence; do not improvise or silently rebaseline. In Phase D, any STOP-present means no Phase
D work beyond the approved boundary, no seed v185, and end plan if S2 is STOP.

## 8. Verification Assertion (Step 4)

Step 1 directory coverage is checked by this shell assertion (report rows contain every
directory hit from the grep output; required sections present):

```sh
PAT='std_gfx|std_ui|std_gfx_px|std_ddraw|ui_gfx|gfxDrawText|gfxFillRect|gfxClear|gfxPx|gfxNativeState|std_resident|showQrWindow|pollQrWindow|closeQrWindow|pixel_source_win'
grep -rlE --exclude-dir=.git "$PAT" examples/z98 sf/src scripts repro stdlib_test tests \
  | sed 's#/[^/]*$##' | sort -u > /tmp/e1_grep_dirs
while read -r d; do
  grep -Fq "\`$d\`" docs/development/ddraw-migration-evaluation.md || { echo "MISSING $d"; exit 1; }
done < /tmp/e1_grep_dirs
for s in 'Risk Register' 'Hard Stops and STOP Conditions' 'Measurement Protocol' \
         'Baseline/shared executable package' 'Operator STOP review template' \
         'Call-Site Blast-Radius Map' 'Migration Waves'; do
  grep -Fq "$s" docs/development/ddraw-migration-evaluation.md || { echo "MISSING SECTION $s"; exit 1; }
done
```

Expected result on this report: all 66 directories found; all required sections found;
`git diff --check` clean. (The exact command and result are also recorded in the E1 task
report.)
