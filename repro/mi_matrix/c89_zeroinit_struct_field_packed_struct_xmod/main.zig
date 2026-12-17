const P = packed struct {
    a: u3,
    b: u3,
};
const S = struct {
    p: P,
};
pub fn main() void {
    var x: [2]S = undefined;
    x[0].p = .{ .a = 1, .b = 2 };
    _ = x;
}
