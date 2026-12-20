const S = struct { a: [2]i32 };

fn fromField(s: S) ?[2]i32 {
    return s.a;
}

fn fromDeref(p: *const [2]i32) ?[2]i32 {
    return p.*;
}

pub fn main() void {
    const s = S{ .a = [2]i32{ 2, 7 } };
    const a = fromField(s) orelse @panic("missing field");
    const b = fromDeref(&s.a) orelse @panic("missing deref");
    if (a[0] != 2 or a[1] != 7 or b[0] != 2 or b[1] != 7) @panic("optional source");
}
