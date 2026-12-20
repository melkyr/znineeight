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
- Existing D5/D7.3 store/copy runtime results and emitted C stay byte-identical,
  except for the operator-authorized D7.3 `sibling_nested_chain` correction:
  its C changes from `zT_4 + zT_5` to `&(*zT_4)[zT_5]` because the old C is a
  latent miscompile for a nonzero inner index. Its existing runtime `5 6` stays
  unchanged, and the new nonzero-index regression must print `7 9`. The only
  other intended movement is the previously broken indexed-base address-of
  shape (`0` -> `11`). All eight dump pins, five runtime goldens, example
  matrix, stdlib, emit support, frozen-1124, and unrelated corpus classes stay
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
   byte-identical C, except the authorized D7.3 `sibling_nested_chain` change
   from `zT_4 + zT_5` to `&(*zT_4)[zT_5]` (old form is a latent miscompile for
   a nonzero inner index).
5. Do not change `c89_emit.zig`: `emitBaseIdxAccess` already emits
   `(*base)[idx] = src` and `&(*base)[idx]` at `c89_emit.zig:239-242,258-270`.
6. Add `repro/compiler_defects/D18_nested_array_field_store/address_of.zig`
   using the confirmed `&s.exp.hold[i]` + `p.* = 0` shape. Change the D18 gate
   expectation to `0 0` and add the address-of run case with the same expected
   stdout. Also add
   `repro/compiler_defects/D18_nested_array_field_store/indexed_base_address_of.zig`
   for `&backing[i].peer_id[1]` with expected stdout `11` and no
   incompatible-pointer warning. Add
   `repro/mi_matrix/known_excluded/nested_agg_write_ok/sibling_nested_chain_nonzero.zig`
   with expected stdout `7 9`; the existing `sibling_nested_chain.zig` remains
   `5 6`. Add both to the focused gate. Show all RED before the lower change and
   GREEN after it.
7. Update only the two authorized tech-doc pages listed in §4. Do not close the
   ledger entry before closeout.

This is a nested-field extension plus one bounded element-address correction,
not a broad lvalue rewrite. It changes the first wrong decisions and leaves all
other D5/D7.3 routes byte-identical.

### 9. Battery forecast

Intended movement is limited to the off-corpus D18 durable store and new
address-of sibling (`1 0` -> `0 0`), the approved indexed-base address-of
shape (`0` -> `11`, with no incompatible-pointer warning), and the authorized
D7.3 `sibling_nested_chain` C correction (`zT_4 + zT_5` -> `&(*zT_4)[zT_5]`,
runtime `5 6` unchanged), with no by-value `Exp` temporary in the
reset/address path. The new nonzero-index D7.3 regression must print `7 9`.
The compiler fixed point moves normally because `lower.zig` changes; F1 must
record hop1/hop2/hop3 and require hop2 == hop3.

No corpus classification, frozen-1124 entry, existing D5/D7.3 runtime result,
eight-pin dump, stdlib/crosscheck, emit-support check, runtime golden, example
matrix result, or Windows import/ABI result is expected to move. Existing
D5/D7.3 store/copy emitted C must remain byte-identical except the authorized
D7.3 `sibling_nested_chain` correction. The new durable fixtures are off-corpus
and do not change corpus totals. Any other class/pin/golden movement or any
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
- Add durable `address_of.zig` (`0 0`), `indexed_base_address_of.zig`
  (`11`, no incompatible-pointer warning), and D7.3
  `sibling_nested_chain_nonzero.zig` (`7 9`).
- Existing D5/D7.3 runtime results, eight pins, goldens, and corpus stay
  unchanged; emitted C stays byte-identical except the authorized D7.3
  `sibling_nested_chain` correction (`zT_4 + zT_5` -> `&(*zT_4)[zT_5]`, runtime
  `5 6` unchanged). Only the previously broken indexed-base address-of shape
  also moves. Any additional D5/D7.3 movement is STOP.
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

## D26 — cross-module function aliases

**Verdict: GO for F4, only under the frozen contract below.** The first wrong
state is not the missing typedef flag and not the bare `fn_type` on a function
symbol or module-member expression. Those bare types are required for direct
calls and function-to-pointer coercion. The defect is that an unannotated
module **const value binding** retains that bare declaration type. Const-init
then consumes the bare type, emits an `FN_...` global/cast, and never marks the
pointee typedef used. The fix belongs in module-var semantic typing: wrap the
existing function type in `*fn`, mark that same function type used, and let the
existing const-init or lowering paths emit it. No registry or emitter change is
needed. A `CIE_FN`-only patch is rejected.

A separate probe boundary is explicit: same-module aliases of `extern`-bodied
functions still fail even with a correct explicit pointer annotation because
`CIE_FN` writes a mangled target while the definition uses its original C name.
That independent pre-existing naming defect is not D26 evidence and is not
silently included in F4. Same-module extern-bodied alias naming is excluded
from D26/F4 and deferred to Task 4a/I4a → F4b; F4 does not claim it.
Cross-module callconv-qualified aliases do exercise D26 and are covered by the
contract because pointer typing routes them through the already-working runtime
lowering path.

### Investigation baseline

- Pre-task worktree HEAD/base for I4:
  `6d3436736a5e5221e07c5364a1d1191b59766bad`.
- Compiler: `/tmp/cdf_base/zig1_5_clean`, md5
  `a2fc81055dc1cb7a67099fe3934d22ee` (seed v153 fixed point).
- Commands ran from the worktree. Durable output and all scratch sources,
  generated C, and binaries are under `/tmp/d26_i4_6d343673/`; std-importing
  probes used `-I sf/src`. No product source or durable fixture changed.
- `bash scripts/compiler/gate_compiler_defects.sh /tmp/cdf_base/zig1_5_clean`
  passed every current expectation, including D26 dump success followed by C
  build failure containing `expected ';'`.
- Durable `--check -ffast` returned 0. Durable emission returned 0; its Linux
  build failed at the alias declaration and initializer. The wrapper control
  built and ran with rc 0 and empty stdout.

### 1. Shapes: failing input, controls, and adjacent variants

The durable input is
`repro/compiler_defects/D26_cross_module_fn_alias/main.zig`:
`pub const ping_alias = sub.ping;`, where the imported module defines ordinary
internal `pub fn ping() void {}`. The emitted evidence is exact:

```c
/* out/main/zig_special_types.h:19-21 */
#ifndef ZIG_FNPTR_zT_9EF551F0_FN_void
#define ZIG_FNPTR_zT_9EF551F0_FN_void
#endif /* ZIG_FNPTR_zT_9EF551F0_FN_void */

/* out/main/main_89C63A3F.h:12 */
extern zT_9EF551F0_FN_void const zG_D44F5D4E_ping_alias;

/* out/main/main_89C63A3F.c:2 */
zT_9EF551F0_FN_void const zG_D44F5D4E_ping_alias = (zT_9EF551F0_FN_void)zF_165DF089_ping;
```

There is no typedef body between the guard directives. GCC's first error is
`expected ';' before 'const'` at the header; the source then reports the type
undeclared and rejects the cast. The durable call itself is folded to a valid
direct `zF_165DF089_ping()` at `main_89C63A3F.c:5`, proving that the bad global,
not callability, blocks the program.

Scratch probes isolate scope, signature, annotation, and convention:

| Shape | Baseline result | Evidence / meaning |
|---|---|---|
| Same-module unannotated `pub const add_alias = add`, `(i32,i32)i32` | C build fails with empty `FN_int_int_int` guard | `scratch/same_unannotated/`; same root, not import-specific |
| Same-module explicit `const add_alias: fn(i32,i32)i32 = add` | builds, prints `42` | `out/same_annotated/main_FAF5B372.c:2,16`; `FP_...` typedef at `zig_special_types.h:166-169` |
| Cross-module unannotated `(i32,i32)i32` alias | same empty-`FN_` build failure | `scratch/cross_params/`; params/return do not alter root |
| Cross-module explicit `fn(i32,i32)i32` alias | builds, prints `42` | `out/cross_annotated/main_256AABA6.c:2,23-28`; valid runtime `__module_init` |
| Explicit fn-pointer parameter and return, cross-module function value | builds, prints `42\n7` | `out/signature_transport/main_5509F69F.c:3-15,29-40`; signature transport already works |
| Cross-module unannotated explicit-cdecl definition | same empty-`FN_` failure | `scratch/cross_cdecl/`; explicit cdecl does not change default root |
| Cross-module unannotated stdcall alias | `FS_...` typedef exists, but C build fails: mangled `zF_..._add` undeclared | `out/cross_stdcall/main_2505087D.c:2`; target is original-name `add` at `sub_E04A88C7.c:3` |
| Cross-module explicit stdcall fn-pointer alias | builds, prints `42` | `out/cross_stdcall_annotated/main_95005620.c:2,23-28`; runtime init casts original `add` |
| Cross-module unannotated `pub var add_alias = sub.add` | builds, prints `42` | `out/cross_var/main_DC00AF41.c:2,23-28`; no D26 const-init path |
| Function-local unannotated `const add_alias = sub.add` | builds, prints `42` | `out/local_const/main_6227D602.c:10`; call folds directly |
| Same-module extern-bodied stdcall alias, even explicitly annotated | C build fails: mangled target undeclared | `out/same_stdcall_annotated/main_C9D84BB4.c:2-5`; separate `CIE_FN` target-name defect |
| Same-module extern-bodied cdecl alias, explicitly annotated | same mangled-target failure | `out/same_extern_cdecl_annotated/main_658D7C8B.c:2-5`; independent of missing pointer inference |

The explicit same-module annotation emits a real pointer typedef and static
initializer:

```c
typedef int (*zT_DDF5E411_FP_int_int_int)(int, int);
zT_DDF5E411_FP_int_int_int const zG_FC5B9CF3_add_alias =
    (zT_DDF5E411_FP_int_int_int)zF_3B391274_add;
```

The explicit cross-module annotation instead emits `.bss` plus
`zT_0 = zF_3B391274_add; zG_..._add_alias = zT_0;` in `__module_init`. Both are
valid C89 and both preserve the complete parameter/return signature. These are
the two existing paths that an inferred pointer type must reach; F4 need not
invent a third emission form.

### 2. First wrong state, with file:line evidence

**Function declarations and member expressions are intentionally bare.**
`type_resolver.zig:2716-2720` creates the declaration's `fn_type`, records it on
the declaration, and stores it on the function symbol. Same-module identifier
resolution returns that symbol type unchanged at `semantic_analyzer.zig:939-949`.
Cross-module member resolution likewise returns `mfs.type_id` unchanged at
`semantic_analyzer.zig:2140-2143`; its declaration/fallback arms also return the
created bare `fn_type` at `:2145-2150` and `:2160-2175`. The general call resolver
accepts either that bare type or unwraps `*fn` at
`semantic_analyzer.zig:3736-3747`. Changing these expression types globally
would break direct-call facts and is not the fix.

**The first wrong persistent state is the unannotated module const declaration
type.** `semanticAnalyzerResolveModuleVarDecl` resolves the initializer into
`it` at `semantic_analyzer.zig:7842-7852`, has no function-value inference rule,
and returns `it` unchanged at `:7943`. For D26, `it` is the bare member
`fn_type`. `front_resolution.zig:116-135` writes that returned type to the
unannotated declaration RTT and `:144-156` writes it to the global symbol. This
is earlier than const-init, lowering, typedef selection, or emitted C. The
correct state is a pointer to the **same** function TypeId, with that function
TypeId's fn-ptr-used bit set; the initializer expression and function symbol
must remain bare.

Const-init faithfully consumes the wrong declaration type:
`const_init_eval.zig:203-210` reads the declaration RTT, and the generic scalar
field-access arm recognizes `sub.ping` as `CIE_FN` at `:377-384`. In contrast, a
pointer-typed explicit cross-module annotation enters the pointer arm at
`:818-853`, which recognizes `address_of` and same-module `ident_expr` but not a
plain module `field_access`; classification therefore falls back to runtime
lowering. That explains the two green annotation controls without any emitter
patch.

The remaining wrong states are downstream:

- `type_registry.zig:660-709` selects `FN_` for an unmarked default fn type,
  `FP_` for a marked one, and `FS_` for stdcall. The used bit is exactly
  `typeRegistryMarkFnPtrUsed` at `:1072-1074`.
- `c89_emit.zig:1045-1068` writes the guard regardless; `emitTypeDefinition`
  then emits the fn-pointer body only when the flag is set at `:1806-1808`.
  The empty D26 guard is therefore a symptom of the unmarked bare type.
- Global emission reads the persisted `g.type_id` at `c89_emit.zig:3040-3058`
  and uses it for both header/definition at `:3062-3093`. `CIE_FN` casts through
  that same type at `:2903-2914`. No independent emitter type inference exists
  or should be added.
- Runtime lowering already implements the correct value conversion:
  `materializeFnRef` marks the symbol's function TypeId and creates `*fn` at
  `lower.zig:8517-8529`, then emits `.func_ref` with the pointer result at
  `:8539-8541`. Cross-module field values reach it at `lower.zig:6220-6234`.
  Explicit cross-module annotations prove this path, including original-name
  stdcall handling.

### 3. Root versus symptom; rejected symptom patches

The **bare declaration type is root; the missing used flag is downstream** for
ordinary functions. The controlling experiment changes only the declaration
annotation: identical function, initializer, signature, and call become valid
when the declaration type is `*fn` and its pointee was marked by
`type_resolver.zig:2212-2215`. The proposed inferred-binding rule performs that
same two-step conversion before `front_resolution` persists the declaration
type.

Stdcall is a useful falsification control for a flag-only theory. Its fn type
is automatically marked at creation (`type_registry.zig:1054` and `:1066`), so
the typedef body is already present, yet the unannotated alias still fails.
Therefore “just mark `CIE_FN` used” cannot be the general root repair. The
separate same-module extern-bodied probes further show why broad claims about
all aliases require the independent original-name issue to be investigated
separately.

Why explicit `fn(...)` works: type expression resolution creates a synthetic
function type, marks it used, and returns `typeRegistryGetOrCreatePtr` at
`type_resolver.zig:2212-2215`. Assignability already permits a bare function
value to an exact `*fn` target at `type_registry.zig:2011-2020`. The correct
analogue for an unannotated value alias is **not** to rewrite the function
symbol or module-member expression; it is to wrap the initializer's existing
`fn_type` for the declaration and mark that pointee used, preserving all
signature and convention bits.

Rejected alternatives:

1. **`CIE_FN`-only mark/cast patch at `c89_emit.zig:2903-2914`.** Marking the
   bare type there could make an internal default alias link by causing a real
   pointer typedef body for the wrapped function type to be emitted, but the
   semantic declaration would still be a by-value function type. The emitter
   would become the owner of value typing, cross-module pointer fallback would
   not occur, and stdcall/original-name cases remain broken. Removing only the
   cast is even less sufficient: the global declaration and missing body stay.
2. **Emit every fn typedef body unconditionally.** This churns valid programs
   and typedef sets, hides the missing semantic value type, and does not fix
   target naming or select the correct declaration path. The flag is useful
   only when the producer sets it at the actual pointer-value boundary.
3. **Promote module-member expressions or function symbols globally.** Bare fn
   types are required by direct calls and exact-signature coercion. Global
   promotion would alter unrelated call/lowering paths instead of repairing
   the one wrong binding.
4. **Broaden F4 into the same-module extern-name defect.** The explicit
   pointer-annotated extern-bodied probes fail independently at
   `emitConstInitFnName` (`c89_emit.zig:2716-2719`). Changing that name policy
   or const-init eligibility needs its own root/ABI investigation and is not
   necessary for D26's internal-function repro or the cross-module pointer
   fallback.

### 4. Doc truth and required post-fix edits

| Page | Current claim / truth gap | F4 disposition |
|---|---|---|
| `sf/docs/tech_docs/03_type_resolution.md:128-129,149` | Fn creation, used-bit API, and `FN_`/`FP_`/`FS_` naming are accurate, but the producer contract does not say who marks an inferred module function value. | Document bare declaration/member types versus pointer-typed value bindings; unannotated module const inference wraps the same fn TypeId and marks it used. Keep stdcall naming and flag semantics unchanged. |
| Same file `:463` and `:515-516` | Correctly documents explicit `fn(...)` as mark + `*fn`, and declaration symbols as bare fn types. It has no corresponding inferred module-const rule. | Add the missing inferred value-binding rule and its exact analogy to explicit annotations; do not rewrite the accurate declaration-symbol rule. |
| `sf/docs/tech_docs/08_c89_emission.md:415-435` | Correctly says fn-pointer bodies are gated by fn-ptr-used. It does not state the producer invariant that prevents a valid function-value global from naming an unmarked bare type. | Document the semantic producer invariant and `CIE_FN`'s use of the persisted declaration type; valid aliases must have a real typedef body and valid static or runtime initializer. No emitter code edit. |
| `sf/src/c89_emit.zig:1045-1068`; `sf/docs/tech_docs/08_c89_emission.md:1081-1085` | Guards surround a conditional body, so an empty `ZIG_FNPTR_...` guard is mechanically possible; the doc does not identify D26 as a producer violation. | Clarify that an empty guard for a referenced valid alias is invalid, not an accepted C representation. Keep guard/dedup behavior unchanged. |
| Same file `:497-516,939-972` | Function definitions use original names for externs; stdcall calls cast to `FS_...`. These claims match the probes. | Preserve these rules. Do not document same-module extern aliases as fixed and do not alter D22/D23 convention/call rules. |
| `sf/docs/tech_docs/05_semantic_analysis.md:501-517` | Accurately documents bare/pointer callee unwrapping and exact argument checking; it has no contradictory function-alias inference claim. | No F4 edit under the plan's file bound. The new declaration rule is recorded in doc 03; direct-call semantics do not change. |
| `sf/docs/tech_docs/07_lir_lowering.md:140,382-387` | `.func_ref` and fn-value lowering are accurate but do not detail the used-bit helper. | No F4 edit: lowering does not change. Cross-module annotated controls prove the existing helper/path is sufficient. |
| `docs/reference/Language_Spec_Z98.md:572-585` | Already says exact cross-module function values and module `const`/`var` initializers are legal with signature/convention matching. D26 violates this contract. | No edit: public semantics do not change. |
| `docs/reference/c89_emission.md:130-151`; `docs/reference/function_signatures_c89.md` | No function-value-alias rule. The former's broad global-initializer wording is historical/general and is not the D26 mechanism; the latter concerns signatures, not inferred globals. | No F4 edit; do not expand the authorized docs or make unrelated truth repairs. |
| `docs/sf/QUICK_REF.md:263-265`, `docs/sf/AGENTS.md` | Callconv/cast rules and current counts contain no D26 alias claim. | No edit; no counts change. |
| `examples/torrent_example_defects.md:709-769` and D26 `NOTES.md` | Accurately record the empty guard, bare-type initializer, and wrapper workaround. | Keep open and unchanged in F4; closeout records resolution. Do not document the workaround as intended language behavior after closeout. |

### 5. Coverage: fixtures and gates that could move

Baseline focused evidence run in this investigation:

- D26 durable alias fails as recorded; `control_wrapper.zig` builds/runs with
  empty stdout. F4 first changes only the gate row to the fixed runtime contract
  and shows RED on the unfixed compiler.
- `typealias_fn_xmod` prints `42\n4\n7`; it pins explicit fn-type aliases in
  annotation and parameter positions.
- `emission_opt_fptr_wrap_xmod` prints `4`.
- `fnptr_opt_aggregate_emit_xmod` prints `fnptr emit ok`;
  `fnptr_opt_aggregate_coerce_xmod` prints `coerce sigint ok`. Together they pin
  fn-pointer return/param typedef dependencies and structural signature matching.
- `callconv_mixed_fnptr_typedef_xmod` builds/runs with empty stdout;
  `callconv_default_cdecl_xmod` and `callconv_explicit_cdecl_xmod` print their
  expected `callconv ...` lines.
- `callconv_cdecl_fnptr_xmod` retains its exact uncast mangled-value emission
  (`zT_1 = zF_..._z98_cdecl_probe;`), and `callconv_stdcall_fnptr_xmod` retains
  its `FS_...` cast. These are emission-only controls: their deliberately absent
  C extern declarations do not constitute link failures owned by D26. The
  non-pub visibility control currently rejects with `error[3007]`; F4 preserves
  the existing expected classification of every `callconv_*` fixture rather than
  indiscriminately calling every one runnable/green.
- The scratch signature-transport control prints `42\n7`; module `var` and local
  const controls print `42`. Explicit same/cross and cross-stdcall annotation
  controls print `42`. These must remain green and their valid C byte-identical.
- The full `callconv_*` set, `typealias_fn_xmod`,
  `emission_opt_fptr_wrap_xmod`, and both `fnptr_opt_aggregate_*` fixtures are
  mandatory focused tests in F4. All eight dump pins, stdlib, emit support,
  runtime goldens, and the example matrix remain mandatory non-regression gates.

No durable fixture addition or edit is authorized by I4. F4 recreates the scratch
same/cross, parameter/return, and callconv probes under `/tmp`; durable coverage
is the existing D26 pair plus the existing fixtures above.

### 6. Invariants

- C89 only: a function-pointer typedef plus either a constant initializer or the
  existing `.bss`/`__module_init` assignment. No new runtime helper, allocation,
  C99 construct, public language rule, or ABI change.
- Function declaration symbols and initializer/member expressions keep their
  bare `fn_type`; direct-call return/arity/parameter facts, exact fn-pointer
  signature checks, and callconv bits remain unchanged. Only an unannotated
  module **const** binding whose initializer resolves to `fn_type` gains `*fn`.
- Wrap the original TypeId; do not reconstruct the signature or synthesize a
  second function type. Preserve params, returns, variadic flag, `is_extern`,
  and `FN_FLAG_STDCALL`. Mark the pointee, not the pointer wrapper.
- Annotated declarations, named fn-type aliases, module `var`, function locals,
  ordinary values/type aliases, and every currently valid non-alias program
  remain byte-identical. Existing `materializeFnRef` suspension checks and
  original-name stdcall behavior are not bypassed or edited.
- F4 does not claim closure of the independent same-module extern-bodied alias
  naming failure demonstrated by the explicit annotation controls. No extern
  name-policy, header visibility, `Z98_STDCALL`, cdecl, or D22/D23 behavior may
  change under D26.
- No emitter/registry/const-init code change, seed rotation, ledger closeout,
  corpus/pin/golden rebaseline, or D16/D17/D18/D19/D20/D21/D22/D23/D24/D25/D28
  behavior change.

### 7. Couplings and duplicate-fix risk

D22 shares `emitFnPtrType` and cdecl spelling; D23 shares `FS_...` and extern
call handling; D17/D25 share fn signatures/typedef ordering. None is repaired by
D26 and none should be edited in F4. The semantic-only contract avoids changing
those surfaces. In particular, a missing cdecl token cannot be hidden by this
alias fix, and header-aware extern calls are not a substitute for value typing.

`typeRegistryGetOrCreateFn` auto-marks stdcall, while explicit fn-type resolution
and `materializeFnRef` mark ordinary pointer uses. F4 must reuse that exact flag
rather than introduce a second used-bit or typedef name. `fnptr_opt_aggregate_*`
pins structural return/parameter identities, so wrapping the existing TypeId is
mandatory. The independent `emitConstInitFnName` original-name issue must not be
accidentally “fixed” as part of D23 or D26 without its own investigation.

### 8. Frozen fix strategy for F4

Product-code scope is **`sf/src/semantic_analyzer.zig` only**. The anticipated
`type_registry.zig` and `c89_emit.zig` edits are unnecessary and unauthorized by
this investigation; both explicit controls and runtime lowering prove their
existing mechanisms suffice.

1. In `semanticAnalyzerResolveModuleVarDecl`, after initializer resolution and
   before returning the inferred type, handle only an unannotated module const
   (`decl.child_0 == 0` and `(decl.flags & 1) == 0`) whose `it` is a valid
   `fn_type`. Call `typeRegistryMarkFnPtrUsed(registry, it)`, then replace the
   returned `it` with `typeRegistryGetOrCreatePtr(registry, it, false)`. Do not
   rewrite the initializer RTT, function symbol, annotation, or module-member
   resolver.
2. Let `front_resolution.zig` persist that pointer on the declaration/symbol via
   its existing fixpoint. Make no front-resolution edit. Const-init then sees a
   pointer declaration type: same-module internal values retain the proven
   static path, while plain cross-module field values use the proven runtime
   `materializeFnRef` path. Cross callconv-qualified values thereby preserve the
   original-name cast instead of taking the broken bare `CIE_FN` route.
3. Do not edit `type_registry.zig`, `c89_emit.zig`, `const_init_eval.zig`,
   `lower.zig`, or `type_resolver.zig`. Do not make typedef emission
   unconditional, add an emitter cast special case, change extern names, or
   broaden the fix to same-module extern-bodied alias closure.
4. Flip only D26's focused gate expectation from `build_fail|expected ';'` to a
   successful run with empty stdout. Require a real typedef body for the
   wrapped function type and a valid alias initialization; require the wrapper
   control to remain byte-identical and green. Add/edit no durable fixture.
5. Run the explicit and inferred same/cross probes, parameter/return signature
   transport, module-var/local controls, and cross cdecl/stdcall probes from
   §1. The unannotated internal same/cross and cross callconv aliases must print
   `42`; explicit controls remain `42`; signature transport remains `42\n7`.
   Keep the same-module extern-bodied naming probes documented as a separate
   failure, not as newly fixed acceptance evidence.
6. Run every existing fixture in §5 and compare valid emitted C byte-for-byte.
   Update exactly `sf/docs/tech_docs/03_type_resolution.md` and
   `sf/docs/tech_docs/08_c89_emission.md` with §4's contract. Do not close the
   ledger, change counts, or edit durable fixtures in F4.

This repairs the declaration type before const-init and emission. It does not
teach the emitter to guess that a by-value function declaration was intended to
be a pointer.

### 9. Battery forecast

Intended movement is the off-corpus D26 durable case (C build failure → successful
run with empty stdout) and the previously broken unannotated scratch aliases:
same/cross internal functions print `42`, and cross cdecl/stdcall aliases print
`42` through the existing runtime path. Valid explicit-annotation, module-var,
local, signature-transport, wrapper, and existing fixture C must remain
byte-identical.

No existing corpus class, frozen-1124 entry, stdlib result, eight-pin dump,
emit-support check, runtime golden, example-matrix result, Windows import, or
public C ABI is expected to move. Any existing corpus alias that newly becomes
valid must be reported as an intended D26 mover with evidence; any other class,
C diff, pin, golden, diagnostic, or runtime movement is STOP. The separately
broken same-module extern-bodied alias shape is not a green mover and does not
authorize a baseline change or an extra emitter fix.

Because `semantic_analyzer.zig` changes, F4 records hop1/hop2/hop3 and requires
hop2 == hop3. It then runs the complete Common Battery Gate: focused defects,
full corpus/frozen comparison, eight pins, stdlib/crosscheck, emit support, all
compiler gates, closeout/goldens/example matrix, and applicable Windows checks.
GCC/mingw evidence does not claim new OWC/MSVC/P4 convention proof; existing
callconv behavior must simply remain unchanged.

### Extra I4 answers

- **Does sema promote a module function value?** Not on the unannotated D26
  binding. Function symbols and same/cross member expressions stay bare.
  Explicit `fn(...)` type resolution and later `materializeFnRef` independently
  create pointer values; the missing conversion is specifically the inferred
  module-const declaration boundary.
- **Is missing `typeRegistryMarkFnPtrUsed` first wrong?** No. It is the immediate
  typedef-body cause for default functions, downstream of the wrong declaration
  type. Stdcall is already marked and still has an unannotated-alias failure.
