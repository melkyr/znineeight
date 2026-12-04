fn copy(a: [2]i32) [2]i32 {
    var local: [2]i32 = a;
    local[0] = 9;
    return local;
}

pub fn main() void {
    const got = copy([2]i32{ 1, 2 });
    if (got[0] != 9 or got[1] != 2) @panic("p06 local");
}
