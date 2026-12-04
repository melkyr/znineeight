# d31_array_param_to_ptr_field_xmod — D31 open repro (nested parameter -> pointer-to-struct field)

**Status:** OPEN (D31). Current Z98 v155 emits invalid C (loud build failure).

## Shape

`fn store(s: *S, a: [2][2]i32) void { s.f = a; }` with `S.f: [2][2]i32`.

## Oracle / compiler results

- Official Zig 0.17.1: build rc 0, run rc 0, stdout empty.
- Current Z98 v155: dump rc 0, gcc/build rc 1 — **loud** C89 build failure.
- Emitted C (`.store_field`, `sf/src/c89_emit.zig:8431-8505`):
  `s->f = a;` (array assignment) / `s->f[_j] = a[_j];` for the nested arm; C89
  forbids array assignment, and the loop form assigns a row array to a row array.
- First wrong pass: emitter (`.store_field` array arm does not use the structural
  copy helper / source form).

## Desired green contract

`expected.rc` = 0, `expected.txt` empty: the fixture asserts `s.f == {{1,2},{3,4}}`.

Durable path: `repro/mi_matrix/d31_array_param_to_ptr_field_xmod/`.
