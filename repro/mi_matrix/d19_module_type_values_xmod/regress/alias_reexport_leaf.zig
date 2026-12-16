pub const x: i32 = 7;
pub const Point = struct { x: i32, y: i32 };
pub const ORIGIN: Point = Point{ .x = 1, .y = 2 };
pub fn add(a: i32, b: i32) i32 {
    return a + b;
}
pub var counter: i32 = 5;
