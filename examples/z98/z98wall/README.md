> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# z98wall — Win98 wallpaper composer/setter

`z98wall.exe` reads a local image, fits it to the actual screen size, stamps a
top-right calendar for the PC's local date (plus an optional `credit=` line),
writes an exactly screen-sized 24-bit BMP, and sets it as the Win98 wallpaper.
It is a no-CRT Win9x PE32 tool. No-arg `--once` is the worker entry point: it
runs exactly one configured rotation/fetch tick and exits. `--once IMAGE` stays
a local override; `--resident` is only a synchronous self-test tick.

## Usage

```text
z98wall.exe --once
z98wall.exe --once C:\PICS\IMG.JPG
z98wall.exe --ingest COLLECT\INBOX\PHOTO.JPG
```

- `--once` (no image) — worker entry point. Load `wall.ini`, perform one
  configured folder/collection/fetch tick, write `wall.bmp` in the current
  directory if an image is chosen, set the wallpaper, and exit.
- `--once IMAGE` — local override: open/stat `IMAGE`, decode it, compose, write
  `wall.bmp` in the current directory, set it as the wallpaper, and exit.
- `--ingest FILE` — one photo-ingest worker run spawned by the z98res 5 s
  inbox poll. `FILE` is validated, stat'ed against the 10,000,000 B source
  stage, sniffed as PNG/JPEG/GIF/BMP/TGA/PNM, CRC-deduped against
  `COLLECT\MANIFEST.INI`, decoded/composed/set through the same 24,000,000 B
  image pipeline (JPEG EXIF orientation is applied), moved into `COLLECT` as
  `IMGnnn.EXT`, and added to the manifest. WebP/unsupported, oversized,
  duplicate, and unreadable originals are moved to `COLLECT\INBOX\REJECT`.
  A move/manifest failure keeps the last wallpaper and exits non-zero so the
  resident can isolate the worker.
- A source larger than 10,000,000 B is skipped without being read; the current
  wallpaper is kept.
- Decode cap is `max_pixels = 2_000_000`. `TooLarge`, unsupported formats, and
  unreadable/truncated data are skipped; the current wallpaper is kept.
- Allocation, BMP-write, or SPI/registry failure prints the reason and exits
  non-zero.
- `wall.ini` can set `credit=` for the optional calendar credit line (default
  empty); a missing file keeps the defaults.
- `wall.ini` can set `ntfy_topic=` (topic characters `[-_A-Za-z0-9]`, <=64) to
  send an optional `https://ntfy.sh/<topic>` notification over the shared TLS
  helper after an accepted ingest. The hook is off when the key is empty and a
  send failure never undoes the collection add.

## Photo ingest

The z98res poll creates `COLLECT\INBOX`, `COLLECT\INBOX\WORK`, and
`COLLECT\INBOX\REJECT`. Each 5 s tick claims at most one inbox file into `WORK`
and spawns one detached `z98wall.exe --ingest <absolute WORK path>` worker; a
second tick while that worker runs only logs `ingest busy`. The worker derives
its collection from the absolute INBOX/WORK path, not from cwd. Accepted
originals move into `COLLECT`; rejected ones move into `COLLECT\INBOX\REJECT`
with a generic reason. Dedupe is by CRC-32 of the encoded original, so the same
bytes never occupy two manifest slots. The desktop changes only after the
collection move and manifest save succeed. The ingest worker keeps the same
10,000,000 B source stage, 8,000,000 B decoded image, and 6,000,000 B JPEG
scratch as `--once` (24,000,000 B image-pipeline budget); it does not impose an
8 MB cap.

## Composition policy

- **FILL** (cover/center-crop). The image is scaled to cover the screen and the
  overflow is cropped, so the saved BMP is exactly screen-sized and never relies
  on Windows stretching. `FIT` (letterbox) is the documented alternative but is
  not used for wallpaper.
- The output is a bottom-up 24-bit `BI_RGB` BMP with a 40-byte
  `BITMAPINFOHEADER`, header offset 54, and row stride
  `((width * 24 + 31) / 32) * 4`.

## Calendar overlay

- The date is the PC's **local** date from `GetLocalTime` (no compile-time date).
- Drawn with `std_image.drawText8x16`.
- Scale is **1x** for screen width `<= 800`, **2x** for width `> 800`.
- Margin is `max(8, width / 64)` (integer division); the grid is right-aligned
  at `width - margin`.
- The title is the uppercase month/year (for example `JUNE 1998`). The header is
  `S M T W T F S` (Sunday start), followed by a 7-column, 6-row grid of
  `20*scale` by `18*scale` cells with the correct first weekday and days
  `1..30/31`.
