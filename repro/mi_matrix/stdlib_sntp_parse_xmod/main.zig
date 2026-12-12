// stdlib_sntp_parse_xmod — STDLIB std_sntp (M1 §8.2) fixed-packet parse and
// pure median/outlier selection fixture.
//
// Contract (M1 spec §8.2, plan Task 2): parseResponse validates a 48-byte
// SNTPv4 reply against the request transmit timestamp (exact, nonzero
// originate), rejects bad mode/stratum/zero transmit, reports stratum 0 as
// KissOfDeath, uses the NTP era pivot (seconds < 0x80000000 => era 1), rounds
// the fraction, and rejects Unix outside 1970..2038. selectBest returns the
// median (lower median for even counts) and discards samples more than five
// minutes from the median when at least three samples agree. ipFromPacked maps
// the low-byte-first std_net.resolve u32 (127.0.0.1 -> 0x0100007F).
//
// No live network, DNS, or real NTP server is used.
//
// GREEN (contract): deterministic byte-exact stdout (RUNRC=0):
// era0 1767225600 offset=0 rtt=0 stratum=2
// era1 2085978496 offset=0 rtt=0 stratum=2
// rttfrac 1767225601 offset=875 rtt=1500 stratum=2
// kod KissOfDeath
// badmode BadResponse
// badstratum BadResponse
// zerotx BadResponse
// zeroorig BadResponse
// zeroboth BadResponse
// mismatch BadResponse
// short BadResponse
// range_lo TimeOutOfRange
// range_hi TimeOutOfRange
// ip 127.0.0.1
// sel3 12
// sel4 1767225601
const std = @import("std");
const sntp = @import("std_sntp.zig");

// NTP encoding of unix=1767225600 (2026-01-01): seconds 1767225600 + 2208988800.
const REQ_NTP_SEC: u32 = 0xED003780;
const REQ_ORIG: u64 = 0xED00378000000000;

var g_fail: u32 = 0;

fn ck(cond: bool, what: []const u8) void {
    if (!cond) {
        g_fail += 1;
        @panic(what);
    }
}

fn writeU64(v: u64) void {
    if (v == 0) {
        std.io.writeByte('0');
        return;
    }
    var buf: [20]u8 = undefined;
    var n: usize = 0;
    var x = v;
    while (x > 0) {
        buf[n] = '0' + @intCast(u8, x % 10);
        n += 1;
        x = x / 10;
    }
    while (n > 0) {
        n -= 1;
        std.io.writeByte(buf[n]);
    }
}

fn putBe32(p: []u8, off: usize, v: u32) void {
    p[off] = @intCast(u8, v >> 24);
    p[off + 1] = @intCast(u8, (v >> 16) & 0xFF);
    p[off + 2] = @intCast(u8, (v >> 8) & 0xFF);
    p[off + 3] = @intCast(u8, v & 0xFF);
}

fn putBe64(p: []u8, off: usize, v: u64) void {
    putBe32(p, off, @intCast(u32, v >> 32));
    putBe32(p, off + 4, @intCast(u32, v & 0xFFFFFFFF));
}

// LI=0, VN=4, Mode=4; Stratum=2; originate = request transmit; transmit =
// unix=1767225600 with fraction 0.
fn fillBase(p: []u8) void {
    var i: usize = 0;
    while (i < 48) : (i += 1) {
        p[i] = 0;
    }
    p[0] = 0x24;
    p[1] = 2;
    putBe64(p, 24, REQ_ORIG);
    putBe32(p, 40, REQ_NTP_SEC);
    putBe32(p, 44, 0);
}

fn errName(e: sntp.SntpError) []const u8 {
    if (e == error.SocketFailed) {
        var v: []const u8 = "SocketFailed";
        return v;
    }
    if (e == error.ResolveFailed) {
        var v: []const u8 = "ResolveFailed";
        return v;
    }
    if (e == error.SendFailed) {
        var v: []const u8 = "SendFailed";
        return v;
    }
    if (e == error.RecvFailed) {
        var v: []const u8 = "RecvFailed";
        return v;
    }
    if (e == error.Timeout) {
        var v: []const u8 = "Timeout";
        return v;
    }
    if (e == error.BadResponse) {
        var v: []const u8 = "BadResponse";
        return v;
    }
    if (e == error.KissOfDeath) {
        var v: []const u8 = "KissOfDeath";
        return v;
    }
    if (e == error.TimeOutOfRange) {
        var v: []const u8 = "TimeOutOfRange";
        return v;
    }
    var u: []const u8 = "Unknown";
    return u;
}

fn expectOk(pkt: []const u8, req: u64, recv_unix: i64, rtt: u32, label: []const u8, want_unix: i64, want_stratum: u8, want_offset_ms: i64) void {
    var s: sntp.SntpSample = undefined;
    sntp.parseResponse(pkt, req, recv_unix, rtt, &s) catch @panic(label);
    ck(s.unix == want_unix, label);
    ck(s.rtt_ms == rtt, label);
    ck(s.stratum == want_stratum, label);
    ck(s.offset_ms == want_offset_ms, label);
    ck(s.server_len == 0, label);
    std.io.write(label);
    std.io.write(" ");
    writeU64(@intCast(u64, s.unix));
    std.io.write(" offset=");
    writeU64(@intCast(u64, s.offset_ms));
    std.io.write(" rtt=");
    writeU64(@intCast(u64, s.rtt_ms));
    std.io.write(" stratum=");
    writeU64(@intCast(u64, s.stratum));
    std.io.write("\n");
}

