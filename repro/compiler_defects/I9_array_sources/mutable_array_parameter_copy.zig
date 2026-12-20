fn mutateCopy(a: [2]i32) [2]i32 {
    var local: [2]i32 = a;
    local[0] = 9;
    return local;
}

pub fn main() void {
    const original = [2]i32{ 1, 2 };
    const got = mutateCopy(original);
    if (got[0] != 9 or got[1] != 2) @panic("copy value");
    if (original[0] != 1 or original[1] != 2) @panic("parameter mutated caller");
}
