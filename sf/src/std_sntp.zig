// std_sntp.zig — Z98 std lib L3: bounded SNTPv4 client on the existing
// std_net UDP surface (M1 spec §8.2).
//
// Contract: alloc no | network bounded by caller timeout | no second socket
// layer. queryOnce/queryBest call std_net.init once and defer cleanup on every
// exit. All parsing/selection that CI exercises is pure (parseResponse,
// selectBest, ipFromPacked); the fixtures never use a live network or the real
// NTP service.
//
// Packet rules (spec §8.2): 48-byte request with LI=0/VN=4/Mode=3 and the local
// wall time in the transmit field; response must be mode 4, version 3 or 4,
// stratum 1..15, nonzero transmit, and its originate field must exactly equal
// the request transmit (zero is rejected). Stratum 0 is Kiss-o'-Death. NTP
// seconds below 0x80000000 are era 1 (2036+), otherwise era 0; the fraction is
// rounded and results outside 1970..2038 are rejected. Sample unix is the
// server transmit time plus half the measured round trip.
const net = @import("std_net.zig");
const time = @import("std_time.zig");

pub const SntpError = error{
    SocketFailed,
    ResolveFailed,
    SendFailed,
    RecvFailed,
    Timeout,
    BadResponse,
    KissOfDeath,
    TimeOutOfRange,
};

pub const SntpSample = struct {
    unix: i64,
    offset_ms: i64,
    rtt_ms: u32,
    stratum: u8,
    server: [64]u8,
    server_len: u8,
};

const NTP_UNIX_DELTA: i64 = 2208988800;
const ERA_SECONDS: i64 = 4294967296;
const MAX_UNIX: i64 = 2147483647;
const OUTLIER_SECONDS: i64 = 300;
const SNTP_PORT: u16 = 123;
const PACKET_LEN: usize = 48;
const SERVER_CAP: usize = 64;
const MAX_QUERY_SERVERS: usize = 4;

fn readBe32(p: []const u8, off: usize) u32 {
    return (@intCast(u32, p[off]) << 24) |
        (@intCast(u32, p[off + 1]) << 16) |
        (@intCast(u32, p[off + 2]) << 8) |
        @intCast(u32, p[off + 3]);
}

