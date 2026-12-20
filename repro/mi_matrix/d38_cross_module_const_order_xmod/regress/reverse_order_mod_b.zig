pub const K: usize = 8;
pub const Q: u32 = 8380417;
pub const B = struct { cells: [K]u8 };

pub fn qval() u32 {
    return @intCast(u32, Q);
}