- **Why explicit annotation, and value-alias analogue?** Annotation resolution
  marks the fn type and returns `*fn`; exact assignability accepts the bare
  function value. Inference must perform the same wrap + mark only for the
  declaration, leaving the function expression/symbol bare.
- **Same/cross, params/returns, callconv?** Unannotated same/cross internal
  aliases share the root. Parameterized/returning aliases fail identically;
  explicit fn-pointer parameter/return transport already works. Explicit cdecl
  follows the default root. Cross stdcall already has a typedef but fails target
  naming; its explicit pointer control works through runtime lowering and is the
  required F4 analogue. Same-module extern-bodied aliases have an additional
  independent `CIE_FN` original-name failure even when annotated and are not
  claimed by F4.
- **Rejected `CIE_FN`-only patch?** It leaves the semantic declaration bare,
  makes the emitter own typing/flag decisions, misses the cross-module pointer
  fallback, and cannot solve stdcall/original-name cases. A valid emitted
  typedef under an `FN_...` name would be an accidental C workaround, not the
  required function-value type contract.

## Closing verdict and frozen F4 contract

**Verdict: GO for F4** under §8 and the limits below.

- Change only `sf/src/semantic_analyzer.zig`: for an unannotated module const
  whose initializer resolves to bare `fn_type`, mark that exact TypeId used and
  return `*fn` for the declaration. Keep function symbols and initializer/member
  RTT entries bare. Make no registry, emitter, const-init, lowering, or
  front-resolution edit.
- Reuse existing static same-module and runtime cross-module initialization.
  D26 builds/runs with empty stdout and a real typedef body; same/cross internal
  and cross callconv scratch aliases print `42`; wrapper and explicit annotation
  controls stay green and byte-identical. Signature transport stays `42\n7`.
- Flip only D26's gate expectation; add/edit no durable fixture. Update only
  `03_type_resolution.md` and `08_c89_emission.md`. Preserve all existing
  `typealias_fn_xmod`, `callconv_*`, `emission_opt_fptr_wrap_xmod`, and
  `fnptr_opt_aggregate_*` expected outcomes and valid C bytes.
- Same-module extern-bodied aliases retain a separate proven `CIE_FN`
  original-name defect, demonstrated even with explicit pointer annotations.
  F4 does not claim or patch that broader defect, alter extern/callconv policy,
  or rebaseline it.
- Run the full Common Battery Gate. No unrelated corpus class, frozen anchor,
  pin, golden, example output, stdlib result, Windows import, ABI, or valid C
  bytes move. Any additional movement is STOP. No `CIE_FN`-only workaround,
  global symbol/member promotion, seed rotation, public semantics change, or
  early ledger closeout is authorized.

## I4a — same-module extern-bodied function aliases (D26 extension)

**Verdict: GO for F4b, only under the frozen contract below.** This is a
separate defect from D26/F4 and must not be merged into it. For the explicit
pointer-annotated same-module alias the declaration type is already correct
(`FP_...` or `FS_...`) and the typedef body exists. The first wrong produced
state is the `CIE_FN` target name in `emitConstInitFnName`, which unconditionally
mangles, while the function definition is emitted under its original C symbol.
The unannotated cdecl alias additionally carries D26's bare declaration type, so
F4b is sequenced after F4; on top of F4, target naming is the only remaining
wrong state. The fix belongs in const-init function-name emission, using the
existing extern-definition fact. It is not a sema, type, or linkage-metadata
change. Same-module header-declared extern **declarations** are the same
target-name symptom but are outside F4b: they cannot use the extern-definition
`is_extern == 2` predicate and additionally need a C header-visibility/prototype
guarantee and an extern-declaration naming policy. They are recorded as a
separate known follow-up owned by a future header-declaration/visibility task;
adding them to F4b requires an explicit ruling.

### Investigation baseline

- Pre-task worktree HEAD/base for I4a:
  `604245fad567c7728e3e0c630375de0c1008f982`.
- Compiler: `/tmp/cdf_base/zig1_5_clean`, md5
  `a2fc81055dc1cb7a67099fe3934d22ee` (seed v153 fixed point).
- Commands ran from the worktree. All scratch sources, generated C, and
  binaries are under `/tmp/i4a_604245fa/`; std-importing probes used
  `-I sf/src`. No product source, durable fixture, seed, ledger, or unrelated
  doc changed.
- `bash scripts/compiler/gate_compiler_defects.sh /tmp/cdf_base/zig1_5_clean`
  passed every current expectation, including D26 dump success followed by
  build failure containing `expected ';'`.
- Each probe ran:
  `/tmp/cdf_base/zig1_5_clean -I sf/src -ffast --output-dir OUT main.zig`,
  then the emitted `sh build_target.sh linux prog`.

### 1. Shapes: failing input, controls, and adjacent variants

The same-module shape is an `extern`-bodied definition plus a module `const`
alias:

```zig
extern "cdecl" fn add(a: i32, b: i32) i32 { return a + b; }
pub const add_alias = add;                    // unannotated
pub const add_alias: fn(i32, i32) i32 = add;  // annotated
```

The generated definition is always the original C symbol (`int add(...)`), not
the mangled `zF_..._add`. The explicit cdecl annotation emits a real pointer
typedef and static initializer, but the target is still mangled:

```c
/* out/same_extern_cdecl_annotated/main_788A3F0B.c:2 */
zT_DDF5E411_FP_int_int_int const zG_FC5B9CF3_add_alias =
    (zT_DDF5E411_FP_int_int_int)zF_3B391274_add;
/* out/same_extern_cdecl_annotated/main_788A3F0B.c:4 */
int add(int a, int b) { return (int)(a + b); }
```

GCC fails only at the target: `'zF_3B391274_add' undeclared`. The stdcall
explicit annotation is identical apart from the `FS_...` typedef and
`Z98_STDCALL` definition; it also fails only at `zF_3B391274_add`. The
unannotated cdecl shape emits a missing/empty `FN_...` typedef body in addition
to the mangled target, so it fails on both D26's missing pointer typedef
(undeclared type) and this naming defect. Unannotated stdcall already has the
`FS_...` body (the registry auto-marks stdcall) and fails only on target naming.

| Scratch case | Emitted target / definition | Result |
|---|---|---|
| `same_extern_cdecl_unannotated` | `(FN_int_int_int)zF_3B391274_add`; definition `add` | C build FAIL: missing/empty `FN_` typedef body (type undeclared) + undeclared target |
| `same_extern_cdecl_annotated` | `(FP_int_int_int)zF_3B391274_add`; definition `add` | C build FAIL: undeclared target only |
| `same_stdcall_unannotated` | `(FS_int_int_int)zF_3B391274_add`; definition `Z98_STDCALL add` | C build FAIL: undeclared target only |
| `same_stdcall_annotated` | `(FS_int_int_int)zF_3B391274_add`; definition `Z98_STDCALL add` | C build FAIL: undeclared target only |
| `cross_extern_cdecl_annotated` (control) | runtime `zT_0 = add; zG_..._add_alias = zT_0;` | C build/run OK, prints `42` |
| `cross_extern_cdecl_unannotated` | `(FN_int_int_int)zF_3B391274_add` | C build FAIL: D26 missing/empty `FN_` typedef body (type undeclared) + undeclared target |
| `header_extern_decl_annotated` (no body, no `@cInclude`) | `(FP_int_int_int)zF_3B391274_add` | C build FAIL: undeclared target; no C prototype emitted |
| `header_extern_decl_include_annotated` (no body, `@cInclude("add.h")`) | `(FP_int_int_int)zF_3B391274_add` | C build FAIL: undeclared target despite the C header |
| `cross_header_extern_decl_annotated` (no body) | runtime `zT_0 = zF_3B391274_add;` | C build FAIL: undeclared mangled target (pinned `func_ref` declaration shape) |

The cross-module extern-bodied annotated control proves the root is not extern
ABI or cross-module transport: pointer-typed cross field values fall through to
runtime lowering, whose `func_ref` path already uses the original symbol for an
extern definition. The unannotated cross extern-bodied shape is first blocked by
D26's bare declaration type, so it cannot isolate naming until F4 lands; the
cross annotated control isolates it now. Its post-F4 success is **predicted** by
that annotated control and is not measured in this investigation.

The direct controlling experiment is a scratch-only name substitution. Replace
only `zF_3B391274_add` with `add` in the emitted annotated cdecl and stdcall
sources (`/tmp/i4a_604245fa/manual_cdecl/`, `manual_stdcall/`); both then
compile and run `42` with the existing `FP_`/`FS_` typedefs. This proves target
naming alone blocks the annotated shapes. The actual same-module header-declared
include probe (`/tmp/i4a_604245fa/scratch/header_extern_decl_include_annotated/`,
manual `manual_hdrinc/`) also compiles/runs `42` after the same target-only
substitution when its `add.h`/`add.c` supplies the prototype and definition;
that non-extern-bodied shape is not F4b acceptance.

### 2. First wrong state, with file:line evidence

Function definitions emit the original symbol for `extern` functions at
`c89_emit.zig:2155-2160` and forward declarations do the same at `:2190-2198`.
That is correct and is not changed.

The CIE_FN classification records only `name_id` and `module_id`:

- same-module function ident: `const_init_eval.zig:366-370`;
- module-member function: `:377-384`;
- module `const` copy path: `:423` and `:443`;
- pointer-typed same-module ident: `:832-839`.

It does not record whether the target is an extern definition, although the LIR
function header already carries that fact (`lower.zig:15296-15302` sets
`is_extern = 1` for a declaration without a body and `2` for a body-carrying
definition). The first missing fact is therefore at the CIE_FN node boundary.
The first **wrong emitted state** is nevertheless the target string:
`emitConstInitFnName` (`c89_emit.zig:2716-2719`) always calls
`nameManglerMangle`, and `emitConstInitValue` uses its result for CIE_FN at
`:2903-2914`. The emitted declaration type and cast are correct for an
annotated alias; only the symbol spelling is wrong.

The already-correct analogue is `func_ref` name selection. The emitter
precomputes the whole-unit extern-definition set from the 13-byte LIR function
header (`ensureExternDefinitionSet`, `c89_emit.zig:2087-2112`) and emits the
original name for a referenced extern definition (`:9204-9225`). That is why
the cross-module annotated control is green. F4b needs the same fact in the
const-init path, not a new semantic type.

For unannotated cdecl, D26's first wrong persistent state is still the bare
declaration `fn_type` persisted by sema/front-resolution. F4 repairs that. The
stdcall unannotated probe is the falsifier: the `FS_...` typedef body already
exists, yet the alias still fails solely because the CIE_FN target is mangled.
Thus target naming is genuinely independent of the D26 declaration-type fix.

Explicit pointer annotation still fails because annotation changes the declared
pointer type and typedef, not the CIE_FN identifier spelling. The initializer
still reaches `emitConstInitFnName`, which has no extern/original-name rule, so
the C error shrinks from "unknown type name + undeclared target" to exactly
"undeclared target". No cast can repair a symbol that does not exist.

### 3. Root versus symptom; rejected symptom patches

The root is the const-init target-name policy: CIE_FN is a C identifier
reference, and an extern function definition's C identifier is its original
source name. The fix belongs in const-init name emission using the existing
extern-definition fact. Sema already has the correct declaration type for
annotated aliases; F4 owns the unannotated type; the type registry already
records `FnPayload.is_extern`; the LIR header already distinguishes declaration
from definition. No new type or linkage metadata is required.

Rejected alternatives:

1. **CIE_FN cast-only or cast-removal patch.** Removing the cast leaves the
   declaration/typedef and mangled target unchanged. Casting to a fabricated
   pointer type also leaves the target mangled; the C symbol must change. For an
   unannotated internal alias, marking/casting at `CIE_FN` could coincidentally
   create a typedef body, but it leaves the semantic declaration bare (D26
   unfixed), makes the emitter own value typing, misses the cross runtime path,
   and cannot fix stdcall/original-name cases. This is the same rejected
   `CIE_FN`-only workaround as D26 §3.
2. **Change the function type or add an "original name" bit to the type
   registry.** The type is not wrong and `FnPayload.is_extern` already carries
   extern-ness; the missing distinction is declaration-vs-definition, which the
   LIR header already carries. Duplicating it in the type system adds state for
   no semantic benefit.
3. **Change `func_ref` or remove the cdecl extern-declaration name pin.**
   `func_ref` deliberately keeps cdecl extern **declaration** values mangled
   (`b528db46`, `6433e0b8`); the `callconv_cdecl_fnptr_xmod` fixture pins that
   shape. F4b must not alter it. Header-declared declaration aliases therefore
   remain a separate known failure and are not claimed by F4b.
4. **Change extern definitions to use mangled names.** That would break the C
   ABI and every already-correct extern definition/header/call path.
5. **Promote CIE_FN to the runtime lowering path for all same-module aliases.**
   Unnecessary and broader than the defect; the existing static initializer is
   valid once it names the original symbol. It also risks changing valid C bytes.

Same-module header-declared extern **declarations** share the target-name
symptom but are not covered by F4b's `is_extern == 2` predicate. A correct fix
there needs header-visibility/prototype ownership (the emitted C must see the
declaration) and an explicit policy for extern-declaration values. That is a
separate known follow-up owned by a future header-declaration/visibility task;
do not silently bundle it into F4b without a ruling.

### 4. Doc truth and required post-fix edits

| Page | Current claim / truth gap | F4b disposition |
|---|---|---|
| `sf/docs/tech_docs/08_c89_emission.md:499-517` | Correctly states that an extern function definition uses the original name, but documents only signatures/forward declarations, not const-init function-value target naming. | Add the const-init rule: a `CIE_FN` initializer names an extern **definition** with its original C symbol and an internal function with its mangled name. State that cdecl extern declaration `func_ref` value mangling is unchanged. |
| `docs/reference/Language_Spec_Z98.md:370` | Already says body-carrying `extern` definitions are emitted under the original symbol name; body-less `extern` is a declaration. | No edit: public semantics are already correct. |
| `sf/docs/tech_docs/03_type_resolution.md:81,129` | Correctly documents `FnPayload.is_extern` and fn-pointer-used marking; the annotated declaration type is already correct. | No F4b edit. Do not describe a type-system change. |
| `sf/docs/tech_docs/05_semantic_analysis.md` fn-pointer/alias sections | Describes signature matching and calls; no contradictory same-module extern alias claim. | No F4b edit; F4b is emitter-only. |
| `sf/docs/tech_docs/07_lir_lowering.md` | LIR header/`is_extern` serialization is accurate; no lowering change is needed. | No F4b edit. |
| `docs/reference/c89_emission.md`, `docs/reference/function_signatures_c89.md` | No function-value alias rule; not the owning page for this emitter spelling. | No F4b edit. |
| `docs/sf/QUICK_REF.md`, `docs/sf/AGENTS.md`, README test counts | No same-module extern alias claim. | No F4b edit; no counts change. |
| `examples/torrent_example_defects.md` and D26 `NOTES.md` | **Documentation gap:** neither currently mentions the same-module extern-bodied alias extension or its separate header-declaration follow-up. | Keep the D26 entry open; closeout/ledger must add the separate extension note and header-declaration follow-up owner. Do not claim the note already exists and do not call the workaround intended behavior. |

### 5. Coverage: fixtures and gates that could move

Baseline focused evidence in this investigation:

- `gate_compiler_defects.sh` passed all eight current rows; D26 still expects
  build failure containing `expected ';'`.
- The failing/control matrix in §1 is scratch-only under
  `/tmp/i4a_604245fa/`; no durable fixture was touched.
- The existing D26 durable pair is unchanged: alias build failure and wrapper
  control green.
- The existing focused controls that F4b must preserve are the D26 §5 set:
  `typealias_fn_xmod`, `emission_opt_fptr_wrap_xmod`,
  `fnptr_opt_aggregate_emit_xmod`, `fnptr_opt_aggregate_coerce_xmod`, the
  `callconv_*` set (including the emission-only `callconv_cdecl_fnptr_xmod`
  mangled value pin and `callconv_stdcall_fnptr_xmod` `FS_` cast), plus all
  eight dump pins, stdlib, emit support, runtime goldens, and the example
  matrix.
- F4b should add one durable sibling repro for the extern-bodied same-module
  alias (cdecl annotated/unannotated and stdcall annotated/unannotated) with a
  run contract of `42`. I4a authorizes no durable fixture edit; F4b owns that
  addition and its gate/count updates. Header-declared extern declaration
  probes stay documented as known failures, not acceptance rows, and are owned
  by the separate header-declaration/visibility follow-up described in §3.
- Cross extern-bodied unannotated success after F4 is a **prediction** from the
  green cross annotated runtime path; it was not measured without the F4 product
  change.

### 6. Invariants

- C89 only: keep the existing static `FP_`/`FS_` typedef plus constant
  initializer. No new runtime helper, allocation, C99 construct, public
  language rule, or ABI change.
- Only the CIE_FN target string changes, and only for an extern **definition**:
  original source interned name instead of `zF_...`. Internal functions,
  header-declared extern declarations, and all `func_ref` values keep their
  existing spellings.
- Preserve params, returns, variadic flag, `FN_FLAG_STDCALL`, `FP_`/`FS_`
  typedef bodies, stdcall casts, cdecl/default behavior, and the complete C
  signature.
- Explicit internals, cross-module extern-bodied annotated aliases, module
  `var`, function locals, signature transport, wrapper control, and every
  currently valid non-alias program remain byte-identical.
- No sema, type-registry, const-init classification, lowering, front-resolution,
  `func_ref`, extern declaration, `@cInclude`, D22/D23 call/cast, seed, ledger,
  corpus/pin/golden, or counts change.

### 7. Couplings and duplicate-fix risk

- D26/F4 shares the unannotated same-module declaration type. F4 must land
  first; F4b must not reimplement the `*fn` wrap/mark, and F4 must not claim
  this extern-alias closure.
- D22 shares fn-pointer typedef/cdecl spelling; D23 shares `FS_...` and extern
  call handling. F4b must not touch `emitCalleeExpr`, `emitFunctionSignature`,
  call emission, or header-aware extern calls.
- `func_ref` cdecl extern declaration mangling is intentionally pinned by
  `b528db46`/`6433e0b8`; do not "fix" it as part of F4b. Same-module
  header-declared extern declarations are the same target-name symptom but are
  a separate follow-up owned by a header-declaration/visibility task: they need
  a header/prototype-visibility predicate, not F4b's `is_extern == 2`. Adding
  them to F4b requires an explicit ruling.
- The CIE_FN cast site is shared with D26's rejected patch. Applying a name fix
  there is not the same as casting/typing there; do not add typedef emission,
  used-bit marking, or value-type inference to the emitter.

### 8. Frozen fix strategy for F4b

Product-code scope is **`sf/src/c89_emit.zig` only**, after F4.

1. Add a module-qualified extern-definition lookup over the already-available
   full fn-slot header range, using the same 13-byte header read as
   `ensureExternDefinitionSet`: match `name_id` and `module_id`, and require
   `(hdr[12] & 2) != 0` (the streamed `is_extern == 2` extern-definition bit;
   `lower.zig:15296-15302`). Do not change `func_ref` or its helper semantics.
2. In `emitConstInitFnName` (`c89_emit.zig:2716-2719`), if the referenced
   function is that module's extern definition, return the interned original
   `name_id`; otherwise keep the existing `nameManglerMangle` result. The caller
   at `:2903-2914` continues to cast through the already-correct declaration
   type.
3. Do not edit `const_init_eval.zig`, `semantic_analyzer.zig`,
   `type_registry.zig`, `lower.zig`, `front_resolution.zig`, or `func_ref`.
   Do not add a CIE_FN bit, an unconditional typedef, an extern-call cast, or a
   header-declaration name change.
4. Tests: recreate the §1 probes under `/tmp`. With F4 present, same-module
   cdecl annotated/unannotated and stdcall annotated/unannotated extern-bodied
   aliases build/run `42`; cross extern-bodied annotated remains `42`; cross
   unannotated is **predicted** to follow the F4 runtime path and print `42`
   (not measured in I4a); explicit internal, signature-transport, module-var,
   and local controls stay green. The direct name-substitution control already
   shows the annotated fix is target-only. Header-declared declaration aliases
   remain expected failures owned by the separate header-declaration/visibility
   follow-up and are not acceptance evidence. Add the durable sibling repro and
   gate row described in §5; do not edit the D26 fixture.
5. Keep the pinned `callconv_cdecl_fnptr_xmod`/`callconv_stdcall_fnptr_xmod`
   emission, all eight dump pins, and valid C bytes unchanged. Inspect emitted C
   before/after for every §5 control.
6. Run the complete Common Battery Gate (focused defects, full corpus/frozen
   comparison, eight pins, stdlib/crosscheck, emit support, compiler gates,
   closeout/goldens/example matrix, applicable Windows checks). Because
   `c89_emit.zig` changes, record hop1/hop2/hop3 and the fixed-point result. Any
   movement outside the intended extern-bodied alias rows is STOP; no
   rebaseline.
7. Update only `sf/docs/tech_docs/08_c89_emission.md` with §4's rule. Do not
   edit the public language/reference semantics, counts, ledger, or D26 docs.
   F4b does not rotate the seed; closeout records the extension separately.

### 9. Battery forecast

Intended movement is limited to the previously broken same-module extern-bodied
alias probes (C build failure → successful run printing `42`, and for cdecl the
missing/empty `FN_...` typedef body and undeclared type disappear once F4
supplies the pointer declaration). The cross-module extern-bodied annotated
control and all D26 paths are unmoved; cross unannotated post-F4 movement is
predicted, not measured. Valid C for internal aliases, explicit annotations,
header-declared declaration aliases (still failing under the separate
header-declaration follow-up), `func_ref` emission, callconv pin fixtures,
module-var, local, signature transport, and wrapper control should be
byte-identical.

No existing corpus class, frozen-1124 entry, stdlib result, eight-pin dump,
emit-support check, runtime golden, example-matrix result, Windows import, or
public C ABI is expected to move. Any existing extern-definition alias that
newly becomes valid must be reported as an intended F4b mover with evidence;
any other movement is STOP. Cross-module header-declared extern declaration
aliases remain a separate pinned/known failure and are not green movers.

### Extra I4a answers

- **Is the first wrong state CIE_FN target naming, declaration type, or a later
  emitter choice?** For the annotated shape, the declaration type is correct and
  the first wrong produced state is CIE_FN target naming in
  `emitConstInitFnName`; the classification drops the extern-definition fact,
  but no earlier type is wrong. For unannotated cdecl, D26's bare declaration
  type is wrong first; after F4 the remaining wrong state is the same target
  naming. It is not a later emitter choice beyond the name: the cast/type path
  is already correct.
- **Why does explicit pointer annotation still fail?** It fixes only the
  declaration/typedef; the initializer still classifies as CIE_FN and
  `emitConstInitFnName` still mangles, so the C compiler sees an undeclared
  `zF_...` target. Scratch replacement of just that target with `add` makes the
  annotated cdecl and stdcall cases build/run `42`.
- **Does the fix belong in const-init name emission, sema, or type/linkage
  metadata?** Const-init name emission, using the existing extern-definition
  fact. Sema and the type system are correct for annotated values; F4 owns the
  unannotated declaration type; the LIR header already carries the
  definition/declaration distinction. No new linkage metadata is needed.
- **cdecl, stdcall, cross-module, header-declared externs?** cdecl and stdcall
  extern-bodied definitions fail identically on the target and both are fixed
  by the target-name rule; stdcall keeps its `FS_` typedef/cast. Cross-module
  extern-bodied annotated values already work through `func_ref`'s
  extern-definition original-name path; unannotated cross success after F4 is
  predicted, not measured. Same-module header-declared extern declarations also
  currently mangle through CIE_FN, but they are the same symptom under a
  different predicate: F4b's `is_extern == 2` does not cover them, and they
  need a header/prototype-visibility predicate plus an extern-declaration naming
  policy. They are a separate known follow-up owned by a
  header-declaration/visibility task, not F4b acceptance. Cross header-declared
  declarations use `func_ref` and remain deliberately mangled/pinned.
- **Rejected emitter-cast-only patch?** A cast or cast removal cannot create the
  original C symbol and leaves the type/declaration path unchanged. Marking or
  casting at CIE_FN could accidentally produce valid C for an internal default
  alias but would make the emitter own value typing, skip D26's semantic
  declaration fix and cross runtime path, and fail stdcall/original-name cases.
  The correct patch changes the referenced symbol name only.

## Closing verdict and frozen F4b contract

**Verdict: GO for F4b** under §8 and these limits. No STOP condition was found.

- Implement only after F4. Change only `sf/src/c89_emit.zig`: in const-init
  function-name emission, spell an extern **definition** target with its
  original interned C name using the module-qualified streamed
  `is_extern == 2` fact; keep every other CIE_FN target mangled. Make no sema,
  type-registry, const-init-classification, lowering, front-resolution,
  `func_ref`, extern-call, or header-declaration edit.
- Same-module extern-bodied cdecl/stdcall annotated and unannotated aliases
  build/run `42` after F4+F4b. Cross extern-bodied annotated stays `42`; cross
  unannotated is **predicted** to follow F4's runtime path and print `42` (not
  measured in I4a). Explicit internal, signature transport, module-var, local,
  wrapper, and every existing `typealias_fn_xmod`, `callconv_*`,
  `emission_opt_fptr_wrap_xmod`, `fnptr_opt_aggregate_*`, D26, and valid-C
  control keep their existing outcome and bytes.
- Header-declared extern declarations are not claimed: same-module declaration
  aliases remain on the existing mangled CIE_FN path and are a separate known
  follow-up owned by a header-declaration/visibility task (different
  header/prototype-visibility predicate; requires a ruling before joining
  F4b). Cross declaration values remain on the pinned `func_ref` mangled path.
  Do not change either without a separate declaration/header contract.
- Add the durable sibling extern-bodied alias repro with a `42` run gate; do not
  edit D26. Update only `sf/docs/tech_docs/08_c89_emission.md`. Preserve every
  pin, golden, stdlib/example result, count, seed, ledger, and ABI.
- Run the full Common Battery Gate and record hop1/hop2/hop3. Any unexpected
  corpus, pin, golden, runtime, import, or valid-C movement is STOP. No
  rebaseline, seed rotation, public semantics change, `CIE_FN`-only cast
  workaround, or merge into D26/F4 is authorized.

## H1 — header-declared same-module extern aliases (F4b follow-up)

**Verdict: GO for the bounded target-naming extension.** The shape is the same
`CIE_FN`/`emitConstInitFnName` target-naming defect as F4b, with one different
LIR fact: the target is a body-less same-module extern **declaration**
(`is_extern == 1`, streamed header bit 0), not an extern definition
(`is_extern == 2`, bit 1). The owning module's `@cInclude` supplies the visible
C prototype, so a target-only substitution fixes the C. This needs no new
header/prototype semantics, ABI, or public rule: it reuses the module's existing
`@cInclude` visibility and changes only the CIE_FN target string. D29, F7, and
F8 are not touched.

### Investigation baseline

- Pre-task HEAD/base: `fb3a87786b9b2d97209fe7f90c7d00cdd15b6a28`.
- Before-compiler: `/tmp/cdf_task14c_post/zig1_5_clean`, md5
  `ced4746723b1ab2a55c6155f320575fc` (post-F8, same source as HEAD).
- After-compiler: `/tmp/t14a_post/zig1_5_clean`, hop1 md5
  `090618a4a7cf013b36a59d778ea81a90`; hop2 == hop3 ==
  `0ed51f64e94ba8cfcdecca276938dc61` (three-hop closure OK, moving point).
- Scratch probes, generated C, and binaries are under `/tmp/t14a_*`; no durable
  fixture or gate row existed before this task.

### 1. Shape, generated C, and the exact F4b difference

Durable fixture `repro/compiler_defects/H1_header_declared_extern_alias/main.zig`:

