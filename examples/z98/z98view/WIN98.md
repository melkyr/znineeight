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

- Presentation goes through `std_gfx_px`. The DirectDraw primary path is tried
  first; the stdlib falls back to a banded GDI present (about 200 KiB buffer)
  when DD is unavailable.
- The window client is `min(image, work area)` per axis, capped at 1600x1200,
  using `SPI_GETWORKAREA` with primary screen metrics as the fallback.
- Images larger than the work area are shown as a top-left crop unless `--fit`
  is given; `--fit` letterboxes with opaque black bars.
- Esc or the window close box exits; there are no timers, tray icons, or
  resident hooks.

## Memory and limits

- Decoder cap: 2,000,000 pixels. Larger decodes print `image too large`.
- The app uses a single 40 MiB arena for the source bytes, decoded image, and
  optional fitted image; there is no hidden heap allocation in the codecs.
- Supported inputs are PNG, JPEG (baseline), GIF (first frame), uncompressed
  BI_RGB BMP, TGA, and binary P5/P6 PNM with maxval <= 255.
- WebP/AVIF/HEIC/JPEG XL are rejected with conversion guidance; unknown or
  truncated data prints `unreadable image`.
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
