// stdlib_ws_handshake_xmod — std_ws handshake accept/buildRequest helpers and
// std_http incremental HTTP 101 response-header parsing.
//
// Locally authored. Covers RFC 6455 accept example, verifyAccept positives and
// wrong accepts, checkAccept BadAccept mapping, deterministic buildRequest
// (caller entropy -> base64 key -> header block), OutputTooSmall paths, and
// std_http.HeadParser split at every offset of a 101 response header block,
// byte-wise feeding, trailing websocket bytes reported through `consumed`,
// and header value checks. Expected stdout `ws handshake ok\n`, rc 0.
const std = @import("std");
const http = @import("std_http.zig");
const ws = @import("std_ws.zig");

var g_fail: u32 = 0;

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

fn lowerByte(c: u8) u8 {
    if (c >= 'A' and c <= 'Z') return c + @intCast(u8, 32);
    return c;
}

fn eqIgnoreCase(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (lowerByte(a[i]) != lowerByte(b[i])) return false;
    }
    return true;
}

fn headerValue(headers: []const http.Header, name: []const u8) []const u8 {
    var i: usize = 0;
    while (i < headers.len) : (i += 1) {
        if (eqIgnoreCase(headers[i].name, name)) return headers[i].value;
    }
    var empty: []const u8 = "";
    return empty;
}

fn checkParsed(out: *const http.Response, key_b64: []const u8) void {
    ck(out.status == 101, "status 101");
    const up = headerValue(out.headers, "Upgrade");
    ck(eqIgnoreCase(up, "websocket"), "Upgrade websocket");
    const conn = headerValue(out.headers, "Connection");
    ck(eqIgnoreCase(conn, "Upgrade"), "Connection Upgrade");
    const acc = headerValue(out.headers, "Sec-WebSocket-Accept");
    ck(ws.verifyAccept(key_b64, acc), "verifyAccept true");
    ck(acc.len == 28, "accept length 28");
}

