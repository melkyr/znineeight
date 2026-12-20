> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# d31_array_param_for_value_xmod — D31 GREEN control (by-value `for` over parameter)

**Status:** GREEN control. This shape was already correct before F10 and
remains green after F10.

## F10 result (committed)

- Current Z98/F10: dump rc 0, gcc/build rc 0, run rc 0, stdout empty.

## Shape

`for (a) |row| { ... }` over a nested array parameter (the `emitBaseIdxAccess`
decay-3 by-value row item).

## Results

- Official Zig 0.17.1: build rc 0, run rc 0, stdout empty.
- Pre-F10 Z98 v155: dump rc 0, gcc/build rc 0, run rc 0, stdout empty.
- Emitted C: `((unsigned char*)&row)[_i] = ((unsigned char*)&a[zT_6])[_i];` —
  correct for the nested C-adjusted parameter.
- First wrong pass: none (control).

## Contract

`expected.rc` = 0, `expected.txt` empty.

Durable path: `repro/mi_matrix/d31_array_param_for_value_xmod/`.
