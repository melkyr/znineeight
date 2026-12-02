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

## D17 + D25 — array-by-value transport

**Verdict: GO for F2, only under the frozen contract below.** D17 and D25 have
one C-value-transport root, but not one C signature shape. Optional payloads
already cross the function boundary inside a C struct and need structural
copies at wrap/unwrap. An eligible plain `[N]T` return additionally needs a
hidden result pointer at the Z98 C ABI; destination copy alone cannot transport
a C array out of a callee. One copy helper and one hidden-result ABI rule must
cover every eligible internal Z98 direct, indirect, and tail-call surface. A
patch only to the two observed D17 assignments is rejected.

The hidden-result ABI is deliberately bounded to **internal, non-extern,
non-export plain fixed-array** returns. Optional array returns stay
optional-struct-by-value and use only structural payload copies, not the hidden
result. A Task 2a export-boundary scan of `sf/src` and the corpus found no
exported or extern declaration whose return type is a fixed array, including
quoted-call-convention forms and alias/import return types. Exported array
returns would be a public C ABI decision and remain NO-GO for F2 without a
separate ruling; actual extern declarations stay on their existing ABI.

### Investigation baseline

- Worktree HEAD/BASE for I2: `6b863b9ee4cd3623547e5072f89c80971ed611d8`.
- Compiler: `/tmp/cdf_base/zig1_5_clean`, md5
  `a2fc81055dc1cb7a67099fe3934d22ee` (seed v153 fixed point).
- Commands ran from the worktree. Generated C, binaries, and all scratch Z98
  probes are under `/tmp/d17_d25_i2_6b863b9e/`; no durable fixture changed.
- `bash scripts/compiler/gate_compiler_defects.sh /tmp/cdf_base/zig1_5_clean`
  passed all current expectations, including D17 build failure containing
  `assignment to expression with array type` and D25 build failure containing
  `function returning an array`.

### 1. Shapes: failing inputs, controls, and adjacent variants

The durable inputs are
`repro/compiler_defects/D17_optional_array_return/main.zig` and
`repro/compiler_defects/D25_fixed_array_return/main.zig`. Both `--check -ffast`
and `-ffast --output-dir` return 0. The generated Linux builds then fail as
follows; the safe D17 run uses `-fsafe` and reaches the checked unwrap arm.

| Shape | Dump | Generated Linux build | Exact evidence |
|---|---:|---:|---|
| D17 `?[2][]const u8`, `-ffast` | 0 | fails at `zT_30.value = parts` and `parts = result.value` | `D17/main/main_9868F95F.c:82-84,118-123` |
| D17 `?[2][]const u8`, `-fsafe` | 0 | fails at wrap and checked unwrap | `D17/main_safe/main_9868F95F.c:116-118,155-161` |
| D25 `[3]MaterialAmt`, `-ffast` | 0 | header/definition return an array; `return out`; call assigns an array | `D25/main/main_D7A1C880.{h:10,c:3,55,76}` |
| D17 explicit out-param struct control | 0 | builds, runs `left right` | `D17/control/control_out_param_2E69051E.c:3,49-59,93` |
| D25 explicit `*[3]MaterialAmt` out-param control | 0 | builds, runs `2 6` | `D25/control/control_out_param_B01671B7.c:3,29-46,83-84` |
| Scratch direct `[2][2]i32` return | 0 | same D25 signature/return/call failures | `probes/nested/main_80243FFC.c:3,53,64` |
| Scratch optional `?[2][2]i32` return | 0 | same D17 wrap/unwrap failures | `probes/optional_nested/main_6C51A5FD.c:54-56,69-74` |
| Scratch `[2]u32` return after writes through `*volatile [2]u32` | 0 | volatile accesses are valid; only D25 transport fails | `probes/volatile/main_FCE73631.c:9,17,31-41,52` |
| Scratch indirect `fn() [2]i32` call | 0 | fn-pointer typedef, direct definition, and indirect assignment all reject | `probes/indirect/zig_special_types.h:724-727`; `main_57A79607.c:3,15,30` |
| Scratch cross-function tail return `return inner()` | 0 | callee/caller array signatures plus call+return reject | `probes/tail/main_BFC9352F.c:3,15,19-22,33` |
| `tests/analyzers/array_value_return_ok.zig` emitted directly | 0 | array signature/return/call reject; result storage exists despite discard | `probes/discard/array_value_return_ok_1B571294.c:3,23,28-30` |

D17's invalid wrap and unchecked/checked payload reads are:

```c
zT_30.has_value = 1;
zT_30.value = parts;
return zT_30;                 /* optional struct return itself is valid */

zT_7 = zF_82855986_splitOnce(zT_1, (unsigned char)(61));
result = zT_7;                /* optional struct assignment is valid */
parts = result.value;         /* invalid array assignment */
/* -fsafe emits the pal_trap guard immediately before the same invalid copy. */
```

D25 exposes the additional ABI boundary, not merely another assignment site:

```c
zT_502C632A_Arr_zT_7974CA2A_Mat zF_EAC2F6BC_costRow(void);
return out;
zT_1 = zF_EAC2F6BC_costRow();
```

The existing `.assign` path already performs the required destination copy
after that invalid call. For one-dimensional arrays of structs or slices it
uses C struct element assignment; for nested arrays it uses whole-storage byte
copies. D25 emits `row[_i] = zT_1[_i]` at `main_D7A1C880.c:77-82`, while the
nested probe emits `sizeof(got)` byte copies at `main_80243FFC.c:65-70`. The
implementation is `c89_emit.zig:7529-7549`, delegating to
`emitArrayCopyLoop`/`emitArrayByteCopyLoop` at `:5026-5065`. `.assign_field`
has the same whole-field byte-copy rule for matching array types at
`c89_emit.zig:350-384`; its zero-fill fallback is D24's separate problem.

The volatile probe is deliberate: `ArrayPayload` has only `{elem, length}`
(`type_registry.zig:92-94`), so a by-value array return has no volatile
qualifier. Volatile lives on pointer `Type.flags` (`:573-616`). The emitted
`volatile Arr* p` and `(*p)[i]` accesses at `main_FCE73631.c:31-40` prove the
adjacent qualifier surface. Existing `volatile_add_accept_xmod` and
`volatile_mmio_xmod` controls print `4 8` and `4660\n85`, respectively. F2 must
not cast a user volatile pointer to an unqualified byte pointer; the generated
hidden result pointer is instead an unqualified pointer to the caller's
ordinary array-result object.

### 2. First wrong state, with file:line evidence

**D17 — first wrong emitted state.** Sema and lowering preserve the correct
value model. `materializeInto` emits `.wrap_optional` at `lower.zig:8141-8156`;
this is valid backend-neutral IR, not an invalid C assignment. The optional
typedef from `emitOptionalType` at `c89_emit.zig:1974-1998` is also valid C: an
array may be a struct field. The first wrong C is the payload store in the
`.wrap_optional` arm at `c89_emit.zig:8736-8756`, specifically the unconditional
`result.value = src` spelling at `:8750-8756`. The same downstream spelling bug
exists independently in `.unwrap_optional` at `:9143-9156` and
`.unwrap_optional_checked` at `:9158-9173`. The call's optional struct
assignment is valid and needs no ABI change.

