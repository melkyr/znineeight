> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# D32 — app-local const shadows imported module const during type resolution

**Defect:** D32 (OPEN; ledger `examples/compiler_defects.md` → `## D32`).
**Compiler:** seed v179 `/tmp/p5post_v179/zig1_5_clean` (md5 `0e78817e97d520355ea13406a38c5637`).

## Shape

- `lib.zig`: `pub const MAX_CELLS: usize = 4;` and `S = struct { cells: [MAX_CELLS]u8, n: u8 }`.
- `main.zig`: app-local `const MAX_CELLS: usize = 1;` imports `lib`, prints
  `D32 main=` + `@sizeOf(lib.S)` + `\n`.
- `control.zig`: same as `main.zig` without the colliding local `MAX_CELLS`;
  prints `@sizeOf(lib.S)` + `\n`.

## Commands and observed current RED behavior

```sh
ZIG=/tmp/p5post_v179/zig1_5_clean

bash scripts/stdlib/run_fixtures.sh "$ZIG" repro/mi_matrix/d32_module_const_shadow_xmod
# FAIL repro/mi_matrix/d32_module_const_shadow_xmod (STDOUT-MISMATCH)
# run_fixtures: 0 PASS / 1 FAIL over 1 dirs (rc=1)

"$ZIG" --check -ffast repro/mi_matrix/d32_module_const_shadow_xmod/main.zig    # rc=0
"$ZIG" --check -ffast repro/mi_matrix/d32_module_const_shadow_xmod/control.zig # rc=0

"$ZIG" -ffast --output-dir /tmp/d32_main repro/mi_matrix/d32_module_const_shadow_xmod/main.zig
# dump rc=0; emitted C folds @sizeOf(lib.S) to 2 and app-local MAX_CELLS to 1
# (cd /tmp/d32_main && sh build_target.sh linux prog && ./prog)
# stdout bytes: `D32 main=2\n`, run rc=0

"$ZIG" -ffast --output-dir /tmp/d32_control repro/mi_matrix/d32_module_const_shadow_xmod/control.zig
# dump rc=0; (cd /tmp/d32_control && sh build_target.sh linux prog && ./prog)
# stdout bytes: `5\n`, run rc=0
```

Current RED contract: main prints `D32 main=2\n` (array length folded from the
app-local `MAX_CELLS=1`), rc 0; control prints `5\n`, rc 0.

## Byte-exact GREEN contract

`expected.txt`: `D32 main=5\n`
`expected.rc`: `0\n`

Control (verified separately): `5\n`, rc 0.

## Ladder

Canonical shape fired on v179 (wrong type size `2` for `main`, correct `5` for
`control`); no ladder fallback was required.

## F10a–F10d closure (2026-12-16)

Historical seed v179 RED evidence above is preserved. Fixed on candidate
`/tmp/z98-f-plan/f10d/hop2/zig1_hop2` (md5
`2981cae618af0969d0543e84e7c3ff75`, hop2 == hop3; F10a commit `6b1dc978`):
`evalConstIntFull` enforces LBPE (local const → local runtime-binding decline →
owning module only; fail-closed `MODULE_ID_NONE`), evaluates module const
initializers under a declaration-owner child env with caller local scopes
cleared, and `evalConstModuleOfExpr` is iterative `[16]u32` with intermediate
`pub` visibility; `symbolLookupAllModules` deleted.

Observed GREEN both `-ffast` and `-fsafe`, 3× deterministic:
- `main.zig`: rc 0, stdout `D32 main=5\n` (run_fixtures/run_crypto_safe PASS).
- `control.zig`: rc 0, stdout `5\n`.
- emitted `zig_special_types.h`: `typedef unsigned char zT_B5AAF170_Arr_unsigned_char_4[4];`.
- `regress/d32_foreign_same_name_control.zig`: rc 0, stdout `5 2`.
- legacy `repro/compiler_defects/D32_module_const_first_match/`: PASS both modes.

Closure battery: D37 sibling moved corpus `FAIL → OK`; frozen-1124 emitted-C
comparison staged F9 vs F10d empty (0 movers); 11 authorized non-frozen
`examples/z98` emitted-C movers from F10a (listed in `EXPECTED_FAIL.md`);
`expected_dirs.txt` 478 and `frozen_1124.txt` 1124 unchanged; eight pins
unchanged; out-of-scope type-name/module-alias scans, `c89_emit.zig`, and
`name_mangler.zig` untouched.
