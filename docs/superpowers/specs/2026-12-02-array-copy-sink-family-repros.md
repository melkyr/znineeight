# D31 array-copy sink family — reproduction and inventory

**Task:** 19 / R10 (reproduction/inventory), 20 / I10 (root cause + frozen
contract; no product fix), and 20a / R10a (move the two legal audit fixtures
into the corpus; no product fix).
**Base:** worktree `/workspace/znineeight/.worktrees/compiler-critical-defects`,
branch `compiler/critical-defects`, HEAD `762a2df6`, seed v155.
**Status:** D31 is **CLOSED** (F10 `af2b5460`, finalized by F11/Task 24b; v156
fixed point `9b0f17fb245692bd4a93bc8008d4ef7c`). I10 returned **GO** for the
frozen F10 contract below, R10a added the two legal I10 audit fixtures to the
corpus, F10 implemented the shared sink transport, and Task 24b added the
pointer-to-array destination fixture and the fail-closed non-array field source.
The investigation narrative below is the pre-fix record; see the v156 closeout
note at the end.

The two R10a fixtures were copied from `/tmp/i10_array_sinks/`; the remaining
Z98-only probe `async_row_source.zig` stays off-corpus.

## 1. Baseline and oracle

| Item | Value |
|---|---|
| Seed archive | `release/seed/zig1-seed.tgz` |
| Seed archive md5 | `96d427d6fedb25b57aaddafa7ab35754` |
| Seed archive SHA-256 | `400a6f29e9908dbe2979465edc38c8eb6a077b7b10539c005b42d5f9a49d385b` |
| Seed built binary | `/tmp/i10_array_sinks/zig1` |
| Fixed point (hop1 == hop2 == seed) | `edaa9547d769ef6791bb5ff612b636a6` |
| Seed build | archive `gen/` + `runtime/*.c` + `c_exit.c`, canonical `gcc -m32 -std=c89 -O0 -Wall -Wno-long-long -Wno-pointer-sign -Wno-implicit-function-declaration` |
| Official semantic oracle | Zig **0.17.1**, `/tmp/i9_array_sources/zig-x86_64-linux-0.17.1/zig` (`zig version` = 0.17.1) |
| Oracle archive SHA-256 | `3581863e3cbcfd0fce0efc682ce7e9e93da96668a977791d356a26d2a7e9b17a` |
| Z98 invocation | `/tmp/i10_array_sinks/zig1 -I sf/src -ffast --output-dir <out> <main.zig>` then `sh build_target.sh linux <out>/main` |

Zig 0.15.2 was not used anywhere. Every positive fixture and probe was executed
with the official 0.17.1 compiler, not inferred from Z98. All durable
`main.zig` files compile and run rc 0 with empty stdout on official Zig 0.17.1.

Baseline I9 matrix re-run on this v155 compiler:

```text
I9 MATRIX OK (21 fixtures, 42 checks; async nested run_ok)
```

## 2. What D31 is

F9 made array-value transport source-form aware in the shared copy helper, but
several legacy array sinks still spell the source as `&src` without consulting
`arraySourceFormForTemp`. For a C-adjusted array parameter:

- a 1D parameter such as `[2]i32` is emitted as `int a[2]` / `int* a`, so `&a`
  is the pointer object;
- a nested parameter such as `[2][2]i32` is emitted as `int (*a)[2]`, so `&a`
  is still the pointer object, not the pointed-to rows.

The affected sinks therefore copy the pointer object, or emit illegal C89 array
assignment. This is the D31 family recorded by the final whole-branch review at
`sf/src/c89_emit.zig:350-384` (`emitFieldAssign`), `:8081-8093`
(`.assign_field`), `:8095-8136` (`.assign_index`), `:8431-8505`
(`.store_field`), plus the nested `.store_global` arm at `:8297-8327`.

## 3. Ladder inventory

`D/B/R` = Z98 dump / gcc build / run rc. `NA` = not reached. Every positive
source asserts values (panic on mismatch), so a silent copy trap is detectable.

