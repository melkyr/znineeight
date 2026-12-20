> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# d31_array_param_union_payload_xmod — D31 fixed repro (F10) (1D parameter -> union payload)

**Status:** FIXED by F10 (2026-12-04, `af2b5460`; compiler md5
`5e2d498f…`). The former loud C89 build failure now builds and runs green; the
pre-F10 repro detail below is preserved as history.

## F10 result (committed)

- Current Z98/F10: dump rc 0, gcc/build rc 0, run rc 0, stdout empty.
- The fixture's assertion now passes; no illegal C array assignment is emitted.

## Shape

`const U = union(enum) { f: [2]i32, n: i32 };
 fn build(a: [2]i32) U { return U{ .f = a }; }`.

## Oracle / compiler results

- Official Zig 0.17.1: build rc 0, run rc 0, stdout empty.
- Pre-F10 Z98 v155: dump rc 0, gcc/build rc 1 — **loud** C89 build failure.
- Emitted C: `zT_1.payload.f._0 = a;` — illegal array assignment.
- First wrong pass: emitter (union payload assignment does not use the structural
  copy helper). A stored-source union payload fails the same way, so this sink is
  not parameter-source-specific.

## Desired green contract

`expected.rc` = 0, `expected.txt` empty: the payload equals `{5, 8}`.

Durable path: `repro/mi_matrix/d31_array_param_union_payload_xmod/`.
