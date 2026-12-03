const std = @import("std");
const Peer = struct { peer_id: [4]u8, score: u32 };
var backing: [4]Peer = undefined;
pub fn main() void {
    var i: usize = 1;
    const p: *u8 = &backing[i].peer_id[1];
    p.* = 11;
    std.io.printInt(@intCast(i32, backing[1].peer_id[1]));
    std.io.writeByte('\n');
}
