> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# z98view — minimal image viewer

`z98view.exe` opens a PNG, JPEG, GIF, BMP, TGA, or PNM image, fits it into a
window sized to the image clipped to the desktop work area, presents it through
the shared `std_gfx_px` RGB32 pixel surface/presenter (nearest scaled present,
explicit damage, presenter info/stats, restore full repaint), and exits on Esc
(or window close). It is a no-CRT Win9x PE32 tool. Zoom, tray, and timers are
intentionally absent.

## Usage

```text
z98view.exe image.png
z98view.exe image.jpg --fit
z98view.exe image.png --save out.bmp
z98view.exe image.png --save out.bmp --esc-test
z98view.exe image.png --restore-test
```

- `--fit` — scale the image (preserving aspect) into the window with
  opaque-black letterbox bars.
- `--save PATH` — write the visible image as a bottom-up 24-bit BMP before the
  window is shown. Without `--fit`, the visible image is the top-left
  `min(image, work area)` crop when the decoded image covers the window; when a
  scaled decode is smaller than the window target (for example a 4000x2000
  JPEG at 1/4), the compose step fills the window with `FILL` (centred fill and
  crop) so there are no bars. `--fit` always letterboxes with `FIT`.
- `--esc-test` — documented self-test hook. After open/fit/present it feeds one
  synthetic Esc through the same event handler the window pump uses, prints
  `z98view: esc-test ok`, and exits `0`. Real keyboard Esc still uses the same
  handler.
- `--restore-test` — test hook. During a pump wait it arms a pixel-surface loss
  via `gfxPxTestRestore`; the restore probe must restore the surface and force a
  full repaint (`presents=2`, `forced_presents=1`), then it prints
  `z98view: restore-test ok` and exits `0`.

The window is `min(image, work area)` in each axis, capped at 1600x1200. The
work area is `SPI_GETWORKAREA`; the primary screen metrics are the fallback. A
zero/tiny work area (below 64x64 on either axis) falls back to 640x480 and logs
`work area too small; using 640x480`.

`--work-area WxH` is the tier seam: it pins the window target without calling
`SPI_GETWORKAREA`, so the scaled-decode matrix can cover 640x480 through
1600x1200.

## Decode policy

- Dispatch uses `std_image.sniff` magic; the six supported decoders are
  `std_png`, `std_jpeg`, `std_gif`, `std_bmp` (reader), `std_tga`, and
  `std_pnm`.
- JPEG and PNG read the source dimensions first (`jpegDimensions`/
  `pngDimensions`) and decode at a scaled size; GIF/BMP/TGA/PNM keep a full
  decode. The chosen path is logged as `full`, `jpeg-scale=1/2` (also `1/4`,
  `1/8`), or `png-downscale=WxH`.
- JPEG searches `full, 1/2, 1/4, 1/8` in that order and picks the first scale
  whose output both covers the window target and fits `max_px = 2_000_000`. If
  none covers and fits, it picks the least reduction that fits (a 4000x3000
  JPEG is 1/4, not 1/8) and the compose pass upscales it. A candidate is also
  skipped when its compose intermediate would exceed the 8 MB fit scratch, so
  a 4000x2000 JPEG at 1600x1200 picks 1/4 (1/2 would need a 9.6 MB
  intermediate) rather than failing.
- PNG row-downscales to `min(target, source)` per axis when at least one axis
  shrinks and the destination fits `max_px`; a mixed-axis target lets the
  compose pass upscale the short axis.
- After sniff and before decode, the app prints `Opening <FORMAT> image...`
  with the uppercase sniffed format (`PNG`, `JPEG`, `GIF`, `BMP`, `TGA`, `PNM`),
  or `Opening image...` when the format is unknown.
- Decode cap is `max_pixels = 2_000_000` (the scaled output, not the source).
  `TooLarge` prints `image too large`.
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
  the JPEG decode `scratch` (<=6,000,000 B) or the compose arena
  (8,000,000 B) plus fit scratch (8,000,000 B). A scaled decode is smaller than
  the source, so the same caps hold: the decode phase is at most 10 MB source +
  8 MB scaled image + 6 MB JPEG scratch, and the compose phase is scaled image
  + 8 MB window + 8 MB fit scratch.
