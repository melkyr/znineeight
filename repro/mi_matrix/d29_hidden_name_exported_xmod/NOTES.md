# D29 — Hidden array-result parameter collides with an exported C name

**Defect:** D29 (OPEN; ledger `examples/compiler_defects.md` → `## D29`).
**Compiler:** seed v179 `/tmp/p5post_v179/zig1_5_clean` (md5 `0e78817e97d520355ea13406a38c5637`).

## Shape

- `main.zig`: `export var zT_array_result: i32 = 7;` plus internal fixed-array
  return function `fn makeRow(x: i32) [3]i32` reading the exported global in an
  array literal (`[3]i32{ zT_array_result, x, zT_array_result + 1 }`).
- `main` calls `var r: [3]i32 = makeRow(2);` and prints `r[0] r[1] r[2]`.
- Canonical D29 minimal shape from the ledger: the internal fixed-array return
  path names its hidden C result parameter `zT_array_result`, which shadows the
  exported C-visible global inside `makeRow`.

## Commands and observed current RED behavior

```sh
ZIG=/tmp/p5post_v179/zig1_5_clean
rm -rf /tmp/d29_dump
mkdir -p /tmp/d29_dump

"$ZIG" --check repro/mi_matrix/d29_hidden_name_exported_xmod/main.zig
# rc=0, no diagnostic

"$ZIG" -ffast --dump-c89 --output-dir /tmp/d29_dump repro/mi_matrix/d29_hidden_name_exported_xmod/main.zig
# rc=0, no diagnostic; emitted main_3B888AF2.c:
#   int zT_array_result;
#   void Z98_CDECL zF_9EF0EB1D_makeRow(zT_A8BEA500_Arr_int_3 *zT_array_result, int x) {
#       ...
#       zT_2[zT_4] = zT_array_result;      /* hidden pointer, not the global */
#       zT_8 = zT_array_result + zT_7;     /* pointer arithmetic, not 8 */

gcc -m32 -std=c89 -O0 -Wall -Wno-long-long -Wno-pointer-sign \
  -Wno-implicit-function-declaration -I /tmp/d29_dump \
  -c /tmp/d29_dump/main_3B888AF2.c -o /tmp/d29_dump/main_3B888AF2.o
# rc=0 with warnings:
#   main_3B888AF2.c:13:16: warning: assignment to 'int' from 'int (*)[3]' makes integer from pointer without a cast [-Wint-conversion]
#   main_3B888AF2.c:17:10: warning: assignment to 'int' from 'int (*)[3]' makes integer from pointer without a cast [-Wint-conversion]

sh /tmp/d29_dump/build_target.sh linux /tmp/d29_dump/prog
# rc=0 (same pointer-conversion warnings); Built: /tmp/d29_dump/prog

/tmp/d29_dump/prog
# stdout examples across runs:
#   -4377780 2 -4377768   rc=0
#   -8144868 2 -8144856   rc=0
#   -1452084 2 -1452072   rc=0
#   -3707380 2 -3707368   rc=0
# Silent wrong values (low-32-bit pointer-derived garbage varies by ASLR);
# middle element is correct; rc=0.

bash scripts/stdlib/run_fixtures.sh "$ZIG" repro/mi_matrix/d29_hidden_name_exported_xmod
# FAIL repro/mi_matrix/d29_hidden_name_exported_xmod (NONDETERMINISTIC)
# run_fixtures: 0 PASS / 1 FAIL over 1 dirs (rc=1)
```

`-fsafe` control: `"$ZIG" --check -fsafe ...` rc 0 and
`"$ZIG" -fsafe --dump-c89 ...` rc 0 emit the same hidden parameter
`zT_A8BEA500_Arr_int_3 *zT_array_result`; the defect is not mode-specific.

Current RED contract: check/dump rc 0 with no diagnostic; gcc/build rc 0 with
only pointer-conversion warnings; runtime silently prints pointer-derived
garbage instead of `7 2 8` (run rc 0; output varies across runs, runner reports
`NONDETERMINISTIC`).

## Byte-exact GREEN contract

dump/gcc/build/run rc 0; stdout bytes `7 2 8\n`, run rc 0.

`expected.txt`: `7 2 8\n`
`expected.rc`: `0\n`

## Ladder

Canonical exported-var + internal fixed-array-return shape fired on v179
(check/dump rc 0, hidden parameter shadows `export var`, gcc pointer-conversion
warnings only, silent wrong runtime output); no ladder fallback was required.