```zig
@cInclude("<stdlib.h>");
extern "cdecl" fn abs(x: i32) i32;
extern "stdcall" fn atoi(s: [*]const u8) i32;
pub const abs_alias: fn (i32) i32 = abs;
pub const atoi_alias: extern "stdcall" fn ([*]const u8) i32 = atoi;
```

The externs have **no same-module body**. The emitted module header already
contains `#include <stdlib.h>`, so the C compiler sees `int abs(int)` / `int
atoi(const char*)`. RED target (pre-fix `/tmp/t14a_red/main_4BD38489.c:2-3`):

```c
zT_D803435F_FP_int_int const zG_4FB6E7B8_abs_alias =
    (zT_D803435F_FP_int_int)zF_2A48023B_abs;
zT_BA9CBA38_FS_int_unsigned_cha const zG_1D698A63_atoi_alias =
    (zT_BA9CBA38_FS_int_unsigned_cha)zF_07744F24_atoi;
```

GCC fails only on the mangled targets (`'zF_2A48023B_abs' undeclared`,
`'zF_07744F24_atoi' undeclared`). Copying the emitted C and substituting only
those two targets with `abs` / `atoi` builds and runs `42`.

| Shape | LIR fact | Visible prototype | Pre-fix target | Outcome |
|---|---|---|---|---|
| F4b extern-bodied same-module alias | `is_extern == 2` (bit 1) | same-module definition, original C symbol | mangled `zF_...` | F4b target rule -> `42` |
| H1 header-declared same-module alias | `is_extern == 1` (bit 0) | owning module `@cInclude` header | mangled `zF_...` | C build FAIL -> target-only change -> `42` |
| Header-less same-module declaration alias (control) | `is_extern == 1` (bit 0) | none; no prototype synthesized | mangled `zF_...` | stays mangled/FAIL (byte-identical) |
| Cross header-declared declaration alias (control) | `func_ref` runtime path | target module header | `zT_0 = zF_..._abs;` | pinned `func_ref` path unchanged |

The exact F4b difference is therefore only the streamed extern bit: F4b's
`constInitHasExternDefinition` requires bit 1, so it never matches this
declaration. Cross header-declared declaration values do not reach CIE_FN at
all; they stay on the deliberately mangled `func_ref` runtime path.

### 2. Root, boundary, and frozen fix

The first wrong produced state is again the `emitConstInitFnName` target string.
The bounded extension is:

1. `moduleHasVisibleCInclude` (the owning module's own direct `@cInclude`,
   skipping POSIX-only includes on Windows exactly as header emission does) is
   the explicit declaration-visibility predicate.
2. `constInitHasVisibleExternDeclaration` matches `name_id` + `module_id` and
   requires streamed header bit 0, but only when that predicate holds.
3. `emitConstInitFnName` returns the original interned name for either F4b's
   extern definition or this visible extern declaration; every other CIE_FN
   keeps the existing mangled name and cast path.

An import-closure check (`moduleClosureHasCIncludes`) was **rejected**: it is
true for an unrelated `@cInclude` anywhere in the import graph (for example via
`std`), which changed a header-less control's target even though no prototype
was visible. The direct owning-module include check leaves that control
byte-identical. No prototype is synthesized, no header map is added, and
`func_ref`/call/cast paths are untouched. No ABI or public rule changes; the
only new C bytes are the original target spellings for header-visible
body-less declaration aliases. The stdcall leg goes through the same target
path with its `FS_...` typedef/cast; on non-Windows targets `Z98_STDCALL` is
empty, so it is ABI-equivalent to cdecl there.

### 3. Verification and battery (post-fix compiler)

- Focused defect gate: all rows green including `H1 run stdout '42'`; F4b stays
  `42`, D26 empty, D23 header-covered/header-less, D22, D28 unchanged.
- Emitted-C comparison before->after: F4b, D26, D23 header-covered/header-less,
  and the header-less declaration control are byte-identical; only the H1
  fixture's two target strings change (`zF_2A48023B_abs`->`abs`,
  `zF_07744F24_atoi`->`atoi`).
- Corpus: `1286 dirs`, md5 `9363f3e52bc9268fd73b0dfb6e5f44f4`, diff vs Task 0
  **empty**. Frozen-1124: `1124` lines, md5
  `74aa4b134b557299dd1b40ab31a7f582`, diff **empty**.
- `gate_lower_depth.sh` (no baseline and explicit post-F8 baseline): eight pins
  and cases 6/8/9/10-12 PASS; `LOWER_DEPTH GATE OK`.
- `verify_stdlib.sh`: `377 PASS / 0 FAIL`, crosscheck `10 PASS / 0 FAIL`;
  `check_emit_support.sh`: `9/9` byte-identical.
- All `scripts/compiler/gate_*.sh` rc=0. `verify_upgraded.sh`: `CLOSEOUT OK`.
- Five runtime goldens exact: gol `fcbf7e7c...` (`TERM=dumb`), lisp
  `b3d9f897...`, json `8bda3d5a...`, mud server `66c8f0ab...`, mud client
  `93147d0f...`.
- Example matrix: all 33 current `examples/z98/*` entries emit byte-identical
  C/H before->after; 30/33 build under default linux, with the three Windows
  GUI entries (`gfx_demo`, `z9edit`, `undersanded`) failing only on
  `windows.h` (their dedicated Windows gates pass).
- Windows: CRT and no-CRT hello cross-builds `XRUNRC=0`, 9x import gate PASS,
  `gate_win_compat --exe` OK, `cross_compiler.sh` `COMPILER_PARITY=OK`,
  `gate_win_prelude_guard` OK.
- Docs: `sf/docs/tech_docs/08_c89_emission.md` records the header-declared
  sibling rule. `03_type_resolution.md` is unchanged because this is an
  emitter target-name fix, not a declaration/type rule change.

## D28 — zero-length array const initializers

**Verdict: GO for F5, only under the frozen contract below.** Neither the
zero-child const tree nor the `[1]` C typedef is wrong. They are the correct
logical and physical sides of the existing zero-length-array model. The first
wrong state is the emitted C initializer: `emitConstInitAgg` emits no item for
the one physical C slot, producing an empty initializer list. F5 belongs in
`c89_emit.zig` only. It must emit one type-directed zero for that slot while
leaving logical length, slicing, copies, and the typedef clamp unchanged.
`const_init_eval.zig` needs no edit. Host GCC/mingw candidate evidence is green;
OWC 1.9 acceptance remains an explicit operator-hardware gate, not a host-side
claim.

### Investigation baseline

- Worktree HEAD/BASE for I5: `ec5876a4d6c553ffbac06d87f6ec9dee50275e5d`.
- Compiler: `/tmp/cdf_base/zig1_5_clean`, md5
  `a2fc81055dc1cb7a67099fe3934d22ee` (seed v153 fixed point).
- Commands ran from the worktree with `-I sf/src`. Generated C, binaries, and
  scratch sources are under `/tmp/d28_i5_ec5876a4/`; no product source, durable
  fixture, seed, or ledger changed. Only scratch generated C was edited for the
  candidate-initializer controlling experiment.
- Each baseline probe used
  `/tmp/cdf_base/zig1_5_clean -I sf/src -ffast --output-dir OUT main.zig`,
  followed by `sh OUT/build_target.sh linux OUT/prog` and `OUT/prog`.
- `bash scripts/compiler/gate_compiler_defects.sh /tmp/cdf_base/zig1_5_clean`
  passed all current expectations, including D28 stdout `0` and emitted-C
  `contains "{  }"`.
- `bash scripts/compiler/gate_const_rodata.sh /tmp/cdf_base/zig1_5_clean`
  printed `CONST_RODATA GATE OK`.

### 1. Shapes: failing input, controls, and adjacent variants

The durable input is `repro/mi_matrix/zero_len_array_init_xmod/main.zig`:
`pub const EMPTY = [0]Row{}`, where `Row` has two `i32` fields. Its GCC build
returns 0 and prints `0`, but the emitted pair is exactly:

```c
/* durable/zig_special_types.h:1134-1137 */
typedef zT_A698B51B_Row zT_356D5354_Arr_zT_A698B51B_Row[1];

/* durable/main_CF4B1EF1.c:2 */
zT_356D5354_Arr_zT_A698B51B_Row const zG_0F47254E_EMPTY = {  };
```

Scalar-element and independent struct-element scratch probes isolate the two
initializer shapes. Both print array length, `EMPTY[0..0].len`, local-copy
length, and frontend `@sizeOf([0]T)`:

| Shape | Baseline typedef / initializer | GCC runtime |
|---|---|---|
| `pub const EMPTY = [0]i32{}` | `typedef int zT_ABBEA9B9_Arr_int_0[1];` / `= {  };` (`scalar/zig_special_types.h:109`, `scalar/main_A758EB8C.c:2`) | `0 0 0 0` |
| `pub const EMPTY = [0]Row{}` | `typedef Row Arr_Row[1];` / `= {  };` (`struct/zig_special_types.h:1140`, `struct/main_8F72915B.c:2`) | `0 0 0 0` |
| `pub const EMPTY = [0][2]i32{}` plus live local copy | outer typedef `[1]` / `= {  };` (`nested_copy/zig_special_types.h:1145`, `main_48BFD30D.c:2`) | `0 0 0` |
| `p[0..0]`, then slice the resulting `*[0]i32` | `typedef int zT_ABBEA9B9_Arr_int_0[1];`, no global const initializer (`pointer_slice/zig_special_types.h:1052`, `main_CEBCAF68.c:24-33`) | `0 0 0` |

The nested live-copy probe is important for the storage contract. Its current C
contains `while (_i < sizeof(copy))` and byte-copies the clamped source storage
at `nested_copy/main_48BFD30D.c:13-19`. The frontend still prints `@sizeOf` 0,
and both logical lengths are 0. Thus an initializer-only repair does not have
to choose between logical size and the existing physical `sizeof` copy model:
it changes neither.

Existing adjacent controls were also run at baseline:

- `parsergap_zeroarr_slice_xmod` prints `0` (with its two existing warning[3033]
  diagnostics).
- `stdlib_ptrslice_ok_xmod` prints
  `lens=0 1 0 v=42 sl0=42 c=42 vv=7 pa1=20 pas1=20 dv=42 mp=20`.
- `stdlib_ptrarray_for_ok_xmod` prints
  `42 0 0 60 63 66 60 31 0 14 40 10`.
- `stdlib_const_rodata_xmod` prints `7 12 8 1786 4 5 22`;
  `const_rodata_xmod_xmod` prints `79`. Their generated C/H md5s are recorded
  in the I5 report for post-F5 byte comparison.
- A tracked-source search for direct `[0]T{...}` literals found only the durable
  D28 case. Other in-tree zero-length arrays are undefined local storage or
  `*[0]T` pointer-slice results, which do not take this const-init path.

For the controlling experiment, only the scratch generated C initializer was
changed. The selected forms were `{ 0 }` for scalar `i32`, `{ { 0 } }` for
struct `Row`, and `{ { 0 } }` for the array element of the nested case. With no
typedef, runtime, or other C change, all three passed GCC and mingw full builds,
`gcc`/`i686-w64-mingw32-gcc -m32 -std=c89 -pedantic-errors` compilation of the
edited module, and runtime with unchanged stdout (`0`, `0 0 0 0`, and `0 0 0`).
The mingw executables also printed the same outputs under Wine. This proves the
candidate and isolates the initializer as the defect; it is not OWC evidence.

### 2. First wrong state, with file:line evidence

The frontend type is correct. `typeRegistryGetOrCreateArray` stores the exact
length and computes `arr_size = elem_ty.size * length` at
`sf/src/type_registry.zig:942-976`; array completion repeats that rule at
`:864-877`, and `type_resolver.zig:379-384` agrees. Length and frontend size are
therefore both 0, matching the probes.

The zero-child aggregate is also correct. In `classifyAgg`,
`const_init_eval.zig:489-515` sets `want = ap.length`, classifies at most `want`
children, and calls `tableFinishAgg(..., want)`. For D28, `want == 0`, the loop
at `:500-512` executes zero times, and `:514` records `child_count == 0`. That
is the faithful backend-neutral value tree for `[0]T{}`; it must not be
rewritten into a one-element logical array.

The `[1]` clamp is the intentional physical C model. `emitArrayType` reads the
same `ap.length` but selects `decl_len = 1` only when it is zero at
`c89_emit.zig:1733-1749`, specifically `:1745`. The emitted typedef is valid
C89 and supplies addressable storage for the existing pointer/slice and
`sizeof`-copy paths. The clamp does not alter `ap.length`.

**The first wrong state is therefore the emitted initializer in
`emitConstInitAgg`.** It writes `{ ` at `c89_emit.zig:2923-2924`; the array
branch at `:2926-2931` iterates `nd.child_count`, so D28 emits no element; the
common close at `:3025-3026` writes ` }`. Global const emission reaches this
function through `emitConstInitValue` at `:3091` after writing the declaration
and `= ` at `:3085-3090`. The result is the invalid empty list `{  }` beside a
valid one-element C typedef. No earlier pass has produced a wrong type, tree,
or storage declaration.

### 3. Root versus symptom; rejected symptom patches

The root is a C-representation mismatch local to const-init emission: logical
array length 0 correctly produces zero tree children, while physical C storage
length 1 requires at least one initializer item for OWC's C89 parser. The fix
must supply a zero value for the physical slot at the emission boundary. The
scratch candidate experiment changes exactly that state and no other.

Rejected alternatives:

1. **Remove the clamp / emit `typedef T Arr[0];`.** Rejected. A zero-length C
   array is not valid C89 and is not an OWC 1.9 fallback. It also changes the
   established physical `sizeof` and nested-byte-copy behavior, pointer/slice
   storage, and every zero-length C declaration rather than repairing only the
   bad initializer.
2. **Change semantic length 0 to 1.** Rejected. That would make `.len`,
   `@sizeOf`, bounds checks, iteration, and slicing observably wrong and would
   violate the public language contract.
3. **Synthesize one child in `classifyAgg`.** Rejected. The const tree describes
   logical values and is shared by value-copy classification. A fake child
   conflates that tree with C's storage placeholder and risks teaching other
   consumers that `[0]T` has an element. The physical exception belongs only in
   the C emitter; no `const_init_eval.zig` edit is needed.
4. **Drop the initializer or move it to runtime/`.bss` initialization.**
   Rejected as a Z98 representation change, not because C89 forbids it. C89
   permits a tentative definition with static zero initialization. Z98
   deliberately classifies this initializer as explicit const-init rodata;
   dropping it or moving it to `.bss` / `__module_init` would change the
   established const-init, linkage, and byte-emission model for no D28 reason.
5. **Write a flat textual `0` without type-directed zero emission.** Although C
   brace elision can make `{ 0 }` work for a struct element, F5 must produce the
   explicit scalar/aggregate forms already supported by the const-init zero
   policy: `{ 0 }` for scalar elements and `{ { 0 } }` for aggregate elements.
   This handles nested arrays/structs without duplicating a second zero-value
   rule or relying on fixture-specific layout.
6. **Keep the example-only `[1]T{zero}` + `[0..0]` workaround.** Rejected as a
   compiler fix. It changes source programs and leaves valid `[0]T{}` broken.

### 4. Doc truth and required post-fix edits

| Page | Current claim / truth gap | F5 disposition |
|---|---|---|
| `sf/docs/tech_docs/05_semantic_analysis.md:783` | Correctly says a `*[0]T` keeps frontend length 0 while its C typedef clamps to `[1]`; it does not state the direct `[0]T{}` const-init consequence. | Extend the note to distinguish the unchanged logical length from the C storage placeholder and its one zero initializer. No semantic rule changes. |
| `sf/docs/tech_docs/08_c89_emission.md:430` | **Incomplete/wrong for N=0:** the table says every array typedef is `[<len>]`, but actual emission clamps zero to `[1]`. The page does not document the zero-child aggregate emission rule. | Document `max(1,N)` only for the C typedef and the separate const-init rule: zero logical children, one type-directed C zero for the physical slot. Include scalar `{ 0 }` and aggregate `{ { 0 } }`; nonzero output stays unchanged. |
| `docs/reference/Language_Spec_Z98.md:35` | Accurately documents the pointer-slice `*[0]T` clamp, `.len == 0`, and index rejection; §1.4 documents legal empty slices but has no direct `[0]T` C-storage note. | Add the same direct-array C-model note: `[0]T` remains logical length 0, empty slicing stays unchanged, and C uses one zero-initialized storage slot. Public semantics do not change. |
| `docs/sf/manuals/en/vol4-03-pointers.html:358-360` | Accurate pointer-specific clamp note; it does not claim empty const initializers are valid. | **No F5 edit.** Avoid duplicating the general direct-array rule in a pointer-only page. |
| `docs/reference/c89_emission.md:137-151` | General positional global-initializer description is true but does not discuss the zero-length storage exception. | **No F5 edit** under the authorized file bound; the general positional rule remains true. F5's precise implementation contract belongs in tech doc 08 and the public C-model note in the language spec. |
| `docs/sf/QUICK_REF.md`, `docs/sf/AGENTS.md` | No D28 const-init contract or affected current count. | No edit; counts do not change in I5/F5. |
| `examples/torrent_example_defects.md:799-876`, fixture `NOTES.md`, and D28 index README | Accurately record current `{  }` emission, GCC/mingw acceptance, recorded OWC rejection, and example workaround. | Keep open and unchanged in F5. Closeout records resolution; do not edit durable fixture prose or describe the workaround as intended language behavior. |

### 5. Coverage: fixtures and gates that could move

F5 must first change only the D28 gate row to
`run_emit|0 | not_contains "{  }"` and watch the unfixed compiler fail that
emitted-C assertion. It must then require:

- Durable struct-element D28 builds and prints `0`; its typedef remains `[1]`,
  its initializer becomes `{ { 0 } }`, and no empty `{  }` remains.
- The scratch scalar-element probe builds and prints `0 0 0 0` with initializer
  `{ 0 }`. The independent struct probe and nested-array probe retain their
  exact baseline outputs. These are scratch checks; I5 authorizes no durable
  fixture addition or edit.
- The nested live-copy C retains the same `while (_i < sizeof(copy))` form and
  source/destination types. Only the global initializer line changes.
- `parsergap_zeroarr_slice_xmod`, `stdlib_ptrslice_ok_xmod`, and
  `stdlib_ptrarray_for_ok_xmod` retain the exact outputs in §1. All three are
  frozen-1124 entries and must have zero classification movement.
- `gate_const_rodata.sh` stays green. `stdlib_const_rodata_xmod` and
  `const_rodata_xmod_xmod` keep their outputs and byte-identical C/H, proving
  factoring the existing `CIE_ZERO` spelling does not churn nonzero aggregates.
- GCC and mingw full builds run the durable, scalar, struct, and nested cases.
  Strict C89 compile checks cover both scalar and aggregate candidate forms.
- The complete Common Battery Gate remains mandatory after F5. Compile-only
  corpus classification cannot prove that the physical initializer matches the
  clamp; emitted-C assertions and runtime slices/copies are both required.

### 6. Invariants

- C89 only; no zero-length C array, VLA, compound literal, new runtime helper,
  allocation, public ABI change, or semantic rejection.
- `ap.length`, frontend `@sizeOf`, `.len`, comptime/runtime bounds, and slice
  lengths stay exactly as they are. `[0]T{}` has zero logical elements and
  `[0..0]` stays empty.
- `emitArrayType` keeps the existing `[1]` storage clamp. The const tree keeps
  zero children. Only the C initializer gains a placeholder zero for the
  physical slot.
- Scalar-element output is `{ 0 }`; struct/array aggregate-element output is
  `{ { 0 } }`. All nonzero arrays and every existing `CIE_ZERO` consumer retain
  byte-identical spelling.
- Existing scalar loop bounds and nested `sizeof(destination)` copies remain
  unchanged. In particular, the nested zero-length probe continues to copy the
  existing clamped storage; F5 does not introduce a second copy policy.
- Global const linkage, rodata classification, pointer/slice storage, runtime
  output, Windows import sets, all eight dump pins, runtime goldens, and example
  behavior remain unchanged.
- No seed rotation, corpus/frozen-anchor/pin/golden rebaseline, durable fixture
  edit, ledger closeout, or change to D16-D26 behavior.

### 7. Couplings and duplicate-fix risk

D17/D25 share array-copy helpers and the zero-length signed-index guard, but
they own value transport, not static const-init. F5 must not edit those loops;
the nested `sizeof` probe is the non-regression boundary. D24 can reach static
const-init after semantic materialization, but its expected-type root is
separate and no D24 code or classification changes here.

D26/F4b share `emitConstInitValue` and `c89_emit.zig`; their function-value
naming/type rules are unrelated to the array arm. D22/D23 share the file only
for convention/call spelling. F5 must not touch signatures, calls, function
initializers, or global declaration linkage.

The one deliberate shared-code coupling is the existing `CIE_ZERO` rendering at
`c89_emit.zig:2745-2765`. Factoring that type-directed zero into a helper for
reuse by the zero-length array arm must be byte-neutral for all current
`CIE_ZERO` callers. `const_init_eval.zig` must not grow a parallel physical-zero
rule.

### 8. Frozen fix strategy for F5

Product-code scope is **`sf/src/c89_emit.zig` only**. The anticipated
`const_init_eval.zig` edit is unnecessary and unauthorized by this
investigation.

1. Factor the existing type-directed `CIE_ZERO` spelling into a small emitter
   helper (or an equivalent shared local path) that emits `0` for scalar types
   and `{ 0 }` for aggregate types. Route the existing `CIE_ZERO` arm through it
   without changing any current output.
2. In the array arm of `emitConstInitAgg`, when `ap.length == 0` and the
   invariant `nd.child_count == 0` holds, emit that zero once for `ap.elem`
   between the existing outer braces. Otherwise retain the existing child loop
   exactly. This produces `{ 0 }` for scalar elements and `{ { 0 } }` for struct
   or array elements, including copied/nested zero-length const trees.
3. Do not change `emitArrayType`, semantic array length/size, const-init
   classification, slicing, runtime array copies, global declarations, or any
   non-array aggregate arm.
4. Flip only D28's focused gate expectation to runtime `0` plus
   `not_contains "{  }"`; show RED before the emitter edit and GREEN after it.
   Run every baseline and scratch check in §5 and require nonzero const-init C
   to remain byte-identical.
5. Update exactly `sf/docs/tech_docs/05_semantic_analysis.md`,
   `sf/docs/tech_docs/08_c89_emission.md`, and
   `docs/reference/Language_Spec_Z98.md` as listed in §4. Do not edit the
   pointer manual, general C89 reference, fixture, ledger, counts, or seed.
6. Obtain the operator OWC 1.9 result in §10 before closeout. GCC/mingw/Wine
   results do not substitute for it.

This changes the first wrong emitted state and nothing upstream. It is a
structural C-storage rule, not a fixture special case.

### 9. Battery forecast

Intended emitted-C movement is limited to zero-length array const initializers:
the durable corpus fixture changes `{  }` to `{ { 0 } }`, and equivalent scalar
or nested scratch shapes change to their corresponding one-zero forms. D28
remains classification `OK`, prints `0`, and keeps its `[1]` typedef. No
nonzero const initializer changes.

No corpus classification, frozen-1124 row, stdlib/crosscheck result, eight-pin
dump, emit-support file, runtime golden, example-matrix result, Windows import,
or public ABI is expected to move. `parsergap_zeroarr_slice_xmod` and the two
pointer-slice fixtures keep their exact outputs; all existing nonzero const
rodata C stays byte-identical. Any other empty-initializer class, corpus row,
pin, golden, runtime result, or valid-C diff is STOP, not a rebaseline.

Because `c89_emit.zig` changes, F5 records hop1/hop2/hop3 and requires
hop2 == hop3. It then runs the focused checks, strict C89 and const-rodata
checks, full corpus/frozen comparison, eight pins, stdlib/crosscheck, emit
support, all compiler gates, closeout/goldens/example matrix, and the
Win32/Win9x paths in the Common Battery Gate. OWC's intended blocker-to-pass
movement is accepted only from the operator run.

### 10. Extra I5 answers

- **First wrong state: zero-child aggregate or `[1]` clamp?** Neither. Both are
  correct for their respective logical/physical models. The first wrong state
  is `emitConstInitAgg` emitting zero items for a one-slot C array at
  `c89_emit.zig:2923-2931,3025-3026`.
- **Exact C initializer for scalar and struct elements under OWC 1.9?** The F5
  contract is `{ 0 }` for `[0]i32{}` (C storage `int[1]`) and `{ { 0 } }` for
  `[0]Row{}` (C storage `Row[1]`); nested aggregate elements likewise use
  `{ { 0 } }`. These forms passed strict host C89 GCC/mingw checks. Actual OWC
  1.9 acceptance is still to be measured by the operator and is not inferred.
- **Can the fix preserve logical length 0, slicing, `sizeof` copies, and `[1]`
  storage?** Yes. The initializer-only rule does not touch any of them. The
  probes show logical length/frontend size 0, empty slices, and the unchanged
  nested C `sizeof(copy)` loop alongside the clamped typedef.
- **What OWC evidence exists, and what must the operator run?** Available
  target evidence is the recorded OpenWatcom 1.9 diagnostic
  `Error! Initializer list cannot be empty` in the D28 ledger and fixture NOTES.
  No raw candidate-acceptance log exists, and neither `wcc386` nor `owcc` is
  installed on this host. After F5, emit the durable struct case and the scalar
  scratch case with `-osw`, inspect for `{ { 0 } }` / `{ 0 }` and no `{  }`,
  transfer each complete output directory, run `C:\WATCOM\OWSETENV.BAT`, then
  `build_owc_nocrt.bat` (or the emitted `build_owc.bat` alias), and run the EXE
  on the OWC/Win98 authority. Require compile/link rc 0 and stdout `0` for the
  durable case and `0 0 0 0` for the scalar case. Archive the exact compiler
  output and run logs for closeout.
- **Rejected typedef-length change?** Removing `decl_len`'s zero-to-one clamp
  and emitting `[0]` is rejected: it is invalid C89, does not provide the
  existing physical storage, and would perturb pointer/slice and
  `sizeof`-based copies across every zero-length array instead of fixing the
  one bad initializer.

## Closing verdict and frozen F5 contract

**Verdict: GO for F5** under §8 and the limits below. No evidence contradicts
the known root. OWC signoff is a required later gate, not a reason to guess at a
different root now.

- Change only `sf/src/c89_emit.zig`: reuse the existing type-directed zero
  spelling and emit one zero for `ap.elem` when a zero-length const array has
  zero children. Keep the zero-child tree and `[1]` typedef. Make no
  `const_init_eval.zig`, sema, lowering, typedef-length, copy, linkage, or
  non-array aggregate change.
- Require scalar `{ 0 }` and struct/nested `{ { 0 } }`; durable D28 prints `0`
  with no `{  }`. Scalar/struct/nested/slice/`sizeof` scratch probes retain the
  exact §1 outputs and storage forms. Existing nonzero const-init output and
  every `CIE_ZERO` caller stay byte-identical.
- Flip only D28's gate to `run_emit 0 | not_contains "{  }"` and demonstrate
  RED→GREEN. Add/edit no durable fixture. Run GCC, mingw, Wine smoke, strict
  C89, pointer-slice controls, const-rodata controls, and the full Common
  Battery Gate. Any additional corpus/pin/golden/runtime/C movement is STOP.
- Update exactly `05_semantic_analysis.md`, `08_c89_emission.md`, and
  `Language_Spec_Z98.md`; make no pointer-manual, general-reference, fixture,
  ledger, count, or seed edit in F5.
- Operator must compile/link and run both struct- and scalar-element `-osw`
  outputs with OWC 1.9 and archive the logs before D28 closeout. GCC/mingw/Wine
  is supporting evidence only. No `[0]` typedef, semantic length change,
  synthetic const-tree child, source workaround, rebaseline, or seed rotation is
  authorized.

