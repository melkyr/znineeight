const S = struct { f: [2]i32 };

fn build(a: [2]i32) S {
    return S{ .f = a };
}

pub fn main() void {
    const s = build([2]i32{ 7, 9 });
    if (s.f[0] != 7 or s.f[1] != 9) @panic("p01 field 1d");
}
