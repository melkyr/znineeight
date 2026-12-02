# Z98 critical/high compiler defect root causes

This file records the investigation gates required by
`2026-12-02-compiler-critical-defect-fixes-design.md` §7. It describes evidence
and fix contracts only; it does not pre-document unreleased behavior as fixed.

## D18 — nested field-array indexed lvalues

**Verdict: GO for F1, only under the frozen contract below.** The store and
address-of failures reproduce at the same overly narrow address-path gate. A
simple gate-only change is **not** sufficient for address-of: a recovered
`*[N]T` base has a separate pointer-to-array arithmetic hazard. The operator
approved folding the adjacent pre-existing `&backing[i].peer_id[1]` shape into
F1. The frozen contract below therefore combines the narrow nested-field
extension for D18 with an explicit `load_index{decay=1}` selection for that
recovered element address, while leaving every other D5/D7.3 store/copy arm
byte-identical.

### Investigation baseline

- Worktree HEAD/BASE for I1: `0e408aed6184e3f010de5a972eeb7dcf862b2575`.
- Compiler: `/tmp/cdf_base/zig1_5_clean`, md5
  `a2fc81055dc1cb7a67099fe3934d22ee` (seed v153 fixed point).
- Commands ran from the worktree with `-I sf/src`; generated files and scratch
  sources are under `/tmp/d18_i1_0e408aed/`.
- `bash scripts/compiler/gate_compiler_defects.sh /tmp/cdf_base/zig1_5_clean`
  passed all current expectations, including D18 stdout `1 0`.
- `bash scripts/compiler/gate_lower_depth.sh /tmp/cdf_base/zig1_5_clean`
  passed, including all eight authoritative dump pins.

### 1. Shapes: failing input, controls, and adjacent variants

The durable input is
`repro/compiler_defects/D18_nested_array_field_store/main.zig`. Its essential
store is `s.exp.hold[i] = 0`, where `s: *State`, `State.exp: Exp`, and
`Exp.hold: [4]i32`. The whole-struct initializer and the scalar sibling store
`s.exp.hold_n = 0` are in the same fixture.

Observed with `--check -ffast`, `-ffast --output-dir`, and the generated Linux
build script:

| Shape | Dump/build | Runtime | Evidence |
|---|---:|---:|---|
| Durable `s.exp.hold[i] = 0` | 0 / 0 | `1 0`, expected `0 0` | `main/main_5558ADD9.c:26-28` |
| Durable `const e: *Exp = &s.exp; e.hold[i] = 0` control | 0 / 0 | `0 0` | `control_pointer/control_pointer_D9BCF2F7.c:16,28-29` |
| Scratch `const p: *i32 = &s.exp.hold[i]; p.* = 0` | 0 / 0 | `1 0`, expected `0 0` | `address_of/address_of_8AE33029.c:25-30` |
| Scratch local `var s: State; s.exp.hold[i] = 0` | 0 / 0 | `1 0`, expected `0 0` | `local_nested/local_nested_76D0E2C6.c:72-74` |
| Scratch explicit `a: *[4]i32 = &s.exp.hold; p = &a.*[i]` control | 0 / 0 | `0 0` | `address_of_control/address_of_control_BA416433.c:18-20,29-32` |
| Scratch `const p: *u8 = &backing[i].peer_id[1]` (approved indexed base) | 0 / 0 | `0`, expected `11` | `address_of_d5/address_of_d5_797B75B5.c:23-29` |

The durable store's wrong C is:

```c
zT_8 = s->exp;
zT_9 = (int*)zT_8.hold;
zT_9[i] = zT_7;
```

The scratch address-of has the same value-copy origin:

```c
zT_7 = s->exp;
zT_8 = (int*)zT_7.hold;
zT_9 = zT_8 + i;
p = zT_9;
*p = (int)((int)zT_10);
```

The working explicit pointer-to-array control proves the required existing C89
mechanism: `zT_2 = &s->exp; zT_3 = &zT_2->hold; zT_10 = &(*a)[i];`.

The adjacent probe `&backing[i].peer_id[1]` tests an already-enabled indexed
base rather than the D18 no-index field-chain case. It builds with an
incompatible-pointer warning, prints `0` rather than the required `11`, and is
now part of the operator-approved D18/F1 scope:

```c
zT_5 = zG_49D8D4BE_backing + i;
zT_6 = &zT_5->peer_id;       /* pointer to [4]u8 */
zT_7 = 1;
zT_8 = zT_6 + zT_7;          /* wrong scaling for an element address */
```