`.unwrap_optional_abi` at `c89_emit.zig:9175-9187` is not a third generic array
unwrap: it implements the raw-pointer optional C ABI as
`has_value ? value : NULL`. An optional array has no such raw-pointer C ABI. It
must remain excluded rather than acquire an array ternary or a hidden argument
on an extern declaration.

**D25 — first wrong emitted state.** `lowerFn` retains semantic `[N]T` in
`LirFunction.return_type` (`lower.zig:15292-15295`), and return lowering emits a
backend-neutral `.ret` at `:14405-14416`. These are correct. The first wrong C
contract is the array C return type written by both `emitFunctionSignature`
(`c89_emit.zig:2153-2182`, `ret_c` at `:2167`) and
`emitFunctionForwardDecl` (`:2186-2203`, `ret_c` at `:2187`). With that invalid
prototype in force, `.ret` writes plain `return val` at `:7673-7679`, and the
non-extern direct-call arm writes `result = fn(args)` at `:8589-8601`.

The shared contract also has currently unobserved-by-the-durable-repro but
mechanically identical surfaces: `emitFnPtrType` writes the array return into a
function-pointer typedef at `c89_emit.zig:1812-1845`; `.call` writes an indirect
array assignment at `:8419-8458`; `.tail_call` writes array assignment plus
return at `:8604-8647`; and `.ret_void` can synthesize and return an array temp
at `:7459-7475`. The scratch indirect and tail probes prove the first three are
reachable. Any F2 patch that omits them is not a shared transport fix.

There is no wrong semantic type, lvalue, or array materialization to repair in
`lower.zig`. Moreover, adding a hidden parameter to every lowered array-return
function would alter async frame parameter sets (`async_frame_layout.zig:576-638`)
before the async transform. The hidden result belongs in the final C ABI mapping,
where the actual transformed `LirFunction.return_type` is known.

### 3. Root versus symptom; rejected symptom patches

The root is the absence of one C89 array-value transport policy across optional
payload copies and function-return/call emission. Existing `.assign` proves the
copy policy; the explicit out-param controls prove the ABI mechanism. The bad
assignments and prototypes are different symptoms of not applying those two
mechanisms together.

Rejected alternatives:

1. **Per-surface emitter-only D17 patch.** Add loops only in `.wrap_optional`
   and `.unwrap_optional` (or only replace the two reported lines). This can
   repair the observed D17 fixture but leaves checked unwrap, D25's invalid
   prototype/return/call, indirect fn pointers, and tail calls broken. It fails
   the required shared transport and is explicitly rejected.
2. **Return-only or call-only D25 patch.** Changing `.ret` to a loop cannot make
   an array-returning C prototype valid and cannot move the value to the caller.
   Changing only `.call_direct` to a destination loop has no returned array
   object to copy and leaves `.call`, `.tail_call`, definitions, forward decls,
   and fn-pointer typedefs inconsistent. Also rejected.
3. **Array destination copy with no hidden result for plain returns.** Rejected
   as impossible at the C boundary. The caller already has destination storage,
   but the callee's local array lifetime ends on return; C supplies no array
   value object to assign into that storage. Optional returns differ because
   their containing struct is already a legal C return value.
4. **A second struct-wrapper ABI.** Wrapping every plain array return in a new
   synthesized C struct could be made legal, but it would require parallel
   wrapper types, wrapper temporaries, DCE handling, and a second transport
   contract beside the existing optional struct path. The existing out-param
   control demonstrates the simpler C89 mechanism. Rejected as unnecessary
   complexity, not as C-incorrect.
5. **Sema rejection of array returns.** Rejected by spec §3/§6.2. Current sema
   accepts the shape and the lifetime analyzer correctly treats it as a value
   copy. No language or analyzer contract change is authorized.
6. **`memcpy` or a new runtime helper.** Rejected as unnecessary dependency and
   byte-policy churn. Reuse the existing C89 loops and their scalar-element /
   nested-byte selection.

One helper can and must cover all **copies**: `.assign`, optional wrap, plain
and checked optional unwrap, and callee stores into a hidden array-result
destination. One helper alone cannot cover the **ABI**: a single shared
hidden-result predicate/call-shape rule must additionally coordinate function
definitions, forward declarations, fn-pointer typedefs, direct/indirect calls,
and tail calls. That is one transport design, not independent optional-only and
return-only fixes.

### 4. Doc truth and required post-fix edits

| Page | Current claim / truth gap | F2 disposition |
|---|---|---|
| `sf/docs/tech_docs/07_lir_lowering.md:291,856-879` | Correctly documents `materializeInto` as optional/error-union layering; it does not claim C assignability and has no plain-array C ABI rule. | **No F2 edit.** Lowering does not change: semantic `[N]T`, `.wrap_optional`, `.ret`, and call LIR stay as-is, and no async-visible LIR parameter is added. Array transport is selected only at C89 emission. |
| Same file `:818-846` | TCO section describes same-type cross-function `.tail_call` but not array-result forwarding. | **No F2 edit.** TCO and frame layout stay unchanged; the emitter maps an eligible same-type array tail onto the existing call plus the caller's hidden result destination. |
| `sf/docs/tech_docs/08_c89_emission.md:422,430` | Optional struct and array typedef models are accurate, including array-valued optional fields. | Keep; add that field presence does not make field assignment legal. |
| Same file `:435,499-516,861-864` | Fn-pointer, signature, and forward-declaration forms always use the semantic return type directly. | Document `void` + first hidden `Arr_* *` result parameter only for **internal, non-extern, non-export plain fixed-array** returns, consistently in all three plus definitions. Optional array returns keep their optional-struct-by-value signature and do not use the hidden result; actual extern declarations stay outside this mapping; exported array returns need a separate ABI ruling. |
| Same file `:582-648` | `.ret`, `.call`, `.call_direct`, `.tail_call`, `.wrap_optional`, `.unwrap_optional`, and `.unwrap_optional_checked` are documented as plain assignments. `.assign` omits the nested-array byte-copy distinction. `.ret_void` says aggregates are returned directly. | Replace with the shared copy/hidden-result rules, including checked-guard ordering, nested byte copies, tail forwarding, and zeroed hidden-result completion. Optional wrap/unwrap use the shared copy only and never the hidden result. Keep `.unwrap_optional_abi` pointer-only. |
| Same file `:1540-1558` | Correctly says volatile is a pointer qualifier and stdcall spelling is carried in signatures/typedefs. | No behavioral claim change; F2 must preserve both while adding the hidden first parameter only for eligible internal plain fixed-array returns. |
| `docs/reference/function_signatures_c89.md:29-38` | Falsely says array returns are strictly rejected by `TypeChecker`. Current sema and the analyzer fixture accept them. | Move **plain fixed-array** returns to supported structural transport for internal, non-extern, non-export Z98 functions; specify the hidden-result Z98 ABI and unchanged extern C ABI restrictions. Optional array returns remain optional-struct-by-value and do not use the hidden result; exported array returns are out of scope without a separate ruling. |
| `docs/reference/c89_emission.md:294-298` | Repeats the false strict-rejection claim. | Replace with the same C89 copy/hidden-result contract for eligible internal plain fixed-array returns; optional array returns stay optional-struct-by-value and use copy only; no array-returning C prototype and no plain array assignment; extern and exported declarations stay on their existing ABI. |
| `docs/reference/Language_Spec_Z98.md` | Describes array types and by-value semantics without requiring a rejection; current analyzer behavior agrees. | No edit: public semantics do not change. |
| `docs/sf/QUICK_REF.md`, `docs/sf/AGENTS.md` | No D17/D25 array-return ABI claim or affected current count. | No F2 edit. |
| `examples/torrent_example_defects.md:157-218,638-705` and repro `NOTES.md` | Accurately record the current open defects and out-param workarounds. | Do not close or rewrite in F2; final status belongs to closeout. |

