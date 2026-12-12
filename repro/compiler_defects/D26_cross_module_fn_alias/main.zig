const sub = @import("sub/sub.zig");

pub const ping_alias = sub.ping;

pub fn main() void {
    ping_alias();
}
