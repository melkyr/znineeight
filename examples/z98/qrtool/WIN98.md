> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# qrtool on Windows 98 / Win9x — build, run, operator checklist

`qrtool.exe` is the P5-M1 QR-to-BMP console tool. This note is the Win9x
build/run guide and the real-hardware acceptance checklist. `--show` is
Windows-only (`std_gfx`); the native CI core never imports it. Wine/Xvfb is
evidence only, never a pixel/hardware gate.

See also [`../z98time/WIN98.md`](../z98time/WIN98.md) for the clock-rescue half
of the end-to-end flow.

## Build (no-CRT Win9x)

Run from the repo root with the v158 seed-built compiler:

```sh
ROOT="$PWD" DUMP_TARGET=-osw EXTRA_LIBS="-luser32 -lgdi32" \
  bash scripts/win32_cross/cross_nocrt.sh \
  /tmp/p5m1_std_fix/zig1_5_clean examples/z98/qrtool/main.zig \
  /tmp/p5m1_qr/win /tmp/p5m1_qr/qrtool.exe
bash scripts/win32_cross/check_win9x_imports.sh /tmp/p5m1_qr/qrtool.exe 9x
```

Expected: `XRUNRC=0` and `IMPORT GATE PASS (9x)`. Imports are KERNEL32, GDI32,
and USER32 only (DirectDraw is loaded dynamically); **no MSVCRT.DLL**. Copy
`qrtool.exe` to the Win98 test directory and use 8.3-safe filenames
(`hello.bmp`, not long names).

## Capacity note

`qrtool.exe --capacity` must print exactly:

```text
max_payload=134
mode=byte ecc=L
version=1 size=21 data_codewords=19 ecc_codewords=7 capacity=17
version=2 size=25 data_codewords=34 ecc_codewords=10 capacity=32
version=3 size=29 data_codewords=55 ecc_codewords=15 capacity=53
version=4 size=33 data_codewords=80 ecc_codewords=20 capacity=78
version=5 size=37 data_codewords=108 ecc_codewords=26 capacity=106
version=6 size=41 data_codewords=136 ecc_codewords=36 capacity=134
```

Mode is byte/ECC L, versions 1-6, max payload **134 bytes**. A payload above
134 bytes is rejected as `qrtool: payload too long (max 134 bytes)` before the
output file is opened, so no partial BMP is created. A later header/row/flush
failure removes the partial file.

## BMP geometry note

The renderer uses a 4-module quiet zone on each side and 4 px/module, rows
bottom-up, 1-bit MSB-first, `bfOffBits=62`, black(0)/white(1) palette. Light
and quiet-zone pixels are white; dark QR modules are black.

| Version | Modules | BMP width/height | 1-bit row stride | File size |
|:--|:--|:--|:--|:--|
| 1 | 21 | 116 | 16 | 1918 |
| 2 | 25 | 132 | 20 | 2702 |
| 3 | 29 | 148 | 20 | 3022 |
| 4 | 33 | 164 | 24 | 3998 |
| 5 | 37 | 180 | 24 | 4382 |
| 6 | 41 | 196 | 28 | 5550 |

## Operator checklist (real Win98)

Run each command from the Win98 command prompt and record the exact output.

1. **Capacity report.** Run:

   ```text
   qrtool.exe --capacity
   ```

   Expected: exit code 0 and the exact capacity table above.
2. **Export a known QR.** Run:

   ```text
   qrtool.exe HELLO hello.bmp
   ```

   Expected: exit code 0 and a 1918-byte `hello.bmp` (version 1, 21 modules,
   116x116 at 4 px/module plus the quiet zone; stride 16). The decode target is
   the ASCII payload `HELLO`.
3. **Open in Paint.** Double-click `hello.bmp` (or open it in Paint). Expected:
   Paint shows a square 1-bit black/white QR image with a white quiet zone on
   all four sides. No palette or row-order artifacts. Close Paint.
4. **Scan with a phone.** Display or transfer `hello.bmp` and scan it with a
   phone QR reader. Expected decoded text: `HELLO`. (Rephotographing a CRT may
   smear; scan the file or a clean print if the first shot does not decode.)
5. **Version-6 boundary.** Export a 134-byte payload and its over-limit
   neighbour:

   ```text
   qrtool.exe <134-byte payload> out134.bmp
   qrtool.exe <135-byte payload> out135.bmp
   ```

   Expected: `out134.bmp` is written (196x196, stride 28, 5550 bytes) and
   decodes as the payload; the 135-byte run prints `qrtool: payload too long
   (max 134 bytes)` with a nonzero exit code and **no** `out135.bmp`.
6. **Optional window preview.** Run:

   ```text
   qrtool.exe HELLO --show
   ```

   Expected: an 80x40 cell window paints a retained `std_cell.Surface` through
   the shared cell presenter with two characters per module (`##` dark, spaces
   light) including the quiet zone, and prints `qrtool: show ready 80x40`.
   Press `q`/`Q`/Esc or close the window to exit.
   This is Windows-only; on non-Windows it prints
   `qrtool: --show is Windows-only`.
7. **End-to-end acceptance (clock -> QR -> Paint).** If the machine just ran the
   dead-CMOS rescue in [`../z98time/WIN98.md`](../z98time/WIN98.md), record the
   combined flow: dead CMOS -> `z98time --ensure` -> `qrtool HELLO hello.bmp`
   -> phone scan (`HELLO`) -> `hello.bmp` opens in Paint.

## Evidence boundary

Wine/Xvfb `--show` and native BMP parse are CI/evidence only. The phone scan
and the Paint opening on real Win98 are operator-hardware acceptance and are
**PENDING** until recorded, never PASS from CI. Wine is never Win98.
