const S = struct { f: [2]i32 };
const SN = struct { f: [2][2]i32 };

var rows: [2][2]i32 = undefined;
var cube: [2][2][2]i32 = undefined;
var g: [2]i32 = undefined;

fn checkNested(a: [2][2]i32) void {
    if (a[0][0] != 1 or a[0][1] != 2 or a[1][0] != 3 or a[1][1] != 4) {
        @panic("p14c nested field control");
    }
}

fn field(a: [2]i32) S {
    const stored: [2]i32 = a;
    return S{ .f = stored };
}

fn fieldNested(a: [2][2]i32) SN {
    const stored: [2][2]i32 = a;
    return SN{ .f = stored };
}

fn row(a: [2]i32) void {
    const stored: [2]i32 = a;
    rows[0] = stored;
}

fn rowNested(a: [2][2]i32) void {
    const stored: [2][2]i32 = a;
    cube[1] = stored;
}

fn ptrField1d(s: *S, a: [2]i32) void {
    const stored: [2]i32 = a;
    s.f = stored;
}

fn global(a: [2]i32) void {
    const stored: [2]i32 = a;
    g = stored;
}

fn local(a: [2]i32) [2]i32 {
    const stored: [2]i32 = a;
    var localv: [2]i32 = stored;
    localv[0] = 9;
    return localv;
}

fn forRow(a: [2][2]i32) i32 {
    const stored: [2][2]i32 = a;
    var t: i32 = 0;
    for (stored) |r| {
        t += r[0] * 10 + r[1];
    }
    return t;
}


pub fn main() void {
    const s = field([2]i32{ 7, 9 });
    if (s.f[0] != 7 or s.f[1] != 9) @panic("p14c field control");
    const sn = fieldNested([2][2]i32{ [2]i32{ 1, 2 }, [2]i32{ 3, 4 } });
    checkNested(sn.f);
    row([2]i32{ 5, 6 });
    if (rows[0][0] != 5 or rows[0][1] != 6) @panic("p14c row control");
    rowNested([2][2]i32{ [2]i32{ 1, 2 }, [2]i32{ 3, 4 } });
    if (cube[1][1][1] != 4) @panic("p14c nested row control");
    var ps: S = S{ .f = [2]i32{ 0, 0 } };
    ptrField1d(&ps, [2]i32{ 8, 3 });
    if (ps.f[0] != 8 or ps.f[1] != 3) @panic("p14c ptr field control");
    global([2]i32{ 11, 13 });
    if (g[0] != 11 or g[1] != 13) @panic("p14c global control");
    const lv = local([2]i32{ 1, 2 });
    if (lv[0] != 9 or lv[1] != 2) @panic("p14c local control");
    if (forRow([2][2]i32{ [2]i32{ 1, 2 }, [2]i32{ 3, 4 } }) != 46) @panic("p14c for control");

}
