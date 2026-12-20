const std_crypto = @import("std_crypto.zig");

pub fn hash(data: []const u8) void {
    var h = std_crypto.sha256Init();
    std_crypto.sha256Update(&h, data);
}
