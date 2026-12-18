// std_http.zig — Z98 std lib: minimal HTTP/1.1 client (design spec §4.3).
//
// HTTP/1.1, no TLS. DEFERRED: chunked transfer-encoding and keep-alive are not
// implemented; requires Content-Length or a close-delimited body.
//
// Surface: parseUrl / percentEncode / parseResponse (pure) / get (network).
// parseResponse is the pure seam the fixtures drive; get is proven end-to-end
// in M2 against mock_tracker. Caps: header block 8 KB, body 1 MB.
// Z98: free functions only, no generics, strict @intCast, switch needs else.

const std = @import("std");
const std_base64 = @import("std_base64.zig");
@cInclude("<net_prelude.h>");

pub const Url = struct { host: []const u8, port: u16, path: []const u8, query: []const u8 };
pub const Header = struct { name: []const u8, value: []const u8 };
pub const Response = struct { status: u16, headers: []Header, body: []u8 };

pub const HttpError = error{
    BadUrl,
    DnsFailed,
    ConnectFailed,
    Timeout,
    BadResponse,
    // Additive (Task 3 fix round 1): CR/LF/NUL in a caller-supplied POST
    // Content-Type/Accept value. GET paths never produce it.
    BadHeader,
    TooLarge,
    OutOfMemory,
    // Additive (Task 15): a redirect policy/encoding failure that must not be
    // retried (disallowed host, HTTPS downgrade, hop/loop limit, missing or
    // ambiguous Location, or a replay reset failure).
    RedirectDenied,
};

const MAX_HEADER_BLOCK: usize = 8192;
const MAX_BODY_BYTES: usize = 1048576;
const MAX_USIZE: usize = ~@intCast(usize, 0);

const DEFAULT_PORT: u16 = 80;

// --- small byte helpers ------------------------------------------------------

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

// Index of `needle` in `hay` at/after `from`, or hay.len when absent.
fn findFrom(hay: []const u8, needle: []const u8, from: usize) usize {
    if (needle.len == 0) return from;
    if (from > hay.len) return hay.len;
    var i: usize = from;
    while (i + needle.len <= hay.len) : (i += 1) {
        var j: usize = 0;
        while (j < needle.len) : (j += 1) {
            if (hay[i + j] != needle[j]) break;
        }
        if (j == needle.len) return i;
    }
    return hay.len;
}

fn containsIgnoreCase(hay: []const u8, needle: []const u8) bool {
    if (needle.len == 0) return true;
    if (needle.len > hay.len) return false;
    var i: usize = 0;
    while (i + needle.len <= hay.len) : (i += 1) {
        var j: usize = 0;
        while (j < needle.len) : (j += 1) {
            if (lowerByte(hay[i + j]) != lowerByte(needle[j])) break;
        }
        if (j == needle.len) return true;
    }
    return false;
}

fn isDigit(c: u8) bool {
    return c >= '0' and c <= '9';
}

fn trimSpaces(s: []const u8) []const u8 {
    var a: usize = 0;
    while (a < s.len and (s[a] == ' ' or s[a] == '\t')) : (a += 1) {}
    var b: usize = s.len;
    while (b > a and (s[b - 1] == ' ' or s[b - 1] == '\t')) : (b -= 1) {}
    return s[a..b];
}

fn hexUpper(nib: u8) u8 {
    if (nib < 10) return nib + @intCast(u8, 48);
    return nib - @intCast(u8, 10) + @intCast(u8, 65);
}

fn isUnreserved(c: u8) bool {
    if (c >= 'A' and c <= 'Z') return true;
    if (c >= 'a' and c <= 'z') return true;
    if (c >= '0' and c <= '9') return true;
    if (c == '.' or c == '_' or c == '~' or c == '-') return true;
    return false;
}

// --- arena helpers -----------------------------------------------------------

fn allocHeaders(ar: *std.arena.Arena, n: usize) HttpError![]Header {
    const p = std.arena.alloc(ar, n * @sizeOf(Header)) catch return error.OutOfMemory;
    return @ptrCast([*]Header, p)[0..n];
}

fn allocBytes(ar: *std.arena.Arena, n: usize) HttpError![]u8 {
    const p = std.arena.alloc(ar, n) catch return error.OutOfMemory;
    return p[0..n];
}

fn copyBytes(dst: []u8, src: []const u8) void {
    var i: usize = 0;
    while (i < src.len) : (i += 1) {
        dst[i] = src[i];
    }
}

fn copySlice(ar: *std.arena.Arena, s: []const u8) HttpError![]u8 {
    const p = try allocBytes(ar, s.len);
    copyBytes(p, s);
    return p;
}

fn zeroBytes(dst: []u8) void {
    var i: usize = 0;
    while (i < dst.len) : (i += 1) dst[i] = 0;
}

// --- P5M5 W0: Basic auth + success status -----------------------------------

pub fn basicAuthValue(ar: *std.arena.Arena, user: []const u8, password: []const u8) HttpError![]u8 {
    if (user.len >= 4294967295) return error.OutOfMemory;
    const remain: usize = 4294967295 - user.len - 1;
    if (password.len > remain) return error.OutOfMemory;
    const total = user.len + 1 + password.len;
    const pair = try allocBytes(ar, total);
    var i: usize = 0;
    while (i < user.len) : (i += 1) pair[i] = user[i];
    pair[user.len] = ':';
    var j: usize = 0;
    while (j < password.len) : (j += 1) pair[user.len + 1 + j] = password[j];
    const b64 = std_base64.encode(ar, pair) catch {
        zeroBytes(pair);
        return error.OutOfMemory;
    };
    const out = allocBytes(ar, 6 + b64.len) catch {
        zeroBytes(pair);
        zeroBytes(b64);
        return error.OutOfMemory;
    };
    out[0] = 'B';
    out[1] = 'a';
    out[2] = 's';
    out[3] = 'i';
    out[4] = 'c';
    out[5] = ' ';
    var k: usize = 0;
    while (k < b64.len) : (k += 1) out[6 + k] = b64[k];
    zeroBytes(pair);
    zeroBytes(b64);
    return out;
}

pub fn isSuccessStatus(status: u16) bool {
    return status >= 200 and status <= 299;
}

// --- parseUrl ----------------------------------------------------------------

fn parsePort(s: []const u8) HttpError!u16 {
    if (s.len == 0) return error.BadUrl;
    var v: u32 = 0;
    var i: usize = 0;
    while (i < s.len) : (i += 1) {
        if (!isDigit(s[i])) return error.BadUrl;
        v = v * @intCast(u32, 10) + @intCast(u32, s[i] - 48);
        if (v > @intCast(u32, 65535)) return error.BadUrl;
    }
    return @intCast(u16, v);
}

fn parseAuthorityUrl(url: []const u8, sep: usize, default_port: u16) HttpError!Url {
    const auth_start = sep + 3;
    var auth_end: usize = auth_start;
    while (auth_end < url.len and url[auth_end] != '/' and url[auth_end] != '?') : (auth_end += 1) {}
    if (auth_end == auth_start) return error.BadUrl;

    const authority = url[auth_start..auth_end];
    var host: []const u8 = authority;
    var port: u16 = default_port;
    const colon = findFrom(authority, ":", 0);
    if (colon < authority.len) {
        host = authority[0..colon];
        port = try parsePort(authority[colon + 1 ..]);
    }
    if (host.len == 0) return error.BadUrl;

    var path: []const u8 = "/";
    var query: []const u8 = "";
    if (auth_end < url.len) {
        if (url[auth_end] == '/') {
            const qs = findFrom(url, "?", auth_end);
            if (qs < url.len) {
                path = url[auth_end..qs];
                query = url[qs + 1 ..];
            } else {
                path = url[auth_end..];
            }
        } else {
            query = url[auth_end + 1 ..];
        }
    }
    return Url{ .host = host, .port = port, .path = path, .query = query };
}

pub fn parseUrl(url: []const u8) HttpError!Url {
    const sep = findFrom(url, "://", 0);
    if (sep >= url.len) return error.BadUrl;
    if (!eqBytes(url[0..sep], "http")) return error.BadUrl;
    return parseAuthorityUrl(url, sep, DEFAULT_PORT);
}

fn parseTransportUrl(url: []const u8) HttpError!Url {
    const sep = findFrom(url, "://", 0);
    if (sep >= url.len) return error.BadUrl;
    const scheme = url[0..sep];
    if (eqBytes(scheme, "https")) return parseAuthorityUrl(url, sep, 443);
    if (eqBytes(scheme, "http")) return parseAuthorityUrl(url, sep, DEFAULT_PORT);
    return error.BadUrl;
}

// --- percentEncode -----------------------------------------------------------

pub fn percentEncode(arena: *std.arena.Arena, bytes: []const u8) HttpError![]u8 {
    if (bytes.len > MAX_USIZE / 3) return error.OutOfMemory;
    const cap = bytes.len * 3;
    const out = std.arena.alloc(arena, cap) catch return error.OutOfMemory;
    var n: usize = 0;
    var i: usize = 0;
    while (i < bytes.len) : (i += 1) {
        const c = bytes[i];
        if (isUnreserved(c)) {
            out[n] = c;
            n += 1;
        } else {
            out[n] = '%';
            out[n + 1] = hexUpper(@intCast(u8, c >> 4));
            out[n + 2] = hexUpper(c & @intCast(u8, 15));
            n += 3;
        }
    }
    return out[0..n];
}

// --- parseResponse (pure) ----------------------------------------------------

fn parseStatus(line: []const u8) HttpError!u16 {
    if (line.len < 5) return error.BadResponse;
    if (line[0] != 'H' or line[1] != 'T' or line[2] != 'T' or line[3] != 'P' or line[4] != '/') {
        return error.BadResponse;
    }
    const sp = findFrom(line, " ", 0);
    if (sp >= line.len) return error.BadResponse;
    if (sp + 3 >= line.len) return error.BadResponse;
    const d0 = line[sp + 1];
    const d1 = line[sp + 2];
    const d2 = line[sp + 3];
    if (!isDigit(d0) or !isDigit(d1) or !isDigit(d2)) return error.BadResponse;
    const v: u32 = @intCast(u32, d0 - 48) * @intCast(u32, 100) + @intCast(u32, d1 - 48) * @intCast(u32, 10) + @intCast(u32, d2 - 48);
    return @intCast(u16, v);
}

fn parseSize(s: []const u8) HttpError!usize {
    if (s.len == 0) return error.BadResponse;
    var v: usize = 0;
    var i: usize = 0;
    while (i < s.len) : (i += 1) {
        if (!isDigit(s[i])) return error.BadResponse;
        v = v * @intCast(usize, 10) + @intCast(usize, s[i] - 48);
        if (v > MAX_BODY_BYTES) return error.TooLarge;
    }
    return v;
}

