# Z98 Compiler Defects F Implementation Plan

**Status:** CLOSED — operator ruling 2026-12-20

Operator ruled this plan finished and closed. Completed work and noted residuals/operator-pending items are accepted; unchecked boxes are SDD bookkeeping, not authorized pending work. Future work requires a new plan. Accepted completion: all F fixes landed and listed defects are closed; residual D21 documentation ledger discrepancy is accepted as documented debt and closed under this ruling.

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Implement the thirteen operator-approved compiler-defect F rulings in strict risk order without expanding scope beyond the approved contracts.

**Architecture:** Each task starts from the committed working state, adds or activates targeted RED probes, makes the narrow compiler change, proves RED→GREEN in both `-fsafe` and `-ffast`, updates only the documentation/ledger scope authorized by its contract, and commits before the next task. D19 is split into five sequential pieces (`F7a`–`F7e`) and the lexical-binding family is split into four sequential pieces (`F10a`–`F10d`). No task may fix an adjacent defect or pre-empt a later task.

**Tech Stack:** Z98 self-hosted compiler (`sf/src/*.zig`), C89 emission, bash fixture/gate scripts, GCC `-m32 -std=c89`, committed seed v179.

**Spec:**
- `docs/superpowers/plans/2026-12-15-compiler-defects-ri-plan.md` (approved rulings and F ordering)
- `.superpowers/sdd/2026-12-15-compiler-defects-ri/DR1-report.md` (D34)
- `.superpowers/sdd/2026-12-15-compiler-defects-ri/DR2-report.md` (D35/D36 helper)
- `.superpowers/sdd/2026-12-15-compiler-defects-ri/DR3-report.md` (D29, operator chose H2)
- `.superpowers/sdd/2026-12-15-compiler-defects-ri/DR4-report.md` (D16, Item 2 only)
- `.superpowers/sdd/2026-12-15-compiler-defects-ri/DR5-report.md` (D19, operator chose Option 5A)
- `.superpowers/sdd/2026-12-15-compiler-defects-ri/DR6-report.md` (D21)
- `.superpowers/sdd/2026-12-15-compiler-defects-ri/DR7-report.md` (D32/D33/D37/D38)
- `.superpowers/sdd/2026-12-15-compiler-defects-ri/I4-report.md` (D36)
- `.superpowers/sdd/2026-12-15-compiler-defects-ri/I6-report.md` (D30)
- `.superpowers/sdd/2026-12-15-compiler-defects-ri/I8-report.md` (D20)

## Global Constraints

- Operator is the only decision authority. Execute only this plan. Any doubt, contradiction, missing prerequisite, unexpected mover, or perceived better alternative is a HARD STOP presented to the operator before continuing.
- Every task's **Authoritative investigation inputs** block is mandatory reading before coding. Treat the cited report contracts/findings as settled evidence; do not re-run root-cause investigations or re-litigate approved rulings. Run only the verification tests required by the task. If source facts or tests contradict the report/plan, HARD STOP to the operator.
- Where a report recommendation conflicts with the operator-approved ruling in `docs/superpowers/plans/2026-12-15-compiler-defects-ri-plan.md:250-261`, the operator-approved ruling governs and the report recommendation is not authorized.
- No context compression during this build session.
- No adjacency fixes, no scope creep, no bulk rebaselining, no silent fixture edits.
- Use `fastedit` after reading the target region immediately before each source edit (`docs/sf/AGENTS.md` §X.7); edit bottom-to-top per file; never use Python/sed/awk/perl or `git checkout` to modify source.
- Reference compiler is rebuilt per the seed model (`release/seed/`); rotate the seed only at plan closeout via `scripts/seed/archive_seed.sh`.
- Build from the repo root with relative `sf/src/main.zig`: `bash scripts/seed/build_from_seed.sh release/seed/zig1-seed.tgz /tmp/z98-f-plan/<task>`. Compiler-changing tasks must gate on the script's `hop2 == hop3` closure line; F1 comment-only work must reproduce the pre-F1 fixed point.
- Both modes are mandatory for every affected runtime/emission fixture: fast via `bash scripts/stdlib/run_fixtures.sh "$ZIG" <dir>` and safe via `bash scripts/stdlib/run_crypto_safe.sh "$ZIG" <dir>`.
- C89 compile gate flags: `gcc -m32 -std=c89 -O0 -Wall -Wno-long-long -Wno-pointer-sign -Wno-implicit-function-declaration`; warning-clean gate uses `scripts/compiler/gate_warn_clean.sh`.
- `scripts/stdlib/expected_dirs.txt` remains 478 entries. `scripts/corpus/frozen_1124.txt` remains 1124 entries; only the explicitly authorized F4 and F8 movers may change. Any other class or emitted-C movement is a HARD STOP.
- Preserve the eight `scripts/compiler/gate_lower_depth.sh` pins except where a task explicitly authorizes a C-mover review; the rulings authorize zero pin moves.
- Do not rotate the seed, modify `release/seed/`, or update historical defect notes/provenance except where a task's contract explicitly authorizes closeout updates.
- For every task: run `git diff --check`, verify the changed-file list is limited to that task's Files block, commit only that task's files, and record the result in `.superpowers/sdd/2026-12-15-compiler-defects-ri/progress.md` through the SDD controller.

## Review Focus

- **Unexpected valid-program movement:** each task runs adjacent accepted controls and reports any emitted-C or corpus class change outside its authorized mover set.
- **False suppression of genuine diagnostics:** D20, D19, and D34 changes must preserve genuine `error[3000]`/other primary diagnostics, including deep parenthesized controls.
- **Hidden array-result ABI:** D29 must update all four literal spelling sites consistently and preserve exported/extern ABI exactness for non-reserved names.
- **Lexical binding without extra folding:** F10 must stop foreign-module fallbacks while keeping `phase_ComptimeEvaluation` linear and preventing runtime local bindings/local consts from becoming newly folded.
- **Seed/fixed-point determinism:** every compiler change must build cleanly from v179, run the required closure, and record the new fixed point without silent rebaselining.

## Common Test Setup

Each task rebuilds its compiler into `/tmp/z98-f-plan/<task>` and uses:

```sh
ZIG=/tmp/z98-f-plan/<task>/zig1_5_clean
```

For diagnostic probes, create a fresh output directory per mode/command and capture stdout/stderr/rc separately:

```sh
mkdir -p /tmp/z98-f-plan/<task>/out
"$ZIG" --check -ffast <entry> >check.out 2>check.err; echo $?
mkdir -p /tmp/z98-f-plan/<task>/dump
"$ZIG" -ffast --dump-c89 --output-dir /tmp/z98-f-plan/<task>/dump <entry> >dump.out 2>dump.err; echo $?
```

Expected reject probes must return rc 2, emit zero `.c` files, and have empty stdout unless their task states otherwise.

---

### Task F1: D21 stale oracle documentation cleanup

**Authoritative investigation inputs (read before coding; do not re-investigate):**
- Read `.superpowers/sdd/2026-12-15-compiler-defects-ri/DR6-report.md` §§1–10 (verified 26-file census, naming/provenance/category rules, edit points, acceptance checks, historical exclusions).
- Operator-approved D21 ruling: `docs/superpowers/plans/2026-12-15-compiler-defects-ri-plan.md:253`.
- Treat these findings/contracts as settled evidence. Run only this task's verification tests. If a test or source fact contradicts the report/plan, HARD STOP to operator.

**Files:**
- Modify: the 26 tracked files listed in DR6 §7:
  - `sf/src/semantic_analyzer.zig`, `sf/src/diagnostics.zig`, `sf/src/lower.zig`, `sf/src/c89_emit.zig`, `sf/src/comptime_eval.zig`, `sf/src/type_resolver.zig`, `sf/src/std_fmt.zig`, `sf/src/tests/test_semantic_bin.zig`
  - `sf/docs/tech_docs/05_semantic_analysis.md`, `sf/docs/tech_docs/04_comptime_eval.md`, `sf/docs/tech_docs/08_c89_emission.md`, `sf/docs/tech_docs/07_lir_lowering.md`, `sf/docs/tech_docs/03_type_resolution.md`, `sf/docs/tech_docs/09_pipeline_orchestration.md`, `sf/docs/tech_docs/INDEX.md`
  - `docs/reference/Language_Spec_Z98.md`, `docs/reference/builtins.md`
  - `docs/sf/manuals/pages/en/vol2-11-defer.html`, `vol2-10-control-flow.html`, `vol4-08-arrays-slices.html`, `vol4-14-error-expressions.html`, `vol2-08-tuples.html`, `vol2-09-arrays-slices.html`, `vol2-13-optionals.html`, `vol4-10-optionals.html`, `vol4-23-limits.html`
- Rebuilt generated tree (gitignored): `docs/sf/manuals/dist/`.
- Do not modify `repro/compiler_defects/D21_oracle_ref_staleness/`, `repro/compiler_defects/README.md`, `examples/compiler_defects.md`, or any ledger/NOTES file.

**Interfaces:** consumes DR6 §2–§7 category rules (T1 version-agnostic default; T2 dated provenance; T3 behavior-grounded claims; T4 exact mode/emission claims). T1 lines must never be blindly repointed to `Zig 0.17`.

- [ ] **Step 1: Capture the RED baseline.** Run:

```sh
bash repro/compiler_defects/D21_oracle_ref_staleness/check.sh
```

Expected: rc 1, exact stdout ending `stale 0.15.2 references: 131` / `result: FAIL (stale 0.15.2 references remain)`.

- [ ] **Step 2: Clean the 26 tracked files.** Read each target region immediately before editing. Apply the DR6 §7 per-line category rules with `fastedit` bottom-to-top; edit only comments/prose, no executable code, no assertions, and no historical `repro/` or `examples/` text. Preserve the 494 excluded historical hits.

- [ ] **Step 3: Rebuild generated manuals twice.**

```sh
mkdir -p /tmp/z98-f-plan
bash docs/sf/manuals/build.sh
cp -a docs/sf/manuals/dist /tmp/z98-f-plan/f1-dist1
bash docs/sf/manuals/build.sh
diff -rq /tmp/z98-f-plan/f1-dist1 docs/sf/manuals/dist
grep -rn '0\.15\.2' docs/sf/manuals/dist | wc -l
```

Expected: both builds rc 0; `diff -rq` no output; grep count `0`.

- [ ] **Step 4: Run the D21 and scope checks.**

```sh
bash repro/compiler_defects/D21_oracle_ref_staleness/check.sh
git grep -n '0\.15\.2' -- sf/src sf/docs/tech_docs docs/reference docs/sf | wc -l
git grep -n '0\.15\.2' | wc -l
bash scripts/seed/build_from_seed.sh release/seed/zig1-seed.tgz /tmp/z98-f-plan/f1
git diff --check
git diff --name-only
```

