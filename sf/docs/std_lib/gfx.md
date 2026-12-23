> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# Graphics — `std_gfx` + `std_gfx_pal`

| | |
|---|---|
| **Modules** | `std_gfx` (contract + cell grid + metrics), `std_gfx_pal` (Win9x window/pump + DirectDraw7 + clipboard) |
| **Layers** | **GUI** (outside L0–L6) — windowed cell-grid drawing, input events, and clipboard; app-facing contract over a per-OS backend |
| **Import (by path)** | `const std_gfx = @import("std_gfx");` |
| **Platform** | Win9x / Win98 (PE32, no-CRT profile); DirectDraw7 windowed backend with a GDI software fallback (16-color / `< 8bpp` machines, or `Z98_GFX_SOFTWARE=1`); headless memory mode on any target |

## Module overview

`std_gfx` is the minimal windowed GUI layer used by `z9edit` and, later, the
Phase 5 3D work. The contract is deliberately small: a fixed-pitch ASCII cell
grid, one window, keyboard/mouse/wheel events, a 16-color app palette, and a
clipboard. Nothing about DirectDraw, Win32 handles, or COM vtables crosses the
`std_gfx` seam.

All coordinates are **cells** (`x`, `y`), not pixels. The internal cell storage
is bounded by `GFX_MAX_CELLS` (200×100). The per-cell pixel size comes from the
real fixed font (`GetTextMetricsA`, exposed through `gfxCharSize`; 8×16 on
`SYSTEM_FIXED_FONT`). A windowed open sizes the client, GDI back bitmap, and
DirectDraw offscreen from `cols×cw` by `rows×ch`, snapping the client to the
actual metrics once they are known; the tracked client size is updated after
that own resize so the next `gfxPollEvent` does not clip the grid. The window is
resizable; `gfxPollEvent` turns a client-size change into an event carrying the
new `cols`/`rows` (`client_pixels / cw/ch`) and the layer resizes its grid and
offscreen surface. Drawing is immediate against the offscreen surface between
`gfxBeginFrame` and `gfxEndFrame`; the end of a frame blits the offscreen to the
primary surface 1:1 over the client area. On a 16-color (`< 8bpp`) machine, or
when DirectDraw cannot open, the same cell API presents through a client-sized
GDI back bitmap instead.

`Color` is a `u8` palette index `0..15`. Three 16-color themes ship in
`std_gfx_pal` — **white (default)**, **solarized (light)**, and **dark**:
`0` background, `1` panel, `2` foreground, `3` comment, `4` fill background,
`5` green, `6` brown, `7` status background, `8` alternate background,
`9..12` syntax accents, `13` selection/accent, `14` warning/gold, `15` bright.
Token-to-index mapping is the app's choice; tests assert kinds, never pixels.
Unknown indices wrap (`idx & 15`).

### DirectDraw7 discipline

DirectDraw7 acquisition is capability/interface based (no OS/DX/GPU version
branches): prefer dynamic `DirectDrawCreateEx(NULL, &dd7, IID_IDirectDraw7,
NULL)` and validate `IDirectDraw7::QueryInterface(IID_IDirect3D7)`; if the
export is absent/fails or the QI fails, release and fall back to
`DirectDrawCreate` returning v1 `IDirectDraw` → `QueryInterface(IID_IDirectDraw7)`
→ `QueryInterface(IID_IDirect3D7)`. The single selected `IDirectDraw7` object
is used for cooperative level, primary, clipper, back/target and device, and
legacy v1 objects are released after upgrade. `DirectDrawCreateEx` success logs
`DirectDrawCreateEx hr=...` and `QueryInterface(IID_IDirect3D7) hr=...`; legacy
fallback logs `DirectDrawCreate hr=...`, `QueryInterface(IID_IDirectDraw7)
hr=...`, and the legacy `IDirect3D7` QI. Passing a 124-byte `DDSURFACEDESC2` to
the v1 `CreateSurface` fails with `E_INVALIDARG 0x80070057` (confirmed under
Wine). The windowed path is `DDSCL_NORMAL`, primary + a `cols×cw` by `rows×ch`
offscreen (`DDSCAPS_OFFSCREENPLAIN`), GDI text into the offscreen DC, then
`Blt(primary <- offscreen, DDBLT_WAIT)`. There is **no** `Flip`, no back-buffer
caps, and no `CoInitialize`; the GUID is a local 16-byte value so `dxguid` is
not linked.

### GDI software fallback (16-color machines)

Backend selection is **startup-only**. `gfxOpen` uses GDI when any step of the
DirectDraw open sequence fails (`DirectDrawCreateEx` preferred / `DirectDrawCreate`
fallback → `QueryInterface` → `SetCooperativeLevel` → primary/back
`CreateSurface` → clipper), when
`GetDeviceCaps(GetDC(NULL), BITSPIXEL) < 8`, or when `Z98_GFX_SOFTWARE=1` is set
in the environment. `gfxOpenMemory` ignores that variable and never opens a
backend.

The GDI path reuses the same glyph atlas: each cell fills its background and
`BitBlt`s the atlas mask/color into a compatible client-sized back bitmap, then
one `BitBlt` presents that bitmap to the window DC per frame (no per-cell
`TextOutA`). The bitmap/DC pair is sized at open and recreated on `WM_SIZE`;
both are deleted on replacement and at `gfxClose`. `gfxOpen` logs exactly one
line, `gfx: backend=ddraw` or `gfx: backend=gdi`.

The automatic fallback branch and real 16-color palette fidelity are
**operator-hardware** checks; CI exercises the forced-GDI path with
`Z98_GFX_SOFTWARE=1` (same windowed pixel assertions, plus the backend marker).
The shared cell presenter chain is `d3d7 -> glyph/CPU (DD7 software-blit +
GDI fallback) -> gdi -> memory`; `Z98_GFX_PRESENTER` selects a preferred kind
for tests and falls back transparently through `std_present.choosePresenter`.
After Task D3 the pixel presenter chain is `d3d7 -> CPU/GDI/DD7-software ->
gdi -> memory`; `Z98_GFX_PRESENTER=auto|d3d7` prefers D3D7 when available and
explicit `gdi|glyph|memory` keeps the pre-D3D7 pixel path, with transparent
fallback on D3D7 open/texture/present/loss failure.

### Visible startup errors

`gfxShowError(title, msg)` makes a fatal GUI-build failure visible: a live
window uses `MessageBoxA`, and a GUI-subsystem process before the window opens
does too. Console and memory modes write the message to stderr and the caller
keeps its existing exit code. `--smoke` and memory-mode paths never call it.
`MessageBoxA` is not exercised by the tiers (all windowed runs are
timeout-guarded).

### COM vtable discipline

Every COM call goes through a hand-written vtable struct whose fields are
`extern "stdcall"` function-pointer **types**; the call site uses the
convention-qualified cast documented in QUICK_REF §"Calling convention
(Win9x)". Unused slots stay in the struct with the correct index. A wrong slot
order misbehaves silently, so the slot order is taken from `ddraw.h`
(`IDirectDraw7`, `IDirectDrawSurface7`, `IDirectDrawClipper`).

## Quick start (Win9x window)

```zig
const std_gfx = @import("std_gfx");

pub fn main() void {
    const g = std_gfx.gfxOpen("demo", 80, 25) catch return;
    var ev: std_gfx.Event = undefined;
    while (std_gfx.gfxPollEvent(g, &ev)) { /* handle */ }
    if (!std_gfx.gfxBeginFrame(g)) return;
    std_gfx.gfxClear(g, 0);
    std_gfx.gfxDrawText(g, 1, 0, "hello", 2, 0);
    _ = std_gfx.gfxEndFrame(g);
    std_gfx.gfxClose(g);
}
```

Build no-CRT for Win9x (see QUICK_REF for the full recipe):

