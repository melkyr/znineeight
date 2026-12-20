// stdlib_x509_chain_constraints_xmod — STDLIB std_x509 strict chain policy (Task 32C).
//
// Drives committed P-256 DER chains generated once with host OpenSSL:
//   - trusted root exempt from BasicConstraints CA check (CA=false anchor)
//   - intermediate CA=true + pathLenConstraint (pathLen=0 direct pass, two
//     intermediates below a pathLen=0 CA fail)
//   - KeyUsage: present requires keyCertSign on intermediates and
//     digitalSignature on leaves; absent is unconstrained
//   - EKU: present leaf requires serverAuth or anyExtendedKeyUsage; absent is
//     unconstrained
//   - nameConstraints is documented unenforced (policy field false)
//   - explicit policy flags disable each check independently
//   - policy failures map to BadSignature; malformed extensions map to Corrupt
//
// GREEN (contract): deterministic byte-exact stdout `x509 chain constraints ok\n`.
const std = @import("std");
const arena_mod = @import("std_arena.zig");
const x509 = @import("std_x509.zig");
const certs = @import("certs_data.zig");

const NOW: i64 = 1800000000; // 2027-01-15T08:00:00Z, inside every certificate.
const HOST = "chain.example.test";

var g_fail: u32 = 0;
var g_root_buf: [32768]u8 = undefined;
var g_root_arena = std.arena.init(g_root_buf[0..]);
var g_root_store: x509.TrustStore = undefined;
var g_root_bin: [8192]u8 = undefined;
var g_nonca_buf: [32768]u8 = undefined;
var g_nonca_arena = std.arena.init(g_nonca_buf[0..]);
var g_nonca_store: x509.TrustStore = undefined;
var g_nonca_bin: [8192]u8 = undefined;

fn ck(cond: bool, what: []const u8) void {
    if (!cond) {
        g_fail += 1;
        @panic(what);
    }
}

fn writeU16Le(out: []u8, off: usize, v: usize) void {
    out[off] = @intCast(u8, v & 0xff);
    out[off + 1] = @intCast(u8, (v >> 8) & 0xff);
}

fn writeU32Le(out: []u8, off: usize, v: i64) void {
    const u = @intCast(u32, v);
    out[off] = @intCast(u8, u & 0xff);
    out[off + 1] = @intCast(u8, (u >> 8) & 0xff);
    out[off + 2] = @intCast(u8, (u >> 16) & 0xff);
    out[off + 3] = @intCast(u8, (u >> 24) & 0xff);
}

fn buildStore(c: *const x509.Cert, out: []u8) usize {
    const total = 16 + 12 + c.subject.len + c.spki.len;
    ck(total <= out.len, "store size");
    out[0] = 'Z';
    out[1] = '9';
    out[2] = '8';
    out[3] = 'C';
    out[4] = 'A';
    out[5] = '1';
    out[6] = '0';
    out[7] = '0';
    writeU32Le(out, 8, 1);
    writeU32Le(out, 12, @intCast(i64, total));
    writeU16Le(out, 16, c.subject.len);
    writeU16Le(out, 18, c.spki.len);
    writeU32Le(out, 20, c.not_before);
    writeU32Le(out, 24, c.not_after);
    var i: usize = 0;
    while (i < c.subject.len) : (i += 1) out[28 + i] = c.subject[i];
    i = 0;
    while (i < c.spki.len) : (i += 1) out[28 + c.subject.len + i] = c.spki[i];
    return total;
}

fn loadStore(c_der: []const u8, arena: *arena_mod.Arena, buf: []u8,
    bin: []u8, store: *x509.TrustStore) void
{
    var c: x509.Cert = undefined;
    x509.x509Parse(c_der, &c) catch @panic("store cert parse");
    const n = buildStore(&c, bin);
    arena.* = arena_mod.init(buf);
    x509.trustStoreLoad(arena, bin[0..n], store) catch @panic("store load");
}

fn expectOk(leaf: []const u8, inters: []const []const u8,
    store: *x509.TrustStore, policy: x509.X509Policy, what: []const u8) void
{
    x509.x509VerifyChainPolicy(&g_root_arena, leaf, inters, store, HOST, NOW, policy) catch @panic(what);
}

fn expectErr(leaf: []const u8, inters: []const []const u8,
    store: *x509.TrustStore, policy: x509.X509Policy,
    want: x509.X509VerifyError, what: []const u8) void
{
    var matched: bool = false;
    x509.x509VerifyChainPolicy(&g_root_arena, leaf, inters, store, HOST, NOW, policy) catch |e| {
        matched = e == want;
        ck(matched, what);
        return;
    };
    @panic(what);
}

fn expectCorrupt(der: []const u8, what: []const u8) void {
    var c: x509.Cert = undefined;
    x509.x509Parse(der, &c) catch |e| {
        ck(e == error.Corrupt, what);
        return;
    };
    @panic(what);
}

