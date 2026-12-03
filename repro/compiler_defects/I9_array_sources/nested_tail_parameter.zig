fn pass(a: [2][2]i32) [2][2]i32 {
    return a;
}

fn tail(a: [2][2]i32) [2][2]i32 {
    return pass(a);
}

pub fn main() void {
    const got = tail([2][2]i32{
        [2]i32{ 1, 2 },
        [2]i32{ 3, 4 },
    });
    if (got[0][0] != 1 or got[0][1] != 2 or got[1][0] != 3 or got[1][1] != 4) @panic("nested tail parameter");
}
