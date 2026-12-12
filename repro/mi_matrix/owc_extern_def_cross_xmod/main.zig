// owc_extern_def_cross_xmod — cross-module variant of the C1 old-style
// extern-definition repro.
//
// `zz.zig` owns the `extern "c"` definition; `main.zig` imports it and calls it.
// In multi-file `-osw` mode `main_*.c` emits `int zz();` (old-style) even though
// `main_*.h` already includes `zz_*.h` with the typed forward declaration. After
// F1 the definition/forward declaration are `Z98_CDECL`; the stale old-style
// line would disagree on OWC unless `emitExternDeclFor` skips Z98-owned extern
// definitions (C1 invariant).
//
// Dump-only; not in scripts/stdlib/expected_dirs.txt.
//
//   <zig1> -osw --lib-dir <seed>/lib --output-dir <out> \
//     repro/mi_matrix/owc_extern_def_cross_xmod/main.zig
//
// PRE-FIX:  main_*.c: int zz();   |   zz_*.h: int zz(int);   |   zz_*.c: int zz(int x) {...}
// POST-FIX: main_*.c: (no int zz();)
//           zz_*.h:  int Z98_CDECL zz(int);
//           zz_*.c:  int Z98_CDECL zz(int x) {...}
const zzmod = @import("zz.zig");

pub fn main() void {
    const r = zzmod.zz(41);
    _ = r;
}
