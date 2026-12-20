const Inner = struct {
    a: u32,
    b: u32,
};
const S = struct {
    inner: Inner,
};
pub fn main() void {
    var x: [2]S = undefined;
    x[0].inner.a = 1;
    _ = x;
}
