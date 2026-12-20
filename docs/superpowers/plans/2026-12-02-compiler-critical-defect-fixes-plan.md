# Z98 Critical/High Compiler Defect Fixes Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Fix the critical/high open compiler defects D18, D22, D23, D17, D24, D25, D26, and D28 from `examples/torrent_example_defects.md`, using durable repros, proven root causes, and full compiler/stdlib battery gates.

**Architecture:** Seven root-cause clusters. Each cluster starts with an investigation task (I1–I7) that proves the first wrong pass and freezes the fix/doc/test contract. An additional preflight task (A) re-verifies every frozen fix contract against the source before any product edit. Only then do the fix tasks (F1–F7, plus F4b and the header-declared extern follow-up) change `sf/src`. D17 and D25 share one array-by-value transport; D24 and D28 coordinate with it but keep separate roots. D18 is lvalue addressing, extended by explicit operator ruling to the adjacent indexed-base pointer-to-array address-of hazard found in I1. D26 is function-value typing, F4b is same-module extern-bodied alias target naming, D22 is function-pointer type spelling, and D23 is header-aware extern calling. Every fix ends with the full battery; no fix is accepted on focused tests alone.

**Tech Stack:** Z98 compiler source (Zig-like subset), C89 emission, lower/type registry/sema, MinGW/OWC/MSVC C compilers, Win9x import gates, Wine evidence, operator Win98/P4 hardware.

**Spec:** `docs/superpowers/specs/2026-12-02-compiler-critical-defect-fixes-design.md`

## Global Constraints

- Base: `20311802` (`test(repro): add open compiler defect repros`), parent `ebb91070` on `zig1_start`. Use a fresh worktree `../znineeight/.worktrees/compiler-critical-defects` on branch `compiler/critical-defects`; never work directly on `zig1_start`.
- The repro branch is already committed. Do not rewrite `20311802`; Task 0 adds corrective commits.
- No compiler code change before the owning investigation task returns a **GO** verdict with the first wrong pass, root-cause evidence, rejected symptom patch, doc audit, and test plan.
- Fix only the eight defects in scope, plus the operator-approved indexed-base address-of hazard folded into D18/F1. Do not change D16/D19/D20/D21 behavior or status in this plan.
- Use `edit`/`fastedit` for existing source; do not use Python/sed/awk to rewrite code.
- Do not change public Z98 language semantics beyond the defect contracts in the spec. Do not reject valid Zig shapes as a substitute for correct lowering.
- C89 remains the emission contract. Do not introduce C99 VLAs, compound literals, or a new runtime dependency.
- Preserve existing C ABI, stdcall behavior, generated support files, and Win9x import sets unless a task explicitly changes them.
- Do not edit `release/seed/` before Task 15 (closeout).
- Do not rebaseline a corpus class, frozen-1124 anchor, dump pin, runtime golden, or test count to hide a regression. Unexpected movement is a STOP. Approved exceptions: (1) F1 may change the D7.3 `sibling_nested_chain` emitted C from `zT_4 + zT_5` to `&(*zT_4)[zT_5]` because the old C is a latent miscompile for a nonzero inner index; its runtime `5 6` stays unchanged and a new nonzero-index regression must print `7 9`; (2) F6/D22 may update the eight dump pins because every bare fn-pointer typedef gains the explicit `Z98_CDECL` token; only those eight pins and no other movement.
- Every fix task ends with the **Common Battery Gate** below.
- Never push, reset, checkout, restore, clean, stash, or force-push. Commit only files named by the current task.
- No public API or example behavior change outside the defect contracts.
- OWC/MSVC/P4/Win98 remain operator hardware authorities; Wine/MinGW evidence is not OWC proof.
- For I9/F9, the parity target is the newest official Zig release available at execution, minimum **0.17**; do not use 0.15.2 as the array-semantics authority. Record the exact version.

## Review Focus

- **D18 nested lvalues:** a store through a nested field chain must address the original object; `&s.exp.hold[i]` must not use the by-value temporary; the approved adjacent indexed-base address-of shape `&backing[i].peer_id[1]` must address the element, not scale the array pointer. Existing D5/D7.3 store/copy shapes stay byte-identical, with one authorized exception: D7.3 `sibling_nested_chain` changes from `zT_4 + zT_5` to `&(*zT_4)[zT_5]` because the old C is a latent miscompile for a nonzero inner index; its runtime `5 6` stays unchanged and the new nonzero-index regression must print `7 9`.
- **Shared array transport:** D17 optional payload and D25 return/call assignment must use one structural copy/ABI contract; no array-returning C prototype and no array plain assignment. The hidden-result name must not collide with user identifiers, suffix composition must never write past its buffer, and exported/extern fixed-array returns must fail closed until an ABI ruling.
- **D24 expected type:** sema must apply the declared `[N]T` field type before lowering; the emitter zero-fill fallback must not be the reason the fixture passes.
- **D26/D28 typing/emission:** function aliases must carry a real fn-pointer type and set the typedef-used flag; zero-length const init must emit valid C under the `[1]` clamp without changing logical length.
- **F4b/header-declared aliases:** same-module extern-bodied alias targets must name the original definition; header-declared extern declarations need their own prototype-visibility predicate and must not be folded into D26, F4b, or F7 without an explicit ruling.
- **D22/D23 target ABI:** cdecl must be explicit for bare fn pointers on OWC; header-declared Win32 stdcall externs must call directly, while header-less externs keep the cast. Do not conflate the two fixes.
- **Array-value generalization:** F9 must follow I9’s proven root, not a guessed copy path. Array field/deref returns, optional returns, array parameters, call arguments, and nested arrays must be classified against newest Zig ≥0.17 semantics; array parameters need an explicit by-value vs C-decay ruling. F2’s original shapes remain fixed; F9 extends coverage.
- **Pre-14a hardening:** a fixed hidden-result name must not be shadowable by an exported/extern raw C name; F7’s `*_os` names must use the provider that actually supplies their emitted spelling; and the D23 unrelated-include case must keep the cast rather than direct-call.
- **Feasibility audit:** the A task must independently prove each frozen contract’s edit point and mechanism; a contract that cannot be demonstrated is a NO-GO, not a reason to invent a patch.

## File Structure

Create:

- `docs/superpowers/specs/2026-12-02-compiler-critical-defect-root-causes.md` — appended by I1–I7.
- `scripts/compiler/gate_compiler_defects.sh` — focused gate for the eight durable repros.
- `repro/compiler_defects/D18_nested_array_field_store/address_of.zig` — I1 confirms the address-of sibling.
- `repro/compiler_defects/D18_nested_array_field_store/indexed_base_address_of.zig` — operator-approved adjacent indexed-base address-of contract; expected `11`.
- `repro/compiler_defects/D23_mingw_fnptr_cast/header_covered.zig` — if I7 confirms the header-aware path.
- `repro/mi_matrix/known_excluded/nested_agg_write_ok/sibling_nested_chain_nonzero.zig` — F1 regression for the old D7.3 nested-chain latent miscompile; expected `7 9`.
- `repro/compiler_defects/F2_array_transport/array_result_name_collision.zig` — hidden-result name collision probe.
- `repro/compiler_defects/F2_array_transport/exported_array_return.zig` — negative exported fixed-array-return boundary.
- `repro/compiler_defects/F2_array_transport/extern_array_return.zig` — negative extern fixed-array-return boundary.
- `repro/compiler_defects/I8_hidden_name_exported_collision/main.zig` — exported-name hidden-result shadowing repro.
- `repro/compiler_defects/I8_net_os_provider/main.zig` — only-`winsock.h` provider-map repro for `*_os`.
- `repro/compiler_defects/I9_array_sources/` — durable array-value source/sink repro matrix; scratch evidence under `/tmp/i9_array_sources/`.
- `repro/compiler_defects/D23_mingw_fnptr_cast/unrelated_include.zig` — negative unrelated-include cast fixture.
- `repro/compiler_defects/F4b_same_module_extern_alias/main.zig` — same-module extern-bodied alias repro; expected runtime `42`.
- `repro/compiler_defects/H1_header_declared_extern_alias/` — header-declared same-module extern alias probe, created only by the bounded follow-up task.

Modify:

- `sf/src/lower.zig` — D18, D17/D25 as needed.
- `sf/src/c89_emit.zig` — D17/D25, D26 support, F4b, D28, D22, D23.
- `sf/src/semantic_analyzer.zig` — D24 and D26 only.
- `sf/src/type_registry.zig` — D26, possibly D22/D23 type signals.
- `sf/src/const_init_eval.zig` — D28 if the aggregate is built there.
- `sf/src/emit_support.zig` — D22 `Z98_CDECL` if selected.
- `scripts/compiler/gate_compiler_defects.sh` — expected outcome per fixed case.
- `scripts/compiler/gate_lower_depth.sh` — only Task 1b’s recorded C6 reference repair.
- `sf/docs/tech_docs/03_type_resolution.md`, `05_semantic_analysis.md`, `07_lir_lowering.md`, `08_c89_emission.md`.
- `docs/reference/c89_emission.md`, `docs/reference/function_signatures_c89.md`, `docs/sf/QUICK_REF.md`, `README.md`, `docs/sf/AGENTS.md`.
- `repro/mi_matrix/EXPECTED_FAIL.md` only for current version/count truth-up.
- `examples/torrent_example_defects.md` for durable-repro references and final closeout.
- `release/seed/*` only in Task 15.

## Common Battery Gate

Run after every fix task (F1–F7, F4b, and the header-declared follow-up if it changes product code), from the repo root, sequentially:

```bash
# 1) Build the compiler from the current source using the current seed.
rm -rf /tmp/cdf_build
bash scripts/seed/build_from_seed.sh release/seed/zig1-seed.tgz /tmp/cdf_build
ZIG=/tmp/cdf_build/zig1_5_clean
# Record hop1/hop2/hop3. A compiler source change is a moving point:
# expect hop2 == hop3 == F_new. A no-move fix may keep hop1 == hop2.

# 2) Focused defect gate (expected outcome table updated by the fix).
bash scripts/compiler/gate_compiler_defects.sh "$ZIG"

# 3) Full corpus classifier and differential.
bash scripts/corpus/classify "$ZIG" /tmp/cdf_corpus_after.tsv
diff -u /tmp/cdf_corpus_before.tsv /tmp/cdf_corpus_after.tsv | tee /tmp/cdf_corpus.diff
# Only the intended defect dirs may flip. Any other movement is STOP.

# 4) Frozen-1124: exactly 1124 lines, zero movers.
# The list is git-ignored and absent from linked worktrees; read the main tree copy.
FROZEN=/workspace/znineeight/scripts/corpus/frozen_1124.txt
while IFS= read -r d; do d=${d%/}; grep -F "$d " /tmp/cdf_corpus_after.tsv; done \
  < "$FROZEN" > /tmp/cdf_frozen1124.tsv
[ "$(wc -l < /tmp/cdf_frozen1124.tsv)" -eq 1124 ]
md5sum /tmp/cdf_frozen1124.tsv
# Compare to the Task 0 anchor; 0 movers.

# 5) 8 dump pins.
# F6/D22 alone may update these eight pins for the explicit Z98_CDECL token.
bash scripts/compiler/gate_lower_depth.sh "$ZIG"

# 6) Stdlib and emit support.
bash scripts/stdlib/verify_stdlib.sh "$ZIG"
bash scripts/check_emit_support.sh "$ZIG"

# 7) Compiler gates (includes the defect gate).
# gate_strict_c89.sh needs a second argument (entry.zig); all others take only ZIG.
for g in scripts/compiler/gate_*.sh; do
  case "$g" in
    scripts/compiler/gate_strict_c89.sh) bash "$g" "$ZIG" examples/z98/hello/main.zig ;;
    *) bash "$g" "$ZIG" ;;
  esac || exit 1
done

# 8) Example/runtime battery.
# B3 golden was rebaselined in Task 0 for the known stale ffa277e6 ordering.
bash scripts/closeout/verify_upgraded.sh "$ZIG"
# Run the 5 runtime goldens and the 29-entry example matrix from
# docs/sf/QUICK_REF.md; record each rc/stdout/md5. No aggregate runner exists.

# 9) Win32/Win9x gates when emission or target code is touched.
export WINEPREFIX=/home/node/.wine32
export WINEARCH=win32
bash scripts/win32_cross/cross_build_run.sh "$ZIG" examples/z98/hello/main.zig /tmp/cdf_win /tmp/cdf_win/prog.exe
bash scripts/win32_cross/cross_nocrt.sh "$ZIG" examples/z98/hello/main.zig /tmp/cdf_nocrt /tmp/cdf_nocrt/prog.exe
bash scripts/win32_cross/cross_compiler.sh "$ZIG" /tmp/cdf_self /tmp/cdf_self/zig1.exe examples/z98/hello/main.zig
# CRT exe imports MSVCRT by design; the no-CRT exe is the 9x import-gate target.
bash scripts/win32_cross/check_win9x_imports.sh /tmp/cdf_nocrt/prog.exe 9x
bash scripts/compiler/gate_win_compat.sh "$ZIG" --exe /tmp/cdf_nocrt/prog.exe
bash scripts/compiler/gate_win_prelude_guard.sh "$ZIG"
```

