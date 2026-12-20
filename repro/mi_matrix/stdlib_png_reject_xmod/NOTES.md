> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_png_reject_xmod

GREEN reject fixture for `sf/src/std_png.zig` `decode(src, arena, max_pixels)`
(design §7.3). Each case starts from a valid in-fixture PNG and mutates exactly
one property.

## Failures pinned

- `bad signature`: first byte of the 8-byte signature changed -> `BadSignature`.
- `bad crc`: one IHDR CRC byte flipped -> `BadCrc` (CRC is over chunk type+data).
- `palette oob`: 2-bit palette image with two PLTE entries but pixel index 3 ->
  `BadChunk`.
- `palette missing`: color type 3 with no PLTE before IDAT -> `BadChunk`.
- `adam7`: IHDR interlace method 1 -> `Unsupported`.
- `truncated`: five bytes removed from the IEND chunk -> `BadChunk`.

RUNRC=0. Any mismatch panics; only a clean run reaches `png reject ok`.
