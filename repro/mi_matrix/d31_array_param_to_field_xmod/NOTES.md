> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# d31_array_param_to_field_xmod — D31 fixed repro (F10) (1D array parameter -> struct field)

**Status:** FIXED by F10 (2026-12-04, `af2b5460`; compiler md5
`5e2d498f…`). The former silent wrong copy now builds and runs green; the
pre-F10 repro detail below is preserved as history.

## F10 result (committed)

- Current Z98/F10: dump rc 0, gcc/build rc 0, run rc 0, stdout empty.
- The fixture's assertion now passes; the former wrong-copy panic no longer
  fires.

## Shape

`fn build(a: [2]i32) S { return S{ .f = a }; }`, then read `s.f` back.

## Oracle / compiler results

- Official Zig 0.17.1: build rc 0, run rc 0, stdout empty.
- Pre-F10 Z98 v155: dump rc 0, gcc/build rc 0, run rc 133 — **silent** wrong code
  (`panic: p01 field 1d`).
- Emitted C (`emitFieldAssign`, `sf/src/c89_emit.zig:350-384`): the C-adjusted
  parameter `a` is spelled `zT_*_Arr_int_2 a` (decays to `int*`); the field copy
  reads `((unsigned char*)&a)[_j]`, i.e. the pointer object, not the pointee:
  `((unsigned char*)&zT_1.f)[_j] = ((unsigned char*)&a)[_j];`.
- First wrong pass: emitter (hardcoded `&src` in `emitFieldAssign`).

## Desired green contract

`expected.rc` = 0, `expected.txt` empty: the fixture asserts `s.f == {7, 9}`.

Durable path: `repro/mi_matrix/d31_array_param_to_field_xmod/`.
