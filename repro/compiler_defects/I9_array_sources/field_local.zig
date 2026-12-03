const S = struct { a: [2]i32 };

fn copy(s: S) [2]i32 {
    var local: [2]i32 = s.a;
    local[0] = 9;
    return local;
}

pub fn main() void {
    const s = S{ .a = [2]i32{ 1, 2 } };
    const got = copy(s);
    if (got[0] != 9 or got[1] != 2) @panic("local value");
    if (s.a[0] != 1 or s.a[1] != 2) @panic("field mutated");
}
