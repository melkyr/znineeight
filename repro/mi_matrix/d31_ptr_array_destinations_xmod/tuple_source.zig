const S = struct { a: [2]i32 };

pub fn main() void {
    const t = .{ 7, 9 };
    const s = S{ .a = t };
    if (s.a[0] != 7 or s.a[1] != 9) @panic("tuple source");
}
