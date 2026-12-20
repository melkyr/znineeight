fn sumRows(a: [2][2]i32) i32 {
    var t: i32 = 0;
    for (a) |row| {
        t += row[0] * 10 + row[1];
    }
    return t;
}

pub fn main() void {
    const m = [2][2]i32{
        [2]i32{ 1, 2 },
        [2]i32{ 3, 4 },
    };
    if (sumRows(m) != 12 + 34) @panic("p16 for value");
}
