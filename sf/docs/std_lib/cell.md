> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# Cell — `std_cell`

| | |
|---|---|
| **Modules** | `std_cell` |
| **Layers** | `L5` — pure retained cell surface, damage, diff, scroll, and dumps |
| **Import (by path)** | `const std_cell = @import("std_cell.zig");` |

## Module overview

`std_cell` is a pure shared retained cell surface. It owns no memory, global
state, platform headers, widgets, or backend calls: callers provide the
front/back `Cell` buffers and consume diffs synchronously. The module provides
cell painting (`surfaceClear`, `surfaceFillRect`, `surfaceDrawText`), forced
damage (`surfaceInvalidate`, `surfaceInvalidateAll`), vertical row scroll
(`surfaceScroll`), horizontal run coalescing (`surfaceDiffEmit`, `surfaceDiff`),
copy/commit (`surfaceCommit`), and deterministic cell/token dumps
(`surfaceDumpCells`, `surfaceDumpTokens`) matching `std_ui` formatting.

Shared blank cells use `ch=' '` and `attr=0`. `surfaceClear(s, bg)` writes
`fg=0, bg=bg`; `surfaceFillRect(..., fg, bg)` writes `fg=fg, bg=bg`. Paint
functions write `back`; `surfaceCommit` copies `back` to `front` and clears
forced damage. `surfaceScroll` shifts both front and back ghosts inside the
clipped rect, fills the exposed band with blank `fg=0, bg=bg`, and forces the
exposed band; it never touches a backend. `Run.cells` aliases a contiguous
back-surface row slice valid until the next paint/mutation; presenters consume
runs synchronously. Runs are coalesced horizontally only across adjacent
changed/forced cells with identical `fg`, `bg`, and `attr`.

## Quick start

```zig
const std = @import("std");
const std_cell = @import("std_cell.zig");

var front: [80 * 25]std_cell.Cell = undefined;
var back: [80 * 25]std_cell.Cell = undefined;

pub fn main() void {
    var surface: std_cell.Surface = undefined;
    if (!std_cell.surfaceInit(&surface, front[0..], back[0..], 80, 25)) return;
    std_cell.surfaceClear(&surface, 0);
    std_cell.surfaceDrawText(&surface, 0, 0, "hello", 15, 0);
    std_cell.surfaceCommit(&surface);

    var runs: [128]std_cell.Run = undefined;
    var rects: [32]std_cell.Rect = undefined;
    var damage: std_cell.Damage = undefined;
    if (std_cell.surfaceDiff(&surface, runs[0..], rects[0..], &damage)) {
        std.io.printInt(@intCast(i32, damage.changed_cells));
    }
}
```

## API

### `Cell`

**Purpose** — one retained cell with character, palette indices, and attribute.

**Signature** — `pub const Cell = struct { ch: u8, fg: u8, bg: u8, attr: u8 };`

**Gotchas** — shared blank cells use `ch=' '` and `attr=0`; the module does not
interpret palette indices or attributes.

### `Rect`

**Purpose** — clipped nonnegative cell rectangle.

**Signature** — `pub const Rect = struct { x: u16, y: u16, w: u16, h: u16 };`

**Gotchas** — rects are produced/consumed in surface cell coordinates and are
always clipped to the surface bounds.

### `Run`

**Purpose** — one horizontal style-homogeneous diff run.

**Signature** — `pub const Run = struct { x: u16, y: u16, len: u16, fg: u8, bg: u8, attr: u8, cells: []const Cell };`

**Gotchas** — `cells` aliases the contiguous back-surface row slice of length
`len`; it is valid only until the next paint/mutation and presenters must
consume it synchronously. `fg`/`bg`/`attr` match every cell in the run.

### `Damage`

**Purpose** — collector result counts for `surfaceDiff`.

**Signature** — `pub const Damage = struct { run_count: usize, rect_count: usize, changed_cells: usize, overflow: bool };`

**Gotchas** — `run_count`/`rect_count` are the number of runs/rects written to
the caller arrays; `changed_cells` is the total changed/forced cell count even
when output arrays overflow. `overflow` is true when any run or rect did not
fit.

### `DiffSink`

**Purpose** — synchronous callback sink for `surfaceDiffEmit`.

**Signature** — `pub const DiffSink = struct { ctx: *void, run_fn: fn (*void, *const Run) bool, rect_fn: fn (*void, *const Rect) bool };`

**Gotchas** — callbacks receive transient pointers valid during the call; any
`false` return stops emission and propagates `false` from `surfaceDiffEmit`.

### `FORCE_MAX_RECTS`

**Purpose** — maximum recorded forced damage rects before overflow to force-all.

