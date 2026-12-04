// std_http1.zig — Z98 std lib: allocation-free HTTP/1.1 request tokenizer and
// nonblocking response writer (P5-M2 design §8.1).
//
// parseRequest is a single-pass, zero-copy tokenizer: every returned slice is a
// view into the caller's buffer. It accepts only CRLF line endings, caps the
// header block at 8 KiB, and returns `null` (not an error) while the header
// block is incomplete. The response writer appends into a caller-provided `out`
// buffer and drains it through `Conn.send`; a short send advances `sent`, a
// WouldBlock sets `want_write`, and `flush` is re-driven on FD_WRITE.
//
// Caller-chunking contract for the writer: each writeStatus/writeHeader/
// endHeaders/writeBody call must pass at most `out.len` bytes. An append is
// all-or-nothing: if it cannot fit the whole chunk, it flushes first; a
// WouldBlock propagates before any byte of that chunk is copied. The caller
// only resumes with `flush` (never re-appends the already-buffered bytes), then
// retries the same chunk. Bodies larger than `out` are streamed by looping
// chunks and flushing, which is what "download through an out smaller than the
// body" means in §8.1.
//
// HEAD responses must not carry a body. `Conn` deliberately has no method field
// (the §8.1 surface is fixed), so the caller that parsed a HEAD request writes
// status/headers only and never calls writeBody.
//
// Z98: free functions only, no generics, strict @intCast, switch needs else.

const net = @import("std_net.zig");

pub const HttpError = error{
    BadRequest,
    HeaderTooLarge,
    UnsupportedMethod,
    UnsupportedVersion,
    LengthRequired,
    UnsupportedTransferEncoding,
    ExpectationFailed,
    WouldBlock,
    OutputFull,
    SendFailed,
    Closed,
};

pub const Request = struct {
    method: []const u8,
    path: []const u8,
    query: []const u8,
    content_length: i64,
    boundary: []const u8,
    expect_continue: bool,
    keep_alive: bool,
};

pub const SendFn = fn (*Conn, []const u8) HttpError!usize;

pub const Conn = struct {
    fd: net.Socket,
    out: []u8,
    used: usize,
    sent: usize,
    want_write: bool,
    closed: bool,
    send: SendFn,
};

const MAX_HEADER_BLOCK: usize = 8192;
const MAX_I64_U: u64 = 9223372036854775807;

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

fn findLastByte(s: []const u8, c: u8) usize {
    var i: usize = s.len;
    while (i > 0) {
        i -= 1;
        if (s[i] == c) return i;
    }
    return s.len;
}

fn trimOws(s: []const u8) []const u8 {
    var a: usize = 0;
    while (a < s.len and (s[a] == ' ' or s[a] == '\t')) : (a += 1) {}
    var b: usize = s.len;
    while (b > a and (s[b - 1] == ' ' or s[b - 1] == '\t')) : (b -= 1) {}
    return s[a..b];
}

// Any LF whose predecessor is not CR is a bare LF (and therefore BadRequest).
fn hasBareLf(s: []const u8) bool {
    var i: usize = 0;
    while (i < s.len) : (i += 1) {
        if (s[i] == '\n' and (i == 0 or s[i - 1] != '\r')) return true;
    }
    return false;
}

// Any CR not followed by LF breaks the CRLF-only rule. Only used on a complete
// header block; an incomplete buffer may legitimately end with a partial CR.
fn hasBareCr(s: []const u8) bool {
    var i: usize = 0;
    while (i < s.len) : (i += 1) {
        if (s[i] == '\r' and (i + 1 >= s.len or s[i + 1] != '\n')) return true;
    }
    return false;
}

// --- request header parsing --------------------------------------------------

fn parseContentLength(v: []const u8) HttpError!i64 {
    if (v.len == 0) return error.BadRequest;
    var acc: u64 = 0;
    var i: usize = 0;
    while (i < v.len) : (i += 1) {
        const c = v[i];
        if (c < '0' or c > '9') return error.BadRequest;
        const d: u64 = @intCast(u64, c - 48);
        if (acc > (MAX_I64_U - d) / 10) return error.BadRequest;
        acc = acc * 10 + d;
    }
    return @intCast(i64, acc);
}

