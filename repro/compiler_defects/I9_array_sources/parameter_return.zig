fn pass(a: [2]i32) [2]i32 {
    return a;
}

pub fn main() void {
    const got = pass([2]i32{ 6, 10 });
    if (got[0] != 6 or got[1] != 10) @panic("parameter return");
}