Expected: check.sh rc 0 with exact lines `authoritative oracle: Zig 0.17`, `stale 0.15.2 references: 0`, `result: PASS`; in-scope count `0`; total count `494`; seed build closure OK with fixed point unchanged at `0e78817e97d520355ea13406a38c5637`; diff clean; changed files exactly the 26 tracked files.

- [ ] **Step 5: Commit.**

```sh
git add sf/src/semantic_analyzer.zig sf/src/diagnostics.zig sf/src/lower.zig sf/src/c89_emit.zig sf/src/comptime_eval.zig sf/src/type_resolver.zig sf/src/std_fmt.zig sf/src/tests/test_semantic_bin.zig sf/docs/tech_docs/05_semantic_analysis.md sf/docs/tech_docs/04_comptime_eval.md sf/docs/tech_docs/08_c89_emission.md sf/docs/tech_docs/07_lir_lowering.md sf/docs/tech_docs/03_type_resolution.md sf/docs/tech_docs/09_pipeline_orchestration.md sf/docs/tech_docs/INDEX.md docs/reference/Language_Spec_Z98.md docs/reference/builtins.md docs/sf/manuals/pages/en/vol2-11-defer.html docs/sf/manuals/pages/en/vol2-10-control-flow.html docs/sf/manuals/pages/en/vol4-08-arrays-slices.html docs/sf/manuals/pages/en/vol4-14-error-expressions.html docs/sf/manuals/pages/en/vol2-08-tuples.html docs/sf/manuals/pages/en/vol2-09-arrays-slices.html docs/sf/manuals/pages/en/vol2-13-optionals.html docs/sf/manuals/pages/en/vol4-10-optionals.html docs/sf/manuals/pages/en/vol4-23-limits.html
git commit -m "docs: remove stale 0.15.2 oracle references"
```

---

### Task F2: D20 iterative initializer mark search

**Authoritative investigation inputs (read before coding; do not re-investigate):**
- Read `.superpowers/sdd/2026-12-15-compiler-defects-ri/I8-report.md` §§4–8 (root-fix recommendation, rejected patches, edit sites/blast radius, fixture/control/doc/battery contracts).
- Operator-approved D20 ruling: `docs/superpowers/plans/2026-12-15-compiler-defects-ri-plan.md:254` (`[64]u32` stack-first worklist, arena spill only beyond 64).
- Treat these findings/contracts as settled evidence. Run only this task's verification tests. If a test or source fact contradicts the report/plan, HARD STOP to operator.

**Files:**
- Modify: `sf/src/semantic_analyzer.zig` (`semaInitializerReportedError` at `:1662-1681`; sole caller at `:7081`; comment update)
- Create probes: `repro/mi_matrix/d20_void_cascade_xmod/deep8.zig`, `deep10.zig`, `genuine_deep8.zig`
- Modify tests/docs after GREEN: `scripts/compiler/gate_module_member_diag.sh` (deep8/genuine_deep8 checks), `sf/docs/tech_docs/05_semantic_analysis.md`, `sf/docs/tech_docs/INDEX.md`, `repro/mi_matrix/d20_void_cascade_xmod/NOTES.md`, `repro/mi_matrix/EXPECTED_FAIL.md`, `examples/compiler_defects.md`
- Do not modify diagnostics, lowering, emission, parser limits, or D19 paths.

**Interfaces:**
- Keep signature family `semaInitializerReportedError(self: *SemanticAnalyzer, node_idx: u32) bool` (depth argument removed).
- Uses `semanticAnalyzerAllocCopyU32` and `semanticAnalyzerGrowCapU32` backed by the existing expected-type stack arena; never uses `stmt_work_items`.
- Preserves exact kind guards (`nodeChildIsNode`, `nodeHasNodeExtraChildren`), mark query, early true, and `TYPE_VOID` caller behavior.

- [ ] **Step 1: Add RED probes and record baseline.** Create `deep8.zig`/`deep10.zig` with 8/10 parenthesis pairs around `h.nope` in the local `const p = &(...)` form, and `genuine_deep8.zig` wrapping `const x = h.vf();` in 8 pairs. Run check/dump for `main.zig`, `simple.zig`, `genuine_void.zig`, `deep8.zig`, `deep10.zig`, `genuine_deep8.zig` with seed compiler. Expected current RED: `main/deep8/deep10` emit both `3000` and `3060`; `simple` only `3060`; genuine controls only genuine `3000`; all rc 2/0 C.

- [ ] **Step 2: Replace the recursive depth fence with the bounded stack-first worklist.** Implement a local `[64]u32` stack with count; push root; loop pop, test marked node, then push guarded children in deterministic order (`child_0`, `child_1`, extra children). If a frontier would exceed 64, use the existing arena copy/grow helper to expand; normal error paths stay stack-only. Remove depth exhaustion and the `depth` argument; update caller `:7081`.

- [ ] **Step 3: Verify RED→GREEN both modes.** Rebuild `/tmp/z98-f-plan/f2`, then run check and dump for all six probes in `-ffast` and `-fsafe`. Expected:
  - `main.zig`, `deep8.zig`, `deep10.zig`: rc 2, 0 C, empty stdout, exactly 1 `error[3060]`, 0 `error[3000]`.
  - `simple.zig`: exactly 1 `error[3060]`, 0 `error[3000]`.
  - `genuine_void.zig`: exactly 1 `error[3060]` and 1 genuine `error[3000]`.
  - `genuine_deep8.zig`: pure deep genuine-only control; exactly 0 `error[3060]` and 1 genuine `error[3000]`.
  - `--check` and `--dump-c89` stderr contracts agree (ignoring capture filename differences).

- [ ] **Step 4: Preserve adjacent controls and update the gate.** Add deep8/genuine_deep8 checks to `scripts/compiler/gate_module_member_diag.sh` with exact counts. Run:

```sh
bash scripts/compiler/gate_module_member_diag.sh "$ZIG"
```

Expected: PASS with existing 5×`3060` reject, combined genuine `3000`, valid module-member emit/run, plus the new deep8 and genuine-deep8 controls. Also run `repro/mi_matrix/var_declared_void/main.zig` and `repro/mi_matrix/euvoid_val_catch/main.zig`; both must retain `error[3000]` and emit 0 C.

- [ ] **Step 5: Verify memory/closure and documentation.** Confirm self-host closure `hop2 == hop3`; record peak/marker memory for deep invalid probe and normal self-compile; update only the listed docs/ledger entries to describe iterative mark search and remove depth-8 residual wording while preserving historical provenance. Run `git diff --check` and verify no valid-code/corpus class movers outside diagnostic text.

- [ ] **Step 6: Commit.**

```sh
git add sf/src/semantic_analyzer.zig scripts/compiler/gate_module_member_diag.sh repro/mi_matrix/d20_void_cascade_xmod/deep8.zig repro/mi_matrix/d20_void_cascade_xmod/deep10.zig repro/mi_matrix/d20_void_cascade_xmod/genuine_deep8.zig sf/docs/tech_docs/05_semantic_analysis.md sf/docs/tech_docs/INDEX.md repro/mi_matrix/d20_void_cascade_xmod/NOTES.md repro/mi_matrix/EXPECTED_FAIL.md examples/compiler_defects.md
git commit -m "fix(sema): make initializer error mark search iterative"
```

---

### Task F3: D36 typed aggregate undefined return helper

**Authoritative investigation inputs (read before coding; do not re-investigate):**
- Read `.superpowers/sdd/2026-12-15-compiler-defects-ri/I4-report.md` §§2–7 (root cause, fill contract, edit sites, fixture/control/doc/battery forecast) and `.superpowers/sdd/2026-12-15-compiler-defects-ri/DR2-report.md` §3.1–3.2 (shared helper boundary with D35).
- Operator-approved D36 ruling: `docs/superpowers/plans/2026-12-15-compiler-defects-ri-plan.md:255` (shared `lowerTypedUndefined`, aggregate return guard).
- Treat these findings/contracts as settled evidence. Run only this task's verification tests. If a test or source fact contradicts the report/plan, HARD STOP to operator.

**Files:**
- Modify: `sf/src/lower.zig` (add helper near typed-undefined lowering sites; refactor `lowerStmtLeafVarDecl` `:14662-14669`; add aggregate return path in `lowerStmtLeafReturn` `:14380`)
- Create/Modify probes: `repro/mi_matrix/d36_fast_return_undefined_xmod/regress/` direct struct/slice/array and typed-local controls, scalar control
- Modify docs after GREEN: `sf/docs/tech_docs/07_lir_lowering.md`, `repro/mi_matrix/d36_fast_return_undefined_xmod/NOTES.md`, `repro/mi_matrix/EXPECTED_FAIL.md`, `examples/compiler_defects.md`
- Do not modify emitter, sema, LIR schema, or D35 struct-init loop (F8 owns that).

**Interfaces:**
- Add `fn lowerTypedUndefined(self: *LirLowerer, target_type: u32) u32` producing a temp with target type: `-fsafe` emits `.poison_init`; `-ffast` emits `.undefined_const` for `array_type`, otherwise leaves hoisted temp unwritten for emitter zero-init. Caller never passes `TYPE_VOID`/`TYPE_UNDEFINED`.
- `lowerStmtLeafReturn` uses this helper only for direct `undefined_literal` aggregate return types; scalar returns keep current path.

- [ ] **Step 1: Create RED controls.** Keep canonical `d36_fast_return_undefined_xmod/main.zig` expected `D36=ok\n`. Add controls under its `regress/` subdirectory for direct struct/slice/array return undefined and typed-local controls, printing only initialized fields/status so runtime is defined. Record baseline: canonical `-ffast` is `GCCFAIL`, `-fsafe` passes.

- [ ] **Step 2: Implement helper and refactor typed local.** Add `lowerTypedUndefined`; replace the inline body in `lowerStmtLeafVarDecl` with `lowerTypedUndefined(self, decl_type)` while preserving emitted C byte-for-byte. Add the aggregate return branch.

- [ ] **Step 3: Verify both modes and emitted C.** Rebuild `/tmp/z98-f-plan/f3`, run canonical via `run_fixtures.sh` and `run_crypto_safe.sh`; expected PASS, `D36=ok\n`, rc 0, 3× deterministic. Run new controls in both modes; GCC -Werror clean; verify `-fsafe` contains full-size `zig_poison_fill` and `-ffast` contains `= 0;`/`= {0};` with no invalid scalar aggregate assignment.

