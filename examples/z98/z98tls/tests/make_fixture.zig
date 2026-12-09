// make_fixture.zig — record local TLS fixture-server flights for z98tls.
//
// usage: make_fixture <clienthello.bin> <outdir>
//
// Reads the deterministic ClientHello dumped by `z98tls --dump-hello`, then
// builds two synthetic TLS 1.3 server flights with the shared Task 11A
// pq_fixture helper (no network, no production signer):
//   server_classical.bin  X25519 selected with offer_pq=true (classical fallback)
//   server_pq.bin         X25519MLKEM768 selected (PQ hybrid)
// Both authenticate with a test-only SLH-DSA-SHA2-128f CertificateVerify
// (0x0912). It also writes the matching Z98CA100 trust store
// (ca_store.bin) so z98tls can verify the fixture certificate.
//
// The server RNG seed is fixed so re-generation is byte-for-byte stable.
const std = @import("std");
// Same MAX_K emit-order workaround as main.zig: keep SLH-DSA's bounds correct.
const slh_early = @import("std_slhdsa.zig");
const rand = @import("std_rand.zig");
const pq = @import("../../../../repro/mi_matrix/stdlib_tls_pq_handshake_xmod/pq_fixture.zig");

const CH_CAP: usize = 65536;
const STORE_CAP: usize = 4096;
const SERVER_SEED: u64 = 0x51515151;
const CLASSICAL_GROUP: u16 = 0x001D;
const PQ_GROUP: u16 = 0x11EC;
const CV_SLH_SHA2_128F: u16 = 0x0912;

var g_ch: [CH_CAP]u8 = undefined;
var g_store: [STORE_CAP]u8 = undefined;

fn readFile(path: []const u8, buf: []u8) !usize {
    const fd = std.io.fileOpen(path, false) orelse return error.Open;
    var n: usize = 0;
    while (n < buf.len) {
        const r = std.io.fileRead(fd, buf[n..]);
        if (r == 0) break;
        n += r;
    }
    std.io.fileClose(fd);
    if (n == 0) return error.Empty;
    return n;
}

fn writeFile(path: []const u8, bytes: []const u8) !void {
    const fd = std.io.fileOpen(path, true) orelse return error.Open;
    std.io.fileWrite(fd, bytes);
    std.io.fileClose(fd);
}

fn put16le(out: []u8, off: usize, v: u16) void {
    out[off] = @intCast(u8, v & 0xFF);
    out[off + 1] = @intCast(u8, v >> 8);
}

fn put32le(out: []u8, off: usize, v: u32) void {
    out[off] = @intCast(u8, v & 0xFF);
    out[off + 1] = @intCast(u8, (v >> 8) & 0xFF);
    out[off + 2] = @intCast(u8, (v >> 16) & 0xFF);
    out[off + 3] = @intCast(u8, (v >> 24) & 0xFF);
}

fn copyInto(dst: []u8, src: []const u8) void {
    var i: usize = 0;
    while (i < src.len) : (i += 1) dst[i] = src[i];
}

fn buildStore() []const u8 {
    const anchors = pq.trustStore().anchors;
    var total: usize = 16;
    var i: usize = 0;
    while (i < anchors.len) : (i += 1) {
        total += 12 + anchors[i].subject.len + anchors[i].spki.len;
    }
    g_store[0] = 'Z';
    g_store[1] = '9';
    g_store[2] = '8';
    g_store[3] = 'C';
    g_store[4] = 'A';
    g_store[5] = '1';
    g_store[6] = '0';
    g_store[7] = '0';
    put32le(g_store[0..], 8, @intCast(u32, anchors.len));
    put32le(g_store[0..], 12, @intCast(u32, total));
    var off: usize = 16;
    i = 0;
    while (i < anchors.len) : (i += 1) {
        const a = anchors[i];
        put16le(g_store[0..], off, @intCast(u16, a.subject.len));
        put16le(g_store[0..], off + 2, @intCast(u16, a.spki.len));
        put32le(g_store[0..], off + 4, @intCast(u32, a.not_before));
        put32le(g_store[0..], off + 8, @intCast(u32, a.not_after));
        off += 12;
        copyInto(g_store[off .. off + a.subject.len], a.subject);
        off += a.subject.len;
        copyInto(g_store[off .. off + a.spki.len], a.spki);
        off += a.spki.len;
    }
    return g_store[0..total];
}

fn writeNamed(outdir: []const u8, name: []const u8, bytes: []const u8) !void {
    var path_buf: [512]u8 = undefined;
    var n: usize = 0;
    while (n < outdir.len) : (n += 1) path_buf[n] = outdir[n];
    path_buf[n] = '/';
    n += 1;
    var i: usize = 0;
    while (i < name.len) : (i += 1) path_buf[n + i] = name[i];
    n += name.len;
    try writeFile(path_buf[0..n], bytes);
}

fn writeFlight(ch: []const u8, outdir: []const u8, name: []const u8, group: u16) !void {
    var rng = rand.xoshiroInit(SERVER_SEED);
    const raw = try pq.buildFlight(ch, &rng, group, CV_SLH_SHA2_128F, true, false);
    try writeNamed(outdir, name, raw);
}

pub fn main(argc: i32, argv: [*][*]u8) void {
    const n: usize = @intCast(usize, argc);
    if (n != 3) std.os.exit(2);

    const hello_path = argAt(argv, 1);
    const outdir = argAt(argv, 2);
    const ch_len = readFile(hello_path, g_ch[0..]) catch std.os.exit(1);

    pq.initIdentity();
    writeFlight(g_ch[0..ch_len], outdir, "server_classical.bin", CLASSICAL_GROUP) catch std.os.exit(1);
    writeFlight(g_ch[0..ch_len], outdir, "server_pq.bin", PQ_GROUP) catch std.os.exit(1);
    writeNamed(outdir, "ca_store.bin", buildStore()) catch std.os.exit(1);
    std.os.exit(0);
}

fn argAt(argv: [*][*]u8, i: usize) []const u8 {
    const p: [*]const u8 = @ptrCast([*]const u8, argv[i]);
    var n: usize = 0;
    while (p[n] != 0) : (n += 1) {}
    return p[0..n];
}