pub fn main() void {
    const key_b64: []const u8 = "dGhlIHNhbXBsZSBub25jZQ==";
    const key_accept: []const u8 = "s3pPLMBiTxaQ9kYGzzhZRbK+xOo=";

    var arena_buf: [16384]u8 = undefined;
    var ar = std.arena.init(arena_buf[0..]);

    const got = ws.acceptValue(&ar, key_b64) catch @panic("acceptValue");
    ck(eqBytes(got, key_accept), "RFC accept vector");
    ck(ws.verifyAccept(key_b64, key_accept), "verify RFC vector");
    ck(!ws.verifyAccept(key_b64, "s3pPLMBiTxaQ9kYGzzhZRbK+xOp="), "wrong accept last char");
    ck(!ws.verifyAccept(key_b64, "s3pPLMBiTxaQ9kYGzzhZRbK+xO"), "wrong accept short");
    ck(!ws.verifyAccept(key_b64, "s3pPLMBiTxaQ9kYGzzhZRbK+xOo= "), "wrong accept long");
    ck(!ws.verifyAccept("dGhlIHNhbXBsZSBub25jZR==", key_accept), "wrong key");

    var bad_hit: bool = false;
    ws.checkAccept(key_b64, key_accept) catch |e| {
        _ = e;
        @panic("checkAccept valid failed");
    };
    ws.checkAccept(key_b64, "bad") catch |e| {
        ck(e == error.BadAccept, "checkAccept BadAccept");
        bad_hit = true;
    };
    ck(bad_hit, "BadAccept fired");

    // Deterministic buildRequest: caller supplies 16 entropy bytes in key_out.
    var key_out: [32]u8 = undefined;
    var i: usize = 0;
    while (i < 16) : (i += 1) key_out[i] = @intCast(u8, i);
    var hdr_out: [512]u8 = undefined;
    const n = ws.buildRequest(key_out[0..], hdr_out[0..]) catch @panic("buildRequest");
    const want_key: []const u8 = "AAECAwQFBgcICQoLDA0ODw==";
    ck(eqBytes(key_out[0..24], want_key), "buildRequest key base64");
    var want_hdr: []const u8 = "Upgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Key: AAECAwQFBgcICQoLDA0ODw==\r\nSec-WebSocket-Version: 13\r\n\r\n";
    ck(n == want_hdr.len, "buildRequest header length");
    ck(eqBytes(hdr_out[0..n], want_hdr), "buildRequest header bytes");

    var small_key: [23]u8 = undefined;
    var small_hdr: [512]u8 = undefined;
    var ots: bool = false;
    _ = ws.buildRequest(small_key[0..], small_hdr[0..]) catch |e| {
        ck(e == error.OutputTooSmall, "key OutputTooSmall");
        ots = true;
    };
    ck(ots, "key short failed");
    var full_key: [32]u8 = undefined;
    var full_key_before: [32]u8 = undefined;
    i = 0;
    while (i < 32) : (i += 1) {
        full_key[i] = @intCast(u8, (i * 7 + 3) & 255);
        full_key_before[i] = full_key[i];
    }
    var short_hdr: [16]u8 = undefined;
    ots = false;
    _ = ws.buildRequest(full_key[0..], short_hdr[0..]) catch |e| {
        ck(e == error.OutputTooSmall, "headers OutputTooSmall");
        ots = true;
    };
    ck(ots, "headers short failed");
    ck(eqBytes(full_key[0..32], full_key_before[0..32]), "headers short leaves key_out unchanged");

    var raw101: []const u8 = "HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: s3pPLMBiTxaQ9kYGzzhZRbK+xOo=\r\n\r\n";

    // Every two-way split offset of the 101 header block.
    var split: usize = 0;
    while (split <= raw101.len) : (split += 1) {
        ar = std.arena.init(arena_buf[0..]);
        var hp = http.headParserInit();
        var out: http.Response = undefined;
        var used: usize = 0;
        const st1 = http.headParserFeed(&hp, &ar, raw101[0..split], &out, &used) catch @panic("head split first");
        if (split < raw101.len) {
            ck(st1 == .need_more, "split first need_more");
            ck(used == split, "split first consumed");
            const st2 = http.headParserFeed(&hp, &ar, raw101[split..], &out, &used) catch @panic("head split second");
            ck(st2 == .done, "split second done");
            ck(used == raw101.len - split, "split second consumed");
        } else {
            ck(st1 == .done, "full split done");
            ck(used == raw101.len, "full split consumed");
        }
        checkParsed(&out, key_b64);
    }

    // Byte-wise incremental feeding.
    ar = std.arena.init(arena_buf[0..]);
    var hpb = http.headParserInit();
    var outb: http.Response = undefined;
    var usedb: usize = 0;
    var bi: usize = 0;
    while (bi < raw101.len) : (bi += 1) {
        var st: http.HeadFeedStatus = .need_more;
        st = http.headParserFeed(&hpb, &ar, raw101[bi .. bi + 1], &outb, &usedb) catch @panic("head byte");
        ck(usedb == 1, "byte consumed");
        if (bi + 1 < raw101.len) {
            ck(st == .need_more, "byte need_more");
        } else {
            ck(st == .done, "byte done");
        }
    }
    checkParsed(&outb, key_b64);

    // Trailing bytes after the header terminator are not consumed by HeadParser.
    var raw_with_extra: []const u8 = "HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: s3pPLMBiTxaQ9kYGzzhZRbK+xOo=\r\n\r\n\x81\x05hello";
    const head_len: usize = raw_with_extra.len - 7;
    ar = std.arena.init(arena_buf[0..]);
    var hpx = http.headParserInit();
    var outx: http.Response = undefined;
    var usedx: usize = 0;
    const stx = http.headParserFeed(&hpx, &ar, raw_with_extra, &outx, &usedx) catch @panic("head extra");
    ck(stx == .done, "extra done");
    ck(usedx == head_len, "extra consumed head only");
    checkParsed(&outx, key_b64);
    ck(raw_with_extra[usedx] == 0x81, "leftover frame byte");
    ck(raw_with_extra[usedx + 1] == 0x05, "leftover frame len");

    // Wrong Sec-WebSocket-Accept value still parses, verifyAccept rejects it.
    var raw_bad: []const u8 = "HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: AAAAAAAAAAAAAAAAAAAAAAAAAAA=\r\n\r\n";
    ar = std.arena.init(arena_buf[0..]);
    var hpb2 = http.headParserInit();
    var outbad: http.Response = undefined;
    var usedbad: usize = 0;
    const stbad = http.headParserFeed(&hpb2, &ar, raw_bad, &outbad, &usedbad) catch @panic("head bad");
    ck(stbad == .done, "bad accept head done");
    ck(!ws.verifyAccept(key_b64, headerValue(outbad.headers, "Sec-WebSocket-Accept")), "wrong header accept rejected");

    // Non-101 is parsed as-is; caller decides it is not a websocket upgrade.
    var raw200: []const u8 = "HTTP/1.1 200 OK\r\nContent-Length: 0\r\n\r\n";
    ar = std.arena.init(arena_buf[0..]);
    var hp200 = http.headParserInit();
    var out200: http.Response = undefined;
    var used200: usize = 0;
    const st200 = http.headParserFeed(&hp200, &ar, raw200, &out200, &used200) catch @panic("head 200");
    ck(st200 == .done, "200 head done");
    ck(out200.status == 200, "200 status");

    if (g_fail == 0) {
        std.io.write("ws handshake ok\n");
    } else {
        std.io.write("ws handshake FAIL\n");
    }
}
