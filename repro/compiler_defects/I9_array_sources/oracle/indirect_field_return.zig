const S = struct { a: [2]i32 };
const ReadFn = *const fn (S) [2]i32;

fn read(s: S) [2]i32 {
    return s.a;
}

pub fn main() void {
    const f: ReadFn = read;
    const s = S{ .a = [2]i32{ 14, 15 } };
    const got = f(s);
    if (got[0] != 14 or got[1] != 15) @panic("indirect field return");
}
