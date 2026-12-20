> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_shake_kat_xmod

GREEN fixture for `sf/src/std_shake.zig` (Task 1, M4B PQ TLS plan). The module
is a PURE (no imports, no allocation) Z98 implementation of Keccak-f[1600],
SHAKE128/256 and SHA3-256/512. State is `[50]u32` (25 lanes, low word then high
word) with align 4; the permutation always runs 24 rounds and uses masked
32-bit rotates, so it is `-fsafe` clean and has no 64-bit hot loop.

The committed vectors live in `std_pq_test.shakeKats()`. This fixture covers:

- Keccak-f[1600] on the all-zero state compared byte-for-byte against the
  reference permutation, plus `@sizeOf`/`@alignOf` checks for the interleaved
  state layout.
- SHAKE128 over empty, `abc`, rate-1/rate/rate+1 boundaries (167/168/169), and
  long XOF output (400 bytes); SHAKE256 over empty, one-byte `a`, and its
  136-byte rate boundary.
- SHA3-256 over empty, `abc`, and its 136-byte rate boundary; SHA3-512 over
  empty, `abc`, and its 72-byte rate boundary.
- Streaming absorb in 1-byte/7-byte/13-byte chunks equals the one-shot helper,
  and a split XOF squeeze equals the contiguous squeeze.

The expected values were generated with Python `hashlib` (`shake_128`,
`shake_256`, `sha3_256`, `sha3_512`) and an independent Keccak-f[1600]
reference for the zero-state permutation. RUNRC=0, stdout is byte-exact
(`expected.txt`, `shake kat ok`).

Binary vectors are stored as `[_]u8` arrays and sliced (`K_..._EX[0..]`,
`K_MSG[0..N]`), not as string literals: the emitter's C string path maps
control bytes below 0x20 (except `\n`/`\t`/`\r`) to `.` in the generated C, so
a literal would silently corrupt KAT bytes. Later binary KAT tasks must use
arrays for the same reason.
