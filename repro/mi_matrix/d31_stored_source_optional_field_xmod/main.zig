const SO = struct { f: ?[2]i32 };

fn build(a: [2]i32) SO {
    const stored: [2]i32 = a;
    return SO{ .f = stored };
}

pub fn main() void {
    const s = build([2]i32{ 2, 7 });
    const o = s.f orelse @panic("p29 stored optional missing");
    if (o[0] != 2 or o[1] != 7) @panic("p29 stored optional field");
}
