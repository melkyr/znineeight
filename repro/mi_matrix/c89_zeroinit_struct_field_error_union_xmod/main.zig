const E = error{Boom};
const S = struct {
    eu: E!u32,
};
pub fn main() void {
    var x: [2]S = undefined;
    x[0] = .{ .eu = 1 };
    _ = x;
}