| LIR/emitter sink | Representative legal shape | Source form | Destination | Zig | Z98 D/B/R | Classification | First wrong pass |
|---|---|---|---|---|---|---|---|
| `.assign`/`emitArrayValueCopy` | `fn f(a:[2]i32){ var l:[2]i32=a; }` | adjusted param (1D) | local | rc 0 | 0/0/0 | green control | none |
| `.assign`/`emitArrayValueCopy` | I9 `nested_parameter_local` | adjusted param | local nested | rc 0 | 0/0/0 | green control | none |
| `.assign_field`/`emitFieldAssign` | `S{ .f = a }`, `f:[2]i32` | adjusted param | struct field | rc 0 | 0/0/133 | **silent** | emitter, `&src` |
| `.assign_field`/`emitFieldAssign` | `S{ .f = a }`, `f:[2][2]i32` | adjusted param | struct field | rc 0 | 0/0/133 | **silent** | emitter, `&src` |
| `.assign_index` | `rows[0] = a`, `rows:[2][2]i32` | adjusted param | indexed global row | rc 0 | 0/0/133 | **silent** | emitter, `&src` |
| `.assign_index` | `cube[1] = a`, `cube:[2][2][2]i32` | adjusted param | indexed nested row | rc 0 | 0/0/133 | **silent** | emitter, `&src` |
| `.store_field` | `s.f = a`, `s:*S`, `f:[2][2]i32` | adjusted param | pointer-to-struct field | rc 0 | 0/1/NA | **loud C** | emitter, array assignment |
| `.store_field` | `s.f = a`, `s:*S`, `f:[2]i32` | adjusted param | pointer-to-struct field | rc 0 | 0/0/0 | green control | none |
| `.store_local`/`.assign` | `g = a`, 1D local/global | adjusted param | local/global | rc 0 | 0/0/0 | green control | none |
| `.store_global` | `gm = a`, `gm:[2][2]i32` | adjusted param | global nested | rc 0 | 0/0/133 | **silent** | emitter, `&src` |
| `.load_index` decay-3 | `for (a) \|row\|` over `[2][2]i32` | adjusted param | by-value for item | rc 0 | 0/0/0 | green control | none |
| row-copy load | `const r:[2][2]i32 = a[1]` | adjusted param | local row | rc 0 | 0/0/133 | **silent** | emitter, `&src` pointer temp |
| `.store` | `p.* = a`, `p:*[2][2]i32` | adjusted param | pointer deref | rc 0 | 0/0/0 | green control | none |
| `.load`/`.load_field` | I9 field/deref/aggregate returns | stored/deref | hidden return | rc 0 | 0/0/0 | green (F9) | none |
| `.ret` hidden return | I9 `parameter_return`/`nested_parameter_return` | adjusted param | hidden return | rc 0 | 0/0/0 | green (F9) | none |
| `.wrap_optional` | `S{.f=a}` with `f:?[2]i32`; `?[2][2]i32` return | adjusted param | optional payload | rc 0 | 0/0/0 | green (F9) | none |
| optional unwrap `.?` | `o.?` where `o:?[2][2]i32` | optional | local/field | rc 0 | dump 2 | Z98 parse reject `error[2000]` | front end; not D31 |
| `.store`/`.load` async | I9 `async_nested_parameter` | Z98 async | async frame/local | not legal official 0.17 (Z98 builtins) | 0/0/0 | Z98-only green | none |
| array field initialization | literal/comptime `S{.f=[2]i32{...}}` | stored/comptime | struct field/global | rc 0 | 0/0/0 | green control | none |
| global initialization | module `const gs = S{.f=...}`; `var gm=[2]i32{...}` | comptime | global | rc 0 | 0/0/0 | green control | none |
| call-result source | `S{ .f = make() }` | stored temp | struct field | rc 0 | 0/0/0 | green control | none |
| deref source | `S{ .f = p.* }` | deref temp | struct field | rc 0 | 0/0/0 | green control | none |
| optional-payload source | `S{ .f = o.? }` | optional | struct field | rc 0 | dump 2 | Z98 parse reject `error[2000]` | front end; not D31 |
| union payload destination | `U{ .f = a }`, `U.f:[2]i32` | adjusted param / stored | union payload | rc 0 | 0/1/NA | **loud C** | emitter, array assignment |
| array literal -> indexed row | `rows[0] = [2]i32{1,2}` | stored/comptime | indexed row | rc 0 | 0/0/0 | green control | none |

Findings:

