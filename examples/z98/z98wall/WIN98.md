> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# z98wall on Windows 98/ME

`z98wall.exe` is a single no-CRT PE32 executable. It imports KERNEL32, USER32,
GDI32, SHELL32, and ADVAPI32. There is no MSVCRT dependency and no installer
state.

## Running on Win9x

Run from the directory that should receive `wall.bmp`; no wrapper uses `%~dp0`
or `cd /d`:

```text
z98wall.exe --once
z98wall.exe --once C:\PICS\IMG.JPG
z98wall.exe --ingest COLLECT\INBOX\PHOTO.JPG
```

No-arg `--once` is the worker entry point: it performs one configured
folder/collection/fetch tick and exits. `--once IMAGE` is a local override.
`--ingest FILE` is the P5-M4C photo-ingest worker: it validates/stat's the file,
rejects WebP and oversized (>10,000,000 B) originals into
`COLLECT\INBOX\REJECT`, dedupes by CRC-32, decodes/composes/sets the wallpaper
through the unchanged 24,000,000 B image pipeline (JPEG EXIF orientation
applied), moves the accepted original into `COLLECT` as `IMGnnn.EXT`, and
updates `MANIFEST.INI`. `--resident` runs one synchronous self-test tick only.
Use 8.3-safe paths (`C:\PICS\IMG1.JPG`) on a stock Win98 shell. `wall.bmp` is
written in the current directory and its absolute path is passed to
`std_shell.setWallpaper`.

Optional ingest notifications use `wall.ini` `ntfy_topic=` and POST over the
shared TLS helper to `https://ntfy.sh/<topic>`; the hook is off when unset and
is never plaintext.

## Wallpaper policy

- Composition uses **FILL** (cover, center-crop) so the BMP is exactly the
  primary screen size (`GetSystemMetrics(SM_CXSCREEN/SM_CYSCREEN)`); Windows
  never stretches it.
- `std_shell.setWallpaper` calls
  `SystemParametersInfoA(SPI_SETDESKWALLPAPER, 0, path,
  SPIF_UPDATEINIFILE | SPIF_SENDWININICHANGE)` and writes
  `HKCU\Control Panel\Desktop` `TileWallpaper=0`, `WallpaperStyle=0`.
- Calendar overlay: `std_image.drawText8x16`, scale 1x at width `<=800` and 2x
  above, margin `max(8, width/64)`. The date is the **local** PC date from
  `GetLocalTime` (no compile-time date), drawn top-right as an uppercase
  month/year title, `S M T W T F S` header, and a 7x6 grid of
  `20*scale` x `18*scale` cells. Today gets a filled white disc (`r=9*scale`)
  with the day number transparent. `wall.ini` `credit=` adds an optional
  right-aligned line under the calendar; the default is empty.
- `--once` runs one configured tick and exits; `--once IMAGE` remains the local
  override; `--resident` is a synchronous self-test tick only. Production
  z98res hosting/timers are a separate process (later task).

## Memory and limits

- Encoded source cap: 10,000,000 B. The file is stat'ed before allocation; a
  larger file is skipped and the previous wallpaper stays.
- Decoder cap: 2,000,000 pixels (1600x1200 is 1,920,000). `TooLarge` skips the
  source and keeps the last wallpaper.
- Live image-pipeline budget: **24,000,000 B** = encoded source
  (`<=10,000,000 B`) + decoded image (8,000,000 B) + JPEG decode scratch
  (`<=6,000,000 B`), then per image compose arena (8,000,000 B) + fit scratch
  (8,000,000 B). Source and decode scratch are freed before compose; fit scratch
  is freed after compose; the decoded image and compose arena are freed after the
  BMP is streamed. There is no 40 MiB static BSS.
- The `8,000,000 B` fit scratch covers 1600x1200 and common 2,000,000-pixel
  fits. A 2000x1000 source fitted to 1600x1200 needs a ~9.6 MB horizontal
  intermediate and returns `out of memory`; a near-cap 4:4:4 JPEG can exceed
  the `6,000,000 B` decode scratch. These are documented limits, not crashes:
  `setWallpaper` is not called on failure, so the previous wallpaper remains.
- Known boundary: the `8,000,000 B` decoded-image stage holds the RGBA output
  **plus** the PNG row-downscale `vsum` accumulator (`dst_w * 4 * 8 B`), so an
  exact 2,000,000-pixel PNG output can exceed the stage and report
  `out of memory`. Use <=1600x1200 targets; those leave enough headroom.
- The BMP is streamed one row at a time (row buffer `<=4800 B` at 1600 wide), so
  the source, screen image, and BMP never coexist.
- The 64 KiB folder scan store, 4200 B absolute-path buffer, 4800 B BMP row
  buffer, and `Manifest` values are GPA-backed; the 5760 B calendar snapshot is
  compose-arena-backed. No local array exceeds 4 KB, and one cleanup helper
  calls `gpaDeinit` on success and every error path.
- Unsupported or unreadable sources are skipped with the reason; allocation,
  BMP-write, and SPI/registry failures exit non-zero.
- Interlaced (Adam7) PNG is unsupported for wallpaper sources: it is skipped and
  the last wallpaper is kept. Convert it to a non-interlaced PNG outside the app;
  z98wall never rewrites or converts source files.
- `--save`-style alternate outputs are not provided; `wall.bmp` is the only
  output.

## Verification on hardware

Wine/Xvfb behavior is evidence only. The operator gate on real Win98 checks:

1. `z98wall.exe --once IMG.JPG` writes `WALL.BMP` at the exact screen size and
   the desktop shows it centered/untiled with no Windows stretching.
2. The top-right calendar shows the local date with the expected 1x/2x scale for
   the installed resolution, today's disc, and any configured `credit=` line.
3. A >10,000,000 B or >2,000,000-pixel input leaves the previous wallpaper in
   place and logs the skip reason.
4. `HKCU\Control Panel\Desktop` shows `TileWallpaper=0` and `WallpaperStyle=0`
   after a successful run.
5. A read-only output directory reports the BMP-write failure without changing
   the wallpaper.
6. `z98wall.exe --ingest COLLECT\INBOX\PHOTO.JPG` adds the slot to
   `COLLECT\MANIFEST.INI`, moves the original to `COLLECT\IMGnnn.JPG`, and sets
   the wallpaper; a duplicate CRC, WebP, or >10,000,000 B file moves to
   `COLLECT\INBOX\REJECT`; an EXIF orientation-6 JPEG is rotated correctly; an
   optional `ntfy_topic=` notification arrives over TLS.