The first wrong state for this shape is in `lowerIndexElemAddr` around
`sf/src/lower.zig:5853-5879`: the recovered `base_override` is `*[N]T`, but the
base node resolves to the decayed element pointer, so the `use_li` test at
`:5853-5870` stays false and `:5877-5879` selects `BIN_ADD`. That scales the
pointer-to-array instead of selecting `load_index{decay=1}` for the `[N]T`
element address; the bad pointer type then surfaces as the incompatible-pointer
warning downstream. The approved fix is bounded to this recovered
element-address selection; it is not a broad D5 rewrite.

### 2. First wrong state, with file:line evidence

**Store — first wrong control-flow decision:** `sf/src/lower.zig:6618` in
`lowerAssignLValue`. The outer arm admits a field/index/deref/paren base at
`:6616-6617`, but `:6618` requires `d5BaseChainHasIndex(s.exp.hold)`. That
predicate walks field/deref/paren nodes and returns false at the identifier
(`:6916-6929`, especially `:6922-6927`). Consequently the proven declared-array
recovery in `d5IndexAssignArrayType` (`:6814-6854`, field match at `:6845-6849`)
is never used for this shape.

**Store — first wrong IR:** the fallback at `sf/src/lower.zig:6633` calls
`lowerIndexElemAddr` without an address override. Its `lowerExpr` base lowering
at `:5830` value-lowers `s.exp`; the ordinary struct-field read emits
`.load_field` at `:6432`. The resulting `.assign_index` at `:6673` therefore
contains a pointer into the by-value `Exp` temporary. The emitter faithfully
renders that IR through `.assign_index` at `sf/src/c89_emit.zig:7589-7633`
(temp resolution at `:7597-7599`, call to `emitBaseIdxAccess` at `:7632`). The
emitter is downstream, not the root.

**Address-of — same first wrong decision:** `sf/src/lower.zig:5898` repeats the
same `d5BaseChainHasIndex` requirement in `lowerLValueAddr`. It is false for
`s.exp.hold`, so `:5907` reaches `lowerIndexElemAddr`, `:5830` value-lowers the
base, and the resulting pointer arithmetic addresses the temporary.

The scalar sibling `s.exp.hold_n = 0` demonstrates the correct contrasting
path: `lowerFieldStore` takes a nested non-pointer base through
`lowerLValueAddr` at `sf/src/lower.zig:7294-7311`, producing
`zT_15 = &s->exp; zT_15->hold_n = ...` in `main_5558ADD9.c:32-33`.

### 3. Root versus symptom; rejected symptom patches

`d5BaseChainHasIndex` correctly implements its original D5 question, “does this
chain contain an index?” The defect is using that answer as the sole eligibility
condition for taking an array-field lvalue by address. Thus the gate at
`lowerAssignLValue:6618` (and its sibling at `lowerLValueAddr:5898`) is the
first wrong **decision**, not a downstream symptom. The value temporary is the
first wrong **state/IR** caused by that decision.

For the approved indexed-base shape there is a second, independent first wrong
state: inside `lowerIndexElemAddr`, a base that is already a recovered `*[N]T`
does not force the array-element form. When the recovered `base_override` is
`*[N]T` but the base node resolves to the decayed element pointer, the `use_li`
test at `sf/src/lower.zig:5853-5870` stays false and `:5877-5879` selects
`BIN_ADD`, scaling the array pointer. The correct state is
`load_index{decay=1}` (`&(*base)[idx]`).

The proposed fix changes the decision before any value temporary exists:
`d5IndexAssignArrayType` recovers `[4]i32`, `lowerLValueAddr` recursively emits
`addr_of_field` for `exp` and `hold`, and the final store/address operation uses
that original-object pointer. The explicit `*Exp` and `*[4]i32` source controls
show both halves working today. The same `load_index{decay=1}` requirement
applies to the approved indexed-base address-of shape; the nested-field force
alone does not cover it.

Rejected alternatives:

1. **Emitter-only `.assign_index`/`emitBaseIdxAccess` patch.** Rejected. By
   `c89_emit.zig:7589-7633`, the original object identity has already been lost;
   the emitter receives only a pointer into `zT_8`. Taking the address of that
   pointer or changing its spelling cannot reconstruct `s`. It would also risk
   every valid index store without fixing `lowerLValueAddr`.
2. **Delete the index predicate, or merely add a nested-field predicate and
   reuse the existing address-of branch unchanged.** Rejected as incomplete.
   In `lowerIndexElemAddr`, a `*[N]T` `base_override` selects `BIN_ADD` at
   `lower.zig:5877-5879` whenever sema's field-access type is the decayed
   element pointer rather than array/pointer-to-array (`:5853-5870`). The
   approved `&backing[i].peer_id[1]` shape demonstrates the resulting wrong
   scaling and output. Both D18's new nested-field address-of path and the
   recovered `*[N]T` element address must explicitly select
   `load_index{decay=1}` instead.
