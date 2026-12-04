# d31_nested_array_param_to_row_xmod — D31 open repro (nested array parameter -> indexed row)

**Status:** OPEN (D31). Current Z98 v155 silently mis-copies the parameter source.

## Shape

`var cube: [2][2][2]i32; fn store(a: [2][2]i32) void { cube[1] = a; }`; the fixture
also checks that row 0 is untouched.

## Oracle / compiler results

- Official Zig 0.17.1: build rc 0, run rc 0, stdout empty.
- Current Z98 v155: dump rc 0, gcc/build rc 0, run rc 133 — **silent** wrong code
  (`panic: p04 row nested`).
- Emitted C (`.assign_index`, `sf/src/c89_emit.zig:8095-8136`):
  `((unsigned char*)&zG_cube[zT_2])[_i] = ((unsigned char*)&a)[_i];` — again `&a`
  is the C-adjusted pointer object, not the pointed-to nested rows.
- First wrong pass: emitter (hardcoded `&src` in `.assign_index`).

## Desired green contract

`expected.rc` = 0, `expected.txt` empty: `cube[1]` becomes `{{1,2},{3,4}}`, row 0
stays untouched.

Durable path: `repro/mi_matrix/d31_nested_array_param_to_row_xmod/`.
