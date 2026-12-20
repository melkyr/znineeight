const T = struct {
    i32,
    u8,
};
pub fn main() void {
    var x: [2]T = undefined;
    x[0] = .{ 1, 2 };
    _ = x;
}
