# D34 — Indirect destination `out.* = fallible() catch { noreturn(); }` emits `aggregate = pointer`

**Defect:** D34 (OPEN; ledger `examples/compiler_defects.md` → `## D34`).
**Compiler:** seed v179 `/tmp/p5post_v179/zig1_5_clean` (md5 `0e78817e97d520355ea13406a38c5637`).

## Shape

- `main.zig`: `S = struct { a: i32 }`, `die() noreturn` calls
  `std.os.exit(0)`, `f() error{Bad}!S` returns `S{ .a = 7 }`.
- `decode(out: *S)` performs `out.* = f() catch { die(); };`.
- `main` calls `decode(&s)` and prints `D34=` + `s.a` + `\n`.

The success return keeps the runtime contract observable, while the emitted
unreachable catch path still contains the faulty `zT_3 = out;` pointer-to-
aggregate assignment.

## Commands and observed current RED behavior

```sh
ZIG=/tmp/p5post_v179/zig1_5_clean

bash scripts/stdlib/run_fixtures.sh "$ZIG" repro/mi_matrix/d34_catch_noreturn_indirect_xmod
# FAIL repro/mi_matrix/d34_catch_noreturn_indirect_xmod (GCCFAIL)
# run_fixtures: 0 PASS / 1 FAIL over 1 dirs (rc=1)

"$ZIG" --check -ffast repro/mi_matrix/d34_catch_noreturn_indirect_xmod/main.zig
# rc=0

"$ZIG" -ffast --dump-c89 --output-dir /tmp/d34_dump repro/mi_matrix/d34_catch_noreturn_indirect_xmod/main.zig
# dump rc=0, no diagnostic; emitted main_34C30F9A.c contains in decode:
#     z_bb_1: ;
#     zF_D86296D1_die();
#     zT_3 = out;              /* pointer assigned to struct temp */
#     goto z_bb_3;

gcc -m32 -std=c89 -O0 -Wall -Wno-long-long -Wno-pointer-sign \
  -Wno-implicit-function-declaration -I /tmp/d34_dump \
  -c /tmp/d34_dump/main_34C30F9A.c -o /tmp/d34_main.o
# rc=1
# /tmp/d34_dump/main_34C30F9A.c:39:12: error: incompatible types when assigning to type 'zT_D60C1322_S' from type 'zT_D60C1322_S *'
```

Current RED contract: dump/check rc 0 with no diagnostic; gcc rc 1
(`aggregate = pointer`).

## Byte-exact GREEN contract

Dump/gcc/build/run rc 0; stdout bytes `D34=7\n`, run rc 0.

`expected.txt`: `D34=7\n`
`expected.rc`: `0\n`

## Ladder

Canonical indirect-destination catch/noreturn aggregate shape fired on v179
(dump rc 0 + gcc aggregate=pointer error); no ladder fallback was required.
