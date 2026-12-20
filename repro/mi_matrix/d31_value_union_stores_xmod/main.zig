const SN = struct { f: [2][2]i32 };
const U = union { f: [2]i32, n: i32 };

fn valueField(s: *SN, a: [2][2]i32) void {
    var local: SN = SN{ .f = [2][2]i32{ [2]i32{ 0, 0 }, [2]i32{ 0, 0 } } };
    local.f = a;
    s.* = local;
}

fn unionStore(a: [2]i32) U {
    var u: U = U{ .f = [2]i32{ 0, 0 } };
    u.f = a;
    return u;
}

fn checkNested(a: [2][2]i32) void {
    if (a[0][0] != 1 or a[0][1] != 2 or a[1][0] != 3 or a[1][1] != 4) @panic("value nested field");
}

pub fn main() void {
    var s: SN = SN{ .f = [2][2]i32{ [2]i32{ 0, 0 }, [2]i32{ 0, 0 } } };
    valueField(&s, [2][2]i32{ [2]i32{ 1, 2 }, [2]i32{ 3, 4 } });
    checkNested(s.f);
    const u = unionStore([2]i32{ 5, 8 });
    if (u.f[0] != 5 or u.f[1] != 8) @panic("untagged union store");
}
