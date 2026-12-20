> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# d31_nested_array_param_to_field_xmod — D31 fixed repro (F10) (nested array parameter -> struct field)

**Status:** FIXED by F10 (2026-12-04, `af2b5460`; compiler md5
`5e2d498f…`). The former silent wrong copy now builds and runs green; the
pre-F10 repro detail below is preserved as history.

## F10 result (committed)

- Current Z98/F10: dump rc 0, gcc/build rc 0, run rc 0, stdout empty.
- The fixture's assertion now passes; the former wrong-copy panic no longer
  fires.

## Shape

`fn build(a: [2][2]i32) S { return S{ .f = a }; }`; the field value is passed to a
by-value check function so the assertion does not depend on nested field indexing.

## Oracle / compiler results

- Official Zig 0.17.1: build rc 0, run rc 0, stdout empty.
- Pre-F10 Z98 v155: dump rc 0, gcc/build rc 0, run rc 133 — **silent** wrong code
  (`panic: p02i field nested value`).
- Emitted C (`emitFieldAssign`, `sf/src/c89_emit.zig:350-384`): the C-adjusted
  nested parameter is `int (*a)[2]`; the byte copy reads `&a` (the pointer object)
  instead of `a` (the pointed-to rows):
  `((unsigned char*)&zT_1.f)[_j] = ((unsigned char*)&a)[_j];`.
- First wrong pass: emitter (hardcoded `&src` in `emitFieldAssign`).

## Desired green contract

`expected.rc` = 0, `expected.txt` empty: the fixture asserts all four elements.

Durable path: `repro/mi_matrix/d31_nested_array_param_to_field_xmod/`.
