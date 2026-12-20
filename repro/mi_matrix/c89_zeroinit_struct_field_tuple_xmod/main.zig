const T = struct {
    i32,
    u8,
};
const S = struct {
    t: T,
};
pub fn main() void {
    var x: [2]S = undefined;
    x[0].t = .{ 1, 2 };
    _ = x;
}
