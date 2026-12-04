# D31 array-copy sink family — reproduction and inventory

**Task:** 19 / R10 (reproduction and inventory only; no product fix).
**Base:** worktree `/workspace/znineeight/.worktrees/compiler-critical-defects`,
branch `compiler/critical-defects`, HEAD `a785e5b2`, seed v155.
**Status:** D31 remains **OPEN**. No `sf/src` change, no I10/F10 work, no seed
rotation.

Scratch evidence lives under `/tmp/i10_array_sinks/` only.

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

Why 13 new cases are corpus `OK` despite failing at runtime: the classifier
compiles generated C and does not run programs. Four cases are `FAIL` because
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

The initial 13 cases added 13 lines (1286 -> 1299); the review fix added 4
stored-source lines (1299 -> 1303). Total diff vs the initial universe is 17 new
`d31_*` lines with zero movers among existing directories.
`scripts/corpus/frozen_1124.txt`, `scripts/stdlib/expected_dirs.txt`, pins,
goldens, and seed were not edited.

## 8. Files changed

- Created `docs/superpowers/specs/2026-12-02-array-copy-sink-family-repros.md`.
- Created 17 `repro/mi_matrix/d31_*_xmod/` directories, each with `main.zig`,
  `expected.rc`, `expected.txt`, `NOTES.md`.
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
- Corpus movement is only by the two loud-C cases in the initial set plus the
  two stored-source loud-C cases; the silent cases are intentionally `OK` under
  the compile-only classifier.
- Stored-source repros now pin row copy, union payload, nested `*S` store, and
  optional field. Union, nested `*S`, and row-copy are not parameter-source-only.
  The `.?` optional-unwrap probes and async stores are separate/front-end or
  non-official shapes and were excluded from the durable legal-Zig set. Hardware
  evidence remains pending.