- [ ] **Step 4: Run regression controls and battery.** Verify `safe_undefined_direct_xmod`, `safe_undefined_agg_xmod`, `safe_undefined_poison_xmod`, `undef_arr_struct_literal`, `tu_uninit_data_void`, and array-inferred rejection remain unchanged. Check corpus/frozen-1124/8-pin/stdlib/pin 478; D36 fixture moves only. Run `scripts/compiler/gate_compiler_defects.sh "$ZIG"`, `gate_lower_depth.sh "$ZIG"`, `gate_warn_clean.sh "$ZIG"`, `scripts/check_emit_support.sh`, and seed closure `hop2 == hop3`.

- [ ] **Step 5: Update authorized docs and commit.**

```sh
git add sf/src/lower.zig repro/mi_matrix/d36_fast_return_undefined_xmod sf/docs/tech_docs/07_lir_lowering.md repro/mi_matrix/EXPECTED_FAIL.md examples/compiler_defects.md
git commit -m "fix(lower): type aggregate undefined returns in fast mode"
```

---

### Task F4: D30 direct string-literal array element coercion

**Authoritative investigation inputs (read before coding; do not re-investigate):**
- Read `.superpowers/sdd/2026-12-15-compiler-defects-ri/I6-report.md` §§3–7 (gated fix contract, rejected patches, exact edit sites/blast radius, doc/ledger and battery/mover forecast).
- Operator-approved D30 ruling: `docs/superpowers/plans/2026-12-15-compiler-defects-ri-plan.md:256` (single authorized frozen-1124 mover `array_of_slices_literal_xmod`; pin stays 478).
- Treat these findings/contracts as settled evidence. Run only this task's verification tests. If a test or source fact contradicts the report/plan, HARD STOP to operator.

**Files:**
- Modify: `sf/src/semantic_analyzer.zig` only (two child-resolution boundaries `:7644-7668`, `:7793-7829`; optional local helper near `tryRecordCoercion` `:3400-3442`)
- Create probes under `repro/mi_matrix/array_of_slices_literal_xmod/regress/` for local/typed/parameter-adjacent and adjacent controls
- Update after GREEN: `sf/docs/tech_docs/05_semantic_analysis.md`, `sf/docs/tech_docs/07_lir_lowering.md` only if cross-reference needed, `repro/mi_matrix/array_of_slices_literal_xmod/NOTES.md`, `repro/mi_matrix/EXPECTED_FAIL.md`, `examples/compiler_defects.md`
- Do not modify parser, lowerer, emitter, const-init, or coercion classification rules.

**Interfaces:** Record existing `CoercionKind.array_to_slice` on the direct string child via `tryRecordCoercion` only when the child is `AstKind.string_literal`, expected type is slice, resolved source is pointer to known-`u8` array, and qualifier/assignability/classify checks accept. Preserve child `*const [N]u8` type.

- [ ] **Step 1: Add focused probes and verify RED.** Keep canonical fixture expected bytes `alpha\r\n|beta\r\n`. Add probes for local untyped literal, typed global literal, parameter-adjacent use, and short strings in `regress/`; record v179 RED `GCCFAIL`. Add positive adjacent controls by running existing `array_of_struct_literal_xmod`, `module_untyped_array_init_ok_xmod`, `multiarray_literal_init_xmod`, `m4_array_to_slice_len_xmod`, `slice_of_array_xmod`, `slice_of_slice_xmod`, and const-init slice fixtures unchanged.

- [ ] **Step 2: Implement the narrow sema record.** Add the gated child record at both resolver boundaries before the raw child type is consumed; do not overwrite the child's resolved pointer-to-array type; keep D24 array container rewrite unchanged; do not add `materializeInto` for all elements or bare-pointer conversion.

- [ ] **Step 3: Verify canonical and probes both modes.** Rebuild `/tmp/z98-f-plan/f4`. Run canonical and new probes via fast/safe fixture runners; expected exact CRLF output and rc 0, 3× deterministic. Inspect emitted C for real string lengths and `.make_slice`, no slice-from-pointer invalid assignment. Run qualifier/no-broadening controls (`const_field_decay_reject_xmod`, `stdlib_const_field_decay_ok_xmod`, `volatile_drop_array_slice_xmod`, `nonliteral_ptr_to_slice_xmod`, `bareptr_to_slice_ctx_xmod`) unchanged.

- [ ] **Step 4: Verify the single authorized frozen mover.** Run full corpus classify and compare with frozen list; expected only `repro/mi_matrix/array_of_slices_literal_xmod` changes `FAIL → OK` (authorized mover; frozen expected entry may be updated only for that entry). `array_of_struct_literal_xmod` and `m4_array_to_slice_len_xmod` must not move. Pin remains 478; eight pins, stdlib/crosscheck, emit support, compiler gates, and `hop2 == hop3` all pass.

- [ ] **Step 5: Update docs/NOTES/ledger and commit.**

```sh
git add sf/src/semantic_analyzer.zig repro/mi_matrix/array_of_slices_literal_xmod sf/docs/tech_docs/05_semantic_analysis.md sf/docs/tech_docs/07_lir_lowering.md repro/mi_matrix/EXPECTED_FAIL.md examples/compiler_defects.md
git commit -m "fix(sema): record string-literal array element slice coercion"
```

---

### Task F5: D29 strict-C89 reserved array-result name

**Authoritative investigation inputs (read before coding; do not re-investigate):**
- Read `.superpowers/sdd/2026-12-15-compiler-defects-ri/DR3-report.md` §§2–8 (namespace contract, four literal sites, export/extern policies, edit inventory, test/validation matrix); operator chose Option H2, so DR3's recommended Option H1/`__z98_array_result`, `__` mangling, and async exemptions are NOT authorized.
- Operator-approved D29 ruling: `docs/superpowers/plans/2026-12-15-compiler-defects-ri-plan.md:257` (`Z98_array_result` at all 4 sites + symmetric sema `Z98_` reject for export/extern; 0 mangler edits).
- Treat these findings/contracts as settled evidence. Run only this task's verification tests. If a test or source fact contradicts the report/plan, HARD STOP to operator.

**Files:**
- Modify: `sf/src/c89_emit.zig` four literal sites `:2315`, `:8184`, `:8404`, `:9393`
- Modify: `sf/src/semantic_analyzer.zig` and `sf/src/main.zig` for symmetric sema reject of `export`/`extern` names starting `Z98_`
- Modify tests/fixtures: `repro/mi_matrix/d29_hidden_name_exported_xmod/` (add `regress/` reserved-export/extern and accepted user-local controls), `repro/compiler_defects/I9_array_sources/run_matrix.sh`, `scripts/compiler/gate_compiler_defects.sh`
- Modify docs after GREEN: `docs/reference/Language_Spec_Z98.md`, `docs/reference/c89_emission.md`, `docs/reference/function_signatures_c89.md`, `sf/docs/tech_docs/08_c89_emission.md`, `repro/mi_matrix/d29_hidden_name_exported_xmod/NOTES.md`, `repro/mi_matrix/EXPECTED_FAIL.md`, `examples/compiler_defects.md`
- Do not modify `sf/src/name_mangler.zig`, runtime headers, DCE, or array transport.

**Interfaces:**
- Hidden parameter spelling is `Z98_array_result` at all four sites; no `__z98_array_result` and no mangler changes.
- Add a sema gate invoked for module declarations and block statements (including a new `AstKind.fn_decl` handling branch) that rejects `export`/`extern` identifiers beginning `Z98_` with marked level-0 `error[3000]`; exact messages: `exported symbol name '<name>' uses compiler-reserved 'Z98_' prefix` and `extern symbol name '<name>' uses compiler-reserved 'Z98_' prefix`.

- [ ] **Step 1: Add RED reserved-name probes.** In `d29.../regress/` add module and block-scope `export var/const/fn Z98_*` and `extern var/fn Z98_*` probes, plus accepted controls for user local/param `Z98_array_result` and existing `export var zT_array_result` ABI. Baseline: reserved forms currently accepted / mis-emitted; canonical `d29_hidden_name_exported_xmod` prints nondeterministic garbage.

- [ ] **Step 2: Rewrite four literal sites and implement symmetric sema gate.** Use a shared local spelling constant or four explicit edits; ensure all signature/ret_void/ret/tail_call sites agree. Keep non-export/non-extern symbols mangled through existing `Z98_` reserved-name behavior. Gate runs before `--check` exit, rejects both check and dump with rc 2/0 C, and does not alter accepted symbols.

- [ ] **Step 3: Verify canonical and controls both modes.** Rebuild `/tmp/z98-f-plan/f5`. Canonical must emit `7 2 8\n`, rc 0, 0 warnings; emitted C must contain `int zT_array_result;` and `Z98_array_result` hidden parameter at all four sites. Run `repro/compiler_defects/I8_hidden_name_exported_collision/main.zig`, `I9_array_sources/d29_hidden_name_field.zig`, `F2_array_transport/array_result_name_collision.zig`; expected GREEN. `F2_exported`/`F2_extern` remain fail-closed. Reserved probes: check/dump rc 2, 0 C, exactly one `error[3000]` for each rejected declaration; block-scope fn rejection works. `extern "c" fn __errno_location` and test_name_mangle controls unchanged.

- [ ] **Step 4: Gate/doc/battery verification.** Update `gate_compiler_defects.sh` with canonical and reserved-name checks; update `I9_array_sources/run_matrix.sh` line 28 status. Verify D25/D17/I9 hidden-result paths, 0 frozen-1124 movers, 0 stdlib-pin movers, 0 of 8 pin moves, corpus only canonical D29 mover (if any), emit support 9/9, warning-clean, and `hop2 == hop3`. Update docs listed above; preserve existing `__` behavior (H2 does not add `__` mangling/rejection).

- [ ] **Step 5: Commit.**

```sh
git add sf/src/c89_emit.zig sf/src/semantic_analyzer.zig sf/src/main.zig repro/mi_matrix/d29_hidden_name_exported_xmod repro/compiler_defects/I9_array_sources/run_matrix.sh scripts/compiler/gate_compiler_defects.sh docs/reference/Language_Spec_Z98.md docs/reference/c89_emission.md docs/reference/function_signatures_c89.md sf/docs/tech_docs/08_c89_emission.md repro/mi_matrix/EXPECTED_FAIL.md examples/compiler_defects.md
git commit -m "fix(c89): reserve Z98_ array result name and reject conflicts"
```

---

### Task F6: D16 mixed statement-switch parity

**Authoritative investigation inputs (read before coding; do not re-investigate):**
- Read `.superpowers/sdd/2026-12-15-compiler-defects-ri/DR4-report.md` §§2–5 (five-item matrix, Item 2 exact semantics/edit points, retained divergences, acceptance criteria, impact forecast).
- Operator-approved D16 ruling: `docs/superpowers/plans/2026-12-15-compiler-defects-ri-plan.md:258` (adopt Item 2 only; retain Items 1,3,4,5; keep `sw_is_stmt_expr` guards at `:5380/:5444`).
- Treat these findings/contracts as settled evidence. Run only this task's verification tests. If a test or source fact contradicts the report/plan, HARD STOP to operator.

