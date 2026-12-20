> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_pngenc_fixed_xmod

GREEN fixture for `sf/src/std_pngenc.zig` `encodeCompressed(img, out, workspace)`.
The encoder writes a deterministic RGBA8 PNG (color type 6, bit depth 8) whose
IDAT is one RFC 1951 fixed-Huffman DEFLATE block with greedy LZ77 (32 KiB
window, 3–258 match lengths, literal/length + distance fixed tables) inside an
RFC 1950 zlib wrapper (`0x78 0x01` + Adler-32). Chunk order is IHDR, IDAT, IEND;
every CRC comes from `std_crypto.crc32`. The caller supplies `out` and a
`workspace` of at least 65,536 bytes; the encoder allocates nothing.

## Coverage

- The synthetic "screenshot" is 640x480 RGBA8 built from 160x60 solid-colour
  blocks, so rows contain long runs and repeat across blocks. Raw scanlines are
  1,229,280 bytes; stored DEFLATE would be 1,229,438 bytes (over the 1 MB cap),
  while the fixed-Huffman output must be `< 1,000,000` bytes.
- Framing: PNG signature, IHDR length/type/depth/color, IDAT length/type, IEND
  length/type, and IHDR/IDAT/IEND CRC-32 all verified with `std_crypto.crc32`.
- zlib: header bytes `0x78 0x01`, `std_deflate.inflateZlib` (which verifies
  Adler-32) consumes the whole IDAT payload and reproduces every raw filter+
  pixel byte, including the per-row `0` filter byte.
- Round-trip: `std_png.decode` returns 640x480 RGBA8 stride 2,560 and every
  decoded pixel equals the source.
- Determinism: two encodes of the same image are byte-identical.
- Workspace: `workspace = 65,536` succeeds and returns the same size;
  `workspace = 65,535` returns `WorkspaceTooSmall`.
- Output-size boundary: a buffer of exactly the reported size succeeds; the
  same buffer one byte shorter returns `OutputFull`.

RUNRC=0. Any mismatch panics; only a clean run reaches `png fixed encode ok`.
