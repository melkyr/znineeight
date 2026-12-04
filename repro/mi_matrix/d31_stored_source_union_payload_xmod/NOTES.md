# d31_stored_source_union_payload_xmod — D31 open repro (stored-source union payload)

**Status:** OPEN (D31 family / union-payload sink). This is the stored-source
counterpart of `d31_array_param_union_payload_xmod`; it is not parameter-only.

## Shape

`const U = union(enum) { f: [2]i32, n: i32 };
 fn build(a: [2]i32) U { const stored: [2]i32 = a; return U{ .f = stored }; }`.

## Oracle / compiler results

- Official Zig 0.17.1: build rc 0, run rc 0, stdout empty.
- Current Z98 v155: dump rc 0, gcc/build rc 1 — **loud** C89 build failure.
- Emitted C: `zT_2.payload.f._0 = stored;` — illegal array assignment.
- First wrong pass: emitter (union payload assignment does not use the structural
  copy helper).

## Desired green contract

`expected.rc` = 0, `expected.txt` empty: the payload equals `{5, 8}`.

Durable path: `repro/mi_matrix/d31_stored_source_union_payload_xmod/`.
