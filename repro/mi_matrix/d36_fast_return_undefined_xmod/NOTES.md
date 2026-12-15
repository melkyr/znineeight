# D36 — `-ffast` lowers aggregate `return undefined` to a scalar zero

**Defect:** D36 (OPEN; ledger `examples/compiler_defects.md` → `## D36`).
**Compiler:** seed v179 `/tmp/p5post_v179/zig1_5_clean` (md5 `0e78817e97d520355ea13406a38c5637`).

## Shape

- `main.zig`: `S = struct { a: i32, b: i32 }`, `f() S { return undefined; }`.
- `main` calls `const s = f();`, includes `if (s.a == 123456) {}` (canonical
  aggregate use), then prints `D36=ok\n`.
- `S` is the canonical aggregate struct shape from the ledger.

## Commands and observed current RED behavior

```sh
ZIG=/tmp/p5post_v179/zig1_5_clean
rm -rf /tmp/d36_dump_fast /tmp/d36_dump_safe
mkdir -p /tmp/d36_dump_fast /tmp/d36_dump_safe

bash scripts/stdlib/run_fixtures.sh "$ZIG" repro/mi_matrix/d36_fast_return_undefined_xmod
# FAIL repro/mi_matrix/d36_fast_return_undefined_xmod (GCCFAIL)
# run_fixtures: 0 PASS / 1 FAIL over 1 dirs (rc=1)

"$ZIG" --check -ffast repro/mi_matrix/d36_fast_return_undefined_xmod/main.zig
# rc=0

"$ZIG" -ffast --dump-c89 --output-dir /tmp/d36_dump_fast repro/mi_matrix/d36_fast_return_undefined_xmod/main.zig
# rc=0, no diagnostic; emitted main_F93229C2.c contains in f:
#     zT_D60C1322_S zT_0;
#     zT_0 = 0;                 /* scalar zero assigned to aggregate */
#     return zT_0;

gcc -m32 -std=c89 -O0 -Wall -Wno-long-long -Wno-pointer-sign \
  -Wno-implicit-function-declaration -I /tmp/d36_dump_fast \
  -c /tmp/d36_dump_fast/main_F93229C2.c -o /tmp/d36_fast_main.o
# rc=1
# /tmp/d36_dump_fast/main_F93229C2.c:5:12: error: incompatible types when assigning to type 'zT_D60C1322_S' from type 'int'
```

Current RED contract: `-ffast` check/dump rc 0 with no diagnostic; gcc rc 1
(`aggregate = int`; scalar `zT_0 = 0;`).

## `-fsafe` control pass

```sh
"$ZIG" --check -fsafe repro/mi_matrix/d36_fast_return_undefined_xmod/main.zig
# rc=0

"$ZIG" -fsafe --dump-c89 --output-dir /tmp/d36_dump_safe repro/mi_matrix/d36_fast_return_undefined_xmod/main.zig
# rc=0, no diagnostic; emitted main_F93229C2.c contains in f:
#     zT_D60C1322_S zT_0;
#     zig_poison_fill((void*)&zT_0, (unsigned int)sizeof zT_0);
#     return zT_0;

gcc -m32 -std=c89 -O0 -Wall -Wno-long-long -Wno-pointer-sign \
  -Wno-implicit-function-declaration -I /tmp/d36_dump_safe \
  -c /tmp/d36_dump_safe/main_F93229C2.c -o /tmp/d36_safe_main.o
# rc=0

sh /tmp/d36_dump_safe/build_target.sh linux /tmp/d36_dump_safe/prog
# rc=0; Built: /tmp/d36_dump_safe/prog

/tmp/d36_dump_safe/prog
# stdout: D36=ok
# rc=0
```

## Byte-exact GREEN contract

`-ffast` dump/gcc/build/run rc 0 and `-fsafe` dump/gcc/build/run rc 0; stdout
bytes `D36=ok\n`, run rc 0.

`expected.txt`: `D36=ok\n`
`expected.rc`: `0\n`

## Ladder

Canonical struct `return undefined` shape fired on v179 (`-ffast` dump rc 0 with
`zT_0 = 0;` + gcc `aggregate = int` error; `-fsafe` control dump/gcc/build/run
pass); no ladder fallback was required.