## D22 — OpenWatcom bare/cdecl function-pointer types

**Verdict: GO for F6, only under the frozen contract below.** The frontend
models cdecl correctly as the absence of the stdcall bit. The first wrong state
is the emitted C fn-pointer typedef: `emitFnPtrType` writes `Z98_STDCALL ` only
inside its stdcall arm and emits nothing for the bare/cdecl arm. OWC 1.9
therefore applies `__watcall` (its default), not cdecl. F6 belongs in
`c89_emit.zig` plus a `Z98_CDECL` support macro. It must not add a registry
convention bit, change `Z98_STDCALL`, or touch the z9gb stdcall workaround.
Host GCC/mingw evidence is supporting only; the OWC 1.9/Win98 run remains an
operator-hardware gate.

### Investigation baseline

- Pre-task HEAD/base for I6: `35566c0c6c2f85f19d747029f12c971cb36cf905`.
- Tracked worktree is clean; ignored `.zig1_*` spill files are outside the
  commit and were not deleted or cleaned.
- Compiler: `/tmp/pxfix_close/zig1_5_clean`, md5
  `a2fc81055dc1cb7a67099fe3934d22ee` (seed v153 fixed point).
- Commands ran from the worktree. Generated C, binaries, and scratch sources
  are under `/tmp/d22_baseline/`, `/tmp/d22_controls/`, `/tmp/d22_emit/`,
  `/tmp/d22_varargs/`, and `/tmp/d22_pinprobe/`; no product source, durable
  fixture, seed, or ledger changed.
- The D22 baseline is Linux rc 0 with stdout `5`, matching the gate row
  `D22|repro/compiler_defects/D22_owc_bare_fnptr/main.zig|run|5`.
- `bash scripts/compiler/gate_compiler_defects.sh /tmp/pxfix_close/zig1_5_clean`
  passed all current rows (`DEFECT GATE OK`).
- `bash scripts/check_emit_support.sh /tmp/pxfix_close/zig1_5_clean` passed
  9/9 support files; emitted `zig_compat.h` is byte-identical to
  `sf/src/include/zig_compat.h`.
- A scratch macro check compiled the selected `Z98_CDECL` form with host
  `gcc -m32 -std=c89 -pedantic-errors` and `i686-w64-mingw32-gcc` (both rc 0;
  the mingw executable also ran rc 0 under Wine). This is not OWC evidence.
- The four fast `--dump-c89 --lib-dir <seed-lib>` pin dumps reproduce the
  recorded md5s exactly (mud_server `59500217...`, game_of_life `906dbec2...`,
  lisp_interpreter_curr `8e80d339...`, json_parser `c0192d5e...`) and contain
  7/6/7/6 bare fn-pointer typedefs respectively, confirming the expected pin
  movement in §9.

### 1. Shapes: failing input, controls, and adjacent variants

The durable input is `repro/compiler_defects/D22_owc_bare_fnptr/main.zig`:
`fn add(a: i32, b: i32) i32`, then
`const f: fn (i32, i32) i32 = add; std.io.printInt(f(2, 3));`. It is correct on
Linux and prints `5`, but the emitted typedef is:

```c
/* /tmp/d22_baseline/zig_special_types.h:163-166 */
#ifndef ZIG_FNPTR_zT_DDF5E411_FP_int_int_int
#define ZIG_FNPTR_zT_DDF5E411_FP_int_int_int
typedef int (*zT_DDF5E411_FP_int_int_int)(int, int);
#endif /* ZIG_FNPTR_zT_DDF5E411_FP_int_int_int */
```

The value and indirect call are `/tmp/d22_baseline/main_CE9DD6B3.c:9,18-23`:
`f = zT_1; ... zT_9 = f((int)((int)zT_5), (int)((int)zT_7));`. The indirect
callee expression is therefore a bare C fn pointer whose convention is the
target compiler's default.

Controls and adjacent variants at baseline:

| Shape | Baseline evidence | Contract |
|---|---|---|
| `callconv_default_cdecl_xmod` | builds, stdout `callconv default` | default cdecl extern declaration stays unchanged |
| `callconv_explicit_cdecl_xmod` | builds, stdout `callconv explicit cdecl` | explicit cdecl extern declaration stays unchanged |
| `callconv_cdecl_fnptr_xmod` | `main_42AD1EE9.c:6` `zT_1 = zF_79F0B007_z98_cdecl_probe;`; `zig_special_types.h:21` bare `typedef void (*...FP_void_int)(int);` | value emission stays uncast/mangled; only the typedef gains `Z98_CDECL` |
| `callconv_mixed_fnptr_typedef_xmod` | two typedefs: bare `FP_void_int` at `:21`, `FS_void_int` with `Z98_STDCALL` at `:25` | keep exactly one stdcall typedef; add cdecl only to the bare one |
| `callconv_stdcall_fnptr_xmod` | `main_120EC23D.c:6` `zT_1 = ((...FS_void_int)z98_stdcall_probe);` | `Z98_STDCALL` arm and use-site cast unchanged |
| `callconv_stdcall_decl_xmod` | emitted `int MessageBoxA();` plus use-site cast to `FS_int_void__unsign`; no forced `Z98_STDCALL` prototype | D23/header-call path unchanged |
| `callconv_stdcall_variadic_green_xmod` | rc 2, `error[3012]` variadic stdcall | unchanged |
| `fn_varargs_unsupported` | dump rc 0; `main_8093FD60.h:9` `int printf(unsigned char*, ...);`; empty `FNPTR_*_FN_...` guard with no typedef body | variadic extern prototype path unchanged |
| direct function definition | `main_CE9DD6B3.c:3` `int zF_3B391274_add(int a, int b)` | `emitCallConv` unchanged; no token on cdecl definitions |
| adjacent pin programs | mud_server/game_of_life/lisp_interpreter_curr/json_parser each emit generated bare fn-pointer typedefs in `--dump-c89` | eight pin dumps are expected to move; see §9 |

No baseline shape contradicts D22: cdecl-valued calls work on GCC/mingw because
those compilers default to cdecl; OWC does not.

### 2. First wrong state, with file:line evidence

The parser already distinguishes only cdecl and stdcall:
`sf/src/parser.zig:1750-1762` sets `CALL_CONV_CDECL=0` and
`CALL_CONV_STDCALL=1`, and `parserParseFnType` at `:1332-1374` records only a
stdcall AST flag at `:1370-1372`. A bare type is cdecl by absence.

The resolver preserves that model: `sf/src/type_resolver.zig:2174-2175` leaves
`fnt_conv=0` unless the stdcall flag is set, then `:2212-2215` calls
`typeRegistryGetOrCreateFn` and marks the fn type pointer-used. The registry
also has only two convention-relevant flags, `FN_FLAG_VARIADIC=1` and
`FN_FLAG_STDCALL=2` (`sf/src/type_registry.zig:89-90`); `:1046` maps call-conv
1 to the stdcall bit. The C type name at `:660-672` is `F_S_` for stdcall,
`F_P_` for the pointer-used flag, otherwise `F_N_`; there is no cdecl name
because cdecl is the absence of stdcall. Sema's fn-pointer signature
comparison tests `(flags_packed & 3)` at
`sf/src/semantic_analyzer.zig:6081-6093`, i.e. the variadic and stdcall bits
together, not a convention-only field; cdecl remains the absence of the
stdcall bit.

**The first wrong state is `emitFnPtrType` at `sf/src/c89_emit.zig:1812-1846`.**
Its convention write is exactly `:1819-1823`:

```zig
if ((fp.flags_packed & type_mod.FN_FLAG_STDCALL) != 0) {
    var cc: []const u8 = "Z98_STDCALL ";
    bufferedWriterWrite(&emitter.writer, cc);
}
```

There is no `else`, so a bare/cdecl fn type is printed as
`typedef int (*zT_...)(int, int);`. The emitter is the first pass that loses the
required explicit spelling; all upstream stages correctly treat the type as
cdecl. The support header has no cdecl macro either:
`sf/src/emit_support.zig:90-96` (canonical `sf/src/include/zig_compat.h:73-79`)
defines only `Z98_STDCALL`.

### 3. Root versus symptom; rejected symptom patches

The root is an omission at the C-spelling boundary, not a wrong Z98 type. OWC
1.9's default convention is `__watcall`, not cdecl. The Open Watcom C guide
(`cguide.html:4400-4414`, cloned only into `/tmp/owc-docs`) documents
`__cdecl` and the predefined aliases `cdecl`/`_cdecl`/`_Cdecl`;
`cguide.html:895,1368` and `clr.html:5639` identify `__watcall` as the default.
The existing z9gb fault record independently confirms the consequence:
OpenWatcom `wcc386` defaulted a bare fn pointer to register arguments while
gcc/mingw defaulted to cdecl (`examples/z98/z9gb/KNOWN_GAPS.md` §3.1). The fix
must make the intended cdecl convention explicit in the emitted typedef.

Rejected alternatives:

1. **Rely on the compiler default.** Rejected. That is the defect: OWC defaults
   to `__watcall`; GCC/mingw happen to default to cdecl and hide it. A fix that
   only changes tests or documentation leaves the OWC indirect call wrong.
2. **Model every C type / add a cdecl bit to the type registry, parser, sema,
   lowering, and LIR.** Rejected. The frontend already represents cdecl as the
   absence of `FN_FLAG_STDCALL`, and sema/LIR/type dedup/name spelling all rely
   on that. Adding a second convention bit would churn `F_N_`/`F_P_`/`F_S_`
   names, type identity, signature matching, call records, and the stdcall
   workaround for no type-modeling gain.
3. **Hardcode `__cdecl` in the emitter.** Rejected. It is invalid on non-Windows
   gcc (which needs `__attribute__((cdecl))`) and would duplicate target
   knowledge already centralized in `zig_compat.h`.
4. **Use `_cdecl` as the primary token.** Rejected in favor of the documented
   `__cdecl` keyword. OWC and MSVC accept `__cdecl` directly; OWC's `_cdecl` is
   a predefined compatibility macro, not a stronger spelling.
5. **Emit the token only for the D22 fixture, only for Windows, or only for
   indirect-call sites.** Rejected. `emitFnPtrType` has no fixture/call-site
   identity, every bare fn-pointer typedef has the same ABI gap on OWC, and
   target-conditioned Z98 semantics would make the same program's type
   convention depend on the backend.
6. **Change OWC's default with `-ecC` or a build-script option.** Rejected as
   outside the language contract: it would change unrelated code, would not
   travel with the emitted type, and would not fix users' own OWC builds.
7. **Add `...`/variadic handling in this fix.** Rejected. Variadic fn-pointer
   types are parse-rejected (`parser.zig:1339-1343`), variadic stdcall is
   sema-rejected (`semantic_analyzer.zig:6185-6189`), and variadic extern
   prototypes use a separate header path. D22 changes only the convention token.

### 4. Doc truth and required post-fix edits

| Page | Current claim / truth gap | F6 disposition |
|---|---|---|
| `sf/docs/tech_docs/08_c89_emission.md:435` | Table says `fn_type` emits `typedef <ret> (<Z98_STDCALL >*<cname>)(<params>);` and shows only the stdcall token. It omits the bare/cdecl arm entirely. | Document `Z98_CDECL` on bare/cdecl fn-pointer typedefs, with `Z98_STDCALL` retained only for stdcall. |
| `sf/docs/tech_docs/08_c89_emission.md:1553-1557` | Calling-convention paragraph says `emitFnPtrType` emits the `Z98_STDCALL` fn-pointer typedef (`FS_...`) and that `Z98_STDCALL` is the only convention macro. | Add the bare/cdecl `Z98_CDECL` typedef rule; keep the stdcall/use-site-cast description unchanged. |
| `sf/docs/tech_docs/08_c89_emission.md:1464` | Support-file row lists `Z98_STDCALL` but not `Z98_CDECL`. | Add `Z98_CDECL` to the `zig_compat.h` description. |
| `sf/docs/tech_docs/10_c_runtime.md:37` | The `zig_compat.h` macro table has only the `Z98_STDCALL` row; after F6 the same header also defines `Z98_CDECL`. | **F6 edit:** add a `Z98_CDECL` row: empty on non-Win32, `__cdecl` on MSVC/Watcom, `__attribute__((cdecl))` otherwise; used on emitted bare/cdecl fn-pointer typedefs. |
| `docs/reference/c89_emission.md:298` | **Stale/wrong:** “Custom calling conventions ... are currently ignored and fallback to the default `__cdecl` for MSVC 6.0.” Extern stdcall and fn-pointer conventions are implemented; bare fn-pointer typedefs now carry explicit cdecl. | Replace with the current extern/fn-pointer convention model and the explicit-cdecl C contract. |
| `docs/design/C89_Codegen.md:520` | **Stale/wrong:** “Calling Convention: Defaults to `__cdecl`. Custom calling conventions are not supported.” | State that cdecl is the language default, stdcall is supported on extern/fn-pointer types, and fn-pointer typedefs spell the convention explicitly. |
| `docs/sf/manuals/en/vol5-11-c-interop.html:265-283` | Shows only the `Z98_STDCALL` macro block and says Windows gets “the toolchain's own spelling”; it does not mention explicit cdecl on bare fn-pointer typedefs. | Add the `Z98_CDECL` macro block and note that a bare fn pointer is explicitly cdecl on every target (empty off Windows because cdecl is the platform default). |
| `docs/sf/QUICK_REF.md:261-264` | The convention summary describes only `Z98_STDCALL` and says non-Windows stdcall emission is empty. | Add `Z98_CDECL` beside `Z98_STDCALL`; keep the existing stdcall statement. |
| `docs/sf/manuals/en/vol3-08-win9x.html:320-325` | The Win9x target-guard excerpt shows only the `Z98_STDCALL` block from `zig_compat.h`; after F6 the header also defines the sibling `Z98_CDECL` macro. The surrounding prose makes no exhaustive “only macro” claim, but the excerpt becomes incomplete. | **F6 edit:** add the `Z98_CDECL` block beside `Z98_STDCALL` (same guard order; empty off Windows). |
| `docs/sf/manuals/en/vol3-11-talking-to-c.html:287-333` | The prose accurately explains cdecl as the C default and stdcall as Win32, and does not claim bare fn-pointer typedefs are already explicit. | No F6 edit required for the prose. |
| `docs/sf/manuals/en/vol3-11-talking-to-c.html:334-340` | The emitted-`zig_compat.h` macro block shows only `Z98_STDCALL`; after F6 the header also defines `Z98_CDECL`, and this C-interop page is the natural place to state the bare fn-pointer rule. | **F6 edit:** add the `Z98_CDECL` block and state that bare/cdecl fn-pointer typedefs carry it explicitly. |
| `docs/reference/Language_Spec_Z98.md:370,575` | Accurately says cdecl is the default and conventions are carried by `extern` strings / fn-pointer types; it makes no C-token claim. | No F6 edit required. |
| `docs/reference/function_signatures_c89.md` | Contains no calling-convention or fn-pointer-token claim. | No F6 edit. |
| `examples/torrent_example_defects.md:424-438`, fixture `NOTES.md` | Correctly records D22 as open and describes the expected explicit-cdecl contract. | Keep open in I6; close only after F6/operator evidence. Do not rewrite the durable repro in I6. |

F6 must also keep the canonical support snapshot in sync:
`sf/src/emit_support.zig` (hand-written bytes) and
`sf/src/include/zig_compat.h` are checked byte-for-byte by
`scripts/check_emit_support.sh`. The current plan's Task 13 file list already
includes `sf/src/include/zig_compat.h` and the approved eight-pin rebaseline in
`scripts/compiler/gate_lower_depth.sh`; F6 must land both with the emitter/macro
change.

### 5. Coverage: fixtures and gates that could move

F6 must first change only the D22 gate row to the fixed contract, for example
`run_emit|5 | contains "(Z98_CDECL *zT_DDF5E411_FP_int_int_int"`, and watch
the unfixed compiler fail that emitted-C assertion. This pins the typedef
token, not the `Z98_CDECL` macro definition. It must then require:

- D22 builds and prints `5`; its emitted typedef becomes
  `typedef int (Z98_CDECL *zT_DDF5E411_FP_int_int_int)(int, int);`; no stdcall
  token appears on that typedef.
- `callconv_default_cdecl_xmod` and `callconv_explicit_cdecl_xmod` keep their
  exact stdout and build results.
- `callconv_cdecl_fnptr_xmod` keeps `zT_1 = zF_..._z98_cdecl_probe;` with no
  cast; only its bare typedef gains `Z98_CDECL`.
- `callconv_mixed_fnptr_typedef_xmod` still emits exactly two typedefs: the
  cdecl one gains `Z98_CDECL`, the stdcall one keeps `Z98_STDCALL`.
- `callconv_stdcall_fnptr_xmod`, `callconv_stdcall_decl_xmod`,
  `callconv_nonpub_stdcall_xmod` (its existing baseline reject unless fixed
  elsewhere), and the z9gb stdcall ABI controls are unchanged.
- `callconv_stdcall_variadic_green_xmod` still rejects with `error[3012]`;
  `fn_varargs_unsupported` still emits `int printf(unsigned char*, ...);`
  without a new fn-pointer typedef body or convention change.
- `fnptr_opt_aggregate_*`, `typealias_fn_xmod`,
  `emission_opt_fptr_wrap_xmod`, and all existing `callconv_*` fixtures retain
  their expected outcomes.
- Strict C89, warning-clean, Windows-compat, emit-support, and the complete
  Common Battery Gate remain mandatory.

### 6. Invariants

- C89 emission only. No new language semantics, typedef name, ABI, runtime
  helper, or libc dependency.
- The parser, resolver, type registry, sema, lowering, and LIR stay unchanged.
  In particular, cdecl remains the absence of `FN_FLAG_STDCALL`; do not add a
  second convention bit or change `F_N_`/`F_P_`/`F_S_` names.
- `Z98_STDCALL` bytes and expansion stay exactly as they are. The stdcall
  branch of `emitFnPtrType` and `emitCallConv` are untouched. No change to
  `callconv_stdcall_*`, `Z98_STDCALL` typedefs, use-site casts, or z9gb's
  explicit stdcall workaround.
- Only bare/cdecl fn-pointer typedefs emitted by `emitFnPtrType` gain the
  `Z98_CDECL ` token. Function definitions and extern declarations keep using
  `emitCallConv`; their cdecl output is unchanged.
- Variadic rules are unchanged: no parser/sema rule changes, no `...` changes,
  no variadic-fn-pointer support added.
- Linux/GCC/mingw runtime behavior stays identical (same stdout, same calls);
  the macro is empty off Windows because cdecl is the platform default there.
  The emitted source still carries the `Z98_CDECL` token.
- `callconv_cdecl_fnptr_xmod`'s value spelling, all existing typedef names,
  corpus/frozen classifications, stdlib results, runtime goldens, example
  outputs, and Windows import sets remain unchanged.
- The only expected emitted-C movement outside the focused D22 case is the new
  `Z98_CDECL` token on bare fn-pointer typedefs, the new support macro, and
  the eight authoritative dump pins that contain such typedefs.

### 7. Couplings and duplicate-fix risk

- **D23:** shares `c89_emit.zig` only at the convention/call boundary. D23 is
  the MinGW header-aware extern call/cast rule; a cdecl token cannot fix it and
  F6 must not touch `emitCalleeExpr`, `FS_...` use-site casts, header
  visibility, or `func_ref` name selection.
- **D26/F4/F4b:** shares fn types and `c89_emit.zig`. F4 marks unannotated
  module-const function values as function-pointer declarations; F4b handles
  same-module extern-bodied aliases. D22 must not change fn-pointer-used
  marking, alias naming, const-init, or extern-definition selection. Coordinate
  only the final emitted typedef spelling.
- **z9gb:** its dynarec uses explicit `extern "stdcall"` entries, `Z98_STDCALL`
  typedefs, and callee-clean glue. That is a workaround, not a D22 fix. F6 must
  leave it byte-identical; changing it would be a duplicate/conflicting fix.
- **Variadic/header path:** variadic extern prototypes and D23 header calls do
  not go through `emitFnPtrType`; keep them separate.
- **Support macro:** `Z98_CDECL` must be added beside `Z98_STDCALL` without
  reordering or changing the existing `Z98_ALIGN8`/`Z98_STDCALL` bytes.

### 8. Frozen fix strategy for F6

Product-code scope is `sf/src/c89_emit.zig`, `sf/src/emit_support.zig`, and the
canonical snapshot `sf/src/include/zig_compat.h`. No parser, resolver, registry,
sema, lowering, LIR, z9gb, fixture, or seed edit.

1. Add `Z98_CDECL` to `emitZigCompatHSupport` (and the same bytes to
   `sf/src/include/zig_compat.h`), mirroring the existing guard order:

   ```c
   #if !defined(_WIN32)
   #define Z98_CDECL
   #elif defined(_MSC_VER) || defined(__WATCOMC__)
   #define Z98_CDECL __cdecl
   #else
   #define Z98_CDECL __attribute__((cdecl))
   #endif
   ```

2. In `emitFnPtrType`, keep the stdcall branch exactly as it is and add the
   cdecl else arm before the `*`:

   ```zig
   if ((fp.flags_packed & type_mod.FN_FLAG_STDCALL) != 0) {
       ... "Z98_STDCALL " ...
   } else {
       ... "Z98_CDECL " ...
   }
   ```

   This produces `typedef int (Z98_CDECL *name)(int, int);` for D22 while
   leaving names, parameters, stdcall typedefs, and calls unchanged.

3. Flip only D22's focused gate row to the fixed emitted-C contract and show
   RED before the emitter edit, GREEN after it. Do not add or edit durable
   fixtures; the existing repro is sufficient.
4. Update the documentation pages listed in §4. Do not pre-document D22 as
   fixed in the ledger or fixture `NOTES.md`; close those in the later closeout.
5. Rebaseline the eight `gate_lower_depth.sh` dump pins as an explicitly
   expected D22 emission change, or obtain an explicit operator ruling to
   accept their movement. They cannot stay green by construction once the
   token is emitted; any other pin/corpus/golden movement is STOP.
6. Run D22, all `callconv_*` fixtures, variadic controls, z9gb ABI controls,
   strict C89, emit-support, the eight pins, and the complete Common Battery
   Gate before closeout. Obtain the operator OWC 1.9/Win98 result in §10.

### 9. Battery forecast

Intended emitted-C movement:

- Every bare/cdecl fn-pointer typedef emitted by `emitFnPtrType` gains the
  literal `Z98_CDECL ` token before `*`. In D22 that is the one
  `zT_DDF5E411_FP_int_int_int` typedef (plus the other five generated bare
  typedefs in the same dump).
- `zig_compat.h` gains the new `Z98_CDECL` block. `Z98_STDCALL` and every
  stdcall typedef/cast stay byte-identical.
- All four authoritative `--dump-c89` pin programs contain generated bare
  fn-pointer typedefs (mud_server, game_of_life, lisp_interpreter_curr,
  json_parser), so the eight md5 pins will move. This is expected, not a
  semantic regression; F6 must rebaseline or obtain the operator ruling.
- No corpus classification, frozen-1124 row, stdlib result, runtime golden,
  example stdout, Windows import set, or public ABI is expected to move.
- Linux runtime is unchanged in behavior because `Z98_CDECL` is empty there;
  the D22 program still prints `5`.

Because `c89_emit.zig` changes, F6 records hop1/hop2/hop3 and requires
hop2 == hop3. It then runs the focused checks, strict C89/warn-clean/Windows
gates, full corpus/frozen comparison, eight pins, stdlib/crosscheck, emit
support, closeout/goldens/example matrix, and the Win32/Win9x paths in the
Common Battery Gate. OWC's intended blocker-to-pass movement is accepted only
from the operator run.

### 10. Extra I6 answers

- **Exact token/spelling for OWC, MSVC 6, MinGW, and non-Windows?** OWC 1.9 and
  MSVC 6 accept the keyword `__cdecl`; OWC also predefines `cdecl`/`_cdecl` as
  aliases, but `__cdecl` is the explicit documented spelling. MinGW GCC uses
  `__attribute__((cdecl))` (modern MinGW also predefines `__cdecl`, but GCC
  3.4.2 should not rely on the macro). Non-Windows GCC uses an empty expansion
  because cdecl is the platform default; the emitted source still carries the
  `Z98_CDECL` token. This mirrors the existing `Z98_STDCALL` guard order.
  Host evidence: the macro compiled under `gcc -m32` and
  `i686-w64-mingw32-gcc` with `-std=c89 -pedantic-errors`; OWC/MSVC remain
  operator evidence.
- **Fix belongs in `emitFnPtrType`, a support macro, or the type registry?**
  Primarily `emitFnPtrType`, with the spelling centralized in the support
  `Z98_CDECL` macro (and its canonical `zig_compat.h` snapshot). No type
  registry edit: cdecl is already encoded as the absence of stdcall.
- **Does it affect stdcall, variadic, function definitions, or only bare
  fn-pointer typedefs?** Only bare/cdecl fn-pointer typedefs emitted by
  `emitFnPtrType`. The stdcall branch is unchanged. Function definitions and
  extern declarations use `emitCallConv` and are unchanged. Variadic
  fn-pointer types are parse-rejected; variadic stdcall is sema-rejected; and
  the supported variadic extern path is a header prototype that does not use
  `emitFnPtrType`. Do not add variadic handling in F6.
- **What OWC/Win98 evidence is required, and what is the fallback?** Emit D22
  with `-osw`, verify the typedef contains
  `typedef int (Z98_CDECL *...)(int, int);`, transfer the complete output,
  run `OWSETENV.BAT` + `build_owc_nocrt.bat`, and run the EXE on OWC 1.9/Win98.
  Require compile/link rc 0 and stdout `5`, plus the `callconv_*`/z9gb ABI
  controls. If the hardware leg is unavailable, F6/D22 cannot close: GCC,
  mingw, and Wine are supporting only because they default to cdecl and cannot
  exercise OWC's `__watcall` default. There is no alternative host authority.
- **Rejected “rely on the default” and “model every C type” approaches?**
  “Rely on the default” is the defect: OWC defaults to `__watcall`, so the
  indirect call still uses the wrong ABI. “Model every C type” means adding a
  cdecl bit/name and threading it through parser, resolver, registry, sema,
  lowering, and LIR; it is unnecessary because cdecl is already the absence of
  stdcall, and it would churn type identity, signature matching, names, and the
  z9gb stdcall boundary. The support macro plus the emitter else-arm is the
  minimal change at the first wrong state.

## Closing verdict and frozen F6 contract

**Verdict: GO for F6** under §8 and the limits below. The root is proven, the
token spelling is documented by Open Watcom, and no evidence points to an
upstream type-model defect. OWC signoff remains a required later gate.

- Change only `sf/src/c89_emit.zig`, `sf/src/emit_support.zig`, and the
  canonical `sf/src/include/zig_compat.h`: add `Z98_CDECL` and emit it as the
  else arm of `emitFnPtrType`'s stdcall test. Do not add a registry convention
  bit or touch parser/resolver/sema/lowering/LIR/std/seed.
- Keep `Z98_STDCALL`, all stdcall typedefs/casts, `emitCallConv`, variadic
  rules, function definitions, and the z9gb stdcall workaround byte-identical.
- D22 must emit `typedef int (Z98_CDECL *zT_DDF5E411_FP_int_int_int)(int, int);`
  and still print `5`. All `callconv_*` fixtures, variadic controls,
  fnptr/aggregate fixtures, strict C89/warn-clean/Windows-compat gates,
  emit-support, z9gb ABI controls, and the Common Battery Gate must stay green.
- Flip only D22's gate to
  `run_emit 5 | contains "(Z98_CDECL *zT_DDF5E411_FP_int_int_int"` and
  demonstrate RED→GREEN. The assertion pins the emitted typedef token; a bare
  `contains "Z98_CDECL"` also matches the macro definition and is too weak.
  Add/edit no durable fixture.