pub fn parseResponse(arena: *std.arena.Arena, raw: []const u8) HttpError!Response {
    const sep = findFrom(raw, "\r\n\r\n", 0);
    if (sep >= raw.len) return error.BadResponse;
    const head_end = sep + 2;
    if (head_end > MAX_HEADER_BLOCK) return error.TooLarge;
    const head = raw[0..head_end];
    const body_off = sep + 4;

    const line_end = findFrom(head, "\r\n", 0);
    if (line_end >= head.len) return error.BadResponse;
    const status = try parseStatus(head[0..line_end]);

    var count: usize = 0;
    var pos: usize = line_end + 2;
    while (pos < head.len) {
        const le = findFrom(head, "\r\n", pos);
        if (le >= head.len) return error.BadResponse;
        count += 1;
        pos = le + 2;
    }

    const hdrs = try allocHeaders(arena, count);
    var have_cl: bool = false;
    var clen: usize = 0;
    var idx: usize = 0;
    pos = line_end + 2;
    while (pos < head.len) {
        const le = findFrom(head, "\r\n", pos);
        const line = head[pos..le];
        const colon = findFrom(line, ":", 0);
        if (colon >= line.len) return error.BadResponse;
        const name = line[0..colon];
        const value = trimSpaces(line[colon + 1 ..]);
        hdrs[idx] = Header{ .name = name, .value = value };
        idx += 1;
        if (eqIgnoreCase(name, "content-length")) {
            have_cl = true;
            clen = try parseSize(value);
        } else if (eqIgnoreCase(name, "transfer-encoding")) {
            if (containsIgnoreCase(value, "chunked")) return error.BadResponse;
        }
        pos = le + 2;
    }

    var body: []u8 = undefined;
    if (have_cl) {
        if (body_off + clen > raw.len) return error.BadResponse;
        body = try allocBytes(arena, clen);
        copyBytes(body, raw[body_off .. body_off + clen]);
    } else {
        const blen = raw.len - body_off;
        if (blen > MAX_BODY_BYTES) return error.TooLarge;
        body = try allocBytes(arena, blen);
        copyBytes(body, raw[body_off..]);
    }
    return Response{ .status = status, .headers = hdrs, .body = body };
}

// --- transport vtable + httpGetOver -----------------------------------------

pub const CloseStatus = enum(u8) { closed, pending };

pub const HttpTransport = struct {
    state: *void,
    read_fn: fn (*void, []u8) !usize,
    write_fn: fn (*void, []const u8) !usize,
    close_fn: fn (*void, bool) CloseStatus,
};

// Opt-in readiness seam for `httpRequestBodyContinueOver`. The module calls
// `wait_fn(ctx, remaining_ms)` before every transport read, where
// `remaining_ms` is recomputed from the caller's `timeout_ms`. A false return
// (or an expired deadline) fails closed with `error.Timeout` before the read.
pub const ContinueWait = struct {
    ctx: *void,
    wait_fn: fn (*void, u32) bool,
};

// Streaming response body destination. The caller owns `state`; the module
// calls `write_fn` with bounded body slices (never more than the fixed stream
// buffer) until the response body is exhausted.
pub const ResponseSink = struct {
    state: *void,
    write_fn: fn (*void, []const u8) HttpError!void,
};

// Streaming request body source. `read_fn` fills `dst` with up to dst.len body
// bytes and returns 0 at the declared end (a short read before `body_len` is
// BadResponse). Used by callers that do not want to materialize a large POST
// body in the arena (the git want list).
pub const RequestSource = struct {
    state: *void,
    read_fn: fn (*void, []u8) HttpError!usize,
};

const Conn = struct {
    t: *HttpTransport,
    buf: [4096]u8,
    pos: usize,
    len: usize,
    eof: bool,
    wait: ?*const ContinueWait,
    wait_start_ms: u32,
    wait_timeout_ms: u32,
};

fn waitRemainingMs(c: *Conn) u32 {
    const elapsed = std.time.ticksMs() -% c.wait_start_ms;
    if (elapsed >= c.wait_timeout_ms) return 0;
    return c.wait_timeout_ms - elapsed;
}

fn connFill(c: *Conn) !bool {
    if (c.pos < c.len) return true;
    c.pos = 0;
    c.len = 0;
    if (c.wait) |w| {
        const remaining = waitRemainingMs(c);
        if (remaining == 0) return error.Timeout;
        if (!w.wait_fn(w.ctx, remaining)) return error.Timeout;
    }
    const n = try c.t.read_fn(c.t.state, c.buf[0..]);
    if (n == 0) {
        c.eof = true;
        return false;
    }
    c.len = n;
    return true;
}

fn connReadSome(c: *Conn, dst: []u8) !usize {
    if (dst.len == 0) return 0;
    if (!try connFill(c)) return 0;
    var n = c.len - c.pos;
    if (n > dst.len) n = dst.len;
    var i: usize = 0;
    while (i < n) : (i += 1) dst[i] = c.buf[c.pos + i];
    c.pos += n;
    return n;
}

fn connReadExact(c: *Conn, dst: []u8) !void {
    var got: usize = 0;
    while (got < dst.len) {
        const n = try connReadSome(c, dst[got..]);
        if (n == 0) return error.BadResponse;
        got += n;
    }
}

fn connReadByte(c: *Conn, out: *u8) !bool {
    if (!try connFill(c)) return false;
    out.* = c.buf[c.pos];
    c.pos += 1;
    return true;
}

fn connReadLine(c: *Conn, line: []u8) !usize {
    var n: usize = 0;
    while (true) {
        var b: u8 = 0;
        if (!try connReadByte(c, &b)) {
            if (n == 0) return error.BadResponse;
            return error.BadResponse;
        }
        if (b == '\n') {
            if (n > 0 and line[n - 1] == '\r') n -= 1;
            return n;
        }
        if (n >= line.len) return error.TooLarge;
        line[n] = b;
        n += 1;
    }
    return error.BadResponse;
}

fn isHex(c: u8) bool {
    if (c >= '0' and c <= '9') return true;
    if (c >= 'a' and c <= 'f') return true;
    if (c >= 'A' and c <= 'F') return true;
    return false;
}

fn hexVal(c: u8) usize {
    if (c >= '0' and c <= '9') return @intCast(usize, c - 48);
    if (c >= 'a' and c <= 'f') return @intCast(usize, c - 87);
    return @intCast(usize, c - 55);
}

fn parseChunkSize(s: []const u8) HttpError!usize {
    var v: usize = 0;
    var any: bool = false;
    var i: usize = 0;
    while (i < s.len and s[i] != ';') : (i += 1) {
        if (!isHex(s[i])) return error.BadResponse;
        any = true;
        v = v * @intCast(usize, 16) + hexVal(s[i]);
        if (v > MAX_BODY_BYTES) return error.TooLarge;
    }
    if (!any) return error.BadResponse;
    return v;
}

fn readTrailers(c: *Conn) !void {
    var line: [1024]u8 = undefined;
    var count: usize = 0;
    while (count < 64) : (count += 1) {
        const n = try connReadLine(c, line[0..]);
        if (n == 0) return;
    }
    return error.TooLarge;
}

fn readChunked(c: *Conn, body: *std.buf.Buf) !void {
    while (true) {
        var line: [64]u8 = undefined;
        const n = try connReadLine(c, line[0..]);
        const sz = try parseChunkSize(line[0..n]);
        if (sz == 0) {
            try readTrailers(c);
            return;
        }
        if (body.len + sz > MAX_BODY_BYTES) return error.TooLarge;
        try std.buf.reserve(body, sz);
        var got: usize = 0;
        while (got < sz) {
            const part = try connReadSome(c, body.data[body.len + got .. body.len + sz]);
            if (part == 0) return error.BadResponse;
            got += part;
        }
        body.len += sz;
        var crlf: [2]u8 = undefined;
        try connReadExact(c, crlf[0..]);
        if (crlf[0] != '\r' or crlf[1] != '\n') return error.BadResponse;
    }
}

fn transportWriteAll(t: *HttpTransport, data: []const u8) !void {
    var sent: usize = 0;
    while (sent < data.len) {
        const n = try t.write_fn(t.state, data[sent..]);
        if (n == 0) return error.ConnectFailed;
        sent += n;
    }
}

fn appendHead(head: []u8, head_len: *usize, line: []const u8) HttpError!void {
    if (head_len.* + line.len + 2 > head.len) return error.TooLarge;
    copyBytes(head[head_len.* .. head_len.* + line.len], line);
    head_len.* += line.len;
    head[head_len.*] = '\r';
    head[head_len.* + 1] = '\n';
    head_len.* += 2;
}

// --- POST request/response helpers ------------------------------------------

// Fixed transport streaming buffer (P5M5 W0: 32 KB, was 1 MiB).
const STREAM_BUF_BYTES: usize = 32768;
const STREAM_MAX_BYTES: u64 = 0xFFFFFFFF;

fn hasHeaderInjection(s: []const u8) bool {
    var i: usize = 0;
    while (i < s.len) : (i += 1) {
        const c = s[i];
        if (c == '\r' or c == '\n' or c == 0) return true;
    }
    return false;
}

fn validatePostHeaders(content_type: []const u8, accept: []const u8) HttpError!void {
    if (hasHeaderInjection(content_type)) return error.BadHeader;
    if (hasHeaderInjection(accept)) return error.BadHeader;
    return;
}

fn appendUsize(b: *std.buf.Buf, v0: usize) HttpError!void {
    var tmp: [20]u8 = undefined;
    var n: usize = 0;
    var v: usize = v0;
    if (v == 0) {
        tmp[0] = '0';
        n = 1;
    }
    while (v > 0) : (v = v / 10) {
        tmp[n] = @intCast(u8, v % 10 + 48);
        n += 1;
    }
    var i: usize = 0;
    while (i < n) : (i += 1) {
        try std.buf.appendByte(b, tmp[n - 1 - i]);
    }
}

fn parseSizeStream(s: []const u8) HttpError!usize {
    if (s.len == 0) return error.BadResponse;
    var v: u64 = 0;
    var i: usize = 0;
    while (i < s.len) : (i += 1) {
        if (!isDigit(s[i])) return error.BadResponse;
        const d: u64 = @intCast(u64, s[i] - 48);
        if (v > (STREAM_MAX_BYTES - d) / 10) return error.TooLarge;
        v = v * 10 + d;
    }
    return @intCast(usize, v);
}

fn parseChunkSizeStream(s: []const u8) HttpError!usize {
    var v: u64 = 0;
    var any: bool = false;
    var i: usize = 0;
    while (i < s.len and s[i] != ';') : (i += 1) {
        if (!isHex(s[i])) return error.BadResponse;
        any = true;
        const d: u64 = @intCast(u64, hexVal(s[i]));
        if (v > (STREAM_MAX_BYTES - d) / 16) return error.TooLarge;
        v = v * 16 + d;
    }
    if (!any) return error.BadResponse;
    return @intCast(usize, v);
}