Record the exact commands/outputs in the task report. If a gate moves unexpectedly, stop and investigate; do not update the baseline in that task.

---

### Task 0: Reconcile repros, references, counts, and baseline

**Files:**
- Modify: `repro/compiler_defects/README.md`
- Modify: `examples/torrent_example_defects.md` (only durable-repro lines/blank lines/D20 wording)
- Modify: `README.md`, `docs/sf/QUICK_REF.md`, `docs/sf/AGENTS.md`, `repro/mi_matrix/EXPECTED_FAIL.md` (current count/version claims only)
- Modify: `examples/z98/rogue_mud_upgraded/demo/canonical_move_expected.txt` (operator-approved B3 stale-golden rebaseline)
- Modify: `scripts/closeout/verify_upgraded.sh`, `scripts/closeout/run_upgraded.sh` (worktree-relative ROOT; operator-approved)
- Create: `scripts/compiler/gate_compiler_defects.sh`
- No `sf/src` changes.

**Interfaces:**
- Consumes: commit `20311802` repro tree; current seed v153; current corpus/stdlib/gate scripts.
- Produces: a passing focused defect gate with current expected outcomes; re-anchored current counts; a recorded baseline for every later battery.

- [ ] **Step 1: Set up the worktree and record the baseline compiler.**

```bash
git worktree add .worktrees/compiler-critical-defects -b compiler/critical-defects 20311802
cd .worktrees/compiler-critical-defects
rm -rf /tmp/cdf_base
bash scripts/seed/build_from_seed.sh release/seed/zig1-seed.tgz /tmp/cdf_base
ZIG=/tmp/cdf_base/zig1_5_clean
```

Record `hop1/hop2/hop3`, the compiler md5, and the baseline counts:

```bash
bash scripts/corpus/list_corpus_dirs.sh | wc -l
bash scripts/corpus/classify "$ZIG" /tmp/cdf_corpus_before.tsv
bash scripts/stdlib/verify_stdlib.sh "$ZIG"
bash scripts/check_emit_support.sh "$ZIG"
bash scripts/compiler/gate_lower_depth.sh "$ZIG"
bash scripts/closeout/verify_upgraded.sh "$ZIG"
```

Expected at v153: fixed point `a2fc81055dc1cb7a67099fe3934d22ee`; stdlib 377/0 + 10/0; emit support 9/9; frozen-1124 1124 lines. Live corpus count is currently observed as 1286 even though README says 1279; record the measured value.

- [ ] **Step 1b: Rebaseline the one stale B3 golden (operator-approved).**

B3 `canonical_move_expected.txt` predates `ffa277e6`, which changed `@stdoutWrite` from buffered `fwrite(stdout)` to direct `pal_print_stdout`. Current `main.zig:41/56/65/93` prints startup messages before the first render at `:132/:272`, so current output is messages-first; the committed golden is screen-first. Rebaseline only this golden, and document that this is not a regression.

```bash
LOG=/tmp/cdf_b3_verify_before.log
bash scripts/closeout/verify_upgraded.sh "$ZIG" >"$LOG" 2>&1 || true
W=$(sed -n 's/^   scratch: //p' "$LOG")
test -f "$W/B3-run/out"
cp "$W/B3-run/out" examples/z98/rogue_mud_upgraded/demo/canonical_move_expected.txt
md5sum examples/z98/rogue_mud_upgraded/demo/canonical_move_expected.txt
# Must be 19a16722baf9bc3d1d9905b0afd3b09a.
bash scripts/closeout/verify_upgraded.sh "$ZIG"
# Must print CLOSEOUT OK.
```

- [ ] **Step 1c: Make the closeout harness worktree-relative (operator-approved).**

`verify_upgraded.sh:26` and `run_upgraded.sh:6` hardcode `/workspace/znineeight`, so a linked-worktree battery reads the main tree golden. Change both to:

```bash
ROOT=${ROOT:-$(cd "$(dirname "$0")/../.." && pwd)}
```

Keep explicit `ROOT` overrides working. Do not change any other behavior or output. Re-run from the worktree:

```bash
bash scripts/closeout/verify_upgraded.sh "$ZIG"
# Must print CLOSEOUT OK and must exercise this worktree's B3 golden.
```

- [ ] **Step 2: Fix the repro review findings.**

In `repro/compiler_defects/README.md`:

- D16 row must say **3 accepted / 2 rejected**, with the rejected diagnostics `error[3000]` and `error[20]` named.
- The “every subdirectory has NOTES.md” sentence must except `D28_zero_length_array_const/`, which is README-only by design.
- Keep the index table accurate for all 12 IDs.

In `examples/torrent_example_defects.md`:

- Trim the extra blank line after each `**Durable repro:**` insertion if the diff is not already one-line-per-entry.
- In D20, state that the committed repro uses the function-local form; the module-scope parenthesized form did not cascade on the current compiler. Do not change the defect claim.

- [ ] **Step 3: Add the focused defect gate.**

Create `scripts/compiler/gate_compiler_defects.sh`:

- Requires `ZIG` as the first argument.
- Runs from the repo root.
- Supports cases: `run`, `build_fail`, `check_fail`, `emit_contains`, `emit_not_contains`, and `run_emit`.
- Uses one table with `case|entry|mode|expected`. Task 0 sets the **current** expected outcome for every case; each fix task flips its case to the fixed contract.
- Cases at Task 0:

```text
D17  repro/compiler_defects/D17_optional_array_return/main.zig       build_fail   assignment to expression with array type
D18  repro/compiler_defects/D18_nested_array_field_store/main.zig    run          1 0
D22  repro/compiler_defects/D22_owc_bare_fnptr/main.zig              run          5
D23  repro/compiler_defects/D23_mingw_fnptr_cast/main.zig            emit_contains FS_
D24  repro/compiler_defects/D24_untyped_nested_array_literal/main.zig build_fail  incompatible types
D25  repro/compiler_defects/D25_fixed_array_return/main.zig          build_fail   function returning an array
D26  repro/compiler_defects/D26_cross_module_fn_alias/main.zig       build_fail   expected ';'
D28  repro/mi_matrix/zero_len_array_init_xmod/main.zig               run_emit     0 | contains "{  }"
```

- The gate must print `DEFECT GATE OK` and exit 0 at Task 0. It is off-corpus; it does not change corpus/stdlib counts.

- [ ] **Step 4: Re-anchor current count/version claims.**

Measure first, then update only claims that are presented as current:

- `README.md` current corpus/stdlib counts and `EXPECTED_FAIL` version.
- `docs/sf/QUICK_REF.md` current corpus/stdlib counts.
- `docs/sf/AGENTS.md` `check_emit_support.sh` count.
- Keep historical sections labelled historical.
- Do not edit `scripts/corpus/frozen_1124.txt` or `scripts/stdlib/expected_dirs.txt`.
- Verify the off-corpus tree:

```bash
bash scripts/corpus/list_corpus_dirs.sh | grep compiler_defects && exit 1 || true
```

- [ ] **Step 5: Run the baseline battery.**

Run the Common Battery Gate once at Task 0 and save `/tmp/cdf_corpus_before.tsv` and the frozen anchor. It must be clean before any compiler change.

- [ ] **Step 6: Commit.**

```bash
git add repro/compiler_defects/README.md examples/torrent_example_defects.md \
  README.md docs/sf/QUICK_REF.md docs/sf/AGENTS.md \
  repro/mi_matrix/EXPECTED_FAIL.md scripts/compiler/gate_compiler_defects.sh \
  examples/z98/rogue_mud_upgraded/demo/canonical_move_expected.txt
git commit -m "test(compiler): reconcile defect repros, counts, and gates"
```

---

### Task 1: I1 — D18 nested field-array lvalue root cause

**Files:**
- Create: `docs/superpowers/specs/2026-12-02-compiler-critical-defect-root-causes.md`
- No product code.

**Interfaces:**
- Consumes: D18 repro and ledger; `lowerAssignLValue`, `lowerLValueAddr`, `lowerIndexElemAddr`, `d5BaseChainHasIndex`, `lowerFieldStore`.
- Produces: a GO/NO-GO verdict and a frozen fix/doc/test contract for F1.

- [ ] **Step 1: Reproduce and record.**

Run the D18 `main.zig` and a new scratch `&s.exp.hold[i]` shape. Record the emitted C, run output, and the D5/D7.3 controls.

- [ ] **Step 2: Answer the common investigation contract.**

Answer all nine questions from spec §7, plus:

- Is the `d5BaseChainHasIndex` gate the first wrong state, or is it a downstream symptom?
- Does the address-of path need the same fix?
- Which D5/D7.3 fixtures and 8 pins could move?
- Is a broad “always compose lvalue bases by address” change necessary, or is the field-chain extension sufficient?

- [ ] **Step 3: Write the GO/NO-GO section and commit.**

Append the D18 section to the root-cause spec. Commit `docs(compiler): investigate D18 nested field-array lvalues`.

---

### Task 1a: I1 contract amendment — indexed-base address-of

**Files:**
- Modify: `docs/superpowers/specs/2026-12-02-compiler-critical-defect-root-causes.md`
- No product code.

**Interfaces:**
- Consumes: committed I1 GO; operator scope expansion; I1 report evidence for `&backing[i].peer_id[1]`.
- Produces: revised frozen contract for F1 that covers D18 nested field chains **and** the approved adjacent indexed-base address-of hazard.

- [ ] **Step 1: Add the indexed-base address-of shape.**

In the D18 root-cause section, record the `&backing[i].peer_id[1]` probe: currently `0` instead of `11`, with an incompatible-pointer warning and pointer-to-array `BIN_ADD` scaling. Identify the first wrong state in `lowerIndexElemAddr` around `sf/src/lower.zig:5853-5879` (recovered `*[N]T` base selecting `BIN_ADD`).

- [ ] **Step 2: Revise the fix contract and battery forecast.**

- Add the required `load_index{decay=1}` selection for a recovered `*[N]T` element address; it is not just a nested-field gate change.
- Keep the narrow D18 nested-field force.
- Add the durable `indexed_base_address_of.zig` fixture, expected stdout `11`.
- State that existing D5/D7.3 store/copy controls remain byte-identical; only the previously broken indexed-base address-of shape moves.
- Remove the old “F1 must not touch the D5 address arm” prohibition and replace it with the approved bounded scope.
- Any additional D5/D7.3 movement is STOP.

- [ ] **Step 3: Commit.**

```bash
git add docs/superpowers/specs/2026-12-02-compiler-critical-defect-root-causes.md
git commit -m "docs(compiler): expand D18 contract to indexed-base address-of"
```

---

### Task 1b: C6 — repair lower-depth case 6 recorded reference

**Files:**
- Modify: `scripts/compiler/gate_lower_depth.sh`
- No product code.

**Interfaces:**
- Consumes: I1 evidence that current and explicit baseline both emit `cbf49fb97ee52ff06ee75a45ce3d8ee6` while the recorded reference is `cdbb8746c4468252aaf1df1c589fc4d2`.
- Produces: a corrected C6 reference with evidence, without changing any compiler behavior.

- [ ] **Step 1: Reconfirm the mismatch.**

```bash
GATE_BASELINE_ZIG1=/tmp/cdf_base/zig1_5_clean \
  bash scripts/compiler/gate_lower_depth.sh /tmp/cdf_base/zig1_5_clean
```

Record that case 6 prints `new == baseline`, both `cbf49fb9…`, while `recorded` is `cdbb8746…`. Record that all other cases pass.

- [ ] **Step 2: Repair only the recorded reference.**

Change `C6_REF_MD5` in `scripts/compiler/gate_lower_depth.sh` to `cbf49fb97ee52ff06ee75a45ce3d8ee6`. Update the adjacent comment to say the reference was re-derived from the v153 fixed-point baseline. Do not change the fixture, bounds, other pins, or gate behavior.

- [ ] **Step 3: Rerun and commit.**

```bash
GATE_BASELINE_ZIG1=/tmp/cdf_base/zig1_5_clean \
  bash scripts/compiler/gate_lower_depth.sh /tmp/cdf_base/zig1_5_clean
# Must print LOWER_DEPTH GATE OK.
git add scripts/compiler/gate_lower_depth.sh
git commit -m "test(compiler): repair lower-depth C6 reference"
```

This is not authorization to rebaseline any other pin. Any other movement is STOP.

---

### Task 2: I2 — D17 + D25 array-by-value root cause

**Files:**
- Modify: `docs/superpowers/specs/2026-12-02-compiler-critical-defect-root-causes.md`
- No product code.

**Interfaces:**
- Consumes: D17/D25 repros, optional wrap/unwrap emission, `.ret`, `.call`/`.call_direct`, array-copy arms in `c89_emit.zig`.
- Produces: one shared transport contract for F2, or a proven reason the two cannot share.

- [ ] **Step 1: Reproduce both shapes and inspect the emitted C.**

Record optional wrap/unwrap, function return, and call-site assignment C. Compare with the existing `.assign` array-copy path.

- [ ] **Step 2: Answer the common contract, plus:**

- Can one helper cover optional payload copy and return/call assignment?
- Does the ABI need a hidden result/out-param, or is a destination copy sufficient for Z98’s call lowering?
- What happens with arrays of structs, arrays of slices, nested arrays, and `volatile`?
- Does `tests/analyzers/array_value_return_ok.zig` change if the fix is structural-only?
- What is the rejected emitter-only per-surface patch and why?

