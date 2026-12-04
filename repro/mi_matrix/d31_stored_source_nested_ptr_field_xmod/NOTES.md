# d31_stored_source_nested_ptr_field_xmod — D31 open repro (stored-source nested `*S` field)

**Status:** OPEN (D31 family / nested pointer-to-struct field store). This is the
stored-source counterpart of `d31_array_param_to_ptr_field_xmod`; it is not
parameter-only.

## Shape

`fn store(s: *S, a: [2][2]i32) void { const stored: [2][2]i32 = a;
 s.f = stored; }` with `S.f: [2][2]i32`.

## Oracle / compiler results

- Official Zig 0.17.1: build rc 0, run rc 0, stdout empty.
- Current Z98 v155: dump rc 0, gcc/build rc 1 — **loud** C89 build failure.
- Emitted C: `s->f = stored;` — illegal array assignment (`.store_field` nested
  array arm).
- First wrong pass: emitter (`.store_field` array arm does not use the structural
  copy helper).

## Desired green contract

`expected.rc` = 0, `expected.txt` empty: the field equals `{{1,2},{3,4}}`.

Durable path: `repro/mi_matrix/d31_stored_source_nested_ptr_field_xmod/`.