```sh
ROOT="$PWD" DUMP_TARGET="-osw" \
EXTRA_LIBS="-luser32 -lgdi32" \
  bash scripts/win32_cross/cross_nocrt.sh <zig1> <entry.zig> <work> <out.exe>
```

No extra C file is needed: DDraw is loaded dynamically from `ddraw.dll` and the
window is polled (`GetClientRect`/`IsWindow`) instead of using a stdcall WndProc
shim. The exe imports `GDI32.DLL`, `USER32.DLL`, and `KERNEL32.DLL` (never
`DDRAW.DLL` or `MSVCRT.DLL`), and passes
`check_win9x_imports.sh <exe> 9x`.

## API

### Types

```zig
pub const Color = u8;
pub const Theme = enum(u8) { white, solarized, dark };
pub const GfxError = error{ OpenFailed, OutOfMemory, SurfaceFailed, ClipboardFailed };
pub const Gfx = struct { opaque: *GfxState };            // opaque
pub const EventKind = enum { key_down, key_up, mouse_move, mouse_down,
    mouse_up, wheel, resize, close, focus_lost, focus_gained };
pub const Event = struct {
    kind: EventKind,
    ch: u8,        // typed byte for unmodified keys; 0 for modified Ctrl/Alt chords
    code: u16,     // VK_* code (apps normalize VK_DELETE 0x2E to KEY_DELETE/127)
    x: u32, y: u32, // cell coordinates for mouse events
    px: u32, py: u32, // client pixel coordinates for mouse events
    button: u8,    // 0 = left
    wheel: i32,    // lines (3 per notch)
    cols: u32, rows: u32,
    mods: u8,      // bit0 Shift, bit1 Ctrl, bit2 Alt
};
```

### Gfx lifecycle

**`gfxOpen(title, cols, rows) GfxError!*Gfx`** — create a window + glyph atlas
(ASCII 32..126, 95 glyphs, `SYSTEM_FIXED_FONT`, metrics from `GetTextMetricsA`) plus the
startup-selected backend: DirectDraw primary/offscreen surfaces, or the GDI
software back bitmap when DirectDraw cannot open, the display is `< 8bpp`, or
`Z98_GFX_SOFTWARE=1`. The client, GDI back bitmap, and DirectDraw offscreen are
sized from `cols×cw` by `rows×ch` using the measured cell metrics (8×16 on the
stock fixed font; 100×40 => 800×640), and the client is snapped to those
metrics before the backend opens. Logs one `gfx: backend=ddraw|gdi` line.

**`gfxOpenMemory(cols, rows) GfxError!*Gfx`** — backend-free cell grid. No
window, no DDraw, no clipboard. It exists so headless `--dump-grid` / save-byte
tests are deterministic; drawing updates the same cells the windowed path uses.
The grid stores ASCII bytes only (no color payload), so `fg`/`bg` and
`gfxSetTheme` never change memory-mode output.

**`gfxSetTitle(g, title) bool`** — additive P4-M3 helper: update the real
window title (`z9edit` uses it to keep the dirty `*` current). Returns `false`
for a memory Gfx.

**`gfxSetTheme(g, theme) bool`** — P4-M4: switch the active palette. A windowed
Gfx rebuilds all 16 brushes **and** the glyph atlas (the atlas bakes the
palette colors); the new resources are built before the old ones are released,
so a failed rebuild returns `false` and keeps the old theme. A memory Gfx has no
window or atlas: the call **succeeds, records the theme for `gfxGetTheme`, and
leaves the cell grid unchanged** (cells are ASCII with no color payload).

**`gfxGetTheme(g) Theme`** — the active theme (`white` by default).

**`gfxClose(g) void`** — release surfaces (or the GDI back bitmap/DC), atlas,
brushes, and the window.

**`gfxShowError(title, msg) void`** — additive visible-error helper for fatal
GUI-build startup/IO/OOM paths. A live window (or a GUI-subsystem process before
its window opens) shows `MessageBoxA`; console/memory mode writes `msg` to
stderr and the caller keeps its exit code. Never called from `--smoke` or
memory mode.

### Themes

The three 16-entry RGB tables live in `std_gfx_pal` and are selected by
`Theme`; **white is the default** so a fresh window opens light. A theme change
does not touch the cell grid or the surface geometry — it releases the old
color/mask atlases and brushes and builds the new ones (keeping the old theme
on allocation failure). The PAL mask atlas always uses a stock white brush for
its background, independent of the palette's index 15, because the white
theme's bright is black.

### Frame + primitives

**`gfxBeginFrame(g) bool`** — acquire the offscreen DC for the frame, select the
fixed font, and set transparent background mode. The DDraw path calls the
offscreen surface's `GetDC` on every frame (the DC is released in
`gfxEndFrame`), which is the DirectDraw path's per-frame DC cost; the GDI path
reuses its persistent back-bitmap DC. Call before drawing; `false` means no
surface/DC.

**`gfxEndFrame(g) bool`** — release the DDraw surface DC (GDI keeps its bitmap
DC), then decide whether to present. A clean frame (no dirty cells, no forced
present, not the first frame) **skips** the driver present entirely and returns
`true` (counted as a clean skip). A minimized/0x0 client is a no-op that keeps
the dirty/force/first flags, not a clean skip. Otherwise compute the 1:1 client
blit and `Blt` to the primary (DDraw) or one `BitBlt` to the window DC (GDI).
Logs `present 1:1 client=WxH back=WxH dest=(x,y)` when the present geometry
changes.

**`gfxClear(g, bg)`** — reset every grid cell to space and fill the **whole**
offscreen/back bitmap (`bufw×bufh`, the client-sized surface) with `bg`, not
only the `cols×rows` cell rectangle. Any sub-cell or letterbox remainder left by
a resize is painted too, so stale pixels cannot survive a clear.

**`gfxFillRect(g, x, y, w, h, fg, bg)`** — fill a cell rectangle with `bg`, then
draw a one-pixel `fg` frame when `fg != bg`; `fg == bg` is a background-only
fill. Rectangles are clipped to the grid.

**`gfxScroll(g, x, y, w, h, dy) bool`** — vertical scroll of a cell rectangle;
positive `dy` moves content down. The rectangle is clipped to the grid; zero
width/height or a fully out-of-bounds rectangle returns `false`. Memory mode
shifts the cells; the GDI windowed backend shifts its back bitmap with USER32
`ScrollDC`; the DirectDraw windowed backend returns `false` so `std_ui` falls
back to a full diff instead of scrolling a surface DC. Every successful
windowed path also marks the frame dirty; the memory path only shifts cells
(there is no surface to present). A zero delta is a successful no-op on the
memory/GDI paths.

**`gfxDrawText(g, x, y, s, fg, bg)`** — draw a byte string at a cell. The glyph
range is exactly ASCII 32..126 (95 glyphs); every byte below 32 or above 126 is
sanitised to `?` before it reaches the cells or the atlas. The windowed path
uses the glyph atlas (mask `SRCAND` + color `SRCPAINT`); the memory path only
updates cells.

**`gfxCharSize(g, *w, *h)`** — per-cell pixel metrics.

**`gfxBufferSize(g, *w, *h)`** — pixel size of the `cols x rows` cell area.

**`gfxDumpGrid(g) []u8`** — row-major ASCII snapshot with trailing spaces
trimmed and one `\n` per row. Works in memory mode; used by the golden test.

### Shared CPU cell presenter + glyph cache (Task C4)

Additive APIs let direct apps and adapters present a caller-owned retained
`std_cell.Surface` through the selected CPU cell presenter while keeping the
legacy immediate APIs, dumps, and fixtures compatible:

```zig
pub fn gfxPresenterInfo(g: *Gfx) std_present.PresenterInfo;
pub fn gfxPresenterStats(g: *Gfx, out: *std_present.PresenterStats) void;
pub fn gfxPresenterFallback(g: *Gfx) bool;
pub fn gfxPresentCells(g: *Gfx, surface: *std_cell.Surface) bool;
pub fn gfxScrollCells(g: *Gfx, surface: *std_cell.Surface,
    x: i32, y: i32, w: i32, h: i32, dy: i32) bool;
pub fn gfxInvalidateAll(g: *Gfx) void;
pub fn gfxCellSink(g: *Gfx, out: *std_present.CellSink) void;
```

