> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# Durable compiler defect repros (off-corpus)

Durable repro fixtures for the compiler defects tracked in
`examples/compiler_defects.md`. The still-open entries are **D16, D19,
D20, D21, D29, D30, D32, D33, D34, D35, D36, D37, D38**; this directory's
fixed/closed fixtures are **D17, D18, D22, D23, D24, D25, D26, D28, D31** and
remain as regression gates. This tree pins committed behavior only; it does not
reclassify a defect.

Every subdirectory has its own `NOTES.md` with the compiler path/md5, exact
commands, observed rc/stdout/stderr, expected fix contract, and ledger path,
except `D28_zero_length_array_const/`, which is README-only by design, and
`D31_array_copy_sinks/`, which holds the Z98-only off-corpus async row source
(the 20 legal-Zig D31 fixtures live under `repro/mi_matrix/d31_*_xmod/`).
`repro/compiler_defects/` has no `.zig` file directly, so
`scripts/corpus/list_corpus_dirs.sh` does not treat it as a corpus entry.

| ID | Directory | Shape | Current result | Platform |
|---|---|---|---|---|
| D16 | `D16_assignment_switch_parity/` | Five assignment/switch parity probes | 3 accepted (build/run rc 0), 2 rejected (`error[3000]`, `error[20]`); Zig divergences preserved | Linux, Zig 0.17.1 as oracle |
| D17 | `D17_optional_array_return/` | `?[2][]const u8` splitOnce return vs out-param control | dump/build/run rc 0; prints `left right`; out-param control unchanged | Linux |
| D18 | `D18_nested_array_field_store/` | Indexed write into `s.exp.hold[i]` vs `*Exp` control | dump/build/run rc 0; store/address-of print `0 0`, indexed base prints `11`; legacy chain prints `5 6`, nonzero regression `7 9` | Linux |
| D19 | `D19_module_type_values/` | Module/type values in value positions (5 probes) | legal module binding false-rejected (`error[3042]`); `_ = i32;` silently accepted; address-of module exits 3 (`error[3043]`) | Linux |
| D20 | `D20_void_cascade/` | Deep (>8) missing-member void cascade, simple control, genuine void | deep case reports `error[3000]` + `error[3060]`; simple single `error[3060]`; genuine void both | Linux |
| D21 | `D21_oracle_ref_staleness/` | Stale `0.15.2` references in current-source docs | `check.sh` rc 1, 131 occurrences; oracle `Zig 0.17.1` | Doc-only |
| D22 | `D22_owc_bare_fnptr/` | Bare function-pointer indirect call | Linux build/run rc 0, prints `5`; emitted bare/cdecl typedef carries `Z98_CDECL`; operator OWC 1.9 evidence pending | Linux baseline; OpenWatcom 1.9 Win32 (pending) |
| D23 | `D23_mingw_fnptr_cast/` | `extern "stdcall"` `CreateFileA` call | `-osw` dump rc 0; header-covered extern emits a direct `CreateFileA(...)`, header-less/unrelated include keep the generic `FS_...` cast; no Linux runtime failure; operator MinGW/P4 evidence pending | Emitted C; MinGW GCC 3.4.2 / P4 (pending) |
| D24 | `D24_untyped_nested_array_literal/` | Untyped `.cost = .{ ... }` table vs `[3]CostSlot{...}` control | dump/build/run rc 0; durable field literal prints `3`; typed/scalar rows materialize; string-literal→slice coercion remains open as D30 | Linux |
| D25 | `D25_fixed_array_return/` | `costRow() [3]MaterialAmt` vs out-param control | dump/build/run rc 0; prints `2 6`; out-param control unchanged | Linux |
| D26 | `D26_cross_module_fn_alias/` | `pub const ping_alias = sub.ping;` vs wrapper control | dump/build/run rc 0; empty stdout; wrapper control unchanged | Linux |
| D28 | `D28_zero_length_array_const/` | Index entry only — existing `repro/mi_matrix/zero_len_array_init_xmod/` | `run_emit` rc 0, prints `0`; emitted C has `{ 0 }` and no `{  }`; operator OWC 1.9 evidence pending | GCC/mingw green; OpenWatcom 1.9 pending |
| D31 | `D31_array_copy_sinks/` + `repro/mi_matrix/d31_*_xmod/` | Array-copy sink family (20 legal-Zig fixtures + Z98-only async row source) | F10/F11 (`af2b5460`; final Task 24b compiler md5 `9b0f17fb…`): all 20 corpus fixtures and the async case dump/build/run rc 0, empty stdout; forced-byte copies replace pointer-object/illegal array assignments; pointer-to-array destinations covered and non-array field sources fail closed | Linux; official Zig 0.17.1 oracle for the 20 corpus cases |
| D32 | `D32_module_const_first_match/` | App-local `MAX_CELLS` vs imported `lib.S.cells: [MAX_CELLS]u8` | dump/build/run rc 0; `main` prints `2` (expected `5`), control prints `5`; emitted imported array is `Arr_unsigned_char_1` | Linux; v158 md5 `9b0f17fb…` |
| D29 | `I8_hidden_name_exported_collision/` | Hidden `zT_array_result` result parameter collides with exported/visible name | OPEN; durable fixture still hits the hidden-name collision (`run=133`) | Linux |
| D30 | `repro/mi_matrix/array_of_slices_literal_xmod/` | String-literal elements in an untyped array literal expected as `[]const u8` | OPEN; compile-time FAIL (string-literal→slice element coercion) | Linux |
| D33 | — (ledger only; no committed repro dir) | `@intCast` binds a same-named parameter to an imported module const | OPEN; parameter dropped, actual `0` vs expected `1` | Linux |
| D34 | — (ledger only; no committed repro dir) | Indirect `out.* = fallible() catch { noreturn(); }` | OPEN; dump rc 0, gcc rc 1 (`aggregate = pointer`) | Linux |
| D35 | — (ledger only; no committed repro dir) | `undefined` struct-literal field with non-int field type | OPEN; dump rc 0, gcc rc 1 (`field = int_temp`) | Linux |
| D36 | — (ledger only; no committed repro dir) | `-ffast` lowers aggregate `return undefined` to scalar zero | OPEN; `-ffast` dump rc 0, gcc rc 1; `-fsafe` correct | Linux |
| D37 | `repro/mi_matrix/stdlib_pathfind_plus_xmod/` | Cross-module function-local name collision in array index | OPEN; local `count` binds same-named imported module const, `error[3062]` | Linux |
| D38 | `repro/mi_matrix/stdlib_mldsa_kat_xmod/` + `stdlib_slhdsa_kat_xmod/` + `stdlib_ui_qr_order_xmod/` | Cross-module unqualified top-level constant resolves to first emitted module | OPEN; first-module value/size leak (std unique-prefix workaround applied) | Linux |
