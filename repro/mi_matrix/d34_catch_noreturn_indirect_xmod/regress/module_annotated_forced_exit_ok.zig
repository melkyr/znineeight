const std = @import("std");
const S = struct { a: i32 };
fn f() error{Bad}!S {
    return error.Bad;
}
var got: S = f() catch {
    std.io.write("module-exit");
    @exit(23);
};
pub fn main() void {
    std.io.write("s=");
    std.io.printInt(@intCast(i32, got.a));
}
