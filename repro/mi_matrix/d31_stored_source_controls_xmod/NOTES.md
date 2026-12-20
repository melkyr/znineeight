> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# d31_stored_source_controls_xmod — D31 stored-source controls

**Status:** GREEN control. Stored array sources were correct before F10 and stay
correct after F10.

## F10 result (committed)

- Current Z98/F10: dump rc 0, gcc/build rc 0, run rc 0, stdout empty.

## Covered shapes (stored source, not a C-adjusted parameter)

- 1D stored array -> struct field
- nested stored array -> struct field
- 1D stored array -> indexed global row
- nested stored array -> indexed global row
- 1D stored array -> pointer-to-struct field
- 1D stored array -> local
- 1D stored array -> global
- by-value `for` over a stored nested array

Stored-source cases with separate durable repros (all fixed by F10):

- row copy -> `repro/mi_matrix/d31_stored_source_row_copy_xmod/` (was silent);
- union payload -> `repro/mi_matrix/d31_stored_source_union_payload_xmod/`
  (was loud C89);
- nested pointer-to-struct field ->
  `repro/mi_matrix/d31_stored_source_nested_ptr_field_xmod/` (was loud C89);
- optional field -> `repro/mi_matrix/d31_stored_source_optional_field_xmod/`
  (green control).

These sinks are not parameter-source-only.

## Results

- Official Zig 0.17.1: build rc 0, run rc 0, stdout empty.
- Pre-F10 Z98 v155: dump rc 0, gcc/build rc 0, run rc 0, stdout empty.
- First wrong pass: none (control).

## Contract

`expected.rc` = 0, `expected.txt` empty.

Durable path: `repro/mi_matrix/d31_stored_source_controls_xmod/`.