### 5. Coverage: fixtures and gates that could move

Baseline evidence run in this investigation:

- D17/D25 durable failures and both out-param controls are recorded in §1.
- Task 2a export-boundary scan found zero exported or extern declarations whose
  return type is a fixed array across `sf`, `repro`, `repro_xmod`, `tests`,
  `test`, `examples`, `stdlib_test`, and `src`. The scan covered `export fn`,
  `extern fn`, and quoted-call-convention forms such as `extern "c" fn` and
  `extern "stdcall" fn`; alias and import return types were enumerated
  separately. See the Task 2a report for the exact commands.
- `stdlib_str_splitonce_xmod` builds and prints `str splitonce ok`.
- `array_of_struct_literal_xmod` prints `array of struct literal ok`;
  `array_value_copy` prints `11`; `multiarray_literal_init_xmod` and
  `multiarray_row_store_xmod` build/run with empty stdout and rc 0.
- `volatile_add_accept_xmod` prints `4 8`; `volatile_mmio_xmod` prints
  `4660\n85`.
- The full analyzer binary builds and finishes `Analyzer tests passed.`,
  including `fixture array_value_return_ok`. Direct emission of that same
  fixture currently fails only at the D25 C transport lines shown above.
- `gate_compiler_defects.sh` is green with current expected D17/D25 failures.

F2 focused tests must flip D17 to runtime stdout `left right` and D25 to `2 6`,
retain both out-param controls and `stdlib_str_splitonce_xmod`, rerun the full
analyzer binary, and build/run the emitted analyzer fixture. Equivalent scratch
probes in `/tmp/d17_d25_i2_6b863b9e/probes/` must then print `4` (direct and
optional nested), `23` (volatile), and `16` (indirect and tail). No new durable
fixture is authorized by I2.

`tests/analyzers/array_value_return_ok.zig` stays **byte-identical** for a
structural-only fix. It tests that by-value array return does not produce a
lifetime warning, not that arrays are rejected. Sema/lifetime inputs and
expectations do not change; only its previously invalid emitted C becomes
buildable.

Existing one-dimensional and nested `.assign` C must remain byte-identical when
factored through the shared helper. `array_of_slices_literal_xmod` is a global
literal-init defect, not a return/optional transport case; F2 does not change
its expected classification. Actual extern declarations (including optional
array returns), exported array-return functions, `.unwrap_optional_abi`,
error-union array payloads, and async `.store`/`.load` array transport are not
silently added to D17/D25 scope.

### 6. Invariants

- C89 only; no VLA, compound literal, heap allocation, new runtime support, or
  mandatory `memcpy`. Preserve the existing `_i` declarations, including the
  zero-length signed-index guard in `arrLoopDeclSigned`.
- An eligible **internal, non-extern, non-export plain fixed-array** Z98 return
  signature becomes `void` with a first hidden pointer to the exact array
  typedef. No array-returning C prototype and no plain array assignment may
  remain on covered internal direct/indirect/tail paths. Optional array returns
  remain optional-struct-by-value and do not use hidden results. Exported array
  returns would need a separate public C ABI ruling and are not made eligible
  here.
- The caller's array-result temp is real storage, including when ordinary DCE
  would consider the result dead or expression nesting would inline its def.
  Arguments and callee are evaluated exactly once; the hidden argument is an
  address of that storage, never a pointer to a callee local.
- Optional struct return/assignment remains unchanged. Optional array returns
  keep the optional struct by value and use only the shared payload copy, never
  a hidden result. `has_value = 1` stays before payload copy; checked unwrap
  keeps its trap before payload copy.
- One-dimensional arrays of scalars, structs, and slices use the existing
  element loop; any array whose element is itself an array uses the existing
  `sizeof(destination)` byte loop. Nested depth, padding, and zero length do
  not create a second policy.
- Generated hidden result pointers are unqualified pointers to ordinary result
  objects. Existing user `*volatile` accesses and qualifier-drop diagnostics
  remain unchanged; no volatile cast-away is introduced.
- Extern C declarations and the pointer-only optional ABI do not acquire hidden
  parameters. Existing Z98 stdcall convention spelling stays in the same
  position and the hidden result is first in the C parameter list.
- Non-array functions, optionals with non-array payloads, and all existing
  scalar/struct/slice return/call paths remain byte-identical. Existing
  `.assign` output is byte-identical after helper factoring.
- No semantic rejection, public API change, seed rotation, ledger closeout,
  corpus/golden/pin rebaseline, or D16/D18/D19/D20/D21/D22/D23/D24/D26/D28
  behavior change.

### 7. Couplings and duplicate-fix risk

D18 is original-object lvalue addressing; D24 is expected-type
materialization; D28 is zero-length const initialization. None supplies the
return/call transport and none should be patched again in F2. D22/D23 share
signature/call spelling only for convention and header handling; hidden-result
selection must not alter their predicates or extern declarations.

`lower.zig` is shared with async TCO and frame layout, but this investigation
shows no lowering edit is needed. In particular, do not add an async-visible
`LirParam`: that would change frame parameter sets before
`async_state_machine.zig` transforms the function. Apply the C ABI to the final
LIR return type instead. Suspended functions already have a separate result
pointer protocol (`async_state_machine.zig:1313-1329`); their `.store`/`.load`
array gaps are not D17/D25 evidence and are not silently included.

`emitFnPtrType`, `.call`, and `.tail_call` were absent from the two durable
fixtures but are mandatory to avoid a duplicate follow-up fix. Likewise both
plain and checked optional unwrap must call the same copy helper. The extern
`call_direct` optional/error-union wrapping block at `c89_emit.zig:8496-8588`
uses a different raw C ABI and must not be mistaken for the internal D17 path.

### 8. Frozen fix strategy for F2

Product-code scope is **`sf/src/c89_emit.zig` only**. Task 9 anticipated a
`lower.zig` edit, but the evidence shows it would be unnecessary and potentially
harmful to async frame layout. Semantic `[N]T`, `.wrap_optional`, `.ret`, and
call LIR are already correct, and async frame parameter sets are fixed before
the async transform. F2 must not make a cosmetic lowering edit and must not add
an async-visible `LirParam`; the frozen contract narrows that anticipated file
list without changing the plan's shared-transport requirement.

