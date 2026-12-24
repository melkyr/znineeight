> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# Present — `std_present`

| | |
|---|---|
| **Modules** | `std_present` |
| **Layers** | `L5` — pure shared presenter contract, fallback selection, glyph-cache slot math, and cell sink |
| **Import (by path)** | `const std_present = @import("std_present.zig");` |

## Module overview

`std_present` is the pure value-contract module shared by the cell and pixel
presenters. It owns no platform state, no allocation, no globals, and no
backend calls. Callers own presenter instances, glyph-cache storage, and
`CellSink` callback targets.

`PresenterKind` enumerates `memory`, `glyph`, `gdi`, and `d3d7` in that order.
The availability mask used by `choosePresenter` uses independent bits
`1=memory`, `2=gdi`, `4=glyph`, `8=d3d7`. Fallback moves only toward safer
presenters: `d3d7 -> glyph -> gdi -> memory`, `glyph -> gdi -> memory`, and
`gdi -> memory`. `memory` is the unconditional final fallback and selection
never upgrades past the preferred kind.

Glyph-cache keys are `(ch, fg, bg)` with ASCII `ch` in `32..126` and palette
indices `fg`/`bg` in `0..15`. Out-of-domain characters normalize to `'?'` and
palette bytes are masked to their low nibble before hashing. `glyphSlot` maps
the compact palette key deterministically into `GLYPH_CACHE_SLOTS` direct-mapped
slots. `GLYPH_CACHE_BYTES` is `GLYPH_CACHE_SLOTS * GLYPH_ENTRY_BYTES` (4 MiB).

## Quick start

```zig
const std = @import("std");
const std_present = @import("std_present.zig");

pub fn main() void {
    const kind = std_present.choosePresenter(.d3d7, 1 | 2);
    const name = std_present.presenterName(kind);
    const slot = std_present.glyphSlot('A', 15, 0);

    var stats: std_present.PresenterStats = undefined;
    std_present.PresenterStatsReset(&stats);
    std.io.write(name);
    std.io.write("\n");
    std.io.printInt(@intCast(i32, slot));
}
```

## API

### `PresenterKind`

**Purpose** — identifies the selected shared presenter family.

**Signature** — `pub const PresenterKind = enum(u8) { memory, glyph, gdi, d3d7 };`

**Gotchas** — enum ordinals are declaration order `memory=0, glyph=1, gdi=2,
d3d7=3`. Availability mask bits use a different order (`1=memory`, `2=gdi`,
`4=glyph`, `8=d3d7`); use `presenterName` or `choosePresenter` rather than
confusing the two.

### `PresenterCaps`

**Purpose** — reports optional presenter capabilities.

**Signature** — `pub const PresenterCaps = struct { hardware_scroll: bool, hardware_scale: bool, glyph_cache: bool };`

**Gotchas** — capabilities are descriptive only; correctness must not depend on
any hardware feature being available.

### `PresenterInfo`

**Purpose** — bundles the active presenter kind, capabilities, and stable name.

**Signature** — `pub const PresenterInfo = struct { kind: PresenterKind, caps: PresenterCaps, name: []const u8 };`

**Gotchas** — `name` is the stable string returned by `presenterName` for
`kind`; it is not caller-allocated.

### `PresenterStats`

**Purpose** — presenter work and timing counters shared across cell and pixel
backends.

**Signature** — `pub const PresenterStats = struct { presents: u32, clean_skips: u32, forced_presents: u32, changed_cells: u32, cell_runs: u32, glyph_blits: u32, glyph_cache_hits: u32, glyph_cache_misses: u32, fill_calls: u32, scroll_calls: u32, scroll_ok: u32, pixel_rects: u32, present_ticks: u64 };`

**Gotchas** — all counters are `u32` except `present_ticks`, a `u64` tick
accumulator matching `std_time.highRes`. Reset with `PresenterStatsReset`
before measuring a window. Legacy `GfxWork` fields mirror these counters as
documented in the shared presentation spec.

