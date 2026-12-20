const S = struct {
    n: u8,
    empty: [0]u8,
};
pub fn main() void {
    var x: [2]S = undefined;
    x[0].n = 1;
}
