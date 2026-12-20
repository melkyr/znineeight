> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_zip_extract_xmod

Fixture for P5-M3 §7.2 `std_zip.list` / `std_zip.extract`.

Vectors are embedded PKZIP byte arrays produced by an independent host ZIP
writer.

Coverage:
- central-directory list of stored (method 0) and deflate (method 8) entries
- extract both entries with CRC-32 verification
- data-descriptor entry (general-purpose bit 3): sizes/CRC read from the
  central directory
- local-header method cross-check -> BadEntry
- corrupt data CRC -> CrcMismatch
- ZIP64 size marker (0xFFFFFFFF + 0x0001 extra) -> Unsupported
- non-ZIP bytes -> BadArchive

GREEN output: expected.txt, rc 0.
