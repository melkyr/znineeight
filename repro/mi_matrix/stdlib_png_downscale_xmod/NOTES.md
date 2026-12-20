> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_png_downscale_xmod

GREEN fixture for the additive `sf/src/std_png.zig` APIs (plan Task 2):

- `pub fn pngDimensions(src: []const u8) PngError!std_image.Dim`
- `pub fn decodeScaled(src: []const u8, arena: *Arena, max_px: i32,
  dst_w: i32, dst_h: i32) PngError!Image`
- `std_image.Dim = struct { w: i32, h: i32 }`

`decode(src, arena, max_px)` is unchanged. `decodeScaled` rejects `dst > src`
per axis with `Unsupported`, rejects when `dst_w * dst_h > max_px` with
`TooLarge` (the cap is the destination, not the source), and keeps the existing
`rowbytes <= 16384` source row-width cap.

## Coverage

- `filters`: 5x5 RGBA8 source whose five scanlines use None/Sub/Up/Average/Paeth
  (`bpp = 4`); scaled to 3x2.
- `fractional`: 7x5 RGBA8 scaled to 3x2 (non-integer box boundaries).
- `pal1`/`pal2`/`pal4`/`pal8`: 8x4 palette sources at bit depths 1/2/4/8 scaled
  to 4x2.
- `rgba16`: 4x4 16-bit RGBA source scaled to 3x2; the high byte of each sample
  is the output channel (shared with full decode).
- `row cap`: 4097x1 RGBA8 source has `rowbytes = 16388 > 16384`, so
  `decodeScaled` returns `TooLarge` before allocating.
- `upscale x` / `upscale y`: a 5x5 source with a 6-wide or 6-tall target
  returns `Unsupported`.
- `big dims`: `pngDimensions(4000x3000 1-bit gray)` returns `4000x3000` without
  a pixel decode (the probe reads only signature + IHDR). `big dims ihdr` feeds
  only the first 33 bytes (signature + IHDR chunk) and returns the same size,
  proving the probe does not walk the IDAT stream.
- `big 1000x750`: `decodeScaled(1000, 750, max_px=2_000_000)` succeeds on the
  4000x3000 source even though the source is 12,000,000 pixels; `big full cap`
  (4000x3000 destination at `max_px=2_000_000`) returns `TooLarge`.
- `mixed row` / `mixed up`: 4000x1000 source row-downscales to 1600x1000
  (1,600,000 destination pixels, under 2M) and is then compose-upscaled with
  `std_image.bilinearUpscale` to 1600x1200.
- `cap2m ok` (2000x1000 = 2,000,000 pixels) and `cap4m ok` (2000x2000 =
  4,000,000 pixels) succeed at their exact caps; `cap2m over` (1,999,999) and
  `cap4m over` (3,999,999) return `TooLarge`.

Every scaled case asserts the exact destination size and stride, then compares
the full `RGBA8` output byte-for-byte against `std_png.decode` followed by
`std_image.boxDownscale` at the same target. `boxDownscale` performs a floored
horizontal box pass followed by a floored vertical box pass; the streaming path
computes the same horizontal floor per source scanline into a destination-width
accumulator and floors the vertical average when it emits a destination row.
The `big`/`mixed`/cap cases print a deterministic weighted checksum rather than
comparing to a full-size source decode.

## Commands

Focused (`-ffast` regression harness):

```sh
ZIG=/tmp/p5m4a_work/zig1_5_clean
cp sf/src/std*.zig /tmp/p5m4a_work/lib/
bash scripts/stdlib/run_fixtures.sh "$ZIG" repro/mi_matrix/stdlib_png_downscale_xmod
```

Default-mode (`-fsafe`) safety harness:

```sh
bash scripts/stdlib/run_crypto_safe.sh /tmp/p5m4a_work/zig1_5_clean \
  repro/mi_matrix/stdlib_png_downscale_xmod
```

## PngSuite note

The manual PngSuite §9.13 host harness under `/tmp/pngsuite_harness` is a
full-decode-only procedure (`std_png.decode`); it is not a committed script and
does not exercise `decodeScaled`. `stdlib_png_downscale_xmod` is the
scaled-path gate. See `sf/docs/tech_docs/14_p5_tool_suite.md` §9.13.

RUNRC=0. Any mismatch panics; only a clean run reaches `png downscale ok`.
