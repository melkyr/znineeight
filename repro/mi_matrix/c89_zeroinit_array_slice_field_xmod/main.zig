const S = struct {
    s: [2][]const u8,
};
pub fn main() void {
    var x: [2]S = undefined;
    x[0].s[0] = "hi";
    _ = x;
}
