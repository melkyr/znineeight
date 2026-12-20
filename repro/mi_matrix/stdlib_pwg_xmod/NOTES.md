> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_pwg_xmod

Task 13 fixture for the pure `std_pwg` PWG Raster encoder (P5-M4D design
§6.10, PWG 5102.4).

## Contract

Drives the encoder with caller-provided buffers only (no files, no allocation,
no app state). GREEN contract: deterministic byte-exact stdout is the complete
2x2 page (the 1796-byte page header followed by the two encoded rows) with exit
code 0. Any mismatch increments `g_fail` and calls `@panic`.

The pinned stdout is the following 1809 octets (hex):

```text
0000  50 77 67 52 61 73 74 65 72 00 ... 00  (PwgRaster, 64-byte CString)
...
```

The header body is pinned field by field in `main.zig`, including the zero
reserved ranges; the row bytes are pinned exactly.

## Covered

- `pwgHeader` writes exactly 1796 octets.
- PWG 5102.4 page-header fields: `PwgRaster` CString, `HWResolution` 600x600,
  `NumCopies` 1, `PageSize` in points (`width*72/dpi`, `height*72/dpi`),
  `Width`/`Height`, 8-bit sRGB (`BitsPerColor` 8, `BitsPerPixel` 24,
  `ColorSpace` 19 sRGB, `NumColors` 3), chunky `ColorOrder` 0,
  `BytesPerLine = width*3`, `TotalPageCount` 1, normal
  `CrossFeedTransform`/`FeedTransform` 1, unknown `ImageBox*` 0,
  `AlternatePrimary` 0xffffff, and zero `Vendor*`/trailing strings.
- `pwgRow` emits the 1-byte line repetition count (0 = one line) followed by
  the PWG 5102.4 §4.4 PackBits-like run-length encoding over 3-byte sRGB
  pixels: non-repeating run `0xFF` for the red/green row (6 octets) and
  repeating run `0x01 00 00 FF` for the blue/blue row (4 octets).
- Short output buffers return 0 for both `pwgHeader` and `pwgRow`.
- Invalid pages return 0: `dpi != 600`, `width > 5100`, `height > 6600`;
  invalid row indices and `rgb.len != width*3` return 0.
- Full-page arithmetic at the 5100x6600 bound: `BytesPerLine` 15300,
  `PageSize` 612x792 points, 6600 rows, and 100980000 uncompressed octets.
  Every row is encoded through a single 15300-byte row buffer; no full page is
  materialized.

## Semantics pinned

- No allocation; every function writes into the caller's slice. A call that
  cannot fit its complete output returns 0.
- The PWG stream synchronization word is the 4-octet `"RaS2"`
  (0x52 0x61 0x53 0x32) that a caller writes once before the first page
  header. It is outside the 1796-byte page header and outside this fixture's
  stdout.
- `pwgRow` is stateless: it always writes line repetition count 0, so the
  caller may stream rows in any order without materializing a page.
- The header writer is network byte order (big endian) for every integer.
