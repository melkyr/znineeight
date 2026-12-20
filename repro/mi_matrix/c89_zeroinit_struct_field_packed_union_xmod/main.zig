const U = packed union {
    a: u3,
    b: u3,
};
const S = struct {
    u: U,
};
pub fn main() void {
    var x: [2]S = undefined;
    x[0].u = .{ .a = 1 };
    _ = x;
}
