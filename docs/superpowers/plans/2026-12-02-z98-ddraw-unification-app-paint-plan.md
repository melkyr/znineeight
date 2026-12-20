# Z98 DDraw Unification and App Paint Follow-up Implementation Plan

**Status:** SUPERSEDED / CLOSED — operator ruling 2026-12-20

Operator ruled this plan superseded and closed. No work was performed under this plan; it is superseded by `docs/superpowers/plans/2026-12-20-ddraw-shared-presentation-plan.md`. Do not execute separately. The shared presentation substrate/direct migration plan covers the intended outcomes; unchecked boxes are historical bookkeeping only.

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Replace the duplicated DirectDraw7 bindings in `std_ddraw_pal.zig` and `std_gfx_pal.zig` with one shared low-level core, then remove the remaining app-level full-repaint/present cost in z9edit and UnderSanded without changing public APIs, pixels, gameplay, or Win9x compatibility.

**Architecture:** Extract the COM GUIDs, vtables, dynamic `ddraw.dll` load, `DirectDrawCreate`/DD7 handshake, surface creation, and clipper creation into `sf/src/std_ddraw_core.zig`. Both existing PALs keep their public state fields and window/event code, but delegate all DirectDraw COM work to the core. Then add dirty-line painting to z9edit and batched/conditional present planning to UnderSanded. The stdlib public surfaces (`ddraw*` and `gfx*`) do not change.

**Tech Stack:** Z98 source (Zig-like subset), C89 emission, no-CRT MinGW Win32, DirectDraw7 (dynamic load), GDI, Wine/Xvfb evidence, OpenWatcom/MSVC6 static-CRT kits.

**Spec:** No separate DDraw/app-paint design doc exists. This plan is the follow-up design authorized by `docs/superpowers/plans/2026-11-17-example-performance-program.md` line 635 (future/separate DDraw ruling C) and its Task 19 recommendations in lines 548-565. The closed stdlib non-goals are recorded in `docs/superpowers/specs/2026-12-01-z98-stdlib-paint-present-design.md` lines 13, 35, and 131. The performance baseline and measurement rules are in `docs/superpowers/plans/2026-11-17-example-performance-program.md`.

## Global Constraints

- Baseline: branch `zig1_start`, HEAD `ebb91070`, seed v153. Execute in a fresh worktree `../znineeight/.worktrees/ddraw-app-paint` on branch `followup/ddraw-app-paint` from `ebb91070`; never work directly on `zig1_start`.
- Public API freeze: `std_ddraw.zig` (`Ddraw`, `DdrawError`, `DdrawEvent`, `ddrawOpen`, `ddrawPresent`, `ddrawPoll`, `ddrawSetScale`, `ddrawWindow`, `ddrawClose`) and `std_gfx.zig` (`Gfx`, all existing `gfx*`) keep their exact signatures and behavior. `std_ddraw_core.zig` is internal; do not add it to an app-facing barrel.
- `pal.State` field layout may not change. In particular `std_gfx_pal.State.dd`, `.dd7`, `.dd_lib`, `.dd_create`, `.primary`, `.back`, `.clipper` and `std_ddraw_pal.State` fields stay in place, because `std_gfx_px.zig` reads `pst.dd7`/`pst.primary` and Undersanded reads `gfxNativeState(g).hwnd`.
- Do not change gameplay, RNG, save, audio, data, or asset behavior. Do not add heap allocation, threads, timers, or a second window.
- DirectDraw remains dynamically loaded. The resulting exe must import no static `DDRAW.DLL`; do not add `-lddraw`. No `CoInitialize`, no fullscreen, no `Flip`, no `SetDisplayMode`.
- Preserve these exact log markers: `DirectDrawCreate hr=0x00000000`, `QueryInterface(IID_IDirectDraw7) hr=0x00000000`, `SetCooperativeLevel(DDSCL_NORMAL) hr=0x00000000`, `gfx: backend=ddraw`, `gfx: backend=gdi`, and `gfxPx: backend=ddraw|gdi`.
- Preserve `Z98_GFX_SOFTWARE=1` and `Z98_GFX_FORCE_TEXT_FALLBACK=1` test-only behavior. Do not add new product environment switches.
- Pixel/byte identity gates: cell grid golden, z9edit save/lexer/theme assertions, px art checksum `0x8e103355`, perf shape `perf frames=4 p50=2ms p95=4ms p99=4ms`; all must remain unchanged.
- Fast gates run on host/Wine. Win98 operator hardware remains the authority for visible DDraw/GDI behavior; Wine screenshots are evidence, not a pixel gate.
- Run the 9x import gate after every Win32 build: `bash scripts/win32_cross/check_win9x_imports.sh <exe> 9x`.
- Never push, reset, checkout, restore, clean, stash, or force-push. Commit only the files named by the current task.
- Seed rotation happens only in Task 6. No task before it edits `release/seed/`.