**Files:**
- Modify: `sf/src/semantic_analyzer.zig` (`semaOrelseFallbackIsValueless` `:4048-4070`; switch sites `:5367`, `:5440`; comment `:5231-5236`; keep `:5380/:5444`)
- Modify: `repro/mi_matrix/stdlib_tls_alpn_xmod/main.zig:292-293`
- Create probes: `repro/mi_matrix/d16_assignment_switch_parity_xmod/regress/` mixed assign/value, mixed int/bool, typed value-assign reject, nested statement-switch accept controls
- Modify tests/docs after GREEN: `scripts/compiler/gate_compiler_defects.sh`, `docs/reference/Language_Spec_Z98.md:468`, `sf/docs/tech_docs/05_semantic_analysis.md:539-553`, `examples/compiler_defects.md` D16, `repro/mi_matrix/d16_assignment_switch_parity_xmod/NOTES.md`, `repro/mi_matrix/EXPECTED_FAIL.md`
- Do not adopt Items 1/3/4/5; they remain documented Z98 divergences.

- [ ] **Step 1: Add probes and record RED.** Mixed statement switch currently accepts; nested valid statement switches must accept; new mixed probes must reject after fix. Record baseline for existing `main.zig` (accept), `mixed_stmt_switch.zig` (accept now), `comptime_selector.zig` (reject), `anyerror_type.zig` (reject), `typed_assign_block.zig` (accept) so retained divergences are pinned.

- [ ] **Step 2: Implement Item 2 only.** Rewrite `semaOrelseFallbackIsValueless` as an iterative `while` without changing accepted/rejected shape semantics. At `:5367`, after resolving `prong.child_0` and before unification, if `bt != TYPE_NORETURN and semaOrelseFallbackIsValueless(self, prong.child_0)` set `bt = TYPE_VOID`. Remove only the `sw_is_stmt_expr != 0` MIX bypass at `:5440`, keeping `:5380`/`:5444` guards intact. Migrate `stdlib_tls_alpn_xmod` `.closed`/`else` prongs to braces wrapping `_ = failTls(mode);`.

- [ ] **Step 3: Verify targeted probe matrix both modes.** Rebuild `/tmp/z98-f-plan/f6`. Expected rejects rc 2, 0 C, level-0 `error[3000]`: `mixed_stmt_switch.zig` and new mixed assign/value, int/bool, and typed value-assign probes. Expected accepts rc 0 with unchanged C/runtime: `main.zig`, `typed_assign_block.zig`, `voiddecl_switchexpr_xmod`, and nested statement-switch controls inside typed i32/f32/undetermined contexts. `comptime_selector.zig` and `anyerror_type.zig` retain their current reject behavior.

- [ ] **Step 4: Migrate stdlib, sweep corpus, and verify gates.** Run `stdlib_tls_alpn_xmod` argless golden and available TLS ALPN gates; expected unchanged. Run full 1461-dir corpus check/dump sweep against v179 baseline; expected 0 frozen-1124 movers, 0 eight-pin movers, and only the authorized D16 reject/migration changes; any unexpected rejection is HARD STOP. Run 478 stdlib + crosscheck, `gate_compiler_defects.sh` additions, warning-clean, and `hop2 == hop3`. Update listed docs/ledger to state Item 2 fixed and Items 1/3/4/5 retained divergences.

- [ ] **Step 5: Commit.**

```sh
git add sf/src/semantic_analyzer.zig repro/mi_matrix/stdlib_tls_alpn_xmod/main.zig repro/mi_matrix/d16_assignment_switch_parity_xmod scripts/compiler/gate_compiler_defects.sh docs/reference/Language_Spec_Z98.md sf/docs/tech_docs/05_semantic_analysis.md repro/mi_matrix/EXPECTED_FAIL.md examples/compiler_defects.md
git commit -m "fix(sema): reject mixed statement switch prongs"
```

---

### Task F7a: D19 missing-member diagnostic on module alias

**Authoritative investigation inputs (read before coding; do not re-investigate):**
- Read `.superpowers/sdd/2026-12-15-compiler-defects-ri/DR5-report.md` §3.4 and §§4–6 (Piece 4 exact semantics, D20 sequencing/coordination, edit points, probe matrix, impact).
- Operator-approved D19 ruling: `docs/superpowers/plans/2026-12-15-compiler-defects-ri-plan.md:259` (DR5's F8a–F8e correspond to this plan's F7a–F7e; post-D20; Option 5A).
- Treat these findings/contracts as settled evidence. Run only this task's verification tests. If a test or source fact contradicts the report/plan, HARD STOP to operator.

**Files:**
- Modify: `sf/src/semantic_analyzer.zig` at the module-member miss arm `:2179-2181`
- Create probes: `repro/mi_matrix/d19_module_type_values_xmod/regress/deep_alias_member.zig` (deep parenthesized missing-member alias)
- Documentation/ledger closeout is deferred to F7e.

**Interfaces:** calls existing `semanticAnalyzerReportMissingModuleMember(self, node_idx, field_name_id)`; preserves marked `error[3060]` and zero cascade. Runs strictly after F2/D20.

- [ ] **Step 1: Verify RED.** `repro/mi_matrix/d19_module_type_values_xmod/probe_bad_member.zig` must currently emit `error[3042]`/`warning[3023]` with rc 2; create and record the deep alias probe's RED cascade.

- [ ] **Step 2: Add the one-line reporter call** in the `mod_field_sym == null` arm before returning `TYPE_VOID`; do not change the direct module branch or invent marks.

- [ ] **Step 3: Verify both modes and adjacent gates.** Rebuild `/tmp/z98-f-plan/f7a`. `probe_bad_member.zig` and deep alias probe must give check/dump rc 2, 0 C, exactly one `error[3060]`, and zero `error[3000]`/`3042`/`3023`. Run `scripts/compiler/gate_module_member_diag.sh "$ZIG"` and D20 probes; all must retain existing contracts. No valid-code C changes.

- [ ] **Step 4: Commit.**

```sh
git add sf/src/semantic_analyzer.zig repro/mi_matrix/d19_module_type_values_xmod/regress/deep_alias_member.zig
git commit -m "fix(sema): report missing member on module aliases"
```

---

### Task F7b: D19 address-of-module diagnostic

**Authoritative investigation inputs (read before coding; do not re-investigate):**
- Read `.superpowers/sdd/2026-12-15-compiler-defects-ri/DR5-report.md` §3.3 and §§4–6 (Piece 3 exact semantics, edit points, probe matrix, impact). The optional sibling `&<type>` reject is NOT authorized by this task; only module-type address rejection is in scope.
- Operator-approved D19 ruling: `docs/superpowers/plans/2026-12-15-compiler-defects-ri-plan.md:259` (DR5 F8b maps to F7b).
- Treat these findings/contracts as settled evidence. Run only this task's verification tests. If a test or source fact contradicts the report/plan, HARD STOP to operator.

**Files:**
- Modify: `sf/src/semantic_analyzer.zig` in the `AstKind.address_of` arm `:5655-5716`
- Create probes under `repro/mi_matrix/d19_module_type_values_xmod/regress/`: address-of direct/nested/aliased module; positive address-of module member control
- Documentation/ledger closeout is deferred to F7e.

**Interfaces:** reject `module_type` base with marked level-0 `error[3000]` message `cannot take the address of a module; expected value, found module`, span on the `&...` node, result `TYPE_VOID`; preserve packed-struct/union checks and `iceAddrOfLValueUnsupported`. Sibling `&<type>` behavior is not part of this approved task and must remain unchanged.

- [ ] **Step 1: Verify RED.** `probe_address_of_module.zig` currently dumps with `warning[3023]` and internal `error[3043]` rc 3. Add controls for `&h`, `&a`, `&((h.sub))` and positive `&mid.leaf.counter` / `&a.counter` if alias.

- [ ] **Step 2: Implement the narrowly gated reject** before pointer creation; only module-type bases take the new diagnostic. Preserve all existing packed/tag/const-decay paths.

- [ ] **Step 3: Verify both modes.** Rebuild `/tmp/z98-f-plan/f7b`. All negative module address-of probes: check/dump rc 2, 0 C, exactly one `error[3000]` with approved message, zero `3023`/`3043`. Positive controls and `module_value_addr_global_xmod` build/run rc 0. No valid-code C changes.

- [ ] **Step 4: Commit.**

```sh
git add sf/src/semantic_analyzer.zig repro/mi_matrix/d19_module_type_values_xmod/regress
git commit -m "fix(sema): reject address-of-module expressions"
```

---

### Task F7c: D19 type-value discard and iterative module-base resolution

**Authoritative investigation inputs (read before coding; do not re-investigate):**
- Read `.superpowers/sdd/2026-12-15-compiler-defects-ri/DR5-report.md` §3.2 and §§4–6 (Piece 2 exact semantics/edit points and `alias_value_reject_xmod` 3000 10 impact).
- Operator-approved D19 ruling: `docs/superpowers/plans/2026-12-15-compiler-defects-ri-plan.md:259` (DR5 F8c maps to F7c; additionally flatten `semaResolveModuleBase` into iterative `[16]u32` loop with 0 recursion).
- Treat these findings/contracts as settled evidence. Run only this task's verification tests. If a test or source fact contradicts the report/plan, HARD STOP to operator.

**Files:**
- Modify: `sf/src/semantic_analyzer.zig` discard fast path `:4859-4868`; `semanticAnalyzerTupleElemIsTypeValue` ident arm local-binding precedence and field-access arm `:7530-7544`; `semaResolveModuleBase` `:1823-1861`
- Modify: `repro/mi_matrix/alias_value_reject_xmod/expected_error.txt` (`3000 6` → `3000 10`)
- Create probes under `repro/mi_matrix/d19_module_type_values_xmod/regress/` for type-value discards and nested-module type values
- Documentation/ledger closeout is deferred to F7e.

**Interfaces:**
- Discard fast path resolves RHS once into `disc_rhs`, restores `discard_rhs_node`, then rejects `disc_rhs == TYPE_TYPE or semanticAnalyzerExprIsTypeValue(self, node.child_1)` with marked level-0 `error[3000]` message `expected value, found type`, span on `node.child_1`, returning `TYPE_VOID`.
- Extend tuple/expression type-value detection through `semaResolveModuleBase`.
- In `semanticAnalyzerTupleElemIsTypeValue` ident arm, check `findLocalBinding(self, name_id)` before module symbol/name-cache lookup and return false when a live local binding shadows the container type name (lexical precedence; prevents spurious `3000` on `shadow_reject_xmod` local `const GType = 13; _ = GType;`).
- Flatten `semaResolveModuleBase` with a fixed `[16]u32` chain buffer and iterative loop; preserve ident/import/field-access/fallback `resolvedTypeTableGet` behavior and fail closed past capacity or missing intermediate.

