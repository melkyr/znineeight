> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# d31_value_union_stores_xmod — D31 F10 sink fixture (value struct + untagged union)

**Status:** FIXED by F10 (2026-12-04, `af2b5460`; compiler md5
`5e2d498f…`). Legal Zig 0.17.1; the generated C now builds and runs green, so
this is no longer a loud C89 failure. The pre-F10 repro detail below is
preserved as history.

## F10 result (committed)

- Current Z98/F10: dump rc 0, gcc/build rc 0, run rc 0, stdout empty.
- The fixture's assertions now pass; the bogus `.f_` designator and plain array
  assignment are gone.

## Shape

A nested value struct field (`local.f = a; s.* = local;`) and an untagged union
array store (`u.f = a; return u;`).

## Results

- Official Zig 0.17.1 (`/tmp/i9_array_sources/zig-x86_64-linux-0.17.1/zig`):
  build rc 0, run rc 0, stdout empty, stderr empty.
- Pre-F10 Z98 v155 (seed fixed point `edaa9547d769ef6791bb5ff612b636a6`):
  dump rc 0, generated-C build rc 1, run NA (`0/1/NA`).
- Emitted C compiled with the canonical `-m32 -std=c89` flags fails because the
  value struct emits a nonexistent designator and the untagged union emits a
  plain array assignment:
  - `local.f_[_j] = a[_j];` -> `'zT_61029304_SN' has no member named 'f_'`
  - `u.f = a;` -> `assignment to expression with array type`

## First wrong pass

**Emitter sink.** `.store_field` emits the bogus value-struct `local.f_` form and
the untagged-union plain assignment instead of a classified forced-byte array
copy. See the I10 root-cause contract.

## Contract

`expected.rc` = 0, `expected.txt` empty.

Durable path: `repro/mi_matrix/d31_value_union_stores_xmod/`.