## Review Focus

- **Shared DDraw open/close lifetime:** a failure in load, create, QueryInterface, cooperative level, primary, offscreen, or clipper must release exactly the handles already acquired, free `ddraw.dll` once, and never leave a stale pointer in either PAL.
- **Surface capabilities:** cell/back and z9gb source are offscreen surfaces; z9gb staging is 640x576 system memory; px is 16bpp 565 system memory. A wrong cap or pixel-format flag can pass on one driver and fail on Win9x.
- **z9edit incremental erasure:** painting only the changed line must still erase the old cursor, stale trailing characters after backspace, selection backgrounds that leave the line, gutter changes, and tab-expanded cells.
- **z9edit structural repaint:** newline/delete-line/undo/scroll/resize/theme/gutter-width changes must force a full repaint; a one-character edit must not.
- **UnderSanded present bounds:** batching page bands and omitting the log band when no notice exists must not drop a changed widget, present outside 640x480, or disturb progressive cancel/replay.

---

### Task 1: Shared DirectDraw7 core

**Files:**
- Create: `sf/src/std_ddraw_core.zig`
- Create: `examples/z98/z9gb/tests/ddraw_core_test.zig`
- Modify: none

**Interfaces:**
- Consumes: Win32 `LoadLibraryA`, `GetProcAddress`, `FreeLibrary`; DirectDraw COM vtable slot order already used in both PALs.
- Produces:
  - `pub const Guid`, `pub const IID_DD7`, `pub const DdCaps2`, `pub const DdPixelFormat`, `pub const DdSurfaceDesc2`
  - `pub fn zeroDesc() DdSurfaceDesc2`
  - `pub const DdVtbl`, `Dd7Vtbl`, `ClipperVtbl`, `Surface7Vtbl`
  - `pub fn ddVtbl(p: *void) *const DdVtbl`, `dd7Vtbl`, `clipperVtbl`, `surfaceVtbl`
  - `pub fn nullVoid() *void`, `pub fn isNull(p: *void) bool`, `pub fn copyCstr(s: []const u8, out: []u8) void`
  - `pub fn releaseSurface(p: *void) void`, `releaseClipper`, `releaseDd7`, `releaseDd`, `releaseDdrawLib(lib: *void) void`
  - `pub const OpenResult = struct { ok: bool, dd: *void, dd7: *void, dd_lib: *void, create: *void, create_hr: u32, query_hr: u32, coop_hr: u32 }`
  - `pub fn open(hwnd: *void) OpenResult`
  - `pub fn close(dd: *void, dd7: *void, dd_lib: *void) void`
  - `pub const SurfaceSpec = struct { primary: bool, w: u32, h: u32, system_memory: bool, bit_count: u16, r_mask: u32, g_mask: u32, b_mask: u32 }`
  - `pub const SurfaceResult = struct { surface: *void, hr: u32 }`
  - `pub fn makeSurface(dd7: *void, spec: SurfaceSpec) SurfaceResult`
  - `pub const ClipperResult = struct { clipper: *void, create_hr: u32, hwnd_hr: u32, set_hr: u32 }`
  - `pub fn makeClipper(dd7: *void, primary: *void, hwnd: *void) ClipperResult`

- [ ] **Step 1: Add the compile probe**

Create `examples/z98/z9gb/tests/ddraw_core_test.zig`:

```zig
const core = @import("std_ddraw_core.zig");

pub fn main() void {
    const d = core.zeroDesc();
    if (d.dwFlags != 0) {
        @import("std_io.zig").write("DDRAW_CORE_TEST FAIL\n");
        @import("std_os.zig").exit(1);
    }
    if (!core.isNull(core.nullVoid())) {
        @import("std_io.zig").write("DDRAW_CORE_TEST FAIL\n");
        @import("std_os.zig").exit(1);
    }
    const spec = core.SurfaceSpec{
        .primary = false,
        .w = 160,
        .h = 144,
        .system_memory = true,
        .bit_count = 0,
        .r_mask = 0,
        .g_mask = 0,
        .b_mask = 0,
    };
    if (spec.w != 160 or spec.h != 144 or !spec.system_memory) {
        @import("std_io.zig").write("DDRAW_CORE_TEST FAIL\n");
        @import("std_os.zig").exit(1);
    }
    @import("std_io.zig").write("DDRAW_CORE_TEST OK\n");
}
```

