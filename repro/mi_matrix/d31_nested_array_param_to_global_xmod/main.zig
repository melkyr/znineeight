var gm: [2][2]i32 = undefined;

fn store(a: [2][2]i32) void {
    gm = a;
}

fn check(a: [2][2]i32) void {
    if (a[0][0] != 1 or a[0][1] != 2 or a[1][0] != 3 or a[1][1] != 4) @panic("p23 nested global");
}

pub fn main() void {
    store([2][2]i32{
        [2]i32{ 1, 2 },
        [2]i32{ 3, 4 },
    });
    check(gm);
}
