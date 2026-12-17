const U = packed union {
    a: u3,
    b: u3,
};
pub fn main() void {
    var x: [2]U = undefined;
    x[0] = .{ .a = 1 };
    _ = x;
}