### `GLYPH_CACHE_SLOTS`

**Purpose** — fixed glyph-cache slot count.

**Signature** — `pub const GLYPH_CACHE_SLOTS: usize = 8192;`

**Gotchas** — pinned contract value; `glyphSlot` always returns a value in
`0..GLYPH_CACHE_SLOTS-1`.

### `GLYPH_ENTRY_BYTES`

**Purpose** — maximum bytes per precomposed glyph-cache entry.

**Signature** — `pub const GLYPH_ENTRY_BYTES: usize = 512;`

**Gotchas** — 8x16 pixels at 32 bits per pixel (precomposed BGRX); presenter
fallback applies when glyph metrics exceed the cache entry budget.

### `GLYPH_CACHE_BYTES`

**Purpose** — total byte size of the full glyph cache.

**Signature** — `pub const GLYPH_CACHE_BYTES: usize = 4194304;`

**Gotchas** — equals `GLYPH_CACHE_SLOTS * GLYPH_ENTRY_BYTES` (4 MiB).

### `CellSink`

**Purpose** — callback contract used by `std_ui.uiDrawShared` and adapters to
present or scroll a retained `std_cell.Surface`.

**Signature** — `pub const CellSink = struct { ctx: *void, scroll_fn: fn (*void, *std_cell.Surface, i32, i32, i32, i32, i32) bool, present_fn: fn (*void, *std_cell.Surface) bool };`

**Gotchas** — `scroll_fn` takes `(ctx, surface, x, y, w, h, dy)` and owns the
single backend shift plus surface scroll (or invalidation on failure).
`present_fn` takes `(ctx, surface)`. Callbacks are synchronous; `false` reports
failure to the caller. `ctx` is opaque caller-owned state.

### `presenterName`

**Purpose** — returns the stable lowercase name for a presenter kind.

**When to use** — CLI/env selector output, presenter info, and benchmarks.

**Signature** — `pub fn presenterName(kind: PresenterKind) []const u8`

**Parameters**
- `kind` — presenter kind to name.

**Returns** — `"memory"`, `"glyph"`, `"gdi"`, or `"d3d7"` as a static
`[]const u8`.

**Errors** — none.

**Gotchas** — names match enum member spellings and `Z98_GFX_PRESENTER`
selector values.

### `choosePresenter`

**Purpose** — selects the preferred presenter if available, otherwise follows
the documented fallback chain.

**When to use** — startup selection and runtime fallback decisions.

**Signature** — `pub fn choosePresenter(preferred: PresenterKind, available_mask: u8) PresenterKind`

**Parameters**
- `preferred` — highest-priority presenter to try.
- `available_mask` — availability bits `1=memory`, `2=gdi`, `4=glyph`,
  `8=d3d7`; other bits are ignored.

**Returns** — `preferred` when its bit is set (or always `.memory` when
`preferred` is `.memory`); otherwise `d3d7 -> glyph -> gdi -> memory`,
`glyph -> gdi -> memory`, or `gdi -> memory`. Never upgrades beyond
`preferred`.

**Errors** — none.

**Gotchas** — `.memory` is returned even if mask bit `1` is clear, because
memory is the unconditional final fallback. Mask bit order differs from the
`PresenterKind` enum ordinal order.

### `glyphSlot`

**Purpose** — computes the deterministic direct-mapped glyph-cache slot for a
palette-key cell.

**When to use** — glyph-cache hit/miss lookup and precompose placement.

**Signature** — `pub fn glyphSlot(ch: u8, fg: u8, bg: u8) usize`

**Parameters**
- `ch` — ASCII character in `32..126`; values outside that domain normalize to
  `'?'` (ASCII 63).
- `fg` — foreground palette index; low nibble (`0..15`) is used.
- `bg` — background palette index; low nibble (`0..15`) is used.