- Today's cell gets a filled white disc (`r = 9*scale`) with the day number
  transparent: the cell is snapshotted, the disc is drawn, then the glyph pixels
  are restored from the snapshot.
- `wall.ini` `credit=` adds an optional line under the calendar, right-aligned
  at the same scale. The default is empty. This replaces the old compile-time
  `DATE`/`CREDIT` strings.

## Memory budget

- Live image-pipeline budget: **24,000,000 B**.
- Three GPA-backed stage arenas (`std.gpa.gpaConfigTarget64`): encoded source
  `<=10,000,000 B`, decoded RGBA image `8,000,000 B`, JPEG decode scratch
  `<=6,000,000 B`. Per image the composer allocates an `8,000,000 B` compose
  arena and an `8,000,000 B` fit scratch.
- The source arena and JPEG scratch are freed after decode; the fit scratch is
  freed after compose; the decoded image and compose arena are freed after the
  BMP is streamed. The BMP is written one row at a time, so source + screen +
  BMP never coexist. There is no static 40 MiB BSS.
- Worker/scratch buffers that used to live on the stack are GPA/arena-backed:
  the 64 KiB folder scan store, the 4200 B absolute-path buffer, the 4800 B BMP
  row buffer, and `Manifest` values are allocated from the process GPA; the
  5760 B calendar cell snapshot comes from the compose arena. No local array is
  larger than 4 KB. One cleanup helper calls `gpaDeinit` on success and every
  error path, freeing all stages and releasing the worker.
- The budget excludes the stack and code; the wallpaper app has no
  `std_gfx_px` surface.
- 1600x1200 is 1,920,000 pixels (under the 2,000,000 cap); decoded + screen +
  one full-size fit intermediate is 3 x 7,680,000 = 23,040,000 B.
- The `8,000,000 B` fit scratch covers 1600x1200 and common 2,000,000-pixel
  fits. A 2000x1000 source fitted to 1600x1200 needs a ~9.6 MB horizontal
  intermediate and returns `out of memory`; a near-cap 4:4:4 JPEG can exceed
  the `6,000,000 B` decode scratch. These are documented limits, not crashes:
  `setWallpaper` is not called on failure, so the previous wallpaper remains.
- Known boundary: the `8,000,000 B` decoded-image stage holds the RGBA output
  **plus** the PNG row-downscale `vsum` accumulator (`dst_w * 4 * 8 B`), so an
  exact 2,000,000-pixel PNG output can exceed the stage and report
  `out of memory`. Use <=1600x1200 targets; those leave enough headroom.

## Supported formats

PNG, baseline JPEG, GIF (first frame), uncompressed `BI_RGB` BMP, TGA, and
binary P5/P6 PNM with maxval <= 255, dispatched by `std_image.sniff` magic.
WebP/AVIF/HEIC/JPEG XL and unknown/truncated input are skipped with a logged
reason. Interlaced (Adam7) PNG is not supported: it is skipped and the last
wallpaper is kept. Convert an interlaced PNG to a non-interlaced one outside the
app; z98wall does not rewrite or convert source files.

## Build and focused tier

```sh
ZIG=/tmp/p5m3_std/zig1_5_clean OUT=/tmp/p5m3_wall \
  sh examples/z98/z98wall/tests/tier_wall.sh
```

Expected: `TIER_WALL PASS`.

The tier runs the native `tests/compose_test.zig` five-resolution gate
(640x480, 800x600, 1024x768, 1280x1024, 1600x1200): exact screen-sized BMP
headers, fixed-date calendar bounds/title/header/day cells/disc/credit policy,
and the 1600x1200 24,000,000 B stage budget. It then cross-builds the no-CRT
executable with
`DUMP_TARGET=-osw EXTRA_LIBS="-luser32 -lgdi32 -lshell32 -ladvapi32"`, runs
`--once wall.png` and no-arg `--once` under an isolated Wine prefix + Xvfb
1024x768, and checks a 1024x768 24-bit bottom-up `wall.bmp` plus the
`std_shell.setWallpaper` registry style (`TileWallpaper=0`,
`WallpaperStyle=0`). It also asserts the removed stack locals, `gpaDeinit`
cleanup, and a linked-PE `.bss` below 2 MiB. The committed 8x8
`tests/fixtures/wall.png` is generated once by a `std_pngenc` helper and
committed as bytes; it is not copied from another app. Wine pixels are evidence
only; real Win98 is the operator gate.

See [`WIN98.md`](WIN98.md).
