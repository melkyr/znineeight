// win_m2_wsa_async_xmod — Windows-only compile/link proof for spec §8.6.
//
// Imports std_net + std_wsa_async, drives tcpListen, localIp/formatIp, binds
// FD_ACCEPT|FD_READ|FD_WRITE|FD_CLOSE through bindToWindow, and decodes a
// synthetic WSAAsyncSelect lParam with event/eventError. bindToWindow failure
// is tolerated: this fixture has no real resident HWND, and the cross-build
// gate only requires the WinSock symbols to be emitted and linked.
//
// This program is cross-built, not part of the native fixture gate.
const net = @import("std_net.zig");
const wsa = @import("std_wsa_async.zig");
const io = @import("std_io.zig");

fn putIp(addr: net.IpAddr) void {
    var buf: [16]u8 = undefined;
    const out = net.formatIp(buf[0..], addr);
    io.write(out);
    io.writeByte('\n');
}

pub fn main() void {
    if (net.init() != 0) @panic("wsa init");

    const server = net.tcpListen(0, 4) catch @panic("tcpListen");

    const ip = net.localIp() catch net.IpAddr{ .a = 127, .b = 0, .c = 0, .d = 1 };
    io.write("localIp=");
    putIp(ip);

    // Synthetic WSAGETSELECTEVENT/ERROR pair: FD_ACCEPT with no error.
    const lparam: i32 = @intCast(i32, wsa.FD_ACCEPT);
    io.write("event=");
    io.printInt(@intCast(i32, wsa.event(lparam)));
    io.write(" error=");
    io.printInt(@intCast(i32, wsa.eventError(lparam)));
    io.writeByte('\n');

    var sock: i32 = server;
    const events = wsa.FD_ACCEPT | wsa.FD_READ | wsa.FD_WRITE | wsa.FD_CLOSE;
    wsa.bindToWindow(&sock, @ptrCast(*void, @intToPtr(*void, 0)), @intCast(u32, 1025), events) catch |e| {
        _ = e;
        io.write("bind skipped\n");
    };

    net.close(server);
    net.cleanup();
    io.write("wsa async ok\n");
}
