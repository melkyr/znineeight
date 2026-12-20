# Z98 Open Compiler Defects — R/I/F Plan

**Status:** CLOSED — operator ruling 2026-12-20

Operator ruled this plan finished and closed. Completed work and noted residuals/operator-pending items are accepted; unchecked boxes are SDD bookkeeping, not authorized pending work. Future work requires a new plan. Accepted completion: R phase and STOP-R landed; follow-up root-cause/F work completed through `2026-12-16-compiler-defects-f-plan.md`; remaining R/I placeholder bookkeeping is closed under this ruling.

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Put durable `repro/mi_matrix` repros for every open compiler defect into the repository first, then establish each upstream root cause sequentially, review shared causes and cross-defect effects, and leave ordered F fix tasks as placeholders awaiting descriptions and operator approval.

**Architecture:** Three phases and two gates. R tasks write only repro fixtures/docs; each R task first tries the canonical defect shape and, if it does not reproduce, walks a documented ladder of adjacent constructs/error shapes and records every attempt. A mandatory STOP-R presents all repros before any investigation begins. I tasks are read-only root-cause investigations. G1 aggregates root causes and cross-defect effects, determines F ordering/grouping, and decides whether the small D34/D35 candidates are low-blast-radius enough for F tasks. No `sf/src/**` compiler change is made in this plan; F tasks remain placeholders.

**Tech Stack:** Zig 1 (`sf/src`), C89 emission, `repro/mi_matrix` corpus fixtures, seed v179 compiler `/tmp/p5post_v179/zig1_5_clean`, `scripts/stdlib/run_fixtures.sh`, `scripts/corpus/classify`, `scripts/compiler/gate_compiler_defects.sh`, host gcc `-m32 -std=c89`.

**Spec:** `examples/compiler_defects.md` is the open-defect ledger and source of each defect's canonical shape/contract; root-cause investigation conventions follow `docs/superpowers/specs/2026-12-02-compiler-critical-defect-fixes-design.md`.

## Global Constraints

- Scope: all open compiler-defect entries `D16, D19, D20, D21, D29, D30, D32, D33, D34, D35, D36, D37, D38`. D38 is already present and OPEN despite the stale header; R0 fixes the ledger metadata. Closed IDs remain untouched.
- Baseline compiler is seed v179 at `/tmp/p5post_v179/zig1_5_clean`; record its md5. Do not rebuild, rotate, or edit the seed in R/I/G phases.
- R phase changes only `repro/mi_matrix/**`, `repro/compiler_defects/**` (D21 check only as specified), `examples/compiler_defects.md`, `repro/compiler_defects/README.md`, and `repro/mi_matrix/EXPECTED_FAIL.md`. No `sf/**`, compiler, emitter, app, or seed changes.
- R fixtures use non-`stdlib_*` names under `repro/mi_matrix/<defect-id>_<slug>_xmod/`; keep `scripts/stdlib/expected_dirs.txt` pin at 478. New dirs are corpus fixtures, not new `stdlib` pin entries.
- Every R fixture has a `NOTES.md` recording: defect ID, exact fixture shape, exact commands, observed current RED behavior (rc/stdout/stderr/GCC error as applicable), byte-exact GREEN contract, and ladder attempts/outcomes if the canonical shape did not fire.
- **Reproduction ladder:** each R task first runs the canonical shape from `examples/compiler_defects.md`. If it does not reproduce the defect on v179, attempt and record the following in order until a valid reproduction appears: (1) invocation/mode variants (`-fsafe` vs `-ffast`, `--check`, `--dump-c89`, build/run); (2) direct vs indirect destination/aggregate-type variants; (3) local vs parameter vs module binding/import-order variants; (4) workaround spelling removed or restored; (5) family-adjacent constructs/error shapes (same name-resolution class, same lowering class, same diagnostic class) with a control case. A replacement fixture is allowed only if it demonstrates the same defect; never substitute an unrelated compile/runtime failure. If no valid shape reproduces, record the complete ladder table and STOP-present before proceeding; operator decides whether to keep searching, reclassify, or mark already fixed/worked around.
- **Mandatory STOP-R:** after all R tasks complete, present the full repro matrix and ladder outcomes to the operator and STOP. No I task may start until the operator explicitly approves STOP-R. If an individual R task cannot produce a valid repro after its ladder, STOP-present that defect immediately as well.
- I tasks are read-only investigations: no repo/source edits except their gitignored report files under `.superpowers/sdd/2026-12-15-compiler-defects-ri/`; scratch probes/dumps stay under `/tmp`.
- G1 is a review/decision task: it produces a shared-cause/F-order report and STOP-presents; it does not implement fixes.
- F tasks in this plan are placeholders only. No F description, implementation, or commit is authorized here; G1 recommends order and operator approves descriptions in a follow-up plan.
- D21/oracle references use **Zig 0.17** where possible; the recorded parity binary is Zig 0.17.1 with the hashes in D21/`repro/mi_matrix/known_excluded/**/results/compilers.txt`. Never treat 0.15.2 as the authoritative oracle. Do not bulk-rewrite historical docs/corpus history.
- Preserve existing `stdlib` goldens, closed-defect fixtures, workarounds, and historical plans/specs. Do not move or rename them except D30's existing fixture is formalized in place.
- Manual edits use `edit`/`fastedit`; new fixtures/notes use write; sequential commands; no compression during build sessions. Commit only files in the named R task; never push or reset.

