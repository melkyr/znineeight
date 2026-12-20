const S = struct { a: i32 };
fn f(bad: bool) error{Bad}!S {
    if (bad) return error.Bad;
    return S{ .a = 7 };
}
fn vv() void {}
fn mk() S {
    return f(true) catch { vv(); };
}
pub fn main() void {
    _ = mk();
}
