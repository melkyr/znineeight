// stdlib_shell_lan_xmod — pure std_shell LAN address selection GREEN fixture.
//
// Covers RFC1918 10/8, 172.16/12, 192.168/16, loopback-only, link-local,
// 0.0.0.0, multiple adapters, DNS-order variation, an explicit INI override,
// and the picker candidate list. The selector never returns loopback,
// link-local, or 0.0.0.0. lanCandidates/localAddresses are exercised for
// invariants only (the host's real adapter set is not fixed); the pure selector
// uses synthetic IpAddr arrays. No Win32 symbol is needed on Linux.

const std = @import("std");
const net = @import("std_net.zig");
const shell = @import("std_shell.zig");
const io = @import("std_io.zig");

fn ck(cond: bool, what: []const u8) void {
    if (!cond) @panic(what);
}

fn mk(a: u8, b: u8, c: u8, d: u8) net.IpAddr {
    return net.IpAddr{ .a = a, .b = b, .c = c, .d = d };
}

fn isLoopback(a: net.IpAddr) bool {
    return a.a == @intCast(u8, 127);
}

fn isLinkLocal(a: net.IpAddr) bool {
    return a.a == @intCast(u8, 169) and a.b == @intCast(u8, 254);
}

fn isZero(a: net.IpAddr) bool {
    return a.a == @intCast(u8, 0) and a.b == @intCast(u8, 0) and a.c == @intCast(u8, 0) and a.d == @intCast(u8, 0);
}

fn isPrivate(a: net.IpAddr) bool {
    if (a.a == @intCast(u8, 10)) return true;
    if (a.a == @intCast(u8, 172) and a.b >= @intCast(u8, 16) and a.b <= @intCast(u8, 31)) return true;
    if (a.a == @intCast(u8, 192) and a.b == @intCast(u8, 168)) return true;
    return false;
}

fn eql(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (a[i] != b[i]) return false;
    }
    return true;
}

fn expectAddr(addrs: []const net.IpAddr, override_ip: []const u8, want: []const u8) bool {
    var out: [16]u8 = undefined;
    const got = shell.selectLanAddress(addrs, override_ip, out[0..]);
    if (got) |g| return eql(g, want);
    return false;
}

fn expectNull(addrs: []const net.IpAddr, override_ip: []const u8) bool {
    var out: [16]u8 = undefined;
    return shell.selectLanAddress(addrs, override_ip, out[0..]) == null;
}

pub fn main() void {
    const loop_only = [2]net.IpAddr{ mk(127, 0, 0, 1), mk(127, 0, 0, 2) };
    ck(expectNull(loop_only[0..], ""), "loopback-only must return null");
    io.write("loopback-only null ok\n");

    const link_only = [1]net.IpAddr{mk(169, 254, 10, 20)};
    ck(expectNull(link_only[0..], ""), "link-local-only must return null");
    io.write("link-local-only null ok\n");

    const zero_only = [1]net.IpAddr{mk(0, 0, 0, 0)};
    ck(expectNull(zero_only[0..], ""), "0.0.0.0 must return null");
    io.write("zero null ok\n");

    const ten = [1]net.IpAddr{mk(10, 1, 2, 3)};
    ck(expectAddr(ten[0..], "", "10.1.2.3"), "10/8 selection");
    io.write("10.x ok\n");

    const p172 = [1]net.IpAddr{mk(172, 16, 5, 6)};
    const p172_31 = [1]net.IpAddr{mk(172, 31, 255, 254)};
    const p172_15 = [1]net.IpAddr{mk(172, 15, 1, 2)};
    ck(expectAddr(p172[0..], "", "172.16.5.6"), "172.16.x selection");
    ck(expectAddr(p172_31[0..], "", "172.31.255.254"), "172.31.x selection");
    ck(expectNull(p172_15[0..], ""), "172.15 must not be private");
    io.write("172.16-31.x ok\n");

    const p192 = [1]net.IpAddr{mk(192, 168, 1, 20)};
    ck(expectAddr(p192[0..], "", "192.168.1.20"), "192.168/16 selection");
    io.write("192.168.x ok\n");

    const multi = [5]net.IpAddr{
        mk(127, 0, 0, 1),
        mk(0, 0, 0, 0),
        mk(169, 254, 9, 9),
        mk(192, 168, 1, 20),
        mk(10, 0, 0, 5),
    };
    ck(expectAddr(multi[0..], "", "192.168.1.20"), "multiple adapters skip unusable");
    io.write("multiple adapters ok\n");

    const order_a = [2]net.IpAddr{ mk(192, 168, 1, 20), mk(10, 0, 0, 5) };
    const order_b = [2]net.IpAddr{ mk(10, 0, 0, 5), mk(192, 168, 1, 20) };
    ck(expectAddr(order_a[0..], "", "192.168.1.20"), "dns order a");
    ck(expectAddr(order_b[0..], "", "10.0.0.5"), "dns order b");
    io.write("dns order ok\n");

    ck(expectAddr(ten[0..], "192.168.50.7", "192.168.50.7"), "explicit override");
    ck(expectAddr(ten[0..], "127.0.0.1", "10.1.2.3"), "loopback override rejected");
    ck(expectAddr(ten[0..], "169.254.1.2", "10.1.2.3"), "link-local override rejected");
    ck(expectAddr(ten[0..], "0.0.0.0", "10.1.2.3"), "zero override rejected");
    ck(expectAddr(ten[0..], "not.an.ip", "10.1.2.3"), "invalid override rejected");
    io.write("override ok\n");

    var cands: [8]net.IpAddr = undefined;
    const nc = shell.lanCandidates(&cands);
    ck(nc <= 8, "candidate count bound");
    var ci: usize = 0;
    while (ci < nc) : (ci += 1) {
        ck(!isLoopback(cands[ci]), "candidate must not be loopback");
        ck(!isLinkLocal(cands[ci]), "candidate must not be link-local");
        ck(!isZero(cands[ci]), "candidate must not be 0.0.0.0");
        ck(isPrivate(cands[ci]), "candidate must be RFC1918");
    }
    io.write("lan candidates invariants ok\n");

    var addr_out: [16]u8 = undefined;
    const ov = shell.lanAddress(addr_out[0..], "192.168.50.7");
    if (ov) |g| {
        ck(eql(g, "192.168.50.7"), "lanAddress override text");
    } else {
        @panic("lanAddress override returned null");
    }
    io.write("lan address override ok\n");

    var addr_out2: [16]u8 = undefined;
    const auto = shell.lanAddress(addr_out2[0..], "");
    if (auto) |g| {
        ck(nc > 0, "lanAddress auto without candidates");
        var matched = false;
        var k: usize = 0;
        while (k < nc) : (k += 1) {
            var tmp: [16]u8 = undefined;
            const f = net.formatIp(tmp[0..], cands[k]);
            if (eql(g, f)) matched = true;
        }
        ck(matched, "lanAddress auto must be a candidate");
    } else {
        ck(nc == 0, "lanAddress auto null with candidates");
    }
    io.write("lan address auto ok\n");

    var all: [8]net.IpAddr = undefined;
    const na = net.localAddresses(&all);
    ck(na <= 8, "local address count bound");
    var ai: usize = 0;
    while (ai < na) : (ai += 1) {
        ck(!isZero(all[ai]), "enumerated address must not be 0.0.0.0");
    }
    io.write("local addresses invariants ok\n");

    io.write("lan ok\n");
}
