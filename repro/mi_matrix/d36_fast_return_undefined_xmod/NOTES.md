> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# D36 — `-ffast` lowers aggregate `return undefined` to a scalar zero

**Defect:** D36 (CLOSED by D36/F3 typed aggregate undefined return helper;
historical OPEN provenance retained below). Ledger `examples/compiler_defects.md`
→ `## D36`.
**Fixed compiler (F3):** `/tmp/z98-f-plan/f3/zig1_5_clean` (self-host fixed
point `04cfb11fc683a0e0a3ec22cd67fe1001`, hop2 == hop3).
**Historical baseline compiler:** seed v179 `/tmp/p5post_v179/zig1_5_clean`
(md5 `0e78817e97d520355ea13406a38c5637`).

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

## F3 GREEN behavior (D36 typed aggregate undefined return helper)

**Fixed compiler:** `/tmp/z98-f-plan/f3/zig1_5_clean` (self-host fixed point
`04cfb11fc683a0e0a3ec22cd67fe1001`, hop2 == hop3).

`sf/src/lower.zig` adds `lowerTypedUndefined(self, target_type) u32`: `-fsafe`
emits `.poison_init`; `-ffast` emits typed `.undefined_const` only for
`array_type`, otherwise leaves the hoisted temp unwritten for the emitter's
`= 0`/`= {0}` declaration initializer. `lowerStmtLeafVarDecl` now calls the
helper for typed-local `undefined` initializers (emitted C byte-identical), and
`lowerStmtLeafReturn` uses it only for direct `undefined_literal` aggregate
return types; scalar direct returns keep the existing path.

Controls under `regress/`: `direct_struct.zig`, `direct_slice.zig`,
`direct_array.zig` (direct aggregate return `undefined`), plus
`typed_local_struct.zig`, `typed_local_slice.zig`, `typed_local_array.zig`
(typed-local controls) and `direct_scalar.zig` (scalar control). Each prints
only a status line (`<name>=ok\n`) and exits rc 0.

Both modes (`-ffast`, `-fsafe`) for canonical + all seven controls: emit/gcc/
build/run rc 0, 3x deterministic, GCC `-Werror` clean. Emitted C:

- direct struct: fast `zT_D60C1322_S zT_0 = {0}; return zT_0;`; safe same decl +
  `zig_poison_fill((void*)&zT_0, (unsigned int)sizeof zT_0);`.
- direct slice: fast `zT_8F083A69_Slice_zT_0B42B2F8_u zT_0 = {0}; return zT_0;`;
  safe full-size `zig_poison_fill` of the `Slice` temp.
- direct array: fast typed element loop `zT_0[_i] = 0;` (4 iterations) then
  hidden-result copy; safe full-size `zig_poison_fill` of `zT_0`, then copy.
- typed-local struct/slice/array and direct scalar: main `.c` byte-identical to
  F2 baseline in both modes (scalar fast retains `int zT_0; zT_0 = 0;`).

Canonical: `run_fixtures.sh` PASS (`D36=ok\n`, rc 0) and `run_crypto_safe.sh`
PASS (md5 `0c6e93fa7d10c619529d2656d8b859fb`, rc 0). Adjacent controls
`safe_undefined_direct_xmod`, `safe_undefined_agg_xmod`,
`safe_undefined_poison_xmod`, `undef_arr_struct_literal`,
`tu_uninit_data_void`, and `array_inferred_len_decl_reject_xmod` unchanged
(emitted main C identical to F2; scalar/aggregate poison-vs-zero outputs
unchanged; array reject stays 5 x `error[3000]`, rc 2). Full corpus classify
1461 dirs: only `repro/mi_matrix/d36_fast_return_undefined_xmod` moves
`FAIL -> OK`; frozen-1124 has 0 movers, `expected_dirs.txt` stays 478, and
all 8 `gate_lower_depth.sh` pins hold. `gate_compiler_defects.sh`,
`gate_lower_depth.sh`, `gate_warn_clean.sh`, and `check_emit_support.sh` (9/9)
all PASS.
