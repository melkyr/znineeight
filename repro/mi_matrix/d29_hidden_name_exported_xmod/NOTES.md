> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# D29 — Hidden array-result parameter collides with an exported C name

**Defect:** D29 (CLOSED 2026-12-16, D29/F5 `fix(c89): reserve Z98_ array result name and reject conflicts`).
**Compiler fixed point:** `/tmp/z98-f-plan/f5/zig1_5_clean` (md5 `66498e65434d59f876cf01939c3bb45a`).
**Historical RED compiler:** seed v179 `/tmp/p5post_v179/zig1_5_clean` (md5 `0e78817e97d520355ea13406a38c5637`).

## Shape

- `main.zig`: `export var zT_array_result: i32 = 7;` plus internal fixed-array
  return function `fn makeRow(x: i32) [3]i32` reading the exported global in an
  array literal (`[3]i32{ zT_array_result, x, zT_array_result + 1 }`).
- `main` calls `var r: [3]i32 = makeRow(2);` and prints `r[0] r[1] r[2]`.
- Canonical D29 minimal shape: the internal fixed-array return path previously
  named its hidden C result parameter `zT_array_result`, which shadowed the
  exported C-visible global inside `makeRow`.

## Historical RED behavior (seed v179)

```sh
ZIG=/tmp/p5post_v179/zig1_5_clean
"$ZIG" --check repro/mi_matrix/d29_hidden_name_exported_xmod/main.zig      # rc=0, no diagnostic
mkdir -p /tmp/d29_dump
"$ZIG" -ffast --dump-c89 --output-dir /tmp/d29_dump repro/mi_matrix/d29_hidden_name_exported_xmod/main.zig
# rc=0; emitted C: int zT_array_result; and
# void Z98_CDECL zF_9EF0EB1D_makeRow(zT_A8BEA500_Arr_int_3 *zT_array_result, int x)
# gcc rc=0 with two -Wint-conversion warnings; runtime printed ASLR-varying
# pointer-derived garbage instead of 7 2 8.
bash scripts/stdlib/run_fixtures.sh "$ZIG" repro/mi_matrix/d29_hidden_name_exported_xmod
# FAIL (NONDETERMINISTIC); 0 PASS / 1 FAIL
bash scripts/stdlib/run_crypto_safe.sh "$ZIG" repro/mi_matrix/d29_hidden_name_exported_xmod
# FAIL (RUN1-STDOUT-MISMATCH, e.g. -6462096 2 -6462095); 0 PASS / 1 FAIL
```

RED reserved-name probes (same seed): module and block-scope `export`/`extern`
`Z98_*` forms were accepted/mis-emitted (`check`/`dump` rc 0, 5 `.c` for module
and block var/const forms); block-scope `export fn`/`extern fn` hit the old
generic `error[3020]` unhandled-node path, and block `extern var` hit
`error[3014]`; none emitted the required reserved-name `error[3000]`.

## D29/F5 implementation (Option H2)

- All four hidden array-result literal sites in `sf/src/c89_emit.zig` now spell
  `Z98_array_result`: signature (`*Z98_array_result`), `.ret_void`
  (`(*Z98_array_result)`), `.ret` (`(*Z98_array_result)`), and `.tail_call`
  (`Z98_array_result`). No `name_mangler.zig`, runtime-header, DCE, or array
  transport edits; no `__` rule changes.
- `semanticAnalyzerGateReservedCName` in `sf/src/semantic_analyzer.zig` rejects
  module- and block-scope `export`/`extern` declarations whose identifier starts
  with `Z98_`, with a marked level-0 `error[3000]` and exact messages:
  `exported symbol name '<name>' uses compiler-reserved 'Z98_' prefix` and
  `extern symbol name '<name>' uses compiler-reserved 'Z98_' prefix`.
  It is invoked from the module declaration loop in `sf/src/main.zig` and from
  the statement walker for `var_decl` and a new `fn_decl` handling branch.
