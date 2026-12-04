const S = struct { f: [2][2]i32 };

fn store(s: *S, a: [2][2]i32) void {
    const stored: [2][2]i32 = a;
    s.f = stored;
}

fn check(a: [2][2]i32) void {
    if (a[0][0] != 1 or a[0][1] != 2 or a[1][0] != 3 or a[1][1] != 4) {
        @panic("p28 stored nested ptr field");
    }
}

pub fn main() void {
    var s: S = S{ .f = [2][2]i32{
        [2]i32{ 40, 41 },
        [2]i32{ 42, 43 },
    } };
    store(&s, [2][2]i32{
        [2]i32{ 1, 2 },
        [2]i32{ 3, 4 },
    });
    check(s.f);
}