- **Presenter selection** is startup-only and restored via
  `gfxPresenterInfo`: memory/headless is `memory`; windowed DirectDraw prefers
  `d3d7` when actual GDI `cw/ch` metrics fit the 8×16 atlas slot
  (`1<=cw<=8`, `1<=ch<=16`) and CPU fallback hooks allow it,
  otherwise `glyph` (CPU precomposed glyph cache + DD7 software-blit); windowed
  GDI defaults to `gdi`. Chain is `d3d7 -> glyph/CPU -> GDI -> memory`;
  explicit `Z98_GFX_PRESENTER=d3d7` always attempts D3D7, while explicit
  `gdi`/`glyph`/`memory` selects that preference. `gfxPresenterFallback`
  reports selection/runtime fallback (GDI backend, absent/failed D3D7, or a
  runtime D3D7 failure). Caps are descriptive: cell D3D7 reports
  `hardware_scroll=true` (bounded second offscreen copy target, with
  full-redraw fallback when unavailable) and `hardware_scale=false`;
  memory/glyph/GDI report both false. `glyph_cache` reports whether the active
  glyph presenter has the precomposed cache; the D3D7 cell presenter uses its
  own runtime-selected alpha atlas instead (A8R8G8B8 preferred 128 KiB;
  verified A4R4G4B4/A1R5G5B5 64 KiB fallbacks).
- **`gfxPresentCells`** compares `surface.generation` with the cell `Gfx`
  presenter generation; a mismatch force-invalidates the whole surface. It
  diffs the `std_cell` front/back, paints changed/forced runs through the
  selected presenter, presents, commits `back` to `front`, and mirrors the
  committed characters into the legacy `GfxState.cells` grid (clipped to
  `gfxDumpGrid` bounds) so legacy dumps stay truthful for migrated apps. A
  clean surface increments `PresenterStats.clean_skips` and performs zero
  presents; first/repaired/invalidated presents are counted in
  `presents`/`forced_presents`. The D3D7 presenter branch releases any
  already-open legacy frame DC via `pal.abortFrame` before D3D7 device present
  and on early invalid/empty-surface returns; that release does not present or
  change frame flags/stats.
- **`gfxScrollCells`** asks the backend to shift output once (memory, the GDI
  back bitmap, and the D3D7 cell target via `d3d7CellScroll` when available
  support it; DirectDraw glyph/legacy returns false). On success it calls
  `std_cell.surfaceScroll` once (single owner shift; exposed cells are forced).
  On failure it force-invalidates the whole requested rectangle without
  shifting, so the next present repaints that rect over the unshifted target.
  The D3D7 presenter path releases any already-open legacy frame DC via
  `pal.abortFrame` before the backend scroll/`d3d7CellScroll` and on early
  returns; that release does not present or change frame flags/stats.
  Legacy `gfxScroll` is unchanged: DirectDraw still returns `false`
  (`win_m4d_gfx_scroll_xmod` `ddraw scroll false ok`).
- **`gfxInvalidateAll`** bumps the presenter generation. Theme changes, grid
  resizes, `gfxCellRestore` (focus restore), and surface-generation mismatches
  also invalidate so the next shared present repaints the full surface.
- **`gfxCellSink`** fills a `std_present.CellSink` whose `present_fn` calls
  `gfxPresentCells` and whose `scroll_fn` calls `gfxScrollCells` (used by
  `std_ui.uiDrawShared` adapters).
- **Glyph cache**: cell-`Gfx`-owned, lazily allocated `4 MiB` through
  `std_gpa.Gpa` (`8192` slots × `512`-byte entries, palette-key direct-mapped
  via `std_present.glyphSlot`), storing precomposed exact 32bpp BGRX pixels for
  ASCII 32..126 and palette indices 0..15. Rows are bulk-copied from cache
  entries into the existing 32bpp run DIB. Cache data and key-tag state are
  both lazy GPA-owned allocations under the cell `Gfx` owner. The cache is
  opened lazily on the first windowed shared present, invalidated on
  open/theme/glyph-atlas rebuild and close, and freed on `gfxClose`. It is used
  only when `cw<=8 && ch<=16`; allocation failure, metrics beyond 8×16,
  `Z98_GFX_NO_GLYPH_CACHE=1`, or `Z98_GFX_FORCE_TEXT_FALLBACK=1` fall back to
  the existing atlas/run or per-glyph text path. `PresenterStats` reports
  `glyph_cache_hits`, `glyph_cache_misses`, and `glyph_blits`.
- **`GfxWork` mirror mapping** (`gfxTestWork` / `gfxTestWorkReset`) is fixed:
  `presents=PresenterStats.presents`, `clean_skips=clean_skips`,
  `forced_presents=forced_presents`, `fill_calls=fill_calls`,
  `text_runs=cell_runs`, `text_uploads=glyph_cache_misses`,
  `text_glyph_blits=glyph_blits`, `text_bg_fills=0`. Legacy immediate
  fill/text/compositor counters continue to feed the same stats so existing
  work assertions stay compatible.
- **Environment hooks** (read at open): `Z98_GFX_SOFTWARE=1` forces GDI,
  `Z98_GFX_FORCE_DDRAW=1` forces DirectDraw and refuses GDI fallback,
  `Z98_GFX_FORCE_TEXT_FALLBACK=1` forces per-glyph text fallback,
  `Z98_GFX_NO_GLYPH_CACHE=1` forces glyph-cache fallback, and
  `Z98_GFX_PRESENTER=auto|gdi|glyph|memory|d3d7` selects the preferred cell
  presenter for tests with transparent fallback. Auto D3D7 preference is
  skipped when `Z98_GFX_FORCE_TEXT_FALLBACK=1` or
  `Z98_GFX_NO_GLYPH_CACHE=1` so the CPU fallback test hooks remain
  deterministic; explicit `Z98_GFX_PRESENTER=d3d7` still attempts D3D7.

### Shared pixel presenter, RGB32 and nearest scaling (Tasks C5/D3)

The pixel tier (`std_gfx_px` over pure buffer-agnostic `std_gfx_px_core`)
preserves the 640×480 memory / 1600×1200 windowed view limits and keeps every
existing 565, attach/standalone, restore/full-repaint and dump behavior.
Layer ownership (Option A): `std_gfx_px_core` owns no canvas, heap or platform
state and its memory opens take caller-owned pixel slices; `std_gfx_px` owns a
lazy `std_gpa.Gpa` canvas for its public memory opens (allocated on first
`gfxPxOpenMemory`/`gfxPxOpenRgb32Memory`, reused/grown with capacity tracking,
`OutOfMemory` on failure, freed on `gfxPxClose`). `std_gfx_px` imports the
pixel PAL (`std_gfx_px_pal`) directly for pixel-specific helpers while shared
window/event/core (including generic DDraw surface lost/restore helpers in
`std_gfx_core_pal`) stay in `std_gfx_pal`; the cell `std_gfx`/`std_gfx_pal`
import chain contains no pixel PAL or core. Additive APIs:

```zig
pub const PixelFormat = enum(u8) { rgb565, rgb32 };
pub fn gfxPxPresenterInfo(g: *Gfx) std_present.PresenterInfo;
pub fn gfxPxPresenterStats(g: *Gfx, out: *std_present.PresenterStats) void;
pub fn gfxPxDamage(g: *Gfx, x: i32, y: i32, w: i32, h: i32) void;
pub fn gfxPxWindowHandle(g: *Gfx) *void;
pub fn gfxPxOpenRgb32Memory(w: u32, h: u32) PxError!*Gfx;
pub fn gfxPxOpenRgb32(title: []const u8, w: u32, h: u32) PxError!*Gfx;
pub fn gfxPxRgb32Lock(g: *Gfx) ?[]u32;
pub fn gfxPxRgb32Unlock(g: *Gfx) void;
pub fn gfxPxPresentScaled(g: *Gfx, scale: u8, filter: u8) bool;
```

