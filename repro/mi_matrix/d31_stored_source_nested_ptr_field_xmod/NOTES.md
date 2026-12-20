> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# d31_stored_source_nested_ptr_field_xmod — D31 fixed repro (F10) (stored-source nested `*S` field)

**Status:** FIXED by F10 (2026-12-04, `af2b5460`; compiler md5
`5e2d498f…`). This stored-source counterpart now builds and runs green; the
pre-F10 repro detail below is preserved as history.

## F10 result (committed)

- Current Z98/F10: dump rc 0, gcc/build rc 0, run rc 0, stdout empty.
- The fixture's assertion now passes; no illegal C array assignment is emitted.

## Shape

`fn store(s: *S, a: [2][2]i32) void { const stored: [2][2]i32 = a;
 s.f = stored; }` with `S.f: [2][2]i32`.

## Oracle / compiler results

- Official Zig 0.17.1: build rc 0, run rc 0, stdout empty.
- Pre-F10 Z98 v155: dump rc 0, gcc/build rc 1 — **loud** C89 build failure.
- Emitted C: `s->f = stored;` — illegal array assignment (`.store_field` nested
  array arm).
- First wrong pass: emitter (`.store_field` array arm does not use the structural
  copy helper).

## Desired green contract

`expected.rc` = 0, `expected.txt` empty: the field equals `{{1,2},{3,4}}`.

Durable path: `repro/mi_matrix/d31_stored_source_nested_ptr_field_xmod/`.