- Update exactly the §4 documentation pages and keep the emitted/canonical
  `zig_compat.h` byte-identical. Rebaseline the eight expected dump pins or
  record the operator ruling; any other pin/corpus/golden/runtime/C movement is
  STOP.
- Operator must compile/link and run the `-osw` D22 output with OWC 1.9/Win98
  and archive the logs before D22 closeout. GCC/mingw/Wine is supporting
  evidence only. No “rely on the default”, registry-wide cdecl bit, hardcoded
  token, target-only emission, or OWC build-flag workaround is authorized.

## D23 — MinGW Win32 extern calls and incompatible casts

**Verdict: GO for F7, only under the frozen contract below.** The frontend and
the stdcall type are correct. The first wrong state is the emitted callee
expression: `emitCalleeExpr` casts every stdcall callee to the generic `FS_...`
fn-pointer typedef even when the call-site module's emitted header supplies the
real Win32 prototype. F7 belongs in `c89_emit.zig` and must select a direct C
call only when the exact declaring header is visible; otherwise it keeps the
cast. The GCC 3.4.2/P4 run is an operator gate, not a host-side claim.

### Investigation baseline

- Pre-task HEAD/BASE for I7: `8c3b3d52a2ae2512a676c12d92af832dbb55c7b2`.
- Compiler: `/tmp/pxfix_close/zig1_5_clean`, md5
  `a2fc81055dc1cb7a67099fe3934d22ee` (seed v153 fixed point).
- `bash scripts/compiler/gate_compiler_defects.sh /tmp/pxfix_close/zig1_5_clean`
  passed with D23 still pinned to the header-less cast:
  `D23|repro/compiler_defects/D23_mingw_fnptr_cast/main.zig|emit_contains|FS_`.
- Scratch generated C, probes, and binaries are under `/tmp/d23_i7/`; no
  product source, durable fixture, seed, ledger, or unrelated doc changed.
- Host `i686-w64-mingw32-gcc`/Wine probes are supporting evidence only. They
  can reproduce the modern warning and object shape, but not GCC 3.4.2's
  `int $5` replacement.

### 1. Shapes: failing input, controls, and adjacent variants

The durable input is `repro/compiler_defects/D23_mingw_fnptr_cast/main.zig`: it
declares `extern "stdcall" fn CreateFileA(...)` and calls it, with no
`@cInclude`. `--check` and `-osw --output-dir` both succeed. Generated C:

```c
/* /tmp/d23_i7/minimal/main_17A30FDE.c:2,35 */
void* CreateFileA();
...
zT_23 = ((zT_04A29DB2_FS_void__unsigned_c)CreateFileA)(...);
```

```c
/* /tmp/d23_i7/minimal/zig_special_types.h:19-22 */
typedef void* (Z98_STDCALL *zT_04A29DB2_FS_void__unsigned_c)(
    unsigned char*, unsigned int, unsigned int, void*,
    unsigned int, unsigned int, void*);
```

The minimal repro therefore pins the header-less cast, not the fix. A scratch
header-covered probe (`/tmp/d23_i7/hc/main.zig`) adds
`@cInclude("<std_os_prelude.h>")`; its emitted header includes the prelude,
which includes `<windows.h>` under `_WIN32`:

```c
/* /tmp/d23_i7/hc/main_0824E664.h:4-6 */
#include "zig_compat.h"
#include "zig_special_types.h"
#include <std_os_prelude.h>
```

The call still uses the same generic cast
(`/tmp/d23_i7/hc/main_0824E664.c:34`). The header-less control
(`/tmp/d23_i7/hl/main.zig`) still emits `void* CreateFileA();` plus the cast.

The real program shape is `std_file`. Emitting
`repro/mi_matrix/stdlib_file_open_xmod/main.zig` with `-osw` produces
`std_file_66DF70F6.h:6` with `<std_os_prelude.h>` and these calls:

```c
/* /tmp/d23_i7/stdfile/std_file_66DF70F6.c */
:249 zT_47 = ((zT_04A29DB2_FS_void__unsigned_c)CreateFileA)(...);
:338 zT_24 = ((zT_4E5CC50D_FS_int_void__unsign)ReadFile)(...);
:396 zT_24 = ((zT_4E5CC50D_FS_int_void__unsign)WriteFile)(...);
:960 zT_38 = ((zT_4D39C164_FS_int_unsigned_cha)MoveFileA)(...);
```

Controls and adjacent variants:

| Shape | Baseline evidence | Contract |
|---|---|---|
| Durable D23 `main.zig` (no include) | old-style `void* CreateFileA();` + `FS_...` cast | keep cast |
| Scratch `<std_os_prelude.h>` probe | prelude/`windows.h` visible, still cast | direct call |
| Scratch `<stdio.h>`-only probe | only `<stdio.h>` visible, still cast | keep cast; stdio is not proof |
| `callconv_stdcall_decl_xmod` (`MessageBoxA`) | header-less `int MessageBoxA();` + `FS_int_void__unsign` cast | unchanged |
| `std_file`/`std_file_pal` | prelude visible, Win32 calls still cast | direct call for mapped imports |
| `std_ddraw_pal`/`std_dsound_pal`/`std_dinput_pal`/`std_gfx_pal` | direct `<windows.h>`/DirectX headers | direct call for mapped imports |
| z9gb `dynarec/cache.zig` | closure `cache → ctx → cpu/mmu → cart → std_time → <std_time_prelude.h> → <windows.h>`; imports `VirtualAlloc`/`VirtualFree`/`FlushInstructionCache`/`GetCurrentProcess` | direct call (operator-approved) |
| z9gb `emu.zig`/`input_config.zig` | closure reaches `std_file → <std_os_prelude.h>`; no local top-level stdcall externs | header-covered battery context; movement comes from included modules |
| z9gb `platform/win32.zig` | direct `<windows.h>`, `<mmsystem.h>`; `timeBeginPeriod`/`timeEndPeriod` | direct call (operator-approved) |

### 2. First wrong state, with file:line evidence

`sf/src/c89_emit.zig:2055-2076` `emitCalleeExpr` is the first wrong state.
Its stdcall arm at `:2061-2072` is unconditional:

```zig
if ((fp.flags_packed & type_mod.FN_FLAG_STDCALL) != 0) {
    var cname = getCTypeName(reg, emitter.mangler, fn_type_id);
    ... "((" ... cname ... ")" ... name ... ")" ...
    return;
}
```

The function receives only `fn_type_id` and `name`. It does not receive the
call-site module, the extern fact, or a header/prototype predicate, so it
cannot distinguish `std_file`'s header-covered `CreateFileA` from the durable
header-less fixture. The callers already hold the missing facts:
`emitter.current_fn.module_id` is the call-site module; `call_direct` has
`c.is_extern`/`c.name_id` (`c89_emit.zig:8484,8537,8556,8573,8581,8596`);
`tail_call` has `tc.is_extern`/`tc.callee` (`:8630`); `func_ref` has
`fr_is_extern`/`fr.name_id` (`:9205-9221`).

`emitFnPtrType:1812-1846` correctly builds the Z98-typed `FS_...` typedef, and
`emitExternDeclFor:2217-2251` / `moduleClosureHasCIncludes:2254-2288` correctly
use the coarse include-closure fact only to suppress old-style fallback extern
declarations. The wrong choice is selecting the cast at a call site where the
real prototype is visible; no earlier pass produced a wrong type or call.

### 3. Root versus symptom; rejected patches

The root is extern-call selection, not control flow, block layout, bounds
checks, stack probing, optimization, or symbol collisions. The emitted module
`.h` already establishes exactly what the C compiler sees, and each module `.c`
includes that `.h` first (`emitModuleHeader:2625-2658`,
`emitModuleHeaderFile:3135-3233`).

Rejected alternatives:

1. **Scalar C aliases only.** `c_char` already exists, but adding
   `c_ulong`/`c_long`/`c_uint`/`c_void` only improves some scalar spellings. It
   cannot model `LPSECURITY_ATTRIBUTES`, `LPOVERLAPPED`, or DirectX/COM struct
   pointers with exact C typedef names, and it does not establish that the C
   compiler has a prototype at all.
2. **Blanket direct-call all stdcall externs.** Rejected. Header-less externs
   have no prototype; direct-calling them falls back to an implicit/old-style
   declaration with the default cdecl symbol/ABI. The host probe shows the
   header-less direct call references undecorated `_CreateFileA`, while the
   header-covered call references `__imp__CreateFileA@28`. That would trade a
   GCC 3.4.2 trap for a stack/ABI failure.
3. **Use `moduleClosureHasCIncludes` at the call site.** Rejected. It returns
   true for any `@cInclude` in the closure, so `<stdio.h>` would authorize a
   direct `CreateFileA` call. That is exactly the coarse predicate the spec
   forbids.
4. **Remove the cast everywhere / change all stdcall callees to direct calls.**
   Rejected: breaks the header-less fallback and the pinned
   `callconv_stdcall_decl_xmod` behavior.
5. **Fixture/hash special case.** Rejected: the real `std_file` and PAL imports
   must move, and temp names are not a contract.
6. **Emit a second convention-bearing prototype.** Already rejected by the
   operator Option-B ruling; it conflicts with the OS headers.
7. **Chase control-flow shapes or GCC flags.** Already ruled out in the D23
   ledger; the C is UB independent of block layout, optimization, stack-probe,
   or bounds settings.

### 4. Doc truth and required post-fix edits

| Page | Current claim / truth gap | F7 disposition |
|---|---|---|
| `sf/docs/tech_docs/08_c89_emission.md:971` | `emitCalleeExpr` “casting a stdcall callee to its `FS_...` typedef” with no header-aware exception. | Document direct-call selection for header-covered Win32 externs and cast retention otherwise. |
| `sf/docs/tech_docs/08_c89_emission.md:1551-1557` | Calling-convention paragraph presents the use-site cast as the rule and says the OS header is the sole declaration source, but does not say the call is direct when that header is visible. | Add the header-covered direct-call arm; keep the no-second-prototype and header-less cast rules. |
| `sf/docs/tech_docs/08_c89_emission.md:651` | `.func_ref` row says stdcall casts to `FS_...`. | Clarify direct-call vs value/`func_ref` behavior under the frozen contract. |
| `sf/docs/tech_docs/08_c89_emission.md` §6 extern/`moduleClosureHasCIncludes` prose | Describes only fallback-declaration gating. | Document the separate precise named-header check used for direct calls; keep the coarse fallback function unchanged. |
| `docs/reference/c89_emission.md:281,297,572` | Extern/prototype/mangling prose does not state the stdcall call-selection rule. | Update only if the F7 file list keeps this reference current; no language change. |
| `docs/sf/QUICK_REF.md:265` | **Stale after F7:** unconditional Option-B use-site-cast rule. | Keep “no second prototype”, but amend: direct call when the declaring Windows header is visible; cast for header-less externs. |
| `sf/docs/tech_docs/13_windows_support.md:172` | Correct that `std_os_prelude.h` supplies real prototypes; silent on call selection. | Optional cross-reference; not required by the F7 file list. |
| `docs/sf/manuals/en/vol5-11-c-interop.html:363`, `vol3-11-talking-to-c.html:755` | Correctly warn that a bare extern does not emit a prototype. | No F7 edit; still true for header-less externs. Do not imply synthesized prototypes. |
| `examples/torrent_example_defects.md:440-546`, fixture `NOTES.md` | Correctly record D23 open and the direct-call workaround. | Keep open through I7/F7; close only after operator P4 evidence. |

### 5. Coverage: fixtures and gates that could move

F7 must keep the durable D23 header-less row green as the cast control, and add
a header-covered fixture that proves a direct call and the absence of that
call's generic `FS_...` cast. It must also run:

- `callconv_stdcall_decl_xmod` and `callconv_stdcall_fnptr_xmod`; all other
  `callconv_*` fixtures; the z9gb explicit stdcall ABI controls.
- Real `std_file` open/read/write/seek/size/mtime/dir paths (for example the
  `stdlib_file_*` fixtures), plus `std_os`, `std_time`, `std_page`, `std_stdin`,
  and the DirectDraw/DirectSound/DirectInput PAL paths. `std_net` uses
  `<net_prelude.h>` (winsock under `_WIN32`) and six `*_os` macro aliases; F7
  maps the winsock names/aliases and leaves `close_os` on its non-Win32 path,
  without regressing Windows/POSIX behavior.
- z9gb header-covered movement is expected under the operator ruling:
  `dynarec/cache.zig` direct-calls `VirtualAlloc`/`VirtualFree`/
  `FlushInstructionCache`/`GetCurrentProcess` through its
  `std_time_prelude.h` closure; `platform/win32.zig` direct-calls
  `timeBeginPeriod`/`timeEndPeriod`; `emu.zig`/`input_config.zig` are
  header-covered battery context via `std_file` (no local stdcall imports).
  `dynarec/dynarec.zig` has only the `GlueFn` fn-pointer type, and the
  `helpers.zig` stdcall functions are definitions, so neither changes call
  shape.
- `scripts/compiler/gate_win_compat.sh`,
  `scripts/win32_cross/check_win9x_imports.sh`, the `cross_*` scripts, and the
  full Common Battery Gate.
- The eight `gate_lower_depth.sh` pins. They use the default Linux target, so
  gating direct-call selection on `target_is_windows` must leave them
  byte-identical. Windows-target self-emission is expected to move by removing
  covered casts while keeping the same imports.

The new durable fixture is
`repro/compiler_defects/D23_mingw_fnptr_cast/header_covered.zig`: same
`CreateFileA` declaration/call as `main.zig`, plus
`@cInclude("<std_os_prelude.h>")`. `main.zig` remains the header-less control.

### 5.1 Exhaustive Win32 stdcall inventory (I7a)

Operator ruling: F7 maps **every** Win32 stdcall extern it can see, not a
minimum subset. Exact enumeration command:

```sh
grep -nE '^[[:space:]]*(pub )?extern "stdcall" fn [A-Za-z0-9_]+\(.*;' \
  sf/src/std_*.zig \
  examples/z98/z9gb/platform/win32.zig \
  examples/z98/z9gb/dynarec/cache.zig
```

This yields **158 declaration lines / 121 unique names**. The terminal-`;`
pattern excludes `const GlueFn = extern "stdcall" fn ...` (fn-pointer type),
`extern "stdcall" fn enumDeviceCallback(...) { ... }` (Z98 definition, not an
import), and struct-field fn-pointer ABI types. Header evidence was checked by
`grep -R -l -w --include='*.h' <symbol> /usr/share/mingw-w64/include`; every
core symbol below resolves to the shown subheader, all reachable through
`<windows.h>`. No symbol is unassignable.

Umbrella header legend: `windows` means `<windows.h>` (the exact mingw
declaration subheader is shown); `mmsystem`, `winsock`, `unistd` mean the
eponymous header. Disposition is **direct** only when F7's accepted provider
set for that header is visible in the call-site module closure; otherwise the
cast remains.

| Module | Symbol → declaring header | Disposition |
|---|---|---|
| `std_os_pal` | `GetCurrentDirectoryA` → windows(processenv.h); `GetModuleFileNameA` → windows(libloaderapi.h); `CreateProcessA`, `GetThreadContext`, `SetThreadContext`, `FlushInstructionCache`, `TerminateProcess` → windows(processthreadsapi.h); `WaitForDebugEvent`, `ContinueDebugEvent` → windows(debugapi.h); `ReadProcessMemory`, `WriteProcessMemory` → windows(memoryapi.h); `CloseHandle` → windows(handleapi.h) | direct via `<std_os_prelude.h>` |
| `std_file_pal` | `CreateFileA`, `ReadFile`, `WriteFile`, `FlushFileBuffers`, `GetFileAttributesA`, `DeleteFileA`, `FindFirstFileA`, `FindNextFileA`, `FindClose` → windows(fileapi.h); `MoveFileA` → windows(winbase.h); `CloseHandle` → windows(handleapi.h) | direct via `<std_os_prelude.h>`; primary acceptance |
| `std_time_pal` | `GetTickCount` → windows(sysinfoapi.h); `QueryPerformanceCounter`, `QueryPerformanceFrequency` → windows(profileapi.h) | direct via `<std_time_prelude.h>` |
| `std_page_pal` | `VirtualAlloc`, `VirtualFree` → windows(memoryapi.h) | direct via `<std_page_prelude.h>` |
| `std_stdin_pal` | `GetStdHandle` → windows(processenv.h) | direct via `<std_os_prelude.h>` |
| `std_net` | `htons`, `htonl`, `socket`, `bind`, `listen`, `setsockopt`, `closesocket`, `WSAStartup`, `WSACleanup`, `sendto`, `recvfrom`, `WSAGetLastError`, `ioctlsocket`, `gethostbyname`, `getsockopt`, `shutdown` → winsock; `accept_os`→`accept`, `connect_os`→`connect`, `send_os`→`send`, `recv_os`→`recv`, `select_os`→`select` → winsock via `net_prelude.h`; `close_os`→`close` → unistd/io.h (POSIX; Windows branch uses `closesocket`) | direct via `<net_prelude.h>` for winsock names; `close_os` has no Win32 direct disposition (keep cast/no Windows call path) |
| `std_ddraw_pal` | `GetModuleHandleA`, `LoadLibraryA`, `GetProcAddress`, `FreeLibrary` → windows(libloaderapi.h); `IsWindow`, `RegisterClassA`, `CreateWindowExA`, `DefWindowProcA`, `ShowWindow`, `UpdateWindow`, `SetForegroundWindow`, `DestroyWindow`, `UnregisterClassA`, `LoadCursorA`, `PeekMessageA`, `TranslateMessage`, `DispatchMessageA`, `PostQuitMessage`, `GetClientRect`, `ClientToScreen`, `AdjustWindowRect`, `SetWindowPos` → windows(winuser.h) | direct via `<windows.h>`/`<ddraw.h>` |
| `std_dinput_pal` | `GetModuleHandleA`, `LoadLibraryA`, `GetProcAddress`, `FreeLibrary` → windows(libloaderapi.h); `GetAsyncKeyState` → windows(winuser.h) | direct via `<windows.h>` |
| `std_dsound_pal` | `LoadLibraryA`, `GetProcAddress`, `FreeLibrary` → windows(libloaderapi.h); `QueryPerformanceCounter`, `QueryPerformanceFrequency` → windows(profileapi.h); `waveOutOpen`, `waveOutPrepareHeader`, `waveOutWrite`, `waveOutUnprepareHeader`, `waveOutReset`, `waveOutClose` → mmsystem | direct via `<windows.h>`/`<mmsystem.h>` (module also includes `<dsound.h>`) |
| `std_gfx_pal` | libloaderapi: `GetModuleHandleA`, `LoadLibraryA`, `GetProcAddress`, `FreeLibrary`; processenv: `GetEnvironmentVariableA`, `GetStdHandle`; sysinfoapi: `GetTickCount`; winuser: `IsWindow`, `IsWindowVisible`, `RegisterClassA`, `CreateWindowExA`, `DefWindowProcA`, `ShowWindow`, `UpdateWindow`, `SetForegroundWindow`, `GetForegroundWindow`, `SetWindowTextA`, `DestroyWindow`, `UnregisterClassA`, `LoadCursorA`, `PeekMessageA`, `TranslateMessage`, `DispatchMessageA`, `PostQuitMessage`, `PostMessageA`, `MsgWaitForMultipleObjectsEx`, `GetKeyState`, `GetClientRect`, `GetUpdateRect`, `ClientToScreen`, `AdjustWindowRect`, `SetWindowPos`, `SetWindowLongA`, `GetDC`, `ReleaseDC`, `MessageBoxA`, `OpenClipboard`, `EmptyClipboard`, `CloseClipboard`, `SetClipboardData`, `GetClipboardData`; wingdi: `GetDeviceCaps`, `FillRect`, `CreateSolidBrush`, `DeleteObject`, `GetStockObject`, `SelectObject`, `SetBkMode`, `SetTextColor`, `GetTextMetricsA`, `TextOutA`, `CreateCompatibleDC`, `CreateCompatibleBitmap`, `CreateBitmap`, `BitBlt`, `StretchDIBits`, `SetDIBitsToDevice`, `DeleteDC`; winbase: `GlobalAlloc`, `GlobalLock`, `GlobalUnlock`, `GlobalFree`, `GlobalSize` — all via windows | direct via `<windows.h>`/`<ddraw.h>` |
| z9gb `platform/win32.zig` | `timeBeginPeriod`, `timeEndPeriod` → mmsystem | direct via `<mmsystem.h>`/`<windows.h>` |
| z9gb `dynarec/cache.zig` | `VirtualAlloc`, `VirtualFree` → windows(memoryapi.h); `FlushInstructionCache`, `GetCurrentProcess` → windows(processthreadsapi.h) | direct via the `std_time_prelude.h` closure (`cache → ctx → cpu/mmu → cart → std_time`) |

All `std_gfx_pal` symbols above use `<windows.h>` as the accepted umbrella even
where the mingw declaration lives in `winuser.h`, `wingdi.h`, `winbase.h`,
`processenv.h`, `sysinfoapi.h`, or `libloaderapi.h`. `std_ddraw_pal`,
`std_gfx_pal`, `std_dsound_pal`, and `std_dinput_pal` include the Windows/DirectX
headers directly, so their accepted provider sets include those headers.

### 6. Invariants

- C89 only; no new language semantics, runtime helper, libc dependency, or
  public ABI.
- Header-less stdcall externs keep the old-style fallback declaration and the
  `((FS_...)name)(args)` cast. `callconv_stdcall_decl_xmod`, `func_ref` values,
  and the z9gb explicit stdcall workaround stay byte-identical.
- Header-covered Win32 stdcall externs emit `name(args)` and rely on the real
  header prototype. No second convention-bearing prototype is emitted.
- Non-Windows output is unchanged. Direct-call selection is Windows-target-only
  and requires the exact declaring header, not just any include.
- `Z98_STDCALL`, `emitCallConv`, `emitFnPtrType`, fn-type names/flags, variadic
  rules, and `moduleClosureHasCIncludes`' fallback semantics are unchanged.
- No sema, lowering, type-registry, seed, ledger, control-flow, or block-layout
  change. F7 adds only the focused fixture and gate expectation.

### 7. Couplings and duplicate-fix risk

- **D22:** cdecl spelling is a different predicate. F7 must not touch
  `emitFnPtrType`'s `Z98_STDCALL`/`Z98_CDECL` tokens or `emitCallConv`.
- **D26/F4/F4b:** `func_ref` shares `emitCalleeExpr`. F7 must not alter
  extern-alias naming or const-init. Keeping `func_ref` on its pinned cast path
  avoids D26 movement.
- **z9gb:** the dynarec's explicit `Z98_STDCALL`/callee-clean workaround is not
  a D23 fix; do not edit it. However the earlier “header-less z9gb” claim was
  wrong: `cache.zig` reaches `<windows.h>` via
  `cache → ctx → cpu/mmu → cart → std_time → <std_time_prelude.h>` and therefore
  direct-calls its four stdcall imports; `platform/win32.zig` directly includes
  `<windows.h>`/`<mmsystem.h>` and direct-calls `timeBeginPeriod`/
  `timeEndPeriod`; `emu.zig`/`input_config.zig` reach `<std_os_prelude.h>` via
  `std_file`. This movement is operator-approved. `dynarec.zig` only has the
  `GlueFn` fn-pointer type and `helpers.zig` has stdcall definitions, so their
  call shape does not change.
- **Extern fallback:** do not tighten `moduleClosureHasCIncludes` itself. It
  gates old-style fallback declarations for modules with no includes; changing
  it would perturb modules that include unrelated libc headers. Add a separate
  named-header helper.
- **`std_net` aliases:** the six `accept_os`/`connect_os`/`send_os`/`recv_os`/
  `close_os`/`select_os` externs are object-like macros defined after the
  includes. Any direct-call map must key the emitted name spelling or leave
  those calls on the cast; do not break the alias expansion.
- **Variadic path:** variadic stdcall is rejected; do not add handling.

### 8. Frozen fix strategy for F7

Product-code scope should remain `sf/src/c89_emit.zig`, plus the focused
fixture/gate/docs. No parser, resolver, sema, lowering, type-registry, seed,
z9gb, ledger, or unrelated doc edit.

1. Add the **exhaustive** per-symbol Win32 prototype-header mapping enumerated
   in §5.1 (or an equivalent per-extern header marker) keyed by the original
   extern name. This is not a minimum subset: every top-level stdcall extern
   import in the enumerated `std_*`/z9gb files must have an entry, including
   `std_net`'s winsock names/aliases, the `mmsystem` wave/time symbols, and the
   z9gb cache/platform imports. Map each to its real declaring header or
   accepted platform-prelude provider set. `close_os` has no Win32 direct-call
   disposition. Unknown/unmapped names fail closed to the cast.
2. Add `moduleClosureHasNamedHeader(module_id, required_header)`. It walks the
   **call-site** module's import closure, normalizes quoted/angle spellings,
   applies `target_is_windows`, honors `cincludeIsPosixOnly`, and treats the
   platform preludes as providers of the headers they include under `_WIN32`
   (`std_os_prelude.h`/`std_time_prelude.h`/`std_page_prelude.h`/
   `net_prelude.h` provide `<windows.h>`; `net_prelude.h` also provides
   `<winsock.h>`). It must not fall back to “any include”.
3. Thread the call-site module id, `is_extern`, and original name into
   `emitCalleeExpr`, or make the equivalent decision at each direct-call site.
   Direct-call only when the target is Windows, the fn type is stdcall, the
   callee is an actual extern (`is_extern == 1`), the name is mapped, and the
   call-site closure contains its declaring header. All other cases emit the
   existing `((FS_...)name)` cast.
4. Apply the decision to `call_direct`, `tail_call`, and their
   optional/error-union wrapper paths. Keep `func_ref` on its existing cast
   path unless a separate ruling extends the contract; this avoids D26
   movement.
5. Add `header_covered.zig` and gate it on a direct call plus the absence of
   that call's generic `FS_...` cast. Keep `main.zig` as the header-less cast
   control. Do not pre-close the ledger or fixture prose.
6. Update only the authorized docs listed in §4. Keep the ledger and z9gb
   notes open until operator P4 evidence and closeout.

### 9. Battery forecast

Intended emitted-C movement is limited to Windows-target calls whose real
declaring header is visible:

- Header-covered D23 and real `std_file` imports become direct
  `CreateFileA(args)` / `ReadFile(args)` / `WriteFile(args)` / `MoveFileA(args)`
  calls instead of `((FS_...)name)(args)`.
- Other mapped std/PAL imports with visible Windows/DirectX headers do the same,
  including the full §5.1 inventory (std_os/file/time/page/stdin, all
  DirectDraw/DirectInput/DirectSound/GDI imports, winsock names/aliases).
- z9gb header-covered movement is expected under the operator ruling:
  `dynarec/cache.zig` direct-calls its four mapped imports through
  `<std_time_prelude.h>`; `platform/win32.zig` direct-calls
  `timeBeginPeriod`/`timeEndPeriod`; `emu.zig`/`input_config.zig` are
  header-covered battery context via `std_file`. `dynarec.zig` (`GlueFn` type)
  and `helpers.zig` (stdcall definitions) keep their call shape.
- Header-less D23, `callconv_stdcall_decl_xmod`, `func_ref` values,
  `std_net`'s `close_os` non-Win32 path, and all non-Windows output keep the
  existing cast.

No corpus classification, frozen-1124 row, Linux dump pin, Linux runtime
golden, public ABI, or non-Windows output is expected to move. Windows-target
self-emission and Win9x import gates are expected to move only by removing
covered casts while retaining the same imports. Any Linux pin, header-less cast,
or non-Windows movement is STOP.

### 10. Extra I7 answers

