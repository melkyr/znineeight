const S = struct {
    s: [0][]const u8,
};
pub fn main() void {
    var x: [2]S = undefined;
    _ = x;
}