The Task 2a export-boundary scan found no exported or extern declaration whose
return type is a fixed array, so this emitter-only transport does not alter any
public C ABI. Hidden-result eligibility is **internal, non-extern, non-export
plain fixed-array returns only**. Optional array returns remain
optional-struct-by-value and use copy only.

1. Add one array-copy dispatcher beside `emitArrayCopyLoop` and
   `emitArrayByteCopyLoop`. Given the array `TypeId`, destination spelling, and
   source spelling, it selects the existing scalar-element loop unless the
   element kind is `array_type`, in which case it selects the existing
   destination-sized byte loop. Route `.assign` through it without changing its
   emitted bytes. Do not create separate optional and return copy loops.
2. Add one hidden-result predicate for an in-scope Z98 function whose semantic
   return kind is **plain `array_type`** (not optional, error union, or extern).
   Task 2a proves no exported array-return function exists, so every in-scope
   array-return function type and call is treated as hidden-result; no call-site
   export check is needed. `CallDirectData`, `TailCallData`, and `emitFnPtrType`
   have no export bit, and F2 must not require one. Actual extern declarations
   stay on their existing ABI.
3. In `emitFunctionSignature`, `emitFunctionForwardDecl`, and `emitFnPtrType`,
   emit C `void` plus a first `Arr_* *zT_array_result` parameter for eligible
   internal plain fixed-array returns, followed by all user parameters and the
   existing variadic / calling-convention forms. Keep ordinary return forms
   byte-identical. Optional array returns keep the optional-struct-by-value
   signature and use no hidden result. Ensure the fn-pointer type and the
   function definition agree.
4. In `.ret` for an eligible internal plain fixed-array current function, call
   the shared copy dispatcher with destination `(*zT_array_result)` and the
   return temp as source, then emit `return;`. In array `.ret_void`, zero a
   local array temp, copy it to the hidden destination with the same dispatcher,
   and return. Optional structs and all non-array returns keep `return value`;
   optional array returns never use the hidden destination.
5. In `.call_direct` and indirect `.call`, bypass `result = fn(...)` for eligible
   internal plain fixed-array returns and emit `fn(&result, user_args...);`.
   Handle this case before a dead-result `(void)fn(...)` shortcut and retain the
   result declaration even if DCE or expression nesting otherwise suppresses
   it. Use `resolveTempName` for the address, not an inlined value expression.
   No call-site export check is used; the proven boundary means this path cannot
   target an exported array-return function. Actual extern calls keep their
   existing ABI.
6. In same-type array `.tail_call`, pass the current function's
   `zT_array_result` to the callee and emit `return;`; do not assign or return
   `tc.result`. Self-recursion needs no new LIR param or rebind: the existing
   final `.ret` writes the current hidden destination. Indirect tails already
   fail the existing same-type guard and need no new optimization.
7. In `.wrap_optional`, when the optional payload kind is `array_type`, keep
   `has_value = 1` and call the shared dispatcher for `result.value`. In both
   `.unwrap_optional` and `.unwrap_optional_checked`, use the same dispatcher
   for the array destination; preserve the checked trap first. Optional array
   returns stay optional-struct-by-value and never use the hidden result. Do not
   modify `emitOptionalType`, `materializeInto`, or `.unwrap_optional_abi`.
8. Set gate D17/D25 to fixed runtime expectations and run every focused control
   and scratch probe in §5. Check emitted C text to prove no covered internal C
   function or fn-pointer typedef returns an array and no covered array
   wrap/unwrap, return, or call uses plain assignment. Then run the complete
   Common Battery Gate. Update exactly the three documentation pages listed in
   §4 and recapped below: `sf/docs/tech_docs/08_c89_emission.md`,
   `docs/reference/c89_emission.md`, and
   `docs/reference/function_signatures_c89.md`. `07_lir_lowering.md` gets no F2
   edit because lowering stays unchanged.

This is one C89 transport with one copy policy and one hidden-result ABI rule,
not separate D17 and D25 emitter special cases.

### 9. Battery forecast

Intended behavior movement is limited to off-corpus D17/D25 and newly exercised
array-return variants. No `sf/src` function currently returns a fixed array and
no shipped `?[N]T` return exists, so no current corpus class, frozen-1124 entry,
stdlib result, runtime golden, example-matrix entry, or eight-pin dump should
move. The analyzer fixture remains source- and diagnostic-identical; only its
optional direct C emission check becomes buildable. The Task 2a export-boundary
scan found no exported or extern array-return declaration, so no public C ABI,
Windows import, or external caller contract should move.

Factoring `.assign` must produce byte-identical C for all existing users. Any
movement in `array_of_slices_literal_xmod`, error-union array payloads, extern
optional-array calls, async frame sizes, D5/D7.3/D18 stores, D24/D28 behavior,
or unrelated signatures/calls is STOP, not a rebaseline. All non-array C stays
byte-identical; only previously invalid array transport receives new C forms.

Because `c89_emit.zig` changes, F2 records hop1/hop2/hop3 and requires
hop2 == hop3. It runs the focused checks in §5, strict C89 and emit-support
checks, the eight dump pins, corpus/frozen-1124 comparison, stdlib/crosscheck,
all compiler gates, five runtime goldens, example matrix, and the Win32/Win9x
paths required by the Common Battery Gate. Any additional emitted-C, pin,
golden, import, or runtime movement is STOP.

### Extra I2 answers

- **One helper for optional payload and return/call assignment?** Yes for every
  copy, including checked unwrap and hidden-result return stores. A companion
  shared hidden-result ABI rule is still mandatory; a copy helper alone cannot
  repair a C signature.
- **Hidden result or destination copy only?** Optional payload transport needs
  only destination copies because the optional struct is already returned by
  value. An eligible internal plain `[N]T` return requires the hidden
  result/out-param; destination-only is insufficient across the callee/caller
  boundary. Extern and exported array returns are not made eligible.
- **Arrays of structs/slices, nested arrays, volatile?** Structs and slices use
  the existing element-assignment loop; nested arrays use the existing byte
  loop. Volatile is pointer-qualified, not array-value-qualified; preserve user
  volatile accesses and never cast them away for the generated hidden pointer.
- **Analyzer fixture change?** None. Keep
  `tests/analyzers/array_value_return_ok.zig` and its no-warning expectation
  unchanged.
- **Rejected per-surface patch?** Optional-only loops (and equally return-only
  or direct-call-only loops) are rejected because they leave the shared ABI,
  checked unwrap, fn pointers, and tail calls broken.

## Closing verdict and frozen F2 contract

**Verdict: GO for F2** under the contract in §8 and the limits below. The GO is
conditioned on the proven export boundary: if any exported array-return function
appears, F2 becomes **NO-GO** until a separate public C ABI ruling exists.

- Change only `sf/src/c89_emit.zig` for product code; keep `lower.zig`, sema,
  LIR layouts, async frame parameter sets, and analyzer fixtures unchanged.
- Use one existing-policy array-copy dispatcher for `.assign`, optional array
  wrap, plain/checked unwrap, and hidden-result return stores. Preserve scalar
  element copies for one-dimensional arrays and byte copies for nested arrays.
