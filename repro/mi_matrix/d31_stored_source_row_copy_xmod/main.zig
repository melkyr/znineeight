fn rowCopy(a: [2][2]i32) [2]i32 {
    const stored: [2][2]i32 = a;
    const r: [2]i32 = stored[0];
    return r;
}

pub fn main() void {
    const r = rowCopy([2][2]i32{
        [2]i32{ 1, 2 },
        [2]i32{ 3, 4 },
    });
    if (r[0] != 1 or r[1] != 2) @panic("p26 stored row copy");
}