- [ ] **Step 1: Add probes and verify RED.** `probe_type_value.zig` currently accepts and emits invalid C. Add discard probes for parenthesized primitive, alias, direct/nested module type, pointer/optional type syntax, and `type`. Record RED.

- [ ] **Step 2: Implement sema fixes and iterative module-base walk.** Do not change ordinary `_ = value;`, void-call discard, or discard-orelse rules. Update `expected_error.txt` to `3000 10`.

- [ ] **Step 3: Verify both modes and controls.** Rebuild `/tmp/z98-f-plan/f7c`. Every reject probe and `probe_type_value.zig` must rc 2, 0 C, 1× `error[3000]: expected value, found type` (or exact expected counts). `alias_value_reject_xmod` must report 10× `error[3000]`, 0 C; remains GREEN. `local_type_alias_reject_xmod`/`local_type_alias_compound_reject_xmod` remain GREEN. `_ = foo();`, `_ = x;`, `_ = maybe(-1) orelse {};` remain accepted with unchanged C.

- [ ] **Step 4: Commit.**

```sh
git add sf/src/semantic_analyzer.zig repro/mi_matrix/alias_value_reject_xmod/expected_error.txt repro/mi_matrix/d19_module_type_values_xmod/regress
git commit -m "fix(sema): reject type-value discards and flatten module-base lookup"
```

---

### Task F7d: D19 legal module-scope const alias binding

**Authoritative investigation inputs (read before coding; do not re-investigate):**
- Read `.superpowers/sdd/2026-12-15-compiler-defects-ri/DR5-report.md` §3.1 and §§4–6 (Piece 1 exact semantics, two storage/init sites + sema guard, preserved conditional-import invariants, probe matrix, impact).
- Operator-approved D19 ruling: `docs/superpowers/plans/2026-12-15-compiler-defects-ri-plan.md:259` (DR5 F8d maps to F7d; Option 5A).
- Treat these findings/contracts as settled evidence. Run only this task's verification tests. If a test or source fact contradicts the report/plan, HARD STOP to operator.

**Files:**
- Modify: `sf/src/main.zig` global storage skip around `:1143-1156,1213-1222`
- Modify: `sf/src/lower.zig` `lowerModuleInit` around `:15580-15609`
- Modify: `sf/src/semantic_analyzer.zig` `semanticAnalyzerResolveModuleVarDecl` around `:7943-7957`
- Create probes under `repro/mi_matrix/d19_module_type_values_xmod/regress/`: legal read/call/store/address/type/reexport/chained/parenthesized aliases; module-scope `var` rejects
- Documentation/ledger closeout is deferred to F7e.

**Interfaces:** unannotated immutable module-scope `const` resolving to `TypeKind.module_type` gets no C storage and no `__module_init` candidate; module-scope mutable `var` of module type is rejected with marked level-0 `error[3000]` message `cannot declare mutable variable of module type; use 'const'`; conditional `@import` alias paths remain untouched.

- [ ] **Step 1: Add probes and verify RED.** Add legal alias read/use controls and `var` reject controls; record current `error[3042]`/spurious storage or acceptance as applicable.

- [ ] **Step 2: Implement storage/init skip and mutable-var reject.** Check `decl.child_0 == 0`, const flag, and `module_type` from resolved/type table at both emission sites; put the var reject after the A5-F guard and before normal module-variable handling. Do not change conditional `@import` handling.

- [ ] **Step 3: Verify both modes.** Rebuild `/tmp/z98-f-plan/f7d`. Legal alias controls compile/build/run rc 0; emitted C has no `zG_*_a` storage for the alias and no spurious module-init store; `var` probes reject rc 2/0 C/1×`error[3000]`. Existing `module_value_*` family and conditional import fixtures remain byte-identical. Existing `d19 main.zig` may still reflect the until-F7e discard state; test the specific legal-use controls here.

- [ ] **Step 4: Commit.**

```sh
git add sf/src/main.zig sf/src/lower.zig sf/src/semantic_analyzer.zig repro/mi_matrix/d19_module_type_values_xmod/regress
git commit -m "fix(module): bind module-scope const aliases without storage"
```

---

### Task F7e: D19 direct module discard warning and closeout docs

**Authoritative investigation inputs (read before coding; do not re-investigate):**
- Read `.superpowers/sdd/2026-12-15-compiler-defects-ri/DR5-report.md` §3.5 and §§4–6 (Option 5A exact semantics/edit points, probe matrix, frozen-1124 impact, docs/ledger closeout).
- Operator-approved D19 ruling: `docs/superpowers/plans/2026-12-15-compiler-defects-ri-plan.md:259` (DR5 F8e maps to F7e; Option 5A; 0 frozen-1124 class movers).
- Treat these findings/contracts as settled evidence. Run only this task's verification tests. If a test or source fact contradicts the report/plan, HARD STOP to operator.

**Files:**
- Modify: `sf/src/lower.zig` field-access module-member branch `:10284-10300` and its live trampoline mirror in `lowerFieldAccessStep` (do not add the optional warning at `:10006`)
- Modify tests/docs: `repro/mi_matrix/d19_module_type_values_xmod/NOTES.md`, `repro/mi_matrix/EXPECTED_FAIL.md`, `examples/compiler_defects.md`, `sf/docs/tech_docs/05_semantic_analysis.md`, `sf/docs/tech_docs/07_lir_lowering.md`, `docs/reference/Language_Spec_Z98.md`
- Modify metadata if needed: `scripts/compiler/gate_compiler_defects.sh` for D19 accept/warn/reject cases

**Interfaces:** Option 5A only: direct `_ = <module member>` accepts with exactly one `warning[3023]: module used as value expression`, no `error[3042]`, returning `TEMP_NONE`; `_ = a;` for a module-scope alias remains warning-free per DR5 table. Preserve `module_as_value` frozen fixture unchanged.

- [ ] **Step 1: Verify baseline/transition.** `probe_module_value.zig` currently rc 2 with `warning[3023]` + `error[3042]`; `main.zig` after F7d should compile but final expected is rc 0/5 C/0 warnings after this task.

- [ ] **Step 2: Implement field-access warning path** only when resolved module member is itself a module and `lowerModuleMemberValue` returns `TEMP_NONE`; apply the identical change to both the live `lowerFieldAccessStep` trampoline and the recursive `lowerExprField` fallback; ensure caller discard path accepts it.

- [ ] **Step 3: Verify all D19 probes and controls both modes.** Rebuild `/tmp/z98-f-plan/f7e`. Expected:
  - `main.zig`: rc 0, 5 C, 0 warnings, gcc/build/run rc 0.
  - `probe_module_value.zig`: rc 0, 5 C, 1×`warning[3023]`, 0 `error[3042]`, build/run rc 0.
  - `module_as_value`: unchanged rc 0/5 C/1 warning/frozen OK.
  - `probe_bad_member`, `probe_address_of_module`, `probe_type_value`: earlier contracts unchanged.
  - `module_value_*`, conditional-import fixtures unchanged; pin stays 478; 0 frozen-1124 movers; eight pins unchanged; warning-clean; `hop2 == hop3`.

- [ ] **Step 4: Update D19 closeout docs and commit.**

```sh
git add sf/src/lower.zig repro/mi_matrix/d19_module_type_values_xmod/NOTES.md repro/mi_matrix/EXPECTED_FAIL.md examples/compiler_defects.md sf/docs/tech_docs/05_semantic_analysis.md sf/docs/tech_docs/07_lir_lowering.md docs/reference/Language_Spec_Z98.md scripts/compiler/gate_compiler_defects.sh
git commit -m "fix(lower): accept module-member discard with warning"
```

---

### Task F8: D35 typed undefined struct/union literal fields

**Authoritative investigation inputs (read before coding; do not re-investigate):**
- Read `.superpowers/sdd/2026-12-15-compiler-defects-ri/DR2-report.md` §§2–7 (complete field-type matrix, helper design, Option A array-field handling, exact edit points, test matrix, mover plan, docs truth) and the amended `.superpowers/sdd/2026-12-15-compiler-defects-ri/I3-report.md` verification probes `v01`–`v14`.
- Operator-approved D35 ruling: `docs/superpowers/plans/2026-12-15-compiler-defects-ri-plan.md:255` (shared helper H1; Option A; D1 docs; authorized movers: 3 frozen C, 1 stdlib C, self-host fixed-point move), plus operator ruling A (2026-12-16) authorizing the expanded F8 emitted-C mover set caused by the required duplicate-type tagged-union `field_name_id` fix (exact list in Step 4).
- Treat these findings/contracts as settled evidence. Run only this task's verification tests. If a test or source fact contradicts the report/plan, HARD STOP to operator.

**Files:**
- Modify: `sf/src/lower.zig` `lowerStructInitLoop` `:4394-4474`, `lowerStructInitFieldPost` `:4349,:4362`, `lowerRecordFacts` `:877-880`; reuse `lowerTypedUndefined` from F3
- Modify: `sf/src/c89_emit.zig` `dceFieldIsArray` `:10153`
- Create comprehensive probes under `repro/mi_matrix/d35_undefined_struct_field_xmod/regress/` covering the complete DR2 §2.2 matrix
- Modify docs after GREEN: `sf/docs/tech_docs/07_lir_lowering.md`; `docs/reference/Language_Spec_Z98.md` (`:464,:497`), `docs/reference/c89_emission.md` (`:252-254`), `docs/reference/Caveats_and_Workarounds.md` (`:12`), `docs/sf/manuals/pages/en/vol2-19-idioms.html`, `vol2-20-whats-next.html`; rebuild `docs/sf/manuals/dist/`; `repro/mi_matrix/d35_undefined_struct_field_xmod/NOTES.md`, `repro/mi_matrix/EXPECTED_FAIL.md`, `examples/compiler_defects.md`
- Do not modify assignment `lowerAssignLValue`/`lowerPlainAssignRest`, array-element loops, direct tuple literals, sema, type registry, LIR layout, or runtime support.

**Interfaces:**
- For `struct_init` fields whose initializer is `undefined_literal`, resolve field type across `struct_type`, `tagged_union_type`, `union_type`, `packed_union_type`.
- `TYPE_VOID`: no temp and no payload/field assignment; tagged union still assigns tag; guard `lowerStructInitFieldPost:4362` with `field_type != TYPE_VOID` so non-undefined void side-effect expressions still evaluate.
- Array fields: Option A skip across all aggregate kinds; tagged union still assigns tag.
- All other fields: `lowerTypedUndefined(self, field_type)` then direct post-store.
- Tagged union payload `.assign_field` carries `.field_name_id = fi_name_id`; `lowerRecordFacts` preserves a non-zero `af.field_name_id`.
- `dceFieldIsArray` returns true only for actual `array_type`, not packed struct.
- `LirInst` remains 32 B.