- The missing parameter-source sinks are `.assign_field`/`emitFieldAssign`,
  `.assign_index`, nested `.store_global`, `.store_field` nested arrays, and the
  row-copy load path.
- `.store` and `.wrap_optional` already use the F9 source-form helper and are
  green; local `.assign` and 1D `.store_global` are green.
- The union-payload and nested `.store_field` failures are not
  parameter-source-only: stored sources fail the same way, so they are general
  array-store sinks in the D31 family, not source-form-specific.
- The row-copy load failure is also general: a stored-source row copy fails.
- Optional unwrap `.?` and async stores are outside the legal official-Zig-0.17
  durable set for this task: `.?` is a Z98 parse gap, and the async builtins are
  Z98-only. They are excluded rather than forced into the corpus.

## 4. Emitted-C evidence (current v155)

Representative lines, relative to `/tmp/i10_array_sinks/`:

| Case | Emitted C | Meaning |
|---|---|---|
| 1D param -> field | `((unsigned char*)&zT_1.f)[_j] = ((unsigned char*)&a)[_j];` | `a` is `int*`; `&a` is the pointer object |
| nested param -> field | `((unsigned char*)&zT_1.f)[_j] = ((unsigned char*)&a)[_j];` | `a` is `int (*)[2]`; should read `a` |
| 1D param -> row | `((unsigned char*)&zG_rows[zT_2])[_i] = ((unsigned char*)&a)[_i];` | same hardcoded `&a` |
| nested param -> row | `((unsigned char*)&zG_cube[zT_2])[_i] = ((unsigned char*)&a)[_i];` | same hardcoded `&a` |
| nested param -> global | `((unsigned char*)&zG_gm)[_i] = ((unsigned char*)&a)[_i];` | nested `.store_global` uses `.stored` unconditionally |
| nested param -> *S field | `s->f = a;` / `s->f[_j] = a[_j];` | illegal array assignment, loud gcc failure |
| nested param row copy | `zT_3 = &a[zT_2]; ... &zT_3` | copies pointer object, not row bytes |
| union payload | `zT_1.payload.f._0 = a;` | illegal array assignment |
| 1D param -> local | `local[_i] = a[_i];` | correct control |
| 1D param -> global | `zG_g[_i] = a[_i];` | correct control |
| by-value `for` row | `((unsigned char*)&row)[_i] = ((unsigned char*)&a[zT_6])[_i];` | correct control |
| `.store` through pointer | `(*p)[_i] = a[_i];` / byte copy | correct control (F9 `.store`) |

## 5. Existing coverage vs missing coverage

Existing coverage that stays green on v155:

- **I9 21-fixture matrix** (`repro/compiler_defects/I9_array_sources/`, 42
  checks OK): array parameter -> local (1D/nested), parameter -> hidden return
  (1D/nested), optional array returns, optional field/deref return, field local,
  field call argument, tail field parameter, deref return, aggregate variants,
  mutable-parameter reject, zero-length shapes, D29 independent failure, and the
  Z98-only async nested store/load.
- **D17/D25**: optional array return wrapping and hidden-result transport from
  stored sources.
- **F2a**: local array-by-value transport.
- **D18/D7.3**: nested field/index writes from stored lvalues.
- **D24**: untyped nested array-literal materialization.
- **D28**: zero-length storage.
- **I8**, **H1**, `array_value_copy`, `nested_agg_write_ok`: unchanged green
  boundaries.

Missing before this task (now reproduced):

- array parameter (C-adjusted source) -> `emitFieldAssign` struct field (1D and
  nested);
- array parameter -> `.assign_index` row (1D and nested);
- nested array parameter -> `.store_global`;
- nested array parameter -> `.store_field` pointer-to-struct field;
- row copy / row load from an array value (parameter and stored);
- union array payload assignment (parameter and stored).

## 6. New durable repros

All are legal Zig 0.17 shapes and use `expected.rc` = `0` with empty
`expected.txt` as the desired green contract. Current failure modes are open
D31 evidence, not fixed status.

