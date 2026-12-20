// SHA-1: WebSocket handshake only (RFC 6455 §4.1). Never use in TLS or signatures.
const std_crypto = @import("std_crypto.zig");

pub fn accept(key: []const u8) void {
    var h = std_crypto.sha1Init();
    std_crypto.sha1Update(&h, key);
    var out: [20]u8 = undefined;
    std_crypto.sha1Final(&h, &out);
}