**Returns** — deterministic slot index in `0..GLYPH_CACHE_SLOTS-1` (`0..8191`).

**Errors** — none.

**Gotchas** — the key is `((ch - 32) * 256 + fg * 16 + bg)` after
normalization, folded by a 32-bit multiplicative mix taking the top 13 bits.
Out-of-domain inputs are normalized rather than rejected; same normalized key
always yields the same slot in fast and safe modes.

### `PresenterStatsReset`

**Purpose** — zeroes every field of a `PresenterStats` record.

**When to use** — before a measured frame window, fixture run, or presenter
reopen.

**Signature** — `pub fn PresenterStatsReset(stats: *PresenterStats) void`

**Parameters**
- `stats` — record to clear in place.

**Returns** — nothing.

**Errors** — none.

**Gotchas** — clears all thirteen counters, including `present_ticks`.

### D3D7 pure helpers (Task D1)

`std_present` also owns the platform-free D3D7 atlas/quad/selection helpers
used by `sf/src/std_gfx_d3d7_pal.zig` and the alignment harness:

- **Atlas constants/layout** — `D3D7_ATLAS_W=1024`, `D3D7_ATLAS_H=32`,
  `D3D7_ATLAS_BYTES=65536` (64 KiB fallback), `D3D7_ATLAS_MAX_BYTES=131072`
  (128 KiB A8), `D3D7_GLYPH_W=8`, `D3D7_GLYPH_H=16`,
  `D3D7_ATLAS_COLS=128`, `D3D7_ATLAS_SLOTS=256`, `D3D7_ASCII_COUNT=95`.
  `d3d7AtlasGlyphSlot(ch)` maps ASCII 32..126 to slots 0..94 (out-of-domain
  characters normalize to `'?'`, slot 31); `d3d7AtlasGlyphRect(ch)` returns
  the row-major 8×16 atlas rectangle (`x=(slot%128)*8`, `y=(slot/128)*16`).
- **Runtime atlas formats** — `D3d7AtlasFormat` orders candidates
  `a8r8g8b8`, `a4r4g4b4`, `a1r5g5b5`; `d3d7AtlasFormatName` returns
  `a8r8g8b8`/`a4r4g4b4`/`a1r5g5b5`, `d3d7AtlasFormatBpp` returns `4/2/2`,
  `d3d7AtlasFormatBytes` returns `131072/65536/65536`, and
  `d3d7AtlasFormatDesc`/`d3d7AtlasFormatMatches` describe/match
  `DDPF_RGB|DDPF_ALPHAPIXELS=0x41` with A8 32bpp
  R`0x00FF0000`/G`0x0000FF00`/B`0x000000FF`/A`0xFF000000`, A4 16bpp
  R`0x0F00`/G`0x00F0`/B`0x000F`/A`0xF000`, and A1 16bpp
  R`0x7C00`/G`0x03E0`/B`0x001F`/A`0x8000`.
- **`d3d7AtlasFixup(dst, dst_stride, mask, mask_stride, w, h, format) bool`** —
  converts a top-down 1bpp mask (MSB-first per byte, bit 1 = opaque glyph
  pixel) into packed little-endian white-alpha pixels for the selected format:
  A8 on `0xFFFFFFFF` / off `0x00FFFFFF`, A4 on `0xFFFF` / off `0x0FFF`, A1 on
  `0xFFFF` / off `0x7FFF` (white RGB `0x7FFF` + alpha `0x8000`). Honors
  arbitrary row strides, ignores mask bits past `w`, leaves dst padding bytes
  untouched, and returns `false` for zero dimensions, short strides, or short
  slices (overflow-safe bounds checks). The legacy
  `d3d7AtlasAlphaFixup(dst, dst_stride, mask, mask_stride, w, h) bool` remains
  as the A4R4G4B4 compatibility wrapper with identical behavior/signature.