- **Exact signal that the C compiler sees the real prototype:** the call-site
  module `.h` (included first by its `.c`) contains the exact declaring header
  directly or through a prelude, in the active Windows branch. F7 must require
  Windows target + named header in the call-site import closure + not
  POSIX-pruned. Host probe proof: with `<std_os_prelude.h>`, a direct call binds
  to `fileapi.h:53 CreateFileA`; without it, the same call is an implicit `int`
  declaration.
- **Is `moduleClosureHasCIncludes` sufficient:** no. It is "any include in the
  closure" and is correct only for suppressing fallback declarations. It would
  wrongly treat `<stdio.h>` as proof for a Win32 import. Use per-symbol/
  per-header precision; leave the coarse helper's fallback use unchanged.
- **Why the minimal D23 repro lacks the header; fixture to add:** it was authored
  to pin the cast shape and has no `@cInclude`, so it cannot validate the fix.
  Add `header_covered.zig` with `<std_os_prelude.h>` (and keep `main.zig` as the
  header-less control).
- **Does the fix cover `std_file` and other Win32 imports without
  direct-calling header-less externs:** yes for `std_file`/`std_file_pal`,
  `std_os`/`std_os_pal`, `std_time`, `std_page`, `std_stdin`, `std_net`'s
  winsock names/aliases, and the DirectX PAL modules, whose call-site closures
  contain the required headers. Yes, under the operator ruling, for z9gb
  `dynarec/cache.zig` (via `std_time_prelude.h`) and `platform/win32.zig`
  (direct includes); `emu.zig`/`input_config.zig` are header-covered battery
  context via `std_file` but have no local stdcall imports. `dynarec.zig`'s
  `GlueFn` type and `helpers.zig` definitions do not change. Header-less or
  unmapped externs, including `std_net`'s `close_os` non-Win32 path, keep the
  cast.
- **Rejected scalar-alias-only and blanket direct-call approaches:** scalar
  aliases cannot model struct-pointer prototypes or prove prototype visibility;
  blanket direct calls break ABI for header-less externs by using an implicit/
  default-cdecl declaration. Header-verified direct calls plus the header-less
  cast fallback are the frozen design.
- **P4/GCC 3.4.2 evidence required:** operator-only. Emit the fixed
  header-covered fixture and the real `std_file` (or z9gb headless file path)
  with `-osw`; transfer the complete output to the P4/Win98 machine; build with
  the documented MinGW CRT/nocrt scripts (or the project
  `build_mingw_full.bat`); archive GCC 3.4.2 warnings, object/EXE disassembly
  showing direct `call _CreateFileA@28`, `_ReadFile@20`, `_WriteFile@20`,
  `_MoveFileA@8` and no `int $5` for those sites; run the 9x import gate; and
  run the EXE on Win98 through the file open/read/write path without exception
  05H. Modern MinGW/Wine is supporting only and cannot substitute.

## Closing verdict and frozen F7 contract

**Verdict: GO for F7** under §8 and the limits below. The first wrong state is
proven, the header signal is locally reproducible, and the header-less fallback
is separately pinned. No STOP condition was found. P4/GCC 3.4.2 acceptance is an
operator gate and is not claimed here.

- Change only `sf/src/c89_emit.zig`, the focused D23 fixture/gate, and the
  authorized docs. Add the **exhaustive** per-symbol Windows prototype map from
  §5.1 and a precise named-header check; do not change
  `moduleClosureHasCIncludes` fallback semantics, type registry, parser,
  resolver, sema, lowering, `func_ref` naming, or z9gb sources.
- Direct-call only a Windows-target stdcall **extern** whose exact declaring
  header is visible in the call-site module closure; mapped+visible → direct,
  header-less/unmapped → existing `((FS_...)name)(args)` cast. Header-less
  `callconv_stdcall_decl_xmod`, D23 `main.zig`, `std_net`'s `close_os`
  non-Win32 path, and `func_ref` values stay unchanged.
- `std_file` open/read/write remains the primary acceptance; all mapped PAL
  imports emit direct calls where their prelude/header is visible, and the
  operator-approved z9gb movement (`cache.zig`, `platform/win32.zig`) is in the
  forecast. Linux-target output, the eight dump pins, and all non-Windows
  behavior stay byte-identical.
- Add `header_covered.zig` with `<std_os_prelude.h>`; gate direct-call presence
  and cast absence for that call. Keep the ledger/fixture notes open.
- Run `callconv_stdcall_*`, real `std_file`/stdlib paths, z9gb header-covered
  `cache`/`platform/win32` paths plus `emu`/`input_config` battery context,
  `gate_win_compat.sh`, the 9x import gate, the cross scripts, all Linux pins,
  and the full Common Battery Gate. Any Linux/non-Windows/pin/corpus/golden
  movement is STOP; z9gb direct-call movement is expected and accepted.
- Operator must produce P4/GCC 3.4.2 build, disassembly, import-gate, and Win98
  run evidence before D23 closeout. No scalar-alias-only workaround, blanket
  direct call, fixture special case, second prototype, or control-flow/GCC-flag
  chase is authorized.

## Preflight feasibility audit for the frozen F contracts (Task 7b)

Audit HEAD: `9c9ca9ac491686f44ffdca541c6832fc0d84f696`. Compiler used for
scratch proofs: `/tmp/cdf_base/zig1_5_clean`, md5
`a2fc81055dc1cb7a67099fe3934d22ee` (the same seed fixed point used by I1-I7).
All probes were emitted or copied under `/tmp/f_audit/`; no product source,
fixture, gate, seed, or contract text was changed. Line numbers below are
current-source anchors at this audit HEAD; the frozen prose above uses older
anchors for the same symbols and rules.

No contract was found to be unreachable or contradicted by current source. The
audit verdict is GO for every contract, subject to the risks already frozen in
each contract section.

| Contract | Edit point (current source) | Source/probe evidence | GO/NO-GO | Risk |
|---|---|---|---|---|
| F1 | `sf/src/lower.zig`: `lowerAssignLValue` D5 arm `:6616-6633`; `lowerLValueAddr` index arm `:5888-5908`; `lowerIndexElemAddr` `:5820-5885`; `d5IndexAssignArrayType` `:6814-6854`; `d5BaseChainHasIndex` `:6916-6929`; `tempTypeIsPtrToArray` `:5713-5730` | `load_index{decay=1}` already emits `&(*base)[idx]` for the explicit `*[4]i32` control. Scratch store `items_ptr[0].arr[i].val = 7` reaches the base-override path (`zT_10 = &zT_9->arr; zT_11 = zT_10 + i`), and scratch address-of `&items[0].arr[1]` reaches the same override path (`zT_6 = zT_4 + zT_5`). Durable `s.exp.hold[i]` still emits the by-value `zT_8 = s->exp; zT_9 = (int*)zT_8.hold`. The two gates and the forced `load_index` selection are therefore reachable from both store and address-of. | GO | A broad nested-field predicate can move D5/D7.3; the force mode and indexed-base selection must stay limited to the frozen conditions. The doc's older inline line anchors are offset, but the named mechanisms are present. |
| F2 | `sf/src/c89_emit.zig` only: copy dispatcher beside `emitArrayCopyLoop` `:5029` / `emitArrayByteCopyLoop` `:5052`; `emitFunctionSignature` `:2153`; `emitFunctionForwardDecl` `:2186`; `emitFnPtrType` `:1812`; `.ret` `:7673`; `.ret_void` `:7459`; `.call_direct` `:8460`; indirect `.call` `:8419`; `.tail_call` `:8604`; `.assign` `:7487`; `.wrap_optional` `:8736`; `.unwrap_optional` `:9143`; `.unwrap_optional_checked` `:9158`; `emitOptionalType` `:1974` stays unchanged | Durable D25 still emits an array return type, `return out`, and a call assignment; durable D17 still emits `zT_30.value = parts` and `parts = result.value`. The existing out-param control emits `void costRow(Arr *out)` and the caller passes `&row`; it built and printed `2 6`. The existing `.assign` path already emits array element loops and nested byte copies, so one copy dispatcher plus one hidden-result ABI rule covers the listed surfaces without a lowering edit. | GO | Result-temp preservation across DCE/expression nesting and consistency of definitions, forward declarations, fn-pointer typedefs, direct/indirect calls, and tail calls. The GO keeps the already-proven internal/non-extern/non-export export boundary. |
| F3 | `sf/src/semantic_analyzer.zig`: `semanticAnalyzerResolveTupleLiteral` `:7573-7669` (element expectation around the existing child resolve at `:7595-7598`); `semanticAnalyzerInitStructFields` `:4628-4654` (D12 call after `:4643`, before the coercion tail); local var tail `:7050-7053`; `semanticAnalyzerTypeArrayLiteralTree` `:7806-7821`; module D12 site `:7930-7941` stays unchanged | Durable D24 untyped emits a tuple temp (`zT_4._0...`) and the scalar zero-fill (`zT_1.cost[_j] = 0`); its typed control emits an array temp, per-element stores, and a `sizeof` byte copy, then prints `3`. The D12 helper is recursive over nested array rows. The three semantic sites are distinct and reachable. | GO | Preserve tuple fixpoint/idempotence and anonymous-element handling; add no coercion. String-literal to slice elements remain a separate known failure and `array_of_slices_literal_xmod` must stay FAIL. |
| F4 | `sf/src/semantic_analyzer.zig`: `semanticAnalyzerResolveModuleVarDecl` `:7823-7943`, insert the unannotated module-const `fn_type` wrap immediately before `return it` at `:7943`; use `typeRegistryMarkFnPtrUsed` `sf/src/type_registry.zig:1072` and `typeRegistryGetOrCreatePtr` `:739`; `front_resolution.zig:116-156` persists the returned type without change | Scratch annotated same-module `const add_alias: fn(i32,i32)i32 = add` emits a real `FP_` typedef and static initializer and ran with `5`. Scratch unannotated `const add_alias = add` keeps the bare `FN_` guard with no body and fails C. Function symbols and member expressions remain bare; the declaration-only wrap+mark is reachable before front-resolution persistence. | GO | Restrict to unannotated module `const` whose initializer resolves to bare `fn_type`; do not rewrite the initializer RTT, function symbol, annotation, or member resolver. Mark the pointee, not the pointer wrapper; repeated fixpoint passes must stay idempotent. |
| F4b | `sf/src/c89_emit.zig`: `emitConstInitFnName` `:2716-2719` plus a module-qualified extern-definition lookup over the 13-byte fn header already read by `ensureExternDefinitionSet` `:2090-2113` (`name_id` `hdr[0..4]`, `module_id` `hdr[4..8]`, `is_extern` `hdr[12] & 2`); CIE_FN caller `:2903-2914` keeps its existing cast | Scratch same-module `extern "cdecl" fn add(...) { ... }` with `const add_alias: fn(i32,i32)i32 = add` emits `(FP_int_int_int)zF_3B391274_add` while the definition is `int add(...)`; the C build fails only with `'zF_3B391274_add' undeclared`. Copying the generated source and changing only that target to `add` builds and runs `5`. `lir_stream.zig:113-117` writes `name_id`, `module_id`, then `is_extern`; `lower.zig:15296-15302` writes `is_extern = 2` for a body-carrying extern definition. | GO | Requires F4 for the unannotated cdecl shape; annotated shapes already have the correct pointer type. The lookup must be module-qualified, must require the extern-definition bit, and must not change `func_ref`, header-declared extern declarations (`is_extern == 1`), or D22/D23 call/cast paths. Cross unannotated post-F4 success remains predicted, not measured. |
| F5 | `sf/src/c89_emit.zig`: factor the existing type-directed zero in the `CIE_ZERO` arm `:2745-2767`; use it in the array arm of `emitConstInitAgg` `:2926-2931` when `ap.length == 0`; keep `emitArrayType`'s zero-to-one clamp at `:1745`; no `const_init_eval.zig` edit | Durable D28 currently emits `typedef Row Arr_Row[1]` and `= {  }`, builds, and prints `0`. The existing `CIE_ZERO` spelling already supplies `0` for scalars and `{ 0 }` for aggregates; the array arm reaches that same type-directed decision with `ap.elem`. | GO | Only zero-length const arrays may gain the placeholder zero; all nonzero `CIE_ZERO` callers and `[1]` typedef/copy/storage behavior must stay byte-identical. OWC 1.9 operator evidence remains a later gate. |
| F6 | `sf/src/c89_emit.zig`: add the cdecl else arm to `emitFnPtrType` `:1812-1823`; add `Z98_CDECL` to `emitZigCompatHSupport` `sf/src/emit_support.zig:90-96` and the canonical `sf/src/include/zig_compat.h:73-79`; leave the `Z98_STDCALL` branch unchanged | Current `emitFnPtrType` writes only `Z98_STDCALL` and has no else, and the support header defines only `Z98_STDCALL`. The frozen `Z98_CDECL` macro from §8 was compiled by scratch `gcc -m32 -std=c89 -pedantic-errors` and `i686-w64-mingw32-gcc` (both rc 0), and the host program ran with rc 0. | GO | Bare/cdecl fn-pointer typedefs gain the token by design, so the eight dump pins and support header are expected movers; no other pin/golden/corpus movement is authorized. OWC 1.9/Win98 remains the operator gate. |
| F7 | `sf/src/c89_emit.zig`: `emitCalleeExpr` `:2055-2076`; call sites `.call_direct` `:8460`, `.tail_call` `:8604`, optional/error wrappers `:8496-8588`; keep `func_ref` `:9204-9225` on its cast path; add a named-header helper beside `moduleClosureHasCIncludes` `:2254-2289` using the module registry's `c_includes`/import closure and `target_is_windows` (`:2637`, `:3162`); `emitExternDeclFor` `:2217-2251` and the coarse helper stay unchanged | `emitCalleeExpr` currently receives only `fn_type_id` and `name`; the call sites already have `module_id`, `is_extern`, `name_id`, and `fn_type_id`. `moduleClosureHasCIncludes` proves include-closure data is available but is intentionally too coarse. The durable D23 header-less call emits the `((FS_...)CreateFileA)` cast; the I7 scratch header-covered probe keeps the cast even with the prelude visible, confirming the selection is at this boundary. | GO | The per-symbol header map and prelude-provider set must be exact; unmapped/header-less calls keep the cast. Windows-target-only, no Linux pin/non-Windows movement, and P4/GCC 3.4.2 acceptance remains an operator gate. |

### Contract ownership boundaries

- F4 (D26) owns the unannotated module-const semantic declaration type
  (`fn_type` to marked `*fn`). F4b owns only the const-init CIE_FN target
  spelling for an extern **definition** (`is_extern == 2`). F4 must land first;
  F4b must not reimplement the wrap/mark, and F4 must not claim extern-alias
  closure.
- The header-declared extern **declaration** follow-up is distinct from all
  three adjacent contracts. It is the same target-name symptom but requires a
  body-less extern declaration predicate plus header/prototype visibility and
  an extern-declaration naming policy. F4b's `is_extern == 2` predicate does not
  cover it; F6/D22 changes only the fn-pointer typedef convention token; F7/D23
  changes only call-site direct-call selection when the real header is visible.
  Cross header-declared declaration values remain on the pinned mangled
  `func_ref` path. Joining it to F4b requires an explicit ruling.
- F6/D22 and F7/D23 share `c89_emit.zig` only. F6 is the bare/cdecl typedef
  spelling; F7 is extern-call selection. Neither changes CIE_FN target naming,
  `func_ref` value naming, or the other's predicate.

### Scratch proof summary

- F1: emitted `/tmp/f_audit/f1/{fail,control,store_override,override_addr}`;
  the failing store emitted the by-value `Exp` temporary; the explicit
  `*[4]i32` control emitted `&(*a)[i]`; the store and address-of override
  scratch shapes reached the `base_override` branch. The override shapes
  currently take the `BIN_ADD` hazard that F1 step 4 corrects; this is the
  expected pre-fix state, not a new defect.
- F2: emitted the durable D17/D25 sources and a scratch out-param control under
  `/tmp/f_audit/f2/control`; the control emitted `void costRow(Arr *out)` plus
  `costRow(&row)` and ran `2 6`.
- F3: emitted the durable D24 untyped and typed controls; only the typed control
  used the array temp plus byte copy.
- F4/F4b: emitted annotated and unannotated same-module aliases; the annotated
  alias had the `FP_` typedef/body and ran `5`; the unannotated alias kept the
  empty `FN_` guard and failed. The same-module extern-bodied annotated alias
  failed only on the mangled target; a copy with only that target changed to
  the original name built and ran `5`.
- F5: emitted the durable D28 fixture and confirmed the `[1]` typedef and
  `= {  }` initializer at baseline.
- F6: compiled the frozen `Z98_CDECL` candidate under host GCC and mingw C89;
  both RC 0 and the host program ran successfully.
- F7: source-level mapping only; the existing I7 header-less and
  header-covered emissions confirm the call-site decision point, and the
  module registry exposes the needed include closure for the new named-header
  predicate.

## I8 — pre-14a boundary and alias investigation (Task 14b)

**Verdict: F8 GO for `*_os`, the D23 negative case, and the F6 references
only; the hidden-name collision is deferred as D29.** The hidden-result
exported-name collision is real and produces a silent wrong answer, but the
operator ruled it deferred as D29 in `examples/torrent_example_defects.md`; F8
makes no hidden-name product change and no export-ABI change. The `*_os`
provider correction is a real bug but agrees with the frozen F7 prose
(§5.1/§8), so it is not an F7-contract conflict. The D23 unrelated-include case
already keeps its cast and must stay that way. F6's recorded lower-depth
references are stale because of F6's own approved `Z98_CDECL` emission; F8 must
update them to a post-F6 baseline, not move any of the eight approved pins.

**Task 14c scope update.** The original I8 GO contract below included a
hidden-name fix. The operator deferred that item as D29 (see
`examples/torrent_example_defects.md`); F8 does not claim and must not implement
hidden-name hardening, does not rename the hidden result, and does not change
export-name ABI. Sections 1, 5, and 6 retain the I8 investigation evidence, but
the hidden-result obligation is superseded by D29.

### Investigation baseline

- Pre-task HEAD: `74ecd44e69e4f4f8f35e0cce5a3a1b7f9929f992` (Task 14 gate-only
  fix); worktree clean.
- Compiler used for all probes: `/tmp/cdf_task14_post/zig1_5_clean`, md5
  `be22f972353a327c3eee0f36f9d32d45` (built after F6/F7 from the current product
  source; the Task 14 gate-only commit changes no product bytes).
- Scratch output and probes are under `/tmp/i8_probe/` and `/tmp/i8_final/`.
- No product source, gate, seed, test, or public behavior changed. The only
  committed files are this section and the three fixtures listed in the brief.

### 1. Hidden-result exported-name collision

`repro/compiler_defects/I8_hidden_name_exported_collision/main.zig` exports a
raw global named `zT_array_result` and has an internal array-return function
that reads it. The expected result is `7 2 8`:

```zig
export var zT_array_result: i32 = 7;

fn makeRow(x: i32) [3]i32 {
    var out: [3]i32 = [3]i32{ zT_array_result, x, zT_array_result + 1 };
    return out;
}
```

The emitted C proves the hidden parameter shadows the exported global:

```c
/* /tmp/i8_final/hidden/out/main_6EC195B2.c:2,4 */
int zT_array_result;
void zF_9EF0EB1D_makeRow(zT_A8BEA500_Arr_int_3 *zT_array_result, int x) {
    ...
    zT_2[zT_4] = zT_array_result;      /* reads the hidden pointer, not the global */
    zT_8 = zT_array_result + zT_7;    /* pointer arithmetic, not 8 */
```

At the first wrong state the fixed literal is the definition parameter at
`sf/src/c89_emit.zig:2274` (` *zT_array_result`), also referenced by the return
stores at `:7890` and `:8098` and the tail-call forward at `:9079`. Definitions,
forward declarations, and fn-pointer typedefs otherwise agree; only the hidden
parameter/body spelling collides.

The fixture builds (rc 0) with two warnings and prints a wrong pointer-derived
result. Observed run: `-6425364 2 -6425352`, not `7 2 8`; the exact garbage
value varies by run/ASLR but the shadowing is deterministic. A scratch variant
with an exported `[3]i32` global instead of an `i32` fails to compile because the
hidden pointer is indexed as the destination array
(`out[_i] = zT_array_result[_i]`), confirming the same shadow at the type level.

**Why an ordinary fixed name cannot fix it.** `export var` names are emitted as
raw C ABI names. A scratch `export var __z98_hidden_array_result` emits exactly
`int __z98_hidden_array_result;`, and a function-local with that spelling also
emits raw. Therefore any fixed ordinary identifier (including a new `zT_*`
name) can be spelled by an export and shadowed again.

**Why a compiler-reserved name is available without a new public rule.**
`docs/reference/Language_Spec_Z98.md:37` already states: "Identifiers starting
with `__` are reserved for the compiler. User-defined identifiers starting with
`__` are automatically mangled..." The `__` namespace is therefore a pre-existing
public reservation, not a new rule. F8 must use a fixed `__`-prefixed spelling
(for example `__z98_array_result`) and make the implementation honor that
existing reservation for user local/parameter/export names that would otherwise
shadow it; raw extern C ABI names keep their current exact spelling. The current
implementation does not yet honor the reservation for local/export `__` names,
so the F8 gate must include the reserved-name case, not only the `zT_array_result`
fixture. If the operator rules that enforcing this already-documented
reservation on export names is itself a public ABI change, this item becomes
NO-GO and F8 must STOP rather than invent a reserved namespace.

### 2. `*_os` provider mapping

`repro/compiler_defects/I8_net_os_provider/main.zig` includes only
`<winsock.h>` and calls `accept_os`/`connect_os`. The current map keys both names
to `winsock.h` (`sf/src/c89_emit.zig:2524,2527`), and
`cincludeProvidesNamedHeader` accepts exact `winsock.h` (`:2579-2590`), so F7
currently emits direct calls even though only `<winsock.h>` is visible:

```c
/* /tmp/i8_final/net/out/main_FAC4F29F.c:17,22 */
zT_12 = accept_os(...);
zT_24 = connect_os(...);
```

`<winsock.h>` has no `accept_os`/`connect_os` spellings; only
`net_prelude.h` defines `#define accept_os accept` and
`#define connect_os connect` after including winsock. Compiling this output with
`i686-w64-mingw32-gcc -std=c89` warns that both are implicitly declared, and the
generated MinGW link fails:

```text
undefined reference to `accept_os'
undefined reference to `connect_os'
```

A scratch twin using `<net_prelude.h>` instead emits the same direct calls
(now macro-expanded) and links rc 0. The correct provider for the five alias
spellings (`accept_os`, `connect_os`, `send_os`, `recv_os`, `select_os`) is
therefore `net_prelude.h`, not `winsock.h`. Plain winsock names (`socket`,
`bind`, `listen`, `WSAStartup`, ...) keep `winsock.h`; `close_os` keeps no
Windows direct disposition.

This does not conflict with the frozen F7 map: §5.1 explicitly says the `*_os`
names map "to winsock via `net_prelude.h`", and §8 step 2 names `net_prelude.h`
as the winsock provider. Current source diverges from that prose. F8 corrects
only the five alias entries and gates the I8 fixture on retaining the cast
(`)accept_os)` / `)connect_os)`, never the direct calls). Real `std_net` still
direct-calls through its own `<net_prelude.h>` include.

### 3. D23 unrelated-include negative case

`repro/compiler_defects/D23_mingw_fnptr_cast/unrelated_include.zig` includes
`<stdio.h>` and calls the same header-less `CreateFileA`. The current precise
predicate keeps the cast:

```c
/* /tmp/i8_final/d23/out/unrelated_include_9D8D0F1C.c:34 */
zT_23 = ((zT_04A29DB2_FS_void__unsigned_c)CreateFileA)(...);
```

The header-covered control still emits `zT_23 = CreateFileA(...)`. If the
call-site test were the coarse `moduleClosureHasCIncludes`
(`sf/src/c89_emit.zig:2386`), the stdio include would return true and the
mapped `CreateFileA` would take the direct branch at `emitCalleeExpr`
(`:2102-2120`). That is exactly the forbidden "any cInclude" predicate. Freeze
the F8 assertion as: `unrelated_include.zig` emits the
`...FS_...)CreateFileA)` cast and does not emit `zT_23 = CreateFileA(`;
`header_covered.zig` keeps the direct call and cast absence; `main.zig` keeps
the header-less cast.

### 4. F6 optional-baseline staleness

Running the gate with an explicit baseline exposed the F6 movement in cases
6/8/9. Using the pre-F6 v153 baseline `/tmp/cdf_base/zig1_5_clean`
(`a2fc81055dc1cb7a67099fe3934d22ee`):

```text
case 6: new=6bd383ab2b8c05540bfcf470d871e20a baseline=cbf49fb97ee52ff06ee75a45ce3d8ee6 recorded=cbf49fb97ee52ff06ee75a45ce3d8ee6 -> FAIL
case 8: new=78521d10133c68094610e775b6e1a69b baseline=fadb1f983218c480268dd885c977a916 -> FAIL
case 9: new=b604ca7de1de3bc4f8ac68c676676ac0 baseline=bcd1213d1be0496d697c0ff640898c45 -> FAIL
```

Using the post-F6 current baseline `/tmp/cdf_task14_post/zig1_5_clean`
(`be22f972353a327c3eee0f36f9d32d45`):

```text
case 6: new=baseline=6bd383ab2b8c05540bfcf470d871e20a recorded=cbf49fb97ee52ff06ee75a45ce3d8ee6 -> FAIL (stale recorded reference)
case 8: new=baseline=78521d10133c68094610e775b6e1a69b -> PASS
case 9: new=baseline=b604ca7de1de3bc4f8ac68c676676ac0 -> PASS
```

A diff of the pre-F6 and post-F6 case-6 C shows exactly six bare fn-pointer
typedefs gaining the authorized `Z98_CDECL` token (60 bytes); there is no other
movement. The eight approved dump pins are unrelated and stay untouched.

**F8 decision: update the references, not a blanket skip.** Set
`C6_REF_MD5` to `6bd383ab2b8c05540bfcf470d871e20a`, update the adjacent comment
to state the reference is post-F6 and that only a post-F6 baseline is valid
(pre-F6 baselines are stale by design), and record the case-8/9 post-F6 values
`78521d10133c68094610e775b6e1a69b` and
`b604ca7de1de3bc4f8ac68c676676ac0` in the comment. Cases 8/9 remain live
comparisons against `GATE_BASELINE_ZIG1`; with a post-F6 baseline they pass.
Do not change any additional pin or fixture. If the operator requires old
pre-F6 baselines to remain valid, F8 must instead document an explicit
pre-F6-baseline skip; it still must not move the eight pins.

### 5. Frozen F8 contract

- **Hidden result — DEFERRED as D29:** not part of F8. The collision evidence
  remains in §1; the operator deferred any hidden-name fix and reserved-spelling
  enforcement to D29. F8 must not rename the hidden result or change export-name
  ABI. See `examples/torrent_example_defects.md` D29 for the repro, proposed
  options, and the `__` reservation caveat.
- **`*_os` provider:** remap only `accept_os`, `connect_os`, `send_os`,
  `recv_os`, `select_os` to `net_prelude.h`. Keep all other winsock names on
  `winsock.h` and `close_os` on no Windows direct path. Gate the only-winsock
  fixture on the cast, not a direct call; keep `std_net` direct via its visible
  `net_prelude.h`. Do not change the frozen 121-name set or any Task 14a alias
  behavior.
- **D23 negative:** retain the unrelated-inside cast assertion above; never use
  `moduleClosureHasCIncludes` as the call predicate.
- **F6 baseline:** apply the update described in §4; no eight-pin movement.
- C89 only; no public ABI, seed, corpus, frozen-anchor, runtime-golden, stdlib,
  or non-Windows movement beyond the authorized `*_os` and F6-reference changes.