fn buildPostHead(arena: *std.arena.Arena, url: []const u8, body_len: usize, content_type: []const u8, accept: []const u8) HttpError!std.buf.Buf {
    const u = try parseTransportUrl(url);
    const scheme_sep = findFrom(url, "://", 0);
    var default_port: u16 = DEFAULT_PORT;
    if (scheme_sep < url.len and eqBytes(url[0..scheme_sep], "https")) default_port = 443;

    var req = std.buf.init(arena);
    try std.buf.append(&req, "POST ");
    try std.buf.append(&req, u.path);
    if (u.query.len > 0) {
        try std.buf.appendByte(&req, '?');
        try std.buf.append(&req, u.query);
    }
    try std.buf.append(&req, " HTTP/1.1\r\nHost: ");
    try std.buf.append(&req, u.host);
    if (u.port != default_port) {
        try std.buf.appendByte(&req, ':');
        try appendU16(&req, u.port);
    }
    try std.buf.append(&req, "\r\nConnection: close\r\n");
    if (content_type.len > 0) {
        try std.buf.append(&req, "Content-Type: ");
        try std.buf.append(&req, content_type);
        try std.buf.append(&req, "\r\n");
    }
    if (accept.len > 0) {
        try std.buf.append(&req, "Accept: ");
        try std.buf.append(&req, accept);
        try std.buf.append(&req, "\r\n");
    }
    try std.buf.append(&req, "Content-Length: ");
    try appendUsize(&req, body_len);
    try std.buf.append(&req, "\r\n\r\n");
    return req;
}

const RespHead = struct {
    status: u16,
    headers: []Header,
    have_cl: bool,
    have_chunked: bool,
    clen: usize,
};

fn readResponseHeadOne(arena: *std.arena.Arena, c: *Conn, streaming: bool) !RespHead {
    var line: [MAX_HEADER_BLOCK]u8 = undefined;
    var head: [MAX_HEADER_BLOCK]u8 = undefined;
    var head_len: usize = 0;

    const status_len = try connReadLine(c, line[0..]);
    try appendHead(head[0..], &head_len, line[0..status_len]);
    while (true) {
        const n = try connReadLine(c, line[0..]);
        if (n == 0) break;
        try appendHead(head[0..], &head_len, line[0..n]);
    }
    try appendHead(head[0..], &head_len, line[0..0]);

    const durable = try allocBytes(arena, head_len);
    copyBytes(durable, head[0..head_len]);

    const first_end = findFrom(durable, "\r\n", 0);
    if (first_end >= durable.len) return error.BadResponse;
    const status = try parseStatus(durable[0..first_end]);

    var count: usize = 0;
    var pos: usize = first_end + 2;
    while (true) {
        const le = findFrom(durable, "\r\n", pos);
        if (le >= durable.len) return error.BadResponse;
        if (le == pos) break;
        count += 1;
        pos = le + 2;
    }

    const hdrs = try allocHeaders(arena, count);
    var have_cl: bool = false;
    var have_chunked: bool = false;
    var clen: usize = 0;
    var idx: usize = 0;
    pos = first_end + 2;
    while (true) {
        const le = findFrom(durable, "\r\n", pos);
        if (le >= durable.len) return error.BadResponse;
        if (le == pos) break;
        const hline = durable[pos..le];
        const colon = findFrom(hline, ":", 0);
        if (colon >= hline.len) return error.BadResponse;
        const name = hline[0..colon];
        const value = trimSpaces(hline[colon + 1 ..]);
        hdrs[idx] = Header{ .name = name, .value = value };
        idx += 1;
        if (eqIgnoreCase(name, "content-length")) {
            have_cl = true;
            if (streaming) {
                clen = try parseSizeStream(value);
            } else {
                clen = try parseSize(value);
            }
        } else if (eqIgnoreCase(name, "transfer-encoding")) {
            if (containsIgnoreCase(value, "chunked")) {
                have_chunked = true;
            } else if (!containsIgnoreCase(value, "identity")) {
                return error.BadResponse;
            }
        }
        pos = le + 2;
    }

    return RespHead{ .status = status, .headers = hdrs, .have_cl = have_cl, .have_chunked = have_chunked, .clen = clen };
}

fn readResponseHeadOver(arena: *std.arena.Arena, c: *Conn, streaming: bool) !RespHead {
    while (true) {
        const ph = try readResponseHeadOne(arena, c, streaming);
        // Interim 1xx responses (e.g. `100 Continue`) are not the final
        // response: discard the head and read the next one.
        if (ph.status >= 100 and ph.status < 200) continue;
        return ph;
    }
    return error.BadResponse;
}

const StreamBuf = struct {
    buf: []u8,
    len: usize,
    sink: *ResponseSink,
};

fn streamFlush(s: *StreamBuf) HttpError!void {
    if (s.len == 0) return;
    try s.sink.write_fn(s.sink.state, s.buf[0..s.len]);
    s.len = 0;
}

fn streamReadN(c: *Conn, s: *StreamBuf, total: usize) HttpError!void {
    var got: usize = 0;
    while (got < total) {
        if (s.len == s.buf.len) try streamFlush(s);
        var room: usize = s.buf.len - s.len;
        var want: usize = total - got;
        if (want > room) want = room;
        const n = try connReadSome(c, s.buf[s.len .. s.len + want]);
        if (n == 0) {
            try streamFlush(s);
            return error.BadResponse;
        }

        s.len += n;
        got += n;
    }
}

fn readChunkedStream(c: *Conn, s: *StreamBuf) HttpError!void {
    while (true) {
        var line: [64]u8 = undefined;
        const n = try connReadLine(c, line[0..]);
        const sz = try parseChunkSizeStream(line[0..n]);
        if (sz == 0) {
            try readTrailers(c);
            try streamFlush(s);
            return;
        }
        try streamReadN(c, s, sz);
        var crlf: [2]u8 = undefined;
        try connReadExact(c, crlf[0..]);
        if (crlf[0] != '\r' or crlf[1] != '\n') return error.BadResponse;
    }
}

fn readCloseDelimitedStream(c: *Conn, s: *StreamBuf) HttpError!void {
    while (true) {
        if (s.len == s.buf.len) try streamFlush(s);
        const n = try connReadSome(c, s.buf[s.len..]);
        if (n == 0) break;
        s.len += n;
    }
    try streamFlush(s);
}

// POST over any caller-supplied transport. Mirrors `httpGetOver`: same URL
// parsing, `Connection: close`, identity + chunked response bodies, and the
// 1 MiB whole-body cap. Empty content_type/accept omit those headers.
pub fn httpPostOver(arena: *std.arena.Arena, t: *HttpTransport, url: []const u8, body: []const u8, content_type: []const u8, accept: []const u8, out: *Response) !void {
    defer _ = t.close_fn(t.state, false);
    try validatePostHeaders(content_type, accept);
    const req = try buildPostHead(arena, url, body.len, content_type, accept);
    try transportWriteAll(t, std.buf.slice(&req));
    if (body.len > 0) try transportWriteAll(t, body);

    var c = Conn{ .t = t, .buf = undefined, .pos = 0, .len = 0, .eof = false, .wait = null, .wait_start_ms = 0, .wait_timeout_ms = 0 };
    const ph = try readResponseHeadOver(arena, &c, false);

    var resp_body = std.buf.init(arena);
    if (ph.have_chunked) {
        try readChunked(&c, &resp_body);
    } else if (ph.have_cl) {
        if (ph.clen > MAX_BODY_BYTES) return error.TooLarge;
        try std.buf.reserve(&resp_body, ph.clen);
        var got: usize = 0;
        while (got < ph.clen) {
            const n = try connReadSome(&c, resp_body.data[resp_body.len + got .. resp_body.len + ph.clen]);
            if (n == 0) return error.BadResponse;
            got += n;
        }
        resp_body.len += ph.clen;
    } else {
        var tmp: [4096]u8 = undefined;
        while (true) {
            const n = try connReadSome(&c, tmp[0..]);
            if (n == 0) break;
            if (resp_body.len + n > MAX_BODY_BYTES) return error.TooLarge;
            try std.buf.append(&resp_body, tmp[0..n]);
        }
    }

    out.* = Response{ .status = ph.status, .headers = ph.headers, .body = std.buf.slice(&resp_body) };
}

// POST with a streaming response body. Headers/status land in `out_head` with
// an empty body; de-chunked body bytes flow to `sink` through the fixed 32 KiB
// transport buffer. The body length is unbounded (hardware-capped).
pub fn httpPostStreamOver(arena: *std.arena.Arena, t: *HttpTransport, url: []const u8, body: []const u8, content_type: []const u8, accept: []const u8, sink: *ResponseSink, out_head: *Response) !void {
    defer _ = t.close_fn(t.state, false);
    try validatePostHeaders(content_type, accept);
    const req = try buildPostHead(arena, url, body.len, content_type, accept);
    try transportWriteAll(t, std.buf.slice(&req));
    if (body.len > 0) try transportWriteAll(t, body);

    var c = Conn{ .t = t, .buf = undefined, .pos = 0, .len = 0, .eof = false, .wait = null, .wait_start_ms = 0, .wait_timeout_ms = 0 };
    const ph = try readResponseHeadOver(arena, &c, true);

    const empty_body = try allocBytes(arena, 0);
    out_head.* = Response{ .status = ph.status, .headers = ph.headers, .body = empty_body };

    const sbuf = try allocBytes(arena, STREAM_BUF_BYTES);
    var sb = StreamBuf{ .buf = sbuf, .len = 0, .sink = sink };

    if (ph.have_chunked) {
        try readChunkedStream(&c, &sb);
    } else if (ph.have_cl) {
        try streamReadN(&c, &sb, ph.clen);
        try streamFlush(&sb);
    } else {
        try readCloseDelimitedStream(&c, &sb);
    }
}

// GET over any caller-supplied transport (plain TCP, TLS, mock). HTTP/1.1,
// `Connection: close`, identity + chunked bodies. The transport owns the bytes;
// the arena owns the returned headers/body.
pub fn httpGetOver(arena: *std.arena.Arena, t: *HttpTransport, url: []const u8, out: *Response) !void {
    const u = try parseTransportUrl(url);
    const scheme_sep = findFrom(url, "://", 0);
    var default_port: u16 = DEFAULT_PORT;
    if (scheme_sep < url.len and eqBytes(url[0..scheme_sep], "https")) default_port = 443;
    defer _ = t.close_fn(t.state, false);

    var req = std.buf.init(arena);
    try std.buf.append(&req, "GET ");
    try std.buf.append(&req, u.path);
    if (u.query.len > 0) {
        try std.buf.appendByte(&req, '?');
        try std.buf.append(&req, u.query);
    }
    try std.buf.append(&req, " HTTP/1.1\r\nHost: ");
    try std.buf.append(&req, u.host);
    if (u.port != default_port) {
        try std.buf.appendByte(&req, ':');
        try appendU16(&req, u.port);
    }
    try std.buf.append(&req, "\r\nConnection: close\r\n\r\n");
    try transportWriteAll(t, std.buf.slice(&req));

    var c = Conn{ .t = t, .buf = undefined, .pos = 0, .len = 0, .eof = false, .wait = null, .wait_start_ms = 0, .wait_timeout_ms = 0 };
    const ph = try readResponseHeadOver(arena, &c, false);

    var body = std.buf.init(arena);
    if (ph.have_chunked) {
        try readChunked(&c, &body);
    } else if (ph.have_cl) {
        if (ph.clen > MAX_BODY_BYTES) return error.TooLarge;
        try std.buf.reserve(&body, ph.clen);
        var got: usize = 0;
        while (got < ph.clen) {
            const n = try connReadSome(&c, body.data[body.len + got .. body.len + ph.clen]);
            if (n == 0) return error.BadResponse;
            got += n;
        }
        body.len += ph.clen;
    } else {
        var tmp: [4096]u8 = undefined;
        while (true) {
            const n = try connReadSome(&c, tmp[0..]);
            if (n == 0) break;
            if (body.len + n > MAX_BODY_BYTES) return error.TooLarge;
            try std.buf.append(&body, tmp[0..n]);
        }
    }

    out.* = Response{ .status = ph.status, .headers = ph.headers, .body = std.buf.slice(&body) };
}

