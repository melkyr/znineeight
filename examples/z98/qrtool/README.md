> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# qrtool — QR to BMP export

`qrtool.exe` encodes a byte-mode QR (versions 1-6, ECC L, max 134 bytes) and
exports a 1-bit BMP, reports the capacity table, or opens a Windows-only cell
grid preview. It is a no-CRT Win9x console tool built from the M1 trusted-base
stdlib (`std_qr`, `std_bmp`, `std_file`, `std_os`; `std_gfx` only for `--show`).

## Usage

```text
qrtool.exe <payload> <out.bmp>
qrtool.exe <payload> --show
qrtool.exe --capacity
```

- Default: encode `<payload>` and write `<out.bmp>` as a 1-bit BMP at 4 pixels
  per module with the 4-module QR quiet zone. The output is black/white
  (palette index 0 black, 1 white); dark QR modules are black.
- `--show`: Windows-only. Opens an 80x40 `std_gfx` cell window, paints a
  retained `std_cell.Surface` with two characters per module (`##` dark,
  spaces light), including the quiet zone, and presents it through the shared
  cell presenter. Press `q`/`Q`/Esc or close the window to exit.
- `--capacity`: print the maximum payload and the version table.
- Payloads above 134 bytes return `TooLong` before the output file is opened, so
  no partial BMP is created. A later header/row/flush failure removes the
  partial file.
- The output filename is caller-provided and must be 8.3-safe for Win9x.

Exit codes: 0 success, 1 encode/write/window failure (including `TooLong`),
2 bad arguments.

## Capacity table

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

## BMP shape

For a QR version with `size` modules, the renderer grid is `size + 8` cells
(the 4-module quiet zone on each side). At 4 px/module:

| Version | Modules | BMP width/height | 1-bit row stride | File size |
|:--|:--|:--|:--|:--|
| 1 | 21 | 116 | 16 | 1918 |
| 2 | 25 | 132 | 20 | 2702 |
| 3 | 29 | 148 | 20 | 3022 |
| 4 | 33 | 164 | 24 | 3998 |
| 5 | 37 | 180 | 24 | 4382 |
| 6 | 41 | 196 | 28 | 5550 |

The BMP header is the 14-byte `BITMAPFILEHEADER` plus 40-byte
`BITMAPINFOHEADER`, `biBitCount=1`, `biCompression=0`, `bfOffBits=62`, and the
black/white palette. Rows are bottom-up; pixels are MSB-first. Quiet-zone and
light modules are white (bit 1); dark QR modules are black (bit 0).

## Build and focused tier

Native headless gate (no `std_gfx`, no live network):

```sh
ZIG=/tmp/p5m1_std_fix/zig1_5_clean OUT=/tmp/p5m1_qr \
  sh examples/z98/qrtool/tests/tier_qr.sh
```

The tier builds `qrtool` and `tests/qr_core_test.zig`, checks `--capacity`, the
17/18, 32/33, 53/54, 78/79, 106/107, and 134/135 boundaries, the HELLO
renderCells golden, and parses the BMP back to the full HELLO matrix (header,
palette, bottom-up order, 4x4 module blocks, quiet zone). A 135-byte payload
must produce no output file.

No-CRT Win9x cross-build and import gate:

```sh
ROOT="$PWD" DUMP_TARGET=-osw EXTRA_LIBS="-luser32 -lgdi32" \
  bash scripts/win32_cross/cross_nocrt.sh \
  /tmp/p5m1_std_fix/zig1_5_clean examples/z98/qrtool/main.zig \
  /tmp/p5m1_qr/win /tmp/p5m1_qr/qrtool.exe
bash scripts/win32_cross/check_win9x_imports.sh /tmp/p5m1_qr/qrtool.exe 9x
```

## Windows-only evidence

`--show` is a Windows path because `std_gfx`'s windowed backend is Windows-only.
Native CI tests only the QR/BMP core. A Wine/Xvfb `--show` run is smoke evidence
only; it is never a pixel gate. Scanning the exported BMP and opening it in
Paint on real Win98 is operator-hardware acceptance.
