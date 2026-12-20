> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_qr_large_xmod

Focused GREEN fixture for `std_qr` versions 4-6 (byte mode, ECC L).

## Coverage

- Constants: `MAX_URL = 134`, `MAX_MODULES = 41`, `MAX_CELLS = 1681`.
- Exact capacities: 78 -> v4, 79 -> v5, 106 -> v5, 107 -> v6, 134 -> v6,
  135 -> `TooLong`.
- Sizes 33/37/41 for v4/v5/v6; format bits `0x7daa` (ECC L, mask 2).
- Independent matrices for three pinned output URLs:
  - `ia55` = Internet Archive item URL, 55 bytes, v4;
  - `bsky86` = Bluesky post URL, 86 bytes, v5;
  - `clip112` = clipboard URL, 112 bytes, v6.
- Alignment patterns at `(size - 7, size - 7)` = 26/30/34 for v4/v5/v6.
- v6 two-block interleaving: `encodeBytesWithWorkspace` leaves the final
  172-codeword interleaved sequence in `QrWorkspace.data`, compared byte for
  byte against independent oracle output.

## Oracle

The matrices and the v6 final codeword sequence were produced with segno
1.6.6 (pure-Python, downloaded transiently under `/tmp/qr_oracle`, never
committed), byte mode, ECC L, no boost. Segno 1.6.6 adds one extra zero
padding codeword when the data bit stream already ends on a codeword
boundary; the oracle run patched `write_padding_bits` to the spec form
`(8 - length % 8) % 8`. With that fix the oracle reproduces the committed
v1-v3 qrencode matrices exactly (verified against `HELLO`). The fixture pins
mask 2 (segno's proposed mask for v4/v5; for v6 segno's evaluator excludes
format info and proposes mask 4, so mask 2 is forced to match `std_qr`'s
qrencode-style evaluator).

## Commands

```sh
ZIG=/tmp/p5m4c_work/zig1_5_clean
cp sf/src/std*.zig /tmp/p5m4c_work/lib/
bash scripts/stdlib/run_fixtures.sh "$ZIG" repro/mi_matrix/stdlib_qr_large_xmod
```