- Use one hidden-result ABI rule for every eligible **internal, non-extern,
  non-export plain fixed-array** return: `void` plus first
  `Arr_* *zT_array_result`, consistently in definitions, forward declarations,
  fn-pointer typedefs, direct/indirect calls, and tail calls. Because no
  exported array-return function exists, all in-scope array-return types/calls
  are treated as hidden-result and no call-site export bit is required. Caller
  result storage always exists; callee locals never escape.
- Optional structs continue to return/assign normally. Optional array returns
  remain optional-struct-by-value and use copy only, with no hidden result.
  `.unwrap_optional_abi`, actual extern C declarations, and exported functions
  stay pointer/extern-only and gain no hidden parameter. Error-union array
  payloads and async `.store`/`.load` transport remain out of scope. Existing
  calling conventions and volatile qualifiers are preserved.
- D17 prints `left right`; D25 prints `2 6`; out-param controls, splitOnce,
  analyzer diagnostics, and existing array-copy/volatile controls stay green.
  Nested, volatile, indirect, tail, and discarded-result scratch shapes build
  and produce the values in §5. Existing non-array and `.assign` C is byte-
  identical.
- Update exactly `sf/docs/tech_docs/08_c89_emission.md`,
  `docs/reference/c89_emission.md`, and
  `docs/reference/function_signatures_c89.md`. `07_lir_lowering.md` gets no F2
  edit because lowering does not change. Flip only D17/D25 gate expectations.
  Do not close the ledger before closeout.
- Run the full Common Battery Gate. Only off-corpus D17/D25 behavior moves; all
  corpus classes, frozen anchors, eight pins, stdlib results, goldens, example
  outputs, and Windows import contracts remain unchanged. Any other movement is
  STOP. No seed rotation, rebaseline, public semantics change, per-surface copy
  loops, or new runtime dependency is authorized.

## D24 — untyped nested array field literals

**Verdict: GO for F3, only under the frozen contract below.** The durable
failure has two semantic expected-type holes and no lowering or emitter root.
The tuple resolver neither derives an element expectation from a known array
expectation nor applies the declared array type at a struct-field boundary.
The existing module D12 bridge repairs the root type only for module vars; the
older local rule repairs only the root and is not recursive. The fix must
complete those semantic rules. Once the resolved type is the declared array,
the existing lowering materializes every row and the existing emitter copies
it. An emitter-only zero-fill patch is rejected.

### Investigation baseline

- Worktree HEAD/BASE for I3: `078ebc1125f3d8ee2a8907af6e526e196fd46d09`.
- Compiler: `/tmp/cdf_base/zig1_5_clean`, md5
  `a2fc81055dc1cb7a67099fe3934d22ee` (seed v153 fixed point).
- Commands ran from the worktree with `-I sf/src`. Generated C, binaries,
  scratch sources, and logs are under `/tmp/d24_i3_078ebc11/`; no durable
  fixture or product source changed.
- `bash scripts/compiler/gate_compiler_defects.sh /tmp/cdf_base/zig1_5_clean`
  passed all current expectations, including D24 dump rc 0 followed by a C
  build failure containing `incompatible types`.

### 1. Shapes: failing input, typed controls, and adjacent variants

The durable inputs are
`repro/compiler_defects/D24_untyped_nested_array_literal/main.zig` and
`control_typed.zig`. Their only semantic difference is the field literal:
untyped `.cost = .{ slot(2, 3), NONE_SLOT, NONE_SLOT }` versus typed
`.cost = [3]CostSlot{ slot(2, 3), NONE_SLOT, NONE_SLOT }`. Both `--check
-ffast` runs return 0 and both dumps return 0. The untyped C build fails;
the typed build prints `3`.

The untyped module initializer at
`/tmp/d24_i3_078ebc11/main/main_7C17ADBB.c:48-85` proves value construction
followed by data loss:

```c
zT_00790750_Tup_564 zT_4;
zT_11 = zF_70954771_slot((int)((int)zT_7), (int)((int)zT_9));
zT_4._0 = zT_11;
zT_4._1 = zG_B74E5340_NONE_SLOT;
zT_4._2 = zG_B74E5340_NONE_SLOT;
(void)zT_1.cost;
while (_j < 3) {
    zT_1.cost[_j] = 0;
    _j++;
}
```

GCC rejects line 72 with `incompatible types when assigning to type
'zT_5F22A424_CostSlot' from type 'int'`. The typed control instead declares an
array temp at `control_typed_3A7D5F0C.c:54`, writes all three elements at
`:67-73`, and byte-copies it into `zT_1.cost` at `:74-81`. It builds and prints
`3`. Thus the required array materialization/copy mechanism already exists.

Scratch probes isolate scope, runtime materialization, nesting, and element
kinds:

| Shape | Baseline result | Evidence / meaning |
|---|---|---|
| Module runtime scalar field `.xs = .{ one(), 2, 3 }` | builds, prints `0 0 0`, required `1 2 3` | `out/module_scalar_field_call_untyped/module_scalar_field_call_untyped_9B970BD2.c:47-69`; silent-drop twin of D24 |
| Local scalar field `.xs = .{ 1, 2, 3 }` | builds, prints `0 0 0` | `out/local_scalar_field_untyped/local_scalar_field_untyped_5209BC6E.c:19-33` |
| Module comptime scalar field, untyped and typed | both print `1 2 3` | untyped is static `const ... = { { 1, 2, 3 } }` at `module_scalar_field_untyped_3534269D.c:2`; const-init is a separate working path |
| Module direct `[3]u32 = .{1,2,3}` | `1 42 3` | existing `module_untyped_array_init_ok_xmod` |
| Local direct `[3]u32 = .{1,2,3}` | `1 42 3` | `local_array_untyped.zig`; root-only local rewrite handles 1-D |
| Module direct `[2]Pair = .{ Pair{...}, Pair{...} }` | `1 2 3 9` | existing `sibling_struct_array_untyped.zig` |
| Module direct `[2][3]u8 = .{ .{...}, .{...} }` | `1 2 3 4 5 9` | existing `sibling_2d_untyped.zig`; recursive D12 writes row array types and byte copies |
| Local direct `[2][3]u8 = .{ .{...}, .{...} }` | C build fails: two `assignment to expression with array type` | `local_array_nested2d_untyped_47B974E6.c:29-50`; local root-only rewrite leaves tuple rows |
| Module direct `[2]Pair = .{ .{...}, .{...} }` | C build fails: undeclared `zT_1`/`zT_5` | `module_array_anonymous_untyped_F8C09785.c:32-47`; missing element expectation |
| Local direct anonymous-struct rows | warning tuple→array, then undeclared temps | same missing element expectation; no expected `Pair` reaches the anonymous struct |
| Module/local struct field with anonymous-struct rows | C build fails: void tuple fields, undeclared temps, and/or scalar zero | same root at the field boundary; not fixed by a root-only post-pass alone |
| Field `[2][]const u8` from `text(...)` calls, typed | `alpha|beta` | `module_field_slices_call_typed_B2C87364.c:55-77`; exact slice elements and array copy already work |
| Same exact-slice field, untyped, module or local | C build fails on scalar zero to slice | same D24 root, not a string coercion problem |
| `[2][]const u8{ "alpha", "beta" }`, typed direct or typed field | C build fails: `unsigned char *` to slice | independent missing string→slice element coercion; typed array syntax does not fix it |
| Existing `array_of_slices_literal_xmod` | remains a C build failure at pointer-to-slice assignments | `array_of_slices_literal_xmod/main_3F2C7C11.c:29-47`; F3 must not silently reclassify it |
| Existing `array_of_struct_literal_xmod` | `array of struct literal ok` | typed outer array propagates the expected element type correctly |
| Existing `stdlib_const_field_decay_ok_xmod` | expected `cfd=1 3 2 3 2 3 1 3 1 4 6 5 4 2 3` | named-array field controls stay green; pre-existing warnings also remain |
| `multiarray_literal_init_xmod`, `multiarray_row_store_xmod` | both build/run rc 0, empty stdout | typed nested-array controls |
| `stdlib_tuple_model_ok_xmod` | expected `tp=12/20 ... nn=2` | ordinary tuple model remains green |