- [ ] **Step 2: Run it to verify the missing-module failure**

Run from the repo root:

```bash
ZIG=/tmp/ddraw_app_seed/zig1_5_clean
OUT=/tmp/ddraw_core_task1
rm -rf "$OUT" && mkdir -p "$OUT"
DUMP_TARGET="-osw -I $PWD/sf/src" EXTRA_LIBS="-luser32 -lgdi32" \
  bash scripts/win32_cross/cross_nocrt.sh \
  "$ZIG" examples/z98/z9gb/tests/ddraw_core_test.zig "$OUT/work" "$OUT/ddraw_core_test.exe"
```

Expected: `XRUNRC=DUMPFAIL` or a compile error naming `std_ddraw_core.zig`.

- [ ] **Step 3: Implement `sf/src/std_ddraw_core.zig`**

Move the shared definitions and code verbatim from the two PALs. The module owns no window, no event queue, and no `State` type. `open` performs only: load `ddraw.dll`, `DirectDrawCreate`, `QueryInterface(IID_IDirectDraw7)`, `SetCooperativeLevel(DDSCL_NORMAL)`. It returns all intermediate handles and HRESULTs so the caller can log them. On any failure it releases what it acquired and returns `ok = false`.

`makeSurface` builds `DdSurfaceDesc2` from `SurfaceSpec`: primary uses `DDSD_CAPS` + `DDSCAPS_PRIMARYSURFACE`; offscreen uses `DDSD_CAPS | DDSD_WIDTH | DDSD_HEIGHT`, `DDSCAPS_OFFSCREENPLAIN`, and optionally `DDSCAPS_SYSTEMMEMORY`; when `bit_count != 0`, add `DDSD_PIXELFORMAT` and the supplied RGB masks. Return the raw surface and the `CreateSurface` HRESULT.

`makeClipper` creates the clipper, calls `SetHWnd`, then `SetClipper(primary)`, and returns all three HRESULTs.

- [ ] **Step 4: Rebuild the probe**

Run the same `cross_nocrt.sh` command from Step 2.

Expected: `XRUNRC=0`; the exe exists.

- [ ] **Step 5: Run the probe and import gate**

```bash
WINEPREFIX="$OUT/wineprefix" WINEARCH=win32 WINEDEBUG=-all wine "$OUT/ddraw_core_test.exe"
bash scripts/win32_cross/check_win9x_imports.sh "$OUT/ddraw_core_test.exe" 9x
```

Expected: `DDRAW_CORE_TEST OK`; import gate PASS; no `DDRAW.DLL` import.

- [ ] **Step 6: Commit**

```bash
git add sf/src/std_ddraw_core.zig examples/z98/z9gb/tests/ddraw_core_test.zig
git commit -m "refactor(std): add shared DirectDraw7 core"
```

---

### Task 2: Migrate `std_ddraw_pal` to the shared core

**Files:**
- Modify: `sf/src/std_ddraw_pal.zig`
- Test: `examples/z98/z9gb/tests/run_ddraw_probe.sh`, `run_dinput_probe.sh`, `run_dsound_probe.sh`, `tests/tier_win32.sh`

**Interfaces:**
- Consumes: Task 1 `std_ddraw_core.zig`.
- Produces: unchanged `std_ddraw.zig` public behavior; unchanged `pal.State` fields.

- [ ] **Step 1: Add the import and delegate the COM layer**

At the top of `std_ddraw_pal.zig` add `const core = @import("std_ddraw_core.zig");`. Delete the local `Guid`, `IID_DD7`, `DdCaps2`, `DdPixelFormat`, `DdSurfaceDesc2`, `zeroDesc`, all four vtable structs, the four vtable accessor functions, `releaseSurface`, `releaseClipper`, `releaseDd7`, `releaseDd`, `releaseDdrawLib`, `DirectDrawCreateFn`, and the DDraw part of `loadDdraw`.

Keep `nullVoid`, `isNull`, `copyCstr`, Win32 externs, window code, `State`, event pump, pixel copy, scale, staging, and present.

- [ ] **Step 2: Rewrite open/close and surface creation**

