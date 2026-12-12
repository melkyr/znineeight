# Win98 test cookbook

This folder contains the P5 all-milestones test kit built with seed **v177**
(446 stdlib fixture dirs). It covers M1 through M4D in one folder.

UnderSanded is not in this kit. It is tested separately.

## What is in this folder

- `p5_all_kit/prebuilt/` — 17 ready-to-run no-CRT MinGW PE32 EXEs.
- `p5_all_kit/src/` — emitted C89 source plus every OWC/MinGW/MSVC wrapper.
- `p5_all_kit/manifest.txt` — app, milestone, source entry, EXE, and both dirs.
- `README.md` — short folder note.

The kit has no zip. `prebuilt/` holds the 17 MinGW no-CRT EXEs; `src/` is
source-only. OWC `logs\*_00.txt` and `logs\*_<tu>.err` files are build evidence,
not shippable artifacts.

The 17 apps are: z98time, qrtool, z98res, z98drop, z98shot, z98view, z98wall,
z98zip, z98tls, tls_demo, z98arch, z98sky, z98up, z98clip, z98gem, z98irc, and
z98print. The source tree has **102 app-specific wrappers**: 96 M4-style
`<app>_<toolchain>_<crt>.bat|sh` plus 6 z98time M2-style
`<app>_<toolchain>_console_<crt>.bat|sh`.

## Test a prebuilt program (fastest)

1. Copy the whole `p5_all_kit` folder to the Win98 machine, for example
   `C:\P5KIT`.
2. Open `prebuilt\<app>`, read its `README.txt`, then double-click the EXE.
3. Keep the EXE in its own folder; the sample `.ini`/`.bmp`/`.png` files live
   beside it.

Do not move an EXE to the desktop by itself. Run it from its app folder.

## Build once per DOS window

1. Copy the whole `p5_all_kit` folder to the Win98 machine, for example
   `C:\P5KIT`.
2. Open a DOS window.
3. Load OpenWatcom:
   ```bat
   C:\WATCOM\OWSETENV.BAT
   ```
4. Change into the source app folder BEFORE running a wrapper:
   ```bat
   cd C:\P5KIT\src\z98view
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

### Regenerate the kit (Linux host)

```sh
ZIG=/tmp/p5post_owc_ui/zig1_5_clean sh scripts/win32_cross/prepare_p5_all_kit.sh
```

The output is the git-ignored `lin_bin/p5_all_kit/`. The generator fails unless
it sees 17 apps, 17 prebuilt EXEs, and source-only trees.

### OWC limitations and exact operator test

Local evidence is the generated-C literal gate (no literal over 65535 or 4096
bytes across 1452 files), the shell-header order gate (10 headers), MinGW C89
compiles, and Wine/Xvfb tiers. `wcc386`/`wlink`, MSVC, real Win98, and live
services are not available here and remain **operator-only PENDING**.

Minimum OWC test after copying the kit:

```bat
cd C:\P5KIT\src\z98sky
z98sky_owc_nocrt.bat
z98sky.exe gemini://geminiprotocol.net/
cd C:\P5KIT\src\z98drop
z98drop_owc_nocrt.bat
z98drop.exe --qr
```

z98sky covers the chunked-literal path; z98drop covers the shell-header path.
A clean compile and a run with no startup `int3`/`03H` trap and no
`shellapi.h ... E1057` is the minimum pass. Then build the other 15 apps with
their `_owc_nocrt.bat` wrappers.

If a build fails, send:
- the wrapper log under `logs\`
- any `logs\*_00.txt` and `logs\*_<tu>.err` files
- the exact last 20 lines from the DOS window

## z98time — Win9x clock rescue

Folder: `C:\P5KIT\src\z98time` (source) or `C:\P5KIT\prebuilt\z98time`

Build:
```bat
cd C:\P5KIT\src\z98time
z98time_owc_console_nocrt.bat
```

```bat
z98time.exe --status
z98time.exe --ensure
z98time.exe --query
z98time.exe --set-manual 2026-12-12T00:00:00Z
```

What to expect:
- `--ensure` tries SNTP only when the clock is implausible, then writes a
  CRC-guarded `z98time.st`; it exits 0 only for `ready`.
- `--status` prints RTC time, last-good state, source, and validity without
  changing anything.
- `--query` prints the SNTP sample; `--set-manual` validates and writes a
  `source=manual` state.
- z98time uses the M2-style wrappers named
  `z98time_<toolchain>_console_<crt>`.
- Live SNTP and the real `SetSystemTime` host-clock set are **PENDING**.

## z98view — view an image

Folder: `C:\P5KIT\src\z98view`

Build:
```bat
cd C:\P5KIT\src\z98view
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

