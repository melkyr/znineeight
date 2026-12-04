# d31_ptr_array_destinations_xmod — D31 pointer-to-array array-value destinations

**Status:** durable regression coverage for the F10 pointer-to-array array-value
branches that had no corpus case before Task 24b. Correct on F10 and expected to
stay green.

## Covered shapes

- `.assign_index` pointer-to-array destination: `p[0] = a` where
  `p: *[2][2]i32`, so the indexed destination element is `[2]i32`.
- `.store` pointer-to-array dereference destination: `p.* = a` where
  `p: *[2][2]i32`, so the destination is the whole nested array.

Both forms are legal Zig and write through the pointer to the original storage.
The fixture also checks the untouched sibling row for the indexed form and both
rows after the whole-array store.

## Results

- Official Zig 0.17.1: build rc 0, run rc 0, stdout empty.
- Z98/F10: dump rc 0, gcc/build rc 0, run rc 0, stdout empty.

## Contract

`expected.rc` = 0, `expected.txt` empty.

Durable path: `repro/mi_matrix/d31_ptr_array_destinations_xmod/`.
