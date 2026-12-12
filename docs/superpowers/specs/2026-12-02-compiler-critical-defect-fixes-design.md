# Z98 critical/high compiler defect fixes design

**Status:** approved by the user 2026-12-02.
**Plan:** `docs/superpowers/plans/2026-12-02-compiler-critical-defect-fixes-plan.md`.
**Defect ledger:** `examples/torrent_example_defects.md`.
**Durable repros:** `repro/compiler_defects/` (commit `20311802`, corrected in the plan's Task 0).

## 1. Intent

Fix the compiler defects that currently block or silently corrupt real example
programs, starting from durable repros and proven root causes rather than
emitter workarounds. The work covers only the critical/high set:

- **Critical:** D18, D22, D23.
- **High:** D17, D24, D25, D26, D28.

The plan is deliberately root-cause-first. Each defect gets an investigation
task that answers the same questions about the failing pass, emitted C,
adjacent shapes, test coverage, and current tech-docs claims. A fix task starts
only after that investigation identifies the first wrong state and rejects
symptom-only alternatives.

This is a compiler-quality plan, not an examples plan. The goal is to remove
the defects from the compiler surface while preserving current valid behavior,
C89 compatibility, byte/runtime goldens, and Win9x/OWC/MinGW support.

## 2. Scope

| ID | Defect | Severity | Fix family |
|---|---|---|---|
| D18 | Indexed write into a nested array field writes a by-value temporary; adjacent indexed-base address-of scales an array pointer instead of addressing the element | Critical (silent miscompile) | Lvalue/base addressing |
| D22 | OpenWatcom bare/cdecl function-pointer type is not treated as cdecl | Critical (target ABI) | Function-pointer type spelling |
| D23 | MinGW GCC 3.4.2 traps incompatible Win32 function-pointer casts | Critical (target runtime) | Header-aware extern calls |
| D17 | Optional array return emits a non-assignable C array assignment | High (compile blocker) | Array-by-value transport |
| D24 | Untyped nested array literal of structs is zero-filled as int | High (compile/silent drop) | Expected-type analysis + materialization |
| D25 | Fixed-array return emits a C function returning an array | High (compile blocker) | Array-by-value transport |
| D26 | Cross-module function alias emits an empty function typedef | High (compile blocker) | Function value typing/emission |
| D28 | Zero-length array const emits an empty C initializer | High (OWC target blocker) | Const-init emission |

Operator-approved D18/F1 scope expansion: I1 found an adjacent pre-existing
indexed-base address-of shape (`&backing[i].peer_id[1]`) that selects
pointer-to-array `BIN_ADD` scaling and produces `0` instead of `11`. F1 covers
that one shape, with a durable regression fixture. F1 also corrects the D7.3
`sibling_nested_chain` emitted C from `zT_4 + zT_5` to `&(*zT_4)[zT_5]`; the old
C is a latent miscompile for a nonzero inner index, while its existing runtime
`5 6` stays unchanged and a new nonzero-index regression must print `7 9`. It
does not authorize a broader D5 rewrite or any other D5/D7.3 movement.

Not in this plan:

- **D16:** parity decision for assignment/switch semantics; no runtime or
  compile blocker.
- **D19:** true module/type-value defect and one separate ICE, but not in the
  target-blocking set; revisit separately.
- **D20:** residual diagnostic cascade; diagnostics-only, not target-blocking.
- **D21:** stale oracle documentation; documentation debt.

D19/D20 may be added as a later cluster without renumbering this plan.

## 3. Non-goals

- No examples-only workaround. Fixes land in the compiler.
- No broad lvalue/type-system/emitter rewrite. Each fix must stay on the proven
  root path.
- No change to public Z98 language semantics beyond these defect contracts.
- No rejection of valid Zig shapes as a substitute for correct lowering. In
  particular, D17/D25 must not become "arrays cannot be returned" rejects.
- No new C runtime dependency, heap use, compiler pass, or target backend.
- No seed rotation before the closeout task.
- No rebaselining a corpus class, pin, golden, or runtime output to hide a
  regression.
- No claim that GCC/mingw or Wine proves OWC/MSVC/P4 behavior. Hardware remains
  the authority for D22/D23/D28 target legs.

## 4. Baseline evidence

The following is the planning baseline; Task 0 re-measures and records it.

- Branch base: `compiler/defect-repros` at `20311802`, whose parent is
  `ebb91070` (`zig1_start`), seed v153.
- Fixed point at v153: `a2fc81055dc1cb7a67099fe3934d22ee`.
- Seed lib: 69 `std*.zig` files.
- Corpus: live lister currently enumerates 1286 dirs; documented current counts
  have drifted (README says 1279) and must be re-anchored in Task 0.
- Frozen-1124: 1124 entries; 0 movers expected for off-corpus repros. The
  list is git-ignored and absent from linked worktrees; Task 0 and the battery
  read `/workspace/znineeight/scripts/corpus/frozen_1124.txt` read-only.
- Stdlib: 377 fixtures + 10 crosscheck modules, 0 failures.
- Emit support: 9/9.
- Compiler pins: 8 dump pins in `scripts/compiler/gate_lower_depth.sh`.
- Runtime: 5 goldens and the example matrix are required. B3
  `examples/z98/rogue_mud_upgraded/demo/canonical_move_expected.txt` is stale:
  it predates `ffa277e6`, which changed `@stdoutWrite` from buffered
  `fwrite(stdout)` to direct `pal_print_stdout`. Current source prints startup
  messages before the first render, so Task 0 rebaselines this golden to
  `19a16722baf9bc3d1d9905b0afd3b09a` with explicit operator approval; this is
  not a regression rebaseline.
- `scripts/compiler/gate_strict_c89.sh` needs a second argument
  (`examples/z98/hello/main.zig`); the other gates take only ZIG.
- The Win9x import gate uses the no-CRT exe (`cross_nocrt.sh`); the CRT exe is
  still built for coverage but imports MSVCRT by design. Wine uses
  `WINEPREFIX=/home/node/.wine32`, `WINEARCH=win32`.
- `scripts/closeout/verify_upgraded.sh` and `run_upgraded.sh` must derive
  `ROOT` from their own path (with an explicit `ROOT` env override), so a
  linked-worktree battery reads that worktree's goldens rather than the main
  tree.
- `repro/compiler_defects/` is off-corpus by design. It must not change
  `scripts/corpus/frozen_1124.txt`, `scripts/stdlib/expected_dirs.txt`, or the
  corpus/stdlib totals.

Root-cause evidence already collected:

- **D18:** `lowerAssignLValue`'s index arm only takes the address path when the
  base chain contains an index (`d5BaseChainHasIndex`); `s.exp.hold` does not,
  so `lowerIndexElemAddr` materializes a value temporary. `lowerLValueAddr` has
  the same gate, so address-of has the same shape.
- **D17/D25:** `c89_emit.zig` emits optional wrap/unwrap as plain `.value =`
  assignments and returns/calls as plain `return` / `result = fn()`. C cannot
  assign or return arrays by value. Existing array-copy code exists in
  `.assign`/`.assign_field` but is not used on these paths.
- **D24:** struct-field init pushes the declared field type, but the tuple
  literal resolver ignores it and returns a tuple type. The D12 bridge that
  applies a declared array type is only called for module-scope var decls. The
  emitter then falls back to a zero-fill.
- **D26:** module function values retain a bare `fn_type`; the const-init
  `CIE_FN` branch casts through that type without setting the fn-pointer-used
  flag, so the typedef body is omitted while the guard is emitted.
- **D28:** array typedefs clamp length 0 to `[1]`, but const-init aggregate
  emission writes zero children, producing `{  }`; GCC accepts it, OWC 1.9
  rejects it.
- **D22:** `emitFnPtrType` writes `Z98_STDCALL` for stdcall but no explicit
  token for bare/cdecl. OWC's default bare convention is not cdecl.
- **D23:** `emitCalleeExpr` casts every stdcall callee to a generic `FS_...`
  typedef whose Z98 types do not match the Win32 header prototypes. GCC 3.4.2
  treats the call as invalid and emits `int $5`. The header-visibility signal
  (`moduleClosureHasCIncludes`) is coarse and is not consulted at the call site.
  The current minimal D23 repro has no `@cInclude`, so it cannot validate the
  intended header-aware fix.

## 5. Approaches

**A — Root-cause clusters with full-battery gates (chosen).** One combined plan
with seven independent investigation/fix clusters. Each cluster freezes its
root cause and doc contract before changing code. Every fix ends with the full
compiler and stdlib battery. Shared array work is designed once (D17/D25, with
D24/D28 coordination) rather than patched per fixture.

**B — Per-defect emitter special cases.** Rejected. It would fix the observed
fixtures while leaving sema/type/lvalue roots wrong, and would create exactly
the tech debt this plan exists to remove.

**C — Reject unsupported shapes at sema.** Rejected for D17/D25 (valid Zig must
compile). For D24, a clean reject is a fallback only if the investigation proves
correct materialization is impossible without a larger redesign, and that
decision must be explicit.

**D — One broad compiler refactor.** Rejected. The defects touch distinct
passes and target ABIs. A broad change would make battery movement impossible
to attribute.

**E — Scalar C aliases as the D23 fix.** Rejected alone. The ledger already
establishes that `DWORD`/`LPCSTR` fidelity does not solve struct-pointer
prototypes; header-aware direct calls are the proven path.

## 6. Defect contracts

### 6.1 D18 — nested indexed lvalue

A write of the form `outer.inner.arr[i] = v`, where the base is a valid nested
field chain, must address the original object, not a by-value temporary. The
same rule applies to address formation (`&outer.inner.arr[i]`) when the language
allows it. The operator-approved adjacent shape `&backing[i].peer_id[1]`, where
the recovered base is a pointer to `[N]T`, must address the array element and
must not scale the array pointer. Existing slice/index and D5/D7.3 store/copy
shapes must remain byte-identical, except for the authorized D7.3
`sibling_nested_chain` correction: its C changes from `zT_4 + zT_5` to
`&(*zT_4)[zT_5]` because the old form is a latent miscompile for a nonzero
inner index; its runtime `5 6` stays unchanged and a new nonzero-index
regression must print `7 9`.

Acceptance:

- D18 repro prints `0 0`.
- D18 address-of fixture prints `0 0`.
- Indexed-base address-of fixture prints `11`, with no incompatible-pointer
  warning.
- A store through `*Exp` and a whole-struct initializer control both remain
  correct.
- No wrong temporary appears in the emitted `reset` C.
- Existing `slice_index_field_store_*`, `nested_agg_write_ok`, and D5/D7.3
  fixtures stay green; all emitted C stays byte-identical except the authorized
  D7.3 `sibling_nested_chain` correction, and the new nonzero-index regression
  prints `7 9`.

### 6.2 D17 + D25 — array-by-value transport

C89 cannot assign or return arrays by value. Both the optional-array payload
and a plain fixed-array return/call assignment must use one structural
transport contract (copy into the destination, or a hidden result/out-param at
the ABI boundary) rather than a plain C assignment or an array-returning
prototype. The two surfaces must not grow independent copy semantics.

The operator-approved I2 bounds are:

- Product fix is `sf/src/c89_emit.zig` only; no `lower.zig` change and no async
  frame/parameter change.
- Hidden-result eligibility is internal, non-extern, non-export Z98 functions
  whose semantic return is a fixed array.
- Actual extern declarations, `.unwrap_optional_abi`, error-union array
  payloads, and async `.store`/`.load` array transport are out of F2 scope.
- Before F2, prove no exported array-return function exists. If one exists,
  STOP for a separate public-ABI ruling.
- F2a hardens the transport: `appendOptionalValueSuffix` must never write past
  its buffer; the fixed hidden-result name must have a collision probe; and
  exported/extern fixed-array returns must fail closed until a separate ABI
  ruling. The boundary tests must fail if either shape starts building
  successfully.
- F2 edits `08_c89_emission.md` and the two C reference pages; `07_lir_lowering`
  records “no F2 edit” because lowering does not change.

Acceptance:

- D17 optional-array repro builds and prints the split.
- D25 fixed-array repro builds and prints the row; call-site assignment works.
- The out-param controls still build and print.
- `stdlib_str_splitonce_xmod` remains green.
- `tests/analyzers/array_value_return_ok.zig` stays green and byte-identical.
- No covered internal C prototype or fn-pointer typedef returns an array type.
- The hidden-result name collision probe builds and prints its expected output.
- Exported and extern fixed-array-return probes fail the C build; they do not
  silently produce a binary.
- Existing non-array and `.assign` C stays byte-identical.

### 6.3 D24 — untyped nested array field literal

When a struct field has a declared `[N]T` type and the initializer is an untyped
nested array literal, sema must apply the declared element type and lowering
must materialize the array rows. The emitter zero-fill fallback must not be the
path that makes the fixture compile.

Operator-approved I3 bounds:

- Product fix is `sf/src/semantic_analyzer.zig` only. Do not edit `lower.zig` or
  `c89_emit.zig`; the typed control proves existing lowering/emission suffices.
- Apply the known array element type through tuple-child resolution and the D12
  recursive helper at struct-field init and local declared arrays; keep module
  D12 unchanged.
- String-literal→slice array-element coercion is a separate typed-and-untyped
  defect and remains out of F3. `array_of_slices_literal_xmod` must remain FAIL.
- F3 does not change the broad D24 ledger wording. Closeout narrows it for
  fully comptime module constants and records the string→slice gap separately.

Acceptance:

- D24 repro builds and prints the expected table contents.
- Explicit `[N]T{...}` control remains green.
- Existing module-scope untyped-array fixtures and `array_of_struct_literal_xmod`
  stay green.
- Local 2-D, anonymous-element, and exact-slice untyped scratch shapes follow
  the I3 expected values; string→slice stays FAIL.
- No scalar zero-fill of a struct array remains in the emitted module init.
- Existing valid typed/comptime/tuple/multiarray/const-field C stays
  byte-identical.

### 6.4 D26 — cross-module function alias

A module-level const bound to a function from another module must have a
function-pointer type at emission, set the fn-pointer-used flag, and emit a
valid typedef body and initializer. A forwarding wrapper is no longer required
for correctness.

Acceptance:

- D26 repro builds and `ping_alias()` runs.
- The wrapper control remains green.
- Existing `typealias_fn_xmod`, `callconv_*`, `emission_opt_fptr_wrap_xmod`, and
  `fnptr_opt_aggregate_*` fixtures stay green.
- No empty `ZIG_FNPTR_...` guard without a typedef body for the alias.

Operator-approved separate extension (I4a/F4b): a same-module alias of an
extern-bodied function fails even with explicit pointer annotation because
`CIE_FN` names the mangled target while the definition uses the original C
name. I4a must investigate and freeze a separate F4b contract. D26/F4 remains
sema-only and must not claim this broader extern-alias closure. Task 15 records
the extension separately unless F4b lands.

### 6.5 D28 — zero-length array const

A zero-length array const must emit valid C under the existing `[1]` storage
clamp while the language-level length remains 0. The fix is an initializer
emission fix, not a change to logical array length, slicing, or the C typedef
clamp.

Acceptance:

- D28 fixture still prints `0` and `.len` is 0.
- Emitted C has no empty `{  }` initializer.
- GCC/mingw remain green; OWC 1.9 accepts the emitted initializer.
- Slices over the zero-length value remain empty.

### 6.6 D22 — OpenWatcom bare function pointers

A bare function-pointer type without an explicit convention must emit an
explicit cdecl convention token on all target compilers. This must not alter
stdcall typedefs, variadic rules, or indirect-call semantics on GCC/mingw.

Acceptance:

- D22 emitted typedef carries the cdecl token (`Z98_CDECL` or the selected
  equivalent).
- `Z98_CDECL` is added to canonical `sf/src/include/zig_compat.h`; emitted
  support files stay byte-identical.
- D22 runs correctly on OWC 1.9/Win98.
- `callconv_default_cdecl_xmod`, `callconv_explicit_cdecl_xmod`,
  `callconv_cdecl_fnptr_xmod`, `callconv_mixed_fnptr_typedef_xmod`, and all
  stdcall fixtures remain green.
- No change to the stdcall workaround or z9gb ABI.
- The eight `gate_lower_depth.sh` dump pins move because every bare fn-pointer
  typedef gains the explicit token. F6 records before/after md5 evidence and
  updates only those eight pins; no other pin/golden/corpus movement.

### 6.7 D23 — MinGW Win32 extern casts

When the call site's module closure includes the platform header that declares
the symbol, emit a direct C call and let the header prototype supply the exact
Win32 types and stdcall convention. When the header is not visible, keep the
existing cast form. The precondition must be precise enough not to treat
`<stdio.h>` as proof for a Win32 import.

Acceptance:

- A header-covered stdcall fixture emits a direct call.
- A header-less stdcall fixture keeps the cast.
- The real `std_file` open/read/write path emits direct calls where its platform
  prelude is visible.
- F7 uses an exhaustive map of every Win32 `extern "stdcall"` declaration in
  current `sf/src/std_*.zig` and z9gb `platform/win32.zig`, each with its
  declaring header. No minimum-subset claim.
- z9gb header-covered modules (`platform/win32.zig`, and the `cache/emu/
  input_config` closures where headers are visible) are expected to move to
  direct calls; header-less/unmapped externs keep the cast.
- GCC 3.4.2 P4 build has no `int $5` for those calls; operator evidence.
- `callconv_stdcall_decl_xmod` and the 9x import gate remain correct.

## 7. Root-cause investigation contract

Every investigation task (I1–I7) answers, in its committed section of
`docs/superpowers/specs/2026-12-02-compiler-critical-defect-root-causes.md`:

1. **Shapes:** exact failing input, controls, and adjacent variants.
2. **First wrong state:** the first pass/function that produces the wrong type,
   IR, lvalue, call, or emitted C, with file:line.
3. **Root vs symptom:** evidence that a proposed fix changes the first wrong
   state, plus at least one rejected symptom patch and why.
4. **Doc truth:** the `sf/docs/tech_docs`, `docs/reference`, and `docs/sf` pages
   that describe the involved parts; the exact stale/wrong claims and the
   required post-fix edits.
5. **Coverage:** existing fixtures/gates that pin adjacent behavior and could
   move.
6. **Invariants:** C89, runtime, ABI, pins, byte identity, and public behavior
   that must not change.
7. **Couplings:** shared roots/couplings with other defects and the risk of
   duplicate fixes.
8. **Fix strategy:** the chosen design and rejected alternatives.
9. **Battery forecast:** which corpus dirs, pins, goldens, or Windows paths may
   move on a correct fix.

An I task ends with a **GO/NO-GO** verdict. No fix task starts without GO.

## 8. Documentation contract

The final code and docs must agree. The fix tasks update the relevant pages;
the investigation tasks list the edits but do not pre-document unreleased
behavior.

Expected doc touch points:

- `sf/docs/tech_docs/07_lir_lowering.md` — lvalue/index/array/return lowering.
- `sf/docs/tech_docs/08_c89_emission.md` — optional arms, array copy, const
  init, fn-pointer typedefs, extern call selection; remove stale line counts.
- `sf/docs/tech_docs/05_semantic_analysis.md` — expected-type array literals,
  zero-length clamp, module/type value scope where adjacent.
- `sf/docs/tech_docs/03_type_resolution.md` — function value vs function
  pointer; fn-pointer-used flag.
- `docs/reference/c89_emission.md` and `docs/reference/function_signatures_c89.md`
  — remove the false “array returns are rejected” claim and document the ABI.
- `docs/sf/QUICK_REF.md`, README test counts, `docs/sf/AGENTS.md` — current
  counts only; historical counts stay labelled historical.
- `examples/torrent_example_defects.md` — durable repro paths now; final status
  changes only in closeout.

No doc may describe the workaround as the intended language behavior after the
fix lands.

## 9. Testing and battery contract

TDD is mandatory per fix:

1. Run the durable repro and the new `scripts/compiler/gate_compiler_defects.sh`
   case; record RED.
2. Change the root pass.
3. Run the repro and gate case; record GREEN.
4. Run the controls and adjacent fixtures.
5. Run the full battery below.
6. Update docs and the gate case; commit only after the battery is clean.

The full battery after every fix task:

- seed build / moving fixed point;
- full corpus classify, compare baseline, only intended cases move;
- frozen-1124: 1124 lines, 0 movers;
- 8 dump pins;
- stdlib 377 fixtures + 10 crosscheck, 0 failures;
- emit support 9/9;
- all `scripts/compiler/gate_*.sh`;
- `scripts/closeout/verify_upgraded.sh`, 5 runtime goldens, example matrix;
- Win9x/MinGW gates when emission or target code is touched;
- OWC/MSVC/P4 hardware for D22/D23/D28.

Task 1b separately repairs the stale recorded `C6_REF_MD5` in
`scripts/compiler/gate_lower_depth.sh` from `cdbb8746…` to `cbf49fb9…`, after
showing current and explicit baseline agree. This is an operator-approved
recorded-reference repair, not a pin rebaseline; no other pin may move.

Any unexpected movement is a STOP. Do not rebaseline without an explicit
operator ruling.

## 10. Risks and decisions

- **Shared array transport:** D17 and D25 must share one contract. Separate
  fixes are a design rejection.
- **D24 sema first:** an emitter-only materialization is a symptom patch and is
  rejected unless the investigation proves sema cannot carry the expected type.
- **D26 sema first:** an emitter-only `CIE_FN` special case is rejected if the
  alias remains a bare `fn_type`.
- **D28 storage clamp:** do not change logical length or the `[1]` C clamp; fix
  the initializer.
- **D22 vs D23:** distinct predicates. A cdecl token cannot fix D23; a
  header-aware direct call cannot fix D22.
- **D23 precision:** the current include-closure test is too coarse. The
  investigation must define the precise visibility signal before F7.
- **OWC hardware:** D22/D28 and the OWC leg of D23 remain operator-signoff
  gates; Wine/MinGW is not proof.

## 11. Closeout

The final task:

- runs the full battery one last time;
- rotates the seed with archive/Win9x zip/manifest/checksum verification;
- updates README/QUICK_REF/CHANGELOG/NOTES and current test counts;
- closes the fixed ledger entries without renumbering;
- records operator hardware results for OWC, MinGW 3.4.2/P4, and Win98;
- obtains a whole-branch review;
- does not push or merge without explicit instruction.