**Signature** — `pub const FORCE_MAX_RECTS: usize = 32;`

**Gotchas** — matches the fixed `Surface.force_rects` capacity of 32.

### `Surface`

**Purpose** — caller-backed retained cell surface state.

**Signature** — `pub const Surface = struct { cols: u16, rows: u16, front: []Cell, back: []Cell, generation: u32, force_all: bool, force_count: u8, force_rects: [32]Rect };`

**Gotchas** — `front`/`back` are caller-owned slices initialized to
`cols*rows` length; `force_count` is the number of valid `force_rects` entries
(0..32); `force_all` dominates forced rects; `generation` is reset by
`surfaceInit` and incremented by `surfaceInvalidateAll`.

### `surfaceInit`

**Purpose** — validates and binds caller buffers to a surface.

**When to use** — once before painting, or to reset a surface to blank state.

**Signature** — `pub fn surfaceInit(surface: *Surface, front: []Cell, back: []Cell, cols: u16, rows: u16) bool`

**Parameters**
- `surface` — surface state to initialize.
- `front` / `back` — caller-owned cell slices; each must hold at least `cols*rows` cells.
- `cols` / `rows` — nonzero grid dimensions (`u16`).

**Returns** — `true` on success; `false` for zero dimensions or short slices.
On failure the surface is unchanged.

**Errors** — none.

**Gotchas** — both slices are truncated to the exact `cols*rows` need and
filled with blank `ch=' ', fg=0, bg=0, attr=0` cells. Generation, force state,
and forced rects are reset (`generation = 0`, `force_all = false`,
`force_count = 0`).

### `surfaceClear`

**Purpose** — fills the entire back buffer with blank cells for one background.

**When to use** — start a full repaint frame.

**Signature** — `pub fn surfaceClear(surface: *Surface, bg: u8) void`

**Parameters**
- `surface` — initialized surface.
- `bg` — background palette index.

**Returns** — nothing.

**Errors** — none.

**Gotchas** — writes `ch=' ', fg=0, bg=bg, attr=0` to `back` only; `front` is
unchanged until `surfaceCommit`.

### `surfaceFillRect`

**Purpose** — fills a clipped rectangle of blank cells.

**When to use** — paint backgrounds/panels.

**Signature** — `pub fn surfaceFillRect(surface: *Surface, x: i32, y: i32, w: i32, h: i32, fg: u8, bg: u8) void`

**Parameters**
- `x`, `y`, `w`, `h` — rectangle in cells; clipped to the surface; empty/outside rects are ignored.
- `fg`, `bg` — palette indices.

**Returns** — nothing.

**Errors** — none.

**Gotchas** — writes `ch=' ', fg=fg, bg=bg, attr=0` to `back`.

### `surfaceDrawText`

**Purpose** — draws sanitized text into the back buffer with clipping.

**When to use** — paint cell text runs.

**Signature** — `pub fn surfaceDrawText(surface: *Surface, x: i32, y: i32, text: []const u8, fg: u8, bg: u8) void`

**Parameters**
- `x`, `y` — starting cell position (may be negative for clipping; columns advance even while clipped).
- `text` — UTF-8 bytes decoded like `std_ui` drawing.
- `fg`, `bg` — palette indices.

**Returns** — nothing.

**Errors** — none.

**Gotchas** — printable ASCII `32..126` is kept; combining codepoints are
dropped without advancing; other codepoints/invalid UTF-8 become `?`. Each
written cell is `ch=char, fg=fg, bg=bg, attr=0`; positions outside the surface
are clipped.

### `surfaceInvalidate`

**Purpose** — records forced damage for a clipped rectangle.

**When to use** — when backend/external damage requires repainting cells even
if they match `front`.

**Signature** — `pub fn surfaceInvalidate(surface: *Surface, x: i32, y: i32, w: i32, h: i32) void`

**Parameters**
- `x`, `y`, `w`, `h` — rectangle in cells; clipped to the surface; empty/outside rects are ignored.

**Returns** — nothing.

**Errors** — none.

**Gotchas** — records up to 32 rects without coalescing. A 33rd recorded rect
transitions to `force_all = true` and resets `force_count = 0`; calls while
`force_all` is already set are no-ops.

### `surfaceInvalidateAll`

**Purpose** — forces a full-surface repaint and bumps generation.

**When to use** — theme/resize/focus-restore/surface-loss/full invalidation.

**Signature** — `pub fn surfaceInvalidateAll(surface: *Surface) void`

**Parameters**
- `surface` — initialized surface.

**Returns** — nothing.

**Errors** — none.