// --- extra-header / streaming GET and streaming request body ----------------

fn validateHeaderList(headers: []const Header) HttpError!void {
    var i: usize = 0;
    while (i < headers.len) : (i += 1) {
        if (headers[i].name.len == 0) return error.BadHeader;
        if (hasHeaderInjection(headers[i].name)) return error.BadHeader;
        if (hasHeaderInjection(headers[i].value)) return error.BadHeader;
    }
}

fn buildGetHead(arena: *std.arena.Arena, url: []const u8, extra_headers: []const Header) HttpError!std.buf.Buf {
    const u = try parseTransportUrl(url);
    const scheme_sep = findFrom(url, "://", 0);
    var default_port: u16 = DEFAULT_PORT;
    if (scheme_sep < url.len and eqBytes(url[0..scheme_sep], "https")) default_port = 443;

    var req = std.buf.init(arena);
    try std.buf.append(&req, "GET ");
    try std.buf.append(&req, u.path);
    if (u.query.len > 0) {
        try std.buf.appendByte(&req, '?');
        try std.buf.append(&req, u.query);
    }
    try std.buf.append(&req, " HTTP/1.1\r\nHost: ");
    try std.buf.append(&req, u.host);
    if (u.port != default_port) {
        try std.buf.appendByte(&req, ':');
        try appendU16(&req, u.port);
    }
    try std.buf.append(&req, "\r\nConnection: close\r\n");
    var i: usize = 0;
    while (i < extra_headers.len) : (i += 1) {
        try std.buf.append(&req, extra_headers[i].name);
        try std.buf.append(&req, ": ");
        try std.buf.append(&req, extra_headers[i].value);
        try std.buf.append(&req, "\r\n");
    }
    try std.buf.append(&req, "\r\n");
    return req;
}

fn readResponseBodyBuffered(arena: *std.arena.Arena, c: *Conn, ph: RespHead) HttpError!Response {
    var body = std.buf.init(arena);
    if (ph.have_chunked) {
        try readChunked(c, &body);
    } else if (ph.have_cl) {
        if (ph.clen > MAX_BODY_BYTES) return error.TooLarge;
        try std.buf.reserve(&body, ph.clen);
        var got: usize = 0;
        while (got < ph.clen) {
            const n = try connReadSome(c, body.data[body.len + got .. body.len + ph.clen]);
            if (n == 0) return error.BadResponse;
            got += n;
        }
        body.len += ph.clen;
    } else {
        var tmp: [4096]u8 = undefined;
        while (true) {
            const n = try connReadSome(c, tmp[0..]);
            if (n == 0) break;
            if (body.len + n > MAX_BODY_BYTES) return error.TooLarge;
            try std.buf.append(&body, tmp[0..n]);
        }
    }
    return Response{ .status = ph.status, .headers = ph.headers, .body = std.buf.slice(&body) };
}

fn streamResponseBody(arena: *std.arena.Arena, c: *Conn, ph: RespHead, sink: *ResponseSink, out_head: *Response) HttpError!void {
    const empty_body = try allocBytes(arena, 0);
    out_head.* = Response{ .status = ph.status, .headers = ph.headers, .body = empty_body };

    const sbuf = try allocBytes(arena, STREAM_BUF_BYTES);
    var sb = StreamBuf{ .buf = sbuf, .len = 0, .sink = sink };

    if (ph.have_chunked) {
        try readChunkedStream(c, &sb);
    } else if (ph.have_cl) {
        try streamReadN(c, &sb, ph.clen);
        try streamFlush(&sb);
    } else {
        try readCloseDelimitedStream(c, &sb);
    }
}

// Buffered GET with caller-supplied headers (for a dumb/static server this is
// where `Range: bytes=...` goes). The 1 MiB whole-body cap is unchanged.
pub fn httpGetHeadersOver(arena: *std.arena.Arena, t: *HttpTransport, url: []const u8, extra_headers: []const Header, out: *Response) !void {
    defer _ = t.close_fn(t.state, false);
    try validateHeaderList(extra_headers);
    const req = try buildGetHead(arena, url, extra_headers);
    try transportWriteAll(t, std.buf.slice(&req));

    var c = Conn{ .t = t, .buf = undefined, .pos = 0, .len = 0, .eof = false, .wait = null, .wait_start_ms = 0, .wait_timeout_ms = 0 };
    const ph = try readResponseHeadOver(arena, &c, false);
    out.* = try readResponseBodyBuffered(arena, &c, ph);
}

// Streaming GET with caller-supplied headers. The de-chunked body flows to
// `sink` in slices bounded by the fixed 32 KiB transport buffer; headers/status
// land in `out_head` with an empty body. The body length is unbounded
// (hardware-capped).
pub fn httpGetStreamOver(arena: *std.arena.Arena, t: *HttpTransport, url: []const u8, extra_headers: []const Header, sink: *ResponseSink, out_head: *Response) !void {
    defer _ = t.close_fn(t.state, false);
    try validateHeaderList(extra_headers);
    const req = try buildGetHead(arena, url, extra_headers);
    try transportWriteAll(t, std.buf.slice(&req));

    var c = Conn{ .t = t, .buf = undefined, .pos = 0, .len = 0, .eof = false, .wait = null, .wait_start_ms = 0, .wait_timeout_ms = 0 };
    const ph = try readResponseHeadOver(arena, &c, true);
    try streamResponseBody(arena, &c, ph, sink, out_head);
}

// POST with a streaming request body and a streaming response body. The caller
// declares `body_len` and fills it from `body` in bounded chunks; the response
// path is identical to httpPostStreamOver.
pub fn httpPostStreamBodyOver(arena: *std.arena.Arena, t: *HttpTransport, url: []const u8, body_len: usize, content_type: []const u8, accept: []const u8, body: *RequestSource, sink: *ResponseSink, out_head: *Response) !void {
    defer _ = t.close_fn(t.state, false);
    try validatePostHeaders(content_type, accept);
    const req = try buildPostHead(arena, url, body_len, content_type, accept);
    try transportWriteAll(t, std.buf.slice(&req));

    var sent: usize = 0;
    var chunk: [65536]u8 = undefined;
    while (sent < body_len) {
        var want = body_len - sent;
        if (want > chunk.len) want = chunk.len;
        const n = try body.read_fn(body.state, chunk[0..want]);
        if (n == 0) return error.BadResponse;
        if (n > want) return error.BadResponse;
        try transportWriteAll(t, chunk[0..n]);
        sent += n;
    }

    var c = Conn{ .t = t, .buf = undefined, .pos = 0, .len = 0, .eof = false, .wait = null, .wait_start_ms = 0, .wait_timeout_ms = 0 };
    const ph = try readResponseHeadOver(arena, &c, true);
    try streamResponseBody(arena, &c, ph, sink, out_head);
}

// --- generic request body / streaming PUT ------------------------------------

fn isTokenChar(c: u8) bool {
    if (c >= 'A' and c <= 'Z') return true;
    if (c >= 'a' and c <= 'z') return true;
    if (c >= '0' and c <= '9') return true;
    if (c == '!' or c == '#' or c == '$' or c == '%' or c == '&' or c == '\'') return true;
    if (c == '*' or c == '+' or c == '-' or c == '.' or c == '^' or c == '_') return true;
    if (c == '`' or c == '|' or c == '~') return true;
    return false;
}

fn validateMethod(method: []const u8) HttpError!void {
    if (method.len == 0) return error.BadHeader;
    var i: usize = 0;
    while (i < method.len) : (i += 1) {
        if (!isTokenChar(method[i])) return error.BadHeader;
    }
    return;
}

fn buildRequestHead(arena: *std.arena.Arena, method: []const u8, url: []const u8, headers: []const Header, body_len: usize, content_type: []const u8, accept: []const u8) HttpError!std.buf.Buf {
    const u = try parseTransportUrl(url);
    const scheme_sep = findFrom(url, "://", 0);
    var default_port: u16 = DEFAULT_PORT;
    if (scheme_sep < url.len and eqBytes(url[0..scheme_sep], "https")) default_port = 443;

    var req = std.buf.init(arena);
    try std.buf.append(&req, method);
    try std.buf.appendByte(&req, ' ');
    try std.buf.append(&req, u.path);
    if (u.query.len > 0) {
        try std.buf.appendByte(&req, '?');
        try std.buf.append(&req, u.query);
    }
    try std.buf.append(&req, " HTTP/1.1\r\nHost: ");
    try std.buf.append(&req, u.host);
    if (u.port != default_port) {
        try std.buf.appendByte(&req, ':');
        try appendU16(&req, u.port);
    }
    try std.buf.append(&req, "\r\nConnection: close\r\n");
    var i: usize = 0;
    while (i < headers.len) : (i += 1) {
        try std.buf.append(&req, headers[i].name);
        try std.buf.append(&req, ": ");
        try std.buf.append(&req, headers[i].value);
        try std.buf.append(&req, "\r\n");
    }
    if (content_type.len > 0) {
        try std.buf.append(&req, "Content-Type: ");
        try std.buf.append(&req, content_type);
        try std.buf.append(&req, "\r\n");
    }
    if (accept.len > 0) {
        try std.buf.append(&req, "Accept: ");
        try std.buf.append(&req, accept);
        try std.buf.append(&req, "\r\n");
    }
    try std.buf.append(&req, "Content-Length: ");
    try appendUsize(&req, body_len);
    try std.buf.append(&req, "\r\nExpect: 100-continue\r\n\r\n");
    return req;
}

fn streamRequestBody(t: *HttpTransport, body: *RequestSource, body_len: usize) !void {
    var sent: usize = 0;
    var chunk: [65536]u8 = undefined;
    while (sent < body_len) {
        var want = body_len - sent;
        if (want > chunk.len) want = chunk.len;
        const n = try body.read_fn(body.state, chunk[0..want]);
        if (n == 0) return error.BadResponse;
        if (n > want) return error.BadResponse;
        try transportWriteAll(t, chunk[0..n]);
        sent += n;
    }
}

// Generic streaming request over any caller-supplied transport. `method` must
// be an HTTP token; `headers` are caller-owned and emitted verbatim (validated
// for CR/LF/NUL). Empty content_type/accept omit those headers. The request body
// is streamed from `body` with exact `body_len` enforcement, `Expect:
// 100-continue` is sent, interim 1xx responses are skipped, and the final
// response/chunked handling matches the streaming POST path. Redirects are not
// followed; a `308 Resume Incomplete` is returned as-is.
pub fn httpRequestBodyOver(arena: *std.arena.Arena, t: *HttpTransport, method: []const u8, url: []const u8, headers: []const Header, body_len: usize, content_type: []const u8, accept: []const u8, body: *RequestSource, sink: *ResponseSink, out_head: *Response) !void {
    defer _ = t.close_fn(t.state, false);
    try validateMethod(method);
    try validateHeaderList(headers);
    try validatePostHeaders(content_type, accept);
    const req = try buildRequestHead(arena, method, url, headers, body_len, content_type, accept);
    try transportWriteAll(t, std.buf.slice(&req));

    try streamRequestBody(t, body, body_len);

    var c = Conn{ .t = t, .buf = undefined, .pos = 0, .len = 0, .eof = false, .wait = null, .wait_start_ms = 0, .wait_timeout_ms = 0 };
    const ph = try readResponseHeadOver(arena, &c, true);
    try streamResponseBody(arena, &c, ph, sink, out_head);
}

