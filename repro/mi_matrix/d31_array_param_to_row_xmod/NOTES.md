> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# d31_array_param_to_row_xmod — D31 fixed repro (F10) (1D array parameter -> indexed row)

**Status:** FIXED by F10 (2026-12-04, `af2b5460`; compiler md5
`5e2d498f…`). The former silent wrong copy now builds and runs green; the
pre-F10 repro detail below is preserved as history.

## F10 result (committed)

- Current Z98/F10: dump rc 0, gcc/build rc 0, run rc 0, stdout empty.
- The fixture's assertion now passes; the former wrong-copy panic no longer
  fires.

## Shape

`var rows: [2][2]i32; fn store(a: [2]i32) void { rows[0] = a; }`; the fixture also
checks that the sibling row is untouched.

## Oracle / compiler results

- Official Zig 0.17.1: build rc 0, run rc 0, stdout empty.
- Pre-F10 Z98 v155: dump rc 0, gcc/build rc 0, run rc 133 — **silent** wrong code
  (`panic: p03 row 1d`).
- Emitted C (`.assign_index`, `sf/src/c89_emit.zig:8095-8136`):
  `((unsigned char*)&zG_rows[zT_2])[_i] = ((unsigned char*)&a)[_i];` — the source
  is `&a` (pointer object) instead of `a` (the adjusted parameter's pointee).
- First wrong pass: emitter (hardcoded `&src` in `.assign_index`).

## Desired green contract

`expected.rc` = 0, `expected.txt` empty: row 0 becomes `{5, 6}`, row 1 stays `{40, 50}`.

Durable path: `repro/mi_matrix/d31_array_param_to_row_xmod/`.
