const S = struct { f: [2]i32 };
const SO = struct { f: ?[2]i32 };
const U = union(enum) { f: [2]i32, n: i32 };

var rows: [2][2]i32 = undefined;
var g: [2]i32 = undefined;

fn field(a: [2][2]i32) S {
    return S{ .f = a[0] };
}

fn optional(a: [2][2]i32) SO {
    return SO{ .f = a[0] };
}

fn unionPayload(a: [2][2]i32) U {
    return U{ .f = a[0] };
}

fn stores(s: *S, p: *[2]i32, a: [2][2]i32) void {
    g = a[0];
    rows[0] = a[0];
    s.f = a[0];
    p.* = a[0];
}

fn rowReturn(a: [2][2]i32) [2]i32 {
    return a[0];
}

fn check(a: [2]i32) void {
    if (a[0] != 1 or a[1] != 2) @panic("row source values");
}

pub fn main() void {
    const a = [2][2]i32{ [2]i32{ 1, 2 }, [2]i32{ 3, 4 } };
    check(field(a).f);
    check(optional(a).f orelse @panic("optional missing"));
    switch (unionPayload(a)) {
        .f => |v| check(v),
        else => @panic("union tag"),
    }
    var s: S = S{ .f = [2]i32{ 0, 0 } };
    var p: [2]i32 = [2]i32{ 0, 0 };
    stores(&s, &p, a);
    check(g);
    check(rows[0]);
    check(s.f);
    check(p);
    check(rowReturn(a));
}
