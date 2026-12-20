const std_crypto = @import("std_crypto.zig");
pub const Sha1 = struct { h: u32 };

pub fn sha1Init() Sha1 {
    return Sha1{ .h = 1 };
}

pub fn accept(key: []const u8) void {
    _ = key;
    _ = std_crypto.sha256Init();
    _ = sha1Init();
}
