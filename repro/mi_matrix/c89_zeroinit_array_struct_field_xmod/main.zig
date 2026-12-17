const Inner = struct {
    a: u32,
};
const S = struct {
    items: [2]Inner,
};
pub fn main() void {
    var x: [2]S = undefined;
    x[0].items[0].a = 1;
    _ = x;
}
