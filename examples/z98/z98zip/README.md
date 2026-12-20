> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# z98zip — optional ZIP list/extract

`z98zip.exe` lists and extracts PKZIP archives through `std_zip` (stored method 0
and deflate method 8). It is a no-CRT Win9x PE32 console tool. It is optional
and not required for the M3 exit demo.

## Usage

```text
z98zip.exe list archive.zip
z98zip.exe extract archive.zip outdir
```

- `list` prints one line per central-directory entry:
  `<name> <method> <uncompressed> <compressed>`, where `<method>` is `stored`
  or `deflate` and the sizes are bytes.
- `extract` writes each stored/deflate entry under `outdir`, verifying the
  CRC-32 through `std_zip.extract`. It prints `z98zip: extracted N entries` on
  success and exits `0`.

## Extract policy

- **Path safety.** Every entry name is validated before any file is written.
  An entry whose name contains a `..` or `.` path component, a leading `/` or
  `\` (absolute path), or a `:` (drive path / ADS) is rejected with
  `z98zip: rejecting unsafe path: <name>` and a nonzero exit, leaving nothing
  extracted. Directory entries (names ending in `/` or `\`) are skipped.
- **CRC.** A payload whose CRC-32 does not match the central directory fails
  with `z98zip: crc mismatch: <name>` and a nonzero exit; the file is not
  written.
- **Output names.** Names are 8.3-sanitized basenames via
  `std_path83.sanitizeFilename` (subdirectory path components are flattened;
  lowercase maps to uppercase; an existing file is overwritten). The target
  directory is created if missing.
- **Unsupported.** ZIP64, encryption, and unknown methods fail cleanly with
  `z98zip: unsupported zip feature`. A structurally broken archive fails with
  `z98zip: not a zip archive`.

## Limits

- The archive is read whole into a GPA buffer (`std.gpa.gpaConfigTarget64`), so
  the source must fit in memory; the entry name list uses a fixed 64 KiB arena
  (a larger central-directory name set fails cleanly with `out of memory`).
- No ZIP64, no encrypted archives, no multi-disk archives.

## Build and focused tier

```sh
ZIG=/tmp/p5m3_std/zig1_5_clean OUT=/tmp/p5m3_zip \
  sh examples/z98/z98zip/tests/tier_zip.sh
```

Expected: `TIER_ZIP PASS`.

The tier builds and runs the tool natively (it is a headless CLI): a small
`tests/mkzip.zig` generator writes five deterministic archives (stored +
deflate, dot-dot traversal, absolute path, drive path, and a wrong-CRC
archive) without any host zip/compression tool; the tier then asserts the
`list` output, exact extracted bytes, the traversal/absolute/drive rejections
with no partial extraction, and the clean CRC-mismatch failure. When the mingw
cross toolchain is present it also cross-builds the no-CRT PE32 i386 image
(kernel32-only). Real Win98 remains the operator gate.
