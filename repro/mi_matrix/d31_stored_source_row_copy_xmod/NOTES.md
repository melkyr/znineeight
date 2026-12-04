# d31_stored_source_row_copy_xmod — D31 open repro (stored-source row copy)

**Status:** OPEN (D31 family / general row-copy sink). This is the stored-source
counterpart of `d31_array_param_row_copy_xmod`; it is not parameter-only.

## Shape

`fn rowCopy(a: [2][2]i32) [2]i32 { const stored: [2][2]i32 = a;
const r: [2]i32 = stored[0]; return r; }`.

## Oracle / compiler results

- Official Zig 0.17.1: build rc 0, run rc 0, stdout empty.
- Current Z98 v155: dump rc 0, gcc/build rc 0, run rc 133 — **silent** wrong code
  (`panic: p26 stored row copy`).
- Emitted C: `zT_4 = &stored[zT_3];` then `r[_i] = zT_4[_i];`; the row load
  treats the row pointer as scalar elements, so the copy is wrong. GCC accepts it
  with warnings, hence the silent runtime failure.
- First wrong pass: emitter (row/array load copy path).

## Desired green contract

`expected.rc` = 0, `expected.txt` empty: the copied row equals `{1, 2}`.

Durable path: `repro/mi_matrix/d31_stored_source_row_copy_xmod/`.