**Gotchas** — sets `force_all = true`, clears `force_count`, and increments
`generation` (wrapping from `0xFFFFFFFF` to `1`).

### `surfaceScroll`

**Purpose** — shifts front/back ghost rows and forces the exposed band.

**When to use** — before repainting new content after a vertical cell scroll.

**Signature** — `pub fn surfaceScroll(surface: *Surface, x: i32, y: i32, w: i32, h: i32, dy: i32, bg: u8) bool`

**Parameters**
- `x`, `y`, `w`, `h` — target rectangle; clipped to the surface.
- `dy` — signed row delta (`>0` shifts content down, `<0` up; `0` is a valid no-op).
- `bg` — background for exposed blank rows (`ch=' ', fg=0, bg=bg, attr=0`).

**Returns** — `true` on valid geometry; `false` when `w <= 0`, `h <= 0`, or
the clipped rectangle is empty (no mutation on `false`).

**Errors** — none.

**Gotchas** — shifts both `front` and `back` in place, fills exposed rows in
both arrays with blank `fg=0, bg=bg`, and records the clipped exposed band as
forced damage. Never calls a backend. Caller paints exposed content into `back`
before diffing.

### `surfaceDiffEmit`

**Purpose** — streams forced rects and changed/forced runs to a `DiffSink`.

**When to use** — present a retained surface synchronously through callbacks.

**Signature** — `pub fn surfaceDiffEmit(surface: *Surface, sink: *const DiffSink) bool`

**Parameters**
- `surface` — initialized surface.
- `sink` — callback context and handlers.

**Returns** — `true` when all callbacks succeeded; `false` as soon as a
`run_fn`/`rect_fn` returns `false`.

**Errors** — none.

**Gotchas** — rect callbacks are emitted first: one full-surface rect when
`force_all`, otherwise each recorded forced rect in order. Then per row,
maximal contiguous changed-or-forced cells with identical `fg`/`bg`/`attr`
are coalesced into `Run`s. Each `Run.cells` aliases the back row slice.

### `surfaceDiff`

**Purpose** — collects diff runs/rects into caller arrays without allocation.

**When to use** — headless/tests or callers preferring array collection over
callbacks.

**Signature** — `pub fn surfaceDiff(surface: *Surface, runs: []Run, rects: []Rect, out: *Damage) bool`

**Parameters**
- `surface` — initialized surface.
- `runs` — caller array receiving run structs (slice aliases remain in `surface.back`).
- `rects` — caller array receiving rects.
- `out` — collector counts/overflow result.

**Returns** — `true` when all runs/rects fit; `false` if either array
overflowed (with valid counts for what was written and `overflow = true`).

**Errors** — none.

**Gotchas** — identical emission order and run coalescing to
`surfaceDiffEmit`; `changed_cells` counts all emitted cell positions even when
arrays overflow.

### `surfaceCommit`

**Purpose** — commits back to front and clears forced damage.

**When to use** — after a presenter successfully consumed the diff.

**Signature** — `pub fn surfaceCommit(surface: *Surface) void`

**Parameters**
- `surface` — initialized surface.

**Returns** — nothing.

**Errors** — none.

**Gotchas** — copies every `back` cell to `front`; clears `force_all`,
`force_count`, and forced rect slots; leaves `generation` unchanged.

### `surfaceDumpCells`

**Purpose** — deterministic character dump of the committed front grid.

**When to use** — fixture/debug grid golden hooks.

**Signature** — `pub fn surfaceDumpCells(surface: *Surface, out: []u8) usize`

**Parameters**
- `surface` — initialized surface.
- `out` — destination byte buffer.

**Returns** — number of bytes written.

**Errors** — none.

**Gotchas** — matches `std_ui.uiDumpCells`: one row per line, row-major `ch`,
trailing spaces trimmed per row, `\n` per row, bounded by `out.len`.

### `surfaceDumpTokens`

**Purpose** — deterministic fg/bg token dump of the committed front grid.

**When to use** — fixture/debug token golden hooks.

**Signature** — `pub fn surfaceDumpTokens(surface: *Surface, out: []u8) usize`

**Parameters**
- `surface` — initialized surface.
- `out` — destination byte buffer.

**Returns** — number of bytes written.

**Errors** — none.

**Gotchas** — matches `std_ui.uiDumpTokens`: two lowercase hex digits per cell
(`fg` then `bg`), trailing `00` pairs trimmed per row, `\n` per row, bounded by
`out.len`.

## See also

- `std_cell` — this module (`sf/src/std_cell.zig`).
- [`ui.md`](ui.md) — `std_ui` semantic token grid and existing backend path.
- [`flow.md`](flow.md) — documented companion module style.