- **`gfxPxPresenterInfo`/`gfxPxPresenterStats`** consume the shared
  `std_present` contract. Memory/headless reports `memory`; windowed D3D7
  reports `d3d7` with `hardware_scale=true` (hardware_scroll/glyph_cache
  false); windowed GDI/DD7-software fallback reports `gdi` with all caps false.
  `GfxState.fallback` reports overall presenter fallback (auto/forced D3D7
  unavailable or runtime failure, or the legacy GDI band fallback); the
  internal `gdi_fallback` flag still selects the banded GDI path. Stats reset on
  open and track `presents`, `forced_presents` (full-repaint armed),
  `pixel_rects`, and the other shared counters; `present_ticks` stays 0.
- **`gfxPxDamage`** clips to the surface, records up to 32 touching-coalesced
  damage rects, and a 33rd disjoint rect arms `gfxPxNeedsFullRepaint` (full
  repaint) while clearing the list. Pending damage is consumed by the next
  successful present.
- **`gfxPxWindowHandle`** returns the native HWND for attached or standalone
  pixel windows (for DInput/DSound), or null/0 in memory mode.
- **RGB32** memory and windowed surfaces use the 32-bit `0x00RRGGBB` lane
  (little-endian B,G,R,0 memory bytes, matching the existing ddraw pixel path).
  `gfxPxRgb32Lock` returns a tight `u32` slice (or null for a non-RGB32
  surface/closed handle); `gfxPxRgb32Unlock` releases it. `gfxPxDump` returns
  the raw memory bytes (2 per pixel for 565, 4 for RGB32) from the active
  state's caller-owned pixel pointer and stays empty for windowed surfaces.
  Restore recreates the offscreen in the same format.
- **`gfxPxPresentScaled(g, scale, filter)`** supports RGB32 scale 1..4 with
  `filter = 0` (nearest). Other scales or a non-zero filter (bilinear is not
  approved) return `false`. Memory mode records the present in stats; windowed
  D3D7 renders a nearest-filtered textured quad into the primary-matched render
  target (16bpp 565 on a 565 primary or 32bpp BGRX on a 32bpp primary for
  RGB32; scaled destination clipped to the client) and presents by direct
  same-format Blt; without D3D7, windowed mode
  expands through the pure core nearest scaler into a cached same-format DD7
  software staging offscreen then 1:1 `Blt`s to the primary, and falls back
  transparently to the banded CPU/GDI nearest path (clipped to the client) on
  failure. Existing 565 `gfxPxPresent`/`gfxPxPresentRects` paths (D3D7-aware
  when active), `Z98_GFX_FORCE_DDRAW`/`Z98_GFX_FORCE_TEXT_FALLBACK`
  environment behavior and DirectDraw scroll compatibility are unchanged.
- Host coverage: `repro/mi_matrix/stdlib_px_core_damage_xmod` imports only the
  pure `std_gfx_px_core` and supplies caller-owned pixel buffers; Windows
  evidence: `win_m5_px_shared_xmod` via
  `scripts/stdlib/run_present_backend_fixtures.sh` alongside the retained
  `win_m3`/`win_m4a`/`win_m4d` fixtures.

### D3D7 device/atlas core leaf (Task D1)

`sf/src/std_gfx_d3d7_pal.zig` is the isolated D3D7 device/atlas leaf added
after the STOP `PROCEED`. Tasks D2-D4 wire its batched cell presenter, pixel
texture/scaling presenter, GPU scroll copy, and fallback/lost-device paths into
the shared presenters documented below. Final D3D7 behavior/limits and the
pending D5 hardware validation gate are summarized at the end of the D3D7
sections.

- **Types/API** — `D3d7Error = error{ Unavailable, DeviceFailed,
  SurfaceFailed, OutOfMemory }`, `D3d7Config { hwnd, ddraw7, primary,
  client_w, client_h, atlas_w, atlas_h, cell_w, cell_h }`,
  `D3d7 { opaque: *D3d7State }`, `d3d7Open`, `d3d7Close`, `d3d7Lost`,
  `d3d7Restore`. One static D3D7 state lives per process. `d3d7Open` validates
  nonzero client dimensions, atlas dims either 0/0 (defaults to 1024×32) or
  exactly 1024×32, and actual cell metrics within `1<=cell_w<=8`,
  `1<=cell_h<=16`.
- **Device path** — borrowed `cfg.ddraw7`/`cfg.primary` (cell Gfx surfaces) or
  an owned dynamic path using the same capability-based acquisition:
  `LoadLibraryA("ddraw.dll") -> DirectDrawCreateEx(IID_IDirectDraw7) + QI
  IDirect3D7`, else `DirectDrawCreate -> QI IID_IDirectDraw7 -> QI IDirect3D7`
  -> `SetCooperativeLevel(DDSCL_NORMAL)`, then an actual HAL
  `CreateDevice(IID_IDirect3DHALDevice, 16bpp 565 offscreen render target)`
  plus `GetCaps` (MaxTextureWidth/Height, texture caps, render bit depths),
  `SetRenderTarget` and `SetViewport`; missing/failed HAL device falls back.
  Owned primaries get a clipper. Present is a DD7 `Blt`
  offscreen->primary over the client rectangle (a minimized/0x0 client is a
  successful no-op); there is no Flip, no back buffer, and no `CoInitialize`.
  Borrowed handles must be supplied as a pair: `TestCooperativeLevel` must
  report DDSCL_NORMAL-ready and the borrowed primary must have a clipper, else
  open fails instead of silently violating the precondition. Manual COM
  GUIDs/vtable slot constants match `ddraw.h`/`d3d.h`; `ddraw.dll` remains
  dynamically loaded and no new Win9x import is required.
- **Atlas** — one-time GDI 1bpp mask bake (SYSTEM_FIXED_FONT, ASCII 32..126)
  snapshotted with dynamically resolved `GetDIBits`, flipped top-down in the
  retained 4 KiB CPU mask, then runtime-selected into a 1024×32 texture (256
  8×16 slots, 95 ASCII used) through `std_present.d3d7AtlasFixup`. Candidate
  priority is A8R8G8B8 (128 KiB), A4R4G4B4 (64 KiB), A1R5G5B5 (64 KiB); each
  candidate tries caps variants default `TEXTURE|3DDEVICE`, video
  `TEXTURE|3DDEVICE|VIDEOMEMORY`, system `TEXTURE|3DDEVICE|SYSTEMMEMORY`,
  creating a fresh surface and validating the returned `GetSurfaceDesc`
  flags/bitcount/masks/dimensions before upload. Every trial then runs an
  actual alpha-render self-test independent of `Z98_D3D7_ALPHA_BLEND_DIAG`:
  forced normal alpha test (`ALPHATESTENABLE=1`, `ALPHAREF=0`,
  `ALPHAFUNC=GREATER`, `ALPHABLENDENABLE=0`, MODULATE/TEXTURE/DIFFUSE stage,
  point/clamp/no mips), bind trial surface, clear the 565 target black, draw
  glyph `'A'` at 0,0 with actual `cw×ch` and white fg, then read back every
  `cw×ch` target pixel against the baked mask (on=white 565 fg, off=black).
  Any create/desc/upload/bind/draw/readback failure releases the trial and
  tries the next caps/format; the first pass becomes the selected atlas format
  and marks state dirty. `d3d7Lost` checks target/atlas/primary `IsLost`;
  `d3d7Restore` unbinds and releases the old atlas, validates/restores
  target/primary (and lost pixel texture), then reruns candidate
  selection/upload/self-test from the retained mask before restoring
  viewport/state and re-binding the chosen atlas, or returns false so the
  caller falls back. The bake rejects a degenerate all-transparent/all-opaque
  `'A'` glyph mask. If no candidate passes, open fails cleanly and the
  existing `d3d7 -> glyph/CPU -> GDI -> memory` fallback applies with no fake
  D3D7 presenter. Cleanup releases owned device/atlas/target/ddraw resources
  and never releases borrowed `ddraw7`/`primary`.
