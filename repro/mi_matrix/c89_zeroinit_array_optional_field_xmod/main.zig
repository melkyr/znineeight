const S = struct {
    o: [2]?u32,
};
pub fn main() void {
    var x: [2]S = undefined;
    x[0].o[0] = 1;
    _ = x;
}
