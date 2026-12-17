const S = struct {
    n: u8,
    grid: [2][3]u8,
};
pub fn main() void {
    var x: [2]S = undefined;
    x[0].n = 1;
}
