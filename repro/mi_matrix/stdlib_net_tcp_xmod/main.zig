// stdlib_net_tcp_xmod — STDLIB std_net §8.6 TCP listen + formatIp contract.
//
// Contract: tcpListen(0, 4) creates a listening TCP socket on an ephemeral
// port (both targets reuse createTcpServer + bindListen), and formatIp writes
// dotted-decimal in a.b.c.d order with no allocation.
//
// RED (pre-Task-6): std_net has no tcpListen/formatIp, so this fixture fails to
// compile.
//
// GREEN (contract): deterministic byte-exact stdout `ok 192.168.1.100\n` (rc 0).
const net = @import("std_net.zig");
const io = @import("std_io.zig");

pub fn main() void {
    if (net.init() != 0) @panic("init");

    const server = net.tcpListen(0, 4) catch @panic("tcpListen");
    net.close(server);

    var buf: [16]u8 = undefined;
    const out = net.formatIp(buf[0..], net.IpAddr{ .a = 192, .b = 168, .c = 1, .d = 100 });
    io.write("ok ");
    io.write(out);
    io.writeByte('\n');

    net.cleanup();
}
