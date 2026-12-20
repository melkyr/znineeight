> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# PWG Raster — `std_pwg`

| | |
|---|---|
| **Modules** | `std_pwg` |
| **Layers** | `L5` — pure PWG Raster encoder |
| **Import (by path)** | `const std_pwg = @import("std_pwg");` |

## Module overview

`std_pwg` encodes one PWG Raster page of 8-bit sRGB pixels at 600 dpi. It
writes the 1796-byte PWG 5102.4 page header with `pwgHeader` and one encoded
row of page bitmap data at a time with `pwgRow`. Both functions write into a
caller-provided buffer and return the number of bytes written; there is no
allocation, no file I/O, and no app state.

A PWG Raster file begins with the 4-byte synchronization word `RaS2`
(`0x52 0x61 0x53 0x32`), followed by one or more pages. The synchronization
word is a stream signature, not part of the 1796-byte page header, so the caller
writes it once before the first `pwgHeader` output. Each page is the header
followed by `height` encoded rows. Because `pwgRow` is stateless and always
encodes a single line, a caller can stream rows through one row buffer and never
materialize a full page.

Page dimensions are caller-supplied pixels with a 5100x6600 upper bound and a
required dpi of 600. `BytesPerLine` is `width * 3`. Page bitmap rows use the
PWG 5102.4 §4.4 PackBits-like run-length encoding over whole 3-byte sRGB pixels,
and each row starts with a one-byte line repetition count.

## Quick start

```zig
const std = @import("std");
const std_pwg = @import("std_pwg");

pub fn main() void {
    const page = std_pwg.PwgPage{
        .width = 5100,
        .height = 6600,
        .dpi = 600,
    };

    var header: [1796]u8 = undefined;
    const header_n = std_pwg.pwgHeader(page, header[0..]);
    if (header_n == 0) @panic("header");

    std.io.write("RaS2"); // file synchronization word
    std.io.write(header[0..header_n]);

    var row: [15300]u8 = undefined; // one RGB row
    var coded: [15500]u8 = undefined;
    var y: u32 = 0;
    while (y < page.height) : (y += 1) {
        // Fill row[0..] with this row's RGB pixels.
        const n = std_pwg.pwgRow(page, y, row[0..], coded[0..]);
        if (n == 0) @panic("row");
        std.io.write(coded[0..n]);
    }
}
```

## API

### `PwgPage`

**Purpose** — the page geometry shared by the header and row encoders.

**Signature** — `pub const PwgPage = struct { width: u32, height: u32, dpi: u32 };`

**Parameters** (fields)
- `width` — page width in pixels; must be 1..5100.
- `height` — page height in rows; must be 1..6600.
- `dpi` — resolution in dots per inch; must be exactly 600.

**Returns** — a plain value. Every field is an unsigned 32-bit count.

**Errors** — none; invalid pages are rejected by the functions with a `0`
return.

### `pwgHeader`

**Purpose** — writes the 1796-byte PWG 5102.4 page header.

**When to use** — once per page, before the page's rows.

**Signature** — `pub fn pwgHeader(page: PwgPage, out: []u8) usize`

**Parameters**
- `page` — page geometry; `dpi` must be 600 and `width`/`height` must be in
  bounds.
- `out` — destination buffer of at least 1796 bytes; the header is written from
  `out[0]`.

**Returns** — exactly `1796`, or `0` when the page is invalid or `out` is too
small.

**Errors** — none; failure is `0`.

**Gotchas** — the header is network byte order. It sets `PwgRaster`,
`HWResolution` 600x600, `NumCopies` 1, `PageSize` in points
(`width*72/dpi`, `height*72/dpi`), `Width`/`Height`, 8-bit sRGB
(`BitsPerColor` 8, `BitsPerPixel` 24, `ColorSpace` 19, `NumColors` 3),
chunky `ColorOrder` 0, `BytesPerLine = width*3`, `TotalPageCount` 1, normal
`CrossFeedTransform`/`FeedTransform` 1, unknown `ImageBox*` 0,
`AlternatePrimary` 0xffffff, and zero `Vendor*` and trailing strings. All other
reserved fields are zero. The `RaS2` synchronization word is not written.

### `pwgRow`

**Purpose** — encodes one 8-bit sRGB row as PWG page bitmap data.

**When to use** — once per row, in any order. The caller owns the row source
and the encoded output buffer.

**Signature** — `pub fn pwgRow(page: PwgPage, row: u32, rgb: []const u8, out: []u8) usize`

**Parameters**
- `page` — page geometry; `dpi` must be 600 and `width`/`height` must be in
  bounds.
- `row` — zero-based row index; must be less than `page.height`.
- `rgb` — exactly `width * 3` bytes of chunky 8-bit RGB pixels.
- `out` — destination buffer; the encoded row is written from `out[0]`.

**Returns** — the number of encoded bytes written, or `0` when the page, row,
row length, or output buffer is invalid/too small.

**Errors** — none; failure is `0`.

**Gotchas** — the first output byte is the PWG line repetition count and is
always `0` (one line), because the encoder is stateless. The remainder is the
PWG 5102.4 §4.4 PackBits-like run-length encoding over 3-byte pixels: 1 to 128
repeated pixels use a header of `count - 1` followed by one pixel value, and
2 to 128 non-repeating pixels use a header of `257 - count` followed by the
pixel values. A too-small buffer may receive a prefix before the `0` return.

## See also

- [`ps.md`](ps.md) — the pure Level 2 text PostScript renderer.
- [`ipp.md`](ipp.md) — the IPP codec that negotiates image formats.
- [`STD_README.MD`](../../../STD_README.MD) — the curated std-lib index.
