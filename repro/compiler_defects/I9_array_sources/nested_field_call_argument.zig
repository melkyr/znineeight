const S = struct { a: [2][2]i32 };

fn sum(a: [2][2]i32) i32 {
    return a[0][0] + a[0][1] + a[1][0] + a[1][1];
}

fn read(s: S) i32 {
    return sum(s.a);
}

pub fn main() void {
    const s = S{ .a = [2][2]i32{
        [2]i32{ 1, 2 },
        [2]i32{ 3, 4 },
    } };
    if (read(s) != 10) @panic("nested field call argument");
}
