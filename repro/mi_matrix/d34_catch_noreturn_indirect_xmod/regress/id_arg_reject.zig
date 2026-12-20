const S = struct { a: i32 };
fn f(bad: bool) error{Bad}!S {
    if (bad) return error.Bad;
    return S{ .a = 7 };
}
fn id(x: S) S { return x; }
fn vv() void {}
pub fn main() void {
    _ = id(f(true) catch { vv(); });
}
