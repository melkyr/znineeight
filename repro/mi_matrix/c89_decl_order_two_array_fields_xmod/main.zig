const S = struct {
    a: [4]u8,
    b: [4]u8,
};
pub fn main() void {
    var x: [2]S = undefined;
    x[0].a[0] = 1;
    x[1].b[0] = 2;
}
