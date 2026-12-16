const S = struct { a: i32 };
fn die() noreturn {
    @exit(23);
}
fn f() error{Bad}!S {
    return error.Bad;
}
var got: S = f() catch { die(); };
pub fn main() void {
    _ = got;
}