- [ ] **Step 3: Write the GO/NO-GO section and commit.**

Commit `docs(compiler): investigate D17 D25 array-by-value transport`.

---

### Task 2a: I2 contract amendment — emitter-only and bounded transport

**Files:**
- Modify: `docs/superpowers/specs/2026-12-02-compiler-critical-defect-root-causes.md`
- No product code.

**Interfaces:**
- Consumes: committed I2 GO; operator rulings: Task 9 narrows to `c89_emit.zig`; F2 excludes extern/error-union/async; exported array-return functions are not eligible without a separate ABI ruling.
- Produces: revised frozen F2 contract and doc list covering only internal, non-extern, non-export array returns.

- [ ] **Step 1: Prove the export boundary.**

Search the current `sf/src` and corpus for any exported or extern Z98 function whose semantic return type is a fixed array. Record the exact command and result. If any exported array-return function exists, STOP: that is a public C ABI decision outside this Task 2a contract. Extern declarations remain existing-ABI and out of F2 scope.

- [ ] **Step 2: Revise the I2 contract.**

- Remove `lower.zig` from F2 product scope; record that the fix is `sf/src/c89_emit.zig` only and why a lowering edit is unnecessary/harmful to async frame layout.
- Make hidden-result eligibility: internal, non-extern, non-export Z98 array-return functions only.
- Explicitly exclude actual extern declarations, `.unwrap_optional_abi`, error-union array payloads, and async `.store`/`.load` transport.
- Remove `sf/docs/tech_docs/07_lir_lowering.md` from F2’s edit list; record “no F2 edit” because lowering does not change. Keep `08_c89_emission.md`, `docs/reference/c89_emission.md`, and `docs/reference/function_signatures_c89.md`.
- Keep the one-copy-dispatcher and one-hidden-result rule, D17/D25 expected outputs, control fixtures, and battery forecast.
- End the revised section with an explicit GO/NO-GO and frozen F2 contract recap.

- [ ] **Step 3: Commit.**

```bash
git add docs/superpowers/specs/2026-12-02-compiler-critical-defect-root-causes.md
git commit -m "docs(compiler): bound D17 D25 transport to emitter-only"
```

---

### Task 3: I3 — D24 untyped nested array field root cause

**Files:**
- Modify: `docs/superpowers/specs/2026-12-02-compiler-critical-defect-root-causes.md`
- No product code.

**Interfaces:**
- Consumes: D24 repro, `semanticAnalyzerInitStructFields`, `semanticAnalyzerResolveTupleLiteral`, `semanticAnalyzerTypeArrayLiteralTree`, module-scope call site, `assign_field`/zero-fill emitter.
- Produces: the sema/lowering contract for F3.

- [ ] **Step 1: Reproduce the typed and untyped controls; record the module-init C.**

- [ ] **Step 2: Answer the common contract, plus:**

- Is the missing expected-type application the first wrong state?
- Why is the D12 helper only called for module vars? Is the local rule obsolete, moved, or missing?
- Does the fix belong in struct-field init, tuple resolution, lower materialization, emitter, or a combination?
- What happens to module-scope untyped arrays, local arrays, arrays of anonymous structs, and arrays of slices?
- What is the rejected emitter-only zero-fill patch and why is it tech debt?

- [ ] **Step 3: Write the GO/NO-GO section and commit.**

Commit `docs(compiler): investigate D24 untyped nested array fields`.

---

### Task 4: I4 — D26 cross-module function alias root cause

**Files:**
- Modify: `docs/superpowers/specs/2026-12-02-compiler-critical-defect-root-causes.md`
- No product code.

**Interfaces:**
- Consumes: D26 repro, module-member sema, function symbol type, `CIE_FN`, fn-pointer-used flag/typedef emission.
- Produces: the typing/flag contract for F4.

- [ ] **Step 1: Reproduce and inspect the emitted typedef/initializer.**

- [ ] **Step 2: Answer the common contract, plus:**

- Does sema ever promote a module function value to `*fn`, or does it stay bare `fn_type`?
- Is the missing `typeRegistryMarkFnPtrUsed` the first wrong state, or is the bare type itself the root?
- Why does an explicit `fn(...)` annotation work? What is the correct analogue for a value alias?
- What happens to same-module aliases, cross-module aliases, function parameters/returns, and callconv-qualified functions?
- What is the rejected `CIE_FN`-only patch and why?

- [ ] **Step 3: Write the GO/NO-GO section and commit.**

Commit `docs(compiler): investigate D26 cross-module function aliases`.

---

### Task 4a: I4a — same-module extern-bodied function alias root cause

**Files:**
- Modify: `docs/superpowers/specs/2026-12-02-compiler-critical-defect-root-causes.md`
- No product code.

**Interfaces:**
- Consumes: I4’s separate same-module extern-bodied alias probes; explicit and inferred pointer forms; `CIE_FN`/`emitConstInitFnName`.
- Produces: a GO/NO-GO verdict and frozen F4b fix/doc/test contract, or a proven reason not to fix it.

- [ ] **Step 1: Reproduce the separate defect.**

Reproduce both annotated and unannotated same-module aliases of an extern-bodied function. Inspect the emitted `CIE_FN` target, the definition name, and the resulting C error. Include a cross-module extern control if the same root applies.

- [ ] **Step 2: Answer the common investigation contract, plus:**

- Is the first wrong state `CIE_FN` target naming, the declaration type, or a later emitter choice?
- Why does explicit pointer annotation still fail?
- Does the fix belong in const-init name emission, sema, or type/linkage metadata?
- What happens for cdecl, stdcall, cross-module, and header-declared externs?
- What is the rejected emitter-cast-only patch and why?

- [ ] **Step 3: Write the GO/NO-GO section and commit.**

Append the section to the root-cause doc. It must end with explicit GO/NO-GO and a frozen F4b contract, but no product code. Commit:

```bash
git add docs/superpowers/specs/2026-12-02-compiler-critical-defect-root-causes.md
git commit -m "docs(compiler): investigate same-module extern function aliases"
```

Do not implement F4b in this task. Do not merge this separate defect into the D26/F4 contract.

---

### Task 5: I5 — D28 zero-length array const root cause

**Files:**
- Modify: `docs/superpowers/specs/2026-12-02-compiler-critical-defect-root-causes.md`
- No product code.

**Interfaces:**
- Consumes: D28 corpus fixture, `emitArrayType`, `emitConstInitAgg`, const-init aggregate builder, OWC expectations.
- Produces: the const-init contract for F5.

- [ ] **Step 1: Reproduce GCC and inspect the emitted typedef/initializer.**

- [ ] **Step 2: Answer the common contract, plus:**

- Is the first wrong state the zero-child aggregate or the `[1]` clamp?
- What exact C initializer is valid for a struct-element and scalar-element zero-length array under OWC 1.9?
- Can the fix preserve logical length 0, slicing, `sizeof`-based copies, and the existing `[1]` storage model?
- What OWC evidence is available, and what must the operator run?
- What is the rejected typedef-length change and why?

- [ ] **Step 3: Write the GO/NO-GO section and commit.**

Commit `docs(compiler): investigate D28 zero-length array initializers`.

---

### Task 6: I6 — D22 OWC bare function-pointer root cause

**Files:**
- Modify: `docs/superpowers/specs/2026-12-02-compiler-critical-defect-root-causes.md`
- No product code.

**Interfaces:**
- Consumes: D22 repro, `emitFnPtrType`, callconv parser/type registry flags, `Z98_STDCALL`, OWC default convention.
- Produces: the explicit-cdecl contract for F6.

- [ ] **Step 1: Reproduce the emitted typedef and record the Linux baseline.**

- [ ] **Step 2: Answer the common contract, plus:**

- What exact token/spelling is correct for OWC, MSVC 6, MinGW, and non-Windows?
- Does the fix belong in `emitFnPtrType`, a support macro, or the type registry?
- Does it affect stdcall, variadic, function definitions, or only bare fn-pointer typedefs?
- What OWC/Win98 evidence is required, and what is the fallback if the hardware leg is unavailable?
- What is the rejected “rely on the default” and “model every C type” approaches?

- [ ] **Step 3: Write the GO/NO-GO section and commit.**

Commit `docs(compiler): investigate D22 OpenWatcom function pointers`.

---

### Task 7: I7 — D23 MinGW Win32 extern-cast root cause

**Files:**
- Modify: `docs/superpowers/specs/2026-12-02-compiler-critical-defect-root-causes.md`
- No product code.

**Interfaces:**
- Consumes: D23 repro, `emitCalleeExpr`, `emitFnPtrType`, `moduleClosureHasCIncludes`, `emitExternDeclFor`, `std_file` prelude, GCC 3.4.2 evidence.
- Produces: the precise header-visibility and direct-call contract for F7.

- [ ] **Step 1: Reproduce the cast and inspect the include closure.**

- [ ] **Step 2: Answer the common contract, plus:**

- What is the precise signal that the C compiler will see the real prototype?
- Is `moduleClosureHasCIncludes` sufficient, or does it need per-symbol/per-header precision?
- Why does the minimal D23 repro lack the header, and what header-covered fixture must be added?
- Does the fix cover `std_file` and other Win32 imports without direct-calling header-less externs?
- What is the rejected scalar-alias-only and blanket direct-call approaches?
- What P4/GCC 3.4.2 evidence is required?

- [ ] **Step 3: Write the GO/NO-GO section and commit.**

Commit `docs(compiler): investigate D23 Win32 extern calls`.

---

### Task 7a: I7a — D23 comprehensive stdcall map and z9gb forecast

**Files:**
- Modify: `docs/superpowers/specs/2026-12-02-compiler-critical-defect-root-causes.md`
- No product code.

**Interfaces:**
- Consumes: I7 root-cause evidence; operator rulings: accept z9gb header-covered direct calls; expand map to all stdcall externs.
- Produces: a revised, exhaustive F7 symbol/header contract and corrected z9gb coverage/forecast.

- [ ] **Step 1: Correct the z9gb closure evidence.**

Remove the false “z9gb has no `@cInclude` closure / keeps cast” claim. Record the real closure paths:
- `dynarec/cache.zig → ctx → cpu/mmu → cart → std_time → <std_time_prelude.h> → <windows.h>`
- `emu.zig`/`input_config.zig → std_file → <std_os_prelude.h>`
- `platform/win32.zig` → `<windows.h>`, `<mmsystem.h>`, `timeBeginPeriod`/`timeEndPeriod`

Add these modules to the F7 expected direct-call/battery forecast.

- [ ] **Step 2: Build the exhaustive stdcall inventory.**

Enumerate every Win32 `extern "stdcall"` declaration in current `sf/src/std_*.zig` and z9gb `platform/win32.zig` that F7 can see. For each symbol record the declaring header and expected disposition (direct call when header visible, cast when header-less). Include `std_os_pal`, `std_dinput_pal`, `std_ddraw_pal`, `std_gfx_pal`, `std_dsound_pal`, `std_file`, and z9gb. Record the exact enumeration command. If any symbol cannot be assigned a header with evidence, STOP.

- [ ] **Step 3: Revise the F7 contract.**

- F7 uses the exhaustive map, not a minimum subset.
- Header-covered mapped stdcall externs call directly; header-less/unmapped keep the cast.
- `std_file` remains the primary acceptance; z9gb header-covered movement is expected and must be in the forecast.
- Any broad std_os/PAL coverage claim must match the enumerated map exactly.
- End with explicit GO/NO-GO and frozen F7 contract.

- [ ] **Step 4: Commit.**

```bash
git add docs/superpowers/specs/2026-12-02-compiler-critical-defect-root-causes.md
git commit -m "docs(compiler): expand D23 stdcall map and z9gb forecast"
```

Do not implement F7 in this task.

---

### Task 7b: A — preflight feasibility audit of the frozen F contracts

**Files:**
- Modify: `docs/superpowers/specs/2026-12-02-compiler-critical-defect-root-causes.md`
- No product code; scratch probes live under `/tmp` only.

**Interfaces:**
- Consumes: I1–I7 frozen contracts, including F1, F2, F3, F4, F4b, and the header-declared follow-up scope.
- Produces: a per-contract GO/NO-GO feasibility verdict with source-backed evidence; no source or test change.

- [ ] **Step 1: Re-verify every contract against current source.**

For each contract, record the exact edit point, the proposed mechanism, and why that mechanism is reachable. For F1–F4b, prove:
- F1: `load_index{decay=1}` and the base-override path exist and are reachable from both store and address-of;
- F2: hidden-result threading is possible at every definition, forward-declaration, typedef, and call site;
- F3: the D12 expected-type helper can be applied recursively at struct-field and local-array sites;
- F4: the unannotated module-const declaration path can return `*fn` while leaving expression/symbol types bare;
- F4b: the `CIE_FN`/`emitConstInitFnName` path can select the original same-module definition name without changing D26, `func_ref`, D22, D23, or header-declared aliases.

For F5–F7, record the contract-to-source mapping at interface level. A contract that cannot be mapped to an existing reachable mechanism is a NO-GO.

- [ ] **Step 2: Build minimal scratch proofs under `/tmp`.**

