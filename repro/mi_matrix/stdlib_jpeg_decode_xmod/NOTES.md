> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_jpeg_decode_xmod

GREEN fixture for `sf/src/std_jpeg.zig` `decode(src, arena, max_pixels)` (design
§6, §7.5). Every JPEG is generated in-fixture by a small baseline encoder
(APP0 JFIF, optional APP1 EXIF orientation, optional APP14 Adobe transform, one
all-8 DQT, a custom 12-symbol 4-bit DC Huffman table, a two-symbol AC table
(EOB and run-0/size-1), and 8x8 blocks). With quant 8 the integer AA&N IDCT
reconstructs a DC-only sample exactly (`(dc*8)>>3 + 128 == dc + 128`), so the
goldens are byte-exact rather than tolerance-based.

## Coverage

- `gray8`: 8x8 grayscale, flat 100.
- `gray diff`: 16x8 grayscale blocks 40/200, exercising a nonzero DC
  difference and the non-interleaved single-component MCU path.
- `ac coeff`: 8x8 grayscale, DC=0 with one AC coefficient at zigzag position 1
  (amplitude 8). Exercises the AC Huffman symbol path, AC dequant folding and
  the full two-pass IDCT; the golden (not a flat block) proves AC survives.
- `444 rgb`: 16x16, three 1x1 components plus APP14 Adobe transform 0. Output
  is direct RGB per quadrant (10/20/30, 40/50/60, 70/80/90, 100/110/120).
- `422`: 16x16, Y 2x1, Cb/Cr 1x1, APP14 transform 1, neutral chroma. Luma
  halves 30/220 prove horizontal replication.
- `420`: 16x16, Y 2x2, Cb/Cr 1x1, neutral chroma. Four luma quadrants
  20/60/100/140 prove horizontal and vertical replication.
- `restart`: 16x8 grayscale with DRI=1 and an RST0 between the two MCUs; the
  encoder and decoder both reset DC predictors at the restart.
- `cap 4000000`: 2000x2000 grayscale (4,000,000 pixels) decodes to a 16,000,000
  byte RGBA8 image, condensed to dimensions/stride/first/last pixel.
- `cap 4002000`: 2001x2000 SOF returns `TooLarge` before allocation.
- `orient 1` .. `orient 8`: EXIF APP1 IFD0 tag 0x0112 on a 16x16 four-quadrant
  grayscale image. Each output is checked against the expected dihedral map
  (identity, flipH, 180, flipV, transpose, rotate CW, transverse, rotate CCW)
  and dumped.
- `orient6 wide`: 16x8 image with orientation 6; output is 8x16 (top half 30,
  bottom half 210), proving the rotate swaps dimensions.

## Decisions and limits

- Baseline SOF0/SOF1 only; progressive/arithmetic are cleanly `Unsupported`
  (see the reject fixture).
- Grayscale and 3-component images only. CMYK/YCCK (4 components) is
  `Unsupported` rather than inventing Adobe-transform semantics outside §7.5.
- Adobe transform 0 is treated as RGB, transform 1 (or no Adobe marker) as
  YCbCr. Chroma upsampling uses nearest-sample replication merged into the
  colour conversion; no fancy interpolation is invented.
- EXIF APP1 is parsed leniently: a malformed or absent IFD leaves orientation 1
  rather than failing the whole decode.
- Only the output image plus per-component sample planes are allocated from the
  caller's arena; no hidden heap. The fixture's 24 MiB backing buffer covers the
  4M-pixel accept case (4 MB grayscale plane + 16 MB RGBA output).

RUNRC=0. Any mismatch panics; only a clean run reaches `jpeg decode ok`.