- Accepted `export`/`extern` symbols remain ABI-exact. Non-exported user
  locals/parameters beginning `Z98_` continue through the existing
  `isRuntimeReservedName` remangle (`Z98_array_result` -> `z_Z98_array_result`).

## Probes (`regress/`)

- Module rejected forms: `reserved_export_var_module.zig`,
  `reserved_export_const_module.zig`, `reserved_export_fn_module.zig`,
  `reserved_extern_var_module.zig`, `reserved_extern_fn_module.zig`.
- Block-scope rejected forms: `reserved_export_var_block.zig`,
  `reserved_export_const_block.zig`, `reserved_export_fn_block.zig`,
  `reserved_extern_var_block.zig`, `reserved_extern_fn_block.zig`.
- Accepted controls: `accepted_user_local_param.zig` (user parameter and local
  named `Z98_array_result`; prints `5 6 7 41 42 43\n`) and
  `accepted_export_zT_array_result.zig` (`export var zT_array_result` stays
  `int zT_array_result;`, prints `7 2 8\n`).

## GREEN closure (both `-ffast` and `-fsafe`)

- Canonical `run_fixtures.sh` fast: `PASS`, `1 PASS / 0 FAIL`, stdout
  `7 2 8\n`, rc 0, warning-clean C89.
- Canonical `run_crypto_safe.sh` safe: `PASS`
  (`md5=adf6c5cc3d659687a47a87bb4e250fe5 rc=0`), `1 PASS / 0 FAIL`.
- Emitted C contains `int zT_array_result;` and hidden
  `... *Z98_array_result` signature/return copy, with no old hidden spelling in
  D25/tail outputs; same-type tail forward emits
  `zF_7B7A7318_pass(Z98_array_result, ...)`.
- Each reserved probe: `--check` and `--dump-c89` rc 2, 0 `.c`, exactly one
  `error[3000]`, exact message matched, in both `-ffast` and `-fsafe`; block
  `export fn`/`extern fn` rejection works through the new branch.
- Accepted controls: both modes dump/build/run rc 0, GCC `-Werror` clean;
  `accepted_user_local_param` prints `5 6 7 41 42 43\n` and emitted C shows
  `Z98_array_result` hidden parameter plus `z_Z98_array_result` user
  parameter/local; `accepted_export_zT_array_result` prints `7 2 8\n` and
  emits `int zT_array_result;`.
- Existing controls: `I8_hidden_name_exported_collision` and
  `I9_array_sources/d29_hidden_name_field` empty/`7 2 8` green both modes;
  `F2_array_transport/array_result_name_collision.zig` prints `5 6 7` both
  modes; `F2_exported` and `F2_extern` remain fail-closed (`declared as
  function returning an array`); `extern "c" fn __errno_location` and
  `test_name_mangle_bin` controls unchanged.
- Closure/gates: build `hop1 == hop2 == 66498e65434d59f876cf01939c3bb45a`,
  explicit `hop3` identical (`hop2 == hop3`); `gate_compiler_defects.sh`
  `DEFECT GATE OK`; `gate_lower_depth.sh` all 8 pins unchanged and
  `LOWER_DEPTH GATE OK`; `gate_warn_clean.sh` OK; `check_emit_support.sh` 9/9;
  `verify_stdlib.sh` 478 PASS / 0 FAIL, crosscheck 10/10, `STDLIB GATE OK`;
  full corpus classify 1461 dirs byte-identical to F4 (0 movers; D29 canonical
  was already compile-classified `OK` because gcc only warned), frozen-1124
  0 movers, `scripts/stdlib/expected_dirs.txt` 478 entries unchanged.

## Byte-exact GREEN contract

dump/gcc/build/run rc 0; stdout bytes `7 2 8\n`, run rc 0, 0 warnings.

`expected.txt`: `7 2 8\n`
`expected.rc`: `0\n`
