> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# d31_nested_array_param_to_global_xmod — D31 fixed repro (F10) (nested parameter -> global)

**Status:** FIXED by F10 (2026-12-04, `af2b5460`; compiler md5
`5e2d498f…`). The former silent wrong copy now builds and runs green; the
pre-F10 repro detail below is preserved as history.

## F10 result (committed)

- Current Z98/F10: dump rc 0, gcc/build rc 0, run rc 0, stdout empty.
- The fixture's assertion now passes; the former wrong-copy panic no longer
  fires.

## Shape

`var gm: [2][2]i32; fn store(a: [2][2]i32) void { gm = a; }`; the value is checked
through a by-value function.

## Oracle / compiler results

- Official Zig 0.17.1: build rc 0, run rc 0, stdout empty.
- Pre-F10 Z98 v155: dump rc 0, gcc/build rc 0, run rc 133 — **silent** wrong code
  (`panic: p23 nested global`).
- Emitted C (global array store path in `c89_emit.zig`):
  `((unsigned char*)&zG_gm)[_i] = ((unsigned char*)&a)[_i];` — reads the C-adjusted
  parameter's pointer object instead of the pointed-to rows.
- First wrong pass: emitter (hardcoded `&src` on the nested global store path).

## Desired green contract

`expected.rc` = 0, `expected.txt` empty: `gm` becomes `{{1,2},{3,4}}`.

Durable path: `repro/mi_matrix/d31_nested_array_param_to_global_xmod/`.
