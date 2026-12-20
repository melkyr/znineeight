const SO = struct { f: ?[2]i32 };

fn build(a: [2]i32) SO {
    return SO{ .f = a };
}

pub fn main() void {
    const s = build([2]i32{ 2, 7 });
    const o = s.f orelse @panic("p11 optional missing");
    if (o[0] != 2 or o[1] != 7) @panic("p11 optional field");
}
