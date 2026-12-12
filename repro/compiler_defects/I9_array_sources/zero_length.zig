const Z = struct { a: [0]i32 };
const EMPTY = [0]i32{};

fn field(s: Z) [0]i32 {
    return s.a;
}

fn param(a: [0]i32) [0]i32 {
    return a;
}

pub fn main() void {
    const z = Z{ .a = EMPTY };
    const a = field(z);
    const b = param(EMPTY);
    if (a.len != 0 or b.len != 0) @panic("zero length");
}
