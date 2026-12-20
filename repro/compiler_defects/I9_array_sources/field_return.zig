const S = struct { a: [2]i32 };

fn read(s: S) [2]i32 {
    return s.a;
}

pub fn main() void {
    const s = S{ .a = [2]i32{ 3, 5 } };
    const got = read(s);
    if (got[0] != 3 or got[1] != 5) @panic("field return");
}