## Review Focus

- **Repro fidelity:** every fixture must fail or print the wrong result for the documented defect reason, not due to syntax or an unrelated missing feature. Header/NOTES GREEN contracts must be checked against current v179 output; mismatch triggers the ladder and STOP-present if unresolved.
- **Name-resolution family sharing:** D32/D33/D37/D38 look like one lexical/module resolution class; I1 must prove whether one root cause/fix covers them or whether module-scope emission and local/parameter lookup remain distinct. Do not duplicate F tasks or broaden resolution semantics without evidence.
- **D34/D35 eligibility:** G1 must explicitly judge whether each is a low-blast-radius, simple lowering/emission fix worth an F task. If a change would touch broad type/sema/lowering/ABI behavior or move unrelated corpus behavior, mark it deferred with the existing workaround rather than forcing F.
- **D16/D19 parity decisions:** these are parity/decision gaps, not automatically broken-code fixes; G1 must classify them as F, defer, or separate operator decision. Probe directories must preserve current accept/reject behavior and Zig 0.17 oracle evidence.
- **D21 exception:** D21 is documentation-only and cannot be a runtime `mi_matrix` fixture. R9 uses the existing check script plus a mi_matrix NOTES record; the fix contract is stale-reference cleanup, not compiler behavior.
- **Fixture gating:** new non-`stdlib_*` fixtures change corpus counts but must not alter `expected_dirs.txt` pin 478 or `run_fixtures` discovery. Runtime-contract fixtures get expected goldens for future F verification; parity/cascade probes use `NOTES.md` and explicit probe commands.

## File Structure

Create:

- `repro/mi_matrix/d32_module_const_shadow_xmod/` (`main.zig`, `lib.zig`, `control.zig`, `NOTES.md`, `expected.txt`, `expected.rc`)
- `repro/mi_matrix/d33_intcast_param_shadow_xmod/` (`main.zig`, `scope_other.zig`, `scope_mid.zig`, `NOTES.md`, `expected.txt`, `expected.rc`)
- `repro/mi_matrix/d37_local_module_const_index_xmod/` (`main.zig`, `helper.zig`, `NOTES.md`, `expected.txt`, `expected.rc`)
- `repro/mi_matrix/d38_cross_module_const_order_xmod/` (`main.zig`, `mod_a.zig`, `mod_b.zig`, `NOTES.md`, `expected.txt`, `expected.rc`)
- `repro/mi_matrix/d34_catch_noreturn_indirect_xmod/` (`main.zig`, `NOTES.md`, `expected.txt`, `expected.rc`)
- `repro/mi_matrix/d35_undefined_struct_field_xmod/` (`main.zig`, `NOTES.md`, `expected.txt`, `expected.rc`)
- `repro/mi_matrix/d36_fast_return_undefined_xmod/` (`main.zig`, `NOTES.md`, `expected.txt`, `expected.rc`)
- `repro/mi_matrix/d29_hidden_name_exported_xmod/` (`main.zig`, `NOTES.md`, `expected.txt`, `expected.rc`)
- `repro/mi_matrix/d16_assignment_switch_parity_xmod/` (`main.zig`, probe files copied/adapted from `repro/compiler_defects/D16_assignment_switch_parity/`, `NOTES.md`)
- `repro/mi_matrix/d19_module_type_values_xmod/` (`main.zig`, probe files from `repro/compiler_defects/D19_module_type_values/`, `NOTES.md`)
- `repro/mi_matrix/d20_void_cascade_xmod/` (`main.zig`, `helper.zig`, `simple.zig`, `genuine_void.zig`, `NOTES.md`)
- `repro/mi_matrix/d21_oracle_ref_xmod/NOTES.md` (doc-only repro note; no runtime entry)
- `.superpowers/sdd/2026-12-15-compiler-defects-ri/` (gitignored reports for R/I/G)

Modify:

- `repro/mi_matrix/array_of_slices_literal_xmod/main.zig` and add `NOTES.md` — formalize existing D30 repro in place.
- `repro/compiler_defects/D21_oracle_ref_staleness/check.sh` — D21 oracle wording/check contract (Zig 0.17; recorded 0.17.1 hashes).
- `examples/compiler_defects.md` — normalize header/open list and durable-repro pointers.
- `repro/compiler_defects/README.md` — open-ID list and new mi_matrix repro references.
- `repro/mi_matrix/EXPECTED_FAIL.md` — append a compiler-defect R/I repro section.

## Phase R — Repro Creation (all R tasks before any I task)

