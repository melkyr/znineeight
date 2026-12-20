fn copy(a: [2][2]i32) [2][2]i32 {
    var local: [2][2]i32 = a;
    local[0][0] = 9;
    return local;
}

pub fn main() void {
    const original = [2][2]i32{
        [2]i32{ 1, 2 },
        [2]i32{ 3, 4 },
    };
    const got = copy(original);
    if (got[0][0] != 9 or got[0][1] != 2 or got[1][0] != 3 or got[1][1] != 4) @panic("nested parameter local");
    if (original[0][0] != 1) @panic("nested parameter mutated caller");
}
