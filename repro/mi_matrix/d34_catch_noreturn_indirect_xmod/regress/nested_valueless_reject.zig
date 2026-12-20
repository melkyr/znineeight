const S = struct { a: i32 };
fn f(bad: bool) error{Bad}!S {
    if (bad) return error.Bad;
    return S{ .a = 7 };
}
fn g(bad: bool) error{Bad}!S {
    if (bad) return error.Bad;
    return S{ .a = 8 };
}
fn vv() void {}
pub fn main() void {
    var s: S = f(true) catch { (g(true) catch { vv(); }); };
    _ = s;
}
