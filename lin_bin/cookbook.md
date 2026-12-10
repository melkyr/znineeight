# Win98 test cookbook

This folder contains the P5-M4A/M4B app source kit only (seed v170).

UnderSanded is not here. It was already tested and has been removed to keep
this folder clean.

## What is in this folder

- `p5m4_kit/` — z98view, z98wall, z98res, z98drop, z98tls, tls_demo, and
  z98zip (optional)
- `README.md` — short folder note

There are no zip files and no prebuilt EXEs.

## Build once per DOS window

1. Copy the whole `p5m4_kit` folder to the Win98 machine, for example:
   ```bat
   C:\P5KIT
   ```
2. Open a DOS window.
3. Load OpenWatcom:
   ```bat
   C:\WATCOM\OWSETENV.BAT
   ```
4. Change into the app folder BEFORE running a wrapper:
   ```bat
   cd C:\P5KIT\z98view
   ```
5. Run the wrapper for the shape you want:
   ```bat
   z98view_owc_crt.bat
   ```
   or the no-CRT shape:
   ```bat
   z98view_owc_nocrt.bat
   ```
6. The wrapper writes its log under `logs\` in the same folder. The output EXE
   is named after the app, for example `z98view.exe`.

The wrappers do not change directory and do not use `%~dp0`. If a wrapper prints
`c_exit.c not found`, you are in the wrong folder: `cd` into the app folder and
run it again.

The `build_owc_*`, `build_mingw_*`, and `build_target_*` files are compiler
output. Run the named wrappers, not those.

### Other toolchains

- MinGW (from POSIX sh/MSYS/Wine): `cd` into the app folder, then
  `sh z98view_mingw_crt.sh` (or `_nocrt`).
- MSVC (fresh `cmd.exe` + `VCVARS32.BAT`): `cd` into the app folder, then
  `z98view_msvc_crt.bat` (or `_nocrt`).

If a build fails, send:
- the wrapper log under `logs\`
- any `logs\*_00.txt` and `logs\*_<tu>.err` files
- the exact last 20 lines from the DOS window

## z98view — view an image

Folder: `C:\P5KIT\z98view`

Build:
```bat
cd C:\P5KIT\z98view
z98view_owc_crt.bat
```

Open an image:
```bat
z98view.exe IMAGE.PNG
```

Fit a large image into the window:
```bat
z98view.exe IMAGE.JPG --fit
```

Save the visible image as a BMP:
```bat
z98view.exe IMAGE.PNG --save OUT.BMP
```

Self-test hook:
```bat
z98view.exe IMAGE.PNG --esc-test
```

What to expect:
- The window is `min(image, work area)` per axis, capped at 1600x1200.
- JPEG/PNG read dimensions first and decode scaled (`full`,
  `jpeg-scale=1/2|1/4|1/8`, or `png-downscale=WxH`) to the window target; the
  capped output stays at or below 2,000,000 pixels. GIF/BMP/TGA/PNM decode full.
- Esc or the close box exits.
- `--fit` letterboxes with black bars; without it, a too-large image is a
  top-left crop.
- `--save` writes a 24-bit bottom-up BMP that opens in Paint.
- Before decode, the app prints `Opening <FORMAT> image...` (uppercase PNG,
  JPEG, GIF, BMP, TGA, PNM) or `Opening image...` for an unknown format.
- Supported: PNG, JPEG, GIF (first frame), uncompressed BMP, TGA, PNM.
- WebP/AVIF/HEIC/JPEG XL print the conversion message; unknown or corrupt input
  prints `unreadable image`.
- Adam7 interlaced PNG is unsupported and prints
  `unsupported image feature; convert to a basic non-interlaced PNG, JPEG, or BMP`
  (the same message covers other decoder `Unsupported` features such as
  progressive JPEG). Convert the file outside the app; z98view does not convert
  it.
- Use 8.3-safe paths such as `C:\PICS\IMG1.PNG`.
- Real Win98 window pixels are **PENDING**; Wine/Xvfb is evidence only.

## z98wall — set a wallpaper

Folder: `C:\P5KIT\z98wall`

Build:
```bat
cd C:\P5KIT\z98wall
z98wall_owc_crt.bat
```

Use one local image:
```bat
z98wall.exe --once C:\PICS\IMG.JPG
```

Use a folder override:
```bat
z98wall.exe --folder C:\PICS
```

Use the config file (default mode, collection, or fetch):
```bat
copy wall.ini.sample wall.ini
notepad wall.ini
```

Set at least:
```ini
mode=folder
folder=C:\PICS
collection=COLLECT
keep=5
source=static
api_key=DEMO_KEY
credit=
```

`mode` is `folder`, `collection`, or `fetch`. With no option, z98wall uses the
`wall.ini` mode. `credit=` is the optional calendar credit line under the
top-right calendar; leave it empty for no credit line. `--resident` is only a
self-test tick; the production host is z98res, which spawns no-arg
`z98wall.exe --once` at startup and every 6 hours:
```bat
z98wall.exe --resident
```

What to expect:
- `--once` writes `wall.bmp` in the current directory, exactly the screen size,
  then sets it as the wallpaper.
- The image is scaled to FILL (cover/center-crop); Windows does not stretch it.
- JPEG/PNG wallpaper sources read dimensions first and decode scaled
  (`jpeg-scale=1/2|1/4|1/8` or `png-downscale=WxH`) to the screen target, with
  the chosen path in the log. The output cap stays 2,000,000 pixels and the
  live image budget stays 24,000,000 B.
- The top-right calendar uses the PC's local date: uppercase month/year title,
  `S M T W T F S` header, 7x6 day grid, and a white disc on today. Scale is 1x
  at width <= 800 and 2x above; the margin is `max(8, width/64)`.
- An optional `credit=` line sits under the calendar, right-aligned at the same
  scale. The default is empty.
- Interlaced (Adam7) PNG is unsupported; it is skipped and the previous
  wallpaper stays. Convert it outside the app; z98wall does not convert files.
- `HKCU\Control Panel\Desktop` shows `TileWallpaper=0` and `WallpaperStyle=0`
  after a successful set.
- A >10,000,000 B or >2,000,000-pixel source is skipped; the previous wallpaper
  stays.
- The z98wall wrappers link WSOCK32 (the HTTPS fetch path pulls `std_net`) and
  GDI32 (window/DIB paths). z98res and z98drop link both too; z98view links
  GDI32 but not WSOCK32; z98tls and tls_demo link WSOCK32 only (KERNEL32 +
  WSOCK32 imports); z98zip links neither.

### 1024x768 wallpaper check

Set the desktop to 1024x768, then:
```bat
z98wall.exe --once C:\PICS\IMG.JPG
```
- `wall.bmp` is exactly 1024x768, 24-bit, bottom-up.
- The image fills the screen with no Windows stretching (`TileWallpaper=0`,
  `WallpaperStyle=0`).
- The top-right calendar is 2x because the width is above 800; today's day
  number is transparent through a white disc.

### Resolution matrix

Repeat `--once` at each resolution the adapter reports; the BMP header must
match the screen exactly and the desktop must be centred/untiled:

| Resolution | Calendar scale |
|:--|:--|
| 640x480 | 1x |
| 800x600 | 1x |
| 1024x768 | 2x |
| 1280x1024 | 2x |
| 1600x1200 | 2x |

1600x1200 is 1,920,000 pixels (under the 2,000,000 cap) and uses the full
24,000,000 B compose budget. Record `out of memory` at larger sizes as the
documented limit, not a crash; the previous wallpaper stays.

### Offline cache and fetch

- `mode=collection` reads `COLLECT\MANIFEST.INI` and rotates the cached slots;
  it needs no network. A missing/corrupt manifest prints `manifest unreadable`;
  no usable slot prints `collection empty`. Both keep the last wallpaper.
- `mode=fetch` does one HTTPS manifest fetch, then downloads the selected image
  (<=10,000,000 B) into `COLLECT` and stores its CRC in `MANIFEST.INI`. A 304
  keeps the current wallpaper.
- Offline or TLS/DNS failure prints `fetch failed; keeping last wallpaper`; the
  desktop is untouched. A non-HTTPS or `static` URL with no `manifest_url`
  prints `fetch unsupported`.
- `--resident` repeats collection/fetch work hourly through the resident task.
- Fetch needs a valid wall clock (`std_time_sync`); on a dead-CMOS machine run
  `z98time --ensure` first.
- Real Win98 results are **PENDING**; Wine/Xvfb is evidence only.

## z98res — resident tray hub

Folder: `C:\P5KIT\z98res`

Build:
```bat
cd C:\P5KIT\z98res
z98res_owc_nocrt.bat
```

Copy `resident.ini.sample` to `resident.ini`, then run:
```bat
z98res.exe
z98res.exe --install
z98res.exe --uninstall
z98res.exe --self-test
```

What to expect:
- `z98res.exe` runs the resident tray loop and its own drop listener.
- `[menu.0]` spawns no-arg `z98wall.exe --once` with cwd = exe dir and a 120 s
  bounded wait; it runs at startup and every 6 hours.
- `[menu.1]` opens the in-process drop QR window and never starts `z98drop`.
- `[menu.2]` picks a LAN address and persists `lan_ip=` under `[resident]`.
- `--self-test` runs 100 ticks and the 53/54 QR vectors, writes `qr.bmp`, and
  starts no listener.
- Real Win98 tray/menu, QR scan, Run-key reboot, 6-hour timer, LAN picker, and
  shutdown flush are **PENDING**; Wine/Xvfb is evidence only.

## z98drop — foreground LAN upload/download

Folder: `C:\P5KIT\z98drop`

Build:
```bat
cd C:\P5KIT\z98drop
z98drop_owc_nocrt.bat
```

Run the foreground listener or the standalone QR window:
```bat
z98drop.exe
z98drop.exe --qr
```

What to expect:
- Default mode listens on port 8080 (or `[drop] port`) and logs to `drop.log`.
- `--qr` opens a real resident window for `http://HOST:PORT/?t=TOKEN`; a URL
  over 53 bytes, or a failed window open, logs the reason and writes
  `z98drop-qr.bmp`.