3. **Always compose every lvalue base by address.** Rejected as unnecessary and
   contrary to the D5 byte-identity contract at
   `sf/docs/tech_docs/08_c89_emission.md:898-911`. Single-field local/pointer
   bases already work through C array decay and would churn temps, C, and safe
   check placement for no correctness gain.

### 4. Doc truth and required post-fix edits

| Page | Current claim / truth gap | F1 disposition |
|---|---|---|
| `sf/docs/tech_docs/07_lir_lowering.md:297` | `lowerIndexElemAddr` signature omits the existing `base_override` parameter; its rule does not cover a forced array-element address for a recovered nested field array or a recovered `*[N]T` indexed base. | Update the complete signature and rule, including the new explicit force mode, the recovered `*[N]T` element-address selection, and why the scope is bounded to D18 plus that approved shape. |
| Same file `:435-441`, `:463-480` | Plain index assignment and address-of are described as the shared value/helper path without the D5-only gate or the D18 nested-field exception. | Document original-object address composition for `outer.inner.arr[i]` in both store and address-of, and the required `load_index{decay=1}` result for nested fields and recovered `*[N]T` indexed bases. |
| `sf/docs/tech_docs/08_c89_emission.md:866-873`, `:898-911` | The emitter forms are accurate, but the historical D5 statement that no-index local-aggregate field bases keep the value path becomes overbroad once D18 is fixed. | Keep `.assign_index`/`load_index` documentation emitter-focused; qualify the value-path statement as single-field/no-nested-field bases and record the D18 lowering source of `(*base)[idx]` / `&(*base)[idx]`. No emitter code change is needed. |
| `docs/reference/c89_emission.md:49-54` | The strategy says complex lvalues are addressed and assigned through a pointer; D18 currently violates that strategy. | No F1 edit: this is general strategy, not a lowering/interface contract. The fix brings D18 into conformance; do not expand F1's authorized file set. |
| `docs/reference/Language_Spec_Z98.md:67` | Runtime indexing and `-fsafe` checks are specified, with no temporary-write workaround. | No edit: public indexing semantics do not change. F1 must preserve the static/dynamic checks described here. |
| `sf/docs/tech_docs/05_semantic_analysis.md:164-171`, `:293`; `docs/reference/Language_Spec_Z98.md:75` | Array fields decay to `*elem` in field access (`:293`), and the FX6/FX11 address-of arms rebuild an array/array-field base as `*[N]T` (`:164-171`); the spec documents `*[N]T` indexing/address forms and `pa.*[i]`. D18/indexed-base lowering depends on this unchanged sema behavior. | No F1 edit: sema behavior and public `*[N]T` semantics do not change; F1 must consume the recovered declared array type and the `*[N]T` element-address form exactly as documented. |
| `docs/sf/QUICK_REF.md`, `docs/sf/AGENTS.md` | No D18 lvalue-lowering contract or workaround is documented. | No edit; counts do not change in I1/F1. |
| `examples/torrent_example_defects.md:222-298` and repro `NOTES.md` | Accurately record the current open defect and `1 0` behavior. | Do not close or rewrite them in F1; final status is closeout-only. F1 may add the confirmed `address_of.zig` and `indexed_base_address_of.zig` durable siblings. |

### 5. Coverage: fixtures and gates that could move

The following were run at baseline and are the focused non-regression set:

- D5 `repro/mi_matrix/slice_index_field_store_xmod/`: `-ffast` and `-fsafe`
  both print `9\n11\n22\nslice_index_field_store ok\n`.
- D5 `repro/mi_matrix/slice_index_field_store_oob_xmod/`: `-fsafe` traps with
  rc 133 and empty stdout.
- D7.3 `repro/mi_matrix/known_excluded/nested_agg_write_ok/main.zig`:
  `-ffast` and `-fsafe` print `77 88 77 88`.
- D7.3 positive siblings: pointer aggregate `7 8`; nested chain `5 6`; field
  array assignment `21 24`; field-from-field `11 14 21 24`; direct slice copy
  `21 22 23 24`; array-RHS slice copy `31 34`.
- D7.3 negative siblings: length mismatch, array elements, and mismatched array
  elements each reject with rc 2, `error[3000]`, and zero `.c` files.
- D18 `control_pointer.zig` remains `0 0`; the whole-struct initializer in
  `main.zig` remains valid. The local nested scratch shape is an additional
  focused check, not a new durable fixture requirement.