- [ ] **Step 1: Add probe matrix and verify RED.** Build durable probes for slice/pointer/fnptr/ordinary/nested/anonymous/local/module/return/optional/error-union/tuple-field/void/tagged/untagged/packed/wide-narrow scalar/array-field categories and out-of-scope controls; each probe reads only initialized fields and asserts deterministic expected output. Verify canonical fixture currently `GCCFAIL`.

- [ ] **Step 2: Implement helper reuse and struct-init lowering.** Extend `lowerStructInitLoop` field-type resolution and void/array dispatch; apply `lowerTypedUndefined` for remaining fields; thread `field_name_id`; update `lowerRecordFacts`; make the single-line `dceFieldIsArray` fix. Do not touch D36 return helper behavior except reuse.

- [ ] **Step 3: Verify canonical and full matrix both modes.** Rebuild `/tmp/z98-f-plan/f8`. Canonical must PASS in fast and safe with `1\n`, rc 0, 3× deterministic. All matrix probes compile with warning-clean C89 and run rc 0 in both modes. Check emitted C: `-fsafe` full-size poison on exact typed non-array temps; `-ffast` declaration zeroing; duplicate tagged union writes `.payload.b._0`; union array has no `error[3043]`; no `(void)` on normal packed-struct field; array-field fixtures byte-identical under Option A.

- [ ] **Step 4: Verify movers, pins, and batteries.** Operator ruling A (2026-12-16) authorizes the expanded emitted-C mover set from the required duplicate-type tagged-union `field_name_id` fix. Expected only:
  - 3 pointer-field frozen C movers (`arena_multi_inst_xmod`, `voiddecl_tagprobe_xmod`, `voiddecl_xmodtype_xmod`),
  - 3 duplicate-type tagged-union variant frozen C movers (`capture_prong_str_literal_xmod`, `switch_expr_payload_capture_xmod`, `repro/tagged_union_same_type`),
  - 1 authorized stdlib C mover (`stdlib_tls12_ems_scsv_xmod`),
  - shared-stdlib duplicate-type tagged-union C movers (`stdlib_json_events_xmod`, `stdlib_json_limits_xmod`, `stdlib_tcpip_dns_xmod`, `stdlib_tcpip_tcp_xmod`, `stdlib_tcpip_udp_xmod`, `stdlib_wg_handshake_xmod`, `stdlib_wg_transport_xmod`, `stdlib_wireguard_cross_xmod`, `stdlib_wireguard_rng_xmod`),
  - example emitted-C movers (`z9dbg`, `z98sky`, `z98up`, `z98wall`),
  - canonical `d35_undefined_struct_field_xmod` corpus `FAIL → OK`,
  - self-host fixed-point move with `hop2 == hop3` (observed `21441eaa2970ca2de3a8243bc02f9c0d`).
  Zero frozen classification movers, zero pin moves, zero `gate_lower_depth.sh` pin moves. Any other mover is HARD STOP. Run corpus/frozen comparison, eight pins, stdlib 478 + crosscheck, emit support 9/9, warning-clean, and runtime controls `safe_undefined_*`, `undef_arr_struct_literal`, `tu_uninit_data_void`, out-of-scope controls.

- [ ] **Step 5: Apply Option D1 docs, rebuild dist, and commit.**

```sh
bash docs/sf/manuals/build.sh
git add sf/src/lower.zig sf/src/c89_emit.zig repro/mi_matrix/d35_undefined_struct_field_xmod sf/docs/tech_docs/07_lir_lowering.md docs/reference/Language_Spec_Z98.md docs/reference/c89_emission.md docs/reference/Caveats_and_Workarounds.md docs/sf/manuals/pages/en/vol2-19-idioms.html docs/sf/manuals/pages/en/vol2-20-whats-next.html repro/mi_matrix/EXPECTED_FAIL.md examples/compiler_defects.md
git commit -m "fix(lower): type undefined struct and union literal fields"
```

---

### Task F9: D34 consumed catch demand and Option B rejection

**Authoritative investigation inputs (read before coding; do not re-investigate):**
- Read `.superpowers/sdd/2026-12-15-compiler-defects-ri/DR1-report.md` in full, especially common semantics, Option B, catch-tail branch forms/join contract, sema/module-init/lowering boundaries, prospective acceptance/regression matrix, and impact sections.
- Operator-approved D34 ruling: `docs/superpowers/plans/2026-12-15-compiler-defects-ri-plan.md:260` (Option B only; no interprocedural wrapper proof/sink loops; R2 diagnostic GREEN with durable gate; corpus FAIL→GREEN; 0 frozen movers).
- Treat these findings/contracts as settled evidence. Run only this task's verification tests. If a test or source fact contradicts the report/plan, HARD STOP to operator.

**Files:**
- Modify: `sf/src/semantic_analyzer.zig`, `sf/src/lower.zig`, `sf/src/main.zig` only for D34 semantics/staging/lowering
- Modify: `repro/mi_matrix/d34_catch_noreturn_indirect_xmod/` (retire runtime `expected.txt`/`expected.rc`; preserve historical evidence in `NOTES.md`; add `regress/` positive direct-terminator and rejection probes)
- Modify: `scripts/compiler/gate_compiler_defects.sh` to register and enforce `D34_catch_consumed_reject`
- Modify docs after GREEN: `docs/reference/Language_Spec_Z98.md:301-307`, `sf/docs/tech_docs/05_semantic_analysis.md:344,705`, `sf/docs/tech_docs/07_lir_lowering.md:744-753`, `examples/compiler_defects.md:1347-1351`, `repro/mi_matrix/EXPECTED_FAIL.md`
- Do not modify `try` semantics, global peer typing, parser forms, ABI/runtime support, or unrelated `!void` success-edge warning.

**Interfaces:** Option B from DR1:
- Consumed non-void `catch` requires every reachable continuing handler path to supply a compatible value; unknown proof is not divergence; unproved wrapper calls are rejected; direct `@exit`/`@panic`/`unreachable`/`return`/`break`/`continue` close their paths.
- Effects-only `_ = catch`/statement-root catch preserves effects with no payload join temp/read; nested demanded operands still require values.
- Sema applies result demand through catch blocks, nested `if`/`switch` tails (using existing seam/fold reachability), and module initializers through a final D34 validation pass without leaking/reclassifying ordinary diagnostics.
- Lowering drives value joins/effects continuations from final demand facts; no sink loops/interprocedural tables/callee AST re-faulting.
- Diagnostic: marked level-0 `error[3000]` `catch fallback can continue without a value required by this catch` on the offending fallback/tail (optional note only for unproved call).

- [ ] **Step 1: Add probes and verify RED.** Create deterministic probes covering DR1 matrix: R2 unchanged wrapper (now diagnostic reject), direct `@exit`/`@panic`/`unreachable` positive controls, `return`, outward/local break/continue, effects-only discards, nested right-associative/parenthesized catch, handler `if`/`switch` branches, module initializers (annotated/forward/imported/fold-pruned + live valueless twin), wrong arity/binding primary diagnostics, and adjacent `try`/`orelse` controls. Record which currently silently accept/emit bad C.

- [ ] **Step 2: Implement sema demand and final validation staging.** Add exact-node demand propagation and D34 outcome tracking in sema; preserve existing diagnostics/dedup/coercions; stage pending D34 checks for module initializers and finalize once in `phase_SemanticAnalysis` before `--check` return. Keep `sema` fallback/return/capture scope semantics. Reject unproved wrapper/valueless continuation per Option B; preserve direct transfers/effects mode.

- [ ] **Step 3: Implement lowering demand/join wiring.** Use final demand/outcome facts in catch lowering and enclosing if/switch joins; omit payload join/read on effects-only catches; preserve evaluation order/capture/labels/cleanup and direct terminators. Verify no warning/error for valid direct-terminator controls and no physical C fallthrough into adjacent labels.

- [ ] **Step 4: Add durable Option B gate check.** Extend `scripts/compiler/gate_compiler_defects.sh` with `D34_catch_consumed_reject` mode implementing DR1 durable checks for `-fsafe`/`-ffast` across `--check`, normal emit, and dump: rc 2, exactly one missing-value `error[3000]` at fallback tail, no program/headers/build scripts/executables in CWD or explicit output destination, only whitelisted pre-sema scratch files allowed (`.zig1_ast.tmp`, `.zig1_side.tmp`, `.zig1_side_iv.tmp`, `.zig1_extra_ec.tmp`, `.zig1_extra_er.tmp`, `.zig1_res.tmp`, `.zig1_hash.tmp`), no wildcard exception. Keep R2 file path; remove runtime goldens per DR1; update NOTES/EXPECTED_FAIL/ledger. Run positive direct-terminator fixtures explicitly.

- [ ] **Step 5: Verify both modes, corpus, and battery.** Rebuild `/tmp/z98-f-plan/f9`. Run all DR1 matrix probes in both modes with exact stdout/rc, 3× determinism, empty stderr except grandfathered known `!void` warning only where DR1 allows. R2 corpus class must move `FAIL → GREEN` with 0 C. Operator ruling A (2026-12-16) authorizes all 114 D34-attributable emitted-C layout movers: 4 non-frozen example class movers (`examples/z98/z98clip FAIL → GREEN`, `z98res FAIL → GREEN`, `z98time OK → GREEN`, `z98zip OK → GREEN`), 36 frozen-1124 emitted-C layout movers with 0 frozen-1124 classification movers, canonical R2 `d34_catch_noreturn_indirect_xmod FAIL → GREEN`, and 73 remaining non-frozen classification-unchanged emitted-C layout movers (all 114 to be enumerated/classified with causal old/new evidence in `task-F9-report.md`), with no frozen-list or pin rebaseline. Pin stays 478; eight pins/emit support/compiler gates/warning-clean/`hop2 == hop3`; verify module-init `__module_init` cases. Any mover not attributable to D34 or any unexpected warning is HARD STOP.

- [ ] **Step 6: Update docs/ledger and commit.**

```sh
git add sf/src/semantic_analyzer.zig sf/src/lower.zig sf/src/main.zig repro/mi_matrix/d34_catch_noreturn_indirect_xmod scripts/compiler/gate_compiler_defects.sh docs/reference/Language_Spec_Z98.md sf/docs/tech_docs/05_semantic_analysis.md sf/docs/tech_docs/07_lir_lowering.md examples/compiler_defects.md repro/mi_matrix/EXPECTED_FAIL.md
git commit -m "fix(catch): reject valueless consumed catch fallbacks"
```