// Streaming PUT. Same parameter list as `httpRequestBodyOver` minus `method`.
pub fn httpPutStreamBodyOver(arena: *std.arena.Arena, t: *HttpTransport, url: []const u8, headers: []const Header, body_len: usize, content_type: []const u8, accept: []const u8, body: *RequestSource, sink: *ResponseSink, out_head: *Response) !void {
    return httpRequestBodyOver(arena, t, "PUT", url, headers, body_len, content_type, accept, body, sink, out_head);
}

// Opt-in bounded `Expect: 100-continue` request. Headers are sent first, then
// `wait` is consulted (with the remaining caller deadline) before every
// transport read. On `100 Continue` the exact body is streamed and the final
// response is parsed; a final response before `100` returns without sending the
// body; a false wait or an expired deadline fails closed with `error.Timeout`.
// Existing `httpRequestBodyOver` keeps its immediate-body behavior.
pub fn httpRequestBodyContinueOver(arena: *std.arena.Arena, t: *HttpTransport, method: []const u8, url: []const u8, headers: []const Header, body_len: usize, content_type: []const u8, accept: []const u8, timeout_ms: u32, wait: *const ContinueWait, body: *RequestSource, sink: *ResponseSink, out_head: *Response) !void {
    defer _ = t.close_fn(t.state, false);
    try validateMethod(method);
    try validateHeaderList(headers);
    try validatePostHeaders(content_type, accept);
    const req = try buildRequestHead(arena, method, url, headers, body_len, content_type, accept);
    const start_ms = std.time.ticksMs();
    try transportWriteAll(t, std.buf.slice(&req));

    var c = Conn{ .t = t, .buf = undefined, .pos = 0, .len = 0, .eof = false, .wait = wait, .wait_start_ms = start_ms, .wait_timeout_ms = timeout_ms };
    var body_sent = false;
    while (true) {
        const ph = try readResponseHeadOne(arena, &c, true);
        if (ph.status == 100) {
            if (!body_sent) {
                try streamRequestBody(t, body, body_len);
                body_sent = true;
            }
            continue;
        }
        if (ph.status >= 100 and ph.status < 200) continue;
        try streamResponseBody(arena, &c, ph, sink, out_head);
        return;
    }
}

// --- redirect policy + replayable request body -------------------------------
//
// A body request may be redirected by a server (307/308 + Location). The body is
// replayed from a caller-owned ReplaySource: before each replay the module calls
// reset_fn so the source returns to its start. Every transport opened through the
// factory is closed before control returns. 301/302/303, a missing Location, an
// HTTPS downgrade, a disallowed host, or more than max_hops redirects is
// BadResponse. A 308 with Range and no Location is a resume ack and is returned
// to the caller; a 308 with both Location and Range is BadResponse.

pub const RedirectPolicy = struct {
    max_hops: u8,
    https_only: bool,
    allow_host_suffix: []const u8,
    forward_sensitive_headers: bool,
};

pub const TransportFactory = struct {
    state: *void,
    open_fn: fn (*void, []const u8) HttpError!HttpTransport,
};

pub const ReplaySource = struct {
    state: *void,
    read_fn: fn (*void, []u8) HttpError!usize,
    reset_fn: fn (*void) HttpError!void,
};

const BodyAttempt = struct {
    redirect: bool,
    status: u16,
    headers: []Header,
    location: []const u8,
    has_range: bool,
};

fn urlScheme(url: []const u8) []const u8 {
    const sep = findFrom(url, "://", 0);
    if (sep >= url.len) return "";
    return url[0..sep];
}

fn isHttpsScheme(scheme: []const u8) bool {
    return eqIgnoreCase(scheme, "https");
}

fn defaultPortForScheme(scheme: []const u8) u16 {
    if (isHttpsScheme(scheme)) return 443;
    return DEFAULT_PORT;
}

fn headerValueIn(headers: []const Header, name: []const u8) []const u8 {
    var i: usize = 0;
    while (i < headers.len) : (i += 1) {
        if (eqIgnoreCase(headers[i].name, name)) return headers[i].value;
    }
    var empty: []const u8 = "";
    return empty;
}

fn isSensitiveHeaderName(name: []const u8) bool {
    const trimmed = trimSpaces(name);
    if (eqIgnoreCase(trimmed, "authorization")) return true;
    if (eqIgnoreCase(trimmed, "proxy-authorization")) return true;
    return false;
}

fn normalizePath(arena: *std.arena.Arena, raw_path: []const u8) HttpError![]u8 {
    var out = std.buf.init(arena);
    try std.buf.appendByte(&out, '/');
    var trailing = false;
    var i: usize = 0;
    while (i <= raw_path.len) {
        var seg_end: usize = i;
        while (seg_end < raw_path.len and raw_path[seg_end] != '/') : (seg_end += 1) {}
        const seg = raw_path[i..seg_end];
        const at_end = seg_end >= raw_path.len;
        if (seg.len == 0) {
            // skip empty segment (leading/repeated slash)
        } else if (eqBytes(seg, ".")) {
            if (at_end) trailing = true;
        } else if (eqBytes(seg, "..")) {
            if (out.len > 1) {
                var k: usize = out.len;
                while (k > 1 and out.data[k - 1] != '/') : (k -= 1) {}
                if (k > 1) {
                    out.len = k - 1;
                } else {
                    out.len = 1;
                }
            }
            if (at_end) trailing = true;
        } else {
            if (out.len > 1) try std.buf.appendByte(&out, '/');
            try std.buf.append(&out, seg);
        }
        if (at_end) break;
        i = seg_end + 1;
    }
    if (raw_path.len > 0 and raw_path[raw_path.len - 1] == '/') trailing = true;
    if (trailing and out.len > 1 and out.data[out.len - 1] != '/') {
        try std.buf.appendByte(&out, '/');
    }
    return std.buf.slice(&out);
}

// Normalize a fully-qualified http(s) URL: collapse duplicate slashes, resolve
// dot segments, and preserve a directory trailing slash while keeping the
// scheme/authority and query verbatim. Used for every Location form so policy
// checks always see the same canonical shape.
fn normalizeAbsolute(arena: *std.arena.Arena, raw: []const u8) HttpError![]u8 {
    const sep = findFrom(raw, "://", 0);
    if (sep >= raw.len) return error.BadUrl;
    const scheme = raw[0..sep];
    if (!eqIgnoreCase(scheme, "https") and !eqIgnoreCase(scheme, "http")) return error.BadUrl;
    const auth_start = sep + 3;
    var auth_end: usize = auth_start;
    while (auth_end < raw.len and raw[auth_end] != '/' and raw[auth_end] != '?' and raw[auth_end] != '#') : (auth_end += 1) {}
    if (auth_end == auth_start) return error.BadUrl;
    const authority = raw[auth_start..auth_end];

    var raw_path: []const u8 = "/";
    var raw_query: []const u8 = "";
    if (auth_end < raw.len and raw[auth_end] == '/') {
        const qs = findFrom(raw, "?", auth_end);
        const end = if (qs < raw.len) qs else raw.len;
        raw_path = raw[auth_end..end];
        if (qs < raw.len) raw_query = raw[qs + 1 ..];
    } else if (auth_end < raw.len and raw[auth_end] == '?') {
        raw_query = raw[auth_end + 1 ..];
    }

    const norm = try normalizePath(arena, raw_path);
    var b = std.buf.init(arena);
    try std.buf.append(&b, scheme);
    try std.buf.append(&b, "://");
    try std.buf.append(&b, authority);
    try std.buf.append(&b, norm);
    if (raw_query.len > 0) {
        try std.buf.appendByte(&b, '?');
        try std.buf.append(&b, raw_query);
    }
    return std.buf.slice(&b);
}

fn resolveLocation(arena: *std.arena.Arena, base_url: []const u8, location: []const u8) HttpError![]u8 {
    if (hasHeaderInjection(location)) return error.BadResponse;

    const base = try parseTransportUrl(base_url);
    const sep = findFrom(base_url, "://", 0);
    if (sep >= base_url.len) return error.BadUrl;
    const scheme = base_url[0..sep];

    var candidate = std.buf.init(arena);

    if (findFrom(location, "://", 0) < location.len) {
        // Absolute form: normalize in place, then let the policy inspect it.
        try std.buf.append(&candidate, location);
    } else if (location.len >= 2 and location[0] == '/' and location[1] == '/') {
        // Protocol-relative: inherit the base scheme.
        try std.buf.append(&candidate, scheme);
        try std.buf.appendByte(&candidate, ':');
        try std.buf.append(&candidate, location);
    } else {
        const default_port = defaultPortForScheme(scheme);
        try std.buf.append(&candidate, scheme);
        try std.buf.append(&candidate, "://");
        try std.buf.append(&candidate, base.host);
        if (base.port != default_port) {
            try std.buf.appendByte(&candidate, ':');
            try appendU16(&candidate, base.port);
        }

        var joined = std.buf.init(arena);
        if (location.len > 0 and location[0] == '/') {
            try std.buf.append(&joined, location);
        } else if (location.len > 0 and location[0] == '?') {
            try std.buf.append(&joined, base.path);
            try std.buf.append(&joined, location);
        } else {
            var d: usize = base.path.len;
            while (d > 0) : (d -= 1) {
                if (base.path[d - 1] == '/') break;
            }
            if (d == 0) {
                try std.buf.appendByte(&joined, '/');
            } else {
                try std.buf.append(&joined, base.path[0..d]);
            }
            try std.buf.append(&joined, location);
        }
        try std.buf.append(&candidate, std.buf.slice(&joined));
    }

    return normalizeAbsolute(arena, std.buf.slice(&candidate));
}


fn hostMatchesSuffix(host: []const u8, suffix: []const u8) bool {
    if (suffix.len == 0) return false;
    if (eqIgnoreCase(host, suffix)) return true;
    if (host.len > suffix.len + 1) {
        const off = host.len - suffix.len;
        if (host[off - 1] == '.') return eqIgnoreCase(host[off..], suffix);
    }
    return false;
}