- **Host/cross guard** — every Win32/D3D7 body is `@isWindows()`-guarded; off
  Windows `d3d7Open` returns `Unavailable` and accessors are inert. The pure
  helper contract is covered by `repro/mi_matrix/stdlib_present_d3d7_xmod`;
  the leaf is covered by the alignment harness cross build and the Win9x
  import gate (`GDI32/KERNEL32/USER32`, no `DDRAW.DLL`/`MSVCRT.DLL`).
- **Alignment harness** — `present_bench --d3d7-align` opens the cell window
  with DirectDraw7, opens this leaf with the Gfx ddraw7/primary, renders one
  `'A'` glyph through a pre-transformed textured quad using the D3D7 state
  block (alpha test, point filter, no mips, no blend), presents via DD7 Blt,
  reads back the actual `cw×ch` 565 render-target cell (for example host 8×16
  or target 8×15), and compares it pixel-exactly against the CPU expected
  pixels derived from the same GDI mask active subrect. The baked mask and
  harness both require the `'A'` active glyph rect (`d3d7AtlasGlyphActiveRect`)
  to contain both opaque and transparent pixels, so an empty/all-opaque
  degenerate mask fails explicitly instead of passing vacuously. It prints
  `present_bench d3d7-align: ok glyph=A <cw>x<ch> pixel-exact` on pass, or
  `unavailable`/`FAIL` with nonzero exit. The harness forces
  `Z98_GFX_PRESENTER=glyph` before opening its window so auto D3D7 selection
  cannot claim the single static leaf handle. Running it on host Wine/xvfb or
  target Win98/P4/DD7 is operator evidence; per operator ruling 2026-12-22
  (Option B), D3D7 hardware validation is deferred to the single mandatory D5
  matrix and recorded in `docs/development/ddraw-d3d7-validation.md`. D2
  commits on host/headless/forced-fallback checks; no hardware pass is claimed
  by the repository until D5 evidence is supplied. Diagnostic hooks
  `d3d7AtlasMask`/`d3d7AlignGlyph`/`d3d7ReadTarget` exist for these harnesses.

### D3D7 cell quad presenter (Task D2)

- **Cell API** — `d3d7CellBegin(d) bool`, `d3d7CellRuns(d, runs:[]const
  std_cell.Run, cols:u16, rows:u16) bool`, `d3d7CellEnd(d) bool`, plus
  `d3d7SetTheme(d, theme)` (theme palette indices 0..2; theme changes mark the
  target for clear), `d3d7CellPaletteRgb`/`d3d7ReadTarget` diagnostics.
  `d3d7CellBegin` sets the render target/viewport/state, begins the scene, and
  clears the target once after open/restore/theme; `d3d7CellRuns` validates runs
  against `cols x rows` and the target, then draws two bounded passes:
  background spans merged across same-row/same-bg runs, then non-space glyphs;
  `d3d7CellEnd` ends the scene and presents via DD7 `Blt`.
- **Quads/state** — 28-byte pre-transformed `XYZRHW|DIFFUSE|TEX1` vertices,
  D3D7 half-pixel offset, no mips, point filter, no blend. Background quads
  use the zero-UV `d3d7FillQuad` with texture stage `COLOROP/ALPHAOP =
  SELECTARG2(DIFFUSE)` and alpha test off, so atlas texel (0,0) is never
  sampled. Glyph quads use `d3d7GlyphQuadMetrics` with the actual `cw×ch`
  active atlas UV subrect and quad size, `MODULATE(texture, diffuse)` and
  alpha test on (`ALPHAREF=0`, `GREATER`), with palette fg/bg diffuse from the
  active theme. Vertices are flushed at `std_present.D3D7_BATCH_MAX_QUADS`
  (1024 quads / 6144 vertices / 172032 bytes, within the 256 KiB vertex
  budget). D3D7 cell geometry uses the actual GDI `cw/ch` metrics passed in
  `D3d7Config.cell_w/cell_h`: supported range `1<=cw<=8`, `1<=ch<=16` fitting
  the 8×16 atlas slot (target 8×15, host 8×16; 8×16 behavior preserved).
  Metrics outside that range stay on glyph/CPU fallback.
- **Selection/fallback** — startup selection is `d3d7 -> glyph -> gdi ->
  memory` (explicit env honours gdi/glyph/memory/d3d7). Any begin/runs/end
  failure (device/texture/present/loss) closes the leaf, switches to the
  fallback presenter (`glyph` on DirectDraw, `gdi` on GDI, `memory` headless),
  marks `gfxPresenterFallback`, force-invalidates the full retained surface,
  and retries the frame through the CPU presenter. Theme, grid resize,
  `gfxCellRestore`, and fallback bump the presenter generation for full
  repaint; resize recreates the D3D7 target at the new client size. Pixel
  D3D7 presentation/scaling/restore fallback is documented in the D3 section
  below; GPU cell scroll and cross-presenter lost-device/fallback integration
  are documented in the D4 section below.
- **D5 validation requirements** — single-glyph `--d3d7-align` and batched
  `--d3d7-cell-check` (8x4 mixed-color cell pattern rendered through
  `d3d7Cell*`, 565 target readback compared pixel-exactly against the CPU
  GDI-mask palette expectation) are recorded in
  `docs/development/ddraw-d3d7-validation.md` for mandatory operator
  Win98/Pentium 4/DirectDraw7 validation at D5. Per operator ruling 2026-12-22
  (Option B), D2 commits on host/headless/forced-fallback checks; missing/
  failing D5 evidence remains STOP-present and no hardware pass is claimed
  until that evidence is supplied.

### D3D7 GPU scroll and fallback integration (Task D4)

- **Scroll API** — `d3d7CellScroll(d:D3d7, x:i32, y:i32, w:i32, h:i32,
  dy:i32) bool` shifts a committed cell frame's 565 render-target rect by
  `dy * cell_h` pixels using the configured `cw/ch` metrics, using
  `std_present.d3d7CellScrollPlan` with the actual cell metrics for clipped
  cell/pixel geometry. It requires a valid committed 565 cell frame
  (`cell_frame_valid`, not cleared/restored/formatted away) and rejects
  invalid/out-of-client rects, `target_rgb32`, cleared/lost state, or an
  in-progress cell scene. A client-sized VRAM 565 offscreen-plain staging
  surface (`scroll_stage`, created via the VRAM 565 offscreen `makeTarget`
  helper) is allocated lazily only when the POT-rounded client footprint
  (`pot_w * pot_h * 2`) fits `std_present.D3D7_SCROLL_COPY_MAX_BYTES` (2 MiB);
  allocations are bounded and released on resize/format-switch/restore/close.
- **GPU path / no bound-target sampling** — after the retained target is
  unbound, two pure hardware DD7 `Blt`s copy `plan.src_x/src_y/src_w/src_h`
  from the target to the same rect on `scroll_stage`, then copy the staging
  source rect to the target destination rect (`plan.dst_x/dst_y/dst_w/dst_h`);
  both Blt results and the target rebind are checked. There are no scroll
  `Lock`/CPU row copies, texture binds, or 3D quads, and the bound target is
  never sampled. `dy == 0` or `|dy| >= h` is a
  successful no-shift (the caller's exposed-band invalidation covers the whole
  rect). Overlays/gutter/selection must be repainted by absolute cell runs;
  shifted pixels outside changed cells remain exact, and next-present forced
  runs overwrite any exposed/overlay cells so the result equals full repaint.
