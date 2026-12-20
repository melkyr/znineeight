export var zT_array_result: i32 = 7;

const S = struct { a: [2]i32 };

fn read(s: S) [2]i32 {
    if (zT_array_result != 7) @panic("D29 hidden name");
    return s.a;
}

pub fn main() void {
    const s = S{ .a = [2]i32{ 16, 17 } };
    const got = read(s);
    if (got[0] != 16 or got[1] != 17) @panic("D29 field return");
}
