# Win98 test cookbook

This folder contains the P5-M3 app source kit only.

UnderSanded is not here. It was already tested and has been removed to keep
this folder clean.

## What is in this folder

- `p5_m3_kit/` — three apps: z98view, z98wall, z98zip (optional)
- `README.md` — short folder note

There are no zip files and no prebuilt EXEs.

## Build once per DOS window

1. Copy the whole `p5_m3_kit` folder to the Win98 machine, for example:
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
   z98view_owc_console_crt.bat
   ```
   or the no-CRT shape:
   ```bat
   z98view_owc_console_nocrt.bat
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
  `sh z98view_mingw_console_crt.sh` (or `_nocrt`).
- MSVC (fresh `cmd.exe` + `VCVARS32.BAT`): `cd` into the app folder, then
  `z98view_msvc_console_crt.bat` (or `_nocrt`).

If a build fails, send:
- the wrapper log under `logs\`
- any `logs\*_00.txt` and `logs\*_<tu>.err` files
- the exact last 20 lines from the DOS window

## z98view — view an image

Folder: `C:\P5KIT\z98view`

Build:
```bat
cd C:\P5KIT\z98view
z98view_owc_console_crt.bat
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
- Esc or the close box exits.
- `--fit` letterboxes with black bars; without it, a too-large image is a
  top-left crop.
- `--save` writes a 24-bit bottom-up BMP that opens in Paint.
- Supported: PNG, JPEG, GIF (first frame), uncompressed BMP, TGA, PNM.
- WebP/AVIF/HEIC/JPEG XL print the conversion message; unknown or corrupt input
  prints `unreadable image`.
- Use 8.3-safe paths such as `C:\PICS\IMG1.PNG`.

## z98wall — set a wallpaper

Folder: `C:\P5KIT\z98wall`

Build:
```bat
cd C:\P5KIT\z98wall
z98wall_owc_console_crt.bat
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
```

`mode` is `folder`, `collection`, or `fetch`. With no option, z98wall uses the
`wall.ini` mode. Run the resident task after a successful one-shot test:
```bat
z98wall.exe --resident
```

What to expect:
- `--once` writes `wall.bmp` in the current directory, exactly the screen size,
  then sets it as the wallpaper.
- The image is scaled to FILL (cover/center-crop); Windows does not stretch it.
- The date/credit watermark is bottom-left: 1x scale at width <= 800, 2x above.
- `HKCU\Control Panel\Desktop` shows `TileWallpaper=0` and `WallpaperStyle=0`
  after a successful set.
- A >10,000,000 B or >2,000,000-pixel source is skipped; the previous wallpaper
  stays.
- The z98wall wrappers link WSOCK32 because the HTTPS fetch path pulls
  `std_net`.

## z98zip — optional ZIP list/extract

Folder: `C:\P5KIT\z98zip`

Build:
```bat
cd C:\P5KIT\z98zip
z98zip_owc_console_crt.bat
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
- z98zip is optional and not required for the M3 exit demo.

## If something fails

For every app, send these three things:
1. The app name.
2. The exact command you typed.
3. The wrapper log under `logs\` plus any `_00.txt` or `_<tu>.err` files, and
   the last 20 lines from the DOS window.

That is enough to diagnose the build without guessing.

