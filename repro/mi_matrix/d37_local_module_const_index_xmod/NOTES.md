> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# D37 — Cross-module function-local name collision in an array index expression

**Defect:** D37 (OPEN; ledger `examples/compiler_defects.md` → `## D37`).
**Compiler:** seed v179 `/tmp/p5post_v179/zig1_5_clean` (md5 `0e78817e97d520355ea13406a38c5637`).

## Shape

- `helper.zig`: imported module constant `pub const count: u32 = 61;`.
- `main.zig`: local `var count: usize = 0;` indexes an 8-element array in
  `out[count] = all[i];` (with `out`/`all` 8-element `u32` arrays).

## Commands and observed current RED behavior

```sh
ZIG=/tmp/p5post_v179/zig1_5_clean

bash scripts/stdlib/run_fixtures.sh "$ZIG" repro/mi_matrix/d37_local_module_const_index_xmod
# FAIL repro/mi_matrix/d37_local_module_const_index_xmod (DUMP-RC2)
# run_fixtures: 0 PASS / 1 FAIL over 1 dirs (rc=1)

"$ZIG" --check -ffast repro/mi_matrix/d37_local_module_const_index_xmod/main.zig
# stdout: Z98 Compiler 2026 (map: off)
# stderr:
# repro/mi_matrix/d37_local_module_const_index_xmod/main.zig:14:12: error[3062]: index 61 outside array of length 8
#         out[count] = all[i];
#             ^^^^^
# rc=2

"$ZIG" -ffast --dump-c89 --output-dir /tmp/d37_dump repro/mi_matrix/d37_local_module_const_index_xmod/main.zig
# same error[3062] at main.zig:14:12; rc=2; no emitted C
```

Current RED contract: dump/check rc 2 with `error[3062]: index 61 outside array
of length 8`, binding local `count` to imported `helper.count = 61`.

## Byte-exact GREEN contract

With the local `count` bound to the local variable, the fixture prints
`D37=8 36 61\n` (count 8; sum 1+2+...+8 = 36; imported `helper.count` = 61) and
rc 0.

`expected.txt`: `D37=8 36 61\n`
`expected.rc`: `0\n`

## Ladder

Canonical imported-constant/local-index shape fired on v179 (`error[3062]`); no
ladder fallback was required.

## F10a–F10d closure (2026-12-16)

Historical seed v179 RED evidence above is preserved. Fixed on candidate
`/tmp/z98-f-plan/f10d/hop2/zig1_hop2` (md5
`2981cae618af0969d0543e84e7c3ff75`, hop2 == hop3; F10b `3c2827be`, F10c
`73ff063a`): shared `comptime_eval` LBPE declines foreign-module fallback,
`semaComptimeEvalInit` binds local runtime bindings, `phase_ComptimeEvaluation`'s
flat per-function guard keeps local `count` unbound from foreign
`helper.count`, and slice-bound fold consumers inherit LBPE (parenthesized
runtime bounds decline, preserving `-fsafe` traps).

Observed GREEN both `-ffast` and `-fsafe`, 3× deterministic:
- `main.zig`: rc 0, stdout `D37=8 36 61\n` (run_fixtures/run_crypto_safe PASS).
- emitted `main` C: runtime `(int)count` cast at the print site and `(int)61`
  for `helper.count`; no bogus `61` index fold.
- `regress/expr_local_runtime_index_ok` `runtime-index-ok`;
  `expr_local_chain_oob_reject` rc 2 `error[3062]` (local const chain still folds);
  `expr_float_own_ok` `float-own-ok`; `expr_operand_ok` `operand-ok`;
  `expr_float_runtime_narrow_reject`/`expr_float_cond_arm_reject` rc 2
  `error[3000]`; `slice_paren_ident_main`/`slice_paren_cast_main` fast rc 0
  `len=-5\n`, safe SIGTRAP rc 133 empty stdout; `stdlib_pathfind_plus_xmod`
  golden passes both modes with runtime `count` emitted C (authorized F10b
  mover, unchanged runtime golden).

Closure battery: corpus D37 `FAIL → OK`, no other class mover vs F9;
frozen-1124 0 movers; 18 authorized non-frozen emitted-C movers listed in
`EXPECTED_FAIL.md`; pins 478/1124 unchanged; eight pins unchanged.