Each R task commits fixtures/docs only. Record current RED behavior, then commit with the stated message. If canonical reproduction fails, record ladder attempts in `NOTES.md`/report; only STOP-R approval allows I phase.

### Task R0: Preflight and defect ledger normalization

**Files:**
- Modify: `examples/compiler_defects.md` (header next-free slot `D39`; Open list includes `D38`; add R/I repro-plan reference)
- Modify: `repro/compiler_defects/README.md` (current open list/table includes D16,D19,D20,D21,D29,D30,D32,D33,D34,D35,D36,D37,D38)
- Modify: `repro/mi_matrix/EXPECTED_FAIL.md` (append `## Compiler defect R/I repros (2026-12-15)` heading)

**Interfaces:** Produces the normalized defect inventory and report baseline; no fixture code yet.

- [ ] **Step 1:** Record `ZIG=/tmp/p5post_v179/zig1_5_clean`, its md5, current HEAD, `scripts/stdlib/expected_dirs.txt` pin (478), and baseline corpus count using `bash scripts/corpus/classify "$ZIG" /tmp/rif_corpus_before.tsv` into the report.
- [ ] **Step 2:** Update the three docs above; do not alter historical sections or mark defects fixed.
- [ ] **Step 3:** Verify `git diff --check`; commit `docs(compiler): normalize defect ledger for R/I plan`.

### Task R1: Name-resolution family repros — D32, D33, D37, D38

**Files:**
- Create the four directories listed in File Structure; add `NOTES.md`, expected goldens (`expected.txt`, `expected.rc`) for runtime-contract fixtures.
- Modify: `examples/compiler_defects.md` durable-repro pointers for D32/D33/D37/D38; `repro/mi_matrix/EXPECTED_FAIL.md` section.

**Interfaces:** Produces reproducible name-resolution variants; expected GREEN contracts are `D32 main=5\n` (control `5\n`), `D33=1\n`, `D37` fixture-defined correct index/output, `D38=4 8 3329 8380417\n` (distinct module constants/sizes).

- [ ] **Step 1:** Author D32 (`lib.zig` `MAX_CELLS=4`; `main.zig` local `MAX_CELLS=1`; main prints `@sizeOf(lib.S)` expected `5`) and D33 two-module parameter/imported-`max_pixels` shape expected return `1`.
- [ ] **Step 2:** Author D37 imported-constant/local-index shape and D38 hostile import-order local modules with same-named top-level constants (`K`, `Q`) and distinct arrays; expected values must stay independent of import order.
- [ ] **Step 3:** Run canonical shapes with `run_fixtures.sh "$ZIG" <dir>` / direct dump/build commands; record observed RED (`D32 main 2`, `D33 0`, D37 current `error[3062]`/wrong index, D38 first-module value/size leak). If a canonical shape does not fire, run and record the ladder (module order, local/param/top-level variants, aggregate/index expressions) before accepting a replacement.
- [ ] **Step 4:** Update NOTES/ledger pointers/EXPECTED_FAIL; commit `test(repro): add D32/D33/D37/D38 mi_matrix repros`.

### Task R2: D34 repro — indirect catch/noreturn aggregate assignment

**Files:** Create `repro/mi_matrix/d34_catch_noreturn_indirect_xmod/{main.zig,NOTES.md,expected.txt,expected.rc}`; modify D34 durable-repro pointer and EXPECTED_FAIL section.

- [ ] **Step 1:** Author `out.* = f() catch { die(); };` with `f() error{Bad}!S`, `S` one-field aggregate, `die() noreturn`; GREEN contract dump/gcc/build/run rc 0 (expected stdout per fixture).
- [ ] **Step 2:** Run canonical dump (`-ffast`/`--dump-c89`) and gcc compile; record current dump rc 0 + gcc aggregate=pointer error. If not reproduced, ladder: vary indirect/direct destination, struct/slice/array, `-fsafe`/`-ffast`, catch block forms, control without indirect destination; record all.
- [ ] **Step 3:** Write NOTES with commands/observed/GREEN/ladder; commit `test(repro): add D34 mi_matrix repro`.

### Task R3: D35 repro — undefined non-int struct-literal field

**Files:** Create `repro/mi_matrix/d35_undefined_struct_field_xmod/{main.zig,NOTES.md,expected.txt,expected.rc}`; update D35 pointer/EXPECTED_FAIL.

- [ ] **Step 1:** Author `S{ .a = 1, .b = undefined }` with `b: []const u8`; GREEN expects compile/run rc 0 and printed `1`.
- [ ] **Step 2:** Run canonical dump/gcc; record current dump rc 0 + gcc `slice = int` error. If not reproduced, ladder: field types slice/struct/array/optional, nested/whole-value `undefined`, struct local/global/return, safe/fast modes; record all.
- [ ] **Step 3:** NOTES + commit `test(repro): add D35 mi_matrix repro`.

### Task R4: D36 repro — `-ffast` aggregate `return undefined`