Folder: `C:\P5KIT\src\z98wall`

Build:
```bat
cd C:\P5KIT\src\z98wall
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
  GDI32 (window/DIB paths). z98res, z98drop, and z98clip link both too;
  z98arch, z98sky, z98up, z98tls, and tls_demo link WSOCK32 only (KERNEL32 +
  WSOCK32 imports); qrtool links USER32 + GDI32 but not WSOCK32; z98view links
  GDI32 but not WSOCK32; z98zip links neither.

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

Folder: `C:\P5KIT\src\z98res`

Build:
```bat
cd C:\P5KIT\src\z98res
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
- `[menu.3]`-`[menu.5]` launch the Internet Archive (`z98arch.exe`), Bluesky
  (`z98sky.exe`), and YouTube (`z98up.exe`) publish CLIs detached. The resident
  never stores their credentials; each tool owns its store and redaction. Set
  `args=<file>` in the menu section to publish a fixed file; the resident does
  not pick files.
- `[menu.6]` opens the configured ingest collection (`wall.ini`) in Explorer.
- `--self-test` runs 100 ticks and the 134/135 QR vectors, writes `qr.bmp`, and
  starts no listener.
- Real Win98 tray/menu, QR scan, Run-key reboot, 6-hour timer, LAN picker, and
  shutdown flush are **PENDING**; Wine/Xvfb is evidence only.

## z98drop — foreground LAN upload/download

Folder: `C:\P5KIT\src\z98drop`

Build:
```bat
cd C:\P5KIT\src\z98drop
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
  over 134 bytes, or a failed window open, logs the reason and writes
  `z98drop-qr.bmp`.
- Real Win98 networking, integrity, and throughput are **PENDING**;
  Wine/Xvfb is evidence only.

## z98arch — Internet Archive publish

Folder: `C:\P5KIT\src\z98arch`

Build:
```bat
cd C:\P5KIT\src\z98arch
z98arch_owc_nocrt.bat
```

Store the IA S3-like LOW key, then publish one image:
```bat
z98arch.exe --set-key <access>:<secret>
z98arch.exe C:\PICS\IMG.JPG
z98arch.exe --forget
```

What to expect:
- The image is streamed (never loaded whole) to
  `https://s3.us.archive.org/<identifier>/<filename>`.
- The identifier is deterministic ASCII:
  `z98-image-<yyyymmdd>-<crc32hex>`.
- `--set-key` stores the pair in `z98arch.cred` beside the executable (CRC +
  rollback); `--forget` removes it and its `.tp`/`.bk` siblings.
- The key is never printed, logged, or formatted into an error; crash
  backtraces are redacted.
- Non-images and files at/above 4 GiB are rejected before any PUT.
- Live archive.org acceptance is **PENDING**; recorded transport only.

## z98sky — Bluesky post

Folder: `C:\P5KIT\src\z98sky`

Build:
```bat
cd C:\P5KIT\src\z98sky
z98sky_owc_nocrt.bat
```

Store the app password, then post one image:
```bat
z98sky.exe --set-app-password <handle>:<password>
z98sky.exe C:\PICS\IMG.JPG
z98sky.exe --forget
```

What to expect:
- The image is fitted to a 1000 px long edge and encoded as a fixed-Huffman
  PNG blob; if it cannot fit 1,000,000 bytes after four downscales, it posts
  text only and prints `image: skipped (image too large)`.
- The app password lives in `z98sky.cred` (CRC + rollback); passwords and JWTs
  are never printed or logged; crash backtraces are redacted.
