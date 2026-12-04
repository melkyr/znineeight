# d31_stored_source_controls_xmod — D31 stored-source controls

**Status:** GREEN control. Stored array sources stay correct on v155/F9.

## Covered shapes (stored source, not a C-adjusted parameter)

- 1D stored array -> struct field
- nested stored array -> struct field
- 1D stored array -> indexed global row
- nested stored array -> indexed global row
- 1D stored array -> pointer-to-struct field
- 1D stored array -> local
- 1D stored array -> global
- by-value `for` over a stored nested array

Union payload and nested pointer-to-struct field stores are explicitly **not**
green controls: they also fail with a stored source (see the separate union and
ptr-field D31 cases), so those sinks are not parameter-source-only.

## Results

- Official Zig 0.17.1: build rc 0, run rc 0, stdout empty.
- Current Z98 v155: dump rc 0, gcc/build rc 0, run rc 0, stdout empty.
- First wrong pass: none (control).

## Contract

`expected.rc` = 0, `expected.txt` empty.

Durable path: `repro/mi_matrix/d31_stored_source_controls_xmod/`.