**Files:** Create `repro/mi_matrix/d36_fast_return_undefined_xmod/{main.zig,NOTES.md,expected.txt,expected.rc}`; update D36 pointer/EXPECTED_FAIL.

- [ ] **Step 1:** Author aggregate `return undefined` (struct; add array/slice sibling probe files if needed) and expected compile/run contract.
- [ ] **Step 2:** Run `-ffast` dump/gcc and `-fsafe` dump/gcc; record current fast-mode scalar-zero GCC failure vs safe pass. If fast mode unexpectedly passes, ladder aggregate kinds, direct/indirect returns, invocation modes and record; STOP-present if no reproduction.
- [ ] **Step 3:** NOTES + commit `test(repro): add D36 mi_matrix repro`.

### Task R5: D29 repro — hidden array-result name collision

**Files:** Create `repro/mi_matrix/d29_hidden_name_exported_xmod/{main.zig,NOTES.md,expected.txt,expected.rc}`; update D29 pointer/EXPECTED_FAIL.

- [ ] **Step 1:** Author `export var zT_array_result: i32 = 7;` plus internal fixed-array-return function reading it; GREEN stdout `7 2 8\n`, rc 0.
- [ ] **Step 2:** Run canonical; record current silent wrong output/panic; if not reproduced, ladder exported var/global/param/local/array-export variants and array-return lengths; record.
- [ ] **Step 3:** NOTES + commit `test(repro): add D29 mi_matrix repro`.

### Task R6: D30 formalize existing slice-literal-array repro

**Files:** Modify `repro/mi_matrix/array_of_slices_literal_xmod/main.zig` header; create `repro/mi_matrix/array_of_slices_literal_xmod/NOTES.md`; update D30 pointer/EXPECTED_FAIL section.

- [ ] **Step 1:** Update header/NOTES to identify D30, exact commands, current `GCCFAIL` bare-array-assignment symptom, and GREEN stdout `alpha\r\n|beta\r\n`.
- [ ] **Step 2:** Verify current failure; if it does not fail for the documented reason, ladder expected/untyped `.{}`, global/local/param slice arrays, explicit element types, string variants; record.
- [ ] **Step 3:** Commit `test(repro): formalize D30 mi_matrix repro`.

### Task R7: D16/D19 parity probe repros

**Files:** Create `repro/mi_matrix/d16_assignment_switch_parity_xmod/` with `main.zig` + probe files copied/adapted from `repro/compiler_defects/D16_assignment_switch_parity/` and `NOTES.md`; create `repro/mi_matrix/d19_module_type_values_xmod/` with `main.zig` + probe files from `repro/compiler_defects/D19_module_type_values/` and `NOTES.md`; update pointers/EXPECTED_FAIL.

- [ ] **Step 1:** Record current Z98 `--check`/`--dump-c89` behavior and Zig 0.17 oracle expectations for all D16 probes (assignment-ending block, mixed statement switch, comptime selector, anyerror, typed assignment blocks) and all D19 probes (legal module binding, value positions, type value, address-of module/error[3043]).
- [ ] **Step 2:** If canonical probes do not show divergence, ladder adjacent assignment/switch/module/type shapes and record; do not create a runtime `expected.txt` until G1 decides parity/fix contract.
- [ ] **Step 3:** NOTES + commit `test(repro): add D16/D19 parity probes`.

### Task R8: D20 void-cascade repro

**Files:** Create `repro/mi_matrix/d20_void_cascade_xmod/{main.zig,helper.zig,simple.zig,genuine_void.zig,NOTES.md}`; update D20 pointer/EXPECTED_FAIL.

- [ ] **Step 1:** Author deep9 nesting (`error[3000]`+`error[3060]`), simple control (single `error[3060]`), genuine void control (both diagnostics); record exact `--check`/`--dump-c89` outputs.
- [ ] **Step 2:** If depth-9 does not cascade on v179, ladder depths 8..12, extra parentheses/field-access/initializer wrappers, local/module scopes, and record; no runtime golden.
- [ ] **Step 3:** NOTES + commit `test(repro): add D20 cascade repro`.

### Task R9: D21 doc-only oracle repro

**Files:** Modify `repro/compiler_defects/D21_oracle_ref_staleness/check.sh`; create `repro/mi_matrix/d21_oracle_ref_xmod/NOTES.md`; update D21 pointer/EXPECTED_FAIL.

- [ ] **Step 1:** Set check wording/contract to authoritative **Zig 0.17** (preserve exact recorded Zig 0.17.1 hashes in NOTES), count stale `0.15.2` references in `sf/src`, `sf/docs/tech_docs`, `docs/reference`, `docs/sf`; record current count/nonzero FAIL.
- [ ] **Step 2:** Record doc-only exception (no runtime mi_matrix entry), exact command, GREEN contract (`stale 0.15.2 references: 0`; no bulk historical rewrite); NOTES + commit `test(repro): document D21 Zig 0.17 oracle probe`.

## STOP-R — Mandatory Operator Presentation Gate

