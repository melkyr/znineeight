const X: i32 = 300;

fn f(X: i32) i32 {
    return @intCast(u8, X);
}

pub fn main() void {
    _ = f(1);
}
