const X: i32 = 300;

fn f() i32 {
    const X: i32 = 5;
    return @intCast(u8, X);
}

pub fn main() void {
    _ = f();
}