// Extract a boundary parameter from a Content-Type value. Only the
// multipart/form-data media type is considered; a quoted value is unquoted by
// slicing out the interior characters. Missing boundary yields "".
fn extractBoundary(value: []const u8) []const u8 {
    const media = "multipart/form-data";
    if (value.len < media.len) return value[0..0];
    if (!eqIgnoreCase(value[0..media.len], media)) return value[0..0];

    var i: usize = media.len;
    while (i < value.len) {
        while (i < value.len and value[i] != ';') : (i += 1) {}
        if (i >= value.len) break;
        i += 1;
        while (i < value.len and (value[i] == ' ' or value[i] == '\t')) : (i += 1) {}

        const name_start = i;
        while (i < value.len and value[i] != '=' and value[i] != ';') : (i += 1) {}
        const name = trimOws(value[name_start..i]);
        if (i >= value.len or value[i] != '=') continue;
        i += 1;
        while (i < value.len and (value[i] == ' ' or value[i] == '\t')) : (i += 1) {}

        var param: []const u8 = value[0..0];
        if (i < value.len and value[i] == '"') {
            i += 1;
            const qs = i;
            while (i < value.len and value[i] != '"') : (i += 1) {}
            param = value[qs..i];
            if (i < value.len) i += 1;
        } else {
            const vs = i;
            while (i < value.len and value[i] != ';') : (i += 1) {}
            param = trimOws(value[vs..i]);
        }
        if (eqIgnoreCase(name, "boundary")) return param;
    }
    return value[0..0];
}

pub fn parseRequest(buf: []const u8, out: *Request) HttpError!?usize {
    const sep = findFrom(buf, "\r\n\r\n", 0);
    if (sep >= buf.len) {
        const lim: usize = if (buf.len > MAX_HEADER_BLOCK) MAX_HEADER_BLOCK else buf.len;
        if (hasBareLf(buf[0..lim])) return error.BadRequest;
        if (buf.len >= MAX_HEADER_BLOCK) return error.HeaderTooLarge;
        return null;
    }

    const end = sep + 4;
    if (end > MAX_HEADER_BLOCK) return error.HeaderTooLarge;
    if (hasBareLf(buf[0..end])) return error.BadRequest;
    if (hasBareCr(buf[0..end])) return error.BadRequest;

    const line_end = findFrom(buf, "\r\n", 0);
    if (line_end == 0 or line_end > sep) return error.BadRequest;
    const line = buf[0..line_end];

    const sp1 = findFrom(line, " ", 0);
    if (sp1 >= line.len) return error.BadRequest;
    const sp2 = findLastByte(line, ' ');
    if (sp2 <= sp1) return error.BadRequest;

    const method = line[0..sp1];
    const target = line[sp1 + 1 .. sp2];
    const version = line[sp2 + 1 ..];
    if (method.len == 0 or target.len == 0 or version.len == 0) return error.BadRequest;
    if (!eqBytes(method, "GET") and !eqBytes(method, "HEAD") and !eqBytes(method, "POST")) {
        return error.UnsupportedMethod;
    }
    if (!eqBytes(version, "HTTP/1.0") and !eqBytes(version, "HTTP/1.1")) {
        return error.UnsupportedVersion;
    }

    var path: []const u8 = target;
    var query: []const u8 = target[0..0];
    const q = findFrom(target, "?", 0);
    if (q < target.len) {
        path = target[0..q];
        query = target[q + 1 ..];
    }

    var content_length: i64 = 0;
    var have_cl: bool = false;
    var boundary: []const u8 = buf[0..0];
    var expect_continue: bool = false;

    var pos = line_end + 2;
    while (pos < sep) {
        const le = findFrom(buf, "\r\n", pos);
        if (le > sep) return error.BadRequest;
        const hline = buf[pos..le];
        const colon = findFrom(hline, ":", 0);
        if (colon == 0 or colon >= hline.len) return error.BadRequest;
        const name = hline[0..colon];
        const value = trimOws(hline[colon + 1 ..]);

        if (eqIgnoreCase(name, "content-length")) {
            content_length = try parseContentLength(value);
            have_cl = true;
        } else if (eqIgnoreCase(name, "transfer-encoding")) {
            if (containsIgnoreCase(value, "chunked")) return error.UnsupportedTransferEncoding;
        } else if (eqIgnoreCase(name, "expect")) {
            if (eqIgnoreCase(value, "100-continue")) {
                expect_continue = true;
            } else {
                return error.ExpectationFailed;
            }
        } else if (eqIgnoreCase(name, "content-type")) {
            const b = extractBoundary(value);
            if (b.len > 0) boundary = b;
        }
        pos = le + 2;
    }

    if (eqBytes(method, "POST") and !have_cl) return error.LengthRequired;

    out.* = Request{
        .method = method,
        .path = path,
        .query = query,
        .content_length = content_length,
        .boundary = boundary,
        .expect_continue = expect_continue,
        .keep_alive = false,
    };
    return end;
}