Run only after R0–R9. Produce `.superpowers/sdd/2026-12-15-compiler-defects-ri/STOP-R-report.md` and present to the operator:

- Matrix: defect ID, fixture path(s), canonical/ladder construct, exact command, current observed result/class, expected GREEN contract, `reproduced / alternate-reproduced / not-reproduced / doc-only` status.
- All ladder attempts and outcomes for any non-canonical or unresolved defect.
- Corpus count delta (new mi_matrix dirs; pin stays 478), files changed, and any defect where the original shape no longer fires.
- **STOP:** no I task starts until operator explicitly approves STOP-R. If an R task had no valid reproduction, present it for ruling (keep searching / reclassify / already fixed / defer) and do not substitute another failure.

## Phase I — Sequential Root-Cause Investigation (read-only)

Each I task reads only; writes `.superpowers/sdd/2026-12-15-compiler-defects-ri/I<n>-report.md`; scratch probes under `/tmp/rif_i<n>/`. Each report must state: defect(s), first wrong pass file:line/function, exact root cause, rejected symptom patches, edit points/blast radius, shared-cause/cross-defect notes, fixture mapping, and recommendation. No `sf/**` edits.

### Task I1: Name-resolution family — D32, D33, D37, D38
Trace `type_resolver` const folding (`evalConstIntFull`/all-module lookup), sema/lower expression identifier resolution for locals/params/indices/`@intCast`, and emitter top-level/module constant naming/mangling. Determine whether D32/D33/D37/D38 share one lexical-resolution root or require separate F items; list all affected call sites and regression fixtures.

### Task I2: D34 catch/noreturn indirect aggregate lowering
Trace lowering/type/emission of `out.* = fallible() catch { noreturn(); }` with aggregate `T`; explain pointer-to-aggregate temp assignment, identify exact fix site, and assess low-blast-radius/simple eligibility for F.

### Task I3: D35 undefined struct-literal field
Trace struct-literal lowering/initializer temp typing/emission for `undefined` in a non-int field; identify exact fix site and assess simple/low-blast-radius eligibility for F.

### Task I4: D36 fast-mode aggregate undefined return
Trace `return undefined` lowering/emission under `-ffast` vs `-fsafe`; identify scalar-zero root and valid fill contract; assess release impact (`-ffast` shipping/timing).

### Task I5: D29 hidden array-result name/reservation
Trace all `zT_array_result` emission sites (definition/forward/typedef/call/return/tail/DCE), exported C name visibility, and `__` reservation policy; list options and ABI implications.

### Task I6: D30 string-literal→slice array coercion
Trace expected-element-type coercion in typed/untyped array literals (`sema`/`lower`/`parser`); define gated fix without broadening unrelated implicit conversions.

### Task I7: D16/D19 parity decisions
Trace assignment-expression/assignment-ended block/switch type resolution and module/type value-position handling including `error[3043]`; compare to Zig 0.17 oracle; classify F candidate vs defer/decision.

### Task I8: D20 diagnostic cascade depth
Trace `semaInitializerReportedError` mark walk/depth-8 fence and `TYPE_VOID` declaration handling; identify exact root fix and ensure genuine void still reports.

### Task I9: D21 oracle documentation debt
Inventory stale `0.15.2` references in current-source docs; define doc-only cleanup rules using Zig 0.17 reference (recorded 0.17.1 hashes), excluding historical plans/specs/corpus history.

## Task G1: Shared-Cause Review, F-Order Decision, STOP-Present

**Files:** write `.superpowers/sdd/2026-12-15-compiler-defects-ri/G1-report.md`; no source/fixture changes.

- [ ] Aggregate R/I findings into a matrix: defect, root cause, shared-cause cluster, cross-defect effects, blast radius, F candidate/defer/operator-decision, recommended order.
- [ ] Explicitly decide whether D34 and D35 meet low-blast-radius/simple criteria for F; if not, document deferral/workaround.
- [ ] Decide D36 priority; decide whether D32/D33/D37/D38 are one F or split; decide D29/D30/D16/D19/D20/D21 as F/defer/decision.
- [ ] Present proposed F task order and grouping to operator and STOP. No F code begins until descriptions are written and operator approves a follow-up plan.

## Phase DR — De-risk / Fix-Contract Design (mandatory before any F)

**Rules:**
- DR1–DR7 run sequentially after G1 and **before any F task**; no DR/F parallel work and no F task starts until all DR reports are reviewed and the DR gate is ruled by the operator.
- DR tasks are read-only for source/fixtures; each writes only `.superpowers/sdd/2026-12-15-compiler-defects-ri/DR<n>-report.md`; scratch probes/dumps stay under `/tmp/rif_dr<n>/`. No `sf/**` edits, commits, seed rebuild/rotation, or F implementation.
- If a contract is unclear, the DR task must derive it: concrete recommended contract, rejected alternatives, exact operator options/consequences, and acceptance criteria. Do not leave an unresolved contract or treat a workaround as closure.
- Each report must cover: exact semantics/contract, edit points, rejected alternatives, test/regression matrix, fixture/corpus/frozen-1124/self-host/ABI/documentation impact, and operator-ruling questions. Each DR report gets an independent review before the DR gate.
- D36, D20, and D30 need no new DR because their contracts are established by I4, I8, and I6; their contracts are carried into the DR gate for confirmation, with D30's frozen-1124 mover authorization listed below.

