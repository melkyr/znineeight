> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_bmp_read_xmod

GREEN fixture for `sf/src/std_bmp.zig` `read(src, arena, max_pixels)` (design
§7.9, plan BMP input profile). Every BMP is generated in-fixture (14-byte file
header, 40-byte `BITMAPINFOHEADER`, optional BGRA palette, padded pixel rows).
Small images are dumped as `name WxH rrggbbaa...`; the cap boundary is condensed
to dimensions, stride, and first/last pixel.

## Accepted inputs (RGBA8, top-down, stride = w*4)

- `1bpp bottom-up 3x2`: black/white palette; top row `white black white`, bottom
  row black; row stride 4 (odd width padding). Output
  `ffffffff 000000ff ffffffff` / `000000ff 000000ff 000000ff`.
- `4bpp bottom-up 3x2`: 16-entry palette `B=G=R=index`; top indices 1,2,3 and
  bottom 4,5,6; two index bytes padded to stride 4. Output is
  `010101ff ... 060606ff`.
- `8bpp top-down 3x2`: negative height (file rows are top-first), 256-entry
  palette, indices 1..6 across the two rows, stride 4. Output matches the 4bpp
  pixel sequence, proving top-down row order.
- `24bpp bottom-up 3x2`: three BGR pixels per row padded to stride 12; top RGB
  (1,2,3),(4,5,6),(7,8,9), bottom (10,11,12),(13,14,15),(16,17,18). Output
  `010203ff 040506ff 070809ff` then `0a0b0cff 0d0e0fff 101112ff` pins BGR ->
  RGBA channel order.
- `32bpp top-down 2x2`: BGRX bytes with nonzero X; output alpha is forced to
  `ff` and X is ignored (`030201ff`, ...).

## Palette validation

`palette oob`: 8bpp, `biClrUsed=4`, pixel index 5 -> `BadHeader`.
`palette short`: 8bpp with the default 256 entries that cannot fit before EOF
(or before `bfOffBits`) -> `BadHeader`. A generated palette must fit after the
declared header and before the pixel offset; every decoded index must be less
than the palette entry count (`biClrUsed`, else `2^bpp`).

## Clean rejects

- `rle8` (BI_RLE8, compression 1), `rle4` (compression 2), `bitfields`
  (BI_BITFIELDS, compression 3), and out-of-profile `16bpp` BI_RGB are all
  `Unsupported`.
- `bad signature`, `zero width`, `zero height`, `truncated file header` (< 54
  bytes), `bad biSize` (header extends past EOF), and `truncated pixels`
  (row data past EOF) are `BadHeader`.

## Cap boundary

`4000000x1` 1bpp (stride 500000, 500062-byte file) is accepted and produces a
16,000,000-byte RGBA8 image; `4000001x1` returns `TooLarge` before allocating or
touching pixel data.

RUNRC=0. Any mismatch panics; only a clean run reaches `bmp read ok`.
