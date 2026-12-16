const S = struct { a: i32 };
const mod_die = @import("mod_die.zig");
fn f() error{Bad}!S {
    return error.Bad;
}
var got: S = f() catch { mod_die.die(); };
pub fn main() void {
    _ = got;
}