fn hostAllowed(policy: RedirectPolicy, current_host: []const u8, next_host: []const u8) bool {
    if (policy.allow_host_suffix.len == 0) return eqIgnoreCase(current_host, next_host);
    return hostMatchesSuffix(next_host, policy.allow_host_suffix);
}
// Shared redirect-policy gate for every follower: a missing Location, an
// over-budget hop, an HTTPS downgrade, an https_only violation, or a host that
// the policy does not allow is `RedirectDenied`, never a silent follow.
fn planRedirect(arena: *std.arena.Arena, policy: RedirectPolicy, current_url: []const u8, location: []const u8, hops: u8) HttpError![]u8 {
    if (location.len == 0) return error.RedirectDenied;
    if (hops >= policy.max_hops) return error.RedirectDenied;
    const next_url = resolveLocation(arena, current_url, location) catch return error.RedirectDenied;
    const cur_u = parseTransportUrl(current_url) catch return error.BadResponse;
    const next_u = parseTransportUrl(next_url) catch return error.RedirectDenied;
    const cur_scheme = urlScheme(current_url);
    const next_scheme = urlScheme(next_url);
    if (isHttpsScheme(cur_scheme) and !isHttpsScheme(next_scheme)) return error.RedirectDenied;
    if (policy.https_only and !isHttpsScheme(next_scheme)) return error.RedirectDenied;
    if (!hostAllowed(policy, cur_u.host, next_u.host)) return error.RedirectDenied;
    return next_url;
}

fn redirectHeaders(arena: *std.arena.Arena, headers: []const Header, keep_sensitive: bool) HttpError![]const Header {
    if (keep_sensitive) return headers;
    var count: usize = 0;
    var i: usize = 0;
    while (i < headers.len) : (i += 1) {
        if (!isSensitiveHeaderName(headers[i].name)) count += 1;
    }
    const out = try allocHeaders(arena, count);
    var n: usize = 0;
    i = 0;
    while (i < headers.len) : (i += 1) {
        if (!isSensitiveHeaderName(headers[i].name)) {
            out[n] = headers[i];
            n += 1;
        }
    }
    return out;
}

fn bodyRedirectAttempt(arena: *std.arena.Arena, t: *HttpTransport, method: []const u8, url: []const u8, headers: []const Header, body_len: usize, content_type: []const u8, accept: []const u8, body: *ReplaySource, sink: *ResponseSink, out_head: *Response) !BodyAttempt {
    const req = try buildRequestHead(arena, method, url, headers, body_len, content_type, accept);
    try transportWriteAll(t, std.buf.slice(&req));

    var sent: usize = 0;
    var chunk: [65536]u8 = undefined;
    while (sent < body_len) {
        var want = body_len - sent;
        if (want > chunk.len) want = chunk.len;
        const n = try body.read_fn(body.state, chunk[0..want]);
        if (n == 0) return error.BadResponse;
        if (n > want) return error.BadResponse;
        try transportWriteAll(t, chunk[0..n]);
        sent += n;
    }

    var c = Conn{ .t = t, .buf = undefined, .pos = 0, .len = 0, .eof = false, .wait = null, .wait_start_ms = 0, .wait_timeout_ms = 0 };
    const ph = try readResponseHeadOver(arena, &c, true);
    const loc = headerValueIn(ph.headers, "location");
    const rng = headerValueIn(ph.headers, "range");
    const is_resume = ph.status == 308 and rng.len > 0 and loc.len == 0;
    const candidate = !is_resume and
        (ph.status == 301 or ph.status == 302 or ph.status == 303 or ph.status == 307 or ph.status == 308);
    if (candidate) {
        return BodyAttempt{ .redirect = true, .status = ph.status, .headers = ph.headers, .location = loc, .has_range = rng.len > 0 };
    }
    try streamResponseBody(arena, &c, ph, sink, out_head);
    return BodyAttempt{ .redirect = false, .status = ph.status, .headers = ph.headers, .location = loc, .has_range = rng.len > 0 };
}

fn bodyRedirectHop(arena: *std.arena.Arena, factory: *TransportFactory, method: []const u8, url: []const u8, headers: []const Header, body_len: usize, content_type: []const u8, accept: []const u8, body: *ReplaySource, sink: *ResponseSink, out_head: *Response) !BodyAttempt {
    var t = try factory.open_fn(factory.state, url);
    errdefer _ = t.close_fn(t.state, false);
    const attempt = try bodyRedirectAttempt(arena, &t, method, url, headers, body_len, content_type, accept, body, sink, out_head);
    _ = t.close_fn(t.state, false);
    return attempt;
}

pub fn httpRequestBodyRedirectOver(arena: *std.arena.Arena, factory: *TransportFactory, method: []const u8, url: []const u8, headers: []const Header, body_len: usize, content_type: []const u8, accept: []const u8, body: *ReplaySource, policy: RedirectPolicy, sink: *ResponseSink, out_head: *Response) !void {
    try validateMethod(method);
    try validateHeaderList(headers);
    try validatePostHeaders(content_type, accept);

    var current_url: []const u8 = try copySlice(arena, url);
    const initial_u = parseTransportUrl(current_url) catch return error.BadUrl;
    if (policy.https_only and !isHttpsScheme(urlScheme(current_url))) return error.RedirectDenied;
    if (policy.allow_host_suffix.len > 0 and !hostMatchesSuffix(initial_u.host, policy.allow_host_suffix)) return error.RedirectDenied;

    var current_headers: []const Header = headers;
    var hops: u8 = 0;
    while (true) {
        const attempt = try bodyRedirectHop(arena, factory, method, current_url, current_headers, body_len, content_type, accept, body, sink, out_head);

        if (!attempt.redirect) return;
        if (attempt.status == 301 or attempt.status == 302 or attempt.status == 303) return error.BadResponse;
        if (attempt.status != 307 and attempt.status != 308) return error.BadResponse;
        if (attempt.status == 308 and attempt.has_range) return error.RedirectDenied;
        const next_url = try planRedirect(arena, policy, current_url, attempt.location, hops);


        current_headers = try redirectHeaders(arena, current_headers, policy.forward_sensitive_headers);
        body.reset_fn(body.state) catch return error.RedirectDenied;
        current_url = next_url;
        hops += 1;
    }
}

// --- appendU16 ---------------------------------------------------------------

fn appendU16(b: *std.buf.Buf, v: u16) HttpError!void {
    var tmp: [5]u8 = undefined;
    var n: usize = 0;
    var x: u16 = v;
    if (x == 0) {
        tmp[0] = '0';
        n = 1;
    }
    while (x > 0) : (x = @intCast(u16, x / 10)) {
        tmp[n] = @intCast(u8, x % 10 + @intCast(u16, 48));
        n += 1;
    }
    var i: usize = 0;
    while (i < n) : (i += 1) {
        try std.buf.appendByte(b, tmp[n - 1 - i]);
    }
}

// --- plain TCP transport factory ---------------------------------------------

const PLAIN_SLOTS: usize = 4;

const PlainConn = struct {
    fd: i32,
    timeout_ms: u32,
    in_use: bool,
};

const PlainState = struct {
    timeout_ms: u32,
};

var g_plain_state = PlainState{ .timeout_ms = 0 };
var g_plain_conns: [PLAIN_SLOTS]PlainConn = undefined;
var g_plain_ready: bool = false;

fn plainPoolInit() void {
    if (g_plain_ready) return;
    var i: usize = 0;
    while (i < PLAIN_SLOTS) : (i += 1) {
        g_plain_conns[i] = PlainConn{ .fd = -1, .timeout_ms = 0, .in_use = false };
    }
    g_plain_ready = true;
}

fn plainRead(state: *void, buf: []u8) !usize {
    const c: *PlainConn = @ptrCast(*PlainConn, state);
    if (c.fd < 0) return 0;
    if (buf.len == 0) return 0;
    var fds: std.net.fd_set = undefined;
    std.net.fdZero(@ptrCast(*u8, &fds));
    std.net.fdSet(c.fd, @ptrCast(*u8, &fds));
    const sr = std.net.select(c.fd + 1, @ptrCast(*u8, &fds), null, null, @intCast(i32, c.timeout_ms));
    if (sr == 0) return error.Timeout;
    if (sr < 0) return error.ConnectFailed;
    const n = std.net.recv(c.fd, buf.ptr, @intCast(i32, buf.len));
    if (n < 0) return error.ConnectFailed;
    if (n == 0) return 0;
    return @intCast(usize, n);
}

fn plainWrite(state: *void, data: []const u8) !usize {
    const c: *PlainConn = @ptrCast(*PlainConn, state);
    if (c.fd < 0) return error.ConnectFailed;
    if (data.len == 0) return 0;
    var fds: std.net.fd_set = undefined;
    std.net.fdZero(@ptrCast(*u8, &fds));
    std.net.fdSet(c.fd, @ptrCast(*u8, &fds));
    const sr = std.net.select(c.fd + 1, null, @ptrCast(*u8, &fds), null, @intCast(i32, c.timeout_ms));
    if (sr == 0) return error.Timeout;
    if (sr < 0) return error.ConnectFailed;
    const n = std.net.send(c.fd, data.ptr, @intCast(i32, data.len));
    if (n <= 0) return error.ConnectFailed;
    return @intCast(usize, n);
}

fn plainClose(state: *void, force: bool) CloseStatus {
    _ = force;
    const c: *PlainConn = @ptrCast(*PlainConn, state);
    if (!c.in_use) return CloseStatus.closed;
    if (c.fd >= 0) std.net.close(c.fd);
    c.fd = -1;
    c.in_use = false;
    return CloseStatus.closed;
}

fn plainOpen(state: *void, url: []const u8) HttpError!HttpTransport {
    const st: *PlainState = @ptrCast(*PlainState, state);
    // http-only: an https URL fails closed rather than sending cleartext to a
    // TLS port. HTTPS callers pass a TLS-backed TransportFactory instead.
    const u = parseUrl(url) catch return error.BadUrl;
    if (std.net.init() != 0) return error.ConnectFailed;
    const ip = std.net.resolve(u.host) catch return error.DnsFailed;
    const fd = std.net.tcpSocket() catch return error.ConnectFailed;
    std.net.connectToIp(fd, ip, u.port, st.timeout_ms) catch |e| {
        std.net.close(fd);
        if (e == error.Timeout) return error.Timeout;
        return error.ConnectFailed;
    };
    plainPoolInit();
    var i: usize = 0;
    while (i < PLAIN_SLOTS) : (i += 1) {
        if (!g_plain_conns[i].in_use) {
            g_plain_conns[i].fd = fd;
            g_plain_conns[i].timeout_ms = st.timeout_ms;
            g_plain_conns[i].in_use = true;
            return HttpTransport{
                .state = @ptrCast(*void, &g_plain_conns[i]),
                .read_fn = plainRead,
                .write_fn = plainWrite,
                .close_fn = plainClose,
            };
        }
    }
    std.net.close(fd);
    return error.ConnectFailed;
}

pub fn plainFactory() TransportFactory {
    return TransportFactory{ .state = @ptrCast(*void, &g_plain_state), .open_fn = plainOpen };
}

// --- get/post redirect follower ---------------------------------------------

fn isRedirectStatus(status: u16) bool {
    if (status == 301 or status == 302 or status == 303 or status == 307 or status == 308) return true;
    return false;
}

