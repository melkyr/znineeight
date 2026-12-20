> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_jpeg_scale_xmod

GREEN fixture for the `sf/src/std_jpeg.zig` additive scaled-decode APIs
(Part 1 R1/R2, plan Task 1):

- `pub const JpegScale = enum(u8) { full = 1, half = 2, quarter = 4, eighth = 8 };`
- `pub fn jpegDimensions(src: []const u8) JpegError!std_image.Dim`
- `pub fn decodeScaled(src: []const u8, arena: *Arena, scratch: *Arena,
  max_px: i32, scale: JpegScale) JpegError!Image`
- `std_image.Dim = struct { w: i32, h: i32 }`

`decode(src, arena, scratch, max_pixels)` is now
`decodeScaled(..., .full)` and still passes the existing
`stdlib_jpeg_decode_xmod` / `stdlib_jpeg_reject_xmod` fixtures unchanged.

Every JPEG is generated in-fixture by a small baseline encoder (one all-8 DQT,
a 12-symbol 4-bit DC Huffman table, a two-symbol AC table, DC-only or one size-1
AC coefficient per block, optional DRI restart markers). Content is smooth
block-DC gradients so the reduced output can be compared against a full decode
followed by `std_image.boxDownscale`.

## Coverage

- `444-16` family: 16x16 4:4:4 RGB (Adobe APP14 transform 0) with one AC
  coefficient per block. Checks `full`, `half`, `quarter`, `eighth`.
- `420-16` family: 16x16 4:2:0 YCbCr, neutral chroma, same four scales.
- `444-17` / `420-17` families: 17x17 sources; `half`/`quarter`/`eighth` assert
  `w == ceil(17 / scale)` and `h == ceil(17 / scale)` (9x9, 5x5, 3x3).
- `420-32-rst` family: 32x32 4:2:0 (four MCUs) with `DRI=1`, which emits
  three real `RST0`/`RST1`/`RST2` markers between MCUs; the fixture asserts the
  source contains an RST marker before checking the `half`/`quarter`/`eighth`
  scales.
- Every scaled case asserts `alpha == 255`, exact ceil dimensions, and the
  pinned tolerance table against full decode + `boxDownscale`:
  scale 1/2 max channel delta 8, 1/4 max 12, 1/8 max 20, mean delta <= 3.
  `full` is compared byte-exact (max 0).
- `big`: 4000x3000 grayscale. `jpegDimensions` returns 4000x3000 with no pixel
  decode; `decodeScaled(.quarter, max_px=2_000_000)` succeeds at 1000x750 even
  though the source (12,000,000 px) exceeds `max_px` — proving `max_px` caps
  the scaled output, not the source. A 500,000 cap and a `.full` 2,000,000 cap
  both return `TooLarge` before allocation.

## Commands

Focused (`-ffast` regression harness):

```sh
ZIG=/tmp/p5m4a_work/zig1_5_clean
cp sf/src/std*.zig /tmp/p5m4a_work/lib/
bash scripts/stdlib/run_fixtures.sh "$ZIG" repro/mi_matrix/stdlib_jpeg_scale_xmod
```

Default-mode (`-fsafe`) safety harness:

```sh
bash scripts/stdlib/run_crypto_safe.sh /tmp/p5m4a_work/zig1_5_clean \
  repro/mi_matrix/stdlib_jpeg_scale_xmod
```

## Decisions and limits

- Dimensions are read from SOI/SOF0-SOF1 markers only; no planes or scan are
  touched. Progressive/arithmetic SOF markers are `Unsupported`.
- The reduced path uses the IJG `jidctred.c` (LL&M-derived) 4x4 / 2x2 / 1x1
  reduced inverse DCT directly on the raw dequantized coefficients
  (`coef * quant`, `CONST_BITS=13`, `PASS1_BITS=2`). It never materialises a
  full 8x8 sample block. Scaled chroma upsampling reuses the same
  nearest-sample component mapping. Component planes are allocated at the
  scaled size, so no full-size plane is ever built; only the scaled RGBA
  output comes from `arena`.
- Restart handling, component coverage checks, and the four error
  classifications are shared with the full decoder.

RUNRC=0. Any mismatch panics; only a clean run reaches `jpeg scale ok`.
