# d31_nested_array_param_to_global_xmod — D31 open repro (nested parameter -> global)

**Status:** OPEN (D31). Current Z98 v155 silently mis-copies the parameter source.

## Shape

`var gm: [2][2]i32; fn store(a: [2][2]i32) void { gm = a; }`; the value is checked
through a by-value function.

## Oracle / compiler results

- Official Zig 0.17.1: build rc 0, run rc 0, stdout empty.
- Current Z98 v155: dump rc 0, gcc/build rc 0, run rc 133 — **silent** wrong code
  (`panic: p23 nested global`).
- Emitted C (global array store path in `c89_emit.zig`):
  `((unsigned char*)&zG_gm)[_i] = ((unsigned char*)&a)[_i];` — reads the C-adjusted
  parameter's pointer object instead of the pointed-to rows.
- First wrong pass: emitter (hardcoded `&src` on the nested global store path).

## Desired green contract

`expected.rc` = 0, `expected.txt` empty: `gm` becomes `{{1,2},{3,4}}`.

Durable path: `repro/mi_matrix/d31_nested_array_param_to_global_xmod/`.