- The three stages are GPA-backed (`std.gpa.gpaConfigTarget64`,
  `gpaAlloc`/`gpaFree`). The `source` arena and decode `scratch` are freed
  after decode, before the compose arena is allocated; fit `scratch` is freed
  after `fitCrop`. There is no 40 MiB static BSS.
- The budget excludes the shared `std_gfx_px` RGB32 surface (<=7.68 MB at
  1600x1200), the stack, and code.
- Formats/options that fit: PNG, baseline JPEG, GIF (first frame), uncompressed
  `BI_RGB` BMP, TGA, and binary P5/P6 PNM with maxval <=255, in default
  (top-left crop, or `FILL` when a scaled decode is under-sized), `--fit`
  (letterbox), and `--save` (24-bit BMP) modes, all at the 2,000,000-pixel /
  10,000,000 B caps. 1600x1200 is 1,920,000 pixels.
- Known boundary: the `8,000,000 B` `image` arena holds the decoded RGBA output
  **plus** the PNG row-downscale `vsum` accumulator (`dst_w * 4 * 8 B`), so an
  exact 2,000,000-pixel PNG output can exceed the arena and report
  `out of memory`. Use <=1600x1200 targets; those leave enough headroom.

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
`DUMP_TARGET=-osw EXTRA_CFLAGS="-O2" EXTRA_LIBS="-luser32 -lgdi32 -lshell32 -ladvapi32"`,
runs it under an isolated Wine prefix and Xvfb 1024x768, copies the six
committed tiny fixtures from `tests/fixtures/`, asserts each saved BMP
header/dimensions, the
`Opening <FORMAT> image...` line, the chosen `full` path, and the `--esc-test`
exit, and checks the exact unsupported/unreadable messages. It also checks a
committed interlaced (Adam7) PNG fixture for the exact unsupported-image-feature
message, a 2,000,001-pixel BMP and a >10,000,000 B source for `image too large`,
and runs the scaled-decode matrix over work areas 640x480..1600x1200: a
3000x2000 JPEG logs `jpeg-scale=1/2`, a 4000x3000 JPEG logs `jpeg-scale=1/4`
and compose-upscales, a 4000x2000 JPEG at 1600x1200 skips 1/2 (its compose
intermediate would be 9.6 MB) and logs `jpeg-scale=1/4`, a 1000x800 PNG logs
`png-downscale=WxH` while the window clips it (and `full` once it does not), a
1601x600 PNG uses `min(target, source)` per axis, a >2,000,000-pixel PNG
streams through `png-downscale=1600x1200`, and a zero/tiny work area falls back
to 640x480 with a logged reason. With `PRESENT_HARDWARE=win98-p4-dd7`, it also
validates headless legacy/shared and windowed shared `--present-bench`
schema-v2 `pixel_pan`/`pixel_scale` rows with pinned `--verify` hashes,
preserved hardware ids, and presenter reporting. A windowed
`--restore-test` run arms a surface loss during pump waiting and asserts the
shared restore probe restores the surface and forces a full repaint. Finally it builds/runs
the native `tests/budget_test.zig` full and scaled fit-budget cases
(scratch <=8,000,000 B, live <=24,000,000 B) plus the pure shared pixel
presenter info/stats/damage contract. The tiny fixtures were generated once with ImageMagick
(`-strip`, 8x8 gradient; `PNG24`, `JPEG`, `BMP3`, `GIF`, uncompressed `TGA`,
8-bit `PPM`, and an Adam7-interlaced `PNG`); the scaled fixtures are committed
3000x2000/4000x3000/4000x2000 gradient JPEGs and 1000x800/1601x600/1601x1250
(>2M) 8-bit PNGs. The tier does not download or regenerate corpora. Codec pixel
identity is owned by the stdlib KATs; Wine pixels are evidence only.

Real Win98 is the operator gate. See [`WIN98.md`](WIN98.md).
