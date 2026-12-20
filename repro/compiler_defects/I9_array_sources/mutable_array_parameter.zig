fn mutate(a: [2]i32) void {
    a[0] = 9;
}

pub fn main() void {
    const a = [2]i32{ 1, 2 };
    mutate(a);
}
