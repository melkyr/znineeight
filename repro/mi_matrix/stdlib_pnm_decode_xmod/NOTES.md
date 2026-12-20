> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_pnm_decode_xmod

GREEN fixture for `sf/src/std_pnm.zig` `decode(src, arena, max_pixels)` (design
§6, §7.7). Inputs are generated in-fixture. Small images are dumped as
`name WxH rrggbbaa...`; the 4M cap boundary is condensed.

## Coverage

- `p5 comments`: P5 3x2 maxval 255 with a comment line before the dimensions and
  another before maxval; gray expands to R=G=B with alpha 255.
- `p6 comments`: P6 2x2 maxval 255 with a header comment and CRLF line endings,
  pinning RGB channel order and the CRLF-after-maxval delimiter.
- `p5 maxval 15`: samples 0, 7, 15 scale to 0, 119, 255, pinning the
  0..maxval -> 0..255 mapping for maxval below 255.
- `cap 4000000`: 4000x1000 P5 (4,000,000 samples) is accepted and yields a
  16,000,000-byte RGBA8 image; `4001x1000` returns `TooLarge` from the header.
- `ascii p1` / `ascii p2` / `ascii p3`, `binary p4`, and `pam p7` are cleanly
  `Unsupported`.
- Error probes: maxval 256 -> `Unsupported`; maxval 0, truncated P5/P6 rasters,
  empty input, bad magic, and a missing whitespace after maxval -> `BadHeader`.

## Decisions and limits

- maxval in 1..255 is accepted. Samples are scaled with
  `floor(v * 255 / maxval)`; maxval 255 is an exact pass-through. A sample above
  maxval is `BadHeader`.
- Header comments (`#` to end of line) are skipped between tokens. Exactly one
  whitespace terminates maxval; a CRLF pair counts as one delimiter, so binary
  raster bytes that happen to equal whitespace are never skipped.
- ASCII forms (P1/P2/P3), binary PBM (P4), PAM (P7), and maxval > 255 are
  `Unsupported` per §7.7; other bad magic is `BadHeader`.
- Only the output image is allocated from the arena. §6's 16 KiB row-buffer cap
  names PNG/GIF only, so no extra PNM row cap is invented; the raster is copied
  row-major straight into the output.

RUNRC=0. Any mismatch panics; only a clean run reaches `pnm decode ok`.