Use scratch copies, generated C, or isolated probes to test the assumptions behind F1–F4b. Do not edit `sf/src`, tests, fixtures, or gates. If a claim can only be tested by changing product code, record that as an unproven risk and STOP if it blocks feasibility.

- [ ] **Step 3: Confirm task boundaries.**

Verify that F4b is distinct from D26/F4 and that the header-declared extern follow-up is distinct from F4b, F6/D22, and F7/D23. Record the exact ownership and any precondition for each.

- [ ] **Step 4: Record the audit and commit.**

Add a feasibility table to the root-cause doc: contract, edit point, evidence, GO/NO-GO, risk. Stop if any contract is NO-GO.

```bash
git add docs/superpowers/specs/2026-12-02-compiler-critical-defect-root-causes.md
git commit -m "docs(compiler): audit F contract feasibility"
```

Do not implement any F task in this task.

---

### Task 8: F1 — D18 nested field-array and indexed-base lvalue fix

**Files:**
- Modify: `sf/src/lower.zig`
- Modify: `scripts/compiler/gate_compiler_defects.sh` (D18 fixed expectations + D7.3 nonzero regression)
- Modify: `sf/docs/tech_docs/07_lir_lowering.md`, `sf/docs/tech_docs/08_c89_emission.md`
- Modify: `docs/superpowers/specs/2026-12-02-compiler-critical-defect-root-causes.md` (record the authorized D7.3 correction)
- Create: `repro/compiler_defects/D18_nested_array_field_store/address_of.zig`
- Create: `repro/compiler_defects/D18_nested_array_field_store/indexed_base_address_of.zig`
- Create: `repro/mi_matrix/known_excluded/nested_agg_write_ok/sibling_nested_chain_nonzero.zig`

**Interfaces:**
- Consumes: I1 GO plus Task 1a revised contract.
- Produces: nested field-chain and indexed-base element addressing used by both store and address-of; no public API change.

- [ ] **Step 1: Set the gate to the fixed contract and show RED.**

Expected fixed:
- D18 store: `run` prints `0 0`.
- D18 address-of: `run` prints `0 0`.
- Indexed-base address-of: `run` prints `11`.
- D7.3 `sibling_nested_chain`: `run` prints `5 6`.
- D7.3 `sibling_nested_chain_nonzero`: `run` prints `7 9`.

Before the code change, the gate must fail on D18 `1 0`, indexed-base `0`, and D7.3 nonzero `0 0`.

- [ ] **Step 2: Implement the root fix.**

Extend the lvalue address composition so a nested field chain that ends in an indexed array uses the original base, not `lowerIndexElemAddr`’s value temporary. Also fix the approved indexed-base `*[N]T` element-address path to use `load_index{decay=1}` instead of scaling the array pointer with `BIN_ADD`. Do not add a per-fixture special case. Do not change the emitter.

- [ ] **Step 3: Verify focused and run the Common Battery Gate.**

Run the D18 gate (all three cases plus the D7.3 nonzero regression), `nested_agg_write_ok`, D5/D7.3 fixtures, `gate_lower_depth.sh`, then the Common Battery Gate. Expected: D18 store/address-of and the indexed-base address-of move as specified; D7.3 `sibling_nested_chain` runtime stays `5 6` while its emitted C changes to `&(*zT_4)[zT_5]`; the new nonzero regression prints `7 9`; all other D5/D7.3 store/copy emitted C, pins, and goldens stay unchanged. Any other movement is STOP.

- [ ] **Step 4: Update docs and commit.**

```bash
git add sf/src/lower.zig scripts/compiler/gate_compiler_defects.sh \
  sf/docs/tech_docs/07_lir_lowering.md sf/docs/tech_docs/08_c89_emission.md \
  docs/superpowers/specs/2026-12-02-compiler-critical-defect-root-causes.md \
  repro/compiler_defects/D18_nested_array_field_store \
  repro/mi_matrix/known_excluded/nested_agg_write_ok/sibling_nested_chain_nonzero.zig
git commit -m "fix(compiler): lower nested and indexed-base array lvalue addresses"
```

---

### Task 9: F2 — D17 + D25 shared array-by-value transport

**Files:**
- Modify: `sf/src/c89_emit.zig` only
- Modify: `scripts/compiler/gate_compiler_defects.sh` (D17/D25 expected fixed)
- Modify: `sf/docs/tech_docs/08_c89_emission.md`, `docs/reference/c89_emission.md`, `docs/reference/function_signatures_c89.md`

**Interfaces:**
- Consumes: I2 GO plus Task 2a revised contract.
- Produces: one structural array-by-value path used by internal optional payload, return, and call assignment; no array-returning C prototype for eligible functions.

- [ ] **Step 1: Reconfirm the export boundary and set D17/D25 gate cases to fixed.**

Before touching code, run the Task 2a export-boundary check. If any exported array-return function exists, STOP for a separate ABI ruling. Expected fixed: D17 prints the split; D25 prints the row; controls unchanged. Before the fix, both fail at the C build.

- [ ] **Step 2: Implement the shared transport.**

Use the I2-selected mechanism. Optional wrap/unwrap and return/call assignment must use the same helper/ABI. Hidden-result eligibility is internal, non-extern, non-export only. Do not add separate optional-only or return-only copy loops. Do not edit `lower.zig`.

- [ ] **Step 3: Verify focused and run the Common Battery Gate.**

Run D17/D25, controls, `stdlib_str_splitonce_xmod`, `tests/analyzers/array_value_return_ok.zig`, array-copy fixtures, then the Common Battery Gate. Expected: only D17/D25 move; pins/goldens unchanged.

- [ ] **Step 4: Update docs and commit.**

```bash
git add sf/src/c89_emit.zig scripts/compiler/gate_compiler_defects.sh \
  sf/docs/tech_docs/08_c89_emission.md \
  docs/reference/c89_emission.md docs/reference/function_signatures_c89.md
git commit -m "fix(compiler): structurally transport arrays by value"
```

---

### Task 9a: F2a — array transport boundary hardening

**Files:**
- Modify: `sf/src/c89_emit.zig`
- Modify: `scripts/compiler/gate_compiler_defects.sh`
- Create: `repro/compiler_defects/F2_array_transport/array_result_name_collision.zig`
- Create: `repro/compiler_defects/F2_array_transport/exported_array_return.zig`
- Create: `repro/compiler_defects/F2_array_transport/extern_array_return.zig`
- Modify: `sf/docs/tech_docs/08_c89_emission.md`

**Interfaces:**
- Consumes: Task 9 F2 plus its review findings.
- Produces: safe suffix composition, a durable collision probe for the fixed hidden-result name, and a durable negative boundary for exported/extern fixed-array returns.

- [ ] **Step 1: Fix the suffix guard and show the failure mode.**

In `appendOptionalValueSuffix`, keep at least the six bytes of `.value` available after the copied source prefix. The function must never write at or past `buf.len`. Do not change the returned spelling for current short `zT_*` names.

- [ ] **Step 2: Add the hidden-name collision probe.**

Create `array_result_name_collision.zig`: an internal function returning a fixed array with a parameter named `zT_array_result`; call it and print the result. Add a focused gate case expecting the correct output. If the probe collides, mint a hidden-result spelling that cannot collide with a user identifier and update every definition, forward declaration, fn-pointer typedef, return, call, tail-call, and DCE site together. If it does not collide, keep the probe as the regression.

- [ ] **Step 3: Add the exported/extern array-return boundary tests.**

Create `exported_array_return.zig` and `extern_array_return.zig` with fixed-array returns. Add focused gate cases that fail closed: the compiler must not silently produce a successful binary for either shape. The gate must pass only when the build fails with the expected array-return diagnostic; if either shape starts building successfully, the gate fails and an ABI ruling is required.

- [ ] **Step 4: Verify and run the Common Battery Gate.**

Run the new collision probe, both boundary cases, D17/D25, D26 controls, `gate_warn_clean.sh`, then the Common Battery Gate. Expected: no existing C or runtime movement; only the suffix guard, collision probe, and negative boundary cases are new.

- [ ] **Step 5: Update docs and commit.**

```bash
git add sf/src/c89_emit.zig scripts/compiler/gate_compiler_defects.sh \
  repro/compiler_defects/F2_array_transport \
  sf/docs/tech_docs/08_c89_emission.md
git commit -m "fix(compiler): harden array transport boundaries"
```

---

### Task 10: F3 — D24 untyped nested array field fix

**Files:**
- Modify: `sf/src/semantic_analyzer.zig` only
- Modify: `scripts/compiler/gate_compiler_defects.sh` (D24 expected fixed)
- Modify: `sf/docs/tech_docs/05_semantic_analysis.md`, `sf/docs/tech_docs/07_lir_lowering.md`, `sf/docs/tech_docs/08_c89_emission.md`

**Interfaces:**
- Consumes: I3 GO verdict and the D12 expected-type helper.
- Produces: declared-type application for struct-field untyped array literals and local declared arrays, with real array materialization. No lowering or emitter code change.

- [ ] **Step 1: Set D24 gate to fixed and show RED.**

Expected fixed: the untyped table builds and prints the expected contents; the typed control remains green. Before the fix, the gate fails with the zero-fill/int error.

- [ ] **Step 2: Implement sema-first.**

Propagate the known array element type through tuple-child resolution, apply `semanticAnalyzerTypeArrayLiteralTree` at struct-field init, and use the same recursive helper for local declared arrays. Keep module D12 unchanged. Do not edit `lower.zig` or `c89_emit.zig`; the typed control proves the existing lowering/emitter is sufficient.

- [ ] **Step 3: Verify focused and run the Common Battery Gate.**

Run D24, typed control, module-scope untyped-array fixtures, `array_of_struct_literal_xmod`, `stdlib_const_field_decay_ok_xmod`, then the Common Battery Gate. Require `array_of_slices_literal_xmod` to remain FAIL: string-literal→slice element coercion is a separate typed-and-untyped defect and is outside F3.

- [ ] **Step 4: Update docs and commit.**

```bash
git add sf/src/semantic_analyzer.zig \
  scripts/compiler/gate_compiler_defects.sh \
  sf/docs/tech_docs/05_semantic_analysis.md sf/docs/tech_docs/07_lir_lowering.md \
  sf/docs/tech_docs/08_c89_emission.md
git commit -m "fix(compiler): materialize untyped nested array fields"
```

---

### Task 11: F4 — D26 cross-module function alias fix

**Files:**
- Modify: `sf/src/semantic_analyzer.zig` only
- Modify: `scripts/compiler/gate_compiler_defects.sh` (D26 expected fixed)
- Modify: `sf/docs/tech_docs/03_type_resolution.md`, `sf/docs/tech_docs/08_c89_emission.md`

**Interfaces:**
- Consumes: I4 GO verdict.
- Produces: unannotated module const function values carry a function-pointer declaration type and mark the fn-pointer-used flag. No registry/emitter/const-init/lowering edit.

- [ ] **Step 1: Set D26 gate to fixed and show RED.**

Expected fixed: the alias builds and runs with empty stdout; the wrapper control remains green. Before the fix, the C build fails on the empty typedef/cast.

- [ ] **Step 2: Implement sema-only.**

For an unannotated module `const` whose initializer is a valid bare `fn_type`, mark that TypeId used and return `*fn` as the declaration type. Keep expression/symbol types bare. Do not edit `type_registry.zig`, `c89_emit.zig`, `const_init_eval.zig`, or `lower.zig`.

- [ ] **Step 3: Verify focused and run the Common Battery Gate.**

Run D26, wrapper control, `typealias_fn_xmod`, `callconv_*` according to their existing classifications, `emission_opt_fptr_wrap_xmod`, `fnptr_opt_aggregate_*`, then the Common Battery Gate.

- [ ] **Step 4: Update docs and commit.**

```bash
git add sf/src/semantic_analyzer.zig \
  scripts/compiler/gate_compiler_defects.sh \
  sf/docs/tech_docs/03_type_resolution.md sf/docs/tech_docs/08_c89_emission.md
git commit -m "fix(compiler): type cross-module function aliases as pointers"
```

---

### Task 11a: F4b — same-module extern-bodied function alias fix

**Files:**
- Modify: `sf/src/c89_emit.zig` only
- Modify: `scripts/compiler/gate_compiler_defects.sh` (F4b expected fixed)
- Create: `repro/compiler_defects/F4b_same_module_extern_alias/main.zig`
- Modify: `sf/docs/tech_docs/08_c89_emission.md`

**Interfaces:**
- Consumes: Task 4a/I4a GO and the Task 7b feasibility verdict.
- Produces: original-definition target naming for same-module extern-bodied aliases in const-init emission; does not change D26 typing, `func_ref`, D22, D23, or header-declared declarations.

- [ ] **Step 1: Add the durable fixture and show RED.**

Create a same-module extern-bodied annotated alias fixture for both cdecl and stdcall, with a cross-module annotated control. Expected fixed: each same-module alias builds and prints `42`; the control prints `42`. Before the fix, the generated target names the mangled `zF_..._add` instead of the original `add`.

- [ ] **Step 2: Fix the const-init target name.**