### Task DR1: D34 catch/noreturn aggregate contract
Produce the exact value-use/discard/nested-tail rule; bounded divergence-proof design for exiting `noreturn` wrappers; whether R2 must stay GREEN or rejection-only is the contract; diagnostics, sema/lowering edit points, rejected alternatives, and regression matrix.

### Task DR2: D35 undefined struct-literal field contract
Produce the full non-int field contract (slice/pointer/struct/optional/error-union/void/packed/tuple/duplicate-tagged/wide cases); shared-helper boundary with D36; array-field `-fsafe` poison handling; complete source/corpus/frozen-1124/self-host mover and rebaseline plan; fast-zero vs poison documentation resolution; acceptance criteria.

### Task DR3: D29 hidden array-result namespace/ABI contract
Produce the C namespace contract: fixed hidden reserved spelling, scope of `__` enforcement, export/raw-extern naming rules, ABI preservation, all four literal sites plus unnamed ABI sites, rejected alternatives, and C89/MSVC/OWC/mingw validation plan.

### Task DR4: D16 parity contract
For each of the five items (assignment/block void, mixed statement switches, comptime selector, `anyerror`, typed-block diagnostics), produce a contract recommending either adopt Zig 0.17 behavior or retain an explicitly documented Z98 divergence, with impact/fixture analysis and proposed F split for adopted changes.

### Task DR5: D19 split contracts
Produce exact accept/reject/diagnostic contracts for legal module binding, type-value discard, address-of-module diagnostic, missing-member diagnostic, D20 coordination, and a concrete ruling proposal for direct module-discard `_ = h.sub` (including existing fixture impact).

### Task DR6: D21 documentation cleanup contract
Produce the final doc-only contract: naming rule, dated-provenance handling, `std_fmt.zig` seed-divergence/rotation proposal, generated `dist/` rebuild rule, historical exclusions, exact cleanup acceptance, and rejected alternatives.

### Task DR7: D32/D33/D37/D38 lexical-binding contract
Produce one coordinated lexical-resolution contract across the type evaluator, expression/fold evaluator, and pre-sema fold publication; context-free/qualified/local caller rules; explicit out-of-scope type-name/module-alias scans; edit boundaries, regression/corpus plan, rejected alternatives, and acceptance checks. **Last DR because it is the shared/cross-defect family.**

## DR Gate — Operator Contract Rulings and STOP

After the last DR report is reviewed, present one consolidated contract package and STOP. No F code or F description execution begins until the operator rules. DR reports must supply exact options, consequences, and recommendations for these rulings:

1. **D34:** Does a consumed non-void `catch` reject a handler that can return without a value? Must the existing R2 exiting wrapper stay GREEN via bounded divergence proof, or is rejection-only acceptable with an R2 contract change?
2. **D35:** Approve the full field-type contract (including void, duplicate-type tagged variants, packed paths, tuples, and wide widths); approve or reject the array-field `-fsafe` poison disposition; authorize all source/corpus/frozen-1124/self-host emission movers and fixed-point movement; confirm the fast-zero vs poison documentation contract.
3. **D29:** Choose the hidden-name/export/raw-extern policy: exact reserved hidden spelling, which namespaces `__` reservation covers, whether public exports/raw-extern names must stay ABI-exact, and how raw-extern collisions are handled.
4. **D16:** For each of the five parity items, rule: adopt Zig 0.17 behavior or retain documented Z98 divergence. Approve any resulting fixture/corpus movement.
5. **D19:** Approve the four narrow accept/reject/diagnostic contracts; rule whether direct `_ = h.sub` remains accepted-with-warning or rejects (including the existing `module_as_value` fixture consequence).
6. **D21:** Approve naming (`version-agnostic` default, `Zig 0.17` only with recorded evidence), dated-provenance policy, `std_fmt.zig` comment-only seed divergence without rotation, and `dist/` regeneration.
7. **D30:** Authorize the single intended frozen-1124 mover `array_of_slices_literal_xmod` before its F task.
8. **D32/D33/D37/D38:** Approve the DR7 lexical-binding contract and its explicit out-of-scope boundaries.
9. **D36/D20:** Confirm the already-ready contracts from I4 and I8 before their F tasks.

### Approved DR-Gate Architectural Rulings (operator-approved)

