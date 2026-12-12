// owc_cdecl_def_fnptr_xmod — P5-M2 I1 OWC cdecl definition vs Z98_CDECL consumer.
//
// PURPOSE: take the address of a cross-module, default-cdecl Z98 function and
// assign it to a cdecl function-pointer type. The emitted C must keep one ABI
// on OWC:
//
//   typedef void (Z98_CDECL *zT_..._FP_void_int)(int);   /* consumer type */
//   void Z98_CDECL zF_..._handler(int);                  /* forward decl     */
//   void Z98_CDECL zF_..._handler(int x) { ... }         /* definition       */
//   zT_... = zF_..._handler;                             /* must match       */
//
// PRE-FIX the definition and forward declaration are bare (`void zF_...`).
// On OWC a bare definition gets `__watcall` (the Watcom default), not cdecl, so
// assigning it to a `Z98_CDECL` pointer is a hard error:
//   E1010 Type mismatch
//   source conversion type is 'void (*)(int)'
//   target conversion type is 'void (__cdecl *)(int)'
// This is exactly the z98drop/z98shot/z98time/z98res callback-field failure.
//
// Host gcc/MinGW cannot catch it: both default to cdecl, so the bare and
// `__cdecl` forms are the same type there. OWC is the authority.
//
// This fixture also runs cleanly on Linux (no output, rc 0) and is not in
// scripts/stdlib/expected_dirs.txt.
const callbacks = @import("callbacks.zig");

const Cb = fn (i32) void;

pub fn main() void {
    var cb: Cb = callbacks.handler;
    cb(7);
}
