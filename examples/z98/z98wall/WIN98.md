# z98wall on Windows 98/ME

`z98wall.exe` is a single no-CRT PE32 executable. It imports KERNEL32, USER32,
GDI32, SHELL32, and ADVAPI32. There is no MSVCRT dependency and no installer
state.

## Running on Win9x

Run from the directory that should receive `wall.bmp`; no wrapper uses `%~dp0`
or `cd /d`:

```text
z98wall.exe --once C:\PICS\IMG.JPG
```

Use 8.3-safe paths (`C:\PICS\IMG1.JPG`) on a stock Win98 shell. `wall.bmp` is
written in the current directory and its absolute path is passed to
`std_shell.setWallpaper`.

## Wallpaper policy

- Composition uses **FILL** (cover, center-crop) so the BMP is exactly the
  primary screen size (`GetSystemMetrics(SM_CXSCREEN/SM_CYSCREEN)`); Windows
  never stretches it.
- `std_shell.setWallpaper` calls
  `SystemParametersInfoA(SPI_SETDESKWALLPAPER, 0, path,
  SPIF_UPDATEINIFILE | SPIF_SENDWININICHANGE)` and writes
  `HKCU\Control Panel\Desktop` `TileWallpaper=0`, `WallpaperStyle=0`.
- Watermark: `std_image.drawText8x16`, scale 1x at width `<=800` and 2x above,
  margin `max(8, width/64)`, two-line bottom-left block with a `2*scale` gap.
  Task 13 uses the compile-time strings `DATE = "1998-06-25"` and
  `CREDIT = "Z98 P5-M3"`.
- `--once` exits after one image. There is no resident/timer behavior yet; that
  is a later task. `--folder`/config source selection is not present in
  Task 13 but `--once IMAGE` remains the local override.

## Memory and limits

- Encoded source cap: 10,000,000 B. The file is stat'ed before allocation; a
  larger file is skipped and the previous wallpaper stays.
- Decoder cap: 2,000,000 pixels (1600x1200 is 1,920,000). `TooLarge` skips the
  source and keeps the last wallpaper.
- Live image-pipeline budget: **24,000,000 B** = encoded source
  (`<=10,000,000 B`) + decoded image (8,000,000 B) + JPEG decode scratch
  (`<=6,000,000 B`), then per image compose arena (8,000,000 B) + fit scratch
  (8,000,000 B). Source and decode scratch are freed before compose; fit scratch
  is freed after fit; the decoded image and compose arena are freed after the
  BMP is streamed. There is no 40 MiB static BSS.
- The `8,000,000 B` fit scratch covers 1600x1200 and common 2,000,000-pixel
  fits. A 2000x1000 source fitted to 1600x1200 needs a ~9.6 MB horizontal
  intermediate and returns `out of memory`; a near-cap 4:4:4 JPEG can exceed
  the `6,000,000 B` decode scratch. These are documented limits, not crashes:
  `setWallpaper` is not called on failure, so the previous wallpaper remains.
- The BMP is streamed one row at a time (row buffer `<=4800 B` at 1600 wide), so
  the source, screen image, and BMP never coexist.
- Unsupported or unreadable sources are skipped with the reason; allocation,
  BMP-write, and SPI/registry failures exit non-zero.
- `--save`-style alternate outputs are not provided; `wall.bmp` is the only
  output.

## Verification on hardware

Wine/Xvfb behavior is evidence only. The operator gate on real Win98 checks:

1. `z98wall.exe --once IMG.JPG` writes `WALL.BMP` at the exact screen size and
   the desktop shows it centered/untiled with no Windows stretching.
2. The watermark date/credit block is visible at the bottom-left with the
   expected 1x/2x scale for the installed resolution.
3. A >10,000,000 B or >2,000,000-pixel input leaves the previous wallpaper in
   place and logs the skip reason.
4. `HKCU\Control Panel\Desktop` shows `TileWallpaper=0` and `WallpaperStyle=0`
   after a successful run.
5. A read-only output directory reports the BMP-write failure without changing
   the wallpaper.