All DR1–DR7 contracts are complete and reviewed; operator approved the low-memory, zero-added-recursion architectural recommendations:
- **D21 (DR6):** version-agnostic default (`Zig 0.17`/`0.17.1` only with recorded evidence), Option P1, Option S1 (defer seed rotation to closeout), `dist/` rebuild via `docs/sf/manuals/build.sh`; 494 historical lines untouched.
- **D20 (I8 upgraded):** `[64]u32` stack-first iterative worklist in `semaInitializerReportedError` with arena spill only if frontier > 64 (0 recursion, 0 heap on normal error paths); depth11/12 parser cap stays quarantined.
- **D36 (I4) + D35 (DR2):** shared `lowerTypedUndefined(self, target_type)` (Option H1, introduced in F3 and reused in F8); D35 Option A (retain array-field skip, extend to `union_type`/`packed_union_type`), `TYPE_VOID` guard, `assign_field.field_name_id`, 1-line `dceFieldIsArray` fix, Option D1 (align 5 contradicting docs + `dist/` rebuild); authorized 3 `frozen_1124` C movers (`arena_multi_inst_xmod`, `voiddecl_tagprobe_xmod`, `voiddecl_xmodtype_xmod`), 1 `stdlib_478` (`stdlib_tls12_ems_scsv_xmod`), and self-host fixed-point movement (`hop2 == hop3`). Keep `-fsafe` shipping until fast release verification.
- **D30 (I6):** narrow sema child `array_to_slice` coercion record; single intended `frozen_1124` mover `array_of_slices_literal_xmod` authorized; pin stays 478.
- **D29 (DR3 upgraded):** Option H2 (`Z98_array_result` at all 4 literal sites; `Z98_` already in `isRuntimeReservedName` → 0 mangler edits, 0 `__az_*` exemptions, 0 of 8 pins move, strict ISO C89 legal, 0 tension with `extern "c" fn __errno_location()`) + symmetric sema `error[3000]` reject for `export`/`extern` starting with `Z98_`.
- **D16 (DR4):** retain Items 1, 3, 4, 5 as documented Z98 divergences; adopt Item 2 (`F6a` mixed statement switches) only — keep `sw_is_stmt_expr` at `:5380/:5444`, remove `:5440` MIX bypass + `:5367` `semaOrelseFallbackIsValueless` (iterative `while` polish), migrate 2 lines in `stdlib_tls_alpn_xmod` (0 frozen movers, 0 pin movers).
- **D19 (DR5 upgraded):** strictly post-D20; approve F7a–F7d + flatten `semaResolveModuleBase` into an iterative `[16]u32` loop (0 recursion) + Option 5A (accept `_ = h.sub` with `warning[3023]`, 0 frozen-1124 class movers; `alias_value_reject_xmod` stays `GREEN`, `expected_error.txt` `3000 6` → `3000 10`).
- **D34 (DR1):** Option B (reject reachable valueless continuations / unproved wrapper calls in consumed non-void `catch`, preserve direct `@exit`/`@panic`/`unreachable`/`return`/`break`/`continue` and effects-only `_ =`; zero interprocedural tables, zero callee AST re-faulting, zero sink loops; R2 diagnostic GREEN via `gate_compiler_defects.sh` permitting named pre-sema scratch files, corpus `FAIL → GREEN`, 0 frozen movers).
- **D32/D33/D37/D38 (DR7 upgraded):** unified LBPE contract with flat linear `phase_ComptimeEvaluation` preserved (0 AST tree walk, 0 resident-ring thrashing), iterative `evalConstModuleOfExpr` (`[16]u32` buffer) + iterative `lowerSwitchCaseItemEnumConstMemberValue` (`while (steps < 16)`), `lowerSwitchCaseItemConstDecl` `owner_module` threading, in-place 4-field save/restore (no 76 B struct copies), and explicit out-of-scope boundaries (adjacent type-name/module-alias scans, `c89_emit`/`name_mangler`, `comptime_eval` `field_access`).

## F Task Placeholders — Risk-Ordered (least risky → hardest; no implementation authorized)

All F tasks remain placeholders with full TDD descriptions only in the operator-approved follow-up plan. Sequencing is strictly sequential (no parallel work), ordered from **least risky** to **hardest**, with the final hardest shared/cross-defect family (`F10`) split into four manageable sequential sub-tasks (`F10a`–`F10d`):