fn buildPostFollowHead(arena: *std.arena.Arena, url: []const u8, headers: []const Header, body_len: usize) HttpError!std.buf.Buf {
    const u = try parseTransportUrl(url);
    const scheme_sep = findFrom(url, "://", 0);
    var default_port: u16 = DEFAULT_PORT;
    if (scheme_sep < url.len and eqBytes(url[0..scheme_sep], "https")) default_port = 443;

    var req = std.buf.init(arena);
    try std.buf.append(&req, "POST ");
    try std.buf.append(&req, u.path);
    if (u.query.len > 0) {
        try std.buf.appendByte(&req, '?');
        try std.buf.append(&req, u.query);
    }
    try std.buf.append(&req, " HTTP/1.1\r\nHost: ");
    try std.buf.append(&req, u.host);
    if (u.port != default_port) {
        try std.buf.appendByte(&req, ':');
        try appendU16(&req, u.port);
    }
    try std.buf.append(&req, "\r\nConnection: close\r\n");
    var i: usize = 0;
    while (i < headers.len) : (i += 1) {
        try std.buf.append(&req, headers[i].name);
        try std.buf.append(&req, ": ");
        try std.buf.append(&req, headers[i].value);
        try std.buf.append(&req, "\r\n");
    }
    try std.buf.append(&req, "Content-Length: ");
    try appendUsize(&req, body_len);
    try std.buf.append(&req, "\r\n\r\n");
    return req;
}

const FollowAttempt = struct {
    redirect: bool,
    status: u16,
    location: []const u8,
};

fn followAttempt(arena: *std.arena.Arena, factory: *const TransportFactory, method: []const u8, url: []const u8, headers: []const Header, body: []const u8, out: *Response) HttpError!FollowAttempt {
    var t = try factory.open_fn(factory.state, url);
    errdefer _ = t.close_fn(t.state, false);

    if (eqBytes(method, "GET")) {
        const req = try buildGetHead(arena, url, headers);
        try transportWriteAll(&t, std.buf.slice(&req));
    } else {
        const req = try buildPostFollowHead(arena, url, headers, body.len);
        try transportWriteAll(&t, std.buf.slice(&req));
        if (body.len > 0) try transportWriteAll(&t, body);
    }

    var c = Conn{ .t = &t, .buf = undefined, .pos = 0, .len = 0, .eof = false, .wait = null, .wait_start_ms = 0, .wait_timeout_ms = 0 };
    const ph = try readResponseHeadOver(arena, &c, false);
    const loc = headerValueIn(ph.headers, "location");
    if (isRedirectStatus(ph.status)) {
        _ = t.close_fn(t.state, false);
        return FollowAttempt{ .redirect = true, .status = ph.status, .location = loc };
    }
    out.* = try readResponseBodyBuffered(arena, &c, ph);
    _ = t.close_fn(t.state, false);
    return FollowAttempt{ .redirect = false, .status = ph.status, .location = loc };
}

fn defaultGetPostPolicy() RedirectPolicy {
    return RedirectPolicy{ .max_hops = 5, .https_only = false, .allow_host_suffix = "", .forward_sensitive_headers = true };
}

fn followRedirects(arena: *std.arena.Arena, factory: *const TransportFactory, is_post: bool, url: []const u8, headers: []const Header, body: []const u8, policy: RedirectPolicy, out: *Response) HttpError!void {
    try validateHeaderList(headers);

    var method: []const u8 = "GET";
    if (is_post) method = "POST";

    var current_url: []const u8 = try copySlice(arena, url);
    const initial_u = parseTransportUrl(current_url) catch return error.BadUrl;
    if (policy.https_only and !isHttpsScheme(urlScheme(current_url))) return error.RedirectDenied;
    if (policy.allow_host_suffix.len > 0 and !hostMatchesSuffix(initial_u.host, policy.allow_host_suffix)) return error.RedirectDenied;

    var current_headers: []const Header = headers;
    var current_body: []const u8 = body;
    var hops: u8 = 0;
    while (true) {
        const attempt = try followAttempt(arena, factory, method, current_url, current_headers, current_body, out);
        if (!attempt.redirect) return;

        const next_url = try planRedirect(arena, policy, current_url, attempt.location, hops);
        current_headers = try redirectHeaders(arena, current_headers, policy.forward_sensitive_headers);
        // A 303 tells the client to fetch the result with GET and no body.
        if (attempt.status == 303) {
            method = "GET";
            current_body = current_body[0..0];
        }
        current_url = next_url;
        hops += 1;
    }
}

var g_empty_headers: [1]Header;

fn emptyHeaders() []const Header {
    return g_empty_headers[0..0];
}

// --- get / post (network) ----------------------------------------------------

pub fn get(arena: *std.arena.Arena, url: []const u8, timeout_ms: u32, factory: *const TransportFactory) HttpError!Response {
    g_plain_state.timeout_ms = timeout_ms;
    var resp: Response = undefined;
    try followRedirects(arena, factory, false, url, emptyHeaders(), url[0..0], defaultGetPostPolicy(), &resp);
    return resp;
}

pub fn post(arena: *std.arena.Arena, url: []const u8, timeout_ms: u32, headers: []const Header, body: []const u8, factory: *const TransportFactory) HttpError!Response {
    g_plain_state.timeout_ms = timeout_ms;
    var resp: Response = undefined;
    try followRedirects(arena, factory, true, url, headers, body, defaultGetPostPolicy(), &resp);
    return resp;
}

// --- P5M5 W0: auth, status, arbitrary request, redirect, 417 retry ----------

fn buildBareRequestHead(arena: *std.arena.Arena, method: []const u8, url: []const u8, headers: []const Header, body_len: usize, content_type: []const u8, accept: []const u8) HttpError!std.buf.Buf {
    const u = try parseTransportUrl(url);
    const scheme_sep = findFrom(url, "://", 0);
    var default_port: u16 = DEFAULT_PORT;
    if (scheme_sep < url.len and eqBytes(url[0..scheme_sep], "https")) default_port = 443;

    var req = std.buf.init(arena);
    try std.buf.append(&req, method);
    try std.buf.appendByte(&req, ' ');
    try std.buf.append(&req, u.path);
    if (u.query.len > 0) {
        try std.buf.appendByte(&req, '?');
        try std.buf.append(&req, u.query);
    }
    try std.buf.append(&req, " HTTP/1.1\r\nHost: ");
    try std.buf.append(&req, u.host);
    if (u.port != default_port) {
        try std.buf.appendByte(&req, ':');
        try appendU16(&req, u.port);
    }
    try std.buf.append(&req, "\r\nConnection: close\r\n");
    var i: usize = 0;
    while (i < headers.len) : (i += 1) {
        try std.buf.append(&req, headers[i].name);
        try std.buf.append(&req, ": ");
        try std.buf.append(&req, headers[i].value);
        try std.buf.append(&req, "\r\n");
    }
    if (content_type.len > 0) {
        try std.buf.append(&req, "Content-Type: ");
        try std.buf.append(&req, content_type);
        try std.buf.append(&req, "\r\n");
    }
    if (accept.len > 0) {
        try std.buf.append(&req, "Accept: ");
        try std.buf.append(&req, accept);
        try std.buf.append(&req, "\r\n");
    }
    try std.buf.append(&req, "Content-Length: ");
    try appendUsize(&req, body_len);
    try std.buf.append(&req, "\r\n\r\n");
    return req;
}

fn streamReplayBody(t: *HttpTransport, body: *ReplaySource, body_len: usize) HttpError!void {
    var sent: usize = 0;
    var chunk: [65536]u8 = undefined;
    while (sent < body_len) {
        var want = body_len - sent;
        if (want > chunk.len) want = chunk.len;
        const n = try body.read_fn(body.state, chunk[0..want]);
        if (n == 0) return error.BadResponse;
        if (n > want) return error.BadResponse;
        try transportWriteAll(t, chunk[0..n]);
        sent += n;
    }
}

// Generic streaming request over any caller-supplied transport. `method` is an
// HTTP token; caller headers are emitted verbatim (CR/LF/NUL rejected). No
// `Expect` header is forced (use httpRequestBodyContinueRetryOver for 417
// handling). Empty-body callers pass a zero-length RequestSource.
pub fn httpRequestOver(arena: *std.arena.Arena, t: *HttpTransport, method: []const u8, url: []const u8, headers: []const Header, body_len: usize, content_type: []const u8, accept: []const u8, body: *RequestSource, sink: *ResponseSink, out_head: *Response) !void {
    defer _ = t.close_fn(t.state, false);
    try validateMethod(method);
    try validateHeaderList(headers);
    try validatePostHeaders(content_type, accept);
    const req = try buildBareRequestHead(arena, method, url, headers, body_len, content_type, accept);
    try transportWriteAll(t, std.buf.slice(&req));
    try streamRequestBody(t, body, body_len);

    var c = Conn{ .t = t, .buf = undefined, .pos = 0, .len = 0, .eof = false, .wait = null, .wait_start_ms = 0, .wait_timeout_ms = 0 };
    const ph = try readResponseHeadOver(arena, &c, true);
    try streamResponseBody(arena, &c, ph, sink, out_head);
}

fn anyRedirectAttempt(arena: *std.arena.Arena, t: *HttpTransport, method: []const u8, url: []const u8, headers: []const Header, body_len: usize, content_type: []const u8, accept: []const u8, body: *ReplaySource, use_get_head: bool, sink: *ResponseSink, out_head: *Response) !BodyAttempt {
    if (use_get_head) {
        const req = try buildGetHead(arena, url, headers);
        try transportWriteAll(t, std.buf.slice(&req));
    } else {
        const req = try buildBareRequestHead(arena, method, url, headers, body_len, content_type, accept);
        try transportWriteAll(t, std.buf.slice(&req));
        try streamReplayBody(t, body, body_len);
    }

    var c = Conn{ .t = t, .buf = undefined, .pos = 0, .len = 0, .eof = false, .wait = null, .wait_start_ms = 0, .wait_timeout_ms = 0 };
    const ph = try readResponseHeadOver(arena, &c, true);
    const loc = headerValueIn(ph.headers, "location");
    const rng = headerValueIn(ph.headers, "range");
    const is_resume = ph.status == 308 and rng.len > 0 and loc.len == 0;
    if (!is_resume and isRedirectStatus(ph.status)) {
        return BodyAttempt{ .redirect = true, .status = ph.status, .headers = ph.headers, .location = loc, .has_range = rng.len > 0 };
    }
    try streamResponseBody(arena, &c, ph, sink, out_head);
    return BodyAttempt{ .redirect = false, .status = ph.status, .headers = ph.headers, .location = loc, .has_range = rng.len > 0 };
}

fn anyRedirectHop(arena: *std.arena.Arena, factory: *TransportFactory, method: []const u8, url: []const u8, headers: []const Header, body_len: usize, content_type: []const u8, accept: []const u8, body: *ReplaySource, use_get_head: bool, sink: *ResponseSink, out_head: *Response) !BodyAttempt {
    var t = try factory.open_fn(factory.state, url);
    errdefer _ = t.close_fn(t.state, false);
    const attempt = try anyRedirectAttempt(arena, &t, method, url, headers, body_len, content_type, accept, body, use_get_head, sink, out_head);
    _ = t.close_fn(t.state, false);
    return attempt;
}