In the `CIE_FN`/`emitConstInitFnName` target-naming path, select the original definition identifier for a same-module extern-bodied function symbol while preserving the existing mangled name for other function values. Do not change D26 declaration typing, `func_ref`, D22 cdecl emission, D23 header handling, or header-declared extern declarations.

- [ ] **Step 3: Verify focused and run the Common Battery Gate.**

Run the new same-module cdecl/stdcall fixtures, the cross-module control, D26, the `callconv_*` fixtures, then the Common Battery Gate. The cross-unannotated post-F4 result remains predicted, not measured, unless separately observed. Header-declared externs remain out of scope.

- [ ] **Step 4: Update docs and commit.**

```bash
git add sf/src/c89_emit.zig scripts/compiler/gate_compiler_defects.sh \
  repro/compiler_defects/F4b_same_module_extern_alias \
  sf/docs/tech_docs/08_c89_emission.md
git commit -m "fix(compiler): name same-module extern alias targets"
```

---

### Task 12: F5 — D28 zero-length array const fix

**Files:**
- Modify: `sf/src/c89_emit.zig`, `sf/src/const_init_eval.zig` as I5 requires
- Modify: `scripts/compiler/gate_compiler_defects.sh` (D28 expected fixed)
- Modify: `sf/docs/tech_docs/05_semantic_analysis.md`, `sf/docs/tech_docs/08_c89_emission.md`, `docs/reference/Language_Spec_Z98.md` or manual pointer page if the clamp note needs it

**Interfaces:**
- Consumes: I5 GO verdict.
- Produces: valid C initializer for zero-length arrays under the `[1]` clamp; logical length remains 0.

- [ ] **Step 1: Set D28 gate to fixed and show RED.**

Set the case to `run_emit 0 | not_contains "{  }"`. Expected fixed: the fixture prints `0`; emitted C has no empty `{  }`; GCC/mingw green. Before the fix, the gate’s emitted-C assertion fails.

- [ ] **Step 2: Implement the initializer fix.**

Emit a valid one-element zero initializer while preserving logical length 0. Do not change the array typedef clamp unless I5 proves it is the root and the battery impact is contained.

- [ ] **Step 3: Verify focused, OWC, and the Common Battery Gate.**

Run D28, GCC/mingw, the `[0]T`/slice fixtures, then the Common Battery Gate. Operator OWC 1.9 evidence is required before closeout.

- [ ] **Step 4: Update docs and commit.**

```bash
git add sf/src/c89_emit.zig sf/src/const_init_eval.zig \
  scripts/compiler/gate_compiler_defects.sh \
  sf/docs/tech_docs/05_semantic_analysis.md sf/docs/tech_docs/08_c89_emission.md \
  docs/reference/Language_Spec_Z98.md
git commit -m "fix(compiler): emit valid zero-length array initializers"
```

---

### Task 13: F6 — D22 explicit cdecl for bare function pointers

**Files:**
- Modify: `sf/src/c89_emit.zig`, `sf/src/emit_support.zig`, `sf/src/include/zig_compat.h`
- Modify: `scripts/compiler/gate_compiler_defects.sh` (D22 expected fixed/emit)
- Modify: `scripts/compiler/gate_lower_depth.sh` (approved D22 eight-pin rebaseline only)
- Modify: `sf/docs/tech_docs/08_c89_emission.md`, `sf/docs/tech_docs/10_c_runtime.md`, `docs/reference/c89_emission.md`, `docs/design/C89_Codegen.md`, `docs/sf/manuals/en/vol3-08-win9x.html`, `docs/sf/manuals/en/vol3-11-talking-to-c.html`

**Interfaces:**
- Consumes: I6 GO verdict.
- Produces: explicit cdecl spelling on bare fn-pointer typedefs; no stdcall behavior change; canonical `zig_compat.h` stays byte-identical to the emitted support file.

- [ ] **Step 1: Set D22 gate to fixed and show RED.**

Expected fixed: the emitted typedef carries the cdecl token; Linux run remains `5`. Before the fix, the emitted-C assertion fails.

- [ ] **Step 2: Implement the explicit convention.**

Add `Z98_CDECL` to canonical `sf/src/include/zig_compat.h` and the emitted support path, then emit it on bare/cdecl fn-pointer typedefs on every target. Do not alter `Z98_STDCALL` or variadic handling.

- [ ] **Step 3: Verify focused, OWC, and the Common Battery Gate.**

Run D22, all `callconv_*` fixtures, z9gb ABI controls, then the Common Battery Gate. Operator OWC/Win98 evidence is required. The eight dump pins are expected to move because they contain bare fn-pointer typedefs; update only those eight pins with recorded before/after md5 evidence. Any other pin/golden/corpus movement is STOP.

- [ ] **Step 4: Update docs and commit.**

```bash
git add sf/src/c89_emit.zig sf/src/emit_support.zig sf/src/include/zig_compat.h \
  scripts/compiler/gate_compiler_defects.sh scripts/compiler/gate_lower_depth.sh \
  sf/docs/tech_docs/08_c89_emission.md sf/docs/tech_docs/10_c_runtime.md \
  docs/reference/c89_emission.md docs/design/C89_Codegen.md \
  docs/sf/manuals/en/vol3-08-win9x.html docs/sf/manuals/en/vol3-11-talking-to-c.html
git commit -m "fix(compiler): emit explicit cdecl on bare function pointers"
```

---

### Task 14: F7 — D23 header-aware Win32 extern calls

**Files:**
- Modify: `sf/src/c89_emit.zig`, possibly `sf/src/type_registry.zig`
- Modify/Create: `repro/compiler_defects/D23_mingw_fnptr_cast/header_covered.zig`
- Modify: `scripts/compiler/gate_compiler_defects.sh` (D23 expected fixed)
- Modify: `sf/docs/tech_docs/08_c89_emission.md`, `docs/reference/c89_emission.md`, `docs/sf/QUICK_REF.md`

**Interfaces:**
- Consumes: I7 GO verdict, Task 7a exhaustive map, and the precise header-visibility signal.
- Produces: direct C calls for mapped header-declared stdcall externs; header-less/unmapped externs keep the cast.

- [ ] **Step 1: Set D23 gate to fixed and show RED.**

Expected fixed: the header-covered fixture emits a direct call; the header-less fixture still emits the cast. Before the fix, the header-covered case emits the generic cast.

- [ ] **Step 2: Implement the exhaustive direct-call map.**

Thread the call-site module/header evidence into `emitCalleeExpr`. Use the Task 7a exhaustive stdcall map: direct-call only when the symbol’s declaring header is visible; otherwise keep the existing cast. Do not use “any cInclude” as the predicate. Include the accepted z9gb header-covered movement.

- [ ] **Step 3: Verify focused, z9gb, P4, and the Common Battery Gate.**

Run D23, `callconv_stdcall_decl_xmod`, `std_file`, the z9gb header-covered modules from Task 7a, the 9x import gate, then the Common Battery Gate. Operator P4/GCC 3.4.2 evidence is required.

- [ ] **Step 4: Update docs and commit.**

```bash
git add sf/src/c89_emit.zig sf/src/type_registry.zig \
  repro/compiler_defects/D23_mingw_fnptr_cast/header_covered.zig \
  scripts/compiler/gate_compiler_defects.sh \
  sf/docs/tech_docs/08_c89_emission.md docs/reference/c89_emission.md \
  docs/sf/QUICK_REF.md
git commit -m "fix(compiler): use header prototypes for Win32 extern calls"
```

---

### Task 14b: I8 — pre-14a boundary and alias investigation

**Files:**
- Modify: `docs/superpowers/specs/2026-12-02-compiler-critical-defect-root-causes.md`
- Create: `repro/compiler_defects/I8_hidden_name_exported_collision/main.zig`
- Create: `repro/compiler_defects/I8_net_os_provider/main.zig`
- Create: `repro/compiler_defects/D23_mingw_fnptr_cast/unrelated_include.zig`
- No product code.

**Interfaces:**
- Consumes: F2a, F6, F7, and the Task 14 review/deferred list.
- Produces: a GO/NO-GO verdict and frozen F8 contract for the hidden-name collision, `*_os` provider mapping, D23 negative include case, and F6 baseline references.

- [ ] **Step 1: Reproduce the hidden-result exported-name collision.**

Create an exported global named `zT_array_result` plus an internal hidden array-return function that references it. Record the generated C and runtime behavior. Prove whether the hidden parameter shadows the exported global. Determine whether a compiler-reserved hidden name can fix it without a public ABI/language rule; if not, STOP and present.

- [ ] **Step 2: Reproduce the `*_os` provider-map case.**

Create a module that includes only `<winsock.h>` and uses `accept_os`/`connect_os`. Record whether F7 emits a direct call without `net_prelude.h` and whether that build fails. Decide whether those names must map to `net_prelude.h`; if the fix conflicts with the frozen F7 map, STOP and present.

- [ ] **Step 3: Prove the D23 unrelated-include negative case.**

Add `unrelated_include.zig` with `<stdio.h>` + `CreateFileA`. Show that the current predicate keeps the cast and that an “any cInclude” predicate would direct-call. Freeze the expected fixture/gate assertion.

- [ ] **Step 4: Reproduce F6 optional-baseline staleness.**

Run `gate_lower_depth.sh` with a supplied `GATE_BASELINE_ZIG1`. Record cases 6/8/9 and `C6_REF_MD5`. Decide whether F8 updates those references or documents the skip explicitly; do not change the eight approved pins.

- [ ] **Step 5: Record the audit and commit.**

Add the I8 evidence, risks, and frozen F8 contract to the root-cause doc. STOP if any item is NO-GO.

```bash
git add docs/superpowers/specs/2026-12-02-compiler-critical-defect-root-causes.md \
  repro/compiler_defects/I8_hidden_name_exported_collision \
  repro/compiler_defects/I8_net_os_provider \
  repro/compiler_defects/D23_mingw_fnptr_cast/unrelated_include.zig
git commit -m "docs(compiler): investigate pre-14a boundary hardening"
```

---

### Task 14c: F8 — pre-14a boundary hardening fix

**Files:**
- Modify: `sf/src/c89_emit.zig`
- Modify: `scripts/compiler/gate_compiler_defects.sh`
- Modify: `scripts/compiler/gate_lower_depth.sh` only if I8 approves F6 reference updates
- Modify/Create: I8 `net_os` and D23 unrelated-include fixtures and gate rows
- Modify: `sf/docs/tech_docs/08_c89_emission.md`, `sf/docs/tech_docs/10_c_runtime.md` as applicable
- Modify: `examples/torrent_example_defects.md` (record D29)
- Modify: `docs/superpowers/specs/2026-12-02-compiler-critical-defect-root-causes.md` (record the D29 deferral)

**Interfaces:**
- Consumes: Task 14b/I8 GO for `*_os`, D23 unrelated include, and F6 references; hidden-name collision is deferred as D29.
- Produces: corrected `*_os` provider mapping, D23 negative include guard, F6 baseline handling, and a documented open D29; no hidden-name product change and no Task 14a change.

- [ ] **Step 1: Set the runnable I8 gate cases and show RED.**

Add only the `winsock.h`-only `*_os` and unrelated-include cases. Show the current misbehavior before the product change. Do not add a hidden-name correctness gate; that item is deferred as D29.

- [ ] **Step 2: Record D29 and do not fix the hidden-name collision.**

In `examples/torrent_example_defects.md`, add D29 to the open list and document the hidden-result/exported-name collision: repro path, symptom, generated C, trigger conditions, likelihood, workaround, proposed fix options, and the `__` reservation caveat. Update the I8 root-cause section to record that F8 does not claim a hidden-name fix. Do not change the hidden-result name or export-name ABI.

- [ ] **Step 3: Fix the `*_os` provider mapping and D23 negative case.**

Map `accept_os`/`connect_os`/`send_os`/`recv_os`/`select_os` to `net_prelude.h`, which supplies their emitted spelling. Add the unrelated-include fixture/gate so an “any cInclude” regression fails closed and the header-less call keeps its cast.

- [ ] **Step 4: Resolve the F6 baseline references.**

Apply I8’s decision: update cases 6/8/9 and `C6_REF_MD5` with recorded evidence, and fix the default pre-F6 baseline path so a run without `GATE_BASELINE_ZIG1` cannot compare a pre-F6 baseline against the post-F6 reference. Update, remove, or explicitly detect/skip a pre-F6 default. Do not move any additional dump pin.

- [ ] **Step 5: Verify and run the Common Battery Gate.**

Run the I8 `net_os`/D23 fixtures, `std_file`, z9gb header-covered modules, `callconv_stdcall_decl_xmod`, the 9x import gate, then the full Common Battery Gate. No public ABI or Task 14a change.

- [ ] **Step 6: Update docs and commit.**

```bash
git add sf/src/c89_emit.zig scripts/compiler/gate_compiler_defects.sh \
  scripts/compiler/gate_lower_depth.sh \
  repro/compiler_defects/I8_net_os_provider \
  repro/compiler_defects/D23_mingw_fnptr_cast/unrelated_include.zig \
  sf/docs/tech_docs/08_c89_emission.md sf/docs/tech_docs/10_c_runtime.md \
  examples/torrent_example_defects.md \
  docs/superpowers/specs/2026-12-02-compiler-critical-defect-root-causes.md
git commit -m "fix(compiler): harden pre-14a boundaries"
```

