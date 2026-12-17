const S = struct {
    grid: [2][3]u8,
    n: u8,
};
pub fn main() void {
    var x: [2]S = undefined;
    x[0].n = 1;
    _ = x;
}
