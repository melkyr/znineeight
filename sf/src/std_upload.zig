// std_upload.zig — Z98 std lib: shared resumable upload substrate (M4C Task 7).
//
// Contract: the caller supplies an UploadSource whose read_fn streams file
// bytes; this module never materializes the whole file. `chunk_size=0` is a
// single streamed PUT (Internet Archive) with the exact total as Content-Length;
// `chunk_size=262144` is the YouTube resumable-chunk form with
// `Content-Range: bytes <start>-<end>/<total>`. 64-bit lengths/offsets are kept
// in lo/hi u32 pairs on the wire and combined into i64 locals only.
//
// A single PUT at/above 4 GiB cannot be expressed through std_http's 32-bit
// `body_len`; chunk_size=0 with total_hi != 0 returns TooLarge BEFORE any
// request and never truncates into usize. Resume state is version=1 with a
// 4-byte std_state.crc32; encodeState/decodeState are the caller's persistence
// seam and decodeState rolls back (does not touch *state) on a bad CRC.
//
// Transient failures retry under the deterministic 1s/2s/4s/8s/16s/32s/60s
// ladder plus deterministic jitter; the chunk body is buffered from the caller
// arena so a retry or a 308 Range resume never re-reads the source. 4xx (and a
// read error.NonRetryable) aborts as NonRetryable. There is no redirect
// behavior: a 308 is a resume ack, any other 3xx is non-retryable. A 308 whose
// `Range` does not advance the confirmed offset counts as a failed attempt on
// the same MAX_ATTEMPTS ladder, so a server stuck on one Range fails closed
// (HttpFailed) instead of looping forever.
//
// redactHeader/redactUrl produce credential-free text for logs and crash state.
// The module has no logging of its own; it never formats a URL or header value
// into an error.
//
// Z98: free functions only, no generics, strict @intCast, switch needs else.

const arena_mod = @import("std_arena.zig");
const http = @import("std_http.zig");
const time_mod = @import("std_time.zig");
const state_mod = @import("std_state.zig");

pub const UploadError = error{ ReadFailed, BadState, HttpFailed, NonRetryable, ResumeMismatch, TooLarge };

pub const UploadSource = struct {
    ctx: *void,
    read_fn: fn (*void, []u8) UploadError!usize,
    reset_fn: fn (*void) UploadError!void,
    total_lo: u32,
    total_hi: u32,
};

pub const UploadRedirect = struct {
    factory: *http.TransportFactory,
    policy: http.RedirectPolicy,
};

pub const UploadState = struct {
    version: u8,
    offset_lo: u32,
    offset_hi: u32,
    attempts: u8,
    next_delay_ms: u32,
};

pub const UploadResult = struct {
    location: [2048]u8,
    location_len: usize,
};

// Explicit backoff sleep seam: the fixture supplies an UploadIo with a
// recorder. Production callers get the real std_time.sleepMs via the default.
pub const UploadIo = struct {
    sleep_fn: fn (u32) void,
};

pub fn uploadIoDefault() UploadIo {
    return UploadIo{ .sleep_fn = time_mod.sleepMs };
}

const STATE_VERSION: u8 = 1;
const STATE_BODY: usize = 14;
const STATE_TOTAL: usize = 18;
const MAX_ATTEMPTS: u8 = 7;
const MAX_LOCATION: usize = 2048;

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

