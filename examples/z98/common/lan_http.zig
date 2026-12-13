// lan_http.zig — shared LAN HTTP token/query/state/error helpers for the Z98
// LAN apps (P5-P1 Task 27).
//
// Pure helpers only: the 22-character Base64url token alphabet and comparison,
// the `t=` query lookup, token entropy (Win32 CryptGenRandom with an xorshift
// fallback), token/counter state writers over std_state, and the HTTP error
// status/reason mapping. No listener, Conn, route, or file-streaming policy
// lives here; those stay app-local.
//
// tokenEqual is a fixed-length loop over the 22 expected bytes with a mismatch
// accumulator; it never exits early on the first unequal byte. queryToken
// returns the first `&`-separated pair starting with `t=` to the next `&`, else
// an empty slice. authorize is tokenEqual(token, queryToken(query)).
//
// State bodies are exact: `token=<tok>\n` and
// `token=<tok>\nup=<u32>\ndown=<u32>\n`, written through std_state (CRC +
// rollback). The writers return false on any write failure.
//
// Z98 subset only; free functions, no generics, strict @intCast, switch else.

const http1 = @import("std_http1.zig");
const net = @import("std_net.zig");
const state_mod = @import("std_state.zig");
const time = @import("std_time.zig");
const parse = @import("std_parse.zig");
const win32_shell = @import("std_win32_shell.zig");
const lan_http_pal = @import("lan_http_pal.zig");

pub const HEADER_CAP: usize = 8192;
pub const TOKEN_LEN: usize = 22;
pub const HEADER_TIMEOUT_MS: u32 = 10000;
pub const BODY_TIMEOUT_MS: u32 = 30000;
pub const TOTAL_TIMEOUT_MS: u32 = 600000;

const B64: []const u8 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_";

// win32 structures used only for entropy seeding. MEMORYSTATUS is eight DWORD
// values on 32-bit Windows; Point is the two-LONG POINT layout.
const Point = struct { x: i32, y: i32 };
const MemoryStatus = struct {
    dwLength: u32,
    dwMemoryLoad: u32,
    dwTotalPhys: u32,
    dwAvailPhys: u32,
    dwTotalPageFile: u32,
    dwAvailPageFile: u32,
    dwTotalVirtual: u32,
    dwAvailVirtual: u32,
};

pub extern "stdcall" fn GetCurrentProcessId() u32;
pub extern "stdcall" fn GlobalMemoryStatus(lpBuffer: *void) void;

fn appendStr(dst: []u8, at: *usize, s: []const u8) bool {
    if (at.* + s.len > dst.len) return false;
    var i: usize = 0;
    while (i < s.len) : (i += 1) dst[at.* + i] = s[i];
    at.* += s.len;
    return true;
}

fn appendByte(dst: []u8, at: *usize, c: u8) bool {
    if (at.* >= dst.len) return false;
    dst[at.*] = c;
    at.* += 1;
    return true;
}

pub fn validToken(s: []const u8) bool {
    if (s.len != TOKEN_LEN) return false;
    var i: usize = 0;
    while (i < s.len) : (i += 1) {
        const c = s[i];
        var ok = false;
        if (c >= 'A' and c <= 'Z') ok = true;
        if (c >= 'a' and c <= 'z') ok = true;
        if (c >= '0' and c <= '9') ok = true;
        if (c == '-' or c == '_') ok = true;
        if (!ok) return false;
    }
    return true;
}

pub fn queryToken(query: []const u8) []const u8 {
    var start: usize = 0;
    while (start <= query.len) {
        var end = start;
        while (end < query.len and query[end] != '&') : (end += 1) {}
        const pair = query[start..end];
        if (pair.len >= 2 and pair[0] == 't' and pair[1] == '=') {
            return pair[2..];
        }
        if (end == query.len) break;
        start = end + 1;
    }
    return query[0..0];
}

