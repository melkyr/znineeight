const std_crypto = @import("std_crypto.zig");

pub fn accept(key: []const u8) void {
    var h = std_crypto.sha1Init();
    std_crypto.sha1Update(&h, key);
    const c: u32 = 0x67452301;
    _ = c;
}
