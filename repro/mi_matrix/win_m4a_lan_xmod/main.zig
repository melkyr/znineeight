// win_m4a_lan_xmod — Windows/Wine evidence for the Task 5 LAN selection API.
//
// Calls the real Winsock 1.1 path: std_net.init (WSAStartup 1.1),
// std_net.localAddresses (gethostname + gethostbyname), std_shell.lanCandidates,
// std_shell.selectLanAddress (synthetic arrays), and std_shell.lanAddress.
// Assertions are invariant-based because Wine's adapter set is not fixed:
// enumeration writes at most 8 entries, candidates are RFC1918 only and never
// loopback/link-local/0.0.0.0, an explicit override always wins, and the
// no-override result is null exactly when the candidate list is empty.
//
// No WSAIoctl/WS2_32/IPHLPAPI symbol is referenced. Not pinned in
// scripts/stdlib/expected_dirs.txt: Windows-only fixture.

const std = @import("std");
const net = @import("std_net.zig");
const shell = @import("std_shell.zig");
const io = @import("std_io.zig");
const os = @import("std_os.zig");

fn ck(cond: bool, what: []const u8) void {
    if (!cond) {
        io.write(what);
        io.write("\n");
        os.exit(1);
    }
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

pub fn main() void {
    ck(net.init() == 0, "net init failed");

    var all: [8]net.IpAddr = undefined;
    const na = net.localAddresses(&all);
    ck(na <= 8, "local address count bound");
    var ai: usize = 0;
    while (ai < na) : (ai += 1) {
        ck(!isZero(all[ai]), "enumerated address is 0.0.0.0");
    }

    var cands: [8]net.IpAddr = undefined;
    const nc = shell.lanCandidates(&cands);
    ck(nc <= 8, "candidate count bound");
    var ci: usize = 0;
    while (ci < nc) : (ci += 1) {
        ck(!isLoopback(cands[ci]), "candidate is loopback");
        ck(!isLinkLocal(cands[ci]), "candidate is link-local");
        ck(!isZero(cands[ci]), "candidate is 0.0.0.0");
        ck(isPrivate(cands[ci]), "candidate is not RFC1918");
    }

    const ten = [1]net.IpAddr{mk(10, 1, 2, 3)};
    var sel_out: [16]u8 = undefined;
    const sel = shell.selectLanAddress(ten[0..], "", sel_out[0..]);
    if (sel) |g| {
        ck(eql(g, "10.1.2.3"), "synthetic selection");
    } else {
        ck(false, "synthetic selection returned null");
    }

    const loop_only = [1]net.IpAddr{mk(127, 0, 0, 1)};
    var null_out: [16]u8 = undefined;
    ck(shell.selectLanAddress(loop_only[0..], "", null_out[0..]) == null, "loopback-only not null");

    var ov_out: [16]u8 = undefined;
    const ov = shell.lanAddress(ov_out[0..], "192.168.50.7");
    if (ov) |g| {
        ck(eql(g, "192.168.50.7"), "override text");
    } else {
        ck(false, "override returned null");
    }

    var auto_out: [16]u8 = undefined;
    const auto = shell.lanAddress(auto_out[0..], "");
    if (auto) |g| {
        ck(nc > 0, "auto without candidates");
        var matched = false;
        var k: usize = 0;
        while (k < nc) : (k += 1) {
            var tmp: [16]u8 = undefined;
            const f = net.formatIp(tmp[0..], cands[k]);
            if (eql(g, f)) matched = true;
        }
        ck(matched, "auto is not a candidate");
    } else {
        ck(nc == 0, "auto null with candidates");
    }

    net.cleanup();
    io.write("lan ok\n");
    os.exit(0);
}