- New durable `indexed_base_address_of.zig` prints `11` with no
  incompatible-pointer warning; the old shape must move from `0` to `11`.
- `scripts/compiler/gate_compiler_defects.sh` and
  `scripts/compiler/gate_lower_depth.sh` are green at baseline. The latter's
  four programs × two modes supply the eight pins listed in §12 below.

Compile-only corpus classification cannot detect D18's lost store. Runtime
stdout and emitted-C inspection are mandatory.

### 6. Invariants

- C89 only; reuse `.addr_of_field`, `.assign_index`, and
  `load_index{decay=1}`. No new runtime support, C99 construct, heap allocation,
  public language rule, or emitter special case.
- The nested-field indexed store and address-of, and the recovered `*[N]T`
  indexed-base element address, must evaluate the original base and index once,
  address the original object, and preserve `-fsafe` checks through the shared
  `lowerIndexElemAddr`/`emitSafeCheckIndex` path.
- Existing single-field local/pointer array decay, D5 root-index checks, D7.3
  slice copy/reject behavior, and tuple handling remain unchanged;
  pointer-to-array row handling changes only for the approved recovered `*[N]T`
  element-address selection.
- Existing D5/D7.3 store/copy runtime results and emitted C stay byte-identical;
  the only intended movement is the previously broken indexed-base address-of
  shape (`0` → `11`). All eight dump pins, five runtime goldens, example matrix,
  stdlib, emit support, frozen-1124, and unrelated corpus classes stay
  unchanged.
- No seed rotation, rebaseline, public API change, or D16/D19/D20/D21 behavior
  change.

### 7. Couplings and duplicate-fix risk

D18 shares the D5 address-selection helpers and `lowerLValueAddr` with D5 and
D7.3. The coupling requires one narrow nested-field predicate and careful
preservation of the existing `hasIndex` branch. D7.3's slice-expression
assignment/copy logic is not the D18 root and must not be edited. D17/D24/D25
involve array value transport/materialization, not lvalue identity, and need no
duplicate D18 work.

The approved indexed-base address-of shape also touches the old D5 address arm:
`lowerIndexElemAddr` chooses `BIN_ADD` for a recovered pointer-to-array. F1 must
correct exactly that recovered `*[N]T` element-address selection to
`load_index{decay=1}` while preserving every existing D5/D7.3 store/copy arm.
This is the full approved scope. Any additional D5/D7.3 movement is a STOP for
separate investigation, not a silent extra fix.

### 8. Frozen fix strategy for F1

Only `sf/src/lower.zig` is needed for product code:

1. Add a helper alongside `d5BaseChainHasIndex` that recognizes a base chain
   containing **at least two `field_access` nodes**, traversing the same
   field/index/deref/paren chain and retaining the 64-node guard. Do not use
   “any field” as the predicate.
2. In `lowerAssignLValue`, take the existing declared-array address path when
   `d5BaseChainHasIndex(base)` **or** the new nested-field predicate is true.
   The existing `d5IndexAssignArrayType` check remains mandatory. A chain that
   already has an index keeps its current instructions and temp order.
3. In `lowerLValueAddr`, admit the same nested-field shape. Add an explicit
   `force_array_elem_addr` mode to `lowerIndexElemAddr`; pass it only for a
   nested-field chain with **no** index. Existing callers pass false. When set
   for the recovered `*[N]T` override, select `load_index{decay=1}` rather than
   `BIN_ADD`; retain the same index lowering and `emitSafeCheckIndex` call.
4. For the approved indexed-base address-of shape only, select
   `load_index{decay=1}` instead of the current `BIN_ADD` at
   `lower.zig:5877-5879` when all of these hold: `base_override != TEMP_NONE`;
   the override temp's type is pointer-to-array; and the base node resolves to
   the decayed element pointer (the current `use_li` test false case). This is
   the same element-address result as step 3. Leave the slice/many-pointer row
   `BIN_ADD` behavior untouched; this does not authorize any other D5
   address-of change. Existing D5/D7.3 store/copy shapes must emit
   byte-identical C.
5. Do not change `c89_emit.zig`: `emitBaseIdxAccess` already emits
   `(*base)[idx] = src` and `&(*base)[idx]` at `c89_emit.zig:239-242,258-270`.
6. Add `repro/compiler_defects/D18_nested_array_field_store/address_of.zig`
   using the confirmed `&s.exp.hold[i]` + `p.* = 0` shape. Change the D18 gate
   expectation to `0 0` and add the address-of run case with the same expected
   stdout. Also add
   `repro/compiler_defects/D18_nested_array_field_store/indexed_base_address_of.zig`
   for `&backing[i].peer_id[1]` with expected stdout `11` and no
   incompatible-pointer warning. Show all three RED before the lower change and
   GREEN after it.