fn expectErr(pkt: []const u8, req: u64, recv_unix: i64, rtt: u32, want: sntp.SntpError, label: []const u8) void {
    var s: sntp.SntpSample = undefined;
    _ = sntp.parseResponse(pkt, req, recv_unix, rtt, &s) catch |e| {
        ck(e == want, label);
        std.io.write(label);
        std.io.write(" ");
        std.io.write(errName(e));
        std.io.write("\n");
        return;
    };
    @panic(label);
}

fn setSample(s: *sntp.SntpSample, u: i64) void {
    s.unix = u;
    s.offset_ms = 0;
    s.rtt_ms = 0;
    s.stratum = 1;
    var i: usize = 0;
    while (i < 64) : (i += 1) {
        s.server[i] = 0;
    }
    s.server_len = 0;
}

pub fn main() void {
    var pkt: [48]u8 = undefined;

    fillBase(pkt[0..]);
    expectOk(pkt[0..], REQ_ORIG, 1767225600, 0, "era0", 1767225600, 2, 0);

    // Era 1: ntp_sec=0 is below 0x80000000, fraction 1 keeps transmit nonzero.
    fillBase(pkt[0..]);
    putBe32(pkt[0..], 40, 0);
    putBe32(pkt[0..], 44, 1);
    expectOk(pkt[0..], REQ_ORIG, 2085978496, 0, "era1", 2085978496, 2, 0);

    // Nonzero RTT: transmit fraction 0.125 s + half of 1500 ms (0.75 s)
    // rounds to the next second; offset is 875 ms.
    fillBase(pkt[0..]);
    putBe32(pkt[0..], 44, 0x20000000);
    expectOk(pkt[0..], REQ_ORIG, 1767225600, 1500, "rttfrac", 1767225601, 2, 875);

    fillBase(pkt[0..]);
    pkt[1] = 0;
    expectErr(pkt[0..], REQ_ORIG, 1767225600, 0, error.KissOfDeath, "kod");

    fillBase(pkt[0..]);
    pkt[0] = 0x23;
    expectErr(pkt[0..], REQ_ORIG, 1767225600, 0, error.BadResponse, "badmode");

    fillBase(pkt[0..]);
    pkt[1] = 16;
    expectErr(pkt[0..], REQ_ORIG, 1767225600, 0, error.BadResponse, "badstratum");

    fillBase(pkt[0..]);
    putBe64(pkt[0..], 40, 0);
    expectErr(pkt[0..], REQ_ORIG, 1767225600, 0, error.BadResponse, "zerotx");

    fillBase(pkt[0..]);
    putBe64(pkt[0..], 24, 0);
    expectErr(pkt[0..], REQ_ORIG, 1767225600, 0, error.BadResponse, "zeroorig");

    // Zero originate is rejected even when the request transmit is zero.
    fillBase(pkt[0..]);
    putBe64(pkt[0..], 24, 0);
    expectErr(pkt[0..], 0, 1767225600, 0, error.BadResponse, "zeroboth");

    fillBase(pkt[0..]);
    putBe64(pkt[0..], 24, 0xED00378000000001);
    expectErr(pkt[0..], REQ_ORIG, 1767225600, 0, error.BadResponse, "mismatch");

    fillBase(pkt[0..]);
    expectErr(pkt[0..47], REQ_ORIG, 1767225600, 0, error.BadResponse, "short");

    // 0x80000000 is era 0 (2036 pivot high bit set) => before 1970.
    fillBase(pkt[0..]);
    putBe64(pkt[0..], 40, @intCast(u64, 0x80000000) << 32);
    expectErr(pkt[0..], REQ_ORIG, 1767225600, 0, error.TimeOutOfRange, "range_lo");

    // 0x0FFFFFFF is era 1 => after 2038.
    fillBase(pkt[0..]);
    putBe64(pkt[0..], 40, @intCast(u64, 0x0FFFFFFF) << 32);
    expectErr(pkt[0..], REQ_ORIG, 1767225600, 0, error.TimeOutOfRange, "range_hi");

    const ip = sntp.ipFromPacked(0x0100007F);
    ck(ip.a == 127 and ip.b == 0 and ip.c == 0 and ip.d == 1, "ip");
    std.io.write("ip 127.0.0.1\n");

    var s3: [3]sntp.SntpSample = undefined;
    setSample(&s3[0], 10);
    setSample(&s3[1], 12);
    setSample(&s3[2], 14);
    var out3: sntp.SntpSample = undefined;
    sntp.selectBest(s3[0..], &out3) catch @panic("sel3");
    ck(out3.unix == 12, "sel3");
    std.io.write("sel3 ");
    writeU64(@intCast(u64, out3.unix));
    std.io.write("\n");

    var s4: [4]sntp.SntpSample = undefined;
    setSample(&s4[0], 1700000000);
    setSample(&s4[1], 1767225600);
    setSample(&s4[2], 1767225601);
    setSample(&s4[3], 1767225602);
    var out4: sntp.SntpSample = undefined;
    sntp.selectBest(s4[0..], &out4) catch @panic("sel4");
    ck(out4.unix == 1767225601, "sel4");
    std.io.write("sel4 ");
    writeU64(@intCast(u64, out4.unix));
    std.io.write("\n");
}