The module comptime scalar result bounds the ledger wording: not every untyped
field literal is currently zero-filled. A fully comptime-evaluable module
constant can be emitted correctly as static C. The defect is the semantic /
runtime lowering path exercised by D24, helper calls, and locals.

### 2. First wrong state, with file:line evidence

**D24's first wrong persistent semantic state is the tuple-typed field
initializer left after `semanticAnalyzerInitStructFields` returns.**
`semanticAnalyzerInitStructFields` correctly retrieves the declared field type
and pushes it at `sf/src/semantic_analyzer.zig:4640-4642`. However,
`semanticAnalyzerResolveTupleLiteral` at `:7573-7668` never reads the expected
type stack. It resolves each child at `:7595-7598`, creates a tuple at
`:7663-7668`, and the generic tail publishes that type at `:6048`. After the
expected-type pop, the field site immediately coerces at `:4643-4644`; unlike
module/local declarations, it never invokes the D12 array-type bridge. The
wrong RTT entry therefore survives into lowering.

For D24's already-typed `CostSlot` elements, tuple→array assignability itself
succeeds (`type_registry.zig:2153-2163`), while `classifyCoercion` has no
tuple→array operation and returns `none` (`coercion.zig:174-177,203-224`).
Consequently no coercion entry repairs the type later. This is why the module
D12 rule is conditioned on no recorded coercion and why the same boundary is
needed at field init.

There is an earlier, adjacent first wrong state for anonymous struct elements:
the tuple loop resolves a child with the whole array still on the expected
stack (`semantic_analyzer.zig:7595-7598`) instead of the array's element type.
An anonymous `Pair{...}` shorthand therefore sees the array as its candidate
target in `semanticAnalyzerResolveStructInit` (`:4682-4694`) and falls through
at `:4695-4709` rather than resolving as `Pair`. The undeclared-temp/void-field
C is downstream. A root-only call to the D12 helper cannot repair this child
state; expected-element propagation is also required.

The first wrong IR follows directly from the wrong RTT entry.
`lowerTupleLiteralStep` reads it at `sf/src/lower.zig:4601-4605`: an array RTT
selects `lowerArrayElemLoop` and per-element `.assign_index` at `:4606-4611`,
whereas D24's tuple RTT selects the tuple temp at `:4618-4622` and tuple-field
writes at `:4552-4581`. `lowerStructInitFieldPost` then emits `.assign_field`
at `:4342-4353`. Lowering has both required paths; it simply receives the
wrong type. The legacy recursive tuple branch at `:12455-12503` has the same
array/tuple split and needs no parallel fix.

The first wrong C is downstream in `emitFieldAssign`. The array-field facts
are recognized at `sf/src/c89_emit.zig:350-368`, but the source temp is a
tuple, not the same array type. The same-array byte copy at `:369-384` is
therefore skipped and the residual scalar zero-fill at `:385-396` runs. This
faithfully exposes the semantic mismatch; it is not the first wrong state.

### 3. Root versus symptom; rejected symptom patches

The typed durable control is the controlling experiment: identical values,
helper call, named constant, struct shape, lowering, and emitter produce an
array temp, three element stores, and a same-array byte copy solely when sema
records the array type. The proposed semantic repair changes the input to
that already-working path before LIR exists.

Rejected alternatives:

1. **Make the zero-fill valid C.** Replacing the scalar zero with a typed
   zero/memset would turn the current struct-element compile error into a
   silently zeroed table. It does not restore `slot(...)` or `NONE_SLOT`, and
   is therefore tech debt that hides the defect rather than a fix.
2. **Copy or reinterpret the tuple temp in `emitFieldAssign`.** The emitter
   would have to rediscover the declared element type, map tuple fields to
   array indices, recurse through nested arrays, and reproduce expected-type
   handling for anonymous aggregates. Tuple C layout is not an array-layout
   license, and slice/string coercions cannot be inferred from bytes. This
   duplicates sema/lowering at the last pass and leaves local nested-array
   and anonymous-element roots intact.
3. **Special-case tuple-to-array conversion in `lowerTupleLiteralLoop`.**
   That loop is the tuple-type consumer, not the array-type consumer. A
   lowering-only patch would either duplicate the existing
   `lowerArrayElemLoop` or guess the declared type after sema failed to record
   it. It cannot repair anonymous children already typed `void`.
4. **Only call `semanticAnalyzerTypeArrayLiteralTree` at the field site.**
   This is sufficient for D24's already-typed elements, scalar rows, and exact
   slice values, but insufficient for anonymous struct children. The helper
   rewrites RTT entries after child resolution; it does not re-resolve them.
5. **Only propagate the element expectation in the tuple resolver.** This
   repairs anonymous children but leaves D24's root RTT as a tuple, so the
   tuple temp and zero fallback remain. The root bridge at the field and the
   recursive local rule are also required.
6. **Add string→slice element coercions as part of F3.** Rejected as a
   separate defect expansion. The typed `[2][]const u8{"alpha","beta"}`
   control fails too, proving that this gap is independent of the untyped D24
   root. F3 adds no new coercion and requires `array_of_slices_literal_xmod`
   to keep its current FAIL classification.
7. **Reject the untyped form.** Rejected. Sema already has the declared type,
   tuple→array assignability, and a working typed lowering path. Rejecting a
   valid shape would be an unnecessary public-language regression.

### 4. Doc truth and required post-fix edits