// Arbitrary-method redirect follower over TransportFactory + ReplaySource.
// Follows 301/302/303/307/308 under RedirectPolicy: method/body/headers are
// preserved on 301/302/307/308; 303 switches to a body-less GET; a 308 with
// Range and no Location is returned as the resume acknowledgement; a 308 with
// both Location and Range, a downgrade, a disallowed host, or an over-budget
// hop count is RedirectDenied.
pub fn httpRequestRedirectOver(arena: *std.arena.Arena, factory: *TransportFactory, method: []const u8, url: []const u8, headers: []const Header, body_len: usize, content_type: []const u8, accept: []const u8, body: *ReplaySource, policy: RedirectPolicy, sink: *ResponseSink, out_head: *Response) !void {
    try validateMethod(method);
    try validateHeaderList(headers);
    try validatePostHeaders(content_type, accept);

    var current_url: []const u8 = try copySlice(arena, url);
    const initial_u = parseTransportUrl(current_url) catch return error.BadUrl;
    if (policy.https_only and !isHttpsScheme(urlScheme(current_url))) return error.RedirectDenied;
    if (policy.allow_host_suffix.len > 0 and !hostMatchesSuffix(initial_u.host, policy.allow_host_suffix)) return error.RedirectDenied;

    var current_method: []const u8 = method;
    var current_headers: []const Header = headers;
    var current_body_len: usize = body_len;
    var current_content_type: []const u8 = content_type;
    var current_accept: []const u8 = accept;
    var use_get_head: bool = false;
    var hops: u8 = 0;
    while (true) {
        const attempt = try anyRedirectHop(arena, factory, current_method, current_url, current_headers, current_body_len, current_content_type, current_accept, body, use_get_head, sink, out_head);

        if (!attempt.redirect) return;
        if (attempt.status == 308 and attempt.has_range) return error.RedirectDenied;
        const next_url = try planRedirect(arena, policy, current_url, attempt.location, hops);

        current_headers = try redirectHeaders(arena, current_headers, policy.forward_sensitive_headers);
        if (attempt.status == 303) {
            current_method = "GET";
            current_body_len = 0;
            current_content_type = "";
            current_accept = "";
            use_get_head = true;
        } else if (!use_get_head and current_body_len > 0) {
            body.reset_fn(body.state) catch return error.RedirectDenied;
        }
        current_url = next_url;
        hops += 1;
    }
}

const ContinueRetryAttempt = struct {
    kind: u8, // 0 = final response handled, 1 = redirect, 2 = 417 retry
    status: u16,
    headers: []Header,
    location: []const u8,
    has_range: bool,
};

fn continueRetryAttempt(arena: *std.arena.Arena, t: *HttpTransport, method: []const u8, url: []const u8, headers: []const Header, body_len: usize, content_type: []const u8, accept: []const u8, expect_enabled: bool, use_get_head: bool, start_ms: u32, timeout_ms: u32, wait: *const ContinueWait, body: *ReplaySource, sink: *ResponseSink, out_head: *Response, allow_417_retry: bool) !ContinueRetryAttempt {
    var c = Conn{ .t = t, .buf = undefined, .pos = 0, .len = 0, .eof = false, .wait = wait, .wait_start_ms = start_ms, .wait_timeout_ms = timeout_ms };
    var body_sent: bool = false;
    var ph: RespHead = undefined;

    if (use_get_head) {
        const req = try buildGetHead(arena, url, headers);
        try transportWriteAll(t, std.buf.slice(&req));
        ph = try readResponseHeadOver(arena, &c, true);
    } else if (expect_enabled) {
        const req = try buildRequestHead(arena, method, url, headers, body_len, content_type, accept);
        try transportWriteAll(t, std.buf.slice(&req));
        while (true) {
            const h = try readResponseHeadOne(arena, &c, true);
            if (h.status == 100) {
                if (!body_sent) {
                    try streamReplayBody(t, body, body_len);
                    body_sent = true;
                }
                continue;
            }
            if (h.status >= 100 and h.status < 200) continue;
            ph = h;
            break;
        }
    } else {
        const req = try buildBareRequestHead(arena, method, url, headers, body_len, content_type, accept);
        try transportWriteAll(t, std.buf.slice(&req));
        try streamReplayBody(t, body, body_len);
        body_sent = true;
        ph = try readResponseHeadOver(arena, &c, true);
    }

    const loc = headerValueIn(ph.headers, "location");
    const rng = headerValueIn(ph.headers, "range");
    if (allow_417_retry and expect_enabled and !body_sent and ph.status == 417) {
        return ContinueRetryAttempt{ .kind = 2, .status = ph.status, .headers = ph.headers, .location = loc, .has_range = rng.len > 0 };
    }
    const is_resume = ph.status == 308 and rng.len > 0 and loc.len == 0;
    if (!is_resume and isRedirectStatus(ph.status)) {
        return ContinueRetryAttempt{ .kind = 1, .status = ph.status, .headers = ph.headers, .location = loc, .has_range = rng.len > 0 };
    }
    try streamResponseBody(arena, &c, ph, sink, out_head);
    return ContinueRetryAttempt{ .kind = 0, .status = ph.status, .headers = ph.headers, .location = loc, .has_range = rng.len > 0 };
}

fn continueRetryHop(arena: *std.arena.Arena, factory: *TransportFactory, method: []const u8, url: []const u8, headers: []const Header, body_len: usize, content_type: []const u8, accept: []const u8, expect_enabled: bool, use_get_head: bool, start_ms: u32, timeout_ms: u32, wait: *const ContinueWait, body: *ReplaySource, sink: *ResponseSink, out_head: *Response, allow_417_retry: bool) !ContinueRetryAttempt {
    var t = try factory.open_fn(factory.state, url);
    errdefer _ = t.close_fn(t.state, false);
    const attempt = try continueRetryAttempt(arena, &t, method, url, headers, body_len, content_type, accept, expect_enabled, use_get_head, start_ms, timeout_ms, wait, body, sink, out_head, allow_417_retry);
    _ = t.close_fn(t.state, false);
    return attempt;
}

// Expect/417 retry request over TransportFactory + ReplaySource. The first
// attempt sends `Expect: 100-continue`; a 417 received before any body is sent
// resets the replay source and resends once without `Expect`; any other/again
// 417 (including after the body was sent) is returned to the caller. Redirects
// follow the RedirectPolicy rules (method/body preserved except 303 -> body-less
// GET); timeout/wait failures fail closed with error.Timeout.
pub fn httpRequestBodyContinueRetryOver(arena: *std.arena.Arena, factory: *TransportFactory, method: []const u8, url: []const u8, headers: []const Header, body_len: usize, content_type: []const u8, accept: []const u8, timeout_ms: u32, wait: *const ContinueWait, body: *ReplaySource, policy: RedirectPolicy, sink: *ResponseSink, out_head: *Response) !void {
    try validateMethod(method);
    try validateHeaderList(headers);
    try validatePostHeaders(content_type, accept);

    var current_url: []const u8 = try copySlice(arena, url);
    const initial_u = parseTransportUrl(current_url) catch return error.BadUrl;
    if (policy.https_only and !isHttpsScheme(urlScheme(current_url))) return error.RedirectDenied;
    if (policy.allow_host_suffix.len > 0 and !hostMatchesSuffix(initial_u.host, policy.allow_host_suffix)) return error.RedirectDenied;

    var current_method: []const u8 = method;
    var current_headers: []const Header = headers;
    var current_body_len: usize = body_len;
    var current_content_type: []const u8 = content_type;
    var current_accept: []const u8 = accept;
    var use_get_head: bool = false;
    var expect_enabled: bool = true;
    var retried_417: bool = false;
    var hops: u8 = 0;
    const start_ms = std.time.ticksMs();

    while (true) {
        const attempt = try continueRetryHop(arena, factory, current_method, current_url, current_headers, current_body_len, current_content_type, current_accept, expect_enabled, use_get_head, start_ms, timeout_ms, wait, body, sink, out_head, !retried_417);

        if (attempt.kind == 0) return;
        if (attempt.kind == 2) {
            retried_417 = true;
            expect_enabled = false;
            body.reset_fn(body.state) catch return error.RedirectDenied;
            continue;
        }

        if (attempt.status == 308 and attempt.has_range) return error.RedirectDenied;
        const next_url = try planRedirect(arena, policy, current_url, attempt.location, hops);

        current_headers = try redirectHeaders(arena, current_headers, policy.forward_sensitive_headers);
        if (attempt.status == 303) {
            current_method = "GET";
            current_body_len = 0;
            current_content_type = "";
            current_accept = "";
            use_get_head = true;
            expect_enabled = false;
        } else if (!use_get_head and current_body_len > 0) {
            body.reset_fn(body.state) catch return error.RedirectDenied;
        }
        current_url = next_url;
        hops += 1;
    }
}

// --- P5M5 S7: incremental HTTP response-head parser (handshake/101) --------
//
// Header split/carry is owned here. Callers feed arbitrary chunks; the parser
// retains a bounded 8 KiB head buffer and returns `done` as soon as the first
// CRLFCRLF header terminator is seen. `consumed` reports how many bytes of the
// current chunk belonged to the header so callers can keep trailing bytes
// (for example the first WebSocket frame) for the next protocol layer. The
// parsed Response is arena-owned (status, headers, empty body) and the caller
// validates status/upgrade headers. Errors are sticky-terminal.

pub const HeadFeedStatus = enum(u8) { need_more, done };

pub const HeadParser = struct {
    buf: [MAX_HEADER_BLOCK]u8,
    len: usize,
    done: bool,
    err_code: u8,
};

pub fn headParserInit() HeadParser {
    return HeadParser{
        .buf = undefined,
        .len = 0,
        .done = false,
        .err_code = 0,
    };
}

fn headErrCode(e: HttpError) u8 {
    if (e == error.OutOfMemory) return 1;
    if (e == error.TooLarge) return 3;
    return 2;
}

fn headErrOfCode(c: u8) HttpError {
    if (c == 1) return error.OutOfMemory;
    if (c == 3) return error.TooLarge;
    return error.BadResponse;
}

fn headStatus(v: HeadFeedStatus) HttpError!HeadFeedStatus {
    var x: HeadFeedStatus = v;
    return x;
}

pub fn headParserFeed(p: *HeadParser, arena: *std.arena.Arena, chunk: []const u8, out: *Response, consumed: *usize) HttpError!HeadFeedStatus {
    if (p.err_code != 0) return headErrOfCode(p.err_code);
    if (p.done) {
        consumed.* = 0;
        return headStatus(.done);
    }
    var idx: usize = 0;
    while (idx < chunk.len) : (idx += 1) {
        if (p.len >= MAX_HEADER_BLOCK) {
            p.err_code = headErrCode(error.TooLarge);
            return error.TooLarge;
        }
        p.buf[p.len] = chunk[idx];
        p.len += 1;
        if (p.len >= 4) {
            if (p.buf[p.len - 4] == '\r' and p.buf[p.len - 3] == '\n' and p.buf[p.len - 2] == '\r' and p.buf[p.len - 1] == '\n') {
                consumed.* = idx + 1;
                const copy = allocBytes(arena, p.len) catch |e| {
                    p.err_code = headErrCode(e);
                    return e;
                };
                copyBytes(copy, p.buf[0..p.len]);
                const pr = parseResponse(arena, copy) catch |e| {
                    p.err_code = headErrCode(e);
                    return e;
                };
                out.* = pr;
                p.done = true;
                return headStatus(.done);
            }
        }
    }
    consumed.* = chunk.len;
    return headStatus(.need_more);
}
