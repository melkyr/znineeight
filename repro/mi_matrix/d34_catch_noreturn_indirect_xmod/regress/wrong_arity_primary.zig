const S = struct { a: i32 };
fn f(bad: bool) error{Bad}!S {
    if (bad) return error.Bad;
    return S{ .a = 7 };
}
fn rv(x: i32) S {
    return S{ .a = x };
}
pub fn main() void {
    var s: S = f(true) catch rv();
    _ = s;
}
