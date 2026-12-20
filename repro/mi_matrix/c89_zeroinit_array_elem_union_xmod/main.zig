const U = union {
    a: u32,
    b: u8,
};
pub fn main() void {
    var x: [2]U = undefined;
    x[0].a = 1;
    _ = x;
}