- **`d3d7MaskRectHasContrast(mask, mask_stride, rect) bool`** — validates that
  the mask rectangle (for example a glyph cell) contains both set and clear
  bits, rejecting all-transparent/all-opaque degenerate masks used by the
  alignment harness and atlas bake.
- **Vertex/quad geometry** — `D3d7Vertex` is the 28-byte pre-transformed
  `XYZRHW|DIFFUSE|TEX1` layout (`x,y,z,rhw:f32`, `diffuse:u32`, `u,v:f32`);
  `D3D7_VERTEX_BYTES=28`, `D3D7_FVF=0x144`, `D3D7_HALF_PIXEL=-0.5`.
  `d3d7QuadSetup` lays out TL/TR/BR/BL vertices at `px-0.5`/`py-0.5` with
  `z=0`, `rhw=1` (D3D7 half-pixel convention); `d3d7GlyphQuad`/
  `d3d7GlyphQuadMetrics` supply glyph atlas UVs (`x/1024`, `y/32`, with the
  latter restricted to the active `cw×ch` subrect), `d3d7FillQuad` uses zero UVs, and
  `d3d7QuadTriangles` expands a quad to the 6-vertex triangle list.
  `d3d7Diffuse(colorref, alpha)` converts a GDI `0x00BBGGRR` COLORREF to
  `0xAARRGGBB` D3DCOLOR; `d3d7Rgb565(colorref)` converts to 16-bit 565.
- **Status/selection/fallback** — `D3d7Status` (`unavailable`, `ready`,
  `lost`) with `d3d7Status(opened, lost)` and `d3d7StatusName`;
  `d3d7AvailableMask(d3d7_ok, glyph_ok, gdi_ok)` sets bits `1=memory` (always),
  `2=gdi`, `4=glyph`, `8=d3d7`; `d3d7SelectPresenter(preferred, ...)` delegates
  to `choosePresenter` with that mask; `d3d7FallbackRequired(preferred,
  selected)` reports whether selection fell back.
- **Cleanup/error mapping** — `D3d7Owned`/`D3d7CleanupPlan` +
  `d3d7CleanupPlan` compute owned handle releases and never release borrowed
  `ddraw7`/`primary`; `D3d7OpenStage`/`D3d7Failure` +
  `d3d7StageFailure`/`d3d7FailureName` map host/ddraw-load to unavailable,
  ddraw/device creation to device failure, surface/atlas creation to surface
  failure, allocation to out-of-memory, and done to none.

### D3D7 cell batching helpers (Task D2)

- **Batch bounds** — `D3D7_BATCH_MAX_QUADS=1024`,
  `D3D7_BATCH_MAX_VERTS=6144`, `D3D7_BATCH_MAX_BYTES=172032` (<=256 KiB).
  `d3d7BatchFlushCount(total_quads, max_quads)` returns the number of bounded
  flushes (zero for zero quads or zero cap). `d3d7CellMetricsOk(cw, ch)` is
  true when actual GDI metrics fit inside the 8×16 atlas slot
  (`1<=cw<=8`, `1<=ch<=16`; target 8×15, host 8×16).
- **Run quad planning** — `D3d7RunQuadCounts { runs, cells, fills, glyphs }`
  and `d3d7CountRunQuads(runs, cols, rows, out) bool` validate run geometry
  (nonzero len, `cells.len >= len`, x/y inside the grid, nonzero cols/rows)
  and count the quads the cell batcher emits. Horizontally adjacent same-row
  runs with equal bg merge into one background fill quad; each non-space cell
  emits one glyph quad. Spaces keep their background and emit no glyph.

### D3D7 GPU scroll helpers (Task D4)

