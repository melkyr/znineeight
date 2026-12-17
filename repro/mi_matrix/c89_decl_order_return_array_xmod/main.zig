const S = struct {
    a: u8,
    b: [4]u8,
};
fn make() [2]S {
    return undefined;
}
pub fn main() void {
    var x = make();
    x[0].b[0] = 1;
}
