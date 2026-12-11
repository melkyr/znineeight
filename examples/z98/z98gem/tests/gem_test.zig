// gem_test.zig — deterministic fixture recorder for z98gem (Task 16 tests).
//
// usage: gem_test <outdir>
//
// Calls the app's own test-only ClientHello builder (same host, seed, and TLS
// options the replay path uses), then records:
//   server.bin                TLS 1.3 server flight for that ClientHello
//   known_hosts.ini           matching pin (future not_after)
//   known_hosts_wrong.ini     same host/port with a wrong fingerprint
//   known_hosts_expired.ini   matching fingerprint with a past not_after
//
// The synthetic certificate is the shared test-only SLH-DSA-SHA2-128f identity
// from pq_fixture; no production signer exists. Re-generation is byte-stable.
const std = @import("std");
const crypto = @import("std_crypto.zig");
const x509 = @import("std_x509.zig");
const tls = @import("std_tls.zig");
const rand = @import("std_rand.zig");
const parse = @import("std_parse.zig");
const pq = @import("../../../../repro/mi_matrix/stdlib_tls_pq_handshake_xmod/pq_fixture.zig");

const SERVER_SEED: u64 = 0x51515151;
const CLASSICAL_GROUP: u16 = 0x001D;
const CV_SLH_SHA2_128F: u16 = 0x0912;
const FIRST_SEEN: i64 = 1800000000;
const TEST_HOST: []const u8 = "pq.test";
const TEST_SEED: u64 = 0x5A17C0DE;

var g_ch: [65536]u8 = undefined;
var g_session: tls.TlsSession = undefined;
var g_rng_client: rand.Xoshiro256 = undefined;
var g_empty_anchors: [0]x509.TrustAnchor = undefined;
var g_empty_store: x509.TrustStore = undefined;

fn testClientHello(dst: []u8) ?[]const u8 {
    g_empty_store = x509.TrustStore{ .anchors = g_empty_anchors[0..] };
    g_rng_client = rand.xoshiroInit(TEST_SEED);
    var cfg = tls.TlsConfig{
        .hostname = TEST_HOST,
        .store = &g_empty_store,
        .rng = &g_rng_client,
        .now_unix = 1800000000,
        .min_version = tls.TLS_VERSION_12,
        .max_version = tls.TLS_VERSION_13,
        .trust_mode = .tofu,
        .alpn_h2 = false,
        .prefer_chacha20 = false,
        .offer_aes256 = false,
        .offer_pq = false,
    };
    tls.tlsInit(&g_session, &cfg);
    var outbuf: [tls.TLS_MAX_WIRE_RECORD + 64]u8 = undefined;
    const act = tls.tlsStep(&g_session, "", outbuf[0..]) catch return null;
    switch (act) {
        .send => |bytes| {
            if (bytes.len > dst.len) return null;
            var i: usize = 0;
            while (i < bytes.len) : (i += 1) dst[i] = bytes[i];
            return dst[0..bytes.len];
        },
        else => return null,
    }
}

fn writeNamed(outdir: []const u8, name: []const u8, bytes: []const u8) !void {
    var path: [512]u8 = undefined;
    var n: usize = 0;
    while (n < outdir.len) : (n += 1) path[n] = outdir[n];
    path[n] = '/';
    n += 1;
    var i: usize = 0;
    while (i < name.len) : (i += 1) path[n + i] = name[i];
    n += name.len;
    const fd = std.io.fileOpen(path[0..n], true) orelse return error.Open;
    std.io.fileWrite(fd, bytes);
    std.io.fileClose(fd);
}

fn hexByte(c: u8) u8 {
    if (c < 10) return c + '0';
    return c - 10 + 'a';
}

fn appendFingerprint(buf: []u8, at: *usize, sha: []const u8) void {
    var i: usize = 0;
    while (i < 32) : (i += 1) {
        buf[at.*] = hexByte(sha[i] >> 4);
        buf[at.* + 1] = hexByte(sha[i] & 15);
        at.* += 2;
    }
}

fn appendStr(buf: []u8, at: *usize, s: []const u8) void {
    var i: usize = 0;
    while (i < s.len) : (i += 1) {
        buf[at.*] = s[i];
        at.* += 1;
    }
}

fn appendInt(buf: []u8, at: *usize, v: i64) void {
    var tmp: [24]u8 = undefined;
    const s = parse.itoa64(tmp[0..], v);
    appendStr(buf, at, s);
}

fn writeKnown(outdir: []const u8, name: []const u8, sha: []const u8,
    not_after: i64, wrong: bool, expired: bool) !void
{
    var buf: [512]u8 = undefined;
    var at: usize = 0;
    appendStr(buf[0..], &at, "# z98gem known_hosts v1\n");
    appendStr(buf[0..], &at, "host=pq.test port=1965 sha256=");
    if (wrong) {
        var bad: [32]u8 = undefined;
        var i: usize = 0;
        while (i < 32) : (i += 1) bad[i] = 0xAA;
        appendFingerprint(buf[0..], &at, bad[0..]);
    } else {
        appendFingerprint(buf[0..], &at, sha);
    }
    appendStr(buf[0..], &at, " first_seen=");
    appendInt(buf[0..], &at, FIRST_SEEN);
    appendStr(buf[0..], &at, " not_after=");
    if (expired) {
        appendInt(buf[0..], &at, 1600000000);
    } else {
        appendInt(buf[0..], &at, not_after);
    }
    appendStr(buf[0..], &at, "\n");
    try writeNamed(outdir, name, buf[0..at]);
}

pub fn main(argc: i32, argv: [*][*]u8) void {
    run(argc, argv) catch {
        std.os.exit(1);
    };
    std.os.exit(0);
}

fn run(argc: i32, argv: [*][*]u8) !void {
    if (argc != 2) std.os.exit(2);
    const outdir = argAt(argv, 1);

    var hello: []const u8 = g_ch[0..0];
    if (testClientHello(g_ch[0..])) |h| {
        hello = h;
    } else {
        return error.BadClientHello;
    }
    var rng = rand.xoshiroInit(SERVER_SEED);
    pq.initIdentity();
    const flight = try pq.buildFlight(hello, &rng, CLASSICAL_GROUP, CV_SLH_SHA2_128F, true, false);
    try writeNamed(outdir, "server.bin", flight);

    var h = crypto.sha256Init();
    crypto.sha256Update(&h, pq.leaf_der[0..pq.leaf_der_len]);
    var sha: [32]u8 = undefined;
    crypto.sha256Final(&h, &sha);

    var cert: x509.Cert = undefined;
    try x509.x509Parse(pq.leaf_der[0..pq.leaf_der_len], &cert);

    try writeKnown(outdir, "known_hosts.ini", sha[0..], cert.not_after, false, false);
    try writeKnown(outdir, "known_hosts_wrong.ini", sha[0..], cert.not_after, true, false);
    try writeKnown(outdir, "known_hosts_expired.ini", sha[0..], cert.not_after, false, true);
}

fn argAt(argv: [*][*]u8, i: usize) []const u8 {
    const p: [*]const u8 = @ptrCast([*]const u8, argv[i]);
    var n: usize = 0;
    while (p[n] != 0) : (n += 1) {}
    return p[0..n];
}
