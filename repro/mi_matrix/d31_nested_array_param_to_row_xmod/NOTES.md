> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# d31_nested_array_param_to_row_xmod — D31 fixed repro (F10) (nested array parameter -> indexed row)

**Status:** FIXED by F10 (2026-12-04, `af2b5460`; compiler md5
`5e2d498f…`). The former silent wrong copy now builds and runs green; the
pre-F10 repro detail below is preserved as history.

## F10 result (committed)

- Current Z98/F10: dump rc 0, gcc/build rc 0, run rc 0, stdout empty.
- The fixture's assertion now passes; the former wrong-copy panic no longer
  fires.

## Shape

`var cube: [2][2][2]i32; fn store(a: [2][2]i32) void { cube[1] = a; }`; the fixture
also checks that row 0 is untouched.

## Oracle / compiler results

- Official Zig 0.17.1: build rc 0, run rc 0, stdout empty.
- Pre-F10 Z98 v155: dump rc 0, gcc/build rc 0, run rc 133 — **silent** wrong code
  (`panic: p04 row nested`).
- Emitted C (`.assign_index`, `sf/src/c89_emit.zig:8095-8136`):
  `((unsigned char*)&zG_cube[zT_2])[_i] = ((unsigned char*)&a)[_i];` — again `&a`
  is the C-adjusted pointer object, not the pointed-to nested rows.
- First wrong pass: emitter (hardcoded `&src` in `.assign_index`).

## Desired green contract

`expected.rc` = 0, `expected.txt` empty: `cube[1]` becomes `{{1,2},{3,4}}`, row 0
stays untouched.

Durable path: `repro/mi_matrix/d31_nested_array_param_to_row_xmod/`.
