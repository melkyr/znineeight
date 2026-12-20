> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_png_encode_xmod

GREEN fixture for `sf/src/std_pngenc.zig` `encode(img, out)` (design §7.4). The
encoder writes a deterministic RGBA8 PNG (color type 6) with stored DEFLATE
blocks (no compressor), a zlib wrapper (`0x78 0x01` + Adler-32 from
`std_deflate.adler32`), fixed chunk order (IHDR, IDAT, IEND), and CRC-32 from
`std_crypto.crc32`. The caller supplies the output buffer; the encoder does not
allocate.

## Coverage

- `1x1` RGBA8 (`11 22 33 44`) and `4x4` RGBA8 (deterministic 64-byte pattern)
  are encoded. Sizes (73 and 136 bytes), signature, IHDR depth/color, and the
  trailing IEND bytes are printed.
- Each encoded buffer is decoded with `std_png.decode`; decoded dimensions,
  stride, and every RGBA byte must equal the source, and the round-tripped
  pixels are printed.
- Re-encoding the same image produces a byte-identical buffer (`det ... same`).
- Output-size boundary: encoding into a buffer of exactly the reported size
  succeeds (`bound exact`); encoding into the same buffer one byte shorter
  returns `OutputFull` (`bound short ... OutputFull`).

RUNRC=0. Any mismatch panics; only a clean run reaches `png encode ok`.
