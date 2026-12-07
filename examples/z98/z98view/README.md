# z98view — minimal image viewer

`z98view.exe` opens a PNG, JPEG, GIF, BMP, TGA, or PNM image, fits it into a
window sized to the image clipped to the desktop work area, presents it through
the shared `std_gfx_px` pixel tier, and exits on Esc (or window close). It is a
no-CRT Win9x PE32 tool. Zoom, tray, and timers are intentionally absent.

## Usage

```text
z98view.exe image.png
z98view.exe image.jpg --fit
z98view.exe image.png --save out.bmp
z98view.exe image.png --save out.bmp --esc-test
```

- `--fit` — scale the image (preserving aspect) into the window with
  opaque-black letterbox bars.
- `--save PATH` — write the visible image as a bottom-up 24-bit BMP before the
  window is shown. Without `--fit`, the visible image is the top-left
  `min(image, work area)` crop.
- `--esc-test` — documented self-test hook. After open/fit/present it feeds one
  synthetic Esc through the same event handler the window pump uses, prints
  `z98view: esc-test ok`, and exits `0`. Real keyboard Esc still uses the same
  handler.

The window is `min(image, work area)` in each axis, capped at 1600x1200. The
work area is `SPI_GETWORKAREA`; the primary screen metrics are the fallback.

## Decode policy

- Dispatch uses `std_image.sniff` magic; the six supported decoders are
  `std_png`, `std_jpeg`, `std_gif`, `std_bmp` (reader), `std_tga`, and
  `std_pnm`.
- After sniff and before decode, the app prints `Opening <FORMAT> image...`
  with the uppercase sniffed format (`PNG`, `JPEG`, `GIF`, `BMP`, `TGA`, `PNM`),
  or `Opening image...` when the format is unknown.
- Decode cap is `max_pixels = 2_000_000`. `TooLarge` prints
  `image too large`.
- Encoded source cap is 10,000,000 B. The source is opened and stat'ed before
  allocation; a larger file prints `image too large` without being read.
- Allocator failure (a null `gpaAlloc`, decoder `OutOfMemory`, or fit
  `OutOfMemory`) prints `out of memory`.
- WebP/AVIF/HEIC/JPEG XL magic prints exactly
  `unsupported format; convert to PNG/JPEG/GIF/BMP/TGA/PNM`.
- Decoder `Unsupported` features (Adam7 interlaced PNG, progressive JPEG, and
  other non-basic variants) print exactly
  `unsupported image feature; convert to a basic non-interlaced PNG, JPEG, or BMP`.
  Convert such files outside the app; z98view does not convert them.
- Unknown magic or undecodable/truncated data prints exactly
  `unreadable image`.
- Animated GIF uses the first frame only (stdlib decoder policy).

## Memory budget

- Live image-pipeline budget: **24,000,000 B**. That is the encoded source
  (`source` <=10,000,000 B) plus the decoded RGBA `image` (8,000,000 B) plus
  the JPEG decode `scratch` (<=6,000,000 B) or the `--fit` compose arena
  (8,000,000 B) plus fit `scratch` (8,000,000 B).
- The three stages are GPA-backed (`std.gpa.gpaConfigTarget64`,
  `gpaAlloc`/`gpaFree`). The `source` arena and decode `scratch` are freed
  after decode, before the compose arena is allocated; fit `scratch` is freed
  after `fitCrop`. There is no 40 MiB static BSS.
- The budget excludes the existing `std_gfx_px` 565 surface (<=3.84 MB at
  1600x1200), the stack, and code.
- Formats/options that fit: PNG, baseline JPEG, GIF (first frame), uncompressed
  `BI_RGB` BMP, TGA, and binary P5/P6 PNM with maxval <=255, in default
  (top-left `min(image, work area)` crop), `--fit` (letterbox), and `--save`
  (24-bit BMP) modes, all at the 2,000,000-pixel / 10,000,000 B caps. 1600x1200
  is 1,920,000 pixels.

## Save format

`--save` always emits a 24-bit `BI_RGB` bottom-up BMP with a 40-byte
`BITMAPINFOHEADER`, row stride `((width * 24 + 31) / 32) * 4`, and header
offset 54. Rows are written from the bottom of the visible image upward.

## Build and focused tier

```sh
ZIG=/tmp/p5m3_std/zig1_5_clean OUT=/tmp/p5m3_view \
  sh examples/z98/z98view/tests/tier_view.sh
```

Expected: `TIER_VIEW PASS`.

The tier cross-builds the no-CRT executable with
`DUMP_TARGET=-osw EXTRA_LIBS="-luser32 -lgdi32 -lshell32 -ladvapi32"`, runs it
under an isolated Wine prefix and Xvfb 1024x768, copies the six committed tiny
fixtures from `tests/fixtures/`, asserts each saved BMP header/dimensions, the
`Opening <FORMAT> image...` line, and the `--esc-test` exit, and checks the exact
unsupported/unreadable messages. It also checks a committed interlaced (Adam7)
PNG fixture for the exact unsupported-image-feature message, a 2,000,001-pixel
BMP and a >10,000,000 B source for `image too large`, and builds/runs the native
`tests/budget_test.zig` fit-budget case (scratch <=8,000,000 B, live
<=24,000,000 B). The fixtures were generated once with ImageMagick (`-strip`,
8x8 gradient; `PNG24`, `JPEG`, `BMP3`, `GIF`, uncompressed `TGA`, 8-bit `PPM`,
and an Adam7-interlaced `PNG`) and committed as bytes; the tier does not
download or regenerate corpora. Codec pixel identity is owned by the stdlib
KATs; Wine pixels are evidence only.

Real Win98 is the operator gate. See [`WIN98.md`](WIN98.md).