1. **F1 — D21 (DR6):** doc/comment-only cleanup + `dist/` rebuild (0 compiler/emission/corpus risk; S1 no seed rotation).
2. **F2 — D20 (I8 upgraded):** single-function error-path-only `[64]u32` stack-first iterative worklist in `semaInitializerReportedError` (0 valid-code/frozen/pin risk).
3. **F3 — D36 (I4 + H1):** introduce `lowerTypedUndefined` in `sf/src/lower.zig` and fix `-ffast` aggregate `return undefined` (0 `-fsafe`/frozen/pin movers).
4. **F4 — D30 (I6):** narrow sema child `array_to_slice` coercion record (1 authorized frozen-1124 mover `array_of_slices_literal_xmod`, 0 pin movers, pin 478).
5. **F5 — D29 (DR3 + H2):** respell 4 literal sites to `Z98_array_result` + symmetric sema `Z98_` reject for `export`/`extern` (0 mangler/frozen/pin movers).
6. **F6 — D16 (DR4, Item 2 only + docs):** 2-site sema mixed-statement-switch fix (`sw_is_stmt_expr` kept at `:5380/:5444`) + 2-line `stdlib_tls_alpn_xmod` migration + document retained Items 1,3,4,5 (0 frozen/pin movers).
7. **F7 — D19 split (DR5 upgraded, post-F2):** five small isolated sub-pieces (`F7a` missing-member `3060`, `F7b` `&module` `3000`, `F7c` type-value discard `3000` + iterative `semaResolveModuleBase`, `F7d` legal module-scope `const` alias in `main.zig`+`lower.zig`+sema `var` reject, `F7e` Option 5A `_ = h.sub` `warning[3023]`; 0 frozen-1124 class movers).
8. **F8 — D35 (DR2 + H1 + Option A + Option D1):** reuse `lowerTypedUndefined` from F3 for struct/union literal fields + `TYPE_VOID` guard + `assign_field.field_name_id` + 1-line `dceFieldIsArray` + 5 contradicting docs (authorized 3 frozen-1124 C movers, 1 stdlib C mover, self-host fixed-point move; 0 pin movers).
9. **F9 — D34 (DR1 + Option B):** medium-scope sema + lowering CFG/demand-propagation for consumed/discarded `catch`, nested `if`/`switch` joins, and module initializers under Option B (0 interprocedural proof machinery, 0 frozen movers; R2 diagnostic GREEN).
10. **F10 — D32/D33/D37/D38 lexical-binding family (DR7 upgraded; hardest, final, split into 4 sequential sub-tasks):**
    - **F10a — Type-evaluator lexical binding (`type_resolver.zig` + `MODULE_ID_NONE` callers):** remove `symbolLookupAllModules`, iterative `evalConstModuleOfExpr` + intermediate visibility, zero-alloc `local_binding_names` + in-place 4-field save/restore, wire 6 `semanticAnalyzerTypeEnvLocals` callers + `symbol_registrator`/`analyzer` `MODULE_ID_NONE` fixes (**closes D32 + D38/K**).
    - **F10b — Expression/fold evaluator unification (`comptime_eval.zig` + `semaComptimeEvalInit` + `const_init_eval.zig`):** unify all 5 ident all-module scans behind one LBPE helper with `local_binding_names` and in-place 4-field save/restore; wire all 15 `semaComptimeEvalInit` call sites + `const_init_eval.zig:397–402` cross-module `ce.module_id` fix (**closes D37**).
    - **F10c — Pre-sema linear fold verification & lowering switch-case owner threading (`main.zig` + `lower.zig`):** preserve flat linear `phase_ComptimeEvaluation` (0 AST page thrashing) with owning-module-only lookup; remove `lowerSwitchCaseItemConstDecl` all-module scan, thread `owner_module`, and flatten `lowerSwitchCaseItemEnumConstMemberValue` to iterative `while (steps < 16)` (**closes D33 + D38/Q** + switch-case/slice-bound fold soundness).
    - **F10d — Family-wide cross-defect regression, corpus/frozen-1124/self-host closure & doc sync:** full D32/D33/D37/D38 + masked print-cast + qualified alias + parenthesized slice-bound + switch-case + nested `[_][M]T` matrix, corpus/frozen-1124/8-pin/self-host `hop2 == hop3` closure, doc/ledger sync (out-of-scope type-name scans and `c89_emit`/`name_mangler` untouched).

Each F task gets its full TDD description only in a follow-up plan after operator approval. No F implementation is authorized here.

## Self-Review

- **Spec coverage:** every open ID (`D16,D19,D20,D21,D29,D30,D32,D33,D34,D35,D36,D37,D38`) has an R task and an I task; R0 fixes stale D38 metadata; R7 covers parity probes; R9 documents the D21 doc-only exception.
- **Stop/ladder coverage:** each R task has a canonical-reproduction step, documented ladder fallback, and reporting contract; STOP-R is a mandatory operator gate before I1, with immediate STOP-present if a defect cannot be reproduced.
- **Type/interface consistency:** fixture paths are non-`stdlib_*` `mi_matrix` dirs; pin remains 478; runtime-contract fixtures carry expected goldens; parity/cascade probes carry NOTES/explicit commands; D21 uses check-script contract and Zig 0.17.
- **DR coverage:** DR1–DR7 are mandatory read-only contract design tasks after G1 and before any F; all contracts, low-memory/non-recursive upgrades, and operator rulings are recorded at the DR gate.
- **F discipline:** F placeholders carry no implementation code; F tasks are strictly sequential, ordered least risky → hardest (`F1`–`F10`), with the hardest shared/cross-defect family split into `F10a`–`F10d`; full TDD descriptions require operator approval of a follow-up plan.
- **Proportion:** plan covers repro setup, investigation, DR contracts, gates, approved rulings, and risk-ordered placeholders without prescribing unapproved code bodies.
