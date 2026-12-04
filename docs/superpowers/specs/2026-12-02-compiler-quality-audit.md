# Compiler Critical-Defect Plan — Whole-Plan Quality Audit

**Date:** 2026-12-04
**Task:** 22 (QA) — review-only
**Branch:** `compiler/critical-defects`
**Range:** `20311802..af2b5460` (47 commits)
**Worktree:** `/workspace/znineeight/.worktrees/compiler-critical-defects`
**Compiler under review:** F10 fixed point `5e2d498fb6c8c2d96d6ffe34d846862a`
**Seed:** v155 (`edaa9547…`) — v156 rotation is **not** performed here.

## Verdict

**Architecture and behavior are acceptable; this is not a clean pass.**

- **Critical product findings: none found.**
- **Important findings: 4** — stale durable-defect records at HEAD, duplicated
  array-copy preflight, two parallel field/array-store implementations, and an
  exception to the fail-closed policy plus a gap in pointer-to-array regression
  coverage.
- **Minor findings: 9** — name/helper drift, scratch-writer hardening, duplicate
  ICE construction, brittle gate pins, manual-only I9 oracle matrix, helper/AST
  duplication, and current-count/memory/doc debt.

The intended layering (sema types → LIR representation → emitter copy → C89
ABI) is respected. F10 added **no per-fixture branches** in `sf/src`; the shared
source-form authority is type/identity based, not spelling based, and all 19
D31 corpus cases plus the off-corpus async case pass under the focused gate.
The remaining issues are maintainability, DRY, record accuracy, and one
unexercised `assign_index`/`store` branch — not a regression in the reviewed
behavior.

**No product code, test, gate, or seed file was changed by this audit.** The
only commit is this document.

## Scope and evidence checked

Reviewed all 47 commits and the task reports for Tasks 16–21, with emphasis on
the F10 continuation (Tasks 19/R10 → 20/I10 → 20a/R10a → 21/F10):

- Product: `sf/src/c89_emit.zig` (+1456/−? branch), `sf/src/lower.zig`,
  `sf/src/semantic_analyzer.zig`, `sf/src/emit_support.zig`,
  `sf/src/include/zig_compat.h`.
- Not changed on the branch: `sf/src/const_init_eval.zig`,
  `sf/src/type_registry.zig` (no findings in those files).
- Gates/repros: `scripts/compiler/gate_compiler_defects.sh`,
  `scripts/compiler/gate_lower_depth.sh`, the 19 `repro/mi_matrix/d31_*_xmod`
  cases, `repro/compiler_defects/D31_array_copy_sinks/async_row_source.zig`,
  the 21-fixture I9 matrix.
- Docs: `docs/superpowers/specs/2026-12-02-compiler-critical-defect-root-causes.md`
  (D31/I10 contract), `...-array-copy-sink-family-repros.md`, tech docs 03/05/07/08,
  reference docs, `repro/compiler_defects/README.md`,
  `examples/torrent_example_defects.md`, `README.md`, `docs/sf/QUICK_REF.md`.
- Re-ran the focused gate against the F10 binary
  (`/tmp/f10_build/zig1_5_clean`, md5 `5e2d498f…`): **`DEFECT GATE OK`**, all
  19 D31 + 1 async `run_ok` rows green and every pre-existing control green.
- Relied on the Task 21 report for the full Common Battery (corpus
  `1305 = 1117 OK / 62 GREEN / 126 FAIL`, frozen-1124 `74aa4b13…`, pins,
  stdlib, closeout, goldens, 29 examples, Win32/Win9x/Wine).

## Architecture / layering

**Holds.** Sema owns declared-array/expected-type recovery (`semantic_analyzer.zig`
D24/F9b), lowering owns only two bounded representation facts
(`lower.zig:791-812`, `:14406-14424`), and the emitter owns C spelling/copy
(`c89_emit.zig:5443-5635`). The hidden-result ABI predicate
(`hiddenResultEligible`, `c89_emit.zig:5593`) is the single gate and keeps
exported/extern array returns fail-closed at the C build. Adjusted parameters are
recognised by `current_fn.params` temp identity (`tempIsCurrentFnParam`,
`:5449`), never by C spelling. Designators are resolved once before copy in
`emitFieldAssign`, `.assign_index`, and `.store_field`.

No responsibility leak was found in the F10 product edits. No `const_init_eval.zig`
or `type_registry.zig` change was made; nothing to report there.

## Findings

### Important

#### I-1. Durable defect records still describe pre-fix state at HEAD
- **Evidence:** `repro/compiler_defects/README.md:15-26` lists D17/D18/D22/D23/
  D24/D25/D26/D28 with pre-fix "Current result" text (e.g. D17 "GCC build fails",
  D24 "GCC build fails", D25 "GCC rejects") and does not list D31 at all.
  `examples/torrent_example_defects.md:1079-1154` says D31 is OPEN, **no subcase
  fixed**, and "F10 is not started … remains open pending F10". All 19
  `repro/mi_matrix/d31_*_xmod/NOTES.md` still say `Status: OPEN` / "Current Z98
  v155 … run rc 133" for cases the gate now runs green.