// --- nonblocking response writer --------------------------------------------

fn sendMemory(w: *Conn, data: []const u8) HttpError!usize {
    _ = w;
    return data.len;
}

fn sendSocket(w: *Conn, data: []const u8) HttpError!usize {
    const n = net.sendNonBlocking(&w.fd, data) catch |e| {
        if (e == error.WouldBlock) return error.WouldBlock;
        return error.SendFailed;
    };
    return n;
}

pub fn connMemory(out: []u8) Conn {
    return Conn{
        .fd = -1,
        .out = out,
        .used = 0,
        .sent = 0,
        .want_write = false,
        .closed = false,
        .send = sendMemory,
    };
}

pub fn connSocket(fd: net.Socket, out: []u8) Conn {
    return Conn{
        .fd = fd,
        .out = out,
        .used = 0,
        .sent = 0,
        .want_write = false,
        .closed = false,
        .send = sendSocket,
    };
}

pub fn connWithSend(out: []u8, send: SendFn) Conn {
    return Conn{
        .fd = -1,
        .out = out,
        .used = 0,
        .sent = 0,
        .want_write = false,
        .closed = false,
        .send = send,
    };
}

fn compact(w: *Conn) void {
    if (w.sent == 0) return;
    const n = w.used - w.sent;
    var i: usize = 0;
    while (i < n) : (i += 1) {
        w.out[i] = w.out[w.sent + i];
    }
    w.used = n;
    w.sent = 0;
}

// All-or-nothing append for one caller chunk. A chunk larger than `out` is
// OutputFull; the caller-chunking contract (pinned in §8.1 usage) is that each
// writeBody call passes at most `out.len` bytes and retries the same chunk after
// a WouldBlock. If the buffer cannot fit the whole chunk after compaction, flush
// is attempted; a WouldBlock propagates before any byte of this chunk is copied,
// so no body byte is ever silently lost.
fn append(w: *Conn, bytes: []const u8) HttpError!void {
    if (w.closed) return error.Closed;
    if (bytes.len > w.out.len) return error.OutputFull;
    while (true) {
        compact(w);
        if (w.out.len - w.used >= bytes.len) break;
        try flush(w);
    }
    var i: usize = 0;
    while (i < bytes.len) : (i += 1) {
        w.out[w.used + i] = bytes[i];
    }
    w.used += bytes.len;
}

pub fn flush(w: *Conn) HttpError!void {
    if (w.closed) return error.Closed;
    if (w.sent == w.used) {
        w.sent = 0;
        w.used = 0;
        w.want_write = false;
        return;
    }
    const n = w.send(w, w.out[w.sent..w.used]) catch |e| {
        if (e == error.WouldBlock) {
            w.want_write = true;
            return error.WouldBlock;
        }
        return e;
    };
    if (n == 0) return error.Closed;
    w.sent += n;
    if (w.sent >= w.used) {
        w.sent = 0;
        w.used = 0;
    }
    w.want_write = false;
}

fn appendStatusDigits(w: *Conn, code: u16) HttpError!void {
    var tmp: [3]u8 = undefined;
    var v: u16 = code;
    tmp[2] = '0' + @intCast(u8, v % 10);
    v = v / 10;
    tmp[1] = '0' + @intCast(u8, v % 10);
    v = v / 10;
    tmp[0] = '0' + @intCast(u8, v % 10);
    try append(w, tmp[0..]);
}

pub fn writeStatus(w: *Conn, code: u16, reason: []const u8) HttpError!void {
    try append(w, "HTTP/1.1 ");
    try appendStatusDigits(w, code);
    try append(w, " ");
    try append(w, reason);
    try append(w, "\r\n");
}

pub fn writeHeader(w: *Conn, name: []const u8, value: []const u8) HttpError!void {
    try append(w, name);
    try append(w, ": ");
    try append(w, value);
    try append(w, "\r\n");
}

pub fn endHeaders(w: *Conn) HttpError!void {
    try append(w, "\r\n");
}

pub fn writeBody(w: *Conn, bytes: []const u8) HttpError!void {
    try append(w, bytes);
}
