> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# owc_extern_def_selfdecl_xmod

P5-M2 Investigation Task I1, review-1 Critical C1. Focused `-osw` repro for the
multi-file **old-style extern definition** conflict: `emitExternDeclFor` emits a
bare `int zz();` for a Z98-owned `extern "c"` definition, which would disagree
with the post-F1 `Z98_CDECL` definition/forward declaration on OWC.

- Seed: v160, fixed point `9b0f17fb245692bd4a93bc8008d4ef7c`
- Compiler: `/tmp/p5m2_binding_std/zig1_5_clean`
- No imports; dump-only; not in `scripts/stdlib/expected_dirs.txt`.

## Dump

```sh
rm -rf /tmp/i1_c1_same && mkdir -p /tmp/i1_c1_same
/tmp/p5m2_binding_std/zig1_5_clean -osw \
  --lib-dir /tmp/p5m2_binding_std/lib --output-dir /tmp/i1_c1_same \
  repro/mi_matrix/owc_extern_def_selfdecl_xmod/main.zig
```

## v160 emitted C (pre-fix, verified)

```c
/* main_*.c:2 (emitExternDeclFor: no `extern` keyword) */
int zz();
/* main_*.c:4 (emitFunctionSignature) */
int zz(int x) { ... }
/* main_*.h:9 (emitFunctionForwardDecl) */
int zz(int);
```

Pre-F1 all three are bare, so OWC makes them all `__watcall` and they agree.
Post-F1, without the C1 fix, the definition/forward declaration would be
`Z98_CDECL` while the old-style line stays bare -> conflicting convention.

## Frozen F1 fix (skip, not rewrite)

`emitExternDeclFor` is skipped for any symbol that has a Z98 extern **definition**
in this compilation (slot `is_extern & 2` / external linkage, via the existing
extern-definition set). The owning module's header forward declaration is the
single declaration source. Foreign-only extern declarations (no Z98 definition)
keep the tokenless old-style form.

## Gate assertions (F1)

```text
emit_not_contains  int zz();
emit_contains      int Z98_CDECL zz(int x) {
emit_contains      int Z98_CDECL zz(int);
```

The `emit_not_contains int zz();` row is RED on v160 and GREEN after F1; the
`Z98_CDECL` rows are RED on v160 and GREEN after F1. Actual OWC acceptance
remains hardware-only.
