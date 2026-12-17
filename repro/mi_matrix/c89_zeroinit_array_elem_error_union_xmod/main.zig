const E = error{Boom};
pub fn main() void {
    var x: [2]E!u32 = undefined;
    x[0] = 1;
    _ = x;
}