| Page | Current claim / truth gap | F3 disposition |
|---|---|---|
| `sf/docs/tech_docs/05_semantic_analysis.md:230-242` | Expected-type consumers are listed, but there is no rule for deriving an array-element expectation inside an untyped tuple. | Document known-array expectation → element expectation per tuple child, with no change to ordinary inferred tuple typing. |
| Same file `:610-616` | Struct init says only push/resolve/coerce; it omits the missing post-resolution declared-array bridge. | Document the D12 tree rewrite at struct-field init after child resolution and before lowering, including why coercion classification alone is insufficient. |
| Same file `:642-648` | Local var resolution omits the current root-only RTT rewrite at `semantic_analyzer.zig:7050-7053` and does not disclose its non-recursive 2-D failure. | Document replacement of the array root-only write with the recursive D12 helper; non-array and recorded-coercion behavior stays unchanged. |
| Same file `:785-795` | Tuple resolution is documented as by-value; typed array init correctly documents expected-element propagation. The contrast explains both D24 and the anonymous-child failure, but the tuple half is incomplete. | Add the known-array tuple-child rule and distinguish it from the typed `array_init` path. Keep tuple fixpoint/idempotence rules. |
| `sf/docs/tech_docs/07_lir_lowering.md:482-488` | Array and tuple materialization rules are accurate; “annotated tuple” does not enumerate the semantic module/local/field routes that produce an array RTT. | Clarify the semantic precondition and existing array-arm behavior. **No lowering code edit.** |
| `sf/docs/tech_docs/08_c89_emission.md:598-600` | `.assign_field` is reduced to scalar `base.field = src`; the same-array byte copy and residual zero-fill are absent. | Document exact same-array copy versus mismatch fallback, and state that valid untyped declared-array field literals no longer use the fallback. **No emitter code edit.** |
| `docs/reference/c89_emission.md:49-53` | General assignment-decomposition strategy is correct but does not define semantic expected typing. | No F3 edit: F3 brings this case onto the documented strategy; public C89 strategy does not change. |
| Same file `:149-155` | Positional global initializers describe static const-init, not D24's runtime `__module_init` path. | No F3 edit. The working static module control explains why this page is not the runtime contract. |
| `docs/reference/Language_Spec_Z98.md:59-62` | Tuple inference/coercion rules do not require the D24 defect or a new rejection. | No edit: this is a compiler defect repair, not a public language change. String-slice element coercion is not broadened. |
| `docs/sf/QUICK_REF.md`, `docs/sf/AGENTS.md` | No D24 expected-type rule or affected current count. | No F3 edit. |
| `examples/torrent_example_defects.md:540-612` | The exact D24 symptom/workaround is accurate. The broad claim that any untyped form gets invalid C/zero rows is too broad for fully comptime module constants. | Keep the entry open and unchanged in F3; closeout must narrow that wording while recording the fix. |
| `repro/mi_matrix/EXPECTED_FAIL.md:1103-1109` and `stdlib_const_field_decay_ok_xmod/main.zig:20-23` | Historical FX11 residual comments identify the same inline-field gap; after F3 they are historical, not a remaining compiler contract. | Do not edit durable fixtures or historical EXPECTED_FAIL text in F3. Keep the named-`garr` controls as non-regression tests; closeout records D24 resolution separately. |
| `array_of_slices_literal_xmod` comments / EXPECTED_FAIL history | They record an array-of-slices C failure; the exact current GCC wording is pointer→slice incompatibility, while some old text says whole-array assignment. | No rebaseline or fixture edit. Preserve the FAIL class and investigate diagnostic wording only if a later task owns that separate coercion defect. |

### 5. Coverage: fixtures and gates that could move

The focused defect gate and every runtime result above were run at baseline.
F3 must first flip only the D24 gate row from `build_fail|incompatible types`
to `run|3` and watch it fail on the unfixed compiler. The existing
`control_typed.zig` must also continue to print `3`.

The focused non-regression/adjacent set is:

- `module_untyped_array_init_ok_xmod` → `1 42 3`;
  `sibling_struct_array_untyped.zig` → `1 2 3 9`;
  `sibling_2d_untyped.zig` → `1 2 3 4 5 9`.
- `array_of_struct_literal_xmod` → `array of struct literal ok`;
  `multiarray_literal_init_xmod` and `multiarray_row_store_xmod` → rc 0 with
  empty stdout.
- `array_of_slices_literal_xmod` stays FAIL with pointer→slice assignment
  errors; it must not become an unreviewed GREEN mover.
- `stdlib_const_field_decay_ok_xmod` keeps its exact `cfd=...` stdout;
  `stdlib_const_decay_ok_xmod`, `const_decay_reject_xmod`, and
  `const_field_decay_reject_xmod` preserve their const/qualifier outcomes.
- `stdlib_tuple_model_ok_xmod` keeps its exact stdout;
  `stdlib_print_tuple_var_ok_xmod`, `stdlib_print_tuple_fwd_ok_xmod`,
  `tuple_model_reject_xmod`, `tuple_elem_type_reject_xmod`, and
  `w3000fp_tuple_array_xmod` preserve ordinary tuple and mismatch behavior.
- The scratch local 1-D array remains `1 42 3`; local 2-D changes from C build
  failure to `1 9`; direct and field anonymous-struct probes change from C
  build failure to `5`; exact-slice untyped fields change to `alpha|beta`;
  module/local runtime scalar fields change to `1 2 3`.
- Typed and fully comptime module controls must emit byte-identical C. The
  typed string-slice direct/field probes remain failures, proving F3 did not
  smuggle in a separate coercion change.

No durable fixture addition or edit is authorized by I3. F3 reruns the scratch
sources recorded under `/tmp/d24_i3_078ebc11/scratch/` or recreates those exact
shapes in scratch. Durable regression coverage is the existing D24 pair plus
the existing fixtures above and the focused gate.

### 6. Invariants

- C89 only; no compound literal, VLA, `memcpy` dependency, runtime helper,
  public ABI change, or new LIR instruction.
- A valid untyped literal under a declared `[N]T` expectation resolves its
  children with the declared element expectation and reaches lowering with
  the declared array RTT at every nested array level. Ordinary tuples and
  non-array expected types keep their current typing and C bytes.
- F3 adds no new coercions. Existing tuple→array assignability, arity checks,
  qualifier gates, integer materialization, and exact-slice values retain
  their current rules. String-literal→slice array-element coercion remains a
  separate pre-existing gap, including in typed syntax.
- Existing lowering evaluates each element once in source order, emits
  `.assign_index`, and `.assign_field` copies the complete array. No scalar
  zero-fill of D24's struct array may remain in module init.
- Typed controls, fully comptime static initializers, named-array field
  initializers, unrelated tuples, and all currently valid emitted C stay
  byte-identical. Existing pins, runtime goldens, examples, and Windows ABI /
  imports do not move.
- No seed rotation, corpus/frozen-anchor/pin/golden rebaseline, durable fixture
  edit, ledger closeout, or change to D17/D18/D22/D23/D25/D26/D28 behavior.

### 7. Couplings and duplicate-fix risk

The direct coupling is D12, not a new array transport. Module vars already
call the recursive helper; local vars have an older root-only rule; fields
have neither. F3 must complete those three semantic sites once rather than
invent a field-only lowering conversion.

`lowerArrayElemLoop` and `emitFieldAssign` are shared with typed arrays,
multiarrays, exact slices, and const-field tests. The investigation shows no
change is needed in either, which avoids duplicate D17/D25 array transport
work. D17/D25 concerns value transport across optional/function boundaries;
D18 concerns lvalue identity; D28 concerns zero-length const-init. None is a
D24 fix site.