- **Fallback/lost integration** — `pal.scrollBackend` routes cell D3D7 scrolls
  to `d3d7CellScroll`; any Blt/target loss failure returns false and
  `gfxScrollCells` force-invalidates the rect without shifting. Lost targets
  mark the leaf lost; the next cell present fails `d3d7CellBegin`, runs the
  `d3d7Fallback` chain (`d3d7 -> glyph/CPU -> GDI -> memory`), force-invalidates
  the whole surface, and retries through the CPU presenter. `d3d7Restore`/
  `gfxCellRestore` clear `cell_frame_valid` and force full repaint; cell
  begin/end invalidate/restore `cell_frame_valid`; pixel presents invalidate it
  so attached cell+pixel reuse cannot scroll stale target content.
  `PresenterStats.scroll_calls`/`scroll_ok` report honest backend calls.
- **Host/consumer gates** — `gfx_demo --shared-test` compares optimized scroll
  (including overlays/gutter/selection) against a fresh full repaint and
  prints an identical `shared scroll hash=` across glyph/GDI/D3D7-fallback
  presenters (`tier_gfx.sh` checks the hashes match), plus restore full
  repaint. Legacy `gfxScroll` remains false on DirectDraw.
- **D5 validation requirements** — `present_bench --d3d7-scroll-check` validates
  on target: pixel-exact shifted cells up and clipped subrect, overlays/gutter/
  selection equal full repaint, invalid-scroll no-stale repaint, wrapper
  `gfxScrollCells`/scroll counters/restore full repaint, and forced-loss
  fallback full repaint. Output:
  `present_bench d3d7-scroll-check: ok scroll=cell-overlays-gutter-selection pixel-exact fallback=full-repaint`
  (exit 0), or honest `unavailable`/`FAIL` (exit 1). Host Wine cannot create a
  D3D7 device and only reports `failed (device)`; D5 operator Win98/P4/DD7
  evidence remains mandatory and pending.

### D3D7 pixel presenter and hardware scaling (Task D3)

- **Pixel API** — `d3d7PixelCreate(d:D3d7, format:u8, w:u32, h:u32) bool`,
  `d3d7PixelUpdate(d:D3d7, pixels:[]const u8, pitch:u32) bool`,
  `d3d7PixelPresent(d:D3d7, x:i32, y:i32, w:i32, h:i32, sx:i32, sy:i32,
  sw:i32, sh:i32, filter:u8) bool`, `d3d7PixelDestroy(d:D3d7) void`.
  `format` uses the shared `PixelFormat` values (`rgb565=0`, `rgb32=1`);
  textures are created as 16bpp 565 or 32bpp BGRX (`0x00RRGGBB` lane, little
  endian B,G,R,0), trying managed creation in order:
  `DDSCAPS_TEXTURE`, `DDSCAPS_TEXTURE|DDSCAPS_3DDEVICE`,
  `DDSCAPS_TEXTURE|DDSCAPS_SYSTEMMEMORY`,
  `DDSCAPS_TEXTURE|DDSCAPS_3DDEVICE|DDSCAPS_SYSTEMMEMORY` (each with
  `DDSCAPS2_TEXTUREMANAGE`), then non-managed
  `DDSCAPS_TEXTURE|DDSCAPS_3DDEVICE` fallback (atlas allocation is unchanged).
  Device `GetCaps` supplies MaxTextureWidth/
  Height and texture caps: when `D3DPTEXTURECAPS_POW2` is set without
  `NONPOW2CONDITIONAL`, pixel textures allocate next-power-of-two dimensions
  within the max limits (for example 160×144→256×256, 1600×1200→2048×2048),
  while update copies logical `w` rows and present UVs divide by the actual
  allocated texture dimensions; unsupported max/budget/allocation fails
  cleanly for transparent fallback. `d3d7PixelUpdate` locks the texture,
  copies `w*bpp` bytes per row honoring source and surface pitch using aligned
  u32/u16 word copies with byte fallback, and rejects short buffers/pitches.
  `d3d7PixelPresent` validates source bounds and `filter=0`
  (nearest only; bilinear/unapproved values return false), draws one
  pre-transformed `XYZRHW|DIFFUSE|TEX1` quad with texture
  `SELECTARG1(TEXTURE)`, point filtering, no mips and alpha test/blend off,
  and blits the clipped destination rect directly to the primary. Cell/RGB565
  always keep the 16bpp 565 offscreen target and direct target-to-primary
  Blt. RGB32 keeps its 32bpp BGRX source texture and selects a presented
  render target matching the primary format, detected from the primary
  `GetSurfaceDesc` (16bpp 565 masks `F800/07E0/001F` vs 32bpp BGRX masks
  `00FF0000/0000FF00/000000FF`; unsupported primary formats return false for
  transparent fallback): 16bpp 565 on a 565 primary or 32bpp BGRX on a 32bpp
  BGRX primary, recreating the target when pixel format, primary format, or
  client size changes (cell begin/align force the 565 target; pixel present
  chooses by texture format and primary format). `presentTargetRect` always
  performs one direct same-format DD7 `Blt` primary←target for the clipped
  rect with no intermediate staging surface and no VRAM readback;
  Blt failure returns false for fallback. `d3d7ReadTarget` provides 565
  readback and `d3d7ReadTarget32` provides exact RGB32/BGRX readback, both
  conditional on the actual current target format. The additive diagnostic
  leaf `d3d7PixelReadUnpresented32` renders the current pixel texture/quad
  into a temporary unpresented 32bpp BGRX offscreen target
  (`makeTarget(..., true)`) and reads exact 32-bit BGRX pixels without
  presenting or changing the production target; it restores/rebinds the
  production render target/viewport/state and releases the temporary target
  on every path, with no effect on normal app present. Destination may extend
  past the client for nearest-scaled clipping; damage rects pass matching
  destination/source rects and preserve target pixels outside the rect.
  `d3d7PixelDestroy`/recreate and cleanup unbind texture stage 0 before
  releasing the pixel texture.
- **Integration/fallback** — `std_gfx_px` owns one pixel D3D7 handle/texture and
  prefers D3D7 for auto/`Z98_GFX_PRESENTER=d3d7` when the window DirectDraw7/
  primary is available; explicit `gdi|glyph|memory` and auto with
  `Z98_GFX_SOFTWARE=1` or `Z98_GFX_FORCE_TEXT_FALLBACK=1` keep the pre-D3D7
  path. Standalone `gfxPxOpen`/`gfxPxOpenRgb32` use the additive internal
  `pal.openOptions(..., .{ .cell_d3d7 = false })` option so no cell D3D7
  instance opens before `pxFixClient`; the pixel owner then opens D3D7 once at
  the fixed px client size. When the cell D3D7 presenter already owns the
  single static D3D7 state for the same window client (undersanded attached
  pixel), the pixel presenter reuses that handle without closing it; a
  mismatched cell state falls back cleanly and never opens a second global
  instance (default `pal.open` still auto-selects cell D3D7 unchanged). The
  attached path matches/queries the cell window client dims and records them,
  so a later cell resize invalidates the shared pixel state. If the cell owner
  closes/recreates the shared state and releases the pixel texture, the next
  present recreates the pixel texture when the shared state still matches the
  window/client, or falls back cleanly with full repaint on resize/state loss,
  and restore revalidates shared state before full repaint.
  `gfxPxPresent`/
  `gfxPxPresentRects` upload the current px surface to the D3D7 texture and
  present 1:1/damage rects; `gfxPxPresentScaled` presents the nearest-scaled
  quad for RGB32 scales 1..4. Any open/device/texture/update/present/loss/
  restore failure drops the pixel D3D7 state (borrowed handle only destroys its
  texture), marks `fallback=1`, arms full repaint, and transparently presents
  the full frame through the existing DD7-software/GDI path; restore
  re-creates/restores D3D7 surfaces and the next present re-uploads the
  texture, with `gfxPxNeedsFullRepaint` armed.
  Caps/kind are reported by `gfxPxPresenterInfo`; existing 565/RGB32 memory/GDI/
  DD7-software paths, attach/standalone, damage/restore, and API behavior are
  preserved. No app-specific presenter branch is required.