- **Impact:** A reader of the branch sees the opposite of the committed behavior;
  the F10 closeout is not discoverable from the repro index. This survived the
  post-v155 whole-branch review and was deferred to v156, so it is still live at
  HEAD.
- **Smallest fix (F11 or v156):** update the README "Current result" column and
  D31 presence, add the D31 section/fixed subcases to the ledger, and refresh the
  NOTES status/result blocks. Text only.

#### I-2. Array-copy preflight is copy-pasted at five emitter sinks
- **Evidence:** the same sequence — `arrayValueShapeOfTemp` → zero check →
  `arrayTypesSameShape` → `arraySourceFormForTemp` → `.invalid` ICE → copy — is
  repeated in `emitFieldAssign` (`c89_emit.zig:351-378`), `.assign_index`
  (`:8199-8255`), `.store_local` (`:8357-8365`), `.store_global`
  (`:8412-8424`), and `.store_field` (`:8575-8595`).
- **Impact:** Five independent copies of the same policy; a future source form or
  shape rule must be edited five times, and one sink can silently drift from the
  shared authority (the exact class of failure that produced D31).
- **Smallest fix:** one helper such as
  `resolveArrayCopyForm(emitter, dst_tid, src_temp) ?ArrayCopySourceForm` that
  performs shape + form validation and returns `null`; callers keep only their
  sink-specific ICE message and destination spelling.

#### I-3. Struct-init and field-store have parallel designator+array paths
- **Evidence:** `emitFieldAssign` (`c89_emit.zig:268-416`, used by `.assign_field`)
  and the inline `.store_field` arm (`:8532-8630`) both resolve a full designator
  (value struct, pointer struct, untagged union, tagged union) and then build the
  same forced-byte copy. They differ only in base/`->` selection and the D24
  fallback.
- **Impact:** Two implementations of one designator/copy contract; F10 had to
  edit both. Drift risk is structural, not hypothetical (the bogus `.f_`
  reconstruction and union plain-assignment classes came from exactly this
  split).
- **Smallest fix:** extract a shared `emitArrayDesignatorStore(...)` used by both
  `.assign_field` and `.store_field`; leave scalar branches untouched.

#### I-4. Fail-closed policy has a silent zero-fill exception, and one new branch is untested
- **Evidence (policy):** `emitFieldAssign`'s array arm (`c89_emit.zig:351-390`)
  zero-fills an array field whenever `arrayValueShapeOfTemp(src_temp) == 0`
  instead of failing closed. Every other resolver path emits `ERR_9001_ICE` for
  an unknown source. The comment says this preserves the D24 residual, but the
  branch does not distinguish "D24 tuple-literal residual" from "lost
  representation": any non-array source silently produces zeros.
- **Evidence (coverage):** the new pointer-to-array array-value branches are not
  exercised by any durable fixture: `.assign_index`'s `ai_is_ptr_arr` destination
  (`c89_emit.zig:8244-8255`, `p[i] = arr` where `p: *[N][M]T`) and `.store`'s
  nested destination (`:8647-8662`, `p.* = arr` where `p: *[2][2]i32`). Both are
  legal Zig and both print correct values with the F10 compiler in scratch
  probes (`/tmp/qa_audit/ptrrow/`), but no corpus/gate case pins them. The
  existing D31 coverage uses `p.* = a[0]` (1-D destination) and `rows[0] = a[0]`
  (array base), not these forms.
- **Impact:** (a) a future typing gap can silently zero an array field instead of
  failing loudly; (b) a regression in the two pointer-to-array array-value
  branches would not be caught by the focused gate.
- **Smallest fix:** (a) narrow the zero-fill to the known D24 shape (or gate it
  behind an explicit D24 marker) and ICE otherwise; (b) add one durable D31
  corpus case covering `p[i] = arr` and `p.* = arr` for a pointer-to-array
  destination.

### Minor

- **M-1. `adjusted_param` is overloaded.** `ArrayCopySourceForm.adjusted_param`
  (`c89_emit.zig:5443`) also means "decayed array value / element pointer"
  (`:5498-5502`). The name hides a second source class; rename to
  `no_address`/`element_pointer` or split the enum.
- **M-2. Scratch-writer hardening.** `.store` builds `(*ptr)` in a fixed
  `[256]u8` buffer with unchecked `writeAllInto` (`c89_emit.zig:8647-8659` and
  `:5712-5720`); the designator/`ai_dst` sinks use `BufferedWriter` with fd
  `0xFFFFFFFF` and would flush/drop bytes if a name ever exceeded 4096. Names are
  currently capped (locals ≤127, globals ≤31, temps `zT_<u32>`), so this is
  latent, not live. Use `BufferedWriter`/bounds checks for consistency.
- **M-3. Two ICE constructors.** `.store_field` hand-builds its unresolved-field
  `ERR_9001_ICE` (`c89_emit.zig:8565-8574`) instead of the shared
  `emitArrayCopyIce` (`:5507`). Consolidate.