- Real Win98 networking, integrity, and throughput are **PENDING**;
  Wine/Xvfb is evidence only.

## z98tls — PQ TLS capability probe

Folder: `C:\P5KIT\z98tls`

Build:
```bat
cd C:\P5KIT\z98tls
z98tls_owc_nocrt.bat
```

Copy `tests\fixtures\ca_store.bin` beside `z98tls.exe` (8.3-safe name, e.g.
`CA_STORE.BIN`), then probe one host:
```bat
z98tls.exe --probe example.com --store CA_STORE.BIN --clock <unix>
z98tls.exe --probe example.com --store CA_STORE.BIN --json
```

What to expect:
- One handshake with `offer_pq=true`; output is four lines:
  `version=TLS1.3|TLS1.2`, `group=x25519mlkem768|secp256r1mlkem768|classical`,
  `cert_sig=<scheme>`, `fallback=true|false`.
- `group=classical` with `fallback=true` means the PQ offer fell back to a
  classical group; a hybrid group means `fallback=false`.
- `--json` prints one fixed line
  `{"version":"...","group":"...","cert_sig":"...","fallback":...}`.
- `tests\fixtures\` holds test-only recorded server flights for
  `--replay --seed 305419896`; they are not live captures.
- Real Win98 PQ results are **PENDING**; Wine is evidence only.

## tls_demo — HTTPS GET/POST with PQ/AES-256 offers

Folder: `C:\P5KIT\tls_demo`

Build:
```bat
cd C:\P5KIT\tls_demo
tls_demo_owc_nocrt.bat
```

Copy `ca_store.bin` beside `tls_demo.exe`, then:
```bat
tls_demo.exe https://example.com/ ca_store.bin
tls_demo.exe --pq https://example.com/ ca_store.bin
tls_demo.exe --aes256 https://example.com/ ca_store.bin
tls_demo.exe --pq --aes256 https://example.com/ ca_store.bin
```

What to expect:
- Default behavior is unchanged: no extra TLS offers unless a flag is passed.
- `--pq` offers RFC 10024 hybrid groups/signatures; `--aes256` also offers
  `TLS_AES_256_GCM_SHA384`. Both default off and may be combined.
- After the `tls_demo ok ...` resource line, output includes
  `tls_group=classical|x25519mlkem768|secp256r1mlkem768` and
  `tls_fallback=true|false` (true only when `--pq` fell back to classical).
- No secrets or key material are printed.
- Real Win98 networking/TLS results are **PENDING**; Wine is evidence only.

## z98zip — optional ZIP list/extract

Folder: `C:\P5KIT\z98zip`

Build:
```bat
cd C:\P5KIT\z98zip
z98zip_owc_crt.bat
```

List an archive:
```bat
z98zip.exe list ARCHIVE.ZIP
```

Extract an archive:
```bat
z98zip.exe extract ARCHIVE.ZIP OUTDIR
```

What to expect:
- `list` prints one line per entry: name, method (`stored` or `deflate`),
  uncompressed bytes, compressed bytes.
- `extract` verifies CRC-32 and prints `z98zip: extracted N entries`.
- Entry names are flattened to 8.3 basenames.
- Unsafe names (`..`, `.`, absolute, drive/ADS) are rejected before anything is
  written.
- A CRC mismatch, ZIP64, encryption, or unknown method fails cleanly.
- z98zip is optional and not required for the M4A exit demo.

## If something fails

For every app, send these three things:
1. The app name.
2. The exact command you typed.
3. The wrapper log under `logs\` plus any `_00.txt` or `_<tu>.err` files, and
   the last 20 lines from the DOS window.

That is enough to diagnose the build without guessing.