| Durable case | Shape | Zig rc | Z98 D/B/R | Current class | Failure mode |
|---|---|---|---|---|---|
| `d31_array_param_to_field_xmod` | 1D param -> struct field | 0 | 0/0/133 | OK | silent wrong copy |
| `d31_nested_array_param_to_field_xmod` | nested param -> struct field | 0 | 0/0/133 | OK | silent wrong copy |
| `d31_array_param_to_row_xmod` | 1D param -> indexed global row | 0 | 0/0/133 | OK | silent wrong copy |
| `d31_nested_array_param_to_row_xmod` | nested param -> indexed row | 0 | 0/0/133 | OK | silent wrong copy |
| `d31_array_param_to_ptr_field_xmod` | nested param -> `*S` field | 0 | 0/1/NA | FAIL | loud C89 array assignment |
| `d31_nested_array_param_to_global_xmod` | nested param -> global | 0 | 0/0/133 | OK | silent wrong copy |
| `d31_array_param_row_copy_xmod` | row copy from nested param | 0 | 0/0/133 | OK | silent wrong copy |
| `d31_array_param_union_payload_xmod` | 1D param -> union payload | 0 | 0/1/NA | FAIL | loud C89 array assignment |
| `d31_array_param_to_local_xmod` | 1D param -> local | 0 | 0/0/0 | OK | green control |
| `d31_array_param_to_global_xmod` | 1D param -> global | 0 | 0/0/0 | OK | green control |
| `d31_array_param_for_value_xmod` | by-value `for` over param | 0 | 0/0/0 | OK | green control |
| `d31_array_param_optional_field_xmod` | 1D param -> `?[2]i32` field | 0 | 0/0/0 | OK | green control |
| `d31_stored_source_row_copy_xmod` | stored-source row copy | 0 | 0/0/133 | OK | silent wrong copy |
| `d31_stored_source_union_payload_xmod` | stored-source union payload | 0 | 0/1/NA | FAIL | loud C89 array assignment |
| `d31_stored_source_nested_ptr_field_xmod` | stored-source nested `*S` field | 0 | 0/1/NA | FAIL | loud C89 array assignment |
| `d31_stored_source_optional_field_xmod` | stored-source optional field | 0 | 0/0/0 | OK | green control |
| `d31_stored_source_controls_xmod` | stored-source controls for field/row/ptr-field-1D/local/global/for | 0 | 0/0/0 | OK | green control |
| `d31_row_sources_xmod` | row to field/optional/tagged-union/global/indexed row/`*S`/`*[N]T`/return | 0 | 0/1/NA | FAIL | loud C89 assignment; lowering-first return, tagged-union fact |
| `d31_value_union_stores_xmod` | value struct field + untagged union array store | 0 | 0/1/NA | FAIL | loud C89 bogus `.f_` and array assignment |

Why 13 of the 19 cases are corpus `OK` despite runtime failures: the classifier
compiles generated C and does not run programs. Six cases are `FAIL` because
generated C is invalid. This is expected and is why the fixtures assert values
and carry explicit NOTES.

## 7. Corpus movement

`scripts/corpus/classify` was run before and after adding the cases with the
same seed-built v155 compiler.

| Measurement | Dirs | OK | GREEN | FAIL | ICE | CRASH | Class md5 |
|---|---|---|---|---|---|---|---|
| Initial before R10 | 1286 | 1098 | 62 | 126 | 0 | 0 | `9363f3e52bc9268fd73b0dfb6e5f44f4` |
| After initial 13 cases | 1299 | 1109 | 62 | 128 | 0 | 0 | `1d95fedf10bb94e1cfd59259717ee973` |
| After review stored-source cases | 1303 | 1111 | 62 | 130 | 0 | 0 | `36bb31aaf7da499cd41fdf81d35f493c` |
| After R10a audit fixtures | 1305 | 1111 | 62 | 132 | 0 | 0 | `2da7b927cf9a926eca984f1e6f672ac1` |

The initial 13 cases added 13 lines (1286 -> 1299); the review fix added 4
stored-source lines (1299 -> 1303); R10a added 2 loud-C lines (1303 -> 1305).
Total diff vs the initial universe is 19 new `d31_*` lines with zero movers
among existing directories.
`scripts/corpus/frozen_1124.txt`, `scripts/stdlib/expected_dirs.txt`, pins,
goldens, and seed were not edited.

## 8. Files changed

