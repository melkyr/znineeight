> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# z98view on Windows 98/ME

`z98view.exe` is a single no-CRT PE32 executable. It imports KERNEL32, USER32,
GDI32, SHELL32, and ADVAPI32 (DDRAW is loaded dynamically by `std_gfx_px`).
There is no MSVCRT dependency and no installer state.

## Running on Win9x

Run the executable from its own directory; the wrapper/kit entry points must not
use `%~dp0` or `cd /d`, so keep `z98view.exe` beside its data and invoke it from
that directory:

```text
z98view.exe IMAGE.PNG
z98view.exe IMAGE.JPG --fit
z98view.exe IMAGE.BMP --save OUT.BMP
```

Use 8.3-safe paths (`C:\PICS\IMG1.PNG`) on a stock Win98 shell. `--save` writes
the file in the current directory unless a path is given.

## Display path

- Presentation goes through the shared `std_gfx_px` RGB32 surface/presenter
  (nearest scaled present, per-frame damage, presenter info/stats, restore
  full repaint). The DirectDraw primary path is tried first; the stdlib falls
  back to a banded GDI present (about 200 KiB buffer) when DD is unavailable.
- The window client is `min(image, work area)` per axis, capped at 1600x1200,
  using `SPI_GETWORKAREA` with primary screen metrics as the fallback. A
  zero/tiny work area (below 64x64) falls back to 640x480 and logs
  `work area too small; using 640x480`.
- JPEG and PNG read the source dimensions first and decode scaled: JPEG picks
  the first of full/1-2/1-4/1-8 that covers the window and fits 2,000,000
  pixels (else the least reduction that fits and compose-upscales), while PNG
  row-downscales to the window target. A JPEG scale whose compose intermediate
  would exceed the 8 MB fit scratch is skipped (a 4000x2000 JPEG at 1600x1200
  picks 1/4, not 1/2). The chosen path is logged as `full`,
  `jpeg-scale=1/2|1/4|1/8`, or `png-downscale=WxH`. GIF/BMP/TGA/PNM decode full.
- Images larger than the work area are shown as a top-left crop when the
  decoded image covers the window. When a scaled decode is smaller than the
  window target, the compose step fills the window with `FILL` (centred fill
  and crop) instead of leaving bars. `--fit` always letterboxes with opaque
  black bars (`FIT`).
- Esc or the window close box exits; there are no timers, tray icons, or
  resident hooks.

## Memory and limits

- Decoder cap: 2,000,000 pixels (1600x1200 is 1,920,000) on the scaled output,
  not the source. Larger decodes print `image too large`.
- Encoded source cap: 10,000,000 B. The file is stat'ed before allocation; a
  larger file prints `image too large` without being read.
- Live image-pipeline budget: 24,000,000 B = source (<=10,000,000 B) + decoded
  image (8,000,000 B) + JPEG scratch (<=6,000,000 B) or `--fit` compose
  (8,000,000 B) + fit scratch (8,000,000 B). The stages are GPA-backed
  (`std.gpa`), the source and decode scratch are released before the compose
  arena is allocated, and there is no 40 MiB static BSS.
- The 24,000,000 B budget excludes the shared `std_gfx_px` RGB32 surface
  (<=7.68 MB at 1600x1200), the stack, and code.
- Allocator failure prints `out of memory`.
- Known boundary: the `8,000,000 B` decoded-image stage holds the RGBA output
  **plus** the PNG row-downscale `vsum` accumulator (`dst_w * 4 * 8 B`), so an
  exact 2,000,000-pixel PNG output can exceed the stage and print
  `out of memory`. Use <=1600x1200 targets; those leave enough headroom.
- Supported inputs are PNG, JPEG (baseline), GIF (first frame), uncompressed
  BI_RGB BMP, TGA, and binary P5/P6 PNM with maxval <= 255, in default
  (top-left crop, or `FILL` when a scaled decode is under-sized), `--fit`
  (letterbox), and `--save` (24-bit BMP) modes.
- WebP/AVIF/HEIC/JPEG XL are rejected with conversion guidance; unknown or
  truncated data prints `unreadable image`.
- Before decode, the app prints `Opening <FORMAT> image...` (uppercase sniffed
  format) or `Opening image...` when the format is unknown.
- Adam7 interlaced PNG and other decoder `Unsupported` features (for example
  progressive JPEG) print
  `unsupported image feature; convert to a basic non-interlaced PNG, JPEG, or BMP`.
  Convert the file outside the app; z98view does not convert it.
- `--save` always writes a 24-bit bottom-up BMP.

## Verification on hardware

Wine/Xvfb behavior is evidence only. The operator gate on real Win98 checks:

1. `z98view.exe IMG.PNG` opens a correctly sized window and closes on Esc.
2. `z98view.exe IMG.JPG --fit` letterboxes the image without stretching.
3. `z98view.exe IMG.PNG --save OUT.BMP` writes a 24-bit BMP that opens in
   Paint and reports the expected width/height.
4. A DD-less configuration still shows the image through the GDI fallback.
5. A corrupt/truncated file reports `unreadable image` and exits without
   leaving a window behind.
