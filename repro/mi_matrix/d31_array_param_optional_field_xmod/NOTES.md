> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# d31_array_param_optional_field_xmod — D31 GREEN control (1D parameter -> optional field)

**Status:** GREEN control. This shape was already correct before F10 and
remains green after F10.

## F10 result (committed)

- Current Z98/F10: dump rc 0, gcc/build rc 0, run rc 0, stdout empty.

## Shape

`const SO = struct { f: ?[2]i32 }; fn build(a: [2]i32) SO { return SO{ .f = a }; }`.

## Results

- Official Zig 0.17.1: build rc 0, run rc 0, stdout empty.
- Pre-F10 Z98 v155: dump rc 0, gcc/build rc 0, run rc 0, stdout empty.
- Emitted C (`.wrap_optional`/optional field path):
  `zT_2.value[_i] = a[_i];` — correct for the 1D C-adjusted parameter.
- First wrong pass: none (control).

## Contract

`expected.rc` = 0, `expected.txt` empty.

Durable path: `repro/mi_matrix/d31_array_param_optional_field_xmod/`.
