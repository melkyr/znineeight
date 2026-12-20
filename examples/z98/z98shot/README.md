> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# z98shot — foreground screenshot export

`z98shot.exe` captures the primary screen and writes a 24-bit BMP. It is the
P5-M2 foreground companion to the `z98res` resident hub and uses the shared
shot writer in [`shot.zig`](shot.zig). It is a no-CRT Win9x PE32 tool; no PNG
or JPEG output is produced in M2.

## Usage

```text
z98shot.exe [--out DIR] [--delay MS] [--cursor]
```

- `--out DIR` — output directory (overrides `[shot] outdir`).
- `--delay MS` — wait before capture, bounded `0..30000` milliseconds
  (overrides `[shot] delay`).
- `--cursor` — request the current cursor in the capture (overrides
  `[shot] cursor`). Cursor drawing is optional; if the platform cannot provide
  the cursor, the screen pixels are written unchanged.

With no arguments, `z98shot` uses the writable-directory `resident.ini`
defaults. Missing or unreadable config uses `C:\OUTBOX`, `0` ms, cursor off.

Exit codes:

| Code | Meaning |
|:--|:--|
| 0 | BMP written |
| 1 | writable directory, output directory, capture, or BMP write failed |
| 2 | bad arguments (unknown option, missing value, delay outside `0..30000`) |

## Config: `resident.ini`

The config lives in the writable directory (the executable directory when the
create+delete probe succeeds, else `%TEMP%`, else `C:\WINDOWS\TEMP`) and uses
section `[shot]`:

```ini
[shot]
outdir=C:\OUTBOX
delay=0
cursor=0
```

`delay` is milliseconds. `cursor=1` or `cursor=true` requests the cursor; any
other value leaves it off. The config is read before command-line options are
applied, so flags win.

## Output

The app calls `std_shell.ensureDir(outdir)` before capture, then reserves
`SHOT.BMP` through `std_path83.reserveUnique`. An existing name becomes
`SHOT~1.BMP`, `SHOT~2.BMP`, and so on (8.3-safe). The file is
`BITMAPFILEHEADER` + `BITMAPINFOHEADER` + bottom-up 24-bit rows, written from
the captured DIB row `height-1` down to row `0`.

At 1024x768 this is 1024x768, 24 bpp, row stride 3072, header 54, and file size
`54 + 768*3072` (2,359,350 bytes). Pixel content on real hardware is a
separate operator check.

## Crash files

The app installs `std.debug.setTrapHandler`. A trap writes `crash.dmp` (register
context) and `crash.log` (backtrace) in the writable directory.

## Build and focused tier

```sh
ZIG=/tmp/p5m2_std/zig1_5_clean OUT=/tmp/p5m2_shot \
  sh examples/z98/z98shot/tests/tier_shot.sh
```

Expected: `TIER_SHOT PASS`.

The tier cross-builds the no-CRT executable with
`DUMP_TARGET=-osw EXTRA_LIBS="-luser32 -lgdi32 -lshell32 -ladvapi32"`, runs the
Win9x import gate, and exercises the missing-config default, `resident.ini`,
flag overrides, `reserveUnique` collision, and the delay bound under
Wine/Xvfb 1024x768. It parses the BMP header for 24-bit bottom-up geometry.
Pixels, the physical Win98 screen, and cursor-on content are **PENDING** until
recorded by the operator; Wine is never Win98.