- The post URL prints as `post: <url>` and renders as `z98sky-qr.bmp`.
- A single `401` triggers one refreshSession and retry.
- Live bsky.social acceptance is **PENDING**.

## z98up — YouTube upload (P8)

Folder: `C:\P5KIT\src\z98up`

Build:
```bat
cd C:\P5KIT\src\z98up
z98up_owc_nocrt.bat
```

Configure the BYO OAuth client and upload a video:
```bat
z98up.exe --set-client <id>:<secret>
z98up.exe --paste-refresh-token <token>
z98up.exe --youtube C:\PICS\VIDEO.MP4
z98up.exe --forget
```

What to expect:
- Device authorization with `authorization_pending`/`slow_down` handling and a
  large user-code banner; the opened URL and a QR are printed.
- The upload uses 256 KiB Content-Range chunks and persists session progress so
  a restart resumes the same upload.
- Client id/secret, refresh token, and session state live beside the
  executable; tokens are never printed or logged; crash backtraces are
  redacted.
- An early bad file is rejected before any transport.
- Live YouTube acceptance and OAuth consent are **PENDING**.

## z98clip — clipboard handoff (P11)

Folder: `C:\P5KIT\src\z98clip`

Build:
```bat
cd C:\P5KIT\src\z98clip
z98clip_owc_nocrt.bat
```

z98clip is default off. Set `clip_enabled=1` in the `[clip]` section of
`resident.ini` beside the executable, then start it from the z98res `Share
clipboard` menu (or run `z98clip.exe` directly):
```bat
z98clip.exe
```

What to expect:
- `GET /clip?t=TOKEN` renders a textarea from the Windows clipboard;
  `POST /clip?t=TOKEN` sets the clipboard.
- The URL is `http://HOST:PORT/clip?t=TOKEN` (134-byte QR cap, BMP fallback).
- Only the shared ANSI filter is used and the 32 KiB clipboard cap holds.
- `clip_ttl` defaults to 300 s (max 3600 s); on expiry it logs
  `z98clip: ttl expired` and closes the port.
- Real Win98 clipboard/QR behavior is **PENDING**; Wine is evidence only.

## qrtool — QR BMP export

Folder: `C:\P5KIT\src\qrtool`

Build:
```bat
cd C:\P5KIT\src\qrtool
qrtool_owc_crt.bat
```

```bat
qrtool.exe <payload> OUT.BMP
qrtool.exe <payload> --show
qrtool.exe --capacity
```

The headless BMP path never imports std_gfx. `--show` is the Windows 80x40
cell window and is bounded by `showFits`: a matrix that does not fit prints
`QR too large for preview; use --bmp` and exits before opening a window.
Payloads above 134 bytes return TooLong before any output file is opened.

## z98gem — Gemini browser

Folder: `C:\P5KIT\src\z98gem`

Build:
```bat
cd C:\P5KIT\src\z98gem
z98gem_owc_nocrt.bat
```

```bat
z98gem.exe gemini://HOST/
```

What to expect:
- TLS with TOFU; per-`(host, port)` pins are plaintext at rest in
  `known_hosts.ini`. First contact asks for confirmation; a changed pin is a
  hard block.
- TOFU replaces chain trust only; CertificateVerify/key possession is still
  verified.
- Renders text/gemini headings, lists, quotes, preformat, and links; Enter,
  `Ctrl+1..9`, back/forward, bookmark, and save body work.
- Live capsules and real Win98 window pixels are **PENDING**.

## z98irc — IRC client

Folder: `C:\P5KIT\src\z98irc`

Build:
```bat
cd C:\P5KIT\src\z98irc
z98irc_owc_nocrt.bat
```

```bat
z98irc.exe --set-password <user:password>
z98irc.exe --profile profile.ini
z98irc.exe --forget
```

What to expect:
- TLS 1.3-only transport with CAP/SASL PLAIN, NICK/USER, join, and PING/PONG.
- IRC credentials are **plaintext at rest** through the shared credential
  slot; crash text is redacted and the SASL payload is never logged.
- 2000-line scrollback ring, nick completion, history, flood token bucket,
  reconnect/backoff, and overlong-line discard; no DCC.
