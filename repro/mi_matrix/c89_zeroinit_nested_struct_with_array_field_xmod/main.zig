const Inner = struct {
    grid: [2][3]u8,
    n: u8,
};
const S = struct {
    inner: Inner,
};
pub fn main() void {
    var x: [2]S = undefined;
    x[0].inner.n = 1;
    _ = x;
}
