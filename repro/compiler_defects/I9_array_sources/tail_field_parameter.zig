const S = struct { a: [2]i32 };

fn pass(a: [2]i32) [2]i32 {
    return a;
}

fn tailField(s: S) [2]i32 {
    return pass(s.a);
}

fn tailParameter(a: [2]i32) [2]i32 {
    return pass(a);
}

pub fn main() void {
    const s = S{ .a = [2]i32{ 12, 13 } };
    const a = tailField(s);
    const b = tailParameter(s.a);
    if (a[0] != 12 or a[1] != 13 or b[0] != 12 or b[1] != 13) @panic("tail source");
}