---

### Task F10a: D32/D38-K type-evaluator lexical binding

**Authoritative investigation inputs (read before coding; do not re-investigate):**
- Read `.superpowers/sdd/2026-12-15-compiler-defects-ri/DR7-report.md` §1, §§4–6, §§8–10 (type-evaluator LBPE contract, caller rules, exact edit boundaries, primary/regression matrix, acceptance checks, impact).
- Operator-approved D32/D33/D37/D38 ruling: `docs/superpowers/plans/2026-12-15-compiler-defects-ri-plan.md:261` (iterative `evalConstModuleOfExpr` with `[16]u32`; in-place 4-field save/restore, no 76 B struct copies; F10 split labels override any report ordering).
- Treat these findings/contracts as settled evidence. Run only this task's verification tests. If a test or source fact contradicts the report/plan, HARD STOP to operator.

**Files:**
- Modify: `sf/src/type_resolver.zig` (`TypeResolveEnv` fields; delete `symbolLookupAllModules`; LBPE in `evalConstIntFull` `:1186-1225`; iterative `evalConstModuleOfExpr` `:1053-1094`; pass module id to `populateTypePayload`)
- Modify env/caller files required by the new fields and module-id plumbing: `sf/src/front_resolution.zig`, `sf/src/semantic_analyzer.zig`, `sf/src/lower.zig`, `sf/src/comptime_eval.zig` (`TypeResolveEnv` literal only), `sf/src/symbol_registrator.zig`, `sf/src/analyzer.zig`, `sf/src/main.zig` (set `AnalyzerContext.module_id` only)
- Create probes under `repro/mi_matrix/d32_module_const_shadow_xmod/regress/` and `d38_cross_module_const_order_xmod/regress/`, plus `d33_intcast_param_shadow_xmod/regress/` for local-scope dimension controls if needed
- Do not modify `phase_ComptimeEvaluation`, `lowerSwitchCaseItemConstDecl`, `comptime_eval` ident scans, type-name/module-alias scans, `c89_emit.zig`, or `name_mangler.zig`.

**Interfaces:**
- Add zero-alloc `local_binding_names: ?[*]u32` and `local_binding_count: usize` to `TypeResolveEnv`, initialized `null`/0 everywhere context-free; wire `semanticAnalyzerTypeEnvLocals` from `local_decl_names`/`local_decl_count` with count>0 guard and `semanticAnalyzerTypeEnv` null/0.
- `evalConstIntFull`: local const → local runtime binding decline → owning module only; `MODULE_ID_NONE` returns null; module-const recursion uses declaration-owner child env with caller local const/type/binding scopes cleared.
- `evalConstModuleOfExpr`: iterative `[16]u32`-bounded chain resolution with no all-module scan, owning-module lookup, local binding/const shadow decline, intermediate visibility check (`error[3007]` dedup per node) using accessing env.
- Upgrade `populateTypePayload` callers from `MODULE_ID_NONE` to actual module id; upgrade `AnalyzerContext.module_id` and analyzer fold/switch selection callers.

- [ ] **Step 1: Add focused RED probes.** Add K-only D38 probe printing sizes (expected `4 8`), qualified alias/initializer chain probes (`mod_b.N`), intermediate non-pub visibility reject control, nested `[_][M]T`/local container/annotation controls, and foreign same-name collision controls. Record RED with v179. Keep full D32/D38 main fixtures for F10b/c completion.

- [ ] **Step 2: Implement F10a only.** Add fields and LBPE order; replace all-module lookup and recursive module-base chain with bounded iterative resolution; preserve declaration-owner module/source and clear local scopes on module const recursion; update `TypeResolveEnv` literals and module-id propagation.

- [ ] **Step 3: Verify F10a targeted matrix both modes.** Rebuild `/tmp/z98-f-plan/f10a`. `/tmp/p5post_v179` is not allowed as candidate; use new build. `d32_module_const_shadow_xmod` must PASS (`D32 main=5\n`), control `5\n`, 3× deterministic, emitted C `[4]`. K-only D38 probe must print `4 8`; qualified chain/visibility/local-dimension probes must match expected accept/reject. Any D33/D37/D38-Q failure still attributable to later tasks is recorded, not fixed here.

- [ ] **Step 4: Run semantic unit tests and adjacent controls.** Build/run `sf/src/tests/test_semantic_bin.zig` with candidate compiler (emit to temp, `sh build_target.sh linux prog`, run; expected rc 0 and final `Semantic analysis tests passed.`). Run adjacent controls in DR7 §8.3 relevant to type resolution (`array_size_*`, `pub_visibility_fold_reject_xmod`, `shadow_*`, `conditional_import_*`) unchanged. Run compiler build closure `hop2 == hop3`, warning-clean and `scripts/compiler/gate_compiler_defects.sh "$ZIG"`. No unexpected corpus/frozen movers beyond D32 or D38 class expectation if already complete.

- [ ] **Step 5: Commit.**

```sh
git add sf/src/type_resolver.zig sf/src/front_resolution.zig sf/src/semantic_analyzer.zig sf/src/lower.zig sf/src/comptime_eval.zig sf/src/symbol_registrator.zig sf/src/analyzer.zig sf/src/main.zig repro/mi_matrix/d32_module_const_shadow_xmod/regress repro/mi_matrix/d38_cross_module_const_order_xmod/regress repro/mi_matrix/d33_intcast_param_shadow_xmod/regress
git commit -m "fix(type-resolver): enforce owning-module lexical constant binding"
```

---

### Task F10b: D33/D37 expression/fold evaluator unification

**Authoritative investigation inputs (read before coding; do not re-investigate):**
- Read `.superpowers/sdd/2026-12-15-compiler-defects-ri/DR7-report.md` §2, §§4–6, §§8–10 (five ident-scan unification, local runtime shadowing, declaration-owner isolation, `const_init_eval` owner propagation, test matrix, acceptance/impact).
- Operator-approved D32/D33/D37/D38 ruling: `docs/superpowers/plans/2026-12-15-compiler-defects-ri-plan.md:261` (flat linear phase preserved; in-place 4-field save/restore, no 76 B struct copies; F10 split labels override report ordering).
- Treat these findings/contracts as settled evidence. Run only this task's verification tests. If a test or source fact contradicts the report/plan, HARD STOP to operator.

**Files:**
- Modify: `sf/src/comptime_eval.zig` (`ComptimeEval` fields, `comptimeEvalInit`, shared `comptimeEvalResolveIdent`, five ident-lookup loops, declaration-owner child copies)
- Modify: `sf/src/semantic_analyzer.zig` (`semaComptimeEvalInit` local binding fields; `semanticAnalyzerTypeEnvLocals`/`TypeEnv` only if F10a fields need initialization already done)
- Modify: `sf/src/const_init_eval.zig` (`classifyScalar` `:397-402` local `ce_local` owner-module copy)
- Create probes under `repro/mi_matrix/d33_intcast_param_shadow_xmod/regress/`, `d37_local_module_const_index_xmod/regress/`, `d38_cross_module_const_order_xmod/regress/`
- Do not modify `phase_ComptimeEvaluation` or `lower.zig` switch-case lookup yet.

**Interfaces:**
- Add `local_binding_names: ?[*]u32`, `local_binding_count: usize` to `ComptimeEval`, initialized null/0.
- `comptimeEvalResolveIdent(self, name_id)` returns local const binding / runtime-binding decline / owning-module const, fail closed on `MODULE_ID_NONE`; all five callers use it and declaration-owner child copies clear local scopes when recursing into module consts.
- `semaComptimeEvalInit` binds module id, local const scope, and local binding names/count with count guard.
- `const_init_eval` cross-module scalar expression evaluates with local copy carrying owning module and cleared local scopes.

- [ ] **Step 1: Add RED controls.** Add foreign/local float and operand-type collision controls, unannotated `comptimeIntUntypedType` controls, and cross-module `const_init_eval` scalar expression control. Record actual pre-F10b baseline. D33/D37/D38 main fixtures may flip GREEN during F10b because shared `comptime_eval` is consumed by unmodified `phase_ComptimeEvaluation`; F10c still owns pre-sema function-local guard and switch-case owner threading.

- [ ] **Step 2: Implement unified ident resolution and caller wiring.** Replace all five loops with `comptimeEvalResolveIdent`; apply declaration-owner copy on module const type/init recursion; wire `semaComptimeEvalInit` and `const_init_eval`; do not add qualified `field_access` folding to `comptime_eval`.

- [ ] **Step 3: Verify targeted matrix both modes.** Rebuild `/tmp/z98-f-plan/f10b`. Verify all float/operand-type, `comptimeIntUntypedType`, and `const_init_eval` probes match expected; no foreign-module fallback; local const chains still fold; local runtime shadows decline. Verify `test_semantic_bin.zig` passes and `MODULE_ID_NONE` literal/arithmetic/primitive builtins still pass. Run adjacent controls `comptime_*`, `safe_intcast_control_xmod`, `const_rodata_xmod_xmod`, `stdlib_for_index_range_xmod` unchanged.

- [ ] **Step 4: Verify build/corpus scope and commit.** Run warning-clean, `gate_compiler_defects.sh`, and build closure; verify only authorized D33/D37/D38 matrix expectations evolve. Operator ruling (2026-12-16) authorizes 5 non-frozen D33/D37/D38 emitted-C movers: `repro/mi_matrix/stdlib_pathfind_plus_xmod`, `examples/z98/undersanded`, `examples/z98/z98print`, `examples/z98/z98view`, `repro/mi_matrix/win_m3_px_variable_xmod`; 0 frozen movers, expected_dirs 478 unchanged, runtime goldens unchanged. Any other mover is HARD STOP. Commit.

```sh
git add sf/src/comptime_eval.zig sf/src/semantic_analyzer.zig sf/src/const_init_eval.zig repro/mi_matrix/d33_intcast_param_shadow_xmod/regress repro/mi_matrix/d37_local_module_const_index_xmod/regress repro/mi_matrix/d38_cross_module_const_order_xmod/regress
git commit -m "fix(comptime): unify lexical binding in expression evaluators"
```

---

### Task F10c: D33/D38-Q pre-sema fold verification and switch-case owner threading

**Authoritative investigation inputs (read before coding; do not re-investigate):**
- Read `.superpowers/sdd/2026-12-15-compiler-defects-ri/DR7-report.md` §3, §§4–6, §§8–10 (pre-sema publication invariants, lowering fold/switch consumers, exact owner-module and iterative enum walk edits, test matrix, impact).
- Operator-approved D32/D33/D37/D38 ruling: `docs/superpowers/plans/2026-12-15-compiler-defects-ri-plan.md:261` (flat linear `phase_ComptimeEvaluation` preserved, 0 AST tree walk/page thrashing; iterative enum lookup `while (steps < 16)`; F10 split labels override report ordering).
- Treat these findings/contracts as settled evidence. Run only this task's verification tests. If a test or source fact contradicts the report/plan, HARD STOP to operator.

