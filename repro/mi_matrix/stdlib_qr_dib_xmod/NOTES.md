> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_qr_dib_xmod

Pure Linux fixture for the Task 4 `std_resident.renderQrDib` caller-buffer
DIB path.

- Consumes `std_qr.encodeBytes`.
- Produces/asserts `std_resident.renderQrDib(qr, scale, out) usize` and
  `std_resident.QR_DIB_MAX_BYTES = 512 * 4 * 512`.
- No allocation inside `renderQrDib`; the fixture owns the GPA buffer and the
  renderer only writes the caller slice.

## Coverage

- Short URL `https://z98.example/abc` is version 2 (`size 25`); long URL is
  version 3 (`size 29`); the clip URL is version 6 (`size 41`).
- Scales 4, 5, and 6 assert the 24-bit bottom-up DIB dimension, the 4-byte
  aligned row stride, and the exact byte count (`dim`, `stride`, `bytes`).
- The version-6 clip URL at scale 10 is the largest `QrCode` case: 490
  pixels, stride 1472, 721,280 bytes (within the 512-pixel cap and 1 MiB
  budget).
- Quiet zone: the 4-module border is white on all four sides.
- Module colors: a sampled dark module is `0x00`, a light module is `0xFF`.
- Integer-only scaling: every pixel in a dark module is the same black block.
- Exact fill: the returned count matches the written bytes and the following
  bytes stay at the `0xAB` sentinel.
- Bound: version 3 at scale 13 is 481 pixels (under the 512 cap) and uses
  694,564 bytes; the constant `QR_DIB_MAX_BYTES` prints `1048576`.
- Overflow: scale 14 (518 pixels) returns 0 and leaves the buffer untouched;
  a caller buffer too small returns 0 and leaves it untouched.

Rows are stored bottom-up (image row `y` at memory row `dim - 1 - y`), and
each DIB row is aligned up to a multiple of 4 bytes.

## Commands

Focused (`-ffast` regression harness):

```sh
ZIG=/tmp/p5m4a_work/zig1_5_clean
cp sf/src/std*.zig /tmp/p5m4a_work/lib/
bash scripts/stdlib/run_fixtures.sh "$ZIG" repro/mi_matrix/stdlib_qr_dib_xmod
```

Default-mode (`-fsafe`) safety harness:

```sh
bash scripts/stdlib/run_crypto_safe.sh /tmp/p5m4a_work/zig1_5_clean \
  repro/mi_matrix/stdlib_qr_dib_xmod
```

The Windows/Wine window counterpart is
`repro/mi_matrix/win_m4a_qr_window_xmod` (not pinned in
`scripts/stdlib/expected_dirs.txt`).
