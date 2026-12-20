> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# D38 — Cross-module unqualified top-level constant resolves to first emitted module

**Defect:** D38 (OPEN; ledger `examples/compiler_defects.md` → `## D38`).
**Compiler:** seed v179 `/tmp/p5post_v179/zig1_5_clean` (md5 `0e78817e97d520355ea13406a38c5637`).

## Shape

Hostile import order: `main.zig` imports `mod_a.zig` before `mod_b.zig`. Each
local module declares same-named top-level constants and distinct arrays:

- `mod_a.zig`: `K: usize = 4`, `Q: u32 = 3329`, `A = struct { cells: [K]u8 }`,
  distinct `vals = [_]u32{10,11,12,13}`, `qval()` returns `@intCast(u32, Q)`.
- `mod_b.zig`: `K: usize = 8`, `Q: u32 = 8380417`, `B = struct { cells: [K]u8 }`,
  distinct `vals = [_]u32{20..27}`, `qval()` returns `@intCast(u32, Q)`.
- `main.zig`: prints `D38=` + `@sizeOf(a.A)` + `@sizeOf(b.B)` + `a.qval()` +
  `b.qval()`.

## Commands and observed current RED behavior

```sh
ZIG=/tmp/p5post_v179/zig1_5_clean

bash scripts/stdlib/run_fixtures.sh "$ZIG" repro/mi_matrix/d38_cross_module_const_order_xmod
# FAIL repro/mi_matrix/d38_cross_module_const_order_xmod (STDOUT-MISMATCH)
# run_fixtures: 0 PASS / 1 FAIL over 1 dirs (rc=1)

"$ZIG" --check -ffast repro/mi_matrix/d38_cross_module_const_order_xmod/main.zig
# rc=0

"$ZIG" -ffast --output-dir /tmp/d38_main repro/mi_matrix/d38_cross_module_const_order_xmod/main.zig
# dump rc=0; emitted mod_b.qval() contains `return (unsigned int)(3329);` and
# @sizeOf(b.B) folds to 4 (mod_a.K) instead of 8
# (cd /tmp/d38_main && sh build_target.sh linux prog && ./prog)
# stdout bytes: `D38=4 4 3329 3329\n`, run rc=0
```

Current RED contract: prints `D38=4 4 3329 3329\n`, rc 0; second module leaks
first module's `K=4` (array size 4 instead of 8) and `Q=3329` (instead of
8380417).

Reverse import order probe under `/tmp` (same modules, `main.zig` imports `mod_b`
before `mod_a`) prints `D38rev=8 8 8380417 8380417\n`, rc 0, confirming the leak
tracks the first emitted module and import order must not matter.

## Byte-exact GREEN contract

`expected.txt`: `D38=4 8 3329 8380417\n`
`expected.rc`: `0\n`

## Ladder

Canonical hostile import-order local-module shape fired on v179 (first-module
`K`/size and `Q` leak); no ladder fallback was required.

## F10a–F10d closure (2026-12-16)

Historical seed v179 RED evidence above is preserved. Fixed on candidate
`/tmp/z98-f-plan/f10d/hop2/zig1_hop2` (md5
`2981cae618af0969d0543e84e7c3ff75`, hop2 == hop3; F10a `6b1dc978`, F10b
`3c2827be`, F10c `73ff063a`): type evaluator owning-module LBPE + iterative
module-alias chain fixes `[K]`; shared `comptime_eval` LBPE fixes `Q`;
`const_init_eval` propagates declaration owner; `phase_ComptimeEvaluation`
guards function locals; `lowerSwitchCaseItemConstDecl`/`ConstValue`/iterative
`steps < 16` enum alias walk thread declaration owners. Out-of-scope
`c89_emit.zig`/`name_mangler.zig` and type-name/module-alias fallback scans are
untouched; no qualified `comptime_eval` field access folding added.

Observed GREEN both `-ffast` and `-fsafe`, 3× deterministic:
- `main.zig`: rc 0, stdout `D38=4 8 3329 8380417\n` (run_fixtures/run_crypto_safe PASS).
- emitted C: `zig_special_types.h` has `Arr_unsigned_char_4 cells` and
  `Arr_unsigned_char_8 cells`; `mod_b` has `(unsigned int)(8380417)`, `mod_a`
  `(unsigned int)(3329)`.
- `regress/`: `d38_k_only_sizes` `4 8`; `reverse_order_main`
  `D38rev=4 8 3329 8380417`; `qualified_chain_ok` `9`; `qualified_nested_pub_ok`
  `7`; `qualified_nested_nonpub_reject` rc 2 `error[3007]` 0 `.c`;
  `qualified_nonmodule_base_reject` rc 2 `error[3050]` 0 `.c`;
  `switch_unqualified_main` `else`; `switch_qualified_main` `derived tag`;
  `switch_own_main` `own`; `switch_enum_alias_main` `red`;
  `switch_hidden_main` `--check` rc 0, emit rc 2 `error[3007]`, 0 `.c`;
  `expr_constinit_scalar_xmod` `9`; `expr_untyped_module_xmod`
  `-1294967296`.

Closure battery: corpus D37 `FAIL → OK` only mover vs F9; frozen-1124 0
emitted-C movers; 18 authorized non-frozen movers listed in `EXPECTED_FAIL.md`;
pins 478/1124 unchanged; eight emission pins unchanged; `test_semantic_bin`
PASS both modes.
