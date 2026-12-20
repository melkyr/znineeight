> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_deflate_gzip_xmod

Fixture for P5-M3 §7.1 `std_deflate.inflateGzip` (RFC 1952) and public
`adler32`.

Vectors are small embedded byte arrays produced by an independent host zlib
writer. The 4 MiB case is assembled in-module from RFC 1951 stored blocks so the
committed fixture stays small; it verifies the exact 4 MiB output boundary, the
consumed-input `used` value (wrapper included), and CRC/ISIZE wrapping.

Coverage:
- gzip with no FNAME
- gzip with FNAME
- FEXTRA + FNAME + FCOMMENT + FHCRC (all skipped)
- CRC-32 trailer mismatch -> Corrupt
- ISIZE trailer mismatch -> Corrupt
- truncated header -> Corrupt
- exactly 4 MiB output with matching CRC/ISIZE

GREEN output: expected.txt, rc 0.
