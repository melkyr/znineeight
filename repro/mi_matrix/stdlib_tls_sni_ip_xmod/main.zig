// stdlib_tls_sni_ip_xmod — STDLIB std_tls SNI omission for IP literals (Task 32Ba).
//
// Builds the TLS 1.2-only and TLS 1.3 ClientHello wire images for DNS names,
// IPv4 literals and IPv6 literals, and pins that server_name is omitted only
// for IP-literal hosts. Non-IP dotted names still carry SNI.
//
// GREEN (contract): deterministic byte-exact stdout `tls sni ip ok\n`.
const std = @import("std");
const tls = @import("std_tls.zig");
const rand = @import("std_rand.zig");
const x509 = @import("std_x509.zig");

var g_fail: u32 = 0;
var g_rng: rand.Xoshiro256 = undefined;
var g_anchors: [1]x509.TrustAnchor = undefined;
var g_store: x509.TrustStore = undefined;
var g_ch: [8192]u8 = undefined;
var g_ch_len: usize = 0;

fn ck(cond: bool, what: []const u8) void {
    if (!cond) {
        g_fail += 1;
        @panic(what);
    }
}

fn copyInto(dst: []u8, src: []const u8) void {
    var i: usize = 0;
    while (i < src.len) : (i += 1) dst[i] = src[i];
}

fn load16(in: []const u8, off: usize) usize {
    return (@intCast(usize, in[off]) << 8) | @intCast(usize, in[off + 1]);
}

fn load24(in: []const u8, off: usize) usize {
    return (@intCast(usize, in[off]) << 16) |
        (@intCast(usize, in[off + 1]) << 8) |
        @intCast(usize, in[off + 2]);
}

fn start(host: []const u8, minv: u16, maxv: u16) void {
    g_rng = rand.xoshiroInit(0x0123456789abcdef);
    g_store = x509.TrustStore{ .anchors = g_anchors[0..0] };
    var cfg = tls.TlsConfig{
        .hostname = host,
        .store = &g_store,
        .rng = &g_rng,
        .now_unix = 1800000000,
        .min_version = minv,
        .max_version = maxv,
        .trust_mode = .ca,
        .alpn_h2 = false,
        .prefer_chacha20 = false,
        .offer_aes256 = false,
        .offer_pq = false,
        .x509_policy = .{
            .require_ca = true,
            .enforce_path_len = true,
            .enforce_key_usage = true,
            .enforce_eku = true,
            .enforce_name_constraints = false,
        },
    };
    var sess: tls.TlsSession = undefined;
    tls.tlsInit(&sess, &cfg);
    var out: [8192]u8 = undefined;
    const act = tls.tlsStep(&sess, "", out[0..]) catch @panic("client hello");
    switch (act) {
        .send => |bytes| {
            ck(bytes.len <= g_ch.len, "hello fits");
            copyInto(g_ch[0..bytes.len], bytes);
            g_ch_len = bytes.len;
        },
        else => @panic("bad action"),
    }
}

// Returns the handshake message (without 5-byte record header) in `out`.
fn helloMsg(out: []u8) []const u8 {
    ck(g_ch_len >= 5 + 4, "record header");
    ck(g_ch[0] == tls.content_handshake, "record type");
    const rlen = load16(g_ch[0..], 3);
    ck(5 + rlen <= g_ch_len, "record bounds");
    ck(g_ch[5] == 1, "client hello type");
    const hlen = load24(g_ch[0..], 6);
    ck(4 + hlen <= rlen, "handshake bounds");
    copyInto(out[0..4 + hlen], g_ch[5 .. 5 + 4 + hlen]);
    return out[0 .. 4 + hlen];
}

fn findExtension(msg: []const u8, ext_want: u16, out: []u8, out_len: *usize) bool {
    out_len.* = 0;
    const hlen = load24(msg, 1);
    const body = msg[4 .. 4 + hlen];
    if (body.len < 35) return false;
    var pos: usize = 34;
    const sid_len = @intCast(usize, body[pos]);
    pos += 1;
    if (pos + sid_len + 2 > body.len) return false;
    pos += sid_len;
    const suites_len = @intCast(usize, load16(body, pos));
    pos += 2 + suites_len;
    if (pos + 1 > body.len) return false;
    const comp_len = @intCast(usize, body[pos]);
    pos += 1 + comp_len;
    if (pos + 2 > body.len) return false;
    const ext_total = @intCast(usize, load16(body, pos));
    pos += 2;
    if (pos + ext_total > body.len) return false;
    const end = pos + ext_total;
    while (pos + 4 <= end) {
        const t = load16(body, pos);
        const l = @intCast(usize, load16(body, pos + 2));
        pos += 4;
        if (pos + l > end) return false;
        if (t == ext_want) {
            if (l > out.len) return false;
            copyInto(out[0..l], body[pos .. pos + l]);
            out_len.* = l;
            return true;
        }
        pos += l;
    }
    return false;
}

fn expectSni(host: []const u8, minv: u16, maxv: u16, want: bool, what: []const u8) void {
    start(host, minv, maxv);
    var msg_buf: [8192]u8 = undefined;
    const msg = helloMsg(msg_buf[0..]);
    var ext_buf: [512]u8 = undefined;
    var ext_len: usize = 0;
    const has = findExtension(msg, 0x0000, ext_buf[0..], &ext_len);
    ck(has == want, what);
    if (want) {
        ck(ext_len >= 5 + host.len, "sni length");
        ck(load16(ext_buf[0..], 0) == 3 + host.len, "sni list length");
        ck(ext_buf[2] == 0, "sni name type");
        ck(load16(ext_buf[0..], 3) == host.len, "sni host length");
        var i: usize = 0;
        while (i < host.len) : (i += 1) {
            ck(ext_buf[5 + i] == host[i], "sni host bytes");
        }
    }
}

pub fn main() void {
    expectSni("example.com", tls.TLS_VERSION_12, tls.TLS_VERSION_12, true, "tls12 dns sni");
    expectSni("127.0.0.1", tls.TLS_VERSION_12, tls.TLS_VERSION_12, false, "tls12 ipv4 no sni");
    expectSni("::1", tls.TLS_VERSION_12, tls.TLS_VERSION_12, false, "tls12 ipv6 no sni");
    expectSni("example.com", tls.TLS_VERSION_13, tls.TLS_VERSION_13, true, "tls13 dns sni");
    expectSni("127.0.0.1", tls.TLS_VERSION_13, tls.TLS_VERSION_13, false, "tls13 ipv4 no sni");
    expectSni("::1", tls.TLS_VERSION_13, tls.TLS_VERSION_13, false, "tls13 ipv6 no sni");
    expectSni("2001:db8::1", tls.TLS_VERSION_13, tls.TLS_VERSION_13, false, "tls13 ipv6 long no sni");
    expectSni("127.0.0.1", tls.TLS_VERSION_12, tls.TLS_VERSION_13, false, "combined ipv4 no sni");
    expectSni("127.0.0.1.example.com", tls.TLS_VERSION_13, tls.TLS_VERSION_13, true, "dotted dns sni");
    expectSni("1.2.3.4.5", tls.TLS_VERSION_13, tls.TLS_VERSION_13, true, "bad quad is dns");

    if (g_fail == 0) {
        std.io.write("tls sni ip ok\n");
    } else {
        std.io.write("tls sni ip FAIL\n");
    }
}