If Step 3 STOPs, commit only the D29/root-cause evidence updates; do not change product code.

---

### Task 14a: H — header-declared same-module extern alias follow-up

**Files:**
- Modify: `docs/superpowers/specs/2026-12-02-compiler-critical-defect-root-causes.md`
- Modify: `sf/src/c89_emit.zig` only if Step 1 proves the same target-naming root
- Modify: `scripts/compiler/gate_compiler_defects.sh` (H expected fixed if implemented)
- Create: `repro/compiler_defects/H1_header_declared_extern_alias/main.zig`
- Modify: `sf/docs/tech_docs/08_c89_emission.md`; modify `03_type_resolution.md` only if the declaration/type rule changes

**Interfaces:**
- Consumes: Task 4a/I4a evidence, Task 11a/F4b outcome, and the Task 7b feasibility verdict.
- Produces: either a proven root cause and bounded fix for header-declared same-module extern aliases, or an explicit STOP ruling that this shape needs separate header/prototype semantics.

- [ ] **Step 1: Reproduce and classify.**

Create a header-declared same-module extern alias fixture: a visible declaration/prototype with no same-module body, alongside the F4b extern-bodied control. Record generated C, the alias target name, and the exact difference from F4b. If the shape is not reproducible, record that evidence and STOP without a product change.

- [ ] **Step 2: Decide the root and boundary.**

If the failure is only the `CIE_FN`/`emitConstInitFnName` original-name selection already fixed by F4b, extend that fix to the header-declared case with an explicit declaration-visibility predicate. If the fix requires new header/prototype semantics, an ABI change, or a new public rule, STOP and present the options; do not fold it into F4b or F7.

- [ ] **Step 3: Verify and run the Common Battery Gate.**

If implemented, run the new header-declared cdecl/stdcall fixture, the F4b fixture, D26, D23 header-covered/header-less controls, then the Common Battery Gate. If stopped, record the blocking evidence and do not change product code.

- [ ] **Step 4: Update docs and commit.**

```bash
git add docs/superpowers/specs/2026-12-02-compiler-critical-defect-root-causes.md \
  sf/src/c89_emit.zig scripts/compiler/gate_compiler_defects.sh \
  repro/compiler_defects/H1_header_declared_extern_alias \
  sf/docs/tech_docs/08_c89_emission.md sf/docs/tech_docs/03_type_resolution.md
git commit -m "fix(compiler): resolve header-declared extern alias targets"
```

If Step 2 stops, commit only the root-cause doc/evidence update, not product code.

---

### Task 15: Closeout — final battery, seed rotation, docs, review

**Files:**
- Modify: `release/seed/zig1-seed.tgz`, `release/seed/zig1_seed_w9.zip`, `release/seed/CHANGELOG.md`
- Modify: `README.md`, `docs/sf/QUICK_REF.md`, `docs/sf/manuals/en/vol5-11-c-interop.html`, `examples/z98/rogue_mud_upgraded/demo/README.md`, `examples/torrent_example_defects.md`, `examples/z98/undersanded/NOTES.md`
- Modify: `docs/superpowers/specs/2026-12-02-compiler-critical-defect-root-causes.md` (final outcomes)
- No compiler code changes.

**Interfaces:**
- Consumes: all F tasks green, including F2a (Task 9a), F8 (Task 14c), F4b (Task 11a), and the bounded header-declared follow-up (Task 14a); root-cause spec complete.
- Produces: final seed, updated records, closed ledger entries, and a reviewed branch.

- [ ] **Step 1: Run the Common Battery Gate on the final branch.**

Record every count, pin, golden, and Windows gate. Any unexpected movement is a STOP.

- [ ] **Step 2: Rotate the seed.**

Use the next unused seed version after the current seed (coordinate with any concurrently merged plan; do not hard-code a version if v154 is already taken). Verify:

- archive and Win9x zip contain the current `sf/src/std*.zig` set;
- manifest line count and md5;
- fixed-point closure;
- archive/zip byte identity;
- README/QUICK_REF/CHANGELOG counts.

- [ ] **Step 3: Close the defect ledger entries.**

Remove the fixed D17/D18/D22/D23/D24/D25/D26/D28 entries from the open list, preserve IDs, and record the history in the closeout notes/CHANGELOG. Do not renumber. Narrow the D24 wording so it does not claim every untyped field literal is zero-filled: fully comptime module constants already work. Record string-literal→slice element coercion as a separate open defect; do not fold it into D24 closure. Record F4b separately from D26: if Task 11a lands, record the same-module extern-bodied alias fix; if it does not, keep it open. Record Task 14a separately from F4b and F7: if it STOPs, preserve the header-declared extern alias as an open follow-up with its evidence; do not claim broad extern-alias closure. Keep D29 in the open defect list with its deferral and likelihood note; do not claim hidden-result name hardening. Finish the F6 documentation pass in `docs/sf/QUICK_REF.md` and `vol5-11-c-interop.html`, and record the F8 baseline decision. Update the demo README’s stale B3 md5 in the same docs pass.

- [ ] **Step 4: Record hardware evidence.**

Attach operator results for:

- OWC 1.9: D22 and D28;
- MinGW GCC 3.4.2/P4: D23 (no `int $5`);
- Win98: runtime smoke.

Wine is evidence only; it does not satisfy these gates.

- [ ] **Step 5: Whole-branch review and stop.**

Run the final whole-branch review. Do not push or merge without explicit instruction. Commit the closeout records:

```bash
git add release/seed README.md docs/sf/QUICK_REF.md \
  docs/sf/manuals/en/vol5-11-c-interop.html \
  examples/z98/rogue_mud_upgraded/demo/README.md \
  examples/torrent_example_defects.md examples/z98/undersanded/NOTES.md \
  docs/superpowers/specs/2026-12-02-compiler-critical-defect-root-causes.md
git commit -m "chore(compiler): close critical defect fixes and rotate seed"
```

---

### Task 16: I9 — array-value sources and upstream root-cause investigation

**Files:**
- Modify: `docs/superpowers/specs/2026-12-02-compiler-critical-defect-root-causes.md`
- Create: `repro/compiler_defects/I9_array_sources/` (durable repro set)
- Scratch evidence: `/tmp/i9_array_sources/` only
- No product code.

**Interfaces:**
- Consumes: F2/F2a, D17/D25 original evidence, D18/D28/D29/D30 boundaries, and the final-review array-source findings.
- Produces: a Zig-version-pinned repro set, first-wrong-pass table, blast-radius map, and a frozen F9 contract. F9’s mechanism is not chosen in advance.

- [ ] **Step 1: Pin the parity target.**

Record the newest official Zig release available at execution, minimum **0.17**. Do not use 0.15.2 as the parity target. Record the exact version and the official array-value/array-parameter semantics used for expected results.

- [ ] **Step 2: Build the durable repro matrix.**

Cover at least:
1. `return s.field` for `[N]T`;
2. `return p.*` for `[N]T`;
3. optional field/deref array return;
4. one-dimensional array parameter return;
5. nested-array parameter return;
6. array field used as a call argument;
7. array field assigned to a local;
8. mutable array-parameter behavior;
9. same-type tail call from field/parameter;
10. indirect/fn-pointer array-return path;
11. array-of-struct and nested-array variants;
12. zero-length array interaction with D28;
13. interaction with D18 lvalues and D29 hidden-result naming.

For each record: Zig expected result, current Z98 emitted C, runtime/compile result, loud-vs-silent classification, and the first wrong pass.

- [ ] **Step 3: Track the upstream root cause and blast radius.**

Do not assume an emitter-only fix. Map which of sema, lowering, LIR array ops, emitter, function signatures/ABI, optional wrappers, async, or exports/externs is first wrong. Identify whether the shapes share one root or several. Map every existing fixture/gate that could move: D17/D25, F2a, D18, D28, I8, H1, `array_value_copy`, `nested_agg_write_ok`, corpus/frozen/pins/goldens.

- [ ] **Step 4: Freeze F9 or STOP.**

Produce GO/NO-GO. F9 may be a single bounded fix, a multi-pass fix, or a sema reject of unsupported shapes. STOP and present if the root requires a public ABI/language change or spans more than the plan can bound.

- [ ] **Step 5: Commit.**

```bash
git add docs/superpowers/specs/2026-12-02-compiler-critical-defect-root-causes.md \
  repro/compiler_defects/I9_array_sources
git commit -m "docs(compiler): investigate array-value sources"
```

Do not implement F9 in this task.

---

### Task 17a: F9a — array copy source forms and dereference transport

**Files:**
- Modify: `sf/src/c89_emit.zig`
- Modify: `scripts/compiler/gate_compiler_defects.sh`
- Modify: `repro/compiler_defects/I9_array_sources/run_matrix.sh`
- Modify: `sf/docs/tech_docs/08_c89_emission.md`

**Interfaces:**
- Consumes: I9 GO and frozen F9 contract items 2, 3 (`load` only), and 4.
- Produces: one shared array-copy helper with stored-array, C-adjusted-parameter, and pointer-dereference source forms; array-result `.load`; source-temp identity for `.assign`, hidden-result `.ret`, and array `.wrap_optional`. Field `.load_field`, array `.store`, and async acceptance remain deferred to 17b/17c.

- [ ] **Step 1: Set the D/P gate expectations and show RED.**

Set the I9 runner and focused gate for the dereference and parameter-source group:
- `deref_return.zig`
- `nested_parameter_return.zig`
- `nested_parameter_local.zig`
- `optional_nested_parameter_return.zig`
- `nested_tail_parameter.zig`

Keep these controls green: `parameter_return.zig`, `mutable_array_parameter_copy.zig`, `zero_length_parameter.zig`, `tail_field_parameter.zig`. Before the fix, record `deref_return` failing the C build and the nested cases emitting 0/build 0/run 133 or the exact equivalent. Do not claim any field-recovery or async result in this task.

- [ ] **Step 2: Implement only the emitter source-form fix.**

Implement I9 contract item 2 (shared copy helper), item 3 for array-result `.load`, and item 4 for existing temp-source sites. Use `src[_i]`, `src[_i]`, and `(*src)[_i]` for scalar/struct/slice elements and `&src`, `src`, `src` for nested bytes according to stored-array, adjusted-parameter, and pointer-dereference forms. Detect adjusted parameters by `current_fn.params` temp identity only when the semantic element is an array. Preserve stored-source output byte-for-byte. Do not edit `semantic_analyzer.zig` or `lower.zig`, do not implement `.load_field` or `.store`, and do not change signatures, hidden-result spelling, or optional ABI.

- [ ] **Step 3: Verify focused and run the Common Battery Gate.**

Run the updated I9 group, D17/D25, F2a, D18, D28, I8, H1, `array_value_copy`, `nested_agg_write_ok`, then the full Common Battery Gate. Expected: only dereference and parameter-source cases move; D17/D25, stored-source C, pins, corpus, frozen, goldens, and Windows gates stay unchanged. Field sources and async probes remain at their I9 baseline, not claimed fixed. Any other movement is STOP.

- [ ] **Step 4: Update docs and commit.**

```bash
git add sf/src/c89_emit.zig scripts/compiler/gate_compiler_defects.sh \
  repro/compiler_defects/I9_array_sources/run_matrix.sh \
  sf/docs/tech_docs/08_c89_emission.md
git commit -m "fix(compiler): copy array dereferences and parameter sources"
```

Do not start 17b in this task.

---

### Task 17b: F9b — array field value recovery and load_field transport

**Files:**
- Modify: `sf/src/semantic_analyzer.zig`
- Modify: `sf/src/c89_emit.zig`
- Modify: `scripts/compiler/gate_compiler_defects.sh`
- Modify: `repro/compiler_defects/I9_array_sources/run_matrix.sh`
- Modify: `sf/docs/tech_docs/05_semantic_analysis.md`, `sf/docs/tech_docs/07_lir_lowering.md`, `sf/docs/tech_docs/08_c89_emission.md`

**Interfaces:**
- Consumes: Task 17a’s shared copy helper and source-temp identity.
- Produces: array-field recovery only for exact array/optional-array value expectations, normal coercion recording, and structural array-result `.load_field` copy. Lvalue/index/address/slice decay remains unchanged; `.store`, async acceptance, and D29 remain deferred/open.

- [ ] **Step 1: Set the S/W gate expectations and show RED.**

Set the I9 runner and focused gate for:
- `field_return.zig`
- `optional_field_deref_return.zig` (field leg; the deref leg is already green from 17a)
- `aggregate_variants.zig`
- `d18_lvalue_return.zig`
- `zero_length.zig`
- `nested_field_local.zig`
- `nested_field_call_argument.zig`

Record the current loud C-build failures and silent panics exactly. Also assert that `field_local.zig` produces no pointer-to-array warning after the fix. Keep `d29_hidden_name_field.zig` as an expected independent failure; do not mark it green.

- [ ] **Step 2: Implement sema recovery plus `.load_field` only.**

Reuse `semanticAnalyzerFieldAccessArrayType` when the known expectation is exactly the declared array or an optional whose payload is exactly that array; make the field expression’s resolved type the declared array and record ordinary coercion. In `c89_emit.zig`, make array-result `.load_field` copy from the actual field as a stored array after resolving the designator once. Do not unwrap error unions, change genuine pointer fields, remove array-field decay generally, or alter lvalue/index/address/slice paths. Do not edit `lower.zig`; do not implement `.store`; do not change D29 hidden naming.

