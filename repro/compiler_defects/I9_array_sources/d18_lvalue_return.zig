const Inner = struct { a: [3]i32 };
const Outer = struct { inner: Inner };

fn read(s: *Outer) [3]i32 {
    s.inner.a[1] = 9;
    return s.inner.a;
}

pub fn main() void {
    var s = Outer{ .inner = Inner{ .a = [3]i32{ 1, 2, 3 } } };
    const got = read(&s);
    if (got[0] != 1 or got[1] != 9 or got[2] != 3) @panic("returned lvalue");
    if (s.inner.a[1] != 9) @panic("D18 store");
}