- **D5 validation requirements** — `present_bench --d3d7-pixel-check` verifies
  both 565/RGB32 texture update, primary-matched target switching, presented
  32bpp-texture->565-target/primary exactness on a 16bpp 565 primary (including
  primary diagnostic `fmt=rgb32 mismatch=0` with direct Blt), exact 32bpp
  target readback on a 32bpp primary, unpresented 32bpp BGRX exactness via
  `d3d7PixelReadUnpresented32` for non-565-representable RGB32 values (1:1,
  damage and nearest scales 1..4), and rejection of unapproved filters;
  `present_bench --d3d7-px-wrapper-check` verifies wrapper
  `gfxPxOpenRgb32`/present/rects/scaled output against the primary-matched
  target (565 conversion on a 565 primary or exact 32bpp on a 32bpp primary),
  non-565 exactness through the unpresented 32bpp helper, presenter/caps/stats,
  restore full repaint, forced present/update failure fallback, and shared
  attached cell+pixel reuse/resize invalidation.
  `docs/development/ddraw-d3d7-validation.md` records both (plus z9gb/z98view/
  undersanded target scaling/metrics) for the mandatory D5 Win98/Pentium 4/
  DirectDraw7 matrix. No hardware pass is claimed by D3; host Wine cannot
  create a D3D7 device in this container.

### Final D3D7 presenters, filters, fallback, and limits (Task D5)

- **Final presenter chains** — cell: `d3d7 -> glyph/CPU -> gdi -> memory`;
  pixel: `d3d7 -> CPU/GDI/DD7-software -> gdi -> memory`. Startup selection is
  `std_present.choosePresenter`; windowed DirectDraw auto-prefers D3D7 when
  actual GDI cell metrics fit the 8×16 atlas slot (`1<=cw<=8`, `1<=ch<=16`;
  target 8×15, host 8×16) and the CPU fallback test hooks are unset, else
  `glyph`; windowed GDI defaults `gdi`; headless is `memory`.
  DirectDraw7 acquisition is capability-based with no OS/DX/GPU version checks:
  prefer dynamic `DirectDrawCreateEx(NULL, &dd7, IID_IDirectDraw7, NULL)` and
  validate `QI IDirect3D7`; if the export is absent/fails or the QI fails,
  release and fall back to `DirectDrawCreate`→`QI IID_IDirectDraw7`→
  `QI IDirect3D7`. The single selected `IDirectDraw7` object is used for
  cooperative level, primary, clipper, back/target and device; successful Ex
  path logs `DirectDrawCreateEx hr=...` and `QueryInterface(IID_IDirect3D7)
  hr=...`, while fallback logs `DirectDrawCreate hr=...` and
  `QueryInterface(IID_IDirectDraw7) hr=...` plus the legacy D3D7 QI.
  `Z98_GFX_PRESENTER=auto|gdi|glyph|memory|d3d7` selects a preference for tests
  with transparent fallback; `Z98_GFX_SOFTWARE=1`, `Z98_GFX_FORCE_DDRAW=1`,
  `Z98_GFX_FORCE_TEXT_FALLBACK=1`, and `Z98_GFX_NO_GLYPH_CACHE=1` preserve
  their documented behavior. Presenter kind/caps/stats/fallback are reported
  through `gfxPresenter*`/`gfxPxPresenter*`; apps must not require hardware
  features and there are no app-specific D3D7 branches.
- **Approved pixel filter** — nearest-neighbor (`filter=0`) only, scales 1..4.
  Bilinear/any non-zero filter and invalid formats return false/reject and
  must never silently run an unapproved filter. Unscaled and nearest-scaled
  output must match CPU/GDI nearest output pixel-exactly; cell/RGB565 output
  must match CPU pixel-exactly.
- **Targets and atlas limits** — one static D3D7 state per process
  (borrowed `ddraw7`/`primary` never released; `ddraw.dll` loaded dynamically,
  no new Win9x import). The leaf uses the actual HAL `CreateDevice` result
  (not EnumDevices alone; absence fails open and falls back) and queries
  `IDirect3DDevice7::GetCaps` for MaxTextureWidth/Height, texture caps and
  render bit depths. Cell/RGB565 keep the 16bpp 565 offscreen render target
  (requires 16bpp render depth). RGB32 pixel presentation matches the
  presented target to the primary format detected by `GetSurfaceDesc` (16bpp
  565 on a 565 primary, 32bpp BGRX offscreen on a 32bpp primary, requiring
  32bpp render depth or create/SetRenderTarget success; unsupported primary
  formats return false for transparent fallback) and presents via direct
  same-format DD7 Blt with no staging/readback; 32bpp target failure
  transparently falls back without disturbing 565/cell. The unpresented 32bpp
  BGRX offscreen exactness helper requires temporary 32bpp target creation and
  readback for its diagnostic exactness check only. Pixel textures allocate POT
  dimensions when caps require POW2 and map UVs through the actual texture
  dimensions; max-texture/allocation failure returns false for fallback.
  Glyph atlas is runtime-selected 1024×32 with A8R8G8B8 preferred (128 KiB)
  and verified A4R4G4B4/A1R5G5B5 fallbacks (64 KiB each) on CPU/GPU (256 8×16
  slots, 95 ASCII used), selected per open by returned-desc validation and the
  actual alpha-render self-test, plus the retained 4 KiB GDI mask used for
  restore/alignment.
  D3D7 cell rendering uses actual GDI `cw/ch` metrics within `1..8 x 1..16`
  (active atlas subrect, cell quads, viewport/client, scroll plan); out-of-range
  metrics use glyph/CPU fallback. Vertex batches are bounded to 1024 quads /
  6144 vertices / 172032 bytes (within the 256 KiB budget).
- **Scroll limits** — GPU scroll uses a client-sized VRAM 565 offscreen-plain
  `scroll_stage` (created via the VRAM 565 offscreen `makeTarget` helper),
  allocated lazily only when the POT-rounded `pot_w * pot_h * 2` footprint
  fits the 2 MiB `D3D7_SCROLL_COPY_MAX_BYTES` budget; it performs two pure
  hardware VRAM-to-VRAM DD7 `Blt`s (target source rect to stage, then stage
  source rect to target destination rect, with the target unbound and rebound
  around them). Invalid geometry, format mismatch (`target_rgb32`), missing
  committed cell frame, budget/creation failure, or loss return false for
  transparent full-rect repaint without shifting; scratch surfaces are bounded
  and released on resize/format/restore/close.
- **Fallback/restore** — any open/device/surface/texture/present/update/scroll/
  restore failure falls back transitively through the chain with `fallback`
  reported honestly; theme, resize, `gfxCellRestore`/`gfxPxRestore`, loss, and
  fallback force full invalidation/repaint. Existing CPU glyph cache, GDI
  backend, DD7 software pixel path, memory mode, attach/standalone, and legacy
  `gfxScroll` (still false on DirectDraw) behavior are preserved.
- **Diagnostics** — when `Z98_GFX_D3D7_DIAG=1` (set by `present_bench` and the
  D5 validation scripts, leaving normal/golden output unchanged when unset),
  `d3d7Open` logs open-stage HRESULT lines (owned/borrowed coop/clipper,
  `ddraw_create_ex`, `ddraw_d3d7_probe`, fallback, `ddraw_create`,
  `ddraw7_query`, `QueryInterface IDirect3D7`, `CreateDevice HAL`,
  `SetRenderTarget`, `device_caps`, `SetViewport`, `CreateSurface`, and
  failure stages for config/cell_metrics/primary/target/atlas_caps/
  render_depth16/atlas bake and atlas selection failure) to the normal gfx
  output. Atlas selection logs deterministic diag-only lines
  `d3d7AtlasSelect fmt=<a8r8g8b8|a4r4g4b4|a1r5g5b5>
  caps=<default|video|system> result=ok` or `result=fail reason=<create|desc|
  upload|bind|selftest>`; with diag unset normal output is unchanged.
  `present_bench --d3d7-align`, `--d3d7-cell-check`, and
  `--d3d7-scroll-check` print `metrics cw=<n> ch=<n> buffer=<bw>x<bh>
  cell_range=1..8x1..16 atlas_metrics_ok=<0|1>` before gating; harness
  dimensions/output follow actual metrics (for example
  `present_bench d3d7-align: ok glyph=A 8x15 pixel-exact` on target).