### 6. Risks and self-review

- The hidden-name collision is deferred as D29, not fixed by F8. It remains the
  most severe known item: the Language Spec already reserves `__`, but the
  current emitter does not honor that reservation for local/export names. Any
  future fix must verify the reserved-name gate on actual emitted C, not assume
  the spec alone, and must not broadly remangle every `__` extern/runtime name.

- The only-winsock fixture is a negative provider proof; it is expected to keep
  failing a MinGW link even after F8 because winsock alone has no `*_os`
  aliases. The gate must assert emitted cast shape, not a successful build.
- F6 reference updates require a post-F6 baseline; do not use pre-F6 md5s as
  current references and do not touch the eight pins.
- All failures above were observed on the current post-F6/F7 compiler before
  any product change; no product code was modified for this investigation.

---

## Task 15 closeout — final outcomes (2026-12-03)

Final branch: `compiler/critical-defects`, base for this closeout `6155cc2f`
(`fix(compiler): resolve header-declared extern alias targets`). No compiler
code changed in Task 15.

### Ledger closure (IDs preserved, not renumbered)

Closed in `examples/torrent_example_defects.md`:

| ID | Fix | Durable evidence |
|---|---|---|
| D17 | F2/F2a emitter array transport (Task 9/9a) | `D17` runs `left right` |
| D18 | F1 lowering (Task 8) | `D18`/`D18_addr` `0 0`; `D18_idx` `11`; D7.3 `5 6`, nonzero `7 9` |
| D22 | F6 explicit `Z98_CDECL` (Task 13) | D22 `5`, emitted `(Z98_CDECL *…)` typedef |
| D23 | F7 + F8 header-visible direct calls, `*_os` provider (Task 14/14c) | header-covered direct call; header-less/unrelated keep cast |
| D24 | F3 sema expected type (Task 10) | D24 `3`; wording narrowed to the observed runtime field shape |
| D25 | F2/F2a array transport (Task 9/9a) | D25 `2 6` |
| D26 | F4 cross-module alias typing (Task 11) | D26 builds, empty stdout |
| D28 | F5 zero-length array const (Task 12) | D28 prints `0`, no `{  }` |

Still open: **D16, D19, D20, D21** (unchanged parity/docs decisions), **D29**
(hidden array-result parameter collision — deferred with a low-likelihood note;
no hidden-result name hardening is claimed), and **D30** (string-literal→slice
element coercion — recorded separately; not folded into D24).

D24 wording narrowing: the closure does **not** claim every untyped field
literal was zero-filled. Fully comptime module constants already worked; the
fixed surface is the runtime nested field literal whose elements come from
helper calls / named constants.

### Separately recorded fixes

- **F4b (Task 11a)** closed the same-module **extern-bodied** function alias
  target naming; it is recorded separately from D26 and does not claim all
  extern aliases.
- **Task 14a / H** closed the header-declared same-module extern alias target
  naming for a body-less declaration whose owning module has its own direct
  `@cInclude`. This is separate from F4b and F7 and does not claim broad
  extern-alias closure; import-closure-only and undeclared cases remain outside
  the proven boundary.
- **F8 baseline decision:** `C6_REF_MD5` and the case-8/9 references are post-F6
  values; a pre-F6 baseline is stale by design. The eight approved lower-depth
  pins moved only by F6's `Z98_CDECL` token.
- **D29:** open/deferred per operator ruling; F8 makes no hidden-name or
  export-ABI change.

### Final battery and seed

- Common Battery Gate: corpus `1286` = `1098 OK / 62 GREEN / 126 FAIL`, class
  md5 `9363f3e52bc9268fd73b0dfb6e5f44f4` (diff vs the Task 0 anchor empty);
  frozen-1124 `1124` entries md5 `74aa4b134b557299dd1b40ab31a7f582` (zero
  movers); `LOWER_DEPTH GATE OK`; stdlib `377/0` + crosscheck `10/0`;
  emit-support `9/9`; all 15 compiler gates pass; `verify_upgraded.sh`
  `CLOSEOUT OK` (B3 `19a16722`); 5/5 runtime goldens; example matrix `29/29`;
  Win32 CRT, Win9x no-CRT, 9x import, win-compat, win-prelude, and Wine compiler
  parity all pass. No unexpected movement.
- Seed rotation: **v154** (HEAD `6155cc2f`), fixed point moved
  `a2fc8105…` → `0ed51f64e94ba8cfcdecca276938dc61`; archive md5
  `1c58df863612e55b02e921835ec12018`; Win9x zip md5
  `86f165a9fe19216ae6382291882fa902`; `gen/` 48 `.c` + 49 `.h`
  (13,059,250 bytes); `lib/` 69 std files, manifest md5
  `aca9e7cd3938ac6994a979c68d4e5f95`. Archive and zip `lib/` are byte-identical
  and match the current `sf/src/std*.zig`; a rebuild from the v154 archive is
  two-hop `hop1 == hop2 == 0ed51f64…`.
- Hardware evidence: operator OWC 1.9 (D22, D28), MinGW GCC 3.4.2/P4 (D23, no
  `int $5`), and Win98 runtime smoke are **PENDING** in this session. Wine is
  supporting evidence only and does not satisfy these gates.

---

## I9 — array-value sources and upstream root-cause investigation

**Verdict: GO for F9 only under the frozen contract at the end of this section.**
This is the operator-approved extension/generalization after the whole-branch review,
not a claim that F2/F2a was wrong for its original local-source shapes. No product
code changed in I9. Full execution report:
`.superpowers/sdd/2026-12-02-compiler-critical-defect-fixes-plan/task-16-report.md`.

### Investigation baseline and parity target

- Worktree BASE/HEAD: `efb923bf`; seed v154 rebuilt into
  `/tmp/i9_array_sources/build/zig1_5_clean`. `build_from_seed.sh` passed its
  fixed-point gate: hop1 == hop2 == `0ed51f64e94ba8cfcdecca276938dc61`.
- Official release index <https://ziglang.org/download/index.json>, fetched
  2026-12-03: newest official release (excluding `master`) is **Zig 0.17.1**
  (2026-11-02). Oracle:
  <https://ziglang.org/download/0.17.1/zig-x86_64-linux-0.17.1.tar.xz>, SHA-256
  `3581863e3cbcfd0fce0efc682ce7e9e93da96668a977791d356a26d2a7e9b17a`.
  Download/extraction stayed in `/tmp/i9_array_sources/`; `zig version` = 0.17.1.
  Zig 0.15.2 was not used.
- Official semantics from that archive's `doc/langref.html`: Arrays lines
  3018-3129 and Multidimensional Arrays 3137-3156 (array values and rows);
  Pointers 3388-3434 (`ptr.*` and `*[N]T`); Functions 7054-7069 (runtime function
  pointers); Pass-by-value Parameters 7071-7108 (arrays have value semantics,
  implementation may pass by reference because parameters are immutable).
  Expected results were executed with Zig 0.17.1, not inferred from Z98.
- Durable matrix: `repro/compiler_defects/I9_array_sources/` and
  `run_matrix.sh`. Baseline result: **21 fixtures, 42 checks OK**. Twenty
  positive official fixtures build/run rc 0 with empty output; the mutable-array
  parameter rejects with `cannot assign to constant`. The indirect official twin
  changes only bare `fn` to official `*const fn`.

### 1. Shapes: exact failing inputs, controls, and adjacent variants

Status is Z98 dump/build/run; `NA` means not reached. Every positive source uses
assertions so a wrong value traps instead of silently passing. Emitted C paths
below are relative to `/tmp/i9_array_sources/z98/`.

| Fixture | Zig expected/observed | Current Z98 emitted C | D/B/R | Classification | First wrong |
|---|---|---|---|---|---|
| `aggregate_variants.zig` | rc 0 | `aggregate_variants_6153FE4B.c:9,23`: `zT_1 = s.a` for struct and nested elements | 0/1/NA | loud GCC | S |
| `d18_lvalue_return.zig` | rc 0; store+return see 9 | correct original-object store at `d18_lvalue_return_E68B49C9.c:17-20`; bad value load `zT_7 = zT_6.a` at `:22` | 0/1/NA | loud GCC | S |
| `d29_hidden_name_field.zig` | rc 0 | pointer/integer comparison at `d29_hidden_name_field_1F2DBC98.c:18`; `zT_11 = s.a` at `:31` | 0/1/NA | loud warning+error | S; D29 separate |
| `deref_return.zig` | rc 0 | `deref_return_8471B762.c:9`: `zT_1 = *p` | 0/1/NA | loud GCC | D |
| `field_call_argument.zig` | rc 0 | valid `(int*)s.a`, element copy, `sum(zT_1)` at `field_call_argument_E95A3D16.c:24-32` | 0/0/0 | clean control | none |
| `field_local.zig` | rc 0; caller field unchanged | valid element copies at `field_local_CAABBFAF.c:13-29` | 0/0/0 | false warning, correct runtime | W |
| `field_return.zig` | rc 0 | `field_return_6BDC9E0E.c:9`: `zT_1 = s.a` | 0/1/NA | loud GCC | S |
| `indirect_field_return.zig` | rc 0 | same bad field load at `indirect_field_return_48176357.c:9`; valid indirect call `f(&zT_11,zT_10)` at `:65` and hidden-result typedef `zig_special_types.h:29` | 0/1/NA | loud GCC | S; ABI correct |
| `mutable_array_parameter.zig` | official compile reject | no C; Z98 `error[3002]: cannot assign to immutable variable` | 2/NA/NA | loud sema reject, parity | none |
| `mutable_array_parameter_copy.zig` | rc 0; caller unchanged | valid local/result element copies at `mutable_array_parameter_copy_82963E11.c:13-27` | 0/0/0 | clean control | none |
| `nested_parameter_return.zig` | rc 0 | `nested_parameter_return_4034C011.c:10-11`: destination-sized byte copy reads `&a` | 0/0/133 | **silent**, panic | P |
| `optional_field_deref_return.zig` | rc 0 | optional-typed `zT_1 = s.a` at `optional_field_deref_return_FA88C114.c:8-10`; `zT_1 = *p` at `:17` | 0/1/NA | loud type/array errors | field S; deref D |
| `parameter_return.zig` | rc 0 | valid `(*zT_array_result)[_i] = a[_i]` at `parameter_return_BEB3F9A3.c:11` | 0/0/0 | clean control | none |
| `tail_field_parameter.zig` | rc 0 | valid copies and hidden forwarding at `tail_field_parameter_9689BC1C.c:22-30,37-44` | 0/0/0 | clean control | none |
| `zero_length.zig` | rc 0, lengths 0 | `EMPTY = { 0 }` at `zero_length_33ECD184.c:6`; invalid `zT_1 = s.a` at `:10`; signed zero loops | 0/1/NA | loud GCC | S; D28 correct |
| `nested_field_local.zig` | rc 0 | `nested_field_local_540DD191.c:15-20`: row pointer `zT_2`, but byte copy reads `&zT_2` | 0/0/133 | **silent**, panic | S then P |
| `nested_parameter_local.zig` | rc 0; caller unchanged | `nested_parameter_local_78B286C2.c:15-18`: local byte copy reads `&a` | 0/0/133 | **silent**, panic | P |
| `optional_nested_parameter_return.zig` | rc 0 | `optional_nested_parameter_return_F3ADED80.c:9-15`: optional payload byte copy reads `&a` | 0/0/133 | **silent**, panic | P |
| `nested_tail_parameter.zig` | rc 0 | both copies read `&a` at `nested_tail_parameter_EC01E559.c:10-11,22-25`; hidden tail itself correct | 0/0/133 | **silent**, panic | P |
| `nested_field_call_argument.zig` | rc 0, sum 10 | `nested_field_call_argument_35B688AC.c:48-56`: byte copy reads `&zT_2` before `sum(zT_1)` | 0/0/133 | **silent**, panic | S then P |
| `zero_length_parameter.zig` | rc 0, length 0 | `EMPTY = { 0 }` and signed zero loop at `zero_length_parameter_805615AC.c:6,10-14` | 0/0/0 | clean control | none |

### 2. First wrong state, with file:line evidence

- **S — missing array-field value recovery.** Sema deliberately decays an array
  field to `*elem` at `semantic_analyzer.zig:2255-2263`, even under an exact
  array/optional-array value expectation. `resolveReturnStmt` (`:3441-3476`)
  therefore records no array/optional coercion. `lowerFieldAccessRest` consumes
  that decayed type (`lower.zig:6223-6265,6437-6448`), and
  `lowerStmtLeafReturn` overwrites the temp type with the function return type at
  `:14389-14397`, producing the first malformed LIR. Optional field return has no
  `.wrap_optional` at all. The final wrong C is unconditional
  `result = base.field` at `c89_emit.zig:8301-8370`.
- **D — deref array assignment.** Deref sema/type is correct; `lowerDerefStep`
  creates an array temp and valid `.load` at `lower.zig:2759-2765`. The first
  wrong state is `result = *ptr` at `c89_emit.zig:8454-8464`.
- **P — nested source representation.** Array parameter and return types remain
  correct in LIR (`lower.zig:15336,15379`); C parameter adjustment is legal.
  `emitArrayByteCopyLoop` always uses `sizeof(dst)` and `&src`
  (`c89_emit.zig:5469-5480`), and `emitArrayValueCopy` has no source-form input
  (`:5500-5508`). Nested copies therefore read the adjusted pointer object, or
  the decayed field pointer left by S, instead of the pointed-to array.
- **W — false warning only.** One-dimensional field local copies run correctly,
  but declaration analysis reports pointer→array at
  `semantic_analyzer.zig:7023-7025`. Expected-array recovery removes it.

`field_local.zig` proves an explicit local repair for plain field return. The
scratch optional-local control `/tmp/i9_array_sources/optional_field_local.zig`
builds/runs on both compilers; its current C
(`optional_field_local_163608AD.c:11-27`) proves `.wrap_optional` is correct when
lowering receives a real array temp. Thus an emitter-only wrap patch cannot fix
the missing upstream wrap.

### 3. Root vs symptom; rejected symptom patches

1. **Emitter-only:** rejected. It cannot create optional wrapping or remove W and
   must guess source representation from C spellings. S is upstream.
2. **Retype/copy only in return lowering:** rejected. It leaves local/call nested
   sources broken, records no optional coercion, and duplicates sema field-type
   knowledge. `lower.zig:14396` is a symptom, not the place to infer it.
3. **Remove field decay globally:** rejected. Working one-dimensional calls and
   D18/D7.3 lvalue/index/slice paths require it. Recover only array-valued
   expectations.
4. **Change array parameters to pointers-to-full-array:** rejected. Definitions,
   declarations, fn pointers, calls, and public ABI would churn unnecessarily.
   The strict-C89 `/tmp/i9_array_sources/copy_source_forms.c` harness builds/runs
   rc 0 and proves stored `&src`, adjusted-parameter `src`, and dereference `src`
   forms need no new ABI.
5. **Sema rejection:** rejected. Official Zig accepts 20 positive fixtures, Z98
   specifies values, and a bounded sema+emitter repair exists.
6. **Defer async:** rejected. Local-only async already fails. One shared array
   `.store` emitter arm closes it without touching async passes.
7. **New `memcpy`/runtime helper:** rejected; existing C89 loops suffice.

### 4. Doc truth and required post-F9 edits

- `sf/docs/tech_docs/05_semantic_analysis.md:164-170,293-307`: preserve the
  deliberate decay description; add exact direct/optional-array value recovery
  and the absence of a pointer→array mismatch in that context.
- `sf/docs/tech_docs/07_lir_lowering.md:447-448,715-722`: document sema-supplied
  array field temps and backend-neutral load/store/return/optional/async ops; no
  lowering algorithm change.
- `sf/docs/tech_docs/08_c89_emission.md:548-572,654,664,667-668`: replace
  unconditional load/store assignment claims with structural copies and the
  stored/adjusted/dereferenced source forms and zero-length guard.
- `docs/reference/function_signatures_c89.md:29-32`: narrow the async exclusion
  after F9. `:51-52`: remove the false blanket array-parameter warning claim;
  document semantic size retention and C adjustment.
- `docs/reference/c89_emission.md:296-298`: cover field/deref/store and async;
  retain extern/export and error-union exclusions.
- `docs/reference/Language_Spec_Z98.md`: no semantic edit; current array and D28
  rules are correct.
- `repro/compiler_defects/README.md`: F9/closeout must update stale pre-F2
  D17/D25 status and add I9. `examples/torrent_example_defects.md` records F9 at
  closeout and keeps D29 open. `docs/sf/QUICK_REF.md` and `docs/sf/AGENTS.md`
  need no I9-specific edit.

### 5. Coverage: existing fixtures and gates that could move

The current `gate_compiler_defects.sh` run passed all 31 cases plus
`DEFECT GATE OK` with `TMPDIR=/tmp/i9_array_sources`.

- D17 `left right`, D25 `2 6`, both out-param controls, and F2 stored-local C
  must remain unchanged. F2a collision `5 6 7` stays green; exported/extern
  array returns keep failing closed.
- D18 `0 0`/`0 0`/`11`, D7.3 `5 6`/`7 9`, and `nested_agg_write_ok`
  `77 88 77 88` keep their original-object lvalue paths. I9's D18 value return
  becomes valid without changing the store.
- D28 prints `0` with no `{  }`; clamp and signed zero loops stay. I8 net pins
  and hidden-name D29 remain separate. H1/F4b print `42`; D26 stays empty.
- `array_value_copy` stays `11`; `array_of_struct_literal_xmod`,
  `multiarray_*`, `emission_array_copy_xmod`, `load_global_array_copy`, and
  stored-array output stay unchanged. `array_of_slices_literal_xmod` is a
  separate global literal gap and is not silently included.
- Corpus/frozen/pins/goldens: source scans found no fixed-array returns beyond
  the named D17/D25/I8/I9 fixtures, one analyzer fixture, one known-excluded
  fixture, and one reject; no nested by-value array parameters beyond I9 and a
  pointer control. No class movement is intended, but full corpus/frozen diffs,
  eight lower-depth pins, stdlib/crosscheck, five goldens, example matrix, and
  Windows gates remain mandatory. Any other movement is STOP.
- Async frame sizes/layout and non-array output stay identical. Only previously
  invalid array transport changes. No OWC/P4/Win98 evidence is claimed.

### 6. Invariants

C89 only; no VLA, compound literal, new runtime support, or `memcpy`. Preserve
scalar/struct/slice element loops and destination-sized nested byte loops,
zero-length signed `_i`, optional flag/trap ordering, optional-struct return ABI,
internal hidden-result/fn-pointer/direct/indirect/tail ABI, and DCE. Array
parameters remain immutable and caller values independent. No `lower.zig`, LIR
layout, async frame layout, function signature, public language, export/extern,
error-union, D29, or D30 change. Non-array and unaffected stored-array C stays
byte-identical; no rebaseline is authorized by I9.

### 7. Couplings and duplicate-fix risk

D18 is lvalue addressing, D24 literal materialization, D28 zero storage, D29
hidden naming, and D30 string-slice coercion; none is F9's root. F2's optional
wrapper and internal hidden-result ABI already work when their LIR/source forms
are correct. Async uses the same `.assign`/`.load`/`.store` emission family and
needs no new transform. Actual extern/export array returns and error-union array
payloads stay outside scope rather than acquiring another ABI.

### 8. Frozen fix strategy for F9

**GO. Product code is bounded to `sf/src/semantic_analyzer.zig` and
`sf/src/c89_emit.zig`.** No lowering, LIR layout, async pass, runtime, gate,
seed, or public-signature change.

1. Reuse `semanticAnalyzerFieldAccessArrayType` only when the known expectation
   is exactly the declared array or an optional payload of exactly that array.
   Resolve the field as the array and record ordinary coercion. Do not unwrap
   error unions, affect genuine pointer fields, or change lvalue/index/address/
   slice decay. This covers all S shapes and removes W.
2. Extend the shared copy helper with stored-array, C-adjusted-parameter, and
   pointer-dereference forms. Scalar/struct/slice elements use `src[_i]`,
   `src[_i]`, `(*src)[_i]`; nested bytes come from `&src`, `src`, `src`.
   Identify adjusted parameters by `current_fn.params` temp identity only when
   their semantic element is an array. Never infer form from spelling; preserve
   stored-source C byte-for-byte.
3. Array-result `.load_field` copies from the actual field as stored input after
   resolving the designator once. Array-result `.load` copies from the pointer
   as dereference. `.store` through array pointer copies to the dereferenced
   destination with source-temp form. Non-array ops stay byte-identical.
4. `.assign`, hidden-result `.ret`, and array `.wrap_optional` pass source temp
   identity so nested parameters select adjusted form. Optional unwrap sources
   stay stored `.value`. D17/D25 direct local C stays identical. S recovery makes
   return LIR correct before the existing return handler; do not edit lowering.
5. Array `.store` closes async terminal stores and `.load` parent-result loads.
   Async local/field probes and a new nested-parameter suspending probe must run
   rc 0. Frame sizes, parameter sets, result pointers, and non-array async C stay
   unchanged.
6. Keep extern/export negative gates, `.unwrap_optional_abi`, error-union
   payloads, D29, D30, and array-of-slices global literal behavior out of scope.
   D29's I9 fixture loses only its invalid field assignment and keeps the D29
   collision; do not mark it green.
7. Acceptance: 19/21 durable fixtures run rc 0 with empty output; mutable
   parameter keeps its sema reject; D29 keeps its independent failure. The
   field-local warning disappears. Every formerly silent nested case is checked
   by assertions. Both async scratch probes and the new nested async case pass.
8. Run the updated I9 runner, optional-local control, strict-C89 harness, safe
   optional unwrap, focused existing controls, and the full Common Battery Gate.
   Apply the §4 doc updates and update runner expectations without weakening
   negative boundaries. Any unforecast corpus/frozen/pin/golden/ABI movement is
   STOP.

### 9. Battery forecast

Seven non-D29 C-build failures and six silent runtime failures flip green; six
existing positive controls stay green; mutable reject and D29 stay negative.
Async local/field flip to runtime green. No current corpus class, frozen entry,
stdlib result, eight-pin dump, runtime golden, example output, Windows import,
export/extern ABI, or non-array emitted byte is intended to move. Product-source
changes move the compiler binary: F9 records hop1/hop2/hop3 and requires
hop2 == hop3; Task 18 owns v155 rotation. Any semantic movement in existing
D17/D25/F2a/D18/D28/I8/H1/`array_value_copy`/`nested_agg_write_ok` is STOP.

## Closing verdict and frozen F9 contract

**GO for F9 under §8 only.** The first wrong states are shared array-field
expected-value recovery (S), array `.load` emission (D), and nested copy source
representation (P), not one emitter-only bug. The contract is bounded to sema +
C89 emitter, preserves public ABI/language and all negative boundaries, and
includes the proven async `.store` requirement. If implementation shows that S
cannot be recovered without changing lvalue decay, or that adjusted-parameter
handling requires a public signature change, F9 becomes **NO-GO/BLOCKED** and
must stop rather than widen scope.

## Task 18 closeout — v155 array-value extension (2026-12-04)

Final branch: `compiler/critical-defects`, pre-task HEAD `040fdb41` (Task 17c
`test(compiler): assert async nested array values`). No compiler code changed in
Task 18. Task 15's provisional v154 rotation is superseded by this closeout.

### Ledger after F9

- **D17 / D25 — extended/generalized, IDs preserved.** F9 (I9 S/D/P recovery)
  extends the F2 structural copy/ABI transport beyond the original F2
  local-source shapes to array-field and deref returns, optional returns, array
  parameters and call arguments, nested arrays, and async array stores. F2's
  original shapes were **correct and are unchanged**; F9 extends coverage and is
  not a rebaseline of D17/D25/F2a/D18/D28/I8/H1/`array_value_copy`/
  `nested_agg_write_ok`.
- **D29 — remains OPEN/deferred.** The I9 durable
  `d29_hidden_name_field.zig` fixture still fails at runtime (`run=133`, the
  hidden-name collision panic) with the v155/F9 compiler. F9 does not rename the
  hidden result or enforce the `__` reservation, so no hidden-name hardening is
  claimed.
- **D30 — remains OPEN.** String-literal element → slice coercion in an untyped
  array literal is still a separate defect, not folded into D24.
- **D16/D19/D20/D21** are unchanged parity/docs decisions.

### Final Common Battery Gate

- Build from the committed v154 seed: hop1 == hop2 ==
  `edaa9547d769ef6791bb5ff612b636a6` (current source; two-hop closure).
- `gate_compiler_defects.sh`: `DEFECT GATE OK` (includes
  `I9_async_nested_parameter`).
- Corpus: `1286` dirs = `1098 OK / 62 GREEN / 126 FAIL / 0 ICE / 0 CRASH`;
  class md5 `9363f3e52bc9268fd73b0dfb6e5f44f4`; diff vs the Task 0 anchor
  **empty (0 lines / 0 movers)**.
- Frozen-1124: `1124` entries; md5 `74aa4b134b557299dd1b40ab31a7f582`; zero
  movers.
- `gate_lower_depth.sh`: `LOWER_DEPTH GATE OK` (eight post-F6 pins unchanged).
- `verify_stdlib.sh`: `run_fixtures 377 PASS / 0 FAIL`; crosscheck `10 PASS / 0
  FAIL`; `STDLIB GATE OK`.
- `check_emit_support.sh`: `9/9 support files byte-identical`.
- All 15 `scripts/compiler/gate_*.sh` rc=0, including `gate_strict_c89.sh` with
  `examples/z98/hello/main.zig`.
- `verify_upgraded.sh`: `CLOSEOUT OK` (A2 `96654b39`, B2 `3fb6709e`, B3
  `19a16722`, B4 `ad947e1e`, B6 `17c95831`).
- Five runtime goldens: gol `fcbf7e7cead5082f0a8caadd5a8f0ff9` (`TERM=dumb`),
  lisp `(+ 1 2)` `b3d9f8974da24ddbf9d389f3d7d97322`, json
  `8bda3d5a1ec07d14a301bc343df32bf8`, mud server
  `66c8f0abb926cca7baf9a0d1692ab318`, mud client
  `93147d0f0bbd983a9d844fea8b7a6fa7` — all exact.
- Example matrix: `29 PASS / 0 FAIL over 29` (`-ffast --dump-c89` plus
  `gcc -m32 -std=c89 -c`; `main.zig`/<name>.zig entry fallback).
- Win32 CRT (`cross_build_run`), Win9x no-CRT (`cross_nocrt`), 9x import gate,
  `gate_win_compat --exe`, `gate_win_prelude_guard`, and Wine
  `cross_compiler` (`ROOT` = this worktree, `COMPILER_PARITY=OK`) all pass.
- No unexpected corpus, frozen, pin, stdlib, golden, example, import, ABI, or
  non-array byte movement.

### Seed v155

- Rotated with `scripts/seed/archive_seed.sh` at packaging base HEAD
  `040fdb41`; next unused version after v154.
- Fixed point / seed binary: `edaa9547d769ef6791bb5ff612b636a6`; archive md5
  `96d427d6fedb25b57aaddafa7ab35754`; Win9x zip md5
  `347a55c79f9745f052a7500966bec615`.
- `gen/`: 48 `.c` + 49 `.h` (13,085,371 bytes); `win/`: 52 `.c` + 51 `.h`;
  `lib/`: 69 std files, manifest md5 `aca9e7cd3938ac6994a979c68d4e5f95`.
- Archive and zip `lib/` are byte-identical to each other and to the current
  `sf/src/std*.zig`; both manifest checks pass.
- A rebuild from the v155 archive is two-hop `hop1 == hop2 == edaa9547…`
  (`FIXED_POINT_MD5` gate passed).

### Hardware evidence

