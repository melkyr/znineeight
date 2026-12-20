# Compiler Quality Refactor Investigation — Task 23 (I11)

**Date:** 2026-12-04
**Task:** 23 (I11) — investigation-only
**Branch:** `compiler/critical-defects`
**Source-analysis base:** `4223960f`
**Committed analysis HEAD:** `eb0f02c9`
**Correction:** docs-only follow-up commit on top of `eb0f02c9` (this document corrected in place; source analysis unchanged).
**Worktree:** `/workspace/znineeight/.worktrees/compiler-critical-defects`
**Sources:** QA audit `docs/superpowers/specs/2026-12-02-compiler-quality-audit.md`
(findings **M-6** and **M-7**), and the source at the source-analysis base.
**Scratch evidence:** `/tmp/qa_audit/i11-inventory.txt`,
`/tmp/qa_audit/i11-lookups.txt`.

This task changed **no product code, tests, seeds, gates, or unrelated docs**.
It ran no build and no full battery. It only wrote this document.

---

## 0. Decision summary

**F11b verdict: GO, bounded.**

| Finding | Decision | Proof |
|---|---|---|
| **M-7** duplicate `d5BaseChain*` walks | **GO — merge** | The two walks traverse the same child-0 chain with the same 64-node guard; a single walk recording both facts is exactly equivalent. |
| **M-6** pointer-to-array classification (`isBasePtrToArray` / `arrayValueShapeOfType`) | **GO — share one classifier** | Both contain the identical `ptr_type/many_ptr_type -> pointee -> typeIsPlainArray` test. One internal classifier preserves every result for **valid** type ids; invalid ids now return 0 instead of a raw out-of-bounds read (§2.1). |
| **M-6** "single `arrayInfo` helper" that also folds the temp accessors | **NO-GO — keep separate** | The five helpers are five different views (direct-array only, ptr-to-array only, shape-of-value, optional payload, temp's direct type). One boolean cannot serve all; see §2.2. The three temp→type lookups also have different filters/miss values. |
| Collapsing the five named helpers into one `arrayInfo(temp)` predicate | **BLOCKED — not behaviour-preserving** | Counterexamples in §2.2. Do not guess; the bounded contract keeps the distinct views. |

**Measured/estimated effect of the bounded contract**

- **M-6:** ≈ **5 full-definition lines** removed (signature + body + closing
  brace; comments roughly neutral). The listed M-6 helper count is **5 → 5**:
  `arrayValueShapeOfType` is folded into its only caller
  `arrayValueShapeOfTemp`, and one new internal helper `ptrPointeeIfArray` is
  added. **Two** duplicated classification paths collapse to one each. The
  three temp lookups are deliberately preserved.
- **M-7:** ≈ **15–20 lines** removed (two 36-line bodies plus comments become one
  facts walk); walks **2 → 1**; double traversals at two call sites **2 → 1**.
- **No emission change:** both refactors are structural; expected
  `--dump-c89` output is byte-identical.

---

## 1. Inventory

### 1.1 Helper definitions (source-analysis base `4223960f`)

All in `sf/src/c89_emit.zig` unless noted.

| Helper | Definition | Input | Lookup / guards | Result |
|---|---|---|---|---|
| `isBasePtrToArray` | `156-166` | temp id | raw `hoisted_temps.items[base_temp]` (**no bounds guard**); requires `ptr_type`/`many_ptr_type`; pointee must be `array_type` | `u8` 1 only for **pointer-to-array**; direct array → 0 |
| `arrayValueShapeOfType` | `5462-5472` | type id | sentinel/`UNDEFINED`/`VOID` + bounds guards; direct `array_type` → `stid`; else ptr/many pointee that is a plain array → pointee id | `u32` array type id, or 0 |
| `arrayValueShapeOfTemp` | `5474-5476` | temp id | `hoistedTypeOf` (`t2pos_conc`: first non-`UNDEFINED`, miss 0) then `arrayValueShapeOfType` | `u32` array type id, or 0 |
| `typeIsPlainArray` | `5587-5591` | type id | sentinel/`UNDEFINED`/`VOID` + bounds; `kind == array_type` | `bool`; **direct array only** |
| `optionalPayloadIsArray` | `5644-5647` | optional type id | `optionalPayloadType` then `typeIsPlainArray` | `u8`; optional payload direct array |
| `tempTypeIsArray` | `5649-5653` | temp id | `getTempTypeByIndex` (`t2pos`: first raw match, miss `0xFFFFFFFF`) then `typeIsPlainArray` | `u8`; **temp's direct type** array only; pointer-to-array → 0 |

Supporting (not in the M-6 list, but load-bearing):

| Helper | Definition | Role |
|---|---|---|
| `arrayTypesSameShape` | `5453-5458` | element + length equality; calls `typeIsPlainArray` on both |
| `arraySourceFormForTemp` | `5482-5505` | the one source-form authority; uses `typeIsPlainArray`, `arrayTypesSameShape`, `hoistedTypeOf`, `tempIsCurrentFnParam` |
| `optionalPayloadType` | `5636-5642` | optional payload type, or 0 |
| `hiddenResultEligible` | `5593-5597` | exported/extern rejection + `typeIsPlainArray(return_type)` |

### 1.2 Call-site map

**`typeIsPlainArray` — 17 call sites (excluding definition `:5587`)**

| Site | Enclosing path | Effect |
|---|---|---|
| `1811` | `emitFnPtrType` | hidden array-return typedef uses `void` |
| `5454` | `arrayTypesSameShape` | both operands must be arrays |
| `5469` | `arrayValueShapeOfType` | ptr/many pointee is an array |
| `5483` | `arraySourceFormForTemp` | destination must be an array |
| `5501` | `arraySourceFormForTemp` | decayed element is not itself an array |
| `5596` | `hiddenResultEligible` | hidden-result return eligibility |
| `5600` | `emitArrayValueCopy` | destination validation / ICE |
| `5623` | `emitArrayForcedByteCopy` | destination validation / ICE |
| `5645` | `optionalPayloadIsArray` | optional payload array test |
| `5651` | `tempTypeIsArray` | temp direct-type array test |
| `8217` | `.assign_index` | pointer base is pointer-to-array |
| `8223` | `.assign_index` | destination element is an array |
| `8447` | `.load_field` | array-valued field load |
| `8626` | `.load` | array result through pointer deref |
| `8647` | `.store` | store target is pointer-to-array |
| `9103` | `.call` | hidden-result call return |
| `10159` | `.call` DCE | protect hidden array result |

**`arrayValueShapeOfType` — 1 call site (definition `:5462`)**

| Site | Enclosing path | Effect |
|---|---|---|
| `5475` | `arrayValueShapeOfTemp` | type-id → temp-id adapter |

**`arrayValueShapeOfTemp` — 6 effective call sites** (this is how
`arrayValueShapeOfType` reaches the emitter paths)

| Site | Enclosing path | Effect |
|---|---|---|
| `339` | `emitFieldAssign` | tagged-union array payload shape |
| `363` | `emitFieldAssign` | array field source shape / same-shape gate |
| `8201` | `.assign_index` | array index source shape |
| `8357` | `.store_local` | array local-store shape |
| `8412` | `.store_global` | array global-store shape |
| `8578` | `.store_field` | array field-store shape |

**`isBasePtrToArray` — 2 call sites (definition `:156`)**

| Site | Enclosing path | Effect |
|---|---|---|
| `213` | `emitBaseIdxAccess` | choose `(*base)[i]` vs `base[i]` |
| `8242` | `.assign_index` | pointer-to-array destination designator |

**`tempTypeIsArray` — 2 call sites (definition `:5649`)**

| Site | Enclosing path | Effect |
|---|---|---|
| `9874` | `.unwrap_optional` | array payload copy vs scalar `.value` |
| `9899` | `.unwrap_optional_checked` | array payload copy vs scalar `.value` |

**`optionalPayloadIsArray` — 1 call site (definition `:5644`)**

| Site | Enclosing path | Effect |
|---|---|---|
| `9467` | `.wrap_optional` | array payload copy vs scalar `.value` |

**Total named-helper call sites:** 17 + 1 + 2 + 2 + 1 = **23**
(plus the six `arrayValueShapeOfTemp` sites, its only adapter).

### 1.3 Temp→type lookup authorities (must not be collapsed)

| Lookup | Site | Map / filter | Miss value |
|---|---|---|---|
| `hoistedTypeOfInFn` / `hoistedTypeOf` | `814-823` | `t2pos_conc`; first entry whose `type_id != UNDEFINED` | `0` |
| `getTempTypeByIndex` | `757-762` | `t2pos`; first raw entry (no filter) | `0xFFFFFFFF` |
| `hoistedTypeId` | `829-834` | `t2pos`; first raw entry | `0` |
| `isBasePtrToArray` direct | `157-159` | `hoisted_temps.items[base_temp]`; **no bounds guard**; relies on the contiguous `hoisted_temps[i].temp_id == i` invariant | n/a |
| `getTempEffType` | `5996-6012` | single `t2pos` lookup; returns fail (`0`) when the recorded type is `0xFFFFFFFF`/`VOID`; also returns signedness | `0` (fail) |

The contiguity invariant holds today: `nextTemp` appends sequentially
(`lower.zig:933-969`), the async step renumbers with `+2` (`async_state_machine.zig:991-997`),
and the driver copies the original contiguous list before appending
(`async_state_machine.zig:812-816`, `:921`). The lookup *contracts* still differ,
so the safe contraction keeps them as distinct accessors.

### 1.4 Duplicate AST walks (M-7)

| Walk | Definition | Call sites |
|---|---|---|
| `d5BaseChainHasIndex` | `sf/src/lower.zig:6944-6958` | `5922` (`lowerLValueAddr`), `6646` (`index_access` store), `12835` (`lowerSliceBaseAddrPtrType`) |
| `d5BaseChainHasNestedField` | `sf/src/lower.zig:6965-6985` | `5923` (`lowerLValueAddr`), `6646` (same combined predicate) |

Both start at `node_idx`, follow `child_0` through
`field_access` / `index_access` / `deref` / `paren_expr`, and stop at any other
kind or after 64 nodes. They differ only in what they accumulate:

- `HasIndex`: true on the **first** `index_access` in the chain.
- `HasNestedField`: true when at least **two** `field_access` nodes occur; it
  traverses *through* `index_access`.

At `5922-5923` both are computed independently; `5929` uses
`lv_has_nested && !lv_has_idx` to set the force flag. At `6646` they are
OR-ed. At `12835` only the index fact is used.

### 1.5 Affected compiler paths (summary)

- **M-6:** function-pointer hidden-return typedefs, array shape/source-form
  validation, field/index/local/global/pointer array copies, hidden-result
  calls and DCE, optional wrap/unwrap, tagged-union array payloads, and the
  `emitBaseIdxAccess` pointer-to-array spelling.
- **M-7:** D5/D18 nested l-value address composition for
  `s[i].field[j] = x` / `a[i].field[j] = x` and `lowerLValueAddr`, plus
  slice-base pointer typing. Primary behavioural fixtures:
  `repro/compiler_defects/D18_nested_array_field_store/*`,
  `repro/compiler_defects/I9_array_sources/d18_lvalue_return.zig`, and the
  `d31_stored_source_*` / `D31_nested_array_param_to_*` matrix cases.

---

## 2. Merge safety proof

### 2.1 Safe M-6 contraction: one pointer→array classifier

`arrayValueShapeOfType` (`5467-5470`) and `isBasePtrToArray` (`161-164`)
contain the same sequence:

1. reject non-`ptr_type`/`many_ptr_type`;
2. take `ptr_items[payload_idx].base`;
3. `typeIsPlainArray(pointee)`.

For every **valid** type id the extracted sequence is result-identical. It is
not unconditional, because the old `isBasePtrToArray` indexed
`hoisted_temps`/`types_items` without validating `btid`; on an invalid or
out-of-range type id the old path was raw out-of-bounds/undefined behaviour,
while `ptrPointeeIfArray` returns 0. That invalid-input change is intentional
hardening and is recorded in §3.4. The remaining `arrayValueShapeOfType` body
is precisely *"direct array → itself; otherwise the pointer classifier"*, and
the remaining `isBasePtrToArray` body is *"the pointer classifier on the same
hoisted slot"*. `arrayValueShapeOfTemp` can be folded because
`arrayValueShapeOfType` has exactly one caller (`:5475`).

### 2.2 NO-GO: one `arrayInfo(temp)` predicate for all five helpers

The helpers are not interchangeable predicates. One concrete type per row:

| Value | `typeIsPlainArray` | `arrayValueShape*` | `isBasePtrToArray` | `tempTypeIsArray` | `optionalPayloadIsArray` |
|---|---|---|---|---|---|
| temp of `[4]u8` | true | `[4]u8` | **false** | **true** | n/a |
| temp of `*[4]u8` / `[*][4]u8` | false | `[4]u8` | **true** | **false** | n/a |
| type `?[4]u8` | false | `0` | n/a | n/a | **true** |

Therefore a single boolean (or a single "shape") cannot preserve all call
sites:

- `isBasePtrToArray` must stay false for a direct array while
  `arrayValueShapeOfTemp` must be non-zero.
- `tempTypeIsArray` must stay false for a pointer-to-array while
  `arrayValueShapeOfTemp` must be non-zero.
- `optionalPayloadIsArray` tests a different type position entirely.

The temp accessors are also not interchangeable: `hoistedTypeOf` (`t2pos_conc`,
non-`UNDEFINED` filter, miss 0), `getTempTypeByIndex` (`t2pos`, raw first match,
miss `0xFFFFFFFF`), and `isBasePtrToArray`'s raw contiguous index have different
contracts. Replacing one with another cannot be proven equivalent for all
inputs without enforcing a new global invariant. Per the I11 rule, this merge
is **BLOCKED** and is excluded from the F11b contract.

### 2.3 M-7 equivalence proof

Let `C(start)` be the sequence of nodes visited by following `child_0` while
the current kind is in `{field_access, index_access, deref, paren_expr}`,
stopping at the first other kind or after 64 visits.

- `HasIndex(start)` = ∃ `index_access` in `C`.
- `HasNestedField(start)` = `count(field_access in C) >= 2`.

A single walk that visits exactly `C` once, sets `has_index` on any
`index_access` **without stopping**, increments `field_count` on any
`field_access`, continues through `deref`/`paren_expr`, and stops on any other
kind returns exactly those two predicates. The equivalence holds for every
prefix and every stop condition, including the 64-node guard. The only
implementation trap is: **do not `return` on `index_access`** (the old index
walk did, but its result was already fixed); the merged walk must continue so
the nested-field count remains identical to the old nested walk.

### 2.4 Quantification

Line counts are full function definitions (signature + body + closing brace)
at source-analysis base `4223960f`.

| Item | Before | After | Change |
|---|---|---|---|
| `isBasePtrToArray` | 11 | 5 | −6 |
| `arrayValueShapeOfType` | 11 | 0 (folded) | −11 |
| `arrayValueShapeOfTemp` | 3 | 5 | +2 |
| **new** `ptrPointeeIfArray` | 0 | 10 | +10 |
| `typeIsPlainArray`, `tempTypeIsArray`, `optionalPayloadIsArray` | 14 | 14 | 0 |
| **M-6 full-definition total** | **39** | **34** | **−5** |
| M-6 comments | ~6 | ~6 | ~0 |
| `d5BaseChainHasIndex` | 15 | 0 | −15 |
| `d5BaseChainHasNestedField` | 21 | 0 | −21 |
| **new** `D5BaseChainFacts` + walk | 0 | ~21 | +21 |
| **M-7 body total** | **36** | **~21** | **≈−15** |
| M-7 comments / call-site locals | ~8 / 0 | ~3 / +2 | ≈−3 |

**Independent failure paths**

- M-6: duplicated `ptr/many_ptr → pointee → array` classifications **2 → 1**;
  duplicated direct-array kind tests (`typeIsPlainArray` vs the inline check in
  `arrayValueShapeOfType`) **2 → 1**; listed M-6 helper count **5 → 5** (one
  folded, one new internal helper added). Three temp lookup paths are
  intentionally **kept**.
- M-7: walk loops **2 → 1**; guard counters **2 → 1**; sites that traversed the
  chain twice (`5922-5923`, `6646`) now traverse **once**.

---

## 3. Frozen F11b contract

Implementation is Task 24b step 2; this task implements nothing.

### 3.1 Scope

- **M-6:** `sf/src/c89_emit.zig` only.
- **M-7:** `sf/src/lower.zig` only.
- No seed, gate, corpus, or unrelated doc change in F11b itself.
- F11b is independent of, but compatible with, Task 24b I-2/I-3: the new
  pointer classifier may be consumed by I-2's `resolveArrayCopyForm`; do not
  duplicate its shape preflight.

### 3.2 M-6 exact edits

1. Add one internal classifier near the array helpers (for example after
   `arrayTypesSameShape`, before `arrayValueShapeOfTemp`):

```zig
fn ptrPointeeIfArray(emitter: *C89Emitter, tid: u32) u32 {
    if (typeIsPlainArray(emitter.registry, tid)) return @intCast(u32, 0);
    if (tid == @intCast(u32, 0xFFFFFFFF) or tid == type_mod.TYPE_UNDEFINED or tid == type_mod.TYPE_VOID) return @intCast(u32, 0);
    if (tid >= emitter.registry.types_len) return @intCast(u32, 0);
    var ty = emitter.registry.types_items[@intCast(usize, tid)];
    if (ty.kind != type_mod.TypeKind.ptr_type and ty.kind != type_mod.TypeKind.many_ptr_type) return @intCast(u32, 0);
    var pbase = emitter.registry.ptr_items[@intCast(usize, ty.payload_idx)].base;
    if (typeIsPlainArray(emitter.registry, pbase)) return pbase;
    return @intCast(u32, 0);
}
```

2. Fold `arrayValueShapeOfType` into `arrayValueShapeOfTemp`
   (`arrayValueShapeOfType` has one caller at `:5475`):

```zig
fn arrayValueShapeOfTemp(emitter: *C89Emitter, temp_id: u32) u32 {
    var stid = hoistedTypeOf(emitter, temp_id);
    if (typeIsPlainArray(emitter.registry, stid)) return stid;
    return ptrPointeeIfArray(emitter, stid);
}
```

   If review prefers to retain the type-level name, keep
   `arrayValueShapeOfType` as a two-line wrapper with the identical meaning;
   do **not** change its result.

3. Rewrite `isBasePtrToArray` to keep its **exact** hoisted-slot lookup and only
   replace the pointer classification:

```zig
fn isBasePtrToArray(emitter: *C89Emitter, base_temp: u32) u8 {
    var btid = emitter.current_fn.hoisted_temps.items[@intCast(usize, base_temp)].type_id;
    if (ptrPointeeIfArray(emitter, btid) != @intCast(u32, 0)) return @intCast(u8, 1);
    return @intCast(u8, 0);
}
```

   The hoisted-slot lookup itself is unchanged, and valid type ids produce the
   same result. Invalid/out-of-range `btid` values no longer cause a raw
   `types_items` out-of-bounds read: `ptrPointeeIfArray` returns 0. This is an
   intentional invalid-input hardening, not a claim of unconditional identity.

4. Leave `typeIsPlainArray`, `tempTypeIsArray`, and `optionalPayloadIsArray`
   unchanged. In particular:
   - do **not** route `tempTypeIsArray` through `arrayValueShapeOfTemp`
     (pointer-to-array polarity);
   - do **not** route `isBasePtrToArray` through `arrayValueShapeOfTemp`
     (direct-array polarity);
   - do **not** unify `hoistedTypeOf`, `getTempTypeByIndex`, or the raw
     `hoisted_temps` index.
5. **Deferred / out of F11b scope:** the duplicate pointer→array element
   extraction in `.assign_index` (`8215-8220`) and `.store` (`8645-8649`) is
   **not** part of this contract and must not be used to widen Task 24b I-2/I-3.
   If I-2/I-3 leave the pattern in place, it may be revisited as a separate
   follow-up after Task 24b; F11b itself does not require or authorize it.

### 3.3 M-7 exact edits

1. Add one facts type and one walk near the old helpers:

```zig
const D5BaseChainFacts = struct { has_index: bool, has_nested_field: bool };

fn d5BaseChainFacts(self: *LirLowerer, node_idx: u32) D5BaseChainFacts {
    var store = self.ctx.store;
    var cur = node_idx;
    var guard: u32 = @intCast(u32, 0);
    var field_count: u32 = @intCast(u32, 0);
    var has_index = false;
    while (guard < @intCast(u32, 64)) : (guard += 1) {
        var n = ast_mod.astStoreNodeAt(store, cur);
        if (n.kind == AstKind.index_access) { has_index = true; cur = n.child_0; continue; }
        if (n.kind == AstKind.field_access) {
            field_count += @intCast(u32, 1);
            cur = n.child_0;
            continue;
        }
        if (n.kind == AstKind.deref or n.kind == AstKind.paren_expr) { cur = n.child_0; continue; }
        break;
    }
    return D5BaseChainFacts{ .has_index = has_index, .has_nested_field = field_count >= @intCast(u32, 2) };
}
```

2. Replace call sites:
   - `5922-5923`: one `d5BaseChainFacts` result; read `.has_index` /
     `.has_nested_field` into the existing `lv_has_idx` / `lv_has_nested`.
   - `6646`: one `d5BaseChainFacts` result; test
     `.has_index or .has_nested_field`.
   - `12835`: test `.has_index`.
3. Delete `d5BaseChainHasIndex` and `d5BaseChainHasNestedField` once no caller
   remains (or keep thin one-line wrappers only if needed for review clarity;
   wrappers forfeit the line reduction but not the correctness).

### 3.4 Invariants (must hold after F11b)

1. `arrayValueShapeOfType`/`arrayValueShapeOfTemp(t)` returns the direct array
   type for an array temp, the pointee array type for a `ptr_type`/
   `many_ptr_type` to an array, and 0 otherwise — exactly as at HEAD.
2. `isBasePtrToArray(t)` is non-zero iff the hoisted temp at `t` has a
   `ptr_type`/`many_ptr_type` whose pointee is a plain array; direct arrays are
   not counted. The hoisted-slot lookup is unchanged. For a valid `btid` this
   is identical to HEAD; an invalid/out-of-range `btid` returns 0 instead of
   performing a raw out-of-bounds read.
3. `tempTypeIsArray` remains direct-type only; `optionalPayloadIsArray`
   remains optional-payload only; `typeIsPlainArray` remains direct-only.
4. Temp→type lookups stay distinct: `hoistedTypeOf` (`t2pos_conc`, non-
   `UNDEFINED`, miss 0), `getTempTypeByIndex` (`t2pos`, raw, miss
   `0xFFFFFFFF`), raw `hoisted_temps` index (contiguous invariant).
5. `d5BaseChainFacts` returns the exact pair `(d5BaseChainHasIndex,
   d5BaseChainHasNestedField)` for every AST; `index_access` records the fact
   and continues; `field_access` increments and continues; unknown kind stops;
   64-node guard preserved.
6. Emitted C is byte-identical for all existing fixtures; no new branches by
   fixture name or spelling.

### 3.5 Verification for the eventual implementation (Task 24b, not here)

- Self-host seed build: 0 errors.
- Focused gate: `bash scripts/compiler/gate_compiler_defects.sh <built compiler>`
  → `DEFECT GATE OK`, all D31 rows green.
- M-7 runtime: `repro/compiler_defects/D18_nested_array_field_store/*`,
  `repro/compiler_defects/I9_array_sources/d18_lvalue_return.zig`, and the
  `d31_stored_source_*` / `D31_nested_array_param_to_*` matrix cases.
- M-6 runtime: all 19 D31 matrix cases (especially `stored_source_optional_field`,
  `value_union_stores`, `D31_nested_array_param_to_*`, `array_param_to_*`),
  `repro/compiler_defects/D31_array_copy_sinks/async_row_source.zig`, and the
  I9 matrix (`repro/compiler_defects/I9_array_sources/run_matrix.sh`).
- Emission identity: compare `--dump-c89` before/after on the standard
  byte-identity set; any movement is a STOP.
- Full Common Battery only in Task 24b, not in Task 23.

### 3.6 Out of scope / forbidden

- No single `arrayInfo(temp)` predicate replacing the five views.
- No change to the temp lookup maps, filters, miss values, or the contiguous
  `hoisted_temps` invariant.
- No change to `arraySourceFormForTemp`, `arrayTypesSameShape`, or
  `ArrayCopySourceForm` semantics under F11b.
- No `.assign_index`/`.store` pointer→array extraction rewrite under F11b; that
  is explicitly deferred (§3.2 step 5) and must not widen Task 24b I-2/I-3.
- No seed rotation, gate pins, corpus edits, or non-I11 doc changes.
- No implementation of I-2/I-3/I-4 in I11.

---

## 4. GO / NO-GO

- **M-7 walk consolidation: GO.** Proof in §2.3; exact edits in §3.3.
- **M-6 shared pointer→array classifier: GO.** Proof in §2.1; exact edits in
  §3.2.
- **M-6 full collapse into one predicate / unified temp accessor: NO-GO,
  BLOCKED.** Counterexamples in §2.2; excluded by §3.6.
- **Overall F11b: GO only within the bounded contract above.** Task 24b may
  implement §3 as written; it must not widen it.

---

## 5. Evidence

- `/tmp/qa_audit/i11-inventory.txt` — `grep -rn` inventory of all helper and
  walk definitions/call sites at source-analysis base `4223960f`.
- `/tmp/qa_audit/i11-lookups.txt` — temp lookup definitions and the
  pointer-type classification sites.
- Static analysis only. No compiler build, no gate, no full battery, no test
  or product change in this task.
