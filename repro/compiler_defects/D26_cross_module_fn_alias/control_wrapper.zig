const sub = @import("sub/sub.zig");

pub fn ping_alias() void {
    sub.ping();
}

pub fn main() void {
    ping_alias();
}
