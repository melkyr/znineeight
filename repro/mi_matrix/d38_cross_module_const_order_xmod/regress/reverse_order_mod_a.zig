pub const K: usize = 4;
pub const Q: u32 = 3329;
pub const A = struct { cells: [K]u8 };

pub fn qval() u32 {
    return @intCast(u32, Q);
}
