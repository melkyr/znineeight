fn read(p: *const [2]i32) [2]i32 {
    return p.*;
}

pub fn main() void {
    const a = [2]i32{ 4, 8 };
    const got = read(&a);
    if (got[0] != 4 or got[1] != 8) @panic("deref return");
}
