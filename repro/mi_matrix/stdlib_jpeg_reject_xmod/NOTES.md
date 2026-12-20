> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_jpeg_reject_xmod

Reject GREEN fixture for `sf/src/std_jpeg.zig` `decode(src, arena, max_pixels)`
(design §7.5). It pins the clean failure taxonomy on small constructed streams.

## Coverage

- `progressive`: SOF2 -> `Unsupported`.
- `arithmetic`: SOF9 -> `Unsupported`.
- `precision 12`: SOF0 with a 12-bit sample precision -> `Unsupported`.
- `truncated scan`: a valid 8x8 baseline grayscale stream (all-8 DQT, custom
  4-bit DC table, one-symbol EOB AC table, one DC-only block) with the final
  entropy byte and EOI removed -> `BadHuffman` (the bit reader runs out before
  the block finishes).
- `truncated header`: the same stream cut inside the first marker sequence ->
  `BadHeader`.
- `oversubscribed huffman`: a DHT with three 1-bit DC codes, which cannot fit
  the two-entry length-1 code space -> `BadHuffman` (canonical-space and
  look-table bounds are validated before use).
- `incomplete components`: a valid SOF with three components whose only SOS
  decodes component 1; components 2 and 3 are never covered -> `BadHeader`
  before output (planes are zero-initialized as well).

## Decisions and limits

- The reject taxonomy is structural: unsupported coding process/precision is
  `Unsupported`; a cut entropy scan is `BadHuffman`; a cut marker/segment is
  `BadHeader`.
- No external corpus is used here; the valid base stream is built in-fixture so
  the truncation point is exact and deterministic.

RUNRC=0. Any mismatch panics; only a clean run reaches `jpeg reject ok`.