- **Copy budget** — `D3D7_SCROLL_COPY_MAX_BYTES=2097152` (2 MiB).
  `d3d7ScrollCopyBudgetOk(w, h, bpp) bool` overflow-safely validates nonzero
  dimensions/bpp and `w*h*bpp <= budget` (using division so maximum u32 inputs
  cannot wrap); the leaf rounds the client to POT dimensions, checks the POT
  565 texture footprint against this budget for its lazy copy texture plus
  client-sized offscreen-plain staging surface, and otherwise falls back to
  full redraw.
- **Scroll plan** — `D3d7ScrollPlan { needs_shift, src_x, src_y, src_w, src_h,
  dst_x, dst_y, dst_w, dst_h }` and `d3d7CellScrollPlan(x, y, w, h, dy,
  cell_w, cell_h, client_w, client_h, out) bool` validate supported cell
  metrics and a cell-unit rect against the actual `cell_w×cell_h` client pixel
  grid (rejecting negative/zero geometry, metrics outside 1..8×1..16, and
  out-of-client bounds). For `dy > 0` the old top rows are copied/redrawn down
  (`src_y = y*cell_h`, `dst_y = src_y + dy*cell_h`); for `dy < 0` the old lower
  rows move up (`src_y = y*cell_h + |dy|*cell_h`, `dst_y = y*cell_h`); height
  is `h*cell_h - |dy|*cell_h`. `dy == 0` or `|dy| >= h` returns
  `needs_shift=false` (whole requested rect is exposed/forced by
  `std_cell.surfaceScroll`).

### D3D7 cell metrics, texture caps, and acquisition helpers (Task D6)

- **Metric-driven cell geometry** — `d3d7CellMetricsOk(cw, ch)` accepts
  `1..8 x 1..16`; `d3d7AtlasGlyphActiveRect(ch, cw, ch)` returns the active
  `cw×ch` subrect inside the glyph's 8×16 atlas slot (zero rect for
  unsupported metrics); `d3d7GlyphQuadMetrics(out, ch, px, py, pw, ph, cw, ch,
  diffuse)` emits the textured quad with UVs bounded to that active subrect.
  `d3d7GlyphQuad` remains the 8×16 wrapper.
- **Texture capability/POT** — `D3D7_TEXTURECAPS_POW2=0x2`,
  `D3D7_TEXTURECAPS_NONPOW2CONDITIONAL=0x100`; `d3d7TextureRequiresPow2(caps)`
  is true for POW2 without conditional NPOT. `d3d7NextPow2(v)` and
  `d3d7TextureAllocDims(w, h, max_w, max_h, requires_pow2, out_w, out_h)`
  compute/validate allocated texture dimensions (160×144→256×256,
  1600×1200→2048×2048 with 2048 max; rejects overflow/zero/over-max).
  `d3d7AtlasCapsOk(max_w, max_h)` checks the runtime-selected 1024×32 atlas
  fits.
- **Render depth / acquisition** — `D3D7_RENDER_DEPTH_16=0x400`,
  `D3D7_RENDER_DEPTH_32=0x100`; `d3d7RenderDepthOk(mask, bits)` gates 16bpp
  565/cell and 32bpp BGRX/RGB32 targets from `GetCaps` RenderBitDepth.
  `D3d7DdrawPath { create_ex, create_legacy }` and
  `d3d7DdrawPath(ex_export, ex_ok, ex_d3d7_ready)` select the preferred Ex
  path only when present/created and IDirect3D7-valid, else legacy.

Host fixture: `repro/mi_matrix/stdlib_present_d3d7_xmod` (imports `std_cell`
for run fixtures and covers metrics/UV/scroll plan, POT caps/limits, and
acquisition selection).

## See also

- [`cell.md`](cell.md) — `std_cell` retained cell surface referenced by
  `CellSink`.
- [`gfx.md`](gfx.md) — `std_gfx` cell presenter and glyph cache consumer.
- [`ui.md`](ui.md) — `std_ui` shared draw path consumer.
- [`STD_README.MD`](../../../STD_README.MD) — curated std-lib index.
