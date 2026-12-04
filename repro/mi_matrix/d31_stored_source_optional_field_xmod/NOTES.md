# d31_stored_source_optional_field_xmod — D31 GREEN control (stored-source optional field)

**Status:** GREEN control. This is the stored-source counterpart of
`d31_array_param_optional_field_xmod`; it stays correct on v155/F9.

## Shape

`const SO = struct { f: ?[2]i32 };
 fn build(a: [2]i32) SO { const stored: [2]i32 = a; return SO{ .f = stored }; }`.

## Results

- Official Zig 0.17.1: build rc 0, run rc 0, stdout empty.
- Current Z98 v155: dump rc 0, gcc/build rc 0, run rc 0, stdout empty.
- Emitted C: `zT_3.value[_i] = stored[_i];` — correct optional payload copy.
- First wrong pass: none (control).

## Contract

`expected.rc` = 0, `expected.txt` empty.

Durable path: `repro/mi_matrix/d31_stored_source_optional_field_xmod/`.
