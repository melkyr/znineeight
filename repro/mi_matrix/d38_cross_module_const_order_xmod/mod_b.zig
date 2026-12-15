pub const K: usize = 8;
pub const Q: u32 = 8380417;
pub const B = struct { cells: [K]u8 };
pub const vals = [_]u32{ 20, 21, 22, 23, 24, 25, 26, 27 };

pub fn qval() u32 {
    return @intCast(u32, Q);
}
