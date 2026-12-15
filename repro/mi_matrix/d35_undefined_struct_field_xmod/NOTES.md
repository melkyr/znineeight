# D35 — `undefined` non-int struct-literal field emits `field = int temp`

**Defect:** D35 (OPEN; ledger `examples/compiler_defects.md` → `## D35`).
**Compiler:** seed v179 `/tmp/p5post_v179/zig1_5_clean` (md5 `0e78817e97d520355ea13406a38c5637`).

## Shape

- `main.zig`: `S = struct { a: i32, b: []const u8 }`.
- `main` declares `var s: S = undefined;`, then assigns
  `s = S{ .a = 1, .b = undefined };`, prints `s.a` (`1`) and `\n`.

This is the canonical smallest affected shape from the ledger: a struct-literal
field initialized with `undefined` where the field type is a non-`int` slice.

## Commands and observed current RED behavior

```sh
ZIG=/tmp/p5post_v179/zig1_5_clean
rm -rf /tmp/d35_dump && mkdir -p /tmp/d35_dump

bash scripts/stdlib/run_fixtures.sh "$ZIG" repro/mi_matrix/d35_undefined_struct_field_xmod
# FAIL repro/mi_matrix/d35_undefined_struct_field_xmod (GCCFAIL)
# run_fixtures: 0 PASS / 1 FAIL over 1 dirs (rc=1)

"$ZIG" --check -ffast repro/mi_matrix/d35_undefined_struct_field_xmod/main.zig
# rc=0

"$ZIG" --dump-c89 --output-dir /tmp/d35_dump repro/mi_matrix/d35_undefined_struct_field_xmod/main.zig
# dump rc=0, no diagnostic; emitted main_26AB8832.c contains:
#     int zT_5;
#     ...
#     zig_poison_fill((void*)&zT_5, (unsigned int)sizeof zT_5);
#     zT_2.b = zT_5;           /* slice field = int temp */

gcc -m32 -std=c89 -O0 -Wall -Wno-long-long -Wno-pointer-sign \
  -Wno-implicit-function-declaration -I /tmp/d35_dump \
  -c /tmp/d35_dump/main_26AB8832.c -o /tmp/d35_main.o
# rc=1
# /tmp/d35_dump/main_26AB8832.c:21:14: error: incompatible types when assigning to type 'zT_8F083A69_Slice_zT_0B42B2F8_u' from type 'int'
```

The `-ffast` dump used by `run_fixtures.sh` emits `zT_5 = 0;` instead of
`zig_poison_fill`, but the same `int` temporary is assigned to `zT_2.b`, so gcc
fails with the same incompatible-type error.

Current RED contract: check/dump rc 0 with no diagnostic; gcc rc 1
(`slice = int`).

## Byte-exact GREEN contract

Dump/gcc/build/run rc 0; stdout bytes `1\n`, run rc 0.

`expected.txt`: `1\n`
`expected.rc`: `0\n`

## Ladder

Canonical `S{ .a = 1, .b = undefined }` shape fired on v179 (dump default rc 0
with `zig_poison_fill` on the `int` temp + gcc `slice = int` error; runner
GCCFAIL); no ladder fallback was required.