pub fn tokenEqual(expected: []const u8, got: []const u8) bool {
    var diff: u32 = 0;
    if (expected.len != got.len) diff = 1;
    var i: usize = 0;
    while (i < expected.len) : (i += 1) {
        var g: u8 = 0;
        if (i < got.len) g = got[i];
        diff |= @intCast(u32, expected[i] ^ g);
    }
    return diff == 0;
}

pub fn authorize(query: []const u8, token: []const u8) bool {
    return tokenEqual(token, queryToken(query));
}

pub fn b64url16(in: []const u8, out: []u8) usize {
    var i: usize = 0;
    var o: usize = 0;
    while (i + 3 <= in.len) : (i += 3) {
        const b0 = in[i];
        const b1 = in[i + 1];
        const b2 = in[i + 2];
        out[o] = B64[b0 >> 2];
        out[o + 1] = B64[((b0 & 3) << 4) | (b1 >> 4)];
        out[o + 2] = B64[((b1 & 15) << 2) | (b2 >> 6)];
        out[o + 3] = B64[b2 & 63];
        o += 4;
    }
    if (i < in.len) {
        const b0 = in[i];
        var b1: u8 = 0;
        if (i + 1 < in.len) b1 = in[i + 1];
        out[o] = B64[b0 >> 2];
        out[o + 1] = B64[((b0 & 3) << 4) | (b1 >> 4)];
        o += 2;
    }
    return o;
}

fn xsNext(x: *u64) u64 {
    var v = x.*;
    v ^= v >> 12;
    v ^= v *% @intCast(u64, 0x2000000);
    v ^= v >> 27;
    x.* = v;
    return v *% @intCast(u64, 2685821657736338717);
}

fn fallbackSeed() u64 {
    var s: u64 = time.highRes();
    s ^= @intCast(u64, time.ticksMs()) << 32;
    if (@isWindows()) {
        s ^= @intCast(u64, GetCurrentProcessId()) *% @intCast(u64, 0x9E3779B97F4A7C15);
        var pt = Point{ .x = 0, .y = 0 };
        if (win32_shell.GetCursorPos(@ptrCast(*void, &pt)) != 0) {
            s ^= @intCast(u64, @bitCast(u32, pt.x)) << 17;
            s ^= @intCast(u64, @bitCast(u32, pt.y)) << 41;
        }
        var ms: MemoryStatus = undefined;
        GlobalMemoryStatus(@ptrCast(*void, &ms));
        s ^= @intCast(u64, ms.dwTotalPhys) << 7;
        s ^= @intCast(u64, ms.dwAvailPhys) << 31;
    }
    if (s == 0) s = @intCast(u64, 0x9E3779B97F4A7C15);
    return s;
}

fn xorshiftFill(buf: []u8) void {
    var x = fallbackSeed();
    var i: usize = 0;
    while (i < buf.len) : (i += 1) {
        const v = xsNext(&x);
        buf[i] = @intCast(u8, v & @intCast(u64, 0xFF));
    }
}

fn fillRandom(buf: []u8) void {
    if (lan_http_pal.cryptRandom(buf)) return;
    xorshiftFill(buf);
}

pub fn makeToken(out: *[TOKEN_LEN]u8) void {
    var raw: [16]u8 = undefined;
    fillRandom(raw[0..]);
    _ = b64url16(raw[0..], out[0..]);
}

pub fn writeTokenState(path: []const u8, token: []const u8) bool {
    var body: [64]u8 = undefined;
    var p: usize = 0;
    if (!appendStr(body[0..], &p, "token=")) return false;
    if (!appendStr(body[0..], &p, token)) return false;
    if (!appendByte(body[0..], &p, '\n')) return false;
    state_mod.writeTextState(path, body[0..p]) catch return false;
    return true;
}