The tuple resolver is shared with print tuples, named tuples, and global
fixpoint resolution. The new child expectation must activate only for a known
array expectation and must not bypass the existing tuple construction /
recorded-type idempotence logic. Anonymous struct elements are in scope because
they exercise that exact missing child expectation. String-slice coercion is
out of scope because typed array init independently fails and changing it
would move a declared corpus FAIL without authorization.

### 8. Frozen fix strategy for F3

Product-code scope is **`sf/src/semantic_analyzer.zig` only**. No
`sf/src/lower.zig` or `sf/src/c89_emit.zig` edit is needed or authorized by
this investigation.

1. In `semanticAnalyzerResolveTupleLiteral`, before the element loop, detect a
   known expected `array_type` and derive its element type. Around each
   existing `semanticAnalyzerResolveExpr(elem_idx)` call, push/pop that element
   expectation. Keep the existing tuple scratch list, forward-global fixpoint,
   integer/type-value handling, tuple construction, and recorded-type
   idempotence. Do not return the array directly and do not add a coercion.
2. In `semanticAnalyzerInitStructFields`, after resolving/popping the field
   initializer and before its existing coercion tail, mirror the module D12
   rule: when the declared field is an array and the initializer has no
   recorded coercion, call `semanticAnalyzerTypeArrayLiteralTree` on the field
   initializer with the declared field type. The helper already no-ops for a
   non-array/non-tuple and recursively types nested array rows.
3. In the local var-decl tail at current `:7050-7053`, preserve the existing
   no-coercion/non-array behavior but use `semanticAnalyzerTypeArrayLiteralTree`
   for a declared array instead of only writing the root RTT. Keep the existing
   module-var call at `:7930-7941` unchanged. Correct the stale local-rule line
   reference in the adjacent comment while editing that code.
4. Do not add per-element `tryRecordCoercion`, string→slice conversion, semantic
   rejection, lowering conversion, emitter fallback change, or a second copy
   loop. Existing `lowerArrayElemLoop` and same-array `.assign_field` emission
   are the entire materialization mechanism.
5. Flip only D24's focused gate expectation to `run|3`. Run D24 and its typed
   control, every existing control in §5, and every scratch shape there. Check
   module-init C for an array temp and element stores plus same-array copy, and
   for absence of the old tuple discard/scalar zero-fill. Require typed and
   fully comptime controls to remain byte-identical and
   `array_of_slices_literal_xmod` to remain FAIL.
6. Update exactly the three authorized tech-doc pages in §4:
   `05_semantic_analysis.md`, `07_lir_lowering.md`, and
   `08_c89_emission.md`. The latter two document unchanged lowering/emission;
   they are not product-code changes. Do not edit the durable repro, defect
   ledger, historical EXPECTED_FAIL, counts, or seed in F3.

This repairs the semantic state before lowering and reuses the typed control's
proven path. It is not an emitter materialization workaround.

### 9. Battery forecast

Intended movement is the off-corpus D24 case (C build failure → runtime `3`)
and the previously invalid/silent scratch shapes listed in §5. No existing
corpus directory, frozen-1124 entry, stdlib classification, eight-pin dump,
runtime golden, example-matrix result, emit-support result, Windows import,
or C ABI is expected to move. In particular,
`array_of_slices_literal_xmod` must remain FAIL and all currently valid typed,
comptime, tuple, multiarray, and const-field C must remain byte-identical.

Because `semantic_analyzer.zig` changes, F3 records hop1/hop2/hop3 and requires
hop2 == hop3. It then runs the complete Common Battery Gate: focused defects,
full corpus and frozen comparison, eight pins, stdlib/crosscheck, emit support,
all compiler gates, closeout/goldens/example matrix, and the applicable Windows
checks. Any additional class, diagnostic, emitted-C, pin, golden, import, or
runtime movement is STOP; no rebaseline or EXPECTED_FAIL migration is
authorized.

### Extra I3 answers

- **Is missing expected-type application the first wrong state?** Yes. D24's
  first persistent wrong state is the tuple RTT left by the field-init path;
  anonymous children fail earlier because the tuple loop also omits the
  element expectation. Lowered tuple temps and C zero-fill are downstream.
- **Why is D12 only called for module vars? Is local obsolete/moved/missing?**
  The only non-recursive call is the module-var site at `:7940`; the helper's
  other call is its own recursion. The local rule was not deleted: it moved
  with later edits to `:7050-7053`, making the `:6681-6685` comment stale. It
  writes only the root, so it works for local 1-D but is missing D12 recursion
  for local 2-D. Field init is the third, entirely missing call site.
- **Where does the fix belong?** In a combination of semantic sites: tuple
  child expectation, struct-field D12 application, and recursive local D12.
  Existing lower materialization and emitter copy are reused unchanged. An
  emitter or lower-only fix is rejected.
- **Module/local arrays, anonymous structs, arrays of slices?** Module 1-D/2-D
  and local 1-D already work and must not move. Local 2-D needs the recursive
  local rule. Anonymous elements need the tuple child expectation. Exact
  slice elements work once the array root is repaired. String-literal slice
  elements remain a separate typed-and-untyped coercion failure, so the
  existing array-of-slices fixture must not move.
- **Rejected emitter-only zero-fill patch and why tech debt?** Making scalar
  zero valid C would bless dropped rows; copying tuple bytes in the emitter
  would duplicate semantic/layout decisions and still miss anonymous/nested
  cases. Both leave the first wrong semantic state in place.

## Closing verdict and frozen F3 contract

**Verdict: GO for F3** under §8 and the limits below.

- Change only `sf/src/semantic_analyzer.zig`: propagate a known array's element
  expectation through tuple children; apply the D12 tree at struct-field init;
  use recursive D12 for local declared arrays. Keep module D12 and all ordinary
  tuple/fixpoint rules intact.
- Add no coercion and no public semantic change. Anonymous aggregate elements
  are covered; exact slice elements are covered; string-literal→slice element
  coercion is explicitly out of scope and `array_of_slices_literal_xmod` stays
  FAIL.
- Make no lowering or emitter edit. Require array temps, element-wise stores,
  and the existing same-array copy; D24 must not reach scalar zero-fill.
- D24 and typed control print `3`; existing module/local/typed/comptime,
  multiarray, tuple, const-field, and qualifier controls remain green with
  byte-identical valid C. Scratch local 2-D prints `1 9`, anonymous probes
  print `5`, exact-slice untyped fields print `alpha|beta`, and runtime scalar
  fields print `1 2 3`.
- Flip only D24's gate expectation; add/edit no durable fixture. Update only
  `05_semantic_analysis.md`, `07_lir_lowering.md`, and
  `08_c89_emission.md`. Do not close the ledger or change historical fixture
  comments/EXPECTED_FAIL in F3.
- Run the full Common Battery Gate. No existing corpus class, frozen anchor,
  pin, golden, example output, stdlib result, Windows import, or ABI moves.
  Any additional movement is STOP. No seed rotation, rebaseline, emitter
  zero-fill patch, lowering special case, or string-slice coercion expansion
  is authorized.
