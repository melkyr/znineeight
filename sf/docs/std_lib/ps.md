> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# PostScript text — `std_ps`

| | |
|---|---|
| **Modules** | `std_ps` |
| **Layers** | `L5` — pure Level 2 text PostScript renderer |
| **Import (by path)** | `const std_ps = @import("std_ps");` |

## Module overview

`std_ps` renders a text page as Level 2 PostScript. It writes the document
header, one `moveto`/`show` line per call, and the trailer into caller-provided
buffers. There is no allocation, no file I/O, and no app state.

The renderer works in a cell grid whose origin is the top-left of the page.
`psText` converts a cell coordinate to PostScript points with the caller's cell
size, flips the row against the page height, and escapes `(`, `)`, and `\` with
a backslash. Each function writes from the start of the slice it is given and
returns the number of bytes written, so the caller appends by passing the
unused tail of its buffer and advancing an offset.

## Quick start

```zig
const std = @import("std");
const std_ps = @import("std_ps");

pub fn main() void {
    const page = std_ps.PsPage{
        .width_pt = 612,
        .height_pt = 792,
        .cell_w_pt = 6,
        .cell_h_pt = 12,
        .font_size_pt = 10,
    };

    var buf: [1024]u8 = undefined;
    var used: usize = 0;

    used += std_ps.psBegin(page, buf[used..]) orelse @panic("begin");
    used += std_ps.psText(page, 0, 0, "Hello (world) \\ ok", buf[used..]) orelse
        @panic("text");
    used += std_ps.psEnd(buf[used..]) orelse @panic("end");

    std.io.write(buf[0..used]);
}
```

## API

### `PsPage`

**Purpose** — the page geometry and font size used by every renderer call.

**Signature** — `pub const PsPage = struct { width_pt: u32, height_pt: u32, cell_w_pt: u32, cell_h_pt: u32, font_size_pt: u32 };`

**Parameters** (fields)
- `width_pt` — page width in PostScript points, used in `%%BoundingBox`.
- `height_pt` — page height in points; also flips the top-left row origin.
- `cell_w_pt` — horizontal cell pitch in points.
- `cell_h_pt` — vertical cell pitch in points.
- `font_size_pt` — Courier font size in points.

**Returns** — a plain value. Every field is an unsigned 32-bit point count.

**Errors** — none.

### `psBegin`

**Purpose** — writes the Level 2 document header and selects Courier.

**When to use** — once at the start of a page, before any `psText` call.

**Signature** — `pub fn psBegin(page: PsPage, out: []u8) ?usize`

**Parameters**
- `page` — page geometry and font size.
- `out` — destination buffer; the header is written from `out[0]`.

**Returns** — the number of header bytes written, or `null` when `out` is too
small.

**Errors** — none; failure is `null`.

**Gotchas** — the header is `%!PS-Adobe-3.0`, a `%%BoundingBox` built from
`width_pt`/`height_pt`, `%%Pages: 1`, `%%EndComments`, then
`/Courier findfont <font_size_pt> scalefont setfont`.

### `psText`

**Purpose** — writes one text line as a `moveto` / `show` pair.

**When to use** — once per grid line. The caller owns the page layout and line
splitting.

**Signature** — `pub fn psText(page: PsPage, x_cells: u32, y_cells: u32, text: []const u8, out: []u8) ?usize`

**Parameters**
- `page` — page geometry; `cell_w_pt`, `cell_h_pt`, and `height_pt` drive the
  conversion.
- `x_cells` — column index from the left edge; `x = x_cells * cell_w_pt`.
- `y_cells` — row index from the top edge; the baseline is
  `y = height_pt - (y_cells + 1) * cell_h_pt`, the bottom edge of the addressed
  cell.
- `text` — one line of text; `(`, `)`, and `\` are escaped with a backslash.
- `out` — destination buffer; the line is written from `out[0]`.

**Returns** — the number of line bytes written, or `null` when `out` is too
small.

**Errors** — none; failure is `null`.

**Gotchas** — text is emitted as one parenthesized PostScript string, so it
must not contain newlines. Only `(`, `)`, and `\` are escaped; other bytes pass
through unchanged. No font-descent adjustment is applied.

### `psEnd`

**Purpose** — writes `showpage` and the document trailer.

**When to use** — once after the last `psText` call.

**Signature** — `pub fn psEnd(out: []u8) ?usize`

**Parameters**
- `out` — destination buffer; the trailer is written from `out[0]`.

**Returns** — the number of trailer bytes written, or `null` when `out` is too
small.

**Errors** — none; failure is `null`.

**Gotchas** — the trailer is `showpage`, `%%Trailer`, and `%%EOF`, each on its
own line.
