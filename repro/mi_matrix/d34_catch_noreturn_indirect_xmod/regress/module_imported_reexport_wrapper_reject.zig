const S = struct { a: i32 };
const re = @import("mod_reexport.zig");
fn f() error{Bad}!S {
    return error.Bad;
}
var got: S = f() catch { re.die(); };
pub fn main() void {
    _ = got;
}
