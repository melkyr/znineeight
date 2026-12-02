# Open compiler defect repros (durable, off-corpus)

Durable repro fixtures for the open compiler defects in
`examples/torrent_example_defects.md`: **D16–D26 and D28**. This tree pins
current behavior only; it does not fix or reclassify any defect.

Every subdirectory has its own `NOTES.md` with the compiler path/md5, exact
commands, observed rc/stdout/stderr, expected fix contract, and ledger path,
except `D28_zero_length_array_const/`, which is README-only by design.
`repro/compiler_defects/` has no `.zig` file directly, so
`scripts/corpus/list_corpus_dirs.sh` does not treat it as a corpus entry.

| ID | Directory | Shape | Current result | Platform |
|---|---|---|---|---|
| D16 | `D16_assignment_switch_parity/` | Five assignment/switch parity probes | 3 accepted (build/run rc 0), 2 rejected (`error[3000]`, `error[20]`); Zig divergences preserved | Linux, Zig 0.17.1 as oracle |
| D17 | `D17_optional_array_return/` | `?[2][]const u8` splitOnce return vs out-param control | dump rc 0; GCC build fails `assignment to expression with array type`; control prints `left right` | Linux |
| D18 | `D18_nested_array_field_store/` | Indexed write into `s.exp.hold[i]` vs `*Exp` control | dump/build/run rc 0; prints `1 0` (expected `0 0`); control prints `0 0` | Linux |
| D19 | `D19_module_type_values/` | Module/type values in value positions (5 probes) | legal module binding false-rejected (`error[3042]`); `_ = i32;` silently accepted; address-of module exits 3 (`error[3043]`) | Linux |
| D20 | `D20_void_cascade/` | Deep (>8) missing-member void cascade, simple control, genuine void | deep case reports `error[3000]` + `error[3060]`; simple single `error[3060]`; genuine void both | Linux |
| D21 | `D21_oracle_ref_staleness/` | Stale `0.15.2` references in current-source docs | `check.sh` rc 1, 131 occurrences; oracle `Zig 0.17.1` | Doc-only |
| D22 | `D22_owc_bare_fnptr/` | Bare function-pointer indirect call | Linux build/run rc 0, prints `5`; OWC sees bare (non-cdecl) pointer typedef | Linux baseline; OpenWatcom 1.9 Win32 |
| D23 | `D23_mingw_fnptr_cast/` | `extern "stdcall"` `CreateFileA` call | `-osw` dump rc 0; emitted generic `FS_...` cast; no Linux runtime failure | Emitted C; MinGW GCC 3.4.2 / P4 |
| D24 | `D24_untyped_nested_array_literal/` | Untyped `.cost = .{ ... }` table vs `[3]CostSlot{...}` control | dump rc 0; GCC build fails `incompatible types ... from type 'int'`; control prints `3` | Linux |
| D25 | `D25_fixed_array_return/` | `costRow() [3]MaterialAmt` vs out-param control | dump rc 0; GCC rejects function returning an array and array assignment; control prints `2 6` | Linux |
| D26 | `D26_cross_module_fn_alias/` | `pub const ping_alias = sub.ping;` vs wrapper control | dump rc 0; GCC rejects empty function typedef / invalid const initializer; control build/run rc 0 | Linux |
| D28 | `D28_zero_length_array_const/` | Index entry only — existing `repro/mi_matrix/zero_len_array_init_xmod/` | GCC/mingw builds and prints `0`; OWC rejects empty initializer `{  }` | GCC/mingw green; OpenWatcom 1.9 gate open |
