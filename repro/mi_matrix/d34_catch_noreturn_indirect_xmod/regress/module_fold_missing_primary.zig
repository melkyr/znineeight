const S = struct { a: i32 };
const pick = true;
fn f() error{Bad}!S {
    return error.Bad;
}
fn g() error{Bad}!S {
    return error.Bad;
}
fn makeValue() S {
    return S{ .a = 9 };
}
fn returns_void() void {}
var got: S = f() catch if (pick) makeValue() else (g() catch { d34_missing_name; returns_void(); });
pub fn main() void {
    _ = got;
}
