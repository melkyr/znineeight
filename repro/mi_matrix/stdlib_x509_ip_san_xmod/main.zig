// stdlib_x509_ip_san_xmod — STDLIB std_x509 IP SAN parse/match (Task 32Ba).
//
// Pins:
//   - iPAddress SAN extraction (4-byte IPv4 and 16-byte IPv6)
//   - hostname verification against an IP-literal hostname (IPv4 and IPv6)
//   - mismatch on a different IP and no CN fallback when SAN is present
//
// GREEN (contract): deterministic byte-exact stdout `x509 ip san ok\n`.
const std = @import("std");
const x509 = @import("std_x509.zig");
const certs = @import("certs_data.zig");

const NOW: i64 = 1900000000;

var g_fail: u32 = 0;
var g_store_buf: [32768]u8 = undefined;
var g_store_arena = std.arena.init(g_store_buf[0..]);
var g_store: x509.TrustStore = undefined;
var g_call_buf: [1024]u8 = undefined;
var g_call_arena = std.arena.init(g_call_buf[0..]);

fn ck(cond: bool, what: []const u8) void {
    if (!cond) {
        g_fail += 1;
        @panic(what);
    }
}

fn eqBytes(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (a[i] != b[i]) return false;
    }
    return true;
}

fn expectOk(leaf: []const u8, host: []const u8, what: []const u8) void {
    var none: [1][]const u8 = undefined;
    x509.x509VerifyChainPolicy(&g_call_arena, leaf, none[0..0], &g_store, host, NOW, x509.strict_policy) catch @panic(what);
}

fn expectHostnameMismatch(leaf: []const u8, host: []const u8, what: []const u8) void {
    var none: [1][]const u8 = undefined;
    var matched: bool = false;
    x509.x509VerifyChainPolicy(&g_call_arena, leaf, none[0..0], &g_store, host, NOW, x509.strict_policy) catch |e| {
        matched = e == error.HostnameMismatch;
    };
    ck(matched, what);
}

pub fn main() void {
    x509.trustStoreLoad(&g_store_arena, certs.store_bin[0..], &g_store) catch @panic("store load");

    var leaf: x509.Cert = undefined;
    x509.x509Parse(certs.leaf_ip_der[0..], &leaf) catch @panic("parse ip leaf");
    ck(leaf.has_san == true, "ip leaf has san");
    ck(leaf.san_dns.len == 0, "ip leaf has no dns san");
    ck(leaf.san_ip.len == 2, "ip san count");
    ck(leaf.san_ip[0].len == 4, "ipv4 san len");
    var v4: [4]u8 = undefined;
    v4[0] = 192;
    v4[1] = 0;
    v4[2] = 2;
    v4[3] = 10;
    ck(eqBytes(leaf.san_ip[0], v4[0..]), "ipv4 san bytes");
    ck(leaf.san_ip[1].len == 16, "ipv6 san len");
    var v6: [16]u8 = undefined;
    v6[0] = 0x20;
    v6[1] = 0x01;
    v6[2] = 0x0d;
    v6[3] = 0xb8;
    var i: usize = 4;
    while (i < 15) : (i += 1) v6[i] = 0;
    v6[15] = 1;
    ck(eqBytes(leaf.san_ip[1], v6[0..]), "ipv6 san bytes");

    expectOk(certs.leaf_ip_der[0..], "192.0.2.10", "ipv4 literal match");
    expectOk(certs.leaf_ip_der[0..], "2001:db8::1", "ipv6 compressed match");
    expectOk(certs.leaf_ip_der[0..], "2001:0db8:0000:0000:0000:0000:0000:0001", "ipv6 full match");
    expectHostnameMismatch(certs.leaf_ip_der[0..], "192.0.2.11", "ipv4 mismatch");
    expectHostnameMismatch(certs.leaf_ip_der[0..], "2001:db8::2", "ipv6 mismatch");
    expectHostnameMismatch(certs.leaf_ip_der[0..], "ip.example.test", "dns not matched via cn");

    if (g_fail == 0) {
        std.io.write("x509 ip san ok\n");
    } else {
        std.io.write("x509 ip san FAIL\n");
    }
}
