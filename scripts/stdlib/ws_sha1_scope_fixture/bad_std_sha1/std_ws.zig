const std_sha1 = @import("std_sha1.zig");

pub fn accept(key: []const u8) void {
    _ = std_sha1.sha1Init();
    _ = key;
}