- **M-4. I9 oracle matrix is manual-only.** `repro/compiler_defects/I9_array_sources/run_matrix.sh`
  runs 21 fixtures × oracle/Z98 arms but is referenced by no `scripts/compiler/gate_*.sh`;
  the Focused Defect gate duplicates the Z98 run arms but not the official-Zig
  0.17.1 arms. Oracle parity can regress unnoticed outside a manual run.
- **M-5. Brittle gate pins.** `gate_compiler_defects.sh:50` pins the internal
  mangled type `zT_DDF5E411_FP_int_int_int`, and D23 rows pin `zT_23`
  (`:52-55`). Unrelated type/temp-id movement produces a false failure.
- **M-6. Array-helper proliferation.** `typeIsPlainArray`, `arrayValueShapeOfType`,
  `isBasePtrToArray`, `tempTypeIsArray`, and `optionalPayloadIsArray`
  (`c89_emit.zig:159-173`, `:5453-5484`, `:5637-5652`) all partially overlap.
  Acceptable today, but a single `arrayInfo` helper would reduce drift.
- **M-7. Near-duplicate AST walks.** `d5BaseChainHasIndex` and
  `d5BaseChainHasNestedField` (`lower.zig:6921-6988`) duplicate the same
  guard/walk loop with a different predicate. Fold into one walk.
- **M-8. Current counts/memory docs lag the source.** `README.md:69-74,323-326`
  and `docs/sf/QUICK_REF.md` still state the v155 corpus
  `1305 = 1111 OK / 62 GREEN / 132 FAIL`, class md5 `2da7b927…`; HEAD F10 is
  `1117/62/126`, class md5 `3e5d556b…`. Memory tables (`README.md:379-561`) are
  v135-era historical and F10's added emitter code is unmeasured. Both are
  explicitly Task 24/v156 scope, but they are stale at HEAD.
- **M-9. Tech-doc table under-specifies F10.** `sf/docs/tech_docs/08_c89_emission.md`
  updates `.assign`/`.load`/`.store`/optional rows but the `.assign_index`
  (`base[idx] = src`) and `.store_field` rows still omit the forced-byte
  array-element copy now emitted for array values.

## No-change-required list

- **Central source-form authority:** type/identity based, no C-spelling inference
  (`c89_emit.zig:5443-5505`); the structural decayed-element form is a bounded,
  documented acceptance.
- **Fail-closed ICE on explicit resolver paths:** destination/shape/form
  validation and `ERR_9001_ICE` + rc 3 before any copy (`:5507-5635`).
- **Designator resolution:** complete designator built once, no `.f_`
  reconstruction in the new array paths (`:274-390`, `:8560-8600`).
- **Loop/index spelling:** `_i` modern vs `_j` legacy isolated to the shared loop
  emitters, preserving pinned emitted C.
- **Public-ABI containment:** single `hiddenResultEligible` predicate; internal
  plain fixed-array returns only; exported/extern negatives still fail closed.
- **Sema/lower/emitter split:** D24/F9b type recovery in sema; F10's two lower
  facts are representation-only; no sema/decay/LIR-layout/async change in F10.
- **No per-fixture branches** and no fixture names in `sf/src`.
- **Test corpus:** all 19 D31 corpus cases are self-asserting (`@panic`) and the
  gate runs them (`run_ok`, rc 0 + empty stdout); the off-corpus async case is
  gated; the corpus classifier is compile-only, so the focused gate — not the
  corpus classifier — is the runtime authority, and it is part of the Common
  Battery Gate.
- **Decayed array-field/row regression:** present (`I9 field_local`, D31
  `stored_source_controls`); no gap.
- **`const_init_eval.zig` / `type_registry.zig`:** unchanged; no findings.
- **D18/F1, D22/F6, D23/F7, D24/F3, D25/F2, D26/F4, D28/F5, F4b/H1:** reviewed
  at diff level; no new architecture/DRY finding beyond the shared items above.

## Residual risks (not fixed here)

- **v156 pending:** seed, fixed point, current corpus counts, and ledger records
  are stale relative to HEAD by design; any product change still requires the
  v156 rotation.
- **Memory/BSS:** F10's emitter growth is not measured; README memory/BSS figures
  are historical (v135/v123-era).
- **Open defects:** D29 (hidden-result/exported-name collision) and D30
  (string-literal→slice element) remain open; async row transport is Z98-only and
  has no official-Zig oracle.
- **ABI latent:** call sites of `hiddenResultEligible` pass `is_export = 0`
  because no exported array-return function exists; exported array returns fail
  closed at the C build, so there is no silent mismatch today, but the predicate
  is not symmetric if that boundary is ever opened.
- **Hardware:** OWC 1.9 / MSVC 6 / P4 / Win98 evidence remains PENDING; all
  Windows evidence is Wine/MinGW, not hardware.
- **Excluded shapes:** `.unwrap_optional_abi`, error-union array payloads, and
  tuple-with-array rejection remain out of scope by contract.

## Explicit statement

This audit changed **no product code, tests, gates, seeds, pins, goldens, or
frozen anchors**. It re-ran the focused defect gate only and wrote this document.
