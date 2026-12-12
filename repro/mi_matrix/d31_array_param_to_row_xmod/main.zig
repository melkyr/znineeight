var rows: [2][2]i32 = undefined;

fn store(a: [2]i32) void {
    rows[0] = a;
}

pub fn main() void {
    rows[1][0] = 40;
    rows[1][1] = 50;
    store([2]i32{ 5, 6 });
    if (rows[0][0] != 5 or rows[0][1] != 6) @panic("p03 row 1d");
    if (rows[1][0] != 40 or rows[1][1] != 50) @panic("p03 row sibling");
}