`open` keeps its exact signature and return codes (`0` success, `1` open failure, `2` surface failure). After the window is shown, call `core.open(st.hwnd)`; copy `dd`, `dd7`, `dd_lib`, and `dd_create` into `st`; log the three existing HRESULT lines using `OpenResult.create_hr`, `.query_hr`, `.coop_hr`; on `!ok` call `close` and return `1`.

Create primary and source with:

```zig
const pr = core.makeSurface(st.dd7, core.SurfaceSpec{
    .primary = true, .w = src_w, .h = src_h, .system_memory = false,
    .bit_count = 0, .r_mask = 0, .g_mask = 0, .b_mask = 0,
});
const sr = core.makeSurface(st.dd7, core.SurfaceSpec{
    .primary = false, .w = src_w, .h = src_h, .system_memory = true,
    .bit_count = 0, .r_mask = 0, .g_mask = 0, .b_mask = 0,
});
```

Log `CreateSurface(primary)` / `CreateSurface(src)` with the returned HRESULTs. Create the clipper with `core.makeClipper(st.dd7, st.primary, st.hwnd)` and log `CreateClipper`, `SetHWnd(clipper)`, `SetClipper(primary)` with the three HRESULTs. `close` releases staging/src/primary/clipper with the core release helpers, then `core.close`, then nulls the fields.

`setScale` and `softwareScale` keep their current logic, but create their surfaces with `core.makeSurface`.

- [ ] **Step 3: Run the z9gb DDraw probe**

```bash
ZIG=/tmp/ddraw_app_seed/zig1_5_clean
OUT=/tmp/ddraw_app_t2
rm -rf "$OUT" && mkdir -p "$OUT"
ZIG="$ZIG" OUT="$OUT/ddraw" sh examples/z98/z9gb/tests/run_ddraw_probe.sh "$ZIG"
```

Expected: `DDRAW_PROBE PASS`; readback scale 2 and 4 PASS; no static DDRAW import.

- [ ] **Step 4: Run the z9gb Win32 tier**

```bash
ZIG="$ZIG" OUT="$OUT/tier" Z9GB_ROM_DIR=/tmp/z9gb_roms \
  sh examples/z98/z9gb/tests/tier_win32.sh "$ZIG"
```

Expected: section (a) ddraw probe PASS; dinput/dsound probes and real z9gb windowed run PASS if the ROM set is present. A missing ROM is a documented SKIP in that tier, not a task failure; record the SKIP.

- [ ] **Step 5: Commit**

```bash
git add sf/src/std_ddraw_pal.zig
git commit -m "refactor(ddraw): use shared DirectDraw7 core"
```

---

### Task 3: Migrate `std_gfx_pal` to the shared core

**Files:**
- Modify: `sf/src/std_gfx_pal.zig`
- Modify: `scripts/stdlib/run_gfx_consumers.sh`
- Test: `examples/z98/gfx_demo/tests/tier_gfx.sh`, `examples/z98/z9edit/tests/tier_edit_gui.sh`

**Interfaces:**
- Consumes: Task 1 `std_ddraw_core.zig`.
- Produces: unchanged cell and px public behavior; unchanged `pal.State` field names.

- [ ] **Step 1: Replace the duplicated COM definitions**

Add `const core = @import("std_ddraw_core.zig");` and remove the same duplicated block listed in Task 2 (`Guid`, `IID_DD7`, DDraw structs, vtables/accessors, release functions, `DirectDrawCreateFn`, `loadDdraw`). Keep cell-specific pixel-format structs only if they are not in the core; `DdPixelFormat` and `DdSurfaceDesc2` come from the core.

- [ ] **Step 2: Rewrite open, surface creation, and px creation**

`openDdraw` calls `core.open(st.hwnd)`, copies the four handles into `st`, logs the three existing success HRESULT lines, and returns false on failure.

`makeSurface(st, w, h, primary, label)` keeps its signature and logs the same label; it delegates to `core.makeSurface` with `system_memory = false` for the cell back/primary and `bit_count = 0`.

`pxCreate565(dd7, w, h)` keeps its signature and logs `CreateSurface(px565)`; it delegates to `core.makeSurface` with `system_memory = true`, `bit_count = 16`, `r_mask = 0xF800`, `g_mask = 0x07E0`, `b_mask = 0x001F`.

`releaseDdraw` uses the core release helpers. `pxLock`, `pxUnlock`, `pxRestore`, `pxIsLost`, `pxPrimaryIs565`, `pxPresentRect`, `pxGdiPresent565`, and the 565 DIB path keep their current bodies except for the shared vtable accessors and `zeroDesc` now coming from `core`.

