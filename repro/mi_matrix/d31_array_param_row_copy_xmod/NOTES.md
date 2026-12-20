> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# d31_array_param_row_copy_xmod — D31 fixed repro (F10) (row copy from array parameter)

**Status:** FIXED by F10 (2026-12-04, `af2b5460`; compiler md5
`5e2d498f…`). The former silent wrong copy now builds and runs green; the
pre-F10 repro detail below is preserved as history.

## F10 result (committed)

- Current Z98/F10: dump rc 0, gcc/build rc 0, run rc 0, stdout empty.
- The fixture's assertion now passes; the former wrong-copy panic no longer
  fires.

## Shape

`fn rowNested(a: [2][2][2]i32) [2][2]i32 { const r: [2][2]i32 = a[1]; return r; }`.

## Oracle / compiler results

- Official Zig 0.17.1: build rc 0, run rc 0, stdout empty.
- Pre-F10 Z98 v155: dump rc 0, gcc/build rc 0, run rc 133 — **silent** wrong code
  (`panic: p13 nested row copy`).
- Emitted C: `zT_3 = &a[zT_2];` then
  `((unsigned char*)&r)[_i] = ((unsigned char*)&zT_3)[_i];` — `&zT_3` copies the
  pointer object instead of the pointed-to row bytes.
- First wrong pass: emitter (row/array load copy path takes `&src` for a pointer
  temp). A stored-source control also fails (the same sink is not parameter-only).

## Desired green contract

`expected.rc` = 0, `expected.txt` empty: the copied row equals `{{1,2},{3,4}}`.

Durable path: `repro/mi_matrix/d31_array_param_row_copy_xmod/`.