fn readBe64(p: []const u8, off: usize) u64 {
    return (@intCast(u64, readBe32(p, off)) << 32) |
        @intCast(u64, readBe32(p, off + 4));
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

// Convert the low-byte-first packed u32 returned by std_net.resolve into the
// dotted-quad IpAddr (127.0.0.1 is 0x0100007F). This is the exact mapping the
// M1 spec §8.2/tech doc requires; do not treat the value as network order.
pub fn ipFromPacked(v: u32) net.IpAddr {
    return net.IpAddr{
        .a = @intCast(u8, v & 0xFF),
        .b = @intCast(u8, (v >> 8) & 0xFF),
        .c = @intCast(u8, (v >> 16) & 0xFF),
        .d = @intCast(u8, v >> 24),
    };
}

fn ntpSecFromUnix(unix: i64) u32 {
    const s: i64 = unix + NTP_UNIX_DELTA;
    return @intCast(u32, s & @intCast(i64, 0xFFFFFFFF));
}

// Build the fixed 48-byte request and return its transmit timestamp (the value
// the response must echo in its originate field).
fn fillRequest(p: []u8, unix: i64) u64 {
    var i: usize = 0;
    while (i < PACKET_LEN) : (i += 1) {
        p[i] = 0;
    }
    p[0] = 0x23;
    const sec = ntpSecFromUnix(unix);
    putBe32(p, 40, sec);
    putBe32(p, 44, 0);
    return @intCast(u64, sec) << 32;
}

fn setServer(out: *SntpSample, server: []const u8) void {
    var i: usize = 0;
    while (i < SERVER_CAP) : (i += 1) {
        if (i < server.len) {
            out.server[i] = server[i];
        } else {
            out.server[i] = 0;
        }
    }
    var n: usize = server.len;
    if (n > SERVER_CAP) n = SERVER_CAP;
    out.server_len = @intCast(u8, n);
}

fn withinOutlier(a: i64, center: i64) bool {
    const d = if (a >= center) a - center else center - a;
    return d <= OUTLIER_SECONDS;
}

fn orderValue(samples: []const SntpSample, filtered: bool, center: i64, rank: usize) i64 {
    var i: usize = 0;
    while (i < samples.len) : (i += 1) {
        const v = samples[i].unix;
        if (filtered and !withinOutlier(v, center)) continue;
        var less: usize = 0;
        var equal: usize = 0;
        var j: usize = 0;
        while (j < samples.len) : (j += 1) {
            const w = samples[j].unix;
            if (filtered and !withinOutlier(w, center)) continue;
            if (w < v) {
                less += 1;
            } else if (w == v) {
                equal += 1;
            }
        }
        if (less <= rank and rank < less + equal) return v;
    }
    return samples[0].unix;
}

fn elapsedMs(start: u64, now: u64, freq: u64) u32 {
    if (freq == 0) return 0;
    const delta = now - start;
    const ms = (delta * 1000) / freq;
    if (ms > @intCast(u64, 0xFFFFFFFF)) return @intCast(u32, 0xFFFFFFFF);
    return @intCast(u32, ms);
}

pub fn parseResponse(packet: []const u8, request_originate_ntp: u64, recv_local_unix: i64, recv_elapsed_ms: u32, out: *SntpSample) SntpError!void {
    if (packet.len < PACKET_LEN) return error.BadResponse;

    const b0 = packet[0];
    const vn = (b0 >> 3) & 0x7;
    const mode = b0 & 0x7;
    if (mode != 4) return error.BadResponse;
    if (vn != 3 and vn != 4) return error.BadResponse;

    const stratum = packet[1];
    if (stratum == 0) return error.KissOfDeath;
    if (stratum > 15) return error.BadResponse;

    const transmit_ntp = readBe64(packet, 40);
    if (transmit_ntp == 0) return error.BadResponse;

    const originate_ntp = readBe64(packet, 24);
    if (originate_ntp == 0) return error.BadResponse;
    if (originate_ntp != request_originate_ntp) return error.BadResponse;

    const ntp_sec = readBe32(packet, 40);
    const ntp_frac = readBe32(packet, 44);
    const era: i64 = if (ntp_sec < @intCast(u32, 0x80000000)) 1 else 0;
    const server_unix: i64 = @intCast(i64, ntp_sec) + era * ERA_SECONDS - NTP_UNIX_DELTA;

    // Add half the measured round trip in NTP fraction units (1 second =
    // 2^32 units); rtt_ms * 2^31 / 1000 is exactly (rtt_ms / 2000) seconds.
    const half_rtt_frac: u64 = (@intCast(u64, recv_elapsed_ms) * @intCast(u64, 0x80000000)) / @intCast(u64, 1000);
    const total_frac: u64 = @intCast(u64, ntp_frac) + half_rtt_frac;
    const carry: i64 = @intCast(i64, total_frac >> 32);
    const rem: u32 = @intCast(u32, total_frac & @intCast(u64, 0xFFFFFFFF));

    var unix = server_unix + carry;
    if (rem >= @intCast(u32, 0x80000000)) unix += 1;
    if (unix < 0 or unix > MAX_UNIX) return error.TimeOutOfRange;

    // offset_ms is milliseconds: server transmit + half RTT minus the local
    // receive wall time, rounded to the nearest whole millisecond.
    const frac_ms: i64 = @intCast(i64, (total_frac * @intCast(u64, 1000) + @intCast(u64, 0x80000000)) >> 32);
    out.unix = unix;
    out.offset_ms = (server_unix - recv_local_unix) * 1000 + frac_ms;
    out.rtt_ms = recv_elapsed_ms;
    out.stratum = stratum;
    out.server_len = 0;
    var i: usize = 0;
    while (i < SERVER_CAP) : (i += 1) {
        out.server[i] = 0;
    }
}

pub fn selectBest(samples: []const SntpSample, out: *SntpSample) SntpError!void {
    if (samples.len == 0) return error.BadResponse;

    const n = samples.len;
    const median = orderValue(samples, false, 0, (n - 1) / 2);

    var within: usize = 0;
    var i: usize = 0;
    while (i < n) : (i += 1) {
        if (withinOutlier(samples[i].unix, median)) within += 1;
    }

    var chosen = median;
    if (within >= 3) {
        chosen = orderValue(samples, true, median, (within - 1) / 2);
    }

    i = 0;
    while (i < n) : (i += 1) {
        if (samples[i].unix == chosen) {
            out.* = samples[i];
            return;
        }
    }
    out.* = samples[0];
}

// One query on an already-initialized network stack. The caller owns
// std_net.init/cleanup so queryOnce and queryBest each initialize exactly once.
fn queryServer(server: []const u8, timeout_ms: u32, out: *SntpSample) SntpError!void {
    var req: [PACKET_LEN]u8 = undefined;
    const req_orig = fillRequest(req[0..], time.wallClockUnix());

    var sock = net.udpBind(0) catch return error.SocketFailed;
    defer net.close(sock);

    net.udpSetTimeout(&sock, timeout_ms) catch return error.SocketFailed;
    const resolved = net.resolve(server) catch return error.ResolveFailed;
    const ip = ipFromPacked(resolved);

    const freq = time.highResFreq();
    const t0 = time.highRes();
    net.udpSendTo(&sock, ip, SNTP_PORT, req[0..]) catch return error.SendFailed;

    var buf: [PACKET_LEN]u8 = undefined;
    var from: net.IpAddr = undefined;
    var from_port: u16 = 0;
    const n = net.udpRecvFrom(&sock, buf[0..], &from, &from_port) catch |e| {
        if (e == error.Timeout) return error.Timeout;
        return error.RecvFailed;
    };
    const t1 = time.highRes();

    const rtt = elapsedMs(t0, t1, freq);
    const recv_unix = time.wallClockUnix();
    try parseResponse(buf[0..n], req_orig, recv_unix, rtt, out);
    setServer(out, server);
}

pub fn queryOnce(server: []const u8, timeout_ms: u32, out: *SntpSample) SntpError!void {
    const rc = net.init();
    defer net.cleanup();
    if (rc != 0) return error.SocketFailed;
    try queryServer(server, timeout_ms, out);
}

pub fn queryBest(servers: []const []const u8, timeout_ms: u32, out: *SntpSample) SntpError!void {
    const rc = net.init();
    defer net.cleanup();
    if (rc != 0) return error.SocketFailed;

    var samples: [MAX_QUERY_SERVERS]SntpSample = undefined;
    var count: usize = 0;
    const freq = time.highResFreq();
    const start = time.highRes();

    var i: usize = 0;
    while (i < servers.len and i < MAX_QUERY_SERVERS) : (i += 1) {
        const elapsed = elapsedMs(start, time.highRes(), freq);
        if (elapsed >= timeout_ms) break;
        const remaining = timeout_ms - elapsed;
        queryServer(servers[i], remaining, &samples[count]) catch {
            continue;
        };
        count += 1;
    }

    if (count == 0) return error.BadResponse;
    try selectBest(samples[0..count], out);
}