- [ ] **Step 3: Verify focused and run the Common Battery Gate.**

Run the updated I9 group, the 17a group, the optional explicit-local control, `field_local` warning check, D17/D25, F2a, D18/D7.3, D28, I8, H1, `array_value_copy`, `nested_agg_write_ok`, then the full Common Battery Gate. Expected: field and optional-field value cases move; `field_local` warning disappears; D17/D25 stored C, D18 lvalue/address output, D28, pins, corpus, frozen, goldens, and Windows gates stay unchanged. D29 remains the independent failure. Any other movement is STOP.

- [ ] **Step 4: Update docs and commit.**

```bash
git add sf/src/semantic_analyzer.zig sf/src/c89_emit.zig \
  scripts/compiler/gate_compiler_defects.sh \
  repro/compiler_defects/I9_array_sources/run_matrix.sh \
  sf/docs/tech_docs/05_semantic_analysis.md \
  sf/docs/tech_docs/07_lir_lowering.md \
  sf/docs/tech_docs/08_c89_emission.md
git commit -m "fix(compiler): recover array fields in array value contexts"
```

Do not start 17c in this task.

---

### Task 17c: F9c — array store, async closure, and I9 acceptance

**Files:**
- Modify: `sf/src/c89_emit.zig`
- Modify: `scripts/compiler/gate_compiler_defects.sh`
- Modify: `repro/compiler_defects/I9_array_sources/run_matrix.sh`
- Create: `repro/compiler_defects/I9_array_sources/async_nested_parameter.zig`
- Modify: `sf/docs/tech_docs/08_c89_emission.md`, `docs/reference/c89_emission.md`, `docs/reference/function_signatures_c89.md`

**Interfaces:**
- Consumes: Task 17a source forms/`.load` and Task 17b field recovery/`.load_field`.
- Produces: array-result `.store` through a pointer to an array, async local/field/nested acceptance, final I9 runner expectations, and the F9 documentation closeout needed by Task 18. No async pass, frame layout, public ABI, D29, D30, error-union, or export/extern change.

- [ ] **Step 1: Add the async probe and show RED.**

Add `async_nested_parameter.zig` and run the existing scratch async local/field probes plus the new durable nested case. Record the current failing generated-C or runtime result before the fix. The new fixture must assert its returned/copied array values so a silent miscompile traps.

- [ ] **Step 2: Implement array `.store` and finish the acceptance matrix.**

For array-result `.store` through a pointer to an array, copy to the dereferenced destination using the source-temp form established in 17a. Cover terminal async result stores and parent-result loads through the existing shared policy. Do not edit async lowering, frame layout, parameter sets, result pointers, or non-array store paths. Update the I9 runner to its final expectations: 19 of 21 fixtures build/run rc 0 with empty output; `mutable_array_parameter.zig` keeps its official-parity reject; `d29_hidden_name_field.zig` keeps the independent D29 failure. Add the async local/field/nested checks.

- [ ] **Step 3: Run final I9 and Common Battery Gates.**

Run the final I9 matrix, the optional-local control, the strict-C89 source-form harness, D17/D25, F2a, D18, D28, I8, H1, `array_value_copy`, `nested_agg_write_ok`, then the full Common Battery Gate. Expected: every previously silent nested case is proven by assertions; async local/field/nested run rc 0; D17/D25 and stored-source C stay byte-identical; D29 remains open; no corpus/frozen/pin/golden/Windows movement outside the I9 forecast. Any unforecast movement is STOP.

- [ ] **Step 4: Update docs and commit.**

```bash
git add sf/src/c89_emit.zig scripts/compiler/gate_compiler_defects.sh \
  repro/compiler_defects/I9_array_sources/async_nested_parameter.zig \
  repro/compiler_defects/I9_array_sources/run_matrix.sh \
  sf/docs/tech_docs/08_c89_emission.md \
  docs/reference/c89_emission.md docs/reference/function_signatures_c89.md
git commit -m "fix(compiler): complete async array-value transport"
```

Do not start Task 18 in this task.

---

### Task 18: Closeout v155 — array-value extension, final battery, docs, review

**Files:**
- Modify: `release/seed/zig1-seed.tgz`, `release/seed/zig1_seed_w9.zip`, `release/seed/CHANGELOG.md`
- Modify: `README.md`, `docs/sf/QUICK_REF.md`, `examples/torrent_example_defects.md`, `examples/z98/undersanded/NOTES.md`
- Modify: `docs/superpowers/specs/2026-12-02-compiler-critical-defect-root-causes.md`
- No compiler code changes.

**Interfaces:**
- Consumes: Task 17c/F9c green; Task 15 v154 is provisional/superseded by this rotation.
- Produces: v155 final seed, generalized D17/D25 records, updated counts, and a reviewed branch.

- [ ] **Step 1: Run the final Common Battery Gate.** Any unexpected movement is STOP.
- [ ] **Step 2: Rotate the seed to the next unused version after v154 (likely v155).** Verify archive/zip current `std*.zig`, manifest, fixed point, byte identity, and counts.
- [ ] **Step 3: Update records.** Record D17/D25 as extended/generalized, keep D29/D30 open, record hardware evidence as PENDING, and update README/QUICK_REF/CHANGELOG/NOTES.
- [ ] **Step 4: Whole-branch review and stop.** Do not push or merge without explicit instruction.
- [ ] **Step 5: Commit.**

```bash
git add release/seed README.md docs/sf/QUICK_REF.md \
  examples/torrent_example_defects.md examples/z98/undersanded/NOTES.md \
  docs/superpowers/specs/2026-12-02-compiler-critical-defect-root-causes.md
git commit -m "chore(compiler): close array-value extension and rotate seed"
```

---

## Post-v155 follow-up — R10/I10 for the array-copy sink family

Final whole-branch review after v155 found a Critical array-copy sink family: legacy emitter paths still copy whole array values with `&src`, so C-adjusted array parameters assigned into fields or indexed rows can silently read the pointer object. The mechanism is understood, but the family is not bounded. This continuation is **reproduction then root-cause only**. Do not start F10 or any seed rotation without a new operator authorization after I10.

Planned sequence after operator review: **Task 23/I11 → Task 24a/non-code → Task 24b/code + measurements → Task 25/v156 closeout.** Task 22 QA is complete. M4 is deferred and excluded. No later task is authorized until the operator resumes.

### Task 19: R10 — reproduce and inventory the array-copy sink family

**Files:**
- Create: `docs/superpowers/specs/2026-12-02-array-copy-sink-family-repros.md`
- Create: `repro/mi_matrix/` directories for the validated family cases (minimum listed below)
- Modify: `examples/torrent_example_defects.md` (add D31 family entry and durable-repro references)
- Modify: `README.md`, `docs/sf/QUICK_REF.md` only for current corpus count/class truth-up after adding corpus dirs
- Scratch evidence: `/tmp/i10_array_sinks/` only
- No compiler code.

**Interfaces:**
- Consumes: final-review Critical evidence; I9/F9 repros and source-form helper; D17/D25, D18, D24, D28, D29, D30, D7.3 boundaries; current v155 compiler.
- Produces: exact failing figures, a ladder inventory, durable legal-Zig-0.17 corpus/mi_matrix repros, and the measured corpus count/class change.

- [ ] **Step 1: Pin the baseline and inventory existing coverage.**

Use the v155 compiler built from `release/seed/zig1-seed.tgz`. Record its md5, fixed point, pre-add live corpus count/statuses/class md5, and which existing repros cover each array-copy sink. Inventory at least:
- LIR/emitter sites: `.assign`, `.assign_field`, `.assign_index`, `.store`, `.store_field`, `.store_local`, `.store_global`, `.load`, `.load_field`, `.ret`, `.ret_void`, `.wrap_optional`, optional unwrap, async store/load, `emitBaseIdxAccess` decay-3, array field initialization, global initialization.
- Source forms: stored local, stored global, C-adjusted array parameter, pointer-to-array dereference, field load, call result, optional payload, array literal/comptime, nested row.
- Destinations: local, global, struct field, indexed row, pointer-to-struct field, union payload, optional payload, hidden return.
- Existing coverage: I9 21-fixture matrix, D17/D25, F2a, D18/D7.3, D24, D28, I8, H1, `array_value_copy`, `nested_agg_write_ok`.

- [ ] **Step 2: Build the legal-Zig-0.17 ladder and verify each shape.**

For every candidate shape, compile/run it with official Zig 0.17.1 and with the current Z98 compiler. Only legal Zig shapes may enter the durable corpus. Record exact Zig stdout/rc, Z98 dump/build/run, emitted C, loud-vs-silent, and the first wrong pass. Explicitly exclude shapes that are not legal Zig rather than forcing them into the corpus.

- [ ] **Step 3: Add durable corpus/mi_matrix repros for the missing family.**

Create several minimal, self-checking `repro/mi_matrix/<case>_xmod/` cases with `main.zig`, `expected.rc`, `expected.txt`, and `NOTES.md`. The minimum validated set must cover:
- one-dimensional array parameter into a struct field;
- nested array parameter into a struct field;
- one-dimensional array parameter into an indexed row;
- nested array parameter into an indexed row;
- pointer-to-struct field store from an array parameter;
- array parameter into a local variable;
- array parameter into a global variable;
- array parameter in a by-value `for`/row-copy position;
- optional/union/aggregate variant only if legal Zig 0.17;
- one stored-source control for each family shape.

Add more cases if the ladder finds another legal missing sink. Every positive case must assert its values so a silent copy trap is detectable.

- [ ] **Step 4: Record exact figures and corpus movement.**

Run `scripts/corpus/classify` before and after adding the cases. Record the exact new count, OK/GREEN/FAIL split, class md5, and each new fixture's expected failure mode. Do not edit `scripts/corpus/frozen_1124.txt`, `scripts/stdlib/expected_dirs.txt`, pins, goldens, or seed files. Update only current corpus count/class claims in README/QUICK_REF to the measured post-add values, and label the new cases as open D31-family repros. Keep historical counts historical.

- [ ] **Step 5: Write D31 and commit.**

In `examples/torrent_example_defects.md`, add D31 as the open array-copy sink family, with the subcase table and durable repro paths. Do not mark any subcase fixed. Commit:

```bash
git add docs/superpowers/specs/2026-12-02-array-copy-sink-family-repros.md \
  repro/mi_matrix README.md docs/sf/QUICK_REF.md examples/torrent_example_defects.md
git commit -m "test(compiler): reproduce array-copy sink family"
```

Do not fix product code and do not start I10 in this task.

---

### Task 20: I10 — root out the array-copy sink family and freeze F10

**Files:**
- Modify: `docs/superpowers/specs/2026-12-02-compiler-critical-defect-root-causes.md`
- Modify: `docs/superpowers/specs/2026-12-02-array-copy-sink-family-repros.md`
- Scratch evidence: `/tmp/i10_array_sinks/` only
- No product code; no corpus changes.

**Interfaces:**
- Consumes: Task 19/R10 exact figures and durable repros.
- Produces: per-sink first-wrong-pass evidence, one-root-vs-many-root verdict, blast-radius map, and a frozen F10 contract. No implementation.

- [ ] **Step 1: Root every R10 subcase.**

For each D31 subcase, identify the first wrong pass: sema, LIR operation selection, lowering source form, emitter sink, or C representation. Distinguish a single shared source-form root from independent sink defects. Inspect all related sinks, including `.store_local`, `.store_global`, `emitBaseIdxAccess`, struct/union initialization, and async store/load; a sink that uses unconditional `.stored` is part of the audit even if no current corpus case reaches it.

- [ ] **Step 2: Reject symptom patches and map blast radius.**

Record why per-sink string patches, removing array-field decay, changing C parameter ABI, or adding runtime helpers are rejected. Map every existing fixture/gate that could move: I9/F9, D17/D25, F2a, D18/D7.3, D24, D28, I8, H1, `array_value_copy`, `nested_agg_write_ok`, corpus/frozen/pins/goldens/Windows.

- [ ] **Step 3: Freeze F10 or STOP.**

Produce GO/NO-GO. The frozen F10 contract must name:
- every product file and exact sink/call site to change;
- the shared source-form mechanism and fail-closed behavior for unknown forms;
- exact durable repro gates and expected outputs;
- C89/ABI/public-language invariants and excluded boundaries;
- the full battery and the required v156 seed rotation after any product change.

If the root requires a public ABI/language change or cannot be bounded, STOP and present. Do not implement F10.

- [ ] **Step 4: Commit and stop.**

```bash
git add docs/superpowers/specs/2026-12-02-compiler-critical-defect-root-causes.md \
  docs/superpowers/specs/2026-12-02-array-copy-sink-family-repros.md
git commit -m "docs(compiler): root array-copy sink family"
```

**STOP after I10 except Task 20a/R10a under operator ruling A.** Do not start Task 23/I11 or later without operator authorization.

---

### Task 20a: R10a — move legal F10 audit fixtures into the corpus

**Status:** Authorized by operator ruling A. Reproduction/test placement only; not F10.