7. Update only the two authorized tech-doc pages listed in §4. Do not close the
   ledger entry before closeout.

This is a nested-field extension plus one bounded element-address correction,
not a broad lvalue rewrite. It changes the first wrong decisions and leaves all
other D5/D7.3 routes byte-identical.

### 9. Battery forecast

Intended movement is limited to the off-corpus D18 durable store and new
address-of sibling (`1 0` → `0 0`) and the approved indexed-base address-of
shape (`0` → `11`, with no incompatible-pointer warning), with no by-value `Exp`
temporary in the reset/address path. The compiler fixed point moves normally
because `lower.zig` changes; F1 must record hop1/hop2/hop3 and require
hop2 == hop3.

No corpus classification, frozen-1124 entry, existing D5/D7.3 fixture, eight-pin
dump, stdlib/crosscheck, emit-support check, runtime golden, example matrix
result, or Windows import/ABI result is expected to move. Existing D5/D7.3
store/copy emitted C must remain byte-identical; only the previously broken
indexed-base address-of shape moves. The new durable fixtures are off-corpus and
do not change corpus totals. Any other class/pin/golden movement or any
additional D5/D7.3 C diff is STOP; no rebaseline is authorized.

### 10. Extra: is `d5BaseChainHasIndex` first wrong or downstream?

It is the first wrong **eligibility decision** at its two call sites, while the
helper's boolean answer itself is correct for the narrower D5 question. The
first wrong emitted state is the subsequent value base at
`lowerIndexElemAddr:5830` / `.load_field` at `:6432`. Fixing only that temporary
or its C spelling would treat the symptom.

### 11. Extra: does address-of need the same fix?

Yes. It has the same false gate and the same reproduced by-value temporary. It
also needs the explicit `load_index{decay=1}` selection described above; copying
only the store's gate change is insufficient. The working `&a.*[i]` control
proves the required mechanism and output. The approved indexed-base
`&backing[i].peer_id[1]` shape shares that same required selection and is
included in F1.

### 12. Extra: which D5/D7.3 fixtures and eight pins could move?

All existing D5/D7.3 fixtures enumerated in §5 could move if the predicate or
shared helper is broadened incorrectly; none may move under the frozen
strategy. The approved indexed-base address-of fixture is the sole intended
movement. The eight authoritative `-fsafe` / `-ffast` MD5 pins, all passing at
baseline and required to remain byte-identical, are:

| Program | `-fsafe` | `-ffast` |
|---|---|---|
| `mud_server` | `948f50001c6ee7ece790eb5c0355d77a` | `595002172e9ae517a5d0380f6748fa87` |
| `game_of_life` | `67faec5d617ad62f077f54642fdbd9a4` | `906dbec2ff71ea10b8429c2e3a55f8f8` |
| `lisp_interpreter_curr` | `080f1a36b27e38958ccec50de8d96bf9` | `8e80d33918b2e9304394caa906e5691c` |
| `json_parser` | `82a960f713d5fa81d3253bc877edbb82` | `c0192d5e73ef104fe425cf065cc0c6f0` |

### 13. Extra: broad address composition or field-chain extension?

The nested-field extension is sufficient. The declared array type is already
recoverable, `lowerLValueAddr` already composes field addresses, and the emitter
already supports the two required C89 forms. Broad always-by-address lowering
would alter working single-field/local/pointer shapes and is rejected.

## Closing verdict and frozen F1 contract

**Verdict: GO for F1** under the contract in §8 and the limits below.

- Fix only D18 nested-field `outer.inner.arr[i]` store/address composition and
  the approved recovered `*[N]T` indexed-base element-address selection.
- Use the narrow at-least-two-field helper plus `d5IndexAssignArrayType` for
  nested fields; add `force_array_elem_addr` only for a no-index nested-field
  chain.
- For the indexed base, select `load_index{decay=1}` only under the step-4
  conditions (`base_override != TEMP_NONE`, override pointer-to-array, base
  node decayed element pointer). Leave slice/many-pointer row `BIN_ADD`
  behavior untouched.
- Add durable `address_of.zig` (`0 0`) and `indexed_base_address_of.zig`
  (`11`, no incompatible-pointer warning).
- Existing D5/D7.3 store/copy emitted C, runtime results, eight pins, goldens,
  and corpus stay byte-identical; only the previously broken indexed-base
  address-of shape moves. Any additional D5/D7.3 movement is STOP.
- No emitter change, no rebaseline, no seed rotation, no public semantics
  change, and no broader D5 rewrite.
