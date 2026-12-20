> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# d31_row_sources_xmod — D31 F10 sink fixture (row sources into mixed sinks)

**Status:** FIXED by F10 (2026-12-04, `af2b5460`; compiler md5
`5e2d498f…`). Legal Zig 0.17.1; the generated C now builds and runs green, so
this is no longer a loud C89 failure. The pre-F10 repro detail below is
preserved as history.

## F10 result (committed)

- Current Z98/F10: dump rc 0, gcc/build rc 0, run rc 0, stdout empty.
- The fixture's assertions now pass; the former illegal array assignments are
  replaced by forced-byte array copies.

## Shape

`a: [2][2]i32`; row `a[0]` flows to a struct field, an optional field, a
tagged-union payload, a global, an indexed global row, a `*S` field, a
`*[2]i32` pointee, and a direct row return.

## Results

- Official Zig 0.17.1 (`/tmp/i9_array_sources/zig-x86_64-linux-0.17.1/zig`):
  build rc 0, run rc 0, stdout empty, stderr empty.
- Pre-F10 Z98 v155 (seed fixed point `edaa9547d769ef6791bb5ff612b636a6`):
  dump rc 0, generated-C build rc 1, run NA (`0/1/NA`).
- Emitted C compiled with the canonical `-m32 -std=c89` flags fails with
  `assignment to expression with array type` at the global,
  indexed-row, `*S`, and direct-return stores, plus
  `incompatible types when assigning to type 'union <anonymous>' from type
  'int (*)[2]'` at the tagged-union payload store:
  - `zG_E20C2606_g = zT_4;`
  - `zG_2A37B398_rows[zT_8] = zT_6;`
  - `s->f = zT_10;`
  - `zT_2 = &a[zT_1];`
  - `zT_1.payload = zT_3;`

## First wrong pass

Mixed D31 routes. Most sinks are emitter-first; the direct return is
lowering-first (`lowerStmtLeafReturn` overwrites the pointer-to-array return
type), and the tagged-union payload is lowering-fact-first (`lowerFieldRecord`
loses the variant for pointer-to-array). See the I10 root-cause contract.

## Contract

`expected.rc` = 0, `expected.txt` empty.

Durable path: `repro/mi_matrix/d31_row_sources_xmod/`.
