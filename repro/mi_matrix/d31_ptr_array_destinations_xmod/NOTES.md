> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# d31_ptr_array_destinations_xmod — D31 pointer-to-array array-value destinations

**Status:** durable regression coverage for the F10 pointer-to-array array-value
branches that had no corpus case before Task 24b. Verified green on the final
F11/Task 24b compiler (md5 `9b0f17fb245692bd4a93bc8008d4ef7c`, seed v156).

## Covered shapes

- `.assign_index` pointer-to-array destination: `p[0] = a` where
  `p: *[2][2]i32`, so the indexed destination element is `[2]i32`.
- `.store` pointer-to-array dereference destination: `p.* = a` where
  `p: *[2][2]i32`, so the destination is the whole nested array.

Both forms are legal Zig and write through the pointer to the original storage.
The fixture also checks the untouched sibling row for the indexed form and both
rows after the whole-array store.

A separate `tuple_source.zig` is a fail-closed negative control: a legal
non-D24 tuple value assigned to an array field (`const t = .{ 7, 9 }; const s =
S{ .a = t };`) must ICE, never silently zero-fill the field.

## Results

- Official Zig 0.17.1: build rc 0, run rc 0, stdout empty.
- Z98/F10/F11 (final Task 24b compiler `9b0f17fb…`): dump rc 0, gcc/build rc
  0, run rc 0, stdout empty.
- `tuple_source.zig` on Z98: dump fails closed with
  `internal: array field source is not an array value` (`error[3043]` ICE).

## Contract

`expected.rc` = 0, `expected.txt` empty. `tuple_source.zig` is gated as
`dump_fail` on the fail-closed ICE message.

Durable path: `repro/mi_matrix/d31_ptr_array_destinations_xmod/`.
