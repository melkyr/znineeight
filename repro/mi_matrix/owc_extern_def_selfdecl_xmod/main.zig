// owc_extern_def_selfdecl_xmod — P5-M2 I1 C1 OWC old-style extern-definition repro.
//
// PURPOSE: a Z98-owned `extern "c"` function *definition* in a no-@cInclude
// module (no imports) that is called by `main`. Multi-file `-osw` emission
// currently produces two declarations:
//
//   int zz();                       /* emitExternDeclFor: old-style, no extern  */
//   int zz(int x) { ... }           /* emitFunctionSignature: the definition    */
//
// Pre-F1 both are bare and OWC gives both `__watcall`, so they agree. After F1
// the definition/forward declaration become `int Z98_CDECL zz(...)`, while the
// old-style declaration would stay bare (watcall) -> conflicting convention/ABI
// on OWC (the exact C1 review finding).
//
// F1 invariant: `emitExternDeclFor` is skipped for any symbol that has a Z98
// extern *definition* in this compilation (the slot `is_extern & 2` / external
// linkage signal, via the existing extern-definition set). The owning module's
// header forward declaration is then the single declaration source.
//
// Dump-only; not in scripts/stdlib/expected_dirs.txt.
//
// Dump:
//   <zig1> -osw --lib-dir <seed>/lib --output-dir <out> \
//     repro/mi_matrix/owc_extern_def_selfdecl_xmod/main.zig
//
// PRE-FIX:
//   main_*.c:  int zz();
//              int zz(int x) { ... }
// POST-FIX:
//   main_*.c:  int Z98_CDECL zz(int x) { ... }   (the bare old-style line is gone)
//   main_*.h:  int Z98_CDECL zz(int);
pub extern "c" fn zz(x: i32) i32 {
    return x + 1;
}

pub fn main() void {
    const r = zz(41);
    _ = r;
}
