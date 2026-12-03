const S = struct { a: [2]i32 };

fn sum(a: [2]i32) i32 {
    return a[0] + a[1];
}

fn read(s: S) i32 {
    return sum(s.a);
}

pub fn main() void {
    const s = S{ .a = [2]i32{ 11, 20 } };
    if (read(s) != 31) @panic("field call argument");
}