**Files:**
- Modify: `sf/src/main.zig` `phase_ComptimeEvaluation` `:728-800` (per-module/per-function local-binding guard, flat linear sweep, keep `local_consts = null`; no AST tree-walk churn)
- Modify: `sf/src/lower.zig` `lowerSwitchCaseItemConstDecl` `:7669-7697`, `lowerSwitchCaseItemConstValue` `:7623-7635`, `lowerSwitchCaseItemEnumConstMemberValue` `:7642-7663` (owner-module threading, remove all-module scan, iterative `while (steps < 16)`)
- Create probes under `repro/mi_matrix/d33_intcast_param_shadow_xmod/regress/`, `d37_local_module_const_index_xmod/regress/`, `d38_cross_module_const_order_xmod/regress/`: parenthesized slice bounds both modes, qualified/hidden/unqualified switch-case constants, same-module param/local shadow negative control (`error[3057]`, no pre-sema `error[3000]`), reverse import order.
- Do not modify F10a/F10b APIs except consuming them.

**Interfaces:**
- `phase_ComptimeEvaluation` iterates existing flat node sweep, assigning owning module id, descending only as required to handle container methods, collecting each function's live local/param/capture/local-const name IDs into scratch and letting those names decline folding while `local_consts` stays null; module-scope nodes have null/0.
- `lowerSwitchCaseItemConstDecl` returns `{ decl_node, module_id }`, accepts explicit `owner_module: u32`, deletes all-module scan, uses owner module for bare ident and field-access base/visibility; top-level starts at `self.module_id`; recursion threads declaration owner.
- `lowerSwitchCaseItemEnumConstMemberValue` becomes iterative with fixed steps `<16`; preserve exact member resolution.
- `lowerSwitchCaseItemConstValue` sets env module id to declaration owner before `evalConstI64Full`.

- [ ] **Step 1: Add probes and record post-F10b RED baseline.** Add additional fixtures/probes for reverse-order D38, parenthesized slice-bound runtime trap controls, switch-case foreign/local/qualified-chain/visibility/alias-owner cases, and same-module param/local shadow negative control. Record the post-F10b baseline (using F10b candidate; keep v179 historical evidence where useful) and prove F10c-specific behavior changes: same-module shadow must show pre-F10c spurious pre-sema `error[3000]`/poisoned fold vs post-F10c `error[3057]` only; switch-case owner/all-module/visibility/qualified/alias cases must show wrong pre-F10c behavior vs post-F10c correct; enum const alias owner/iterative lookup must have a pre/post observable control or documented source/contract evidence if behavior is identical; reverse-order and parenthesized slice cases already green at F10b are controls, not RED evidence. Do not fabricate RED evidence for controls already GREEN at F10b.

- [ ] **Step 2: Implement linear phase guard and switch owner threading.** Keep `phase_ComptimeEvaluation` in same pipeline slot and linear shape; do not move function-body folds into sema or enable local-const folding. Replace recursive enum const alias walk and all-module switch scan.

- [ ] **Step 3: Verify full F1 fixtures and targeted matrix both modes.** Rebuild `/tmp/z98-f-plan/f10c`. Expected all primary fixtures byte-exact:
  - `d32_module_const_shadow_xmod`: `D32 main=5\n`, control `5\n`.
  - `d33_intcast_param_shadow_xmod`: `D33=1\n`.
  - `d37_local_module_const_index_xmod`: `D37=8 36 61\n`.
  - `d38_cross_module_const_order_xmod`: `D38=4 8 3329 8380417\n`.
  - All new probes match expected; parenthesized slice bounds preserve `-fsafe` traps; same-module shadow reports `error[3057]` only; switch-case qualified chains preserve declaration-owner `BASE`.
  - Report includes evidence table: `probe | post-F10b baseline command/rc/stderr/output | post-F10c result | changed code path`, distinguishing true F10c RED→GREEN probes from controls already GREEN at F10b.
  Run 3× determinism and both modes.

- [ ] **Step 4: Run gates and commit.** Run full 1461-corpus classification against v179 and frozen comparison; expected only D32/D33/D37/D38 class/GREEN changes with 0 unexpected frozen-1124 movers. Run eight pins, stdlib 478 + crosscheck, emit support 9/9, `test_semantic_bin`, relevant adjacent fixtures, warning-clean, and `hop2 == hop3`. Commit.

```sh
git add sf/src/main.zig sf/src/lower.zig repro/mi_matrix/d33_intcast_param_shadow_xmod/regress repro/mi_matrix/d37_local_module_const_index_xmod/regress repro/mi_matrix/d38_cross_module_const_order_xmod/regress
git commit -m "fix(comptime): guard function bindings and thread switch owners"
```

---

### Task F10d: D32/D33/D37/D38 closure matrix, docs, and final verification

**Authoritative investigation inputs (read before coding; do not re-investigate):**
- Read `.superpowers/sdd/2026-12-15-compiler-defects-ri/DR7-report.md` §§8–10 (primary committed fixtures, required new regressions, adjacent controls, impact forecast, acceptance checks) and `.superpowers/sdd/2026-12-15-compiler-defects-ri/DR7-report.md` §5 (explicit out-of-scope boundaries).
- Operator-approved D32/D33/D37/D38 ruling: `docs/superpowers/plans/2026-12-15-compiler-defects-ri-plan.md:261` (closure requires full family matrix, corpus/frozen-1124/8-pin/self-host `hop2 == hop3`, doc/ledger sync, out-of-scope scans untouched).
- Treat these findings/contracts as settled evidence. Run only this task's verification tests. If a test or source fact contradicts the report/plan, HARD STOP to operator.

**Files:**
- Modify docs after verification: `sf/docs/tech_docs/03_type_resolution.md`, `04_comptime_eval.md`, `09_pipeline_orchestration.md`, `INDEX.md`, `05_semantic_analysis.md`, `07_lir_lowering.md`, `examples/compiler_defects.md`, `repro/mi_matrix/EXPECTED_FAIL.md`
- Modify/add regression files under existing D32/D33/D37/D38 fixture directories only; do not add new immediate corpus directories unless operator approves.
- Do not modify compiler sources unless a failing plan test is traced to an authorized F10a–F10c defect; any such need is HARD STOP to operator.

**Interfaces:** closes the four defects only after the full family matrix and battery pass; does not alter out-of-scope type-name scans (`symbolLookupTypeAllModules`, `resolveTypeExprFull` module-alias fallback, `typeResolverDiagnoseSignatureType` fallback), `c89_emit.zig`, `name_mangler.zig`, or `comptime_eval` qualified field folding.

- [ ] **Step 1: Build final family matrix.** Ensure durable probes cover all DR7 §8.1 primary fixtures and §8.2 new regressions: reverse import order, qualified foreign alias/initializer chain + intermediate visibility reject, parenthesized slice bounds in both modes, switch-case local/foreign/qualified-chain, nested `[_][M]T` and local-scope dimensions, `const_init_eval` cross-module scalar, same-module shadow negative, unannotated `comptimeIntUntypedType`, parallel float/operand-type paths. Run 3× byte-exact outputs, rc, both modes. Confirm output expectations match DR7 §8.1/§8.2.

- [ ] **Step 2: Run final closure battery.** From final built compiler `/tmp/z98-f-plan/f10d` run: full corpus classify + frozen-1124 comparison (0 unexpected movers), eight `gate_lower_depth.sh` pins (0 diffs), stdlib 478 + 10 crosscheck, emit support 9/9, all compiler gates, `gate_compiler_defects.sh`, warning-clean, `test_semantic_bin` and relevant unit binaries that build with candidate, and seed closure `hop2 == hop3`; record new fixed-point md5 in ledger (do not rotate seed). Verify adjacent DR7 §8.3 controls unchanged.

- [ ] **Step 3: Verify out-of-scope boundaries unchanged.** Check `git diff` confirms no edits to `c89_emit.zig`, `name_mangler.zig`, type-name/module-alias fallback scans, or qualified `comptime_eval` field access. Inspect emitted C for D33/D37 runtime casts and D32/D38 dimensions.

- [ ] **Step 4: Update docs/ledger and run doc/manual checks.**

```sh
bash docs/sf/manuals/build.sh
git diff --check
```

Update listed tech docs, defect ledger, EXPECTED_FAIL, and NOTES with observed closure evidence and historical provenance; rebuild manuals if any manual pages changed. Confirm no 0.15.2 regression and pin counts.

- [ ] **Step 5: Commit.**

```sh
git add sf/docs/tech_docs/03_type_resolution.md sf/docs/tech_docs/04_comptime_eval.md sf/docs/tech_docs/09_pipeline_orchestration.md sf/docs/tech_docs/INDEX.md sf/docs/tech_docs/05_semantic_analysis.md sf/docs/tech_docs/07_lir_lowering.md examples/compiler_defects.md repro/mi_matrix/EXPECTED_FAIL.md repro/mi_matrix/d32_module_const_shadow_xmod repro/mi_matrix/d33_intcast_param_shadow_xmod repro/mi_matrix/d37_local_module_const_index_xmod repro/mi_matrix/d38_cross_module_const_order_xmod
git commit -m "test(comptime): close lexical binding regressions"
```

---

## Self-Review

- **Spec coverage:** every approved F placeholder is covered: F1 D21, F2 D20, F3 D36, F4 D30, F5 D29, F6 D16 Item 2, F7a–F7e D19, F8 D35, F9 D34 Option B, F10a–F10d LBPE family. Each use of authority cites the approved ruling/report section; no unruled adjacent fix is included.
- **Ordering:** tasks are strictly sequential, least risky to hardest; F7 follows F2 so D20 suppression is available; F8 reuses `lowerTypedUndefined` from F3; F10a/b/c split evaluator, phase/lowering, and closure.
- **Type/interface consistency:** `lowerTypedUndefined(self, target_type) u32` is consistently defined in F3 and reused in F8; `semaInitializerReportedError(self, node_idx) bool` has depth removed in F2; F10 fields/helper names are consistent across F10a–F10c; D29 spelling is `Z98_array_result` at all four sites; D16 keeps `sw_is_stmt_expr` guards; D35 `LirInst` stays 32 B.
- **Test coverage:** each task starts with RED fixture/probe evidence, proves both `-fsafe` and `-ffast`, covers adjacent controls, and states exactly which corpus/frozen/pin movers are authorized and which are STOP conditions.
- **Boundaries:** out-of-scope areas are explicitly named in each task; any new contradiction or unexpected movement requires operator STOP rather than local adjudication.

