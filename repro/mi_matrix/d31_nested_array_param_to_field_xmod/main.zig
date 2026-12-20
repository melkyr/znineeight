const S = struct { f: [2][2]i32 };

fn build(a: [2][2]i32) S {
    return S{ .f = a };
}

fn check(a: [2][2]i32) void {
    if (a[0][0] != 1 or a[0][1] != 2 or a[1][0] != 3 or a[1][1] != 4) {
        @panic("p02i field nested value");
    }
}

pub fn main() void {
    const s = build([2][2]i32{
        [2]i32{ 1, 2 },
        [2]i32{ 3, 4 },
    });
    check(s.f);
}