**Files:**
- Create: `repro/mi_matrix/d31_row_sources_xmod/{main.zig,expected.rc,expected.txt,NOTES.md}`
- Create: `repro/mi_matrix/d31_value_union_stores_xmod/{main.zig,expected.rc,expected.txt,NOTES.md}`
- Modify: `docs/superpowers/specs/2026-12-02-array-copy-sink-family-repros.md`
- Modify: `docs/superpowers/specs/2026-12-02-compiler-critical-defect-root-causes.md`
- Modify: `examples/torrent_example_defects.md`
- Modify: `README.md`, `docs/sf/QUICK_REF.md` only for current corpus count/class truth-up
- Source fixtures: `/tmp/i10_array_sinks/row_sources.zig` and `/tmp/i10_array_sinks/value_union_stores.zig` only
- No product code; no F10; no seed rotation.

**Interfaces:**
- Consumes: I10 frozen contract; operator ruling A; the two legal-Zig scratch audit fixtures.
- Produces: 19 D31 corpus cases total (the prior 17 plus two new), with `async_row_source.zig` still off-corpus.

- [ ] **Step 1: Verify the two source fixtures.**

Compile/run `/tmp/i10_array_sinks/row_sources.zig` and `/tmp/i10_array_sinks/value_union_stores.zig` with official Zig 0.17.1 and current v155 Z98. Record exact results. Both are legal Zig; current Z98 is expected `0/1/NA` for each. If the scratch files are absent or any shape is not legal Zig, STOP; do not reconstruct or guess.

- [ ] **Step 2: Add them as corpus cases.**

Copy each as `repro/mi_matrix/d31_<name>_xmod/main.zig`, with `expected.rc=0`, empty `expected.txt`, and `NOTES.md` recording official/Z98 dump-build-run, emitted C, and known failure mode. Keep `async_row_source.zig` off-corpus because it is Z98-only.

- [ ] **Step 3: Update the frozen records and figures.**

Update the R10 inventory and I10/F10 contract so:
- D31 corpus cases are the prior 17 plus these 2 = **19**;
- `async_row_source.zig` remains the only off-corpus D31 audit fixture;
- F10 still runs **20 runtime gates** (19 corpus + 1 off-corpus async);
- pre-F10 corpus is measured after addition (expected `1305 = 1111 OK / 62 GREEN / 132 FAIL`; class md5 must be measured, not guessed);
- F10 forecast becomes `1117 OK / 62 GREEN / 126 FAIL` after the 6 current corpus FAILs flip.
Update `examples/torrent_example_defects.md` D31 durable paths and current README/QUICK_REF counts/class. Do not edit frozen-1124, pins, goldens, stdlib expected lists, or seed.

- [ ] **Step 4: Commit and stop.**

```bash
git add repro/mi_matrix/d31_row_sources_xmod repro/mi_matrix/d31_value_union_stores_xmod \
  docs/superpowers/specs/2026-12-02-array-copy-sink-family-repros.md \
  docs/superpowers/specs/2026-12-02-compiler-critical-defect-root-causes.md \
  examples/torrent_example_defects.md README.md docs/sf/QUICK_REF.md
git commit -m "test(compiler): add D31 audit fixtures to corpus"
```

**STOP after R10a.** Do not start F10 or v156.

---

### Task 21: F10 — implement the frozen array-copy sink contract

**Status:** COMPLETE — F10 committed and reviewed. v156 remains Task 25.

**Files:** Only the exact product/test/doc files frozen by I10 and updated by R10a. No file list may be guessed here.

**Interfaces:**
- Consumes: I10 GO and frozen F10 contract, including R10a’s 19 corpus D31 cases.
- Produces: generalized array-copy transport for every D31 sink, with durable corpus/gates and no public ABI/language change.

- [ ] **Step 1: Set all 19 D31 corpus cases plus the off-corpus `async_row_source.zig` as runtime gates and show RED.**
- [ ] **Step 2: Implement the I10-selected root fix with no per-fixture special cases.**
- [ ] **Step 3: Run the full Common Battery Gate; any unforecast movement is STOP.**
- [ ] **Step 4: Update required records and commit as `fix(compiler): generalize array-copy sink transport`.**

No seed rotation in this task. v156 remains Task 25 and is not authorized here.

---

### Task 22: QA — whole-plan architecture, maintainability, and DRY audit

**Status:** COMPLETE — QA committed; stop for operator review.

**Files:**
- Create: `docs/superpowers/specs/2026-12-02-compiler-quality-audit.md`
- Scratch/evidence: `/tmp/qa_audit/` only
- No product code, test edits, seed changes, or fixes.

**Interfaces:**
- Consumes: all plan commits `20311802..af2b5460`; task reports; I10 F10 contract; R10/R10a corpus; current v155 compiler.
- Produces: an evidence-backed quality verdict and a severity-ranked findings list for operator review. No fix implementation.

- [ ] **Step 1: Inventory the added code and tests.**

Review the whole branch, not only F10: compiler changes in `sf/src/lower.zig`, `c89_emit.zig`, `semantic_analyzer.zig`, `const_init_eval.zig`, `type_registry.zig`, support files, gates, repros, and docs. Measure what was added/removed per area and identify the architectural boundaries the plan claimed.

- [ ] **Step 2: Audit architecture and maintainability.**

Check whether the result follows the intended layers (sema/lower/LIR/emitter/ABI/tests) or leaks responsibilities. Assess central source-form authority, legacy sink routing, fail-closed ICE policy, designator resolution, loop/index spelling, magic sentinels, scratch writers, function size, file growth, naming, comments, error handling, and public-ABI containment. Include concrete file:line evidence.

- [ ] **Step 3: Audit DRY and test quality.**

Look for duplicated copy logic, duplicate shape detection, repeated designator construction, per-fixture branches, gate/test duplication, and stale or overbroad docs. Assess whether the 19 D31 corpus cases, off-corpus async case, I9 matrix, and full battery genuinely protect the family. Identify missing regression shapes, especially valid decayed array-field/row and array-of-slices forms exposed during F10.

- [ ] **Step 4: Rank findings and stop for operator review.**

Write `docs/superpowers/specs/2026-12-02-compiler-quality-audit.md` with:
- quality/architecture verdict;
- findings by Critical / Important / Minor;
- file:line, impact, and the smallest recommended fix for each;
- a “no change required” list and residual risks;
- explicit statement that no product code was changed.

Commit only the audit doc:

```bash
git add docs/superpowers/specs/2026-12-02-compiler-quality-audit.md
git commit -m "docs(compiler): audit compiler plan quality"
```

**STOP after QA.** Present the findings to the operator for review. Do not start Task 23/I11 or later without operator authorization.

---

### Task 23: I11 — investigate M6/M7 consolidation

**Status:** PLACEHOLDER — operator-requested; do not start until the operator resumes.

**Files:**
- Create: `docs/superpowers/specs/2026-12-02-compiler-quality-refactor-investigation.md`
- Scratch evidence: `/tmp/qa_audit/` only
- No product code, test edits, seed changes, or fixes.

**Interfaces:**
- Consumes: QA audit M6/M7 findings; all current helper and AST-walk call sites.
- Produces: a behavior map, exact merge boundaries, line-count/failure-path reduction estimate, and a frozen F11b refactor contract, or STOP.

- [ ] **Step 1: Inventory the array helpers and AST walks.**
Map definitions and every call site for `typeIsPlainArray`, `arrayValueShapeOfType`, `isBasePtrToArray`, `tempTypeIsArray`, `optionalPayloadIsArray`, and the two `d5BaseChain*` walks. Record semantic differences, ordering requirements, and all affected compiler paths.

- [ ] **Step 2: Prove merge safety.**
Determine which helpers can share one representation without changing behavior, and which must remain separate. Build scratch probes where needed under `/tmp/qa_audit/`. Quantify expected line-count reduction and reduction in independent failure paths.

- [ ] **Step 3: Freeze the refactor contract or STOP.**
Write the investigation doc with exact files/sites, proposed helper/walk shape, invariants, tests, and GO/NO-GO. If any merge is not behavior-preserving, STOP and present. Do not implement M6/M7.

- [ ] **Step 4: Commit and proceed to non-code remediation.**

```bash
git add docs/superpowers/specs/2026-12-02-compiler-quality-refactor-investigation.md
git commit -m "docs(compiler): investigate quality refactors"
```

No full battery in this task. Do not start Task 24a in this task.

---

### Task 24a: non-code quality remediation

**Status:** PLACEHOLDER — after I11; docs/gate-only, no product compiler changes.

**Files:**
- Modify: `repro/compiler_defects/README.md`, `examples/torrent_example_defects.md`
- Modify: D31 `NOTES.md` under `repro/mi_matrix/d31_*_xmod/` and `repro/compiler_defects/D31_array_copy_sinks/`
- Modify: `sf/docs/tech_docs/08_c89_emission.md`
- Modify: `scripts/compiler/gate_compiler_defects.sh`
- No product source, seed, pins, goldens, or frozen anchors.

**Interfaces:**
- Consumes: QA findings I-1, M5, M9; M4 deferral ruling.
- Produces: accurate durable records, F10 tech-doc coverage, and structural gate assertions without brittle temp/type pins.

- [ ] **Step 1: Reconcile records and docs.**
Update the defect index/ledger and D31 NOTES to the committed F10 behavior; add D31; update `08_c89_emission.md` `.assign_index` and `.store_field` rows for forced-byte array copies.

- [ ] **Step 2: Harden gate pins.**
Replace brittle `zT_DDF5E411…`/`zT_23` assertions with structural checks that still prove D22/D23 behavior.

- [ ] **Step 3: Verify focused only.**
Run the focused defect gate against the current F10 compiler, `git diff --check`, and documentation consistency checks. No full Common Battery is required because no product code changes.

- [ ] **Step 4: Commit and proceed.**

```bash
git add repro/compiler_defects/README.md examples/torrent_example_defects.md \
  repro/mi_matrix/d31_*_xmod/NOTES.md repro/compiler_defects/D31_array_copy_sinks \
  sf/docs/tech_docs/08_c89_emission.md scripts/compiler/gate_compiler_defects.sh
git commit -m "docs(compiler): reconcile quality audit records"
```

M4 is explicitly deferred: no oracle gate is added; the I9 oracle matrix remains manual-only.

---

### Task 24b: code quality remediation, refactors, and measurements

**Status:** PLACEHOLDER — requires I11 GO and operator-approved finding list.

**Files:**
- Modify: `sf/src/c89_emit.zig`
- Modify: `sf/src/lower.zig` only for I11-approved M7 walk consolidation
- Modify: `scripts/compiler/gate_compiler_defects.sh`
- Create: `repro/mi_matrix/d31_ptr_array_destinations_xmod/`
- No seed rotation.

**Interfaces:**
- Consumes: QA findings I-2, I-3, I-4, M1, M2, M3; I11 frozen M6/M7 contract.
- Produces: shared copy preflight/designator paths, narrowed fail-closed zero-fill, pointer-to-array regression coverage, consolidated helpers/walks, full-battery evidence, and BSS/peak/arena measurements for closeout.

- [ ] **Step 1: Record approved findings and RED/regression evidence.**
- [ ] **Step 2: Implement only the approved non-M4 findings and I11-approved M6/M7 refactors.**
- [ ] **Step 3: Add `d31_ptr_array_destinations_xmod` covering `p[i] = arr` and `p.* = arr`; wire it into the runtime gate.**
- [ ] **Step 4: Run the full Common Battery Gate; any unforecast movement is STOP.**
- [ ] **Step 5: Measure compiler BSS/static, `-s0` peak RSS median-of-3, and arena pool with `--markers --track-memory`. Record exact values for Task 25. Do not update current README counts/memory here.**
- [ ] **Step 6: Commit and stop before closeout.**

```bash
git add sf/src/c89_emit.zig sf/src/lower.zig scripts/compiler/gate_compiler_defects.sh \
  repro/mi_matrix/d31_ptr_array_destinations_xmod
git commit -m "fix(compiler): address array-copy quality findings"
```

No seed rotation in this task. M4 is outside this task by operator ruling.

---

### Task 25: v156 closeout only — placeholder, not authorized

**Status:** PLACEHOLDER — depends on Task 24b and a new operator authorization.

**Files:** `release/seed/*`, current-count docs, defect ledger, NOTES, and root-cause/ledger records as updated by I10/F10/F11.

**Interfaces:**
- Consumes: Task 24b full-battery result and measured memory/BSS values.
- Produces: v156 seed, final records, and a reviewed branch.

- [ ] **Step 1: Use the Task 24b full Common Battery as the final product battery; rerun only seed/archive/fixed-point/doc integrity checks unless code changed after T24b.**
- [ ] **Step 2: Rotate to v156; verify archive/zip current `std*.zig`, manifest, fixed point, byte identity, and counts.**
- [ ] **Step 3: Update README/QUICK_REF current seed, corpus counts/class, and memory tables from T24b measurements; preserve historical labels.**
- [ ] **Step 4: Update D31/D17/D25/D29/D30 records; hardware remains PENDING.**
- [ ] **Step 5: Whole-branch review and stop; do not push or merge without explicit instruction.**
- [ ] **Step 6: Commit the closeout file list after T24b.**

This task is a placeholder. No seed rotation, record change, or commit is authorized now.
