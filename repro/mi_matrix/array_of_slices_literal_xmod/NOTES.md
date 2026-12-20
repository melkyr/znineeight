> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# D30 — String-literal element cannot coerce to a slice in an untyped array literal

**Defect:** D30 (CLOSED by D30/F4; ledger `examples/compiler_defects.md` → `## D30`).
**Fixed compiler (F4):** `/tmp/z98-f-plan/f4/zig1_5_clean` (self-host fixed
point `c186ca9b9048b2b252cb8866e5a50277`, hop2 == hop3).
**Historical baseline compiler:** seed v179 `/tmp/p5post_v179/zig1_5_clean`
(md5 `0e78817e97d520355ea13406a38c5637`).

## Shape

- `main.zig`: global `var a: [2][]const u8 = .{ "alpha\r\n", "beta\r\n" };`.
- `main` writes `a[0]`, `'|'`, and `a[1]` through `std.io`.
- Canonical D30 minimal shape from the ledger: an untyped array literal with
  expected element type `[]const u8` and string-literal elements.

## Commands and observed historical RED behavior (seed v179)

```sh
ZIG=/tmp/p5post_v179/zig1_5_clean
rm -rf /tmp/d30_dump
mkdir -p /tmp/d30_dump

"$ZIG" --check -ffast repro/mi_matrix/array_of_slices_literal_xmod/main.zig
# rc=0, no diagnostic

"$ZIG" -ffast --dump-c89 --output-dir /tmp/d30_dump repro/mi_matrix/array_of_slices_literal_xmod/main.zig
# rc=0, no diagnostic; emitted main_3F2C7C11.c __module_init:
#     zT_1 = (unsigned char*)"alpha\r\n";
#     zT_2 = 0;
#     zT_0[zT_2] = zT_1;        /* slice element = unsigned char* pointer */
#     zT_3 = (unsigned char*)"beta\r\n";
#     zT_4 = 1;
#     zT_0[zT_4] = zT_3;
#     { unsigned int _i = 0; while (_i < 2) { zG_E40C292C_a[_i] = zT_0[_i]; _i++; } }

gcc -m32 -std=c89 -O0 -Wall -Wno-long-long -Wno-pointer-sign \
  -Wno-implicit-function-declaration -I /tmp/d30_dump \
  -c /tmp/d30_dump/main_3F2C7C11.c -o /tmp/d30_main.o
# rc=1
# /tmp/d30_dump/main_3F2C7C11.c:38:18: error: incompatible types when assigning to type 'zT_8F083A69_Slice_zT_0B42B2F8_u' from type 'unsigned char *'
# /tmp/d30_dump/main_3F2C7C11.c:41:18: error: incompatible types when assigning to type 'zT_8F083A69_Slice_zT_0B42B2F8_u' from type 'unsigned char *'

bash scripts/stdlib/run_fixtures.sh "$ZIG" repro/mi_matrix/array_of_slices_literal_xmod
# FAIL repro/mi_matrix/array_of_slices_literal_xmod (GCCFAIL)
# run_fixtures: 0 PASS / 1 FAIL over 1 dirs (rc=1)
```

The fixture no longer emits the stale header's bare C array assignment
(`array = array` / gcc `assignment to expression with array type`): the
array-to-global copy now uses the forced-byte loop. The current GCCFAIL is
the D30 string-literal→slice element coercion failure (`slice = unsigned char*`).

Current RED contract: check/dump rc 0 with no diagnostic; gcc rc 1
(`slice = pointer`); runner `GCCFAIL`.

## Ladder

Canonical expected-element-type slice array fired on v179 for the documented
D30 reason (missing string-literal→slice element coercion), though the old
bare-array-assignment gcc symptom is gone. The prescribed ladder was still run
(probes under `/tmp/d30_ladder/`) and recorded:

| Attempt | Shape | Outcome on v179 |
|---------|-------|-----------------|
| canonical global expected-type `.{ }` | existing `main.zig` | check/dump rc 0; gcc rc 1 `slice = unsigned char*` (2 sites) |
| local expected-type `.{ }` | `var a: [2][]const u8 = .{ ... }` in `main` | check/dump rc 0; gcc rc 1 same `slice = unsigned char*` |
| typed global array literal | `[2][]const u8{ "alpha\r\n", "beta\r\n" }` | check/dump rc 0; gcc rc 1 same `slice = unsigned char*` |
| explicit element types via `@as` | `. { @as([]const u8, "..."), ... }` | check/dump rc 0; gcc rc 1 `conversion to non-scalar type requested` (same slice coercion gap) |
| param slice array | global array passed to `fn show(x: [2][]const u8)` | check/dump rc 0; gcc rc 1 same `slice = unsigned char*` in `__module_init`; typed-slice control (`s0`/`s1: []const u8`) dump/gcc/build/run rc 0, stdout exact |
| string variant (shorter, no CRLF) | `.{ "aa", "bb" }` | check/dump rc 0; gcc rc 1 same `slice = unsigned char*` |
| untyped inferred (no expected type) | `const a = .{ "alpha\r\n", "beta\r\n" }` | check/dump/gcc/build/run rc 0; C type is tuple of `unsigned char*`, prints exact bytes (does not exercise expected slice coercion) |
| typed-slice workaround | `const s0/s1: []const u8` then array `.{ s0, s1 }` | check/dump/gcc/build/run rc 0; stdout exact bytes |
| direct slice control | `const s: []const u8 = "alpha\r\n";` | check/dump/gcc/build/run rc 0; stdout `alpha\r\n` |

No replacement fixture was needed: the canonical fixture still demonstrates
D30's documented string-literal→slice element-coercion defect.

## Byte-exact GREEN contract

dump/gcc/build/run rc 0; stdout bytes `alpha\r\n|beta\r\n` (14 bytes:
`61 6c 70 68 61 0d 0a 7c 62 65 74 61 0d 0a`), run rc 0.

`expected.txt`: raw `alpha\r\n|beta\r\n` (CRLF bytes)
`expected.rc`: `0\n`

## D30/F4 fix and verified GREEN behavior

F4 (`fix(sema): record string-literal array element slice coercion`) adds
`recordStringLiteralArrayElemSliceCoercion` in `sf/src/semantic_analyzer.zig`
and calls it at the two array-literal child-resolution boundaries
(`semanticAnalyzerResolveTupleLiteral`, `semanticAnalyzerResolveArrayInit`).
For a direct `string_literal` child under a known slice element expectation
whose resolved source is a pointer to a known `u8` array, it requires the
existing qualifier, assignability, and `classifyCoercion == array_to_slice`
checks to accept and records the existing `array_to_slice` coercion on the
child via `tryRecordCoercion`. The child's resolved `*const [N]u8` type is
preserved so existing lowering emits the real-length slice.

Fixed compiler: `/tmp/z98-f-plan/f4/zig1_5_clean` (self-host fixed point
`c186ca9b9048b2b252cb8866e5a50277`, hop2 == hop3). Both `-ffast` and `-fsafe`:
canonical `run_fixtures.sh` PASS and `run_crypto_safe.sh` PASS (standard
`alpha\r\n|beta\r\n`, rc 0, 3x deterministic). Emitted C for both canonical
elements carries `zT_3 = 7;` / `zT_7 = 6;` and `.ptr`/`.len` slice stores
before `assign_index`, with no pointer-to-slice assignment.

Controls under `regress/`: `local_untyped.zig`, `typed_global.zig`,
`param_adjacent.zig`, and `short_strings.zig`. On seed v179 all four are RED
(dump rc 0, gcc fail `slice = unsigned char*`); post-F4 both modes emit/gcc/
build/run rc 0, 3x deterministic, with exact outputs `alpha\r\n|beta\r\n`
(14 bytes) for the first three and `aa|bb\n` for `short_strings.zig`; emitted
C uses lengths 7/6 and 2/2 respectively. Adjacent controls
`array_of_struct_literal_xmod`, `module_untyped_array_init_ok_xmod`,
`multiarray_literal_init_xmod`, `m4_array_to_slice_len_xmod`,
`slice_of_array_xmod`, `slice_of_slice_xmod`, const-init fixtures
`stdlib_multipart_scan_xmod`, `stdlib_qr_encode_xmod`, `stdlib_qr_large_xmod`,
`stdlib_time_sync_gate_xmod`, `stdlib_x509_verify_xmod`,
`stdlib_x509_chain_constraints_xmod`, and qualifier/no-broadening controls
`const_field_decay_reject_xmod`, `stdlib_const_field_decay_ok_xmod`,
`volatile_drop_array_slice_xmod`, `nonliteral_ptr_to_slice_xmod`,
`bareptr_to_slice_ctx_xmod` have byte-identical emitted C and identical
outputs/diagnostics vs the F3 compiler.
