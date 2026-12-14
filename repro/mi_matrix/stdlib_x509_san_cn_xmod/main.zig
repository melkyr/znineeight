// stdlib_x509_san_cn_xmod — STDLIB std_x509 CN fallback + SAN precedence (Task 32Ba).
//
// Pins:
//   - subject CN extraction into Cert.subject_cn
//   - CN fallback only when the certificate has no SAN
//   - a certificate with SAN ignores a matching CN (HostnameMismatch)
//   - a matching SAN still verifies when CN differs
//
// GREEN (contract): deterministic byte-exact stdout `x509 san cn ok\n`.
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

    var cn_only: x509.Cert = undefined;
    x509.x509Parse(certs.leaf_cn_only_der[0..], &cn_only) catch @panic("parse cn only");
    ck(cn_only.has_san == false, "cn-only has no san");
    ck(cn_only.san_dns.len == 0, "cn-only no dns san");
    ck(cn_only.san_ip.len == 0, "cn-only no ip san");
    ck(eqBytes(cn_only.subject_cn, "cn-only.example.test"), "cn-only subject_cn");

    expectOk(certs.leaf_cn_only_der[0..], "cn-only.example.test", "cn fallback match");
    expectOk(certs.leaf_cn_only_der[0..], "CN-ONLY.example.test", "cn fallback case");
    expectHostnameMismatch(certs.leaf_cn_only_der[0..], "other.example.test", "cn fallback mismatch");

    var cn_san: x509.Cert = undefined;
    x509.x509Parse(certs.leaf_cn_san_der[0..], &cn_san) catch @panic("parse cn+san");
    ck(cn_san.has_san == true, "cn+san has san");
    ck(cn_san.san_dns.len == 1, "cn+san dns count");
    ck(eqBytes(cn_san.san_dns[0], "san.example.test"), "cn+san dns value");
    ck(eqBytes(cn_san.subject_cn, "legacy.example.test"), "cn+san subject_cn");

    expectOk(certs.leaf_cn_san_der[0..], "san.example.test", "san match");
    expectHostnameMismatch(certs.leaf_cn_san_der[0..], "legacy.example.test", "cn ignored when san present");

    if (g_fail == 0) {
        std.io.write("x509 san cn ok\n");
    } else {
        std.io.write("x509 san cn FAIL\n");
    }
}