- [ ] **Step 3: Refresh `std_ddraw_core.zig` in the direct-consumer runner**

`std_gfx_pal.zig` now imports the new internal module, but v153's seed `lib/` does not contain it. In `scripts/stdlib/run_gfx_consumers.sh`, extend the pre-cell-test lib refresh loop so it copies both `sf/src/std_gfx*.zig` and `sf/src/std_ddraw_core.zig` into `<exe_dir>/lib/`.

- [ ] **Step 4: Run the cell/px direct-consumer matrix**

```bash
ZIG=/tmp/ddraw_app_seed/zig1_5_clean
OUT=/tmp/ddraw_app_t3
ROOT="$PWD" ZIG="$ZIG" OUT="$OUT" sh scripts/stdlib/run_gfx_consumers.sh
```

Expected: 7/7 consumers PASS; tier_gfx 28/0, tier_edit 38/0, tier_edit_gui 68/0; px_core 19/19, art 34/34, perf 8/8, px 6/6; checksum `0x8e103355`; perf shape unchanged.

- [ ] **Step 5: Run both cell/GDI backend modes**

```bash
Z98_GFX_SOFTWARE=1 ROOT="$PWD" ZIG="$ZIG" OUT="$OUT/gdi" \
  sh examples/z98/gfx_demo/tests/tier_gfx.sh
```

Expected: same PASS counts; `gfx: backend=gdi` marker accepted.

- [ ] **Step 6: Run the 9x import gate on the built demo**

```bash
bash scripts/win32_cross/check_win9x_imports.sh "$OUT/tier_gfx/gfx_demo.exe" 9x
```

Expected: PASS; no `DDRAW.DLL` import.

- [ ] **Step 7: Commit**

```bash
git add sf/src/std_gfx_pal.zig scripts/stdlib/run_gfx_consumers.sh
git commit -m "refactor(gfx): use shared DirectDraw7 core"
```

---

### Task 4: z9edit dirty-line painting

**Files:**
- Modify: `examples/z98/z9edit/ui.zig`
- Modify: `examples/z98/z9edit/main.zig`
- Modify: `examples/z98/z9edit/tests/tier_edit_gui.sh`
- Test: existing `tier_edit.sh`, `tier_edit_gui.sh`

**Interfaces:**
- Consumes: `gfx.gfxTestWork` (`text_runs`) and existing `gfxClear`, `gfxFillRect`, `gfxDrawText`.
- Produces: durable `UiImpl` fields `paint_all: bool`, `paint_lo: usize`, `paint_hi: usize`; existing `uiStep`, `uiPaint`, `uiNeedsPaint`, `uiPaintDone` signatures unchanged.

- [ ] **Step 1: Add the paint-range state and helpers**

Add to `UiImpl`:

```zig
paint_all: bool,
paint_lo: usize,
paint_hi: usize,
```

Initialize `paint_all = true`, `paint_lo = 0`, `paint_hi = 0` in `uiInit`. Add helpers:

```zig
fn markPaintAll(st: *UiImpl) void
fn markPaintLine(st: *UiImpl, line: usize) void
fn markPaintRange(st: *UiImpl, first: usize, last: usize) void
fn markPaintPositions(st: *UiImpl, old_pos: usize, new_pos: usize) void
```

`markPaintRange` unions half-open document-line ranges and ignores a call when `paint_all` is already true. `markPaintPositions` converts both positions with `buffer.bufLineColOf` and marks the smaller/larger line range.

- [ ] **Step 2: Classify events in `uiStep` and commands**

At the start of `uiStep`, save `old_caret`, `old_anchor`, `old_scroll`, `old_line_count`, and `old_gutter`. After the event handler, set `paint_all` when scroll, line count, or gutter changed. Otherwise call `markPaintPositions(st, old_caret, st.caret)` and, when the selection endpoints changed, also union the old/new anchors. For mouse drag, mark the full range between the old and new selection endpoints. For `.resize` and focus events, call `markPaintAll`.

Make `doUndo`, `cycleTheme`, and `uiIdleTick` call `markPaintAll`. Make `doSave` mark only the status row (`st.rows - 1`) when `rows > 0`.

- [ ] **Step 3: Make `uiPaint` incremental**

Keep the current full-paint path when `paint_all` is true, or when `cols`, `rows`, or `gutter` changed, or when `maybeIdleRebuild` just returned true. In that path keep `gfxClear(st.g, COL_BG)` and paint every visible content row, then cursor and status.

