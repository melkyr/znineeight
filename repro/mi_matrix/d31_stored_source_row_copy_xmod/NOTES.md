> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# d31_stored_source_row_copy_xmod — D31 fixed repro (F10) (stored-source row copy)

**Status:** FIXED by F10 (2026-12-04, `af2b5460`; compiler md5
`5e2d498f…`). This stored-source counterpart now builds and runs green; the
pre-F10 repro detail below is preserved as history.

## F10 result (committed)

- Current Z98/F10: dump rc 0, gcc/build rc 0, run rc 0, stdout empty.
- The fixture's assertion now passes; the former wrong-copy panic no longer
  fires.

## Shape

`fn rowCopy(a: [2][2]i32) [2]i32 { const stored: [2][2]i32 = a;
const r: [2]i32 = stored[0]; return r; }`.

## Oracle / compiler results

- Official Zig 0.17.1: build rc 0, run rc 0, stdout empty.
- Pre-F10 Z98 v155: dump rc 0, gcc/build rc 0, run rc 133 — **silent** wrong code
  (`panic: p26 stored row copy`).
- Emitted C: `zT_4 = &stored[zT_3];` then `r[_i] = zT_4[_i];`; the row load
  treats the row pointer as scalar elements, so the copy is wrong. GCC accepts it
  with warnings, hence the silent runtime failure.
- First wrong pass: emitter (row/array load copy path).

## Desired green contract

`expected.rc` = 0, `expected.txt` empty: the copied row equals `{1, 2}`.

Durable path: `repro/mi_matrix/d31_stored_source_row_copy_xmod/`.
