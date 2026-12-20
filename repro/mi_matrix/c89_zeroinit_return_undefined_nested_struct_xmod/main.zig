const Inner = struct {
    a: u32,
    b: u32,
};
const S = struct {
    inner: Inner,
};
fn make() [2]S {
    return undefined;
}
pub fn main() void {
    var x: [2]S = make();
    _ = x;
}
