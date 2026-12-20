> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_owc_literal_xmod

Regression fixture for the Task 2F emitted-C literal bound. `std_pq_test`
contains four SLH-DSA KAT hex literals longer than 65535 bytes
(71328 / 99712 source chars). OpenWatcom `wcc386` silently truncates a single
C string literal above 65535 bytes to `len - 65535` stored bytes; the generated
module initializer then decodes the full original length, reads past the stored
data into a NUL, and `hexNibble(0)` traps (`pal_trap`/`int3`, exception `03H`).

The compiler branch fixes the boundary in `sf/src/c89_emit.zig`:
`emitCStringLiteralEx` now emits adjacent C89 literals of at most 4096 emitted
bytes. C89 translation-phase concatenation keeps the exact byte sequence and
the existing source-length `.len` values, so every consumer is unchanged.

This fixture imports `std_pq_test`, forcing the oversized literals and the
startup `hexDecode` initializer into the emitted translation unit, then asserts
for each of the four oversized vectors:

- the decoded `expected` length (35664 / 49856);
- a byte-sum over the whole decoded `expected` array, which detects dropped or
  misplaced bytes across chunk boundaries.

The companion gate `scripts/compiler/check_c_string_literal_len.sh` scans the
generated C directly and fails if any single string-literal token exceeds
65535 decoded bytes. Pre-fix it reports 71328/99712; post-fix every token is
<= 4096 bytes.

GREEN: stdout byte-exact `owc literal ok\n` (RUNRC=0), deterministic across
runs. Any mismatch increments `g_fail` and calls `@panic`.

OWC `wcc386` remains operator-only evidence; local proof is the literal-length
gate plus a native/MinGW C89 build of this fixture.
