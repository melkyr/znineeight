# D30 — String-literal element cannot coerce to a slice in an untyped array literal

**Defect:** D30 (OPEN; ledger `examples/compiler_defects.md` → `## D30`).
**Compiler:** seed v179 `/tmp/p5post_v179/zig1_5_clean` (md5 `0e78817e97d520355ea13406a38c5637`).

## Shape

- `main.zig`: global `var a: [2][]const u8 = .{ "alpha\r\n", "beta\r\n" };`.
- `main` writes `a[0]`, `'|'`, and `a[1]` through `std.io`.
- Canonical D30 minimal shape from the ledger: an untyped array literal with
  expected element type `[]const u8` and string-literal elements.

## Commands and observed current RED behavior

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
