fn storeRow(p: *[2][2]i32, a: [2]i32) void {
    p[0] = a;
}

fn storeWhole(p: *[2][2]i32, a: [2][2]i32) void {
    p.* = a;
}

pub fn main() void {
    var rows: [2][2]i32 = [2][2]i32{ [2]i32{ 0, 0 }, [2]i32{ 0, 0 } };

    storeRow(&rows, [2]i32{ 7, 9 });
    if (rows[0][0] != 7 or rows[0][1] != 9) @panic("ptr array row");
    if (rows[1][0] != 0 or rows[1][1] != 0) @panic("ptr array row sibling");

    storeWhole(&rows, [2][2]i32{ [2]i32{ 1, 2 }, [2]i32{ 3, 4 } });
    if (rows[0][0] != 1 or rows[0][1] != 2) @panic("ptr array whole row 0");
    if (rows[1][0] != 3 or rows[1][1] != 4) @panic("ptr array whole row 1");
}
