const Pair = struct { x: i32, y: i32 };
const SP = struct { a: [2]Pair };
const SN = struct { a: [2][2]i32 };

fn pairs(s: SP) [2]Pair {
    return s.a;
}

fn nested(s: SN) [2][2]i32 {
    return s.a;
}

pub fn main() void {
    const sp = SP{ .a = [2]Pair{
        Pair{ .x = 1, .y = 2 },
        Pair{ .x = 3, .y = 4 },
    } };
    const sn = SN{ .a = [2][2]i32{
        [2]i32{ 5, 6 },
        [2]i32{ 7, 8 },
    } };
    const p = pairs(sp);
    const n = nested(sn);
    if (p[0].x != 1 or p[1].y != 4) @panic("array of struct");
    if (n[0][0] != 5 or n[0][1] != 6 or n[1][0] != 7 or n[1][1] != 8) @panic("nested field");
}