In the incremental path:

1. Intersect `[paint_lo, paint_hi)` with `[scroll, scroll + content_rows)`.
2. If the intersection is empty, paint only the status row and return.
3. For each affected visible line in increasing order, call `gfxFillRect(st.g, 0, row, st.cols, 1, COL_BG, COL_BG)` to erase the whole row; then `paintGutter`, advance the lexer, and `paintTokens`.
4. Call `paintCursor` once for the current caret line; if it is in the affected range it repaints the cursor cell.
5. Call `paintStatus` every paint (the status text/caret coordinates change).
6. Clear `paint_all`, `paint_lo`, and `paint_hi` after a successful paint.

Do not call `gfxClear` in the incremental path. Do not skip `paintStatus`; its fill is the only status-row erase.

- [ ] **Step 4: Add the `--paint-test` Wine mode**

Add `runPaintTest(path: []const u8)` in `main.zig`. It opens a real `gfxOpen`, loads the file with the existing editor load path, initializes `uiInit`, and calls `paintFrame` once. Read `gfxTestWork` into `full`, call `gfxTestWorkReset`, feed one printable key (`'x'`) through the existing `feedKey`, then read `gfxTestWork` into `after`.

Print exactly:

```text
PAINT_TEST full_runs=<full.text_runs> dirty_runs=<after.text_runs>
PAINT_TEST OK
```

and exit 1 with `PAINT_TEST FAIL` if `after.text_runs == 0` or `after.text_runs >= full.text_runs`. Dispatch `--paint-test <file>` from `main`.

- [ ] **Step 5: Wire the test into `tier_edit_gui.sh`**

Add a section that runs `--paint-test edit_smoke.z98` under the existing Wine/Xvfb setup, after the theme-paint cases. Require `PAINT_TEST OK` and `dirty_runs` less than `full_runs`. Keep the existing theme cell assertions and save/lexer gates unchanged.

- [ ] **Step 6: Run the tests**

```bash
ZIG=/tmp/ddraw_app_seed/zig1_5_clean
OUT=/tmp/ddraw_app_t4
ZIG="$ZIG" OUT="$OUT/headless" sh examples/z98/z9edit/tests/tier_edit.sh
ZIG="$ZIG" OUT="$OUT/gui" sh examples/z98/z9edit/tests/tier_edit_gui.sh
```

Expected: `tier_edit` 38/0; `tier_edit_gui` 68/0 plus the new `PAINT_TEST OK` case; save bytes `974243c97df614039f01da3b86c67b3c`; lexer md5 `dcc81009e9a36c86e4d90e104c439871`; asserted theme cells unchanged.

- [ ] **Step 7: Commit**

```bash
git add examples/z98/z9edit/ui.zig examples/z98/z9edit/main.zig examples/z98/z9edit/tests/tier_edit_gui.sh
git commit -m "perf(z9edit): paint only dirty lines"
```

---

### Task 5: UnderSanded batched and conditional presents

**Files:**
- Create: `examples/z98/undersanded/present_plan.zig`
- Create: `examples/z98/undersanded/tests/present_plan_test.zig`
- Modify: `examples/z98/undersanded/frame_gfx.zig`
- Modify: `examples/z98/undersanded/tests/tier_m9_px.sh`

**Interfaces:**
- Consumes: `px.PxRect`, `px.gfxPxPresentRects`, `art.dirtyRects`, `art.logBandRect`, `art.pageDiffRows`.
- Produces:
  - `pub const Rect = struct { x: i32, y: i32, w: i32, h: i32 };`
  - `pub const MAX_RECTS: usize = 33;`
  - `pub const Plan = struct { rects: [MAX_RECTS]Rect, n: usize };`
  - `pub const Band = struct { start: i32, count: i32 };`
  - `pub fn artPlan(log_band: Rect, dirty: []const Rect, notice: bool, prev_notice: bool) Plan`
  - `pub fn bandPlan(bands: []const Band, row_h: i32, full_w: i32) Plan`

- [ ] **Step 1: Write the failing pure test**

Create `present_plan_test.zig` with cases:

```zig
// no notice: dirty rects only
// notice: log band first, then dirty rects
// notice removed: log band still first
// two page bands: two rects with y=start*row_h, h=count*row_h
// overflow: never writes past MAX_RECTS
```

Print `ok - <case>` / `FAIL - <case>` and exit nonzero on any failure.