- Created `docs/superpowers/specs/2026-12-02-array-copy-sink-family-repros.md`.
- Created 17 R10 `repro/mi_matrix/d31_*_xmod/` directories, then R10a added 2
  more (`d31_row_sources_xmod`, `d31_value_union_stores_xmod`) for 19 total,
  each with `main.zig`, `expected.rc`, `expected.txt`, `NOTES.md`.
- Modified `examples/torrent_example_defects.md` (D31 open family, subcase table,
  durable paths, next free slot).
- Modified current v155 corpus counts/class md5 only in `README.md` and
  `docs/sf/QUICK_REF.md`.
- No `sf/src`, seed, pinned, frozen, golden, stdlib, or product file changed.

## 9. Self-review and concerns

- Seed rebuild reproduced the v155 fixed point `edaa9547…` exactly.
- All new `main.zig` files are legal Zig 0.17 and pass the official oracle
  (build/run rc 0, empty stdout).
- No product code was changed; D31 is recorded OPEN, not fixed. D29/D30 statuses
  are untouched except the required next-free-slot text.
- Corpus movement is from six loud-C cases (four prior plus the two R10a
  fixtures); the seven silent failures and six green controls are intentionally
  `OK` under the compile-only classifier.
- Stored-source repros now pin row copy, union payload, nested `*S` store, and
  optional field. Union, nested `*S`, and row-copy are not parameter-source-only.
  The `.?` optional-unwrap probes and async stores are separate/front-end or
  non-official shapes and were excluded from the durable legal-Zig set. Hardware
  evidence remains pending.

## 10. I10 root-cause result and frozen F10 contract (2026-12-04)

The full investigation is also recorded in
`2026-12-02-compiler-critical-defect-root-causes.md` under **D31 / I10**. This
section preserves the inventory-side verdict and acceptance boundaries. No F10
implementation occurred.

### 10.1 Re-verified figures and first wrong pass