- Live IRC servers and real Win98 behavior are **PENDING**.

## z98print — IPP/CUPS printer client

Folder: `C:\P5KIT\src\z98print`

Build:
```bat
cd C:\P5KIT\src\z98print
z98print_owc_nocrt.bat
```

```bat
z98print.exe --list ipp://CUPS/
z98print.exe --printer ipp://CUPS/printers/NAME --file PAGE.TXT
z98print.exe --printer ipps://CUPS/printers/NAME --file PHOTO.PNG
```

What to expect:
- Discovers CUPS printers, validates, prints, polls progress, and cancels.
- `ipp://` maps to plain HTTP on port 631; `ipps://` uses TOFU TLS with
  per-`(host, port)` pins (plaintext at rest) and still verifies
  CertificateVerify/key possession. A changed pin is a hard block.
- Text prints as Level 2 PostScript; images negotiate PNG, JPEG, or PWG
  Raster, and an image sent to a PS-only printer is unsupported.
- No screen capture and no resident spooler.
- Live CUPS devices and real Win98 printing are **PENDING**.

## z98shot — screenshot export

Folder: `C:\P5KIT\src\z98shot`

Build:
```bat
cd C:\P5KIT\src\z98shot
z98shot_owc_nocrt.bat
```

```bat
z98shot.exe --out C:\OUTBOX --delay 0 --cursor
z98shot.exe --out C:\OUTBOX --pnm SAMPLE.PPM
```

Writes a 24-bit BMP through the shared PixelSource (GDI screen or headless
PNM). `z98print` never captures. Pixel content on real hardware is **PENDING**.

## P15 photo ingest

Copy an image into `COLLECT\INBOX` beside the running z98res. z98res polls
every 5 seconds, claims one file through `INBOX\WORK`, and spawns
`z98wall.exe --ingest` detached with a quoted absolute path.
```bat
copy IMG.JPG COLLECT\INBOX
```

What to expect:
- z98wall accepts PNG, JPEG, GIF, BMP, TGA, or PNM, moves the original into
  `COLLECT` as `IMGnnn.EXT`, appends `MANIFEST.INI`, and sets the wallpaper.
- The same bytes twice keep one slot; the duplicate moves to `INBOX\REJECT`.
- WebP and over-budget sources move to `INBOX\REJECT` with a generic reason.
- The image stage budget is **24,000,000 bytes (10M+8M+6M), not 8 MB**.
- Real Win98 tray/menu and wall-clock 5 s polling are **PENDING**.

## Credentials and removed platform

- Credentials are stored beside each executable through std_state CRC +
  rollback. Never put them in `wall.ini`, `resident.ini`, a wrapper, or a log.
- IRC credentials are plaintext at rest (`--set-password`/`--forget`). Gemini
  TOFU pins and z98print IPPS pins are local plaintext files.
- `--forget` removes the store and its `.tp`/`.bk` siblings.
- Crash backtraces are redacted before `crash.log` is written.
- Do not send `*.cred`, `*.state`, `known_hosts.ini`, `crash.dmp`, or logs that
  may contain account names.

Bilibili is **not supported**. No Bilibili, upos, cookie jar (`std_cookies`),
WBI, `bili_jct`, `SESSDATA`, `qrcode_key`, or `X-Upos-Auth` code or sample is
shipped.

## z98tls — PQ TLS capability probe

Folder: `C:\P5KIT\src\z98tls`

Build:
```bat
cd C:\P5KIT\src\z98tls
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

Folder: `C:\P5KIT\src\tls_demo`

Build:
```bat
cd C:\P5KIT\src\tls_demo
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

## z98zip — ZIP list/extract

Folder: `C:\P5KIT\src\z98zip`

Build:
```bat
cd C:\P5KIT\src\z98zip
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
- z98zip is included in every all-milestones kit; it is not required for the
  M4C exit demo.

## If something fails

For every app, send these three things:
1. The app name.
2. The exact command you typed.
3. The wrapper log under `logs\` plus any `_00.txt` or `_<tu>.err` files, and
   the last 20 lines from the DOS window.

That is enough to diagnose the build without guessing.
