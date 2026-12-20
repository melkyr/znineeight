> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# D33 — `@intCast` binds same-named parameter to imported module const

**Defect:** D33 (OPEN; ledger `examples/compiler_defects.md` → `## D33`).
**Compiler:** seed v179 `/tmp/p5post_v179/zig1_5_clean` (md5 `0e78817e97d520355ea13406a38c5637`).

## Shape

- `scope_other.zig`: `pub const max_pixels: i32 = 4000000;` and `Image = struct { w: i32 }`.
- `scope_mid.zig`: imports `scope_other.zig`, defines
  `pub fn f(src: []const u8, max_pixels: i32) i32` with
  `if (npix > @intCast(i64, max_pixels)) return 1;` where `npix: i64 = 7`.
- `main.zig`: prints `D33=` + `scope_mid.f("x", 5)` + `\n`.

## Commands and observed current RED behavior

```sh
ZIG=/tmp/p5post_v179/zig1_5_clean

bash scripts/stdlib/run_fixtures.sh "$ZIG" repro/mi_matrix/d33_intcast_param_shadow_xmod
# FAIL repro/mi_matrix/d33_intcast_param_shadow_xmod (STDOUT-MISMATCH)
# run_fixtures: 0 PASS / 1 FAIL over 1 dirs (rc=1)

"$ZIG" --check -ffast repro/mi_matrix/d33_intcast_param_shadow_xmod/main.zig
# rc=0

"$ZIG" -ffast --output-dir /tmp/d33_main repro/mi_matrix/d33_intcast_param_shadow_xmod/main.zig
# dump rc=0; emitted scope_mid C contains `(void)max_pixels;` and compares
# `npix > (zT_C69B2266_i64)(4000000)` instead of the parameter
# (cd /tmp/d33_main && sh build_target.sh linux prog && ./prog)
# stdout bytes: `D33=0\n`, run rc=0
```

Current RED contract: prints `D33=0\n`, rc 0 (parameter cap 5 discarded, imported
`max_pixels=4000000` used; expected `7 > 5` returns 1).

## Byte-exact GREEN contract

`expected.txt`: `D33=1\n`
`expected.rc`: `0\n`

## Ladder

Canonical two-module parameter/imported-`max_pixels` shape fired on v179
(`D33=0` vs expected `1`); no ladder fallback was required.

## F10a–F10d closure (2026-12-16)

Historical seed v179 RED evidence above is preserved. Fixed on candidate
`/tmp/z98-f-plan/f10d/hop2/zig1_hop2` (md5
`2981cae618af0969d0543e84e7c3ff75`, hop2 == hop3; F10b `3c2827be`, F10c
`73ff063a`): `comptime_eval.zig` gains `ComptimeEval.local_binding_names`/
`local_binding_count` and shared `comptimeEvalResolveIdent` (LBPE: local const
→ local runtime-binding decline → owning module only; fail-closed
`MODULE_ID_NONE`), replacing all five all-module scans; module-const recursion
uses a declaration-owner copy with caller local scopes cleared;
`semaComptimeEvalInit` binds local bindings with count guard;
`const_init_eval.classifyScalar` carries owning module; `phase_ComptimeEvaluation`
adds flat per-function local-binding guard while keeping `local_consts = null`.

Observed GREEN both `-ffast` and `-fsafe`, 3× deterministic:
- `main.zig`: rc 0, stdout `D33=1\n` (run_fixtures/run_crypto_safe PASS).
- emitted `scope_mid` C: casts parameter `((zT_C69B2266_i64)max_pixels)`, with
  no `4000000` in `scope_mid` (only `scope_other`'s own global definition).
- `regress/` probes: `expr_param_index_ok` `param-index-ok`;
  `expr_param_untyped_local` `-1294967296 -1294967296`;
  `local_nested_inferred_ok` `2 3`; `local_container_annotation_ok` `3 3`;
  `local_runtime_var_reject`/`local_param_reject` rc 2 `error[3050]` 0 `.c`;
  `f10c_shadow_{param,local_const,local_var}_reject` rc 2 `error[3057]` only
  (no pre-sema `error[3000]`), 0 `.c`; float/operand/index probes match
  `EXPECTED_FAIL.md` and DR7 §8.2.

Closure battery: corpus only D37 `FAIL → OK` vs F9; frozen-1124 0 movers;
run_fixtures 478 PASS + 10 crosscheck; emit support 9/9; eight pins unchanged;
`test_semantic_bin` PASS both modes; pin counts 478/1124 unchanged.
