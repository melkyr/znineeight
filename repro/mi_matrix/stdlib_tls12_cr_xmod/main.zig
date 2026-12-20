// stdlib_tls12_cr_xmod — STDLIB std_tls TLS 1.2 CertificateRequest (Task 32A).
//
// Takes the captured OpenSSL TLS 1.2 server flight and inserts a valid TLS 1.2
// CertificateRequest immediately before ServerHelloDone. Asserts:
//   - RecvServerHelloDone parses/stores the CR without advancing state
//   - the client flight begins with the empty TLS 1.2 Certificate exact bytes
//     `0B 00 00 03 00 00 00` in a handshake record, BEFORE ClientKeyExchange
//   - no CertificateVerify is emitted; the existing CKE/CCS prefix bytes are
//     unchanged and the client Finished differs (CR is in the transcript)
//
// GREEN (contract): deterministic byte-exact stdout `tls 1.2 cr ok\n`.
const std = @import("std");
const tls = @import("std_tls.zig");
const rand = @import("std_rand.zig");
const x509 = @import("std_x509.zig");
const ecdsa_aes = @import("../stdlib_tls12_handshake_xmod/ecdsa_aes_data.zig");

var g_fail: u32 = 0;
var g_store_arena_buf: [32768]u8 = undefined;
var g_session: tls.TlsSession = undefined;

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

fn bytesEqual(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (a[i] != b[i]) return false;
    }
    return true;
}

fn load16(in: []const u8, off: usize) usize {
    return (@intCast(usize, in[off]) << 8) | @intCast(usize, in[off + 1]);
}

fn load24(in: []const u8, off: usize) usize {
    return (@intCast(usize, in[off]) << 16) |
        (@intCast(usize, in[off + 1]) << 8) |
        @intCast(usize, in[off + 2]);
}

fn prefixEnd(raw: []const u8, count: usize) usize {
    var p: usize = 0;
    var i: usize = 0;
    while (i < count) : (i += 1) {
        ck(p + 5 <= raw.len, "record header");
        const rlen = load16(raw, p + 3);
        p += 5 + rlen;
        ck(p <= raw.len, "record end");
    }
    return p;
}

pub fn main() void {
    var arena = std.arena.init(g_store_arena_buf[0..]);
    var store: x509.TrustStore = undefined;
    x509.trustStoreLoad(&arena, ecdsa_aes.store_bin[0..], &store) catch @panic("store load");

    var rng = rand.xoshiroInit(ecdsa_aes.seed);
    var cfg = tls.TlsConfig{
        .hostname = ecdsa_aes.hostname[0..],
        .store = &store,
        .rng = &rng,
        .now_unix = ecdsa_aes.now_unix,
        .min_version = tls.TLS_VERSION_12,
        .max_version = tls.TLS_VERSION_12,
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
    tls.tlsInit(&g_session, &cfg);
    var out: [8192]u8 = undefined;
    const first = tls.tlsStep(&g_session, "", out[0..]) catch @panic("client hello step");
    switch (first) {
        .send => |bytes| ck(bytesEqual(bytes, ecdsa_aes.client_hello[0..]), "client hello bytes"),
        else => @panic("bad client hello action"),
    }

    const raw = ecdsa_aes.server_raw[0..];
    var mutated: [tls.TLS_HANDSHAKE_MAX]u8 = undefined;
    var mut_len: usize = 0;
    const cr_msg = [_]u8{
        0x0d, 0x00, 0x00, 0x08,
        0x01, 0x40,
        0x00, 0x02, 0x04, 0x03,
        0x00, 0x00,
    };
    var pos: usize = 0;
    var found = false;
    while (pos + 5 <= raw.len) {
        const ctype = raw[pos];
        const rlen = load16(raw, pos + 3);
        const end = pos + 5 + rlen;
        ck(end <= raw.len, "server record bounds");
        if (!found and ctype == tls.content_handshake and rlen >= 4 and
            raw[pos + 5] == 14 and load24(raw, pos + 6) == 0)
        {
            const cr_rec = tls.encodeRecord(tls.content_handshake, tls.TLS_VERSION_12,
                cr_msg[0..], mutated[mut_len..]) catch @panic("encode cr");
            mut_len += cr_rec;
            found = true;
        }
        copyInto(mutated[mut_len .. mut_len + (end - pos)], raw[pos..end]);
        mut_len += end - pos;
        pos = end;
        if (found) break;
    }
    ck(found, "found ServerHelloDone");
    ck(mut_len <= mutated.len, "mutated prefix fits");

    const act = tls.tlsStep(&g_session, mutated[0..mut_len], out[0..]) catch @panic("client flight step");
    var cf_len: usize = 0;
    switch (act) {
        .send => |bytes| {
            ck(bytes.len <= out.len, "client flight fits");
            copyInto(out[0..bytes.len], bytes);
            cf_len = bytes.len;
        },
        else => @panic("expected client flight send"),
    }

    ck(g_session.version == tls.TLS_VERSION_12, "tls12");
    ck(g_session.client_auth_requested, "client auth requested");
    ck(g_session.cert_req_ctx_len == 0, "tls12 no context");
    ck(tls.tlsLastReason(&g_session) == tls.TlsReason.none, "reason none");
    ck(!tls.tlsLastAlert(&g_session).seen, "no alert");
    ck(g_session.state == tls.HandshakeState.RecvChangeCipherSpec, "state recv ccs");

    ck(cf_len >= 12, "cert record present");
    const cert_prefix = [_]u8{
        0x16, 0x03, 0x03, 0x00, 0x07,
        0x0b, 0x00, 0x00, 0x03, 0x00, 0x00, 0x00,
    };
    ck(bytesEqual(out[0..12], cert_prefix[0..]), "tls12 empty certificate bytes");
    ck(out[12] == tls.content_handshake, "record2 handshake");
    ck(out[12 + 5] == 16, "record2 is ClientKeyExchange");

    const old_flight = ecdsa_aes.client_flight[0..];
    const old_prefix = prefixEnd(old_flight, 2);
    ck(old_prefix < old_flight.len, "old finished present");
    ck(cf_len == old_flight.len + 12, "client flight length + certificate");
    ck(bytesEqual(out[12 .. 12 + old_prefix], old_flight[0..old_prefix]), "CKE/CCS bytes unchanged");
    ck(!bytesEqual(out[12 + old_prefix .. cf_len], old_flight[old_prefix..old_flight.len]), "Finished changed by CR transcript");

    // Exactly cert, CKE, CCS, Finished (no CertificateVerify).
    var p: usize = 0;
    var recs: usize = 0;
    while (p < cf_len) {
        ck(p + 5 <= cf_len, "new record header");
        const t = out[p];
        const rlen = load16(out, p + 3);
        p += 5 + rlen;
        ck(p <= cf_len, "new record end");
        if (recs == 2) {
            ck(t == tls.content_change_cipher_spec, "record3 CCS");
            ck(rlen == 1 and out[p - 1] == 1, "CCS payload");
        }
        recs += 1;
    }
    ck(recs == 4, "cert+CKE+CCS+Finished");

    if (g_fail == 0) {
        std.io.write("tls 1.2 cr ok\n");
    } else {
        std.io.write("tls 1.2 cr FAIL\n");
    }
}
