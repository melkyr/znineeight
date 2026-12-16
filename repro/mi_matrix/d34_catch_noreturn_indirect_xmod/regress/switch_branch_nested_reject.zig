const S = struct { a: i32 };
fn f(bad: bool) error{Bad}!S {
    if (bad) return error.Bad;
    return S{ .a = 7 };
}
fn g(bad: bool) error{Bad}!S {
    if (bad) return error.Bad;
    return S{ .a = 8 };
}
fn rv() S {
    return S{ .a = 9 };
}
fn vv() void {}
pub fn main() void {
    var n: i32 = 0;
    _ = n;
    var s: S = f(true) catch switch (n) {
        0 => rv(),
        else => (g(true) catch { vv(); }),
    };
    _ = s;
}
