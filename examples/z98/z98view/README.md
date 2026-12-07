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
- Decode cap is `max_pixels = 2_000_000`. `TooLarge` prints
  `image too large`.
- WebP/AVIF/HEIC/JPEG XL magic prints exactly
  `unsupported format; convert to PNG/JPEG/GIF/BMP/TGA/PNM`.
- Unknown magic or undecodable/truncated data prints exactly
  `unreadable image`.
- Animated GIF uses the first frame only (stdlib decoder policy).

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
fixtures from `tests/fixtures/`, asserts each saved BMP header/dimensions and
the `--esc-test` exit, and checks the exact unsupported/unreadable messages.
The fixtures were generated once with ImageMagick (`-strip`, 8x8 gradient;
`PNG24`, `JPEG`, `BMP3`, `GIF`, uncompressed `TGA`, 8-bit `PPM`) and committed
as bytes; the tier does not download or regenerate corpora. Codec pixel
identity is owned by the stdlib KATs; Wine pixels are evidence only.

Real Win98 is the operator gate. See [`WIN98.md`](WIN98.md).