fn findFrom(hay: []const u8, needle: []const u8, from: usize) usize {
    if (needle.len == 0) return from;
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

fn putBytes(out: []u8, pos: *usize, bytes: []const u8) bool {
    if (pos.* + bytes.len > out.len) return false;
    var i: usize = 0;
    while (i < bytes.len) : (i += 1) out[pos.* + i] = bytes[i];
    pos.* += bytes.len;
    return true;
}

fn putByte(out: []u8, pos: *usize, b: u8) bool {
    if (pos.* + 1 > out.len) return false;
    out[pos.*] = b;
    pos.* += 1;
    return true;
}

// --- 64-bit lo/hi reassembly -------------------------------------------------

pub fn totalFromHiLo(lo: u32, hi: u32) i64 {
    return (@intCast(i64, hi) << 32) | @intCast(i64, lo);
}

fn stateOffset(state: *const UploadState) i64 {
    return (@intCast(i64, state.offset_hi) << 32) | @intCast(i64, state.offset_lo);
}

fn setStateOffset(state: *UploadState, off: i64) void {
    state.offset_lo = @intCast(u32, off & 4294967295);
    state.offset_hi = @intCast(u32, (off >> 32) & 4294967295);
}

// --- deterministic backoff ---------------------------------------------------

// 1s/2s/4s/8s/16s/32s/60s with deterministic jitter (attempt*137 mod 334 ms),
// capped at the 7th rung. Pure: no clock, no randomness.
pub fn backoffDelayMs(attempts: u8) u32 {
    var a: u32 = @intCast(u32, attempts);
    if (a == 0) a = 1;
    if (a > 7) a = 7;
    var base: u32 = 60000;
    if (a == 1) {
        base = 1000;
    } else if (a == 2) {
        base = 2000;
    } else if (a == 3) {
        base = 4000;
    } else if (a == 4) {
        base = 8000;
    } else if (a == 5) {
        base = 16000;
    } else if (a == 6) {
        base = 32000;
    }
    const jitter: u32 = (a * 137) % 334;
    return base + jitter;
}

fn bumpBackoff(state: *UploadState) void {
    if (state.attempts < MAX_ATTEMPTS) state.attempts += 1;
    if (state.attempts == 0) state.attempts = 1;
    state.next_delay_ms = backoffDelayMs(state.attempts);
}

// Sleep for the next rung; false when the ladder is exhausted.
fn sleepBackoff(io: *const UploadIo, state: *UploadState) bool {
    if (state.attempts >= MAX_ATTEMPTS) return false;
    state.attempts += 1;
    state.next_delay_ms = backoffDelayMs(state.attempts);
    io.sleep_fn(state.next_delay_ms);
    return true;
}

// --- resume-state CRC (std_state) -------------------------------------------

fn putU32LE(out: []u8, at: usize, v: u32) void {
    out[at] = @intCast(u8, v & 255);
    out[at + 1] = @intCast(u8, (v >> 8) & 255);
    out[at + 2] = @intCast(u8, (v >> 16) & 255);
    out[at + 3] = @intCast(u8, v >> 24);
}

fn getU32LE(bytes: []const u8, at: usize) u32 {
    return @intCast(u32, bytes[at]) |
        (@intCast(u32, bytes[at + 1]) << 8) |
        (@intCast(u32, bytes[at + 2]) << 16) |
        (@intCast(u32, bytes[at + 3]) << 24);
}

// Serialize the fixed 14-byte body plus its 4-byte std_state CRC-32. Returns the
// byte count written, or null when `out` is too small.
pub fn encodeState(state: *const UploadState, out: []u8) ?usize {
    if (out.len < STATE_TOTAL) return null;
    out[0] = state.version;
    putU32LE(out, 1, state.offset_lo);
    putU32LE(out, 5, state.offset_hi);
    out[9] = state.attempts;
    putU32LE(out, 10, state.next_delay_ms);
    putU32LE(out, 14, state_mod.crc32(out[0..STATE_BODY]));
    return STATE_TOTAL;
}

// Verify the CRC and version, then replace *state. A bad CRC/version returns
// BadState and leaves *state untouched (rollback).
pub fn decodeState(bytes: []const u8, state: *UploadState) UploadError!void {
    if (bytes.len < STATE_TOTAL) return error.BadState;
    const body = bytes[0..STATE_BODY];
    if (state_mod.crc32(body) != getU32LE(bytes, 14)) return error.BadState;
    const ver = bytes[0];
    if (ver != STATE_VERSION) return error.BadState;
    const tmp = UploadState{
        .version = ver,
        .offset_lo = getU32LE(bytes, 1),
        .offset_hi = getU32LE(bytes, 5),
        .attempts = bytes[9],
        .next_delay_ms = getU32LE(bytes, 10),
    };
    state.* = tmp;
}

// --- source readers ----------------------------------------------------------

// Streaming source shim for std_http.RequestSource. Non-retryable source errors
// are remembered and surfaced by uploadStream as NonRetryable.
const DirectShim = struct {
    source: *UploadSource,
    remain: usize,
    err_kind: u8,
};

fn directRead(state: *void, dst: []u8) http.HttpError!usize {
    var d: *DirectShim = @ptrCast(*DirectShim, state);
    if (d.remain == 0) return 0;
    var want: usize = dst.len;
    if (want > d.remain) want = d.remain;
    if (want == 0) return 0;
    const n = d.source.read_fn(d.source.ctx, dst[0..want]) catch |e| {
        if (e == error.NonRetryable) {
            d.err_kind = 2;
        } else {
            d.err_kind = 1;
        }
        return error.BadResponse;
    };
    if (n == 0) {
        d.err_kind = 1;
        return error.BadResponse;
    }
    if (n > want) {
        d.err_kind = 1;
        return error.BadResponse;
    }
    d.remain -= n;
    return n;
}

// Replayable source shim for std_http.ReplaySource. The body is bounded by
// body_len; reset_fn rewinds the caller source and refills the remain counter
// before every redirect replay.
const ReplayShim = struct {
    source: *UploadSource,
    body_len: usize,
    remain: usize,
    err_kind: u8,
};

fn replayRead(state: *void, dst: []u8) http.HttpError!usize {
    var r: *ReplayShim = @ptrCast(*ReplayShim, state);
    if (r.remain == 0) return 0;
    var want: usize = dst.len;
    if (want > r.remain) want = r.remain;
    if (want == 0) return 0;
    const n = r.source.read_fn(r.source.ctx, dst[0..want]) catch |e| {
        if (e == error.NonRetryable) {
            r.err_kind = 2;
        } else {
            r.err_kind = 1;
        }
        return error.BadResponse;
    };
    if (n == 0) {
        r.err_kind = 1;
        return error.BadResponse;
    }
    if (n > want) {
        r.err_kind = 1;
        return error.BadResponse;
    }
    r.remain -= n;
    return n;
}

fn replayReset(state: *void) http.HttpError!void {
    var r: *ReplayShim = @ptrCast(*ReplayShim, state);
    r.err_kind = 0;
    r.remain = r.body_len;
    r.source.reset_fn(r.source.ctx) catch |e| {
        if (e == error.NonRetryable) {
            r.err_kind = 2;
        } else {
            r.err_kind = 1;
        }
        return error.BadResponse;
    };
}

// Buffered chunk reader for the chunked path. The chunk bytes were already read
// from UploadSource (mapping its errors) before any request.
const BufSrc = struct {
    data: []const u8,
    pos: usize,
};

fn bufRead(state: *void, dst: []u8) http.HttpError!usize {
    var b: *BufSrc = @ptrCast(*BufSrc, state);
    const remain = b.data.len - b.pos;
    if (remain == 0) return 0;
    var n: usize = remain;
    if (n > dst.len) n = dst.len;
    var i: usize = 0;
    while (i < n) : (i += 1) dst[i] = b.data[b.pos + i];
    b.pos += n;
    return n;
}

// Fill `dst` through the std_http-shim error mapping: every source read is a
// DirectShim read, so error.NonRetryable is preserved and everything else is a
// ReadFailed.
fn fillBuffered(src: *UploadSource, dst: []u8) UploadError!void {
    var shim = DirectShim{ .source = src, .remain = dst.len, .err_kind = 0 };
    var got: usize = 0;
    while (got < dst.len) {
        const n = directRead(@ptrCast(*void, &shim), dst[got..]) catch {
            if (shim.err_kind == 2) return error.NonRetryable;
            return error.ReadFailed;
        };
        if (n == 0) return error.ReadFailed;
        got += n;
    }
}

fn skipSource(src: *UploadSource, amount: i64) UploadError!void {
    var scratch: [512]u8 = undefined;
    var left = amount;
    while (left > 0) {
        var want: usize = scratch.len;
        if (left < @intCast(i64, want)) want = @intCast(usize, left);
        try fillBuffered(src, scratch[0..want]);
        left -= @intCast(i64, want);
    }
}

fn discardWrite(state: *void, data: []const u8) http.HttpError!void {
    _ = state;
    _ = data;
    return;
}

// --- Content-Range -----------------------------------------------------------

fn appendI64(out: []u8, pos: *usize, v: i64) bool {
    if (v < 0) return false;
    var tmp: [20]u8 = undefined;
    var n: usize = 0;
    var x = v;
    if (x == 0) {
        tmp[0] = '0';
        n = 1;
    }
    while (x > 0) : (x = x / 10) {
        tmp[n] = @intCast(u8, x % 10 + 48);
        n += 1;
    }
    if (pos.* + n > out.len) return false;
    var i: usize = 0;
    while (i < n) : (i += 1) out[pos.* + i] = tmp[n - 1 - i];
    pos.* += n;
    return true;
}

fn makeContentRange(out: []u8, start: i64, end: i64, total: i64) ?usize {
    var p: usize = 0;
    if (!putBytes(out, &p, "bytes ")) return null;
    if (!appendI64(out, &p, start)) return null;
    if (!putByte(out, &p, '-')) return null;
    if (!appendI64(out, &p, end)) return null;
    if (!putByte(out, &p, '/')) return null;
    if (!appendI64(out, &p, total)) return null;
    return p;
}

// Parse `Range: bytes=<start>-<end>` (or `bytes <start>-<end>`), returning the
// confirmed byte count (end+1), or -1 when malformed.
fn parseRange(value: []const u8) i64 {
    var p: usize = 0;
    if (value.len >= 6 and eqIgnoreCase(value[0..6], "bytes=")) {
        p = 6;
    } else if (value.len >= 6 and eqIgnoreCase(value[0..6], "bytes ")) {
        p = 6;
    }
    var start: i64 = 0;
    var any = false;
    while (p < value.len and value[p] >= '0' and value[p] <= '9') : (p += 1) {
        if (start > 900000000000000000) return -1;
        start = start * 10 + @intCast(i64, value[p] - 48);
        any = true;
    }
    if (!any) return -1;
    if (p >= value.len or value[p] != '-') return -1;
    p += 1;
    var end: i64 = 0;
    var any2 = false;
    while (p < value.len and value[p] >= '0' and value[p] <= '9') : (p += 1) {
        if (end > 900000000000000000) return -1;
        end = end * 10 + @intCast(i64, value[p] - 48);
        any2 = true;
    }
    if (!any2) return -1;
    if (end < start) return -1;
    return end + 1;
}

// --- response helpers --------------------------------------------------------

fn findHeader(resp: http.Response, name: []const u8) []const u8 {
    var i: usize = 0;
    while (i < resp.headers.len) : (i += 1) {
        if (eqIgnoreCase(resp.headers[i].name, name)) return resp.headers[i].value;
    }
    return "";
}

fn isSuccess(status: u16) bool {
    return status >= 200 and status < 300;
}

fn isTransient(status: u16) bool {
    return status == 429 or (status >= 500 and status < 600);
}

fn copyLocation(out: *UploadResult, value: []const u8) UploadError!void {
    if (value.len > MAX_LOCATION) return error.TooLarge;
    var i: usize = 0;
    while (i < value.len) : (i += 1) out.location[i] = value[i];
    out.location_len = value.len;
}

// PUT uses the dedicated streaming helper; any other token uses the generic
// request-body helper (Task 1 surface). Accept is left empty intentionally.
fn doRequest(t: *http.HttpTransport, method: []const u8, url: []const u8, headers: []const http.Header, content_type: []const u8, body_len: usize, body: *http.RequestSource, sink: *http.ResponseSink, arena: *arena_mod.Arena, head: *http.Response) !void {
    if (eqBytes(method, "PUT")) {
        return http.httpPutStreamBodyOver(arena, t, url, headers, body_len, content_type, "", body, sink, head);
    }
    return http.httpRequestBodyOver(arena, t, method, url, headers, body_len, content_type, "", body, sink, head);
}

// --- credential redaction ----------------------------------------------------

fn sensitiveHeader(name: []const u8) bool {
    if (eqIgnoreCase(name, "authorization")) return true;
    if (eqIgnoreCase(name, "proxy-authorization")) return true;
    if (eqIgnoreCase(name, "cookie")) return true;
    if (eqIgnoreCase(name, "set-cookie")) return true;
    if (eqIgnoreCase(name, "x-upos-auth")) return true;
    if (eqIgnoreCase(name, "x-api-key")) return true;
    return false;
}

fn sensitiveQuery(key: []const u8) bool {
    if (eqIgnoreCase(key, "token")) return true;
    if (eqIgnoreCase(key, "access_token")) return true;
    if (eqIgnoreCase(key, "refresh_token")) return true;
    if (eqIgnoreCase(key, "key")) return true;
    if (eqIgnoreCase(key, "secret")) return true;
    if (eqIgnoreCase(key, "sig")) return true;
    if (eqIgnoreCase(key, "signature")) return true;
    if (eqIgnoreCase(key, "password")) return true;
    if (eqIgnoreCase(key, "apikey")) return true;
    if (eqIgnoreCase(key, "api_key")) return true;
    if (eqIgnoreCase(key, "auth")) return true;
    return false;
}

pub fn redactHeader(name: []const u8, value: []const u8, out: []u8) ?[]const u8 {
    var p: usize = 0;
    if (!putBytes(out, &p, name)) return null;
    if (!putBytes(out, &p, ": ")) return null;
    if (sensitiveHeader(name)) {
        if (!putBytes(out, &p, "REDACTED")) return null;
    } else {
        if (!putBytes(out, &p, value)) return null;
    }
    return out[0..p];
}

pub fn redactUrl(url: []const u8, out: []u8) ?[]const u8 {
    var p: usize = 0;
    var auth_start: usize = 0;
    const sep = findFrom(url, "://", 0);
    if (sep < url.len) {
        if (!putBytes(out, &p, url[0 .. sep + 3])) return null;
        auth_start = sep + 3;
    }
    var auth_end = auth_start;
    while (auth_end < url.len and url[auth_end] != '/' and url[auth_end] != '?' and url[auth_end] != '#') : (auth_end += 1) {}

    var at = auth_end;
    var k = auth_start;
    while (k < auth_end) : (k += 1) {
        if (url[k] == '@') at = k;
    }
    if (at < auth_end) {
        if (!putBytes(out, &p, "REDACTED@")) return null;
        if (!putBytes(out, &p, url[at + 1 .. auth_end])) return null;
    } else {
        if (!putBytes(out, &p, url[auth_start..auth_end])) return null;
    }

    var q = auth_end;
    while (q < url.len and url[q] != '?' and url[q] != '#') : (q += 1) {}
    if (!putBytes(out, &p, url[auth_end..q])) return null;

    if (q < url.len and url[q] == '?') {
        if (!putByte(out, &p, '?')) return null;
        q += 1;
        while (q <= url.len) {
            var e = q;
            while (e < url.len and url[e] != '&' and url[e] != '#') : (e += 1) {}
            var eqpos = e;
            var t = q;
            while (t < e) : (t += 1) {
                if (url[t] == '=') {
                    eqpos = t;
                    break;
                }
            }
            if (eqpos < e and sensitiveQuery(url[q..eqpos])) {
                if (!putBytes(out, &p, url[q..eqpos])) return null;
                if (!putBytes(out, &p, "=REDACTED")) return null;
            } else {
                if (!putBytes(out, &p, url[q..e])) return null;
            }
            if (e < url.len and url[e] == '&') {
                if (!putByte(out, &p, '&')) return null;
                q = e + 1;
            } else {
                q = e;
                break;
            }
        }
    }

    if (q < url.len) {
        if (!putBytes(out, &p, url[q..])) return null;
    }
    return out[0..p];
}

// --- upload driver -----------------------------------------------------------

// Single-PUT IA path with 307/308 redirect/replay. The caller source is wrapped
// in a replayable std_http.ReplaySource; state offset must be 0 and the file must
// fit std_http's 32-bit body length (total_hi == 0), otherwise the request is
// rejected before any read. Existing uploadStream chunked 308 resume is unchanged.
pub fn uploadPutRedirect(factory: *http.TransportFactory, method: []const u8, url: []const u8, headers: []const http.Header, content_type: []const u8, source: *UploadSource, state: *UploadState, arena: *arena_mod.Arena, out: *UploadResult, redirect: *UploadRedirect) UploadError!void {
    out.location_len = 0;
    if (state.version != STATE_VERSION) return error.BadState;
    if (source.total_hi != 0) return error.TooLarge;
    if (stateOffset(state) != 0) return error.ResumeMismatch;

    const total: i64 = totalFromHiLo(source.total_lo, source.total_hi);
    if (total < 0) return error.ResumeMismatch;
    const body_len: usize = @intCast(usize, total);

    var shim = ReplayShim{ .source = source, .body_len = body_len, .remain = body_len, .err_kind = 0 };
    var replay = http.ReplaySource{
        .state = @ptrCast(*void, &shim),
        .read_fn = replayRead,
        .reset_fn = replayReset,
    };

    var sink_state: u8 = 0;
    var sink = http.ResponseSink{ .state = @ptrCast(*void, &sink_state), .write_fn = discardWrite };
    var no_headers: [1]http.Header = undefined;
    var no_body: [1]u8 = undefined;
    var head = http.Response{ .status = 0, .headers = no_headers[0..0], .body = no_body[0..0] };

    var call_ok = true;
    http.httpRequestBodyRedirectOver(arena, factory, method, url, headers, body_len, content_type, "", &replay, redirect.policy, &sink, &head) catch |e| {
        if (e == error.RedirectDenied) return error.NonRetryable;
        call_ok = false;
    };
    if (!call_ok) {
        if (shim.err_kind == 2) return error.NonRetryable;
        if (shim.err_kind == 1) return error.ReadFailed;
        bumpBackoff(state);
        return error.HttpFailed;
    }

    if (isSuccess(head.status)) {
        const loc = findHeader(head, "Location");
        if (loc.len > 0) try copyLocation(out, loc);
        setStateOffset(state, total);
        state.attempts = 0;
        state.next_delay_ms = 0;
        return;
    }
    if (head.status == 308) return error.ResumeMismatch;
    if (isTransient(head.status)) {
        bumpBackoff(state);
        return error.HttpFailed;
    }
    return error.NonRetryable;
}

pub fn uploadStream(t: *http.HttpTransport, method: []const u8, url: []const u8, headers: []const http.Header, content_type: []const u8, source: *UploadSource, state: *UploadState, chunk_size: usize, arena: *arena_mod.Arena, out: *UploadResult) UploadError!void {
    var io = uploadIoDefault();
    return uploadStreamWith(&io, t, method, url, headers, content_type, source, state, chunk_size, arena, out);
}

pub fn uploadStreamWith(io: *const UploadIo, t: *http.HttpTransport, method: []const u8, url: []const u8, headers: []const http.Header, content_type: []const u8, source: *UploadSource, state: *UploadState, chunk_size: usize, arena: *arena_mod.Arena, out: *UploadResult) UploadError!void {
    out.location_len = 0;
    if (state.version != STATE_VERSION) return error.BadState;

    // IA single PUT cannot carry >= 4 GiB through std_http's 32-bit body_len.
    // Reject before any read or request; never truncate hi into usize.
    if (chunk_size == 0 and source.total_hi != 0) return error.TooLarge;

    const total: i64 = totalFromHiLo(source.total_lo, source.total_hi);
    var off: i64 = stateOffset(state);
    if (off < 0 or off > total) return error.ResumeMismatch;

    var sink_state: u8 = 0;
    var sink = http.ResponseSink{ .state = @ptrCast(*void, &sink_state), .write_fn = discardWrite };
    var no_headers: [1]http.Header = undefined;
    var no_body: [1]u8 = undefined;

    if (chunk_size == 0) {
        const remain64 = total - off;
        if (remain64 < 0) return error.ResumeMismatch;
        const body_len: usize = @intCast(usize, remain64);
        if (off > 0) try skipSource(source, off);

        var shim = DirectShim{ .source = source, .remain = body_len, .err_kind = 0 };
        var body = http.RequestSource{ .state = @ptrCast(*void, &shim), .read_fn = directRead };
        var head = http.Response{ .status = 0, .headers = no_headers[0..0], .body = no_body[0..0] };
        var call_ok = true;
        doRequest(t, method, url, headers, content_type, body_len, &body, &sink, arena, &head) catch {
            call_ok = false;
        };
        if (!call_ok) {
            if (shim.err_kind == 2) return error.NonRetryable;
            if (shim.err_kind == 1) return error.ReadFailed;
            bumpBackoff(state);
            return error.HttpFailed;
        }
        if (isSuccess(head.status)) {
            const loc = findHeader(head, "Location");
            if (loc.len > 0) try copyLocation(out, loc);
            setStateOffset(state, total);
            state.attempts = 0;
            state.next_delay_ms = 0;
            return;
        }
        if (head.status == 308) return error.ResumeMismatch;
        if (isTransient(head.status)) {
            bumpBackoff(state);
            return error.HttpFailed;
        }
        return error.NonRetryable;
    }

    // Chunked resumable upload. Buffer one chunk from the caller arena; retries
    // and Range resumes replay the buffer without re-reading the source.
    if (headers.len + 1 > 16) return error.NonRetryable;
    const chunk_raw = arena_mod.alloc(arena, chunk_size) catch return error.NonRetryable;
    var chunkbuf = chunk_raw[0..chunk_size];

    const nh = headers.len + 1;
    var all: [16]http.Header = undefined;
    var hi: usize = 0;
    while (hi < headers.len) : (hi += 1) all[hi] = headers[hi];
    all[headers.len] = http.Header{ .name = "Content-Range", .value = "" };

    if (off > 0) try skipSource(source, off);

    while (off < total) {
        var len64 = total - off;
        if (len64 > @intCast(i64, chunk_size)) len64 = @intCast(i64, chunk_size);
        const len: usize = @intCast(usize, len64);
        try fillBuffered(source, chunkbuf[0..len]);

        var sent_rel: usize = 0;
        // Highest Range ack seen for this chunk. A 308 that does not move this
        // mark made no progress; it counts against the MAX_ATTEMPTS ladder so a
        // server stuck on the same Range can never loop forever.
        var ack_mark: i64 = off;
        var chunk_done = false;
        while (!chunk_done) {
            const body_len = len - sent_rel;
            const start = off + @intCast(i64, sent_rel);
            const end = off + len64 - 1;
            var range_buf: [96]u8 = undefined;
            const rlen = makeContentRange(range_buf[0..], start, end, total) orelse return error.BadState;
            all[headers.len].value = range_buf[0..rlen];

            var bsrc = BufSrc{ .data = chunkbuf[sent_rel..len], .pos = 0 };
            var body = http.RequestSource{ .state = @ptrCast(*void, &bsrc), .read_fn = bufRead };
            var head = http.Response{ .status = 0, .headers = no_headers[0..0], .body = no_body[0..0] };
            var call_ok = true;
            doRequest(t, method, url, all[0..nh], content_type, body_len, &body, &sink, arena, &head) catch |e| {
                if (e == error.BadUrl or e == error.BadHeader or e == error.TooLarge or e == error.RedirectDenied) {
                    return error.NonRetryable;
                }
                call_ok = false;
            };
            if (!call_ok) {
                if (!sleepBackoff(io, state)) return error.HttpFailed;
                continue;
            }

            if (isSuccess(head.status)) {
                const loc = findHeader(head, "Location");
                if (loc.len > 0) try copyLocation(out, loc);
                off = off + len64;
                sent_rel = len;
                state.attempts = 0;
                state.next_delay_ms = 0;
                setStateOffset(state, off);
                chunk_done = true;
            } else if (head.status == 308) {
                const ack = parseRange(findHeader(head, "Range"));
                if (ack < 0) return error.ResumeMismatch;
                if (ack < off or ack > off + len64) return error.ResumeMismatch;
                if (ack <= ack_mark) {
                    // Repeated 308 with no advance: count it as a failed attempt
                    // on the shared backoff classifier and fail closed when the
                    // MAX_ATTEMPTS ladder is exhausted.
                    if (!sleepBackoff(io, state)) return error.HttpFailed;
                    continue;
                }
                ack_mark = ack;
                const rel64 = ack - off;
                if (rel64 < @intCast(i64, sent_rel)) return error.ResumeMismatch;
                sent_rel = @intCast(usize, rel64);
                if (sent_rel >= len) {
                    off = off + len64;
                    setStateOffset(state, off);
                    chunk_done = true;
                }
            } else if (isTransient(head.status)) {
                if (!sleepBackoff(io, state)) return error.HttpFailed;
            } else {
                return error.NonRetryable;
            }
        }
    }
}
