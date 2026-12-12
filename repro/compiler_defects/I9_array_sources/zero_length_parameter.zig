const EMPTY = [0]i32{};

fn param(a: [0]i32) [0]i32 {
    return a;
}

pub fn main() void {
    const got = param(EMPTY);
    if (got.len != 0) @panic("zero length parameter");
}
