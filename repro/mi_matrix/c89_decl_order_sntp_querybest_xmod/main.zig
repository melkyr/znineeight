const Sample = struct {
    a: u32,
    b: u32,
    c: u8,
    server: [64]u8,
    len: u8,
};
pub fn main() void {
    var samples: [4]Sample = undefined;
    samples[0].len = 1;
}