pub fn main() void {
    loadStore(certs.root_der[0..], &g_root_arena, g_root_buf[0..],
        g_root_bin[0..], &g_root_store);
    loadStore(certs.root_nonca_der[0..], &g_nonca_arena, g_nonca_buf[0..],
        g_nonca_bin[0..], &g_nonca_store);
    ck(g_root_store.anchors.len == 1, "root anchor count");
    ck(g_nonca_store.anchors.len == 1, "nonca anchor count");

    const strict = x509.strict_policy;
    ck(strict.require_ca, "strict require_ca");
    ck(strict.enforce_path_len, "strict enforce_path_len");
    ck(strict.enforce_key_usage, "strict enforce_key_usage");
    ck(strict.enforce_eku, "strict enforce_eku");
    ck(!strict.enforce_name_constraints, "strict nameConstraints unenforced");
    const no_ca = x509.X509Policy{
        .require_ca = false, .enforce_path_len = true, .enforce_key_usage = true,
        .enforce_eku = true, .enforce_name_constraints = false,
    };
    const no_path = x509.X509Policy{
        .require_ca = true, .enforce_path_len = false, .enforce_key_usage = true,
        .enforce_eku = true, .enforce_name_constraints = false,
    };
    const no_ku = x509.X509Policy{
        .require_ca = true, .enforce_path_len = true, .enforce_key_usage = false,
        .enforce_eku = true, .enforce_name_constraints = false,
    };
    const no_eku = x509.X509Policy{
        .require_ca = true, .enforce_path_len = true, .enforce_key_usage = true,
        .enforce_eku = false, .enforce_name_constraints = false,
    };

    var int_good = [_][]const u8{certs.int_good_der[0..]};
    var int_ca_false = [_][]const u8{certs.int_ca_false_der[0..]};
    var int_kubad = [_][]const u8{certs.int_kubad_der[0..]};
    var int_path0 = [_][]const u8{certs.int_path0_der[0..]};
    var int_under_mid = [_][]const u8{ certs.int_mid_der[0..], certs.int_path0_der[0..] };
    var int_nc = [_][]const u8{certs.int_nc_der[0..]};
    var none: [1][]const u8 = undefined;

    // Trusted roots are exempt from the CA check; the default strict wrapper
    // accepts a leaf signed by a CA=false trust anchor.
    expectOk(certs.leaf_root_nonca_der[0..], none[0..0], &g_nonca_store, strict, "ca=false trusted root exempt");
    x509.x509VerifyChain(&g_root_arena, certs.leaf_good_der[0..], int_good[0..],
        &g_root_store, HOST, NOW) catch @panic("default strict wrapper");

    // BasicConstraints CA=true required for intermediates.
    expectOk(certs.leaf_good_der[0..], int_good[0..], &g_root_store, strict, "valid ca intermediate");
    expectErr(certs.leaf_noca_chain_der[0..], int_ca_false[0..], &g_root_store, strict,
        error.BadSignature, "ca=false intermediate");
    expectOk(certs.leaf_noca_chain_der[0..], int_ca_false[0..], &g_root_store, no_ca, "policy disable require_ca");

    // pathLenConstraint: direct leaf under pathLen=0 is allowed; an
    // intermediate below a pathLen=0 CA is not.
    expectOk(certs.leaf_path0_direct_der[0..], int_path0[0..], &g_root_store, strict, "pathlen0 direct leaf");
    expectErr(certs.leaf_under_mid_der[0..], int_under_mid[0..], &g_root_store, strict,
        error.BadSignature, "pathlen0 with intermediate below");
    expectOk(certs.leaf_under_mid_der[0..], int_under_mid[0..], &g_root_store, no_path, "policy disable enforce_path_len");

    // KeyUsage: present intermediates need keyCertSign, present leaves need
    // digitalSignature; absent KU is unconstrained.
    expectErr(certs.leaf_kubad_chain_der[0..], int_kubad[0..], &g_root_store, strict,
        error.BadSignature, "intermediate keyUsage missing keyCertSign");
    expectOk(certs.leaf_kubad_chain_der[0..], int_kubad[0..], &g_root_store, no_ku, "policy disable enforce_key_usage int");
    expectErr(certs.leaf_badku_der[0..], int_good[0..], &g_root_store, strict,
        error.BadSignature, "leaf keyUsage missing digitalSignature");
    expectOk(certs.leaf_badku_der[0..], int_good[0..], &g_root_store, no_ku, "policy disable enforce_key_usage leaf");
    expectOk(certs.leaf_noku_der[0..], int_good[0..], &g_root_store, strict, "absent leaf keyUsage unconstrained");

    // EKU: present leaves need serverAuth or anyExtendedKeyUsage; absent EKU
    // is unconstrained.
    expectErr(certs.leaf_badeku_der[0..], int_good[0..], &g_root_store, strict,
        error.BadSignature, "leaf eku clientAuth only");
    expectOk(certs.leaf_badeku_der[0..], int_good[0..], &g_root_store, no_eku, "policy disable enforce_eku");
    expectOk(certs.leaf_noeku_der[0..], int_good[0..], &g_root_store, strict, "absent leaf eku unconstrained");
    expectOk(certs.leaf_anyeku_der[0..], int_good[0..], &g_root_store, strict, "leaf anyExtendedKeyUsage");

    // nameConstraints is explicitly unenforced (policy field false).
    expectOk(certs.leaf_nc_der[0..], int_nc[0..], &g_root_store, strict,
        "nameConstraints extension unenforced");

    // Parse errors map to Corrupt; truncated chains do too.
    expectCorrupt(certs.malformed_bc_der[0..], "malformed basicConstraints");
    expectCorrupt(certs.malformed_ku_der[0..], "malformed keyUsage");
    expectCorrupt(certs.malformed_eku_der[0..], "malformed extKeyUsage");
    expectErr(certs.leaf_good_der[0 .. certs.leaf_good_der.len - 1], int_good[0..],
        &g_root_store, strict, error.Corrupt, "truncated leaf");

    if (g_fail == 0) {
        std.io.write("x509 chain constraints ok\n");
    } else {
        std.io.write("x509 chain constraints FAIL\n");
    }
}
