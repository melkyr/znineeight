// F4b — same-module extern-bodied function aliases must name the original C
// definition symbol, not the mangled `zF_...` local identifier.
//
// The cross-module extern-bodied annotated alias is the control: its runtime
// `func_ref` path already uses the original definition name.

const std = @import("std");
const xmod = @import("../../mi_matrix/known_excluded/cdecl_def_ok/sibling_xmod_cv.zig");

extern "cdecl" fn add(a: i32, b: i32) i32 {
    return a + b;
}

extern "stdcall" fn add_std(a: i32, b: i32) i32 {
    return a + b;
}

pub const add_alias: fn (i32, i32) i32 = add;
pub const add_alias_unannotated = add;
pub const add_std_alias: extern "stdcall" fn (i32, i32) i32 = add_std;
pub const add_std_alias_unannotated = add_std;

pub const cross_alias: fn (u32) i32 = xmod.cv;

pub fn main() void {
    var ok: bool = true;
    if (add_alias(20, 22) != 42) ok = false;
    if (add_alias_unannotated(20, 22) != 42) ok = false;
    if (add_std_alias(20, 22) != 42) ok = false;
    if (add_std_alias_unannotated(20, 22) != 42) ok = false;
    if (cross_alias(36) != 42) ok = false;
    if (ok) {
        std.io.printInt(42);
    }
}
