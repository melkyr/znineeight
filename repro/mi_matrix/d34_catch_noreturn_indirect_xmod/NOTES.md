> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# D34 — Indirect destination `out.* = fallible() catch { noreturn(); }` emits `aggregate = pointer`

**Defect:** D34 (CLOSED by F9, 2026-12-16; operator-approved Option B; ledger `examples/compiler_defects.md` → `## D34`).
**Historical compiler:** seed v179 `/tmp/p5post_v179/zig1_5_clean` (md5 `0e78817e97d520355ea13406a38c5637`).

## Shape (unchanged negative fixture)

- `main.zig`: `S = struct { a: i32 }`, `die() noreturn` calls
  `std.os.exit(0)`, `f() error{Bad}!S` returns `S{ .a = 7 }`.
- `decode(out: *S)` performs `out.* = f() catch { die(); };`.
- `main` calls `decode(&s)` and prints `D34=` + `s.a` + `\n`.

The historical success-path contract kept the runtime failure observable while
the unreachable catch path contained the faulty `zT_3 = out;` pointer-to-
aggregate assignment.

## Historical seed-v179 RED evidence (preserved)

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

Historical runtime GREEN contract (former `expected.txt` `D34=7\n`,
`expected.rc` `0\n`; tracked in R2 commit): retired by operator Option B
because `die()` is an unproved wrapper call. The two golden files were removed
by F9; the original source `main.zig` is preserved unchanged as a clean
front-end negative test.

## F9 / Option B contract (GREEN)

- Consumed non-void `catch` requires every reachable continuing handler path to
  supply a compatible payload value. Direct `@exit`/`@panic`/`unreachable`/
  `return`/outward resolved `break`/`continue` close their paths; unproved
  wrapper calls reject; unknown proof is not divergence. Option B adds no
  interprocedural proof, callee AST re-faulting, or sink loop.
- Effects-only `_ = catch` / statement-root catch keeps effects with no payload
  join temp/read; demand propagates through transparent parentheses, handler
  blocks/branch tails (`if`/`switch`), and nested catches. `E!void` retains its
  no-payload-obligation path.
- Diagnostic: level-0 `error[3000]` `catch fallback can continue without a
  value required by this catch` on the offending fallback/tail (empty block:
  block span; R2: `die()` tail line 7), once per offending catch.
- Durable gate: `D34_catch_consumed_reject` in
  `scripts/compiler/gate_compiler_defects.sh` checks `-fsafe`/`-ffast` across
  `--check`, normal `-o` emit, and `--dump-c89 --output-dir` in fresh isolated
  CWD/destination pairs: rc 2, exactly one missing-value `error[3000]` at the
  handler tail, and only the whitelisted pre-sema scratch files (no C, headers,
  build scripts, executables, symlinks, unexpected entries, or wildcard
  exceptions). Corpus class moves `FAIL → GREEN` with zero `.c`.
- Positive direct-terminator and matrix controls live under `regress/`
  (`direct_terminators_ok`, `direct_exit_error`, `direct_return_ok`,
  `effects_discard_ok`, `effects_statement_roots_ok`, `effects_switch_mixed_ok`,
  `effects_empty_handler_ok`, `nested_*`, `nested_right_assoc_*`, `id_arg_reject`,
  `handler_assign_end_reject`, `handler_prefix_discard_tail_ok`,
  `if_branch_*`, `if_runtime_*`, `switch_branch_*`, `switch_const_*`,
  `switch_missing_else_primary`, `local_break_*`, `outward_transfer_ok`,
  `return_operand_reject`, `mismatch_fallback_reject`, `module_*`,
  `module_imported_reexport_wrapper_reject`, `wrong_arity_primary`,
  `wrong_binding_primary`, `adjacent_try_orelse_ok`). `direct_panic_forced` is a
  compile-only positive control (forced trap rc 133 / stderr `panic: forced`,
  unchanged from baseline).


## R2 commit / ladder

Historical R2 commit `5bad3e22e404945e095f0f4b626c98844209d986`; canonical
indirect-destination catch/noreturn aggregate shape fired on v179 without a
ladder fallback. F9 replaces the runtime oracle with diagnostic GREEN; the
durable gate also runs the direct-terminator positive/regression probes in both
modes.