Operator OWC 1.9 (D22, D28), MinGW GCC 3.4.2 / P4 (D23, no `int $5`), and Win98
runtime smoke remain **PENDING** in this session. Wine is supporting evidence
only and does not satisfy these gates; no hardware evidence is claimed.

### Files changed

`release/seed/zig1-seed.tgz`, `release/seed/zig1_seed_w9.zip`,
`release/seed/CHANGELOG.md`, `README.md`, `docs/sf/QUICK_REF.md`,
`examples/torrent_example_defects.md`, `examples/z98/undersanded/NOTES.md`, and
this root-cause document. No compiler/product code changed.

## D31 / I10 — array-copy sink family

**Verdict: GO for F10 only under the frozen contract below.** D31 was OPEN at
I10 time (it is CLOSED by F10/F11; see the Task 25 closeout at the end); I10
changed no product code, corpus, or seed. The family has one shared
source-form policy but multiple required sink routes and two bounded lowering
representation-fact corrections. A single `&src` patch or an emitter-only patch
is incomplete.

### Investigation baseline

- Worktree BASE/HEAD: `762a2df6 test(compiler): reproduce array-copy sink family`.
- Seed v155 compiler `/tmp/i10_array_sinks/zig1`, fixed point and md5
  `edaa9547d769ef6791bb5ff612b636a6`.
- R10's 17 durable cases were the I10 baseline: **7 silent runtime failures,
  4 loud C89 failures, 6 green controls**. R10a adds 2 loud C89 corpus fixtures,
  so the pre-F10 baseline is **19 corpus cases: 7 silent, 6 loud, 6 green**.
  Corpus moved 1286 -> 1303 at I10 and then 1303 -> 1305 at R10a, now
  1111 OK / 62 GREEN / 132 FAIL / 0 ICE / 0 CRASH, class md5
  `2da7b927cf9a926eca984f1e6f672ac1`.
- Official oracle is Zig 0.17.1. All 19 positive corpus fixtures build/run rc 0
  with empty stdout. The only off-corpus D31 probe is Z98-only
  `async_row_source.zig` under `/tmp/i10_array_sinks/`.
- Re-run: `run_d31_audit.sh` gave the 17-case I10 baseline / 0 mismatches; R10a
  verified both added fixtures (`0/1/NA`) and the I9 runner gave
  `I9 MATRIX OK (21 fixtures, 42 checks; async nested run_ok)`.

### 1. Per-subcase first wrong pass

`D/B/R` is dump / generated-C build / run; `NA` is not reached.

| Durable case | D/B/R | First wrong pass and evidence |
|---|---:|---|
| `d31_array_param_to_field_xmod` | 0/0/133 | **Emitter sink.** Valid `.assign_field` from `lowerStructInitFieldPost` (`lower.zig:4342-4353`) reaches `emitFieldAssign`, whose same-array byte copy hardcodes `&a` (`c89_emit.zig:350-384`). The C-adjusted parameter is correct; `&a` is the pointer object. |
| `d31_nested_array_param_to_field_xmod` | 0/0/133 | **Emitter sink**, same `c89_emit.zig:350-384`; nested adjusted parameter must be read as `a`. |
| `d31_array_param_to_row_xmod` | 0/0/133 | **Emitter sink.** Valid `.assign_index` (`lower.zig:6644-6648,6688`) reaches the hardcoded `&src` copy at `c89_emit.zig:8107-8136`. |
| `d31_nested_array_param_to_row_xmod` | 0/0/133 | **Emitter sink**, same `c89_emit.zig:8107-8136`. |
| `d31_nested_array_param_to_global_xmod` | 0/0/133 | **Emitter sink.** Valid `.store_global` (`lower.zig:6608-6612`) reaches unconditional `.stored` at `c89_emit.zig:8315-8322`. |
| `d31_array_param_row_copy_xmod` | 0/0/133 | **Emitter source-form selection.** `lowerIndexAccessRest` correctly produces a pointer-to-row and `.load_index{decay=1/2}` (`lower.zig:6491-6519,6538`); `arraySourceFormForTemp` calls the non-parameter temp `.stored` (`c89_emit.zig:5460-5468`), so `.assign` copies `&zT_3`. |
| `d31_stored_source_row_copy_xmod` | 0/0/133 | **Emitter source-form selection.** The 1D early return at `c89_emit.zig:5466` forces `.stored`, emitting `r[_i] = zT_4[_i]` instead of `(*zT_4)[_i]` (`:5474-5492`). Stored input proves this is not parameter-only. |
| `d31_array_param_to_ptr_field_xmod` | 0/1/NA | **Emitter sink.** Nested arrays validly fall through the scalar-only lowering fast path to `.store_field` (`lower.zig:7396-7409,7441`); pointer-base array detection fails at `c89_emit.zig:8453-8462`, producing `s->f = a` at `:8498-8505`. |
| `d31_stored_source_nested_ptr_field_xmod` | 0/1/NA | **Emitter sink**, same type-detection/direct-assignment defect with stored input. |
| `d31_array_param_union_payload_xmod` | 0/1/NA | **Emitter sink.** Valid tagged-union `.assign_field` (`lower.zig:4330-4336`) has a recorded variant name and intentionally zero `field_type_id` (`:784-800`; `lir.zig:52-65`). `emitFieldAssign` misses the array at `c89_emit.zig:324-340` and emits plain payload assignment at `:407-414`. |
| `d31_stored_source_union_payload_xmod` | 0/1/NA | **Emitter sink**, same missing tagged-union array-payload detection with stored input. |
| `d31_array_param_to_local_xmod` | 0/0/0 | None; stored and adjusted 1D scalar source spellings coincide. |
| `d31_array_param_to_global_xmod` | 0/0/0 | None; correct 1D scalar loop. |
| `d31_array_param_for_value_xmod` | 0/0/0 | None; `emitBaseIdxAccess` `decay=3` correctly copies `&a[idx]` (`c89_emit.zig:214-232`). |
| `d31_array_param_optional_field_xmod` | 0/0/0 | None; F9 `.wrap_optional` is source-form aware and the optional struct assignment is legal. |
| `d31_stored_source_optional_field_xmod` | 0/0/0 | None; stored optional-field control. |
| `d31_stored_source_controls_xmod` | 0/0/0 | None; stored field/row/ptr-field-1D/local/global/for controls stay green. |
| `d31_row_sources_xmod` | 0/1/NA | Most sinks emitter-first; direct return **lowering-first** (`lower.zig:14389-14396`); tagged-union payload **lowering-fact-first** (`lower.zig:784-800`). |
| `d31_value_union_stores_xmod` | 0/1/NA | **Emitter sink:** value struct emits nonexistent `local.f_`; untagged union emits `u.f = a`. |

The 11 pre-R10a failures are therefore emitter-first. The two R10a fixtures add
two lower representation-fact losses (return temp and tagged-union payload) on
top of emitter sinks. Sema, LIR operation selection for the other cases, and C
parameter representation are correct. No public rejection or ABI change is
needed.

### 2. Related sinks and every unconditional `.stored`

| Sink / site | Audit and required disposition |
|---|---|
| `.assign` (`c89_emit.zig:8008-8079`) | Already classifier + dispatcher; generalized pointer-to-array classification fixes row copies without changing valid stored/adjusted C. |
| `.store_local` (`:8223-8290`) | Scalar-only unconditional `.stored`; route through classifier + dispatcher even though no current corpus case reaches nested/pointer-row input. Preserve dead-local behavior. |
| `.load_local` (`:8196-8221`) | Named local is genuinely stored, but scalar-only copy is not general for nested results. Use dispatcher with explicit `.stored`. |
| `.store_global` (`:8297-8332`) | Reproduced nested adjusted failure. Derive array value type from array temp or pointee and use classifier + dispatcher; preserve global naming and 1D C. |
| `.load_global` (`:8292-8296`) | Alias-only; consumers own copies. Large-array alias behavior unchanged. |
| `.assign_index` (`:8095-8139`) | Resolve destination once and use shared forced-byte copy with classified source; keep non-array `emitBaseIdxAccess` path. |
| `emitBaseIdxAccess` (`:209-272`) | `decay=1/2` are address forms; `decay=3` alone copies an array and its `&base[idx]` source is correctly stored. Route `decay=3` through forced-byte shared copy with explicit `.stored`, byte-identically. Leave all other modes unchanged. |
| `emitFieldAssign` / `.assign_field` (`:274-416`, `:8081-8093`) | Resolve complete designator once, identify ordinary/tagged-union array destinations, and use shared forced-byte copy. Preserve D24 fallback and `(void)`/DCE behavior. |
| `.store_field` (`:8431-8505`) | Pointer nested store is reproduced; the R10a fixtures also prove bogus value-struct `.f_` and untagged-union plain assignment. Use recorded `field_type_id`, resolve once, dispatch structurally. |
| `.load_field` (`:8334-8429`) | Actual stored field designator; explicit `.stored` at `:8367` is correct and green. Keep output unchanged. |
| `.load` (`:8512-8527`) | Explicit `.deref` is correct and green. |
| `.store` (`:8529-8585`) | Already classifier + dispatcher; inherits pointer-to-array correction. Non-array store unchanged. |
| `.ret` / `.ret_void` (`:7963-7996`, `:8179-8194`) | `.ret` already classifier-driven. `.ret_void` uses a known local temp, so explicit `.stored` is correct. Hidden-result ABI unchanged. |
| `.wrap_optional` (`:9344-9373`) | Already classifier-driven; pointer-to-row payload needs `.deref`. Keep `has_value = 1` first. |
| Optional unwraps (`:9759-9803`) | `.value` is stored inside the C optional struct, so unconditional `.stored` is correct. Preserve checked trap order and output; pointer-only `.unwrap_optional_abi` is excluded. |
| Runtime struct/union init (`lower.zig:4280-4375`) | Ordinary array parameter/stored LIR is valid. Pointer-to-row tagged-union matching needs the bounded lower correction below. |
| Module/comptime init (`c89_emit.zig:3079-3443`) | Constant-init tree path has no runtime source temp and is green; no edit. |
| Async store/load | Existing I9 async nested transport is green through shared ops. No async pass, frame layout, parameter set, result pointer, or ABI edit. |
| Tuple/error-union boundaries | Tuple-with-array remains the public `error[3000]` reject; error-union array payload transport remains outside F10. |

### 3. Audit siblings: why two lower edits are mandatory

R10a moved `row_sources.zig` and `value_union_stores.zig` into the corpus as
`d31_row_sources_xmod` and `d31_value_union_stores_xmod`; `async_row_source.zig`
remains under `/tmp/i10_array_sinks/` as the only off-corpus D31 probe.

| Probe | Oracle | Current Z98 | First wrong pass |
|---|---:|---:|---|
| `d31_row_sources_xmod`: row to struct/optional/tagged-union field, global, indexed row, `*S`, `*[N]T`, direct return | build/run 0, empty | 0/1/NA | Most sinks are emitter-first. Direct return is **lowering-first**: `lowerStmtLeafReturn` overwrites pointer-to-array with the return array type at `lower.zig:14389-14396`, so `.load_index` writes an address into an array temp. Tagged-union payload is **lowering-fact-first**: `lowerFieldRecord` matches only exact temp type at `:784-800`, losing the variant for pointer-to-array. |
| `d31_value_union_stores_xmod`: nested value-struct field and untagged-union array store | build/run 0, empty | 0/1/NA | **Emitter sink:** value struct emits nonexistent `local.f_`; untagged union emits `u.f = a`. |
| `async_row_source.zig`: suspend then `return a[0]` (off-corpus) | Z98-only | 0/1/NA | Same **lower-return-first** defect, followed by shared source-form copies. No independent async-transform fix is needed. |

**One-root-vs-many-root ruling:** the shared mechanism must recognize stored,
C-adjusted, and pointer-to-array sources at every sink, but independent field /
index / local-global / aggregate-store call sites must be routed to it. Two
small lower representation-fact fixes are additionally necessary for direct row
return (sync/async) and tagged-union row payload. Sema and public C ABI remain
unchanged.

### 4. Rejected symptom patches

1. **Per-sink string patches.** `&a` -> `a` or local `if param` branches leave
   stored union, nested `*S`, stored row, value/untagged-union sinks, unknown
   forms, and future callers broken.
2. **Emitter-only.** It cannot repair the return temp overwrite or the
   tagged-union variant match.
3. **Broad lowering materialization.** New temps/copies on every row are
   unnecessary and still leave legacy emitter sinks. Only the two proven facts
   change.
4. **Remove array-field decay.** Rejected: D18/D7.3 lvalue paths, indexing/calls,
   and F9 selective recovery depend on it. No sema edit is authorized.
5. **Change C parameter ABI.** Pointer-to-full-array/wrapper conventions would
   churn definitions, declarations, fn pointers, calls, extern/export, and
   Windows ABI while not fixing stored sources.
6. **Runtime helper / `memcpy`.** Rejected: existing C89 loops suffice with no
   dependency or support-file movement.
7. **Zero-fill or reject valid arrays.** Zero-fill discards values; official Zig
   accepts the shapes. Fail-closed ICE is only for unknown internal forms.
8. **Async-transform patch.** Unnecessary: the async row case shares the normal
   return type overwrite and emitter forms.

### 5. Blast radius and exact non-regression boundaries

- **I9/F9:** `I9 MATRIX OK (21 fixtures, 42 checks; async nested run_ok)`;
  mutable reject and independent D29 failure unchanged; stored-source C
  byte-identical; semantic type + temp identity only, never C spelling.
- **D17/D25:** `left right`, `2 6`; optional order and internal/optional ABI
  unchanged; exported/extern negatives unchanged. **F2a:** `5 6 7`.
- **D18/D7.3:** `0 0`, `0 0`, `11`, `5 6`, `7 9`; no lvalue/decay change.
  **D24:** `3`, expected-type/fallback unchanged. **D28:** `0`, no `{  }`, zero
  guards unchanged. **I8:** emit pins unchanged. **H1:** `42`.
- **`array_value_copy`:** `11`. **`nested_agg_write_ok`:** `77 88 77 88`.
- **Corpus:** only six loud D31 cases move FAIL -> OK, forecast 1305 dirs =
  **1117 OK / 62 GREEN / 126 FAIL / 0 ICE / 0 CRASH**. The other 13 D31 dirs
  stay OK but gain runtime proof. Class md5 is measured, not guessed; zero
  other movers.

- **Frozen:** exactly 1124 lines, md5 `74aa4b134b557299dd1b40ab31a7f582`,
  zero movers.
- **Eight safe/fast pins:** mud `48200c70caee996ce36cafe01a1b620a` /
  `7d0bc17bde325434be90b6d3d887070e`; gol
  `2061d11e86ac97430ad9e185399dc7a4` /
  `2040edac91bb6a6f7526a1dda695b331`; lisp
  `59831c00bcf4b4ab24ee362ed18b01b9` /
  `d51f210323ef7618bda4dbfa78aeeb34`; json
  `49914ca307e12df965030780623d735f` /
  `c7b3f90c11ba07f5e1062a8fa9749d2e`. All four fast pins were reproduced in
  I10. Existing `_j` copies in pinned examples require loop-spelling identity.
- **Stdlib/support:** 377/0 + crosscheck 10/0; emit support 9/9. **Closeout:**
  `CLOSEOUT OK`; A2 `96654b39`, B2 `3fb6709e`, B3 `19a16722`, B4 `ad947e1e`,
  B6 `17c95831`; examples 29/29.
- **Goldens:** gol `fcbf7e7cead5082f0a8caadd5a8f0ff9` (`TERM=dumb`), lisp
  `b3d9f8974da24ddbf9d389f3d7d97322`, json
  `8bda3d5a1ec07d14a301bc343df32bf8`, mud server
  `66c8f0abb926cca7baf9a0d1692ab318`, mud client
  `93147d0f0bbd983a9d844fea8b7a6fa7`.
- **Windows/ABI:** CRT/no-CRT `XRUNRC=0`, no-CRT import set only `KERNEL32.DLL`,
  compat/prelude gates green, worktree-rooted Wine parity. No signature,
  stdcall, import, or public C ABI movement. Wine is not hardware proof.

Any other class, pin, golden, import, ABI, or non-array emitted-byte movement is
STOP, not a rebaseline.

## Closing verdict and frozen F10 contract

**GO.** Product code is bounded to **`sf/src/lower.zig` and
`sf/src/c89_emit.zig`**. F10 is not implemented here.

### A. Exact product changes

**`sf/src/lower.zig`:**

1. `lowerFieldRecord` tagged-union payload match (`:784-800`): for a
   `ptr_type`/`many_ptr_type` payload temp to an array, match its pointee against
   the variant exactly as an array temp is matched today. Keep `field_type_id =
   0`, recorded names, subfield map, exact-array behavior, and LIR layout.
2. Ordinary return temp assignment in `lowerStmtLeafReturn` (`:14389-14396`):
   when returning an array from a pointer/many-pointer temp to the same array,
   preserve pointer-to-array type instead of overwriting it with the return
   array type. Keep all other return, tail-call, defer, dynamic-error, and
   non-array behavior unchanged.

**`sf/src/c89_emit.zig`:**

1. At `:5443-5540`, make one source resolver accept exactly an array temp of the
   required shape or a pointer/many-pointer temp to that array shape. Select
   `.stored` for non-parameter storage, `.adjusted_param` by
   `current_fn.params` temp identity for 1D and nested parameters, and `.deref`
   for pointer-to-array. Retain structural element/length matching where
   `emitFieldAssign` already uses it.
2. Unknown/missing/mismatched forms return invalid, never default `.stored`.
   Both shared dispatchers validate destination and form before output and emit
   `ERR_9001_ICE` + flush/exit rc 3 before a copy statement on invalid input.
   This is an internal invariant failure, not public rejection.
3. Keep scalar-versus-nested `emitArrayValueCopy`; add a forced-byte shared
   entry for legacy byte sinks. Parameterize only `_i` versus legacy `_j` loop
   spelling inside the shared authority so existing correct stored C is
   byte-identical. No per-sink form logic or new external loops.
4. `.assign` (`:8050-8054`), `.ret` (`:8180-8183`), `.wrap_optional`
   (`:9358-9363`), `.store` (`:8543-8553`) retain classifier routing and gain
   pointer-to-array handling. `.ret_void`, `.load_field`, `.load`, and optional
   unwraps retain proven explicit forms and exact output.
5. `.store_local` (`:8242-8253`) and `.store_global` (`:8297-8323`) derive array
   value type from source array/pointee and dispatch/classify. `.load_local`
   (`:8202-8213`) dispatches explicit `.stored`. Preserve dead-local, global
   naming, non-array, and correct existing C.
6. `.assign_index` (`:8107-8136`) resolves `base[idx]` / `(*base)[idx]` once and
   calls forced-byte shared copy. Non-array uses `emitBaseIdxAccess` unchanged.
7. `emitBaseIdxAccess` `decay=3` (`:214-232`) calls forced-byte shared copy with
   explicit `.stored` and the result array type, byte-identically.
   `decay=0/1/2` and scalar assignment stay unchanged.
8. `emitFieldAssign` / `.assign_field` (`:274-416`, `:8081-8093`) resolve the
   full designator once, use recorded field type or matched tagged-union array
   payload type, accept only shape-matching array/pointer-to-array sources, and
   use forced-byte copy with legacy `_j`. Preserve `(void)`/DCE, non-array
   assignment, and D24 zero-fill exactly.
9. `.store_field` (`:8431-8505`) uses recorded `field_type_id` for value/pointer
   struct and untagged-union arrays, resolves the full designator once (no bogus
   `.f_`), and dispatches with legacy `_j`. Tagged-union restrictions and all
   non-array stores remain unchanged.
10. No sema, LIR layout, async transform/layout, type registry, function
    signature, runtime/support, or public-language edit. Scratch designators are
    spelling-only; bases and indices are not evaluated again.

### B. Durable gates and expected outputs

- Update `scripts/compiler/gate_compiler_defects.sh` to build **and run** all 19
  `repro/mi_matrix/d31_*_xmod/main.zig` corpus cases. Every one must
  dump/build/run rc 0 with empty stdout. RED stays exactly 7 silent `0/0/133`,
  6 loud `0/1/NA`, and 6 green `0/0/0`; compile-only classification is
  insufficient.
- Keep the Z98-only `async_row_source.zig` off-corpus. R10a already placed
  `repro/mi_matrix/d31_row_sources_xmod/` (all row sinks above) and
  `repro/mi_matrix/d31_value_union_stores_xmod/` (nested value struct and
  untagged union) in the corpus from the proven scratch shapes. Both have
  official build/run 0 empty and current Z98 0/1/NA. F10 must make all 20
  fixtures Z98 dump/build/run 0 with empty stdout; the 19 corpus cases also stay
  0 with empty stdout on official Zig.
- F10 therefore proves **20 runtime gates**: 19 corpus official-oracle arms plus
  one off-corpus Z98-only async case. **Historical (superseded):** the final count
  is 20 corpus fixtures plus the one async case, **21 runtime gates**; the
  19-corpus figure above is preserved as the pre-final record. Existing `expected.rc=0` / empty
  `expected.txt` remains unchanged. Emitted C must show adjusted source without
  `&`, pointer-to-array as `(*src)[_i]` for scalar rows or `src` for nested
  bytes, no array assignment, and no bogus `.f_`.

- Run I9, every §5 control, safe/fast variants, strict C89, and C inspection.
  Prove stored-source `.c/.h` byte identity against v155 for I9, D17/D25, F2a,
  D18/D7.3, D24, D28, `array_value_copy`, and `nested_agg_write_ok`.

### C. C89 / ABI / language invariants and exclusions

- C89 only; reuse scalar and destination-sized byte loops. No VLA, compound
  literal, `memcpy`, runtime helper, heap, or support-file edit. Preserve zero
  lengths and `_i`/`_j` spelling.
- Standard C parameter adjustment, all signatures, hidden results, optional
  structs, stdcall, extern/export boundaries, async result pointers, and
  Windows ABI stay unchanged.
- No sema/decay/coercion/LIR-layout/async-layout/public-language change. The two
  lower edits only preserve existing representation facts.
- Exported/extern array returns keep negative boundaries; `.unwrap_optional_abi`
  and error-union array payloads stay excluded. Optional `.?`, D29, D30,
  tuple-with-array rejection, and array-of-slices global literal behavior stay
  unchanged.
- Unknown internal forms fail closed as `ERR_9001_ICE` rc 3; valid sources are
  not rejected. Non-array and unaffected stored-array C stays byte-identical.
  Evaluation order, optional order, DCE, aliases, and non-array ops are
  preserved. Only six intended corpus flips are authorized.

### D. Battery and mandatory v156

After RED and GREEN evidence, run the complete Common Battery Gate: source build
with hop1/hop2/hop3 (`hop2 == hop3 == F_new`), focused gate, corpus differential,
frozen-1124, eight pins, stdlib/crosscheck, emit support, all compiler gates
including strict C89, closeout, five goldens, 29 examples, and all
Win32/Win9x/import/compat/prelude/Wine checks with `ROOT` set to this worktree.
Require §5 exact outcomes; unexpected movement is STOP.

Any product change requires **v156** after F10 green/review under Task 22
authorization: final battery; `scripts/seed/archive_seed.sh` archive + Win9x zip
+ changelog; current `std*.zig` archive/zip/source identity; manifests; fixed
point; counts and measured hashes; then current seed/count/ledger records. I10
performs no rotation and assigns no v156 hash. Hardware OWC/P4/Win98 remains
PENDING; async row remains explicitly Z98-only.

## Task 25 closeout — v156 (2026-12-04)

Final branch: `compiler/critical-defects`, closeout base HEAD `3049734d` (Task
24b `fix(compiler): fail closed array fields and share field designators`).
No compiler/product code changed in Task 25. Task 24b's full Common Battery is
the final product battery; it was not re-run because no product code changed.

### Ledger after F10 + F11

- **D31 — CLOSED.** F10 (`af2b5460`) implemented the shared array-copy sink
  transport; F11/Task 24b (`3049734d`) added
  `d31_ptr_array_destinations_xmod` and the fail-closed non-array field source.
  The final focused gate covers 20 legal-Zig corpus fixtures plus the Z98-only
  async row source, all green.
- **D17 / D25 — extended/generalized, IDs preserved.** F2/F2a/F9 and the
  F10/F11 sink work keep the hidden-result structural transport; F2's original
  local-source shapes are correct and unchanged.
- **D29 — remains OPEN/deferred.** No hidden-result rename or `__` reservation
  enforcement was added; the durable fixture still fails at runtime with the
  v156 compiler.
- **D30 — remains OPEN.** String-literal element → slice coercion in an untyped
  array literal remains a separate defect.
- **D16/D19/D20/D21** are unchanged parity/docs decisions.

### Final Common Battery (Task 24b, authoritative)

- Built binary `/tmp/cdf24b_fix_build/zig1_5_clean`, md5/fixed point
  `9b0f17fb245692bd4a93bc8008d4ef7c`, size 3,799,376 bytes.
- Corpus: `1306 = 1118 OK / 62 GREEN / 126 FAIL / 0 ICE / 0 CRASH`; class md5
  `528bdbe99f1d47abc2dbd1f5df0ea978`; frozen-1124 `1124` entries, md5
  `74aa4b134b557299dd1b40ab31a7f582`, zero movers.
- Eight dump pins exact; `LOWER_DEPTH GATE OK`.
- Stdlib `377 PASS / 0 FAIL`; crosscheck `10 PASS / 0 FAIL`; emit support
  `9/9`; all 15 compiler gates rc 0; `CLOSEOUT OK`; five runtime goldens exact;
  29/29 examples; Windows CRT/no-CRT/import/compat/prelude/self-host green.
- `size` (32-bit ELF): text 3,652,464; data 2,352; BSS 268,956,792; dec
  272,611,608.
- `-s0 -ffast` self-emission peak RSS median 21,516 KiB (runs 21,516 / 21,356
  / 21,680), median wall 11.05 s. Arena: `perm=1023K mod=1023K scr=760K
  pool=20358K type_db=504K total=2806K`.

### Seed v156

- Rotated with `scripts/seed/archive_seed.sh` at packaging base HEAD
  `3049734d`; next unused version after v155.
- Fixed point / seed binary: `9b0f17fb245692bd4a93bc8008d4ef7c`; archive md5
  `8657d76cb216583e6560964e983b734a`; Win9x zip md5
  `39d690084591fefa771efed6b52baee0`.
- `gen/`: 48 `.c` + 49 `.h` (13,103,893 bytes); `win/`: 52 `.c` + 51 `.h`;
  `lib/`: 69 std files, manifest md5 `aca9e7cd3938ac6994a979c68d4e5f95`.
- Archive and zip `lib/` are byte-identical to each other and to the current
  `sf/src/std*.zig`; both manifest checks pass; the archived binary is
  byte-identical to the Task 24b binary.
- A rebuild from the v156 archive is two-hop `hop1 == hop2 == 9b0f17fb…`.

### Hardware evidence

Operator OWC 1.9 (D22, D28), MSVC 6, MinGW GCC 3.4.2 / P4 (D23, no `int $5`),
and Win98 runtime smoke remain **PENDING**. Wine is supporting evidence only and
does not satisfy these gates; no hardware evidence is claimed.

### Files changed

`release/seed/zig1-seed.tgz`, `release/seed/zig1_seed_w9.zip`,
`release/seed/CHANGELOG.md`, `README.md`, `docs/sf/QUICK_REF.md`,
`docs/sf/AGENTS.md`, `examples/torrent_example_defects.md`, `examples/z98/undersanded/NOTES.md`,
`repro/compiler_defects/README.md`,
`repro/mi_matrix/d31_ptr_array_destinations_xmod/NOTES.md`,
`docs/superpowers/specs/2026-12-02-array-copy-sink-family-repros.md`, and this
root-cause document. No compiler/product code, tests, pins, goldens, or frozen
anchors changed.