The scratch runner re-ran every I10 durable fixture with both compilers:
`D31 AUDIT cases=17 mismatches=0 expected=7 silent/4 loud/6 green` (the
baseline before R10a's two corpus additions). Every official-Zig-0.17.1
build/run returned 0 with empty stdout. The I9 runner again printed
`I9 MATRIX OK (21 fixtures, 42 checks; async nested run_ok)`.


| Subcases | First wrong pass |
|---|---|
| Param -> 1D/nested struct field | **Emitter sink:** valid `.assign_field` (`lower.zig:4342-4353`) reaches hardcoded `&a` at `c89_emit.zig:350-384`. |
| Param -> 1D/nested indexed row | **Emitter sink:** valid `.assign_index` (`lower.zig:6644-6648,6688`) reaches hardcoded `&src` at `c89_emit.zig:8107-8136`. |
| Nested param -> global | **Emitter sink:** valid `.store_global` (`lower.zig:6608-6612`) reaches unconditional `.stored` at `c89_emit.zig:8315-8322`. |
| Param/stored row copy | **Emitter source-form selection:** valid pointer-to-row `.load_index` (`lower.zig:6491-6519,6538`) is misclassified as stored at `c89_emit.zig:5460-5468`; 1D emits `src[_i]` instead of `(*src)[_i]`, nested copies `&src`. |
| Nested param/stored -> `*S` field | **Emitter sink:** valid `.store_field` (`lower.zig:7441`) loses array detection on pointer bases at `c89_emit.zig:8453-8462`, then emits plain array assignment at `:8498-8505`. |
| Param/stored -> tagged-union payload | **Emitter sink:** valid `.assign_field` has variant name and intentionally zero `field_type_id` (`lower.zig:784-800`; `lir.zig:52-65`); `emitFieldAssign` misses the array at `c89_emit.zig:324-340` and emits plain assignment. |
| Six green controls | No wrong pass: 1D local/global, by-value `for` (`decay=3`), param/stored optional fields, and stored field/row/ptr-field-1D/local/global/for controls. |

The 11 pre-R10a failures are emitter-first. The two R10a fixtures add two
lower representation-fact losses (return temp and tagged-union payload) on top
of emitter sinks. Sema, LIR operation selection for the other cases, and the
C-adjusted parameter ABI are correct. The stored union, stored nested `*S`, and
stored row failures remain independent proof that D31 is not
parameter-source-only.

### 10.2 Complete related-sink audit

- `.assign`, `.ret`, `.wrap_optional`, and `.store` already use the F9
  classifier/dispatcher and need only generalized pointer-to-array
  classification.
- `.store_local` and `.store_global` must derive array value type from an array
  temp or pointer-to-array and dispatch/classify. `.load_local` has a genuinely
  stored named source but must use the general dispatcher for nested results.
- `.assign_index` must resolve `base[idx]` / `(*base)[idx]` once and use shared
  forced-byte copy. `emitBaseIdxAccess` `decay=3` is correct today and must be
  factored byte-identically with explicit `.stored`; `decay=0/1/2` and scalar
  assignment stay unchanged.
- `emitFieldAssign` / `.assign_field` must resolve the full designator once,
  recognize ordinary and tagged-union array destinations, and preserve D24's
  non-array zero-fill and DCE output. `.store_field` must use recorded
  `field_type_id` and resolve once, covering value/pointer struct and untagged
  union arrays without bogus `.f_` reconstruction.
- `.load_field` uses an actual stored field designator; `.load` uses explicit
  `.deref`; `.ret_void` uses a known local temp; optional unwraps read stored
  `.value`. Those unconditional `.stored` calls are correct and stay
  byte-identical. `.load_global` is alias-only.
- Runtime struct/union initialization has valid LIR for the durable cases.
  Module/comptime initialization uses constant-init trees, not runtime source
  temps, and stays unchanged. Async store/load uses the same emitter ops; no
  async pass/layout/ABI edit is needed. Tuple-with-array rejection and
  error-union array-payload exclusion remain unchanged.

Scratch audit also proved two lower representation-fact losses:

1. Direct `return a[0]` (including after suspension) overwrites pointer-to-array
   with the array return type at `lower.zig:14389-14396`; the address load then
   targets an array temp. This is **lowering-first**, not an async-transform
   defect.
2. Tagged-union row payload fails variant selection because `lowerFieldRecord`
   at `:784-800` only matches exact temp type, not pointer-to-array. This is
   **lowering-fact-first**.

The R10a corpus fixtures `d31_row_sources_xmod` and
`d31_value_union_stores_xmod` each build/run 0 with empty output on official Zig
and fail generated-C build on v155. Z98-only `async_row_source.zig` also fails
generated-C build and remains off-corpus. Value-struct `.f_` and untagged-union
direct assignment are emitter-first.

### 10.3 Verdict and rejected patches

**GO: one shared source-form policy, multiple sink routes, two small lower fact
fixes.** It is not one defective line and not emitter-only. The shared resolver
must recognize stored arrays, C-adjusted parameters, and pointer-to-array
values; legacy emitter sinks must call it; aggregate destination designators
must be resolved once.

Rejected:

- per-sink `&a` -> `a` / `if param` patches (miss stored and aggregate sinks);
- emitter-only scope (misses the two lower fact losses);
- broad row materialization (extra temps/copies and still misses legacy sinks);
- removing array-field decay (breaks F9/D18/D7.3);
- changing C parameter ABI (unnecessary and does not fix stored sources);
- `memcpy` or runtime helpers (existing C89 loops suffice);
- zero-fill/reject of valid arrays (discards values or violates parity);
- async-transform changes (the probe shares ordinary return lowering).

### 10.4 Frozen F10 product and test contract

**Product files: `sf/src/lower.zig` and `sf/src/c89_emit.zig` only.**

1. `lowerFieldRecord` (`lower.zig:784-800`): match pointer/many-pointer-to-array
   pointee type for tagged-union payload variants, retaining zero
   `field_type_id`, recorded names, subfield map, exact-array behavior, and LIR
   layout.
2. `lowerStmtLeafReturn` (`:14389-14396`): preserve pointer/many-pointer-to-array
   temp type when returning the same array; all other return/tail/defer/error
   and non-array behavior stays unchanged.
3. `c89_emit.zig:5443-5540`: one resolver accepts exactly an array temp of the
   required shape or pointer/many-pointer to that shape. Select `.stored`,
   `.adjusted_param` by `current_fn.params` temp identity for 1D and nested
   parameters, or `.deref`. Unknown/missing/mismatched forms are invalid and
   never default to stored. Both dispatchers validate before output and fail
   with `ERR_9001_ICE` + flush/exit rc 3 before writing a copy statement.
4. Keep scalar/nested `emitArrayValueCopy`; add forced-byte shared entry for
   legacy byte sinks. Parameterize only `_i` versus legacy `_j` spelling inside
   shared helpers so existing stored C and eight pins stay byte-identical.
5. Route `.store_local` (`:8242-8253`), `.load_local` (`:8202-8213`),
   `.store_global` (`:8297-8323`), `.assign_index` (`:8107-8136`),
   `emitBaseIdxAccess` `decay=3` (`:214-232`), `emitFieldAssign` /
   `.assign_field` (`:274-416`, `:8081-8093`), and `.store_field`
   (`:8431-8505`) exactly as audited above. Existing classifier users and
   proven explicit-form users retain their routes and output. No sema, LIR
   layout, async, signature, runtime/support, or public-language edit.

**Durable acceptance:**

- Add all 19 D31 corpus cases to `scripts/compiler/gate_compiler_defects.sh`
  as build **and run** gates; each must dump/build/run rc 0 with empty stdout.
  RED remains 7 silent `0/0/133`, 6 loud `0/1/NA`, 6 green `0/0/0`.
- Keep the Z98-only `async_row_source.zig` off-corpus. R10a already placed
  `d31_row_sources_xmod` (all row sinks) and `d31_value_union_stores_xmod`
  (nested value struct and untagged union) in the corpus from the proven scratch
  shapes. F10 makes all 20 fixtures Z98 dump/build/run 0 with empty stdout; the
  19 corpus cases also build/run 0 empty on official Zig.
- F10 therefore proves **20 runtime gates: 19 corpus official-oracle arms plus
  one off-corpus Z98-only async case**. **Historical (F10-time contract,
  superseded):** the final count is 20 corpus fixtures plus the one async case,
  **21 runtime gates**; the 20-gate F10 statement above is preserved as the
  historical record. Emitted C must have no array assignment
  or bogus `.f_`; adjusted sources omit `&`, scalar rows use `(*src)[_i]`,
  nested bytes use `src`.

- Prove stored-source `.c/.h` byte identity for I9, D17/D25, F2a, D18/D7.3,
  D24, D28, `array_value_copy`, and `nested_agg_write_ok`; run safe/fast and
  strict-C89 checks.

**Invariants / exclusions:** C89 only; no VLA, compound literal, `memcpy`,
runtime helper, heap, support-file, sema/decay/coercion/LIR-layout/async-layout,
public ABI, or public-language change. Optional flag/trap order, hidden result
and optional-struct ABI, stdcall, extern/export negative boundaries, async
result pointers, Windows imports, evaluation order, DCE, global aliases,
non-array output, and unaffected stored-array C stay unchanged. Error-union
array payloads, `.unwrap_optional_abi`, optional `.?`, D29, D30,
tuple-with-array rejection, and array-of-slices global literals are excluded.

### 10.5 Blast radius, full battery, and v156

- I9 remains 21/42 with D29 independently failing and mutable parameter
  rejecting; D17/D25 print `left right` / `2 6`; F2a `5 6 7`; D18 `0 0`, `0 0`,
  `11`; D7.3 `5 6`, `7 9`; D24 `3`; D28 `0` without `{  }`; H1 `42`;
  `array_value_copy` `11`; `nested_agg_write_ok` `77 88 77 88`.
- Only the six loud D31 corpus cases flip FAIL -> OK. Forecast: 1305 dirs =
  **1117 OK / 62 GREEN / 126 FAIL / 0 ICE / 0 CRASH**, with zero other movers;
  class md5 must be measured. Frozen-1124 stays 1124 lines, md5
  `74aa4b134b557299dd1b40ab31a7f582`, zero movers.
- Eight safe/fast pins stay: mud `48200c70caee996ce36cafe01a1b620a` /
  `7d0bc17bde325434be90b6d3d887070e`; gol
  `2061d11e86ac97430ad9e185399dc7a4` /
  `2040edac91bb6a6f7526a1dda695b331`; lisp
  `59831c00bcf4b4ab24ee362ed18b01b9` /
  `d51f210323ef7618bda4dbfa78aeeb34`; json
  `49914ca307e12df965030780623d735f` /
  `c7b3f90c11ba07f5e1062a8fa9749d2e`. All four fast values were reproduced in
  I10. Existing `_j` copies in the pins make loop-spelling identity mandatory.
- Stdlib 377/0 + crosscheck 10/0; emit support 9/9; closeout `CLOSEOUT OK` with
  A2 `96654b39`, B2 `3fb6709e`, B3 `19a16722`, B4 `ad947e1e`, B6 `17c95831`;
  29/29 examples. Goldens stay gol `fcbf7e7cead5082f0a8caadd5a8f0ff9`, lisp
  `b3d9f8974da24ddbf9d389f3d7d97322`, json
  `8bda3d5a1ec07d14a301bc343df32bf8`, mud server
  `66c8f0abb926cca7baf9a0d1692ab318`, mud client
  `93147d0f0bbd983a9d844fea8b7a6fa7`.
- Windows CRT/no-CRT `XRUNRC=0`, no-CRT only `KERNEL32.DLL`,
  compat/prelude/import gates green, worktree-rooted Wine parity. No ABI or
  import movement. Hardware remains PENDING; Wine is not hardware proof.

After RED/GREEN, F10 runs the full Common Battery Gate: source build with
hop1/hop2/hop3 (`hop2 == hop3 == F_new`), focused gate, corpus differential,
frozen, pins, stdlib/crosscheck, emit support, every compiler gate including
strict C89, closeout, five goldens, 29 examples, and all Windows gates with
`ROOT` at this worktree. Any unlisted movement is STOP.

Any product change requires **v156** after F10 green/review under Task 22
authorization: final battery; `scripts/seed/archive_seed.sh` archive + Win9x zip
+ changelog; current `std*.zig` archive/zip/source identity; manifests; fixed
point; counts and measured hashes; then current seed/count/ledger records. I10
rotates nothing and invents no v156 hash.

### 10.6 I10/R10a files and concerns

I10 modified only this inventory and
`2026-12-02-compiler-critical-defect-root-causes.md`; R10a then added the two
legal audit fixtures under `repro/mi_matrix/` and updated the same docs plus
`examples/torrent_example_defects.md`, `README.md`, and `docs/sf/QUICK_REF.md`.
No product code, seed, F10, push, or review dispatch occurred.

Concerns: hardware remains pending; async row has no official oracle; GO is
conditional on the exact two-lower-site/shared-emitter contract. Any additional
upstream source-form loss, public ABI/language need, or unlisted battery
movement stops F10 rather than widening scope.

### 10.7 v156 closeout (F10 + F11/Task 24b)

- F10 (`af2b5460`) implemented the shared sink transport; the focused gate
  covers the 19 then-existing legal-Zig corpus fixtures plus the Z98-only async
  row source, all green.
- F11/Task 24b (`3049734d`) added `d31_ptr_array_destinations_xmod` (indexed
  pointer-to-array destination `p[0] = a` and whole-array dereference store
  `p.* = a`) plus a fail-closed `tuple_source.zig` negative control, bringing
  D31 to 20 legal-Zig corpus fixtures + 1 off-corpus async case. The final
  compiler is md5/fixed point `9b0f17fb245692bd4a93bc8008d4ef7c`.
- Final full battery: corpus `1306 = 1118 OK / 62 GREEN / 126 FAIL / 0 ICE / 0
  CRASH`, class md5 `528bdbe99f1d47abc2dbd1f5df0ea978`; frozen-1124
  `74aa4b134b557299dd1b40ab31a7f582`, zero movers; eight dump pins exact.
- Seed v156: archive md5 `8657d76cb216583e6560964e983b734a`; Win9x zip md5
  `39d690084591fefa771efed6b52baee0`; `gen/` 48 `.c` + 49 `.h` (13,103,893
  bytes); `lib/` 69 std files, manifest md5
  `aca9e7cd3938ac6994a979c68d4e5f95`; archive/zip `lib/` byte-identical to the
  current `sf/src/std*.zig`.
- D29 (hidden-name collision) and D30 (string-literal→slice coercion) remain
  OPEN. OWC 1.9 / MSVC 6 / MinGW GCC 3.4.2 P4 / Win98 hardware evidence remains
  PENDING; Wine is supporting evidence only.
