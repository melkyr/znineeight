const S = struct {
    s: []const u8,
    b: [4]u8,
};
pub fn main() void {
    var x: [2]S = undefined;
    x[0].b[0] = 1;
}