pub fn writeTokenCountersState(path: []const u8, token: []const u8, up: u32, down: u32) bool {
    var body: [192]u8 = undefined;
    var p: usize = 0;
    if (!appendStr(body[0..], &p, "token=")) return false;
    if (!appendStr(body[0..], &p, token)) return false;
    if (!appendByte(body[0..], &p, '\n')) return false;
    if (!appendStr(body[0..], &p, "up=")) return false;
    var nb: [24]u8 = undefined;
    if (!appendStr(body[0..], &p, parse.utoa64(nb[0..], @intCast(u64, up)))) return false;
    if (!appendByte(body[0..], &p, '\n')) return false;
    if (!appendStr(body[0..], &p, "down=")) return false;
    if (!appendStr(body[0..], &p, parse.utoa64(nb[0..], @intCast(u64, down)))) return false;
    if (!appendByte(body[0..], &p, '\n')) return false;
    state_mod.writeTextState(path, body[0..p]) catch return false;
    return true;
}

pub fn statusForHttpError(err: http1.HttpError) u16 {
    if (err == error.HeaderTooLarge) return 431;
    if (err == error.UnsupportedMethod) return 405;
    if (err == error.UnsupportedVersion) return 505;
    if (err == error.LengthRequired) return 411;
    if (err == error.UnsupportedTransferEncoding) return 501;
    if (err == error.ExpectationFailed) return 417;
    return 400;
}

pub fn reasonForStatus(code: u16) []const u8 {
    if (code == 431) return "Request Header Fields Too Large";
    if (code == 405) return "Method Not Allowed";
    if (code == 505) return "HTTP Version Not Supported";
    if (code == 411) return "Length Required";
    if (code == 501) return "Not Implemented";
    if (code == 417) return "Expectation Failed";
    return "Bad Request";
}

pub const Drain = enum { done, would_block, failed };

pub fn resetW(c: *http1.Conn, fd: net.Socket, resp_buf: []u8) void {
    c.* = http1.connSocket(fd, resp_buf);
}

pub fn drain(c: *http1.Conn) Drain {
    while (c.sent < c.used) {
        http1.flush(c) catch |err| {
            if (err == error.WouldBlock) return Drain.would_block;
            return Drain.failed;
        };
    }
    return Drain.done;
}

pub fn writeHead(c: *http1.Conn, code: u16, reason: []const u8, ctype: []const u8, length: u64) bool {
    http1.writeStatus(c, code, reason) catch return false;
    http1.writeHeader(c, "Content-Type", ctype) catch return false;
    var nb: [24]u8 = undefined;
    http1.writeHeader(c, "Content-Length", parse.utoa64(nb[0..], length)) catch return false;
    http1.writeHeader(c, "Connection", "close") catch return false;
    http1.endHeaders(c) catch return false;
    return true;
}

pub const Pump = enum { more, done, failed };

pub fn pumpBuffered(c: *http1.Conn, body: []const u8, sent: *usize, headers_done: *bool) Pump {
    if (!headers_done.*) {
        switch (drain(c)) {
            .done => headers_done.* = true,
            .would_block => return Pump.more,
            else => return Pump.failed,
        }
    }
    while (sent.* < body.len) {
        switch (drain(c)) {
            .done => {},
            .would_block => return Pump.more,
            else => return Pump.failed,
        }
        var n = body.len - sent.*;
        if (n > c.out.len) n = c.out.len;
        http1.writeBody(c, body[sent.* .. sent.* + n]) catch |err| {
            if (err == error.WouldBlock) return Pump.more;
            return Pump.failed;
        };
        sent.* += n;
    }
    switch (drain(c)) {
        .done => return Pump.done,
        .would_block => return Pump.more,
        else => return Pump.failed,
    }
}

pub fn errorBody(reason: []const u8, out: []u8) []const u8 {
    var n: usize = reason.len;
    if (n > out.len) n = out.len;
    var i: usize = 0;
    while (i < n) : (i += 1) out[i] = reason[i];
    if (n < out.len) {
        out[n] = '\n';
        n += 1;
    }
    return out[0..n];
}