Build/run:

```bash
ZIG=/tmp/ddraw_app_seed/zig1_5_clean
OUT=/tmp/ddraw_app_t5
"$ZIG" -fsafe -W -osl --output-dir "$OUT/present_plan" \
  examples/z98/undersanded/tests/present_plan_test.zig
sh "$OUT/present_plan/build_target.sh" linux "$OUT/present_plan/present_plan_test"
"$OUT/present_plan/present_plan_test"
```

Expected before implementation: build failure naming `present_plan.zig`.

- [ ] **Step 2: Implement `present_plan.zig`**

`artPlan` starts with the log band only when `notice or prev_notice`; it then appends every dirty rect up to `MAX_RECTS`. `bandPlan` converts each band to `Rect{ .x = 0, .y = band.start * row_h, .w = full_w, .h = band.count * row_h }` and stops at `MAX_RECTS`. No clipping is done here; frame_gfx passes already-clipped rects.

- [ ] **Step 3: Use `artPlan` in `drawArtFrame`**

Replace the unconditional `pbuf[0] = log band` with `present_plan.artPlan(log, rects[0..n], notice.len > 0, g_art_prev_notice)`. Convert each plan rect to `px.PxRect` in a local array and call `gfxPxPresentRects` once. If `plan.n == 0`, skip the dirty present (the frame had no changed pixels). Keep the full-present path and `gfxPxClearFullRepaint` after a full present unchanged.

- [ ] **Step 4: Use `bandPlan` in `drawPageIncremental`**

Keep the immediate status-row present. After rendering all dirty bands, build `present_plan.bandPlan(bands[0..bn], art.GLYPH_H, 640)`, convert to `[px.PxRect]`, and call `gfxPxPresentRects` once. Record one `SLICE_DIRTY_PRESENT` sample for the batch. Do not change `drawPageProgressive`; its staged feedback is intentional.

- [ ] **Step 5: Register the test in `tier_m9_px.sh`**

Add a fifth cheap native driver `present_plan_test` and a pass case `present_plan cases PASS`. Keep the existing px_core/art/perf/px gates and checksum assertions unchanged.

- [ ] **Step 6: Run the UnderSanded gates**

```bash
ZIG=/tmp/ddraw_app_seed/zig1_5_clean
OUT=/tmp/ddraw_app_t5
ZIG="$ZIG" OUT="$OUT/m9" sh examples/z98/undersanded/tests/tier_m9_px.sh
ROOT="$PWD" ZIG="$ZIG" OUT="$OUT/stdlib" sh scripts/stdlib/run_gfx_consumers.sh
```

Expected: `TIER_M9` PASS with the new present-plan case; px_core/art/perf/px unchanged; checksum `0x8e103355`; perf shape unchanged.

- [ ] **Step 7: Commit**

```bash
git add examples/z98/undersanded/present_plan.zig \
  examples/z98/undersanded/tests/present_plan_test.zig \
  examples/z98/undersanded/frame_gfx.zig \
  examples/z98/undersanded/tests/tier_m9_px.sh
git commit -m "perf(undersanded): batch and condition present rects"
```

---

### Task 6: Closeout, seed v154, and operator evidence

**Files:**
- Modify: `release/seed/zig1-seed.tgz`, `release/seed/zig1_seed_w9.zip`, `release/seed/CHANGELOG.md`
- Modify: `README.md`, `docs/sf/QUICK_REF.md`, `examples/z98/undersanded/NOTES.md`
- Test: full stdlib gate, all direct consumers, z9gb Win32 tier, z9edit/UnderSanded tiers, import gates

**Interfaces:**
- Consumes: Tasks 1-5.
- Produces: seed v154 with the shared core packaged; updated records; unchanged public APIs and goldens.

- [ ] **Step 1: Full stdlib gate**

Build a fresh compiler from the current seed and run the complete gate:

```bash
ZIG=/tmp/ddraw_app_seed/zig1_5_clean
bash scripts/seed/build_from_seed.sh release/seed/zig1-seed.tgz /tmp/ddraw_app_seed
bash scripts/stdlib/verify_stdlib.sh "$ZIG"
```

Expected: `STDLIB GATE OK` with 377/0 fixtures and 10/0 crosscheck, or the current exact counts recorded as the v154 baseline if they changed for a documented reason. Any fixture diff is a failure.

- [ ] **Step 2: Full direct-consumer and app matrix**

