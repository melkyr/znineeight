// H1 — header-declared same-module extern aliases.
//
// Difference from F4b (`F4b_same_module_extern_alias`): these externs have no
// same-module body. They are body-less extern DECLARATIONS (streamed
// `is_extern == 1`), while F4b's aliases point at extern DEFINITIONS
// (`is_extern == 2`). The C definitions live in libc; `<stdlib.h>` supplies
// the prototypes, so the emitted module header already makes the declarations
// visible to the C compiler. Only the const-init CIE_FN target spelling is
// wrong: it names the mangled `zF_..._abs` / `zF_..._atoi` instead of `abs` /
// `atoi`, so the static alias initializer is undeclared and the C build fails.
//
// On non-Windows targets Z98_STDCALL is empty, so the stdcall declaration is
// ABI-equivalent to cdecl here; the leg exercises the same CIE_FN target path
// through an `FS_...` typedef/cast.

@cInclude("<stdlib.h>");

const std = @import("std");

extern "cdecl" fn abs(x: i32) i32;
extern "stdcall" fn atoi(s: [*]const u8) i32;

pub const abs_alias: fn (i32) i32 = abs;
pub const atoi_alias: extern "stdcall" fn ([*]const u8) i32 = atoi;

pub fn main() void {
    var ok: bool = true;
    if (abs_alias(-42) != 42) ok = false;
    if (atoi_alias("42") != 42) ok = false;
    if (ok) {
        std.io.printInt(42);
    }
}