- **Driver caveat / D5 hardware gate** — D3D7 pixel textures allocate POT
  dimensions when caps require POW2 and map UVs through actual texture
  dimensions; if the target driver refuses max texture/POT allocation or
  32bpp offscreen targets, transparent fallback engages and `presenter=d3d7
  fallback=0` fails D5. Target hardware validation is mandatory and pending:
  see `docs/development/ddraw-d3d7-validation.md` for the single final D5
  Win98/Pentium 4/DirectDraw7 matrix and `lin_bin/ddraw_stop/final_v185/`
  handoff. A pre-remediation target run failed and recorded target font
  metrics `cw=8,ch=15` plus D3D7 device creation failure (probe showed legacy
  DirectDrawCreate lacks IDirect3D7 while DirectDrawCreateEx succeeds on that
  target); Task D6 implements actual-metrics cells, Ex/fallback acquisition,
  capability/POT gates and metric-driven harnesses. No target PASS is claimed
  until operator evidence is recorded; missing/failing evidence remains
  STOP-present.

### Consumer migration and legacy `std_ddraw` status (Task M6)

`z9gb` and the resident QR popup now present directly through the shared pixel
facade; `std_ddraw`/`std_ddraw_pal` are compatibility/probe-only surfaces.

- **`z9gb` Win32 backend** (`examples/z98/z9gb/platform/win32.zig`): opens
  `gfxPxOpenRgb32` at 160×144, resizes the client for `--scale 1..4`, copies
  each emulator frame into the `gfxPxRgb32Lock` slice, records
  `gfxPxDamage`, and calls `gfxPxPresentScaled(g, scale, 0)`. DirectInput and
  DirectSound initialize from `gfxPxWindowHandle(g)`; polls use
  `gfxPxPollEvent`. Presenter/fallback metrics come from
  `gfxPxPresenterInfo`/the shared pixel state. The framebuffer bytes and
  readback semantics are unchanged.
- **Resident QR popup** (`sf/src/std_resident_pal.zig`): `qrShow` opens a
  shared pixel window and `qrDraw` fills white/black modules plus the 8×16
  caption glyphs through the shared pixel facade (`gfxPxLock`/`gfxPxFill`/
  `gfxPxGlyphRun`/`gfxPxUnlock`/`gfxPxPresent`). `qrPoll`/`qrClose` keep the
  existing non-blocking single-loop semantics; `std_resident.renderQrDib` stays
  pure and unchanged. The popup's shared presenter kind/stats are queryable for
  fixtures.
- **`std_ddraw` compatibility:** `std_ddraw`/`std_ddraw_pal` exports and
  behavior are preserved for legacy probes (`examples/z98/z9gb/tests/run_ddraw_probe.sh`
  exercises it under `tier_win32.sh`), but no migrated production app imports
  or draws through it. `z9gb` DInput/DSound probes use `gfxPxWindowHandle` so
  the shared HWND wiring is covered directly.
- **Backend fixtures:** `win_m2_gdi_gfx_xmod`, `win_m2_shell_gfx_xmod`,
  `win_m3_px_variable_xmod`, `win_m4a_qr_window_xmod`, and
  `win_m4d_gfx_scroll_xmod` assert shared presenter kind/stats plus numeric
  expectations in `scripts/stdlib/run_present_backend_fixtures.sh` (alongside
  `win_m5_px_shared_xmod`). Existing goldens are updated only for the additive
  QR shared-presenter stats line and the additive shared presenter line; the
  existing `px565`/backend lines and the legacy `win_m4d` `ddraw scroll false
  ok` expectation are preserved.

### Events

**`gfxPollEvent(g, ev) bool`** — pump + dequeue one event. `WM_KEYDOWN` with a
character defers until `WM_CHAR` so `ch` is the typed byte; non-character keys
(arrows, PgUp/PgDn, Home/End) deliver the VK in `code` with `ch = 0`. Modified
Ctrl/Alt chords also deliver `ch = 0` and the VK in `code`, with `mods` bit1
Ctrl and bit2 Alt set (no typed text leaks into an edit). Delete arrives as
`VK_DELETE` (`0x2E`) and the shared app mapping normalizes it to
`KEY_DELETE`/`127` so caret/edit delete works. `WM_SIZE` becomes a `resize`
event with `cols`/`rows`; `WM_CLOSE`/`WM_QUIT` become `close`.
`WM_MOUSEWHEEL` is mapped to lines (3 per notch) by `gfxWheelLines`.
Focus is polled rather than queued: `WM_SETFOCUS`/`WM_KILLFOCUS` are sent (not
posted), so the pump compares the foreground window each poll and emits
`focus_gained`/`focus_lost`; the tracked state is seeded from the foreground
window at open so the first poll cannot emit a spurious transition. A
`focus_gained`, and any paint/uncover with a non-empty update rect, forces the
next present; `focus_lost` does not.

**`gfxWheelLines(raw_delta) i32`** — the exact raw-delta → lines mapping used by
the pump (`+120 → +3`, `-240 → -6`).

**`gfxTestResize(g, cols, rows) bool`** — test affordance: resize the real
window so the production `WM_SIZE` path runs, or the memory grid directly.

### Clipboard

**`gfxClipboardSet(g, s) bool`** — Win32 `CF_TEXT` (`GlobalAlloc`/`SetClipboardData`).
Returns `false` in memory mode or if the clipboard cannot be opened.

**`gfxClipboardGet(g, arena) ?[]u8`** — Win32 `CF_TEXT` copy into the arena, or
`null` when empty/unavailable. Apps keep an internal fallback buffer so headless
tests stay deterministic.

## Headless `grid.txt` recipe

The gfx tier builds the exe, then runs the real binary under Wine with
`--smoke N --dump-grid`: `gfxOpenMemory` paints the same cells and
`gfxDumpGrid` writes `grid.txt`, compared byte-for-byte with a committed golden.
This is the deterministic gate; the Xvfb window run is evidence, not a pixel
gate.

## Xvfb + Wine window smoke (evidence)

```sh
Xvfb :77 -screen 0 1024x768x24 -nolisten tcp &
export DISPLAY=:77 WINEPREFIX=/tmp/z9/wineprefix WINEARCH=win32
wineboot -i
wine ./z9edit.exe --smoke in.z98 out.tmp &   # app prints flushed READY
import -window root shot.png                 # after READY + ~0.5 s
wineserver -k; kill %1
```

Pixel output is Wine/font-specific and is **not** a pass/fail gate; real
hardware fidelity is the operator's Win98 session. The app exits 0 and the
save-byte golden is the actual gate.

## Phase 5 reuse note

Phase 5 consumes this layer's window/message-pump/COM-vtable pattern directly
rather than forking it. The v1 drawing contract is intentionally
editor-minimal (clear, fill-rect, text-at-cell, present-blit, metrics); Phase 5
does its own D3D rendering and extends `std_gfx` as needed. Exclusive/fullscreen
DirectDraw is out of scope here.

## Limits

- ASCII 32..126 only (95 glyphs); other bytes render as `?`.
- One window, one fixed-pitch font, 16 palette indices, three fixed themes.
- No general offscreen-bitmap API, no line/curve primitive, no scrollbar widget.
- The clipboard is `CF_TEXT` (ANSI) only.
- Win9x is the only backend; Wine is the Linux story.