```bash
ROOT="$PWD" ZIG="$ZIG" OUT=/tmp/ddraw_app_close sh scripts/stdlib/run_gfx_consumers.sh
ZIG="$ZIG" OUT=/tmp/ddraw_app_close/z9gb sh examples/z98/z9gb/tests/tier_win32.sh "$ZIG"
ZIG="$ZIG" OUT=/tmp/ddraw_app_close/z9edit sh examples/z98/z9edit/tests/tier_edit_gui.sh
```

Expected: 7/7 direct consumers; z9gb ddraw/dinput/dsound PASS or documented ROM SKIP; z9edit 68/0 plus `PAINT_TEST OK`; all 9x import gates PASS.

- [ ] **Step 3: Count the packaged std set**

```bash
ls sf/src/std*.zig | LC_ALL=C sort
```

Expected after adding `std_ddraw_core.zig`: 70 files in the archive = `std.zig` + 69 `std_*.zig` (current v153 is 69 = `std.zig` + 68). Update the current-seed records to 70/69 and the by-path total from 51 to 52 (42 public/core + 10 companions). Do not leave any current v153 69/68/51 claim in README or QUICK_REF; historical v153 notes stay historical.

- [ ] **Step 4: Rotate the seed**

```bash
bash scripts/seed/archive_seed.sh "$ZIG" 154 release/seed/zig1-seed.tgz \
  --update-changelog --win9x-zip release/seed/zig1_seed_w9.zip
```

Record the archive md5, Win9x zip md5, 70-file lib count, manifest md5, and fixed-point md5. Expected fixed point: unchanged `a2fc81055dc1cb7a67099fe3934d22ee`; if it changed, stop and explain why before updating records.

- [ ] **Step 5: Verify the archive**

Extract the archive and zip in `/tmp`; verify every one of the 70 `lib/std*.zig` files is byte-identical to `sf/src`, the manifest has 70 lines and checks clean, and `std_ddraw_core.zig` is present in both. Also rebuild a compiler from the new seed and confirm `lib/` contains 70 files and a bare-name `std_ddraw_core` consumer compiles.

- [ ] **Step 6: Update records**

Update `release/seed/CHANGELOG.md` with v154, reason `DDraw unification + app paint`, artifact md5s, counts, and fixed point. Update `README.md` and `docs/sf/QUICK_REF.md` current-seed sections to 70/69/52; mark v153 superseded. Append a closeout section to `examples/z98/undersanded/NOTES.md` with gate evidence, z9edit paint-test numbers, UnderSanded present-plan results, and operator hardware checks still required.

- [ ] **Step 7: Operator Win98 checklist**

Record, not claim: 16-bit z9gb DDraw probe, 24/32-bit UnderSanded pages/fight, z9edit typing/cursor/selection/scroll/theme, and z9gb windowed start/close. Wine evidence is not a substitute. If hardware is unavailable, leave the checklist pending and do not mark the plan complete.

- [ ] **Step 8: Commit**

```bash
git add release/seed/zig1-seed.tgz release/seed/zig1_seed_w9.zip \
  release/seed/CHANGELOG.md README.md docs/sf/QUICK_REF.md \
  examples/z98/undersanded/NOTES.md
git commit -m "chore(seed): rotate v154 ddraw/app paint"
```

---

## Self-Review

- **Spec coverage:** DDraw unification is Tasks 1-3; z9edit improvement is Task 4; UnderSanded improvement is Task 5; seed/records/hardware evidence is Task 6. The performance-program line 635 ruling is implemented as a separate plan and does not change `std_ddraw` public API.
- **Placeholder scan:** no TBD, no "handle edge cases", no unnamed type. Every task names exact files, signatures, commands, and expected markers.
- **Type consistency:** `SurfaceSpec`, `SurfaceResult`, `ClipperResult`, and `OpenResult` are defined in Task 1 and consumed unchanged in Tasks 2-3. z9edit `paint_all`/`paint_lo`/`paint_hi` are defined in Task 4 and used only there. `present_plan.Plan` is defined in Task 5 and consumed in Task 5.
- **Review Focus coverage:** Task 1 tests core compile and import surface; Task 2 tests z9gb open/present/close; Task 3 tests cell/px open/present; Task 4 tests dirty lines and preserves structural repaint; Task 5 tests present planning; Task 6 verifies archive bytes and operator behavior.
- **Scope:** No compiler defect fixes from `examples/torrent_example_defects.md`, no full `std_gfx`/`std_ddraw` public convergence, no UnderSanded gameplay changes, and no z9edit feature changes.
