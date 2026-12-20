const S = struct { a: i32 };
fn f(bad: bool) error{Bad}!S {
    if (bad) return error.Bad;
    return S{ .a = 7 };
}
fn rv() S { return S{ .a = 9 }; }
fn vv() void {}
pub fn main() void {
    var s: S = f(true) catch switch (0) {
        0 => rv(),
        else => vv(),
    };
    _ = s;
}
