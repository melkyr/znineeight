// stdlib_upload_xmod — STDLIB std_upload shared upload substrate GREEN fixture.
//
// Drives `uploadStream` through a mock `std_http.HttpTransport` (no sockets):
//   - a one-shot PUT (chunk_size=0) with an exact Content-Length and a 2 KB
//     `Location` session URI copied into UploadResult
//   - 256 KiB resumable chunks with exact per-chunk Content-Length and
//     `Content-Range: bytes <start>-<end>/<total>`
//   - a `308 Resume Incomplete` + `Range: bytes=0-<k>` partial ack that
//     resumes the buffered chunk at k (no re-read of the source)
//   - a repeated `308` with the same `Range` counts as a failed attempt and
//     fails closed (HttpFailed) once the MAX_ATTEMPTS ladder is exhausted
//   - a restart resume from a persisted lo/hi state offset (source skipped)
//   - a retryable 5xx retried under the deterministic 1s/2s/.../60s backoff
//   - a non-retryable source read and a non-retryable HTTP 401 abort
//   - `TooLarge` for chunk_size=0 with total_hi != 0 (before any request)
//   - resume-state encode/decode with a 4-byte std_state CRC and decode
//     rollback (a corrupted state leaves the caller state untouched)
//   - redacted URL/header text with no credential substring
//   - lo/hi length reassembly
//
// GREEN (contract): deterministic byte-exact stdout `upload ok\n` (RUNRC=0).
// A mismatch increments g_fail and calls @panic.
//
// The backoff sleep seam is the explicit UploadIo passed to uploadStreamWith;
// its sleep_fn is replaced with a recorder so the retry ladder is asserted
// without wall-clock sleeps.
const std = @import("std");
const http = @import("std_http.zig");
const up = @import("std_upload.zig");

var g_fail: u32 = 0;
var g_upload_io: up.UploadIo = undefined;

fn ck(cond: bool, what: []const u8) void {
    if (!cond) {
        g_fail += 1;
        @panic(what);
    }
}

fn eq(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (a[i] != b[i]) return false;
    }
    return true;
}

fn contains(hay: []const u8, needle: []const u8) bool {
    if (needle.len == 0) return true;
    if (needle.len > hay.len) return false;
    var i: usize = 0;
    while (i + needle.len <= hay.len) : (i += 1) {
        var j: usize = 0;
        while (j < needle.len) : (j += 1) {
            if (hay[i + j] != needle[j]) break;
        }
        if (j == needle.len) return true;
    }
    return false;
}

// --- mock transport ---------------------------------------------------------

const MAX_SCRIPTS: usize = 16;
const MAX_REQ_BYTES: usize = 300000;
const MAX_HEAD_BYTES: usize = 512;

const Script = struct {
    resp: []const u8,
    want_body: []const u8,
};

var g_scripts: [MAX_SCRIPTS]Script = undefined;
var g_nscripts: usize = 0;
var g_script_i: usize = 0;
var g_read_pos: usize = 0;
var g_raw: [MAX_REQ_BYTES]u8 = undefined;
var g_raw_len: usize = 0;
var g_heads: [MAX_SCRIPTS * MAX_HEAD_BYTES]u8 = undefined;
var g_head_lens: [MAX_SCRIPTS]usize = undefined;
var g_req_count: usize = 0;
var g_body_bad: u32 = 0;
var g_head_bad: u32 = 0;
var g_transport_state: u8 = 0;
var g_resets: u32 = 0;

fn mockReset() void {
    g_nscripts = 0;
    g_script_i = 0;
    g_read_pos = 0;
    g_raw_len = 0;
    g_req_count = 0;
    g_body_bad = 0;
    g_head_bad = 0;
    g_resets = 0;
    var i: usize = 0;
    while (i < MAX_SCRIPTS) : (i += 1) {
        g_head_lens[i] = 0;
    }
}

fn mockAdd(resp: []const u8, want_body: []const u8) void {
    if (g_nscripts >= MAX_SCRIPTS) @panic("scripts");
    g_scripts[g_nscripts] = Script{ .resp = resp, .want_body = want_body };
    g_nscripts += 1;
}

fn mockRead(state: *void, buf: []u8) !usize {
    _ = state;
    if (g_script_i >= g_nscripts) return 0;
    const resp = g_scripts[g_script_i].resp;
    if (g_read_pos >= resp.len) return 0;
    if (buf.len == 0) return 0;
    buf[0] = resp[g_read_pos];
    g_read_pos += 1;
    return 1;
}

fn mockWrite(state: *void, data: []const u8) !usize {
    _ = state;
    var i: usize = 0;
    while (i < data.len) : (i += 1) {
        if (g_raw_len >= g_raw.len) return 0;
        g_raw[g_raw_len] = data[i];
        g_raw_len += 1;
    }
    return data.len;
}

fn findHeadEnd(bytes: []const u8) usize {
    var i: usize = 0;
    while (i + 3 < bytes.len) : (i += 1) {
        if (bytes[i] == '\r' and bytes[i + 1] == '\n' and
            bytes[i + 2] == '\r' and bytes[i + 3] == '\n') return i;
    }
    return bytes.len;
}

fn mockClose(state: *void, force: bool) http.CloseStatus {
    _ = state;
    _ = force;
    if (g_script_i >= g_nscripts) {
        g_head_bad += 1;
        return http.CloseStatus.closed;
    }
    if (g_raw_len == 0) {
        // A validation failure closes the transport before writing anything.
        g_head_bad += 1;
        g_req_count += 1;
        g_script_i += 1;
        g_read_pos = 0;
        return http.CloseStatus.closed;
    }
    const sep = findHeadEnd(g_raw[0..g_raw_len]);
    if (sep >= g_raw_len) {
        g_head_bad += 1;
    } else {
        const slot = g_req_count;
        if (slot >= MAX_SCRIPTS or sep >= MAX_HEAD_BYTES) {
            g_head_bad += 1;
        } else {
            var i: usize = 0;
            while (i < sep) : (i += 1) {
                g_heads[slot * MAX_HEAD_BYTES + i] = g_raw[i];
            }
            g_head_lens[slot] = sep;
        }
        const body = g_raw[sep + 4 .. g_raw_len];
        if (!eq(body, g_scripts[g_script_i].want_body)) g_body_bad += 1;
    }
    g_req_count += 1;
    g_script_i += 1;
    g_read_pos = 0;
    g_raw_len = 0;
    return http.CloseStatus.closed;
}

fn makeTransport() http.HttpTransport {
    return http.HttpTransport{
        .state = @ptrCast(*void, &g_transport_state),
        .read_fn = mockRead,
        .write_fn = mockWrite,
        .close_fn = mockClose,
    };
}

fn headAt(i: usize) []const u8 {
    if (i >= MAX_SCRIPTS) return "";
    return g_heads[i * MAX_HEAD_BYTES .. i * MAX_HEAD_BYTES + g_head_lens[i]];
}

// --- source + backoff seam --------------------------------------------------

const Src = struct {
    bytes: []const u8,
    pos: usize,
    step: usize,
    fail_at: usize,
    fail_kind: u8,
    reads: u32,
};

const NEVER: usize = 4294967295;

fn srcRead(state: *void, dst: []u8) up.UploadError!usize {
    var s: *Src = @ptrCast(*Src, state);
    s.reads += 1;
    if (s.fail_kind != 0 and s.pos >= s.fail_at) {
        if (s.fail_kind == 2) return error.NonRetryable;
        return error.ReadFailed;
    }
    const remain = s.bytes.len - s.pos;
    if (remain == 0) return 0;
    var n: usize = remain;
    if (n > s.step) n = s.step;
    if (n > dst.len) n = dst.len;
    var i: usize = 0;
    while (i < n) : (i += 1) dst[i] = s.bytes[s.pos + i];
    s.pos += n;
    return n;
}

fn srcReset(state: *void) up.UploadError!void {
    var s: *Src = @ptrCast(*Src, state);
    s.pos = 0;
    g_resets += 1;
}

fn mockOpen(state: *void, url: []const u8) http.HttpError!http.HttpTransport {
    _ = state;
    _ = url;
    return makeTransport();
}

fn makeSource(s: *Src, total_lo: u32, total_hi: u32) up.UploadSource {
    return up.UploadSource{
        .ctx = @ptrCast(*void, s),
        .read_fn = srcRead,
        .reset_fn = srcReset,
        .total_lo = total_lo,
        .total_hi = total_hi,
    };
}

var g_sleeps: [16]u32 = undefined;
var g_sleep_n: usize = 0;

fn recordSleep(ms: u32) void {
    if (g_sleep_n < g_sleeps.len) {
        g_sleeps[g_sleep_n] = ms;
        g_sleep_n += 1;
    }
}

// --- shared data ------------------------------------------------------------

var g_data: [600000]u8 = undefined;
var g_loc: [2048]u8 = undefined;
var g_resp: [4096]u8 = undefined;
var g_arena_storage: [8388608]u8 = undefined;
// A no-progress 308 retry re-runs the full request build, which allocates from
// the caller arena each time. This larger arena lets the pre-fix unbounded loop
// reach the trailing success response instead of failing on arena exhaustion.
var g_arena_big: [16777216]u8 = undefined;

fn fillData() void {
    var i: usize = 0;
    while (i < g_data.len) : (i += 1) {
        g_data[i] = @intCast(u8, i % 251);
    }
    i = 0;
    while (i < g_loc.len) : (i += 1) {
        g_loc[i] = 'a';
    }
}

fn buildLocationResp() []const u8 {
    const prefix: []const u8 = "HTTP/1.1 201 Created\r\nLocation: ";
    const suffix: []const u8 = "\r\nContent-Length: 0\r\n\r\n";
    var p: usize = 0;
    var i: usize = 0;
    while (i < prefix.len) : (i += 1) {
        g_resp[p] = prefix[i];
        p += 1;
    }
    i = 0;
    while (i < g_loc.len) : (i += 1) {
        g_resp[p] = g_loc[i];
        p += 1;
    }
    i = 0;
    while (i < suffix.len) : (i += 1) {
        g_resp[p] = suffix[i];
        p += 1;
    }
    return g_resp[0..p];
}

const OK_RESP: []const u8 = "HTTP/1.1 200 OK\r\nContent-Length: 0\r\n\r\n";
const ERR500: []const u8 = "HTTP/1.1 500 Internal Server Error\r\nContent-Length: 0\r\n\r\n";
const ERR401: []const u8 = "HTTP/1.1 401 Unauthorized\r\nContent-Length: 0\r\n\r\n";
const RESP308: []const u8 = "HTTP/1.1 308 Resume Incomplete\r\nRange: bytes=0-99999\r\nContent-Length: 0\r\n\r\n";

// --- scenarios --------------------------------------------------------------

fn runSinglePut() void {
    mockReset();
    g_sleep_n = 0;
    const resp = buildLocationResp();
    mockAdd(resp, g_data[0..1000]);

    var ar = std.arena.init(g_arena_storage[0..]);
    var t = makeTransport();
    var s = Src{ .bytes = g_data[0..1000], .pos = 0, .step = 64, .fail_at = NEVER, .fail_kind = 0, .reads = 0 };
    var src = makeSource(&s, 1000, 0);
    var st = up.UploadState{ .version = 1, .offset_lo = 0, .offset_hi = 0, .attempts = 0, .next_delay_ms = 0 };
    var hs: [1]http.Header = undefined;
    var out = up.UploadResult{ .location = undefined, .location_len = 0 };

    up.uploadStreamWith(&g_upload_io, &t, "PUT", "http://example.com/z98/file.bin", hs[0..0], "application/octet-stream", &src, &st, 0, &ar, &out) catch @panic("single put");

    ck(out.location_len == 2048, "location len");
    ck(eq(out.location[0..out.location_len], g_loc[0..]), "location bytes");
    ck(g_req_count == 1, "single request");
    ck(g_body_bad == 0 and g_head_bad == 0, "single request bytes");
    const h0 = headAt(0);
    ck(contains(h0, "PUT /z98/file.bin HTTP/1.1\r\n"), "request line");
    ck(contains(h0, "Content-Length: 1000\r\n"), "exact content length");
    ck(!contains(h0, "Content-Range"), "single put has no content-range");
    ck(st.offset_lo == 1000 and st.offset_hi == 0, "state offset");
    ck(st.attempts == 0 and st.next_delay_ms == 0, "state cleared");
    ck(g_sleep_n == 0, "no sleep");
}

fn runChunks() void {
    mockReset();
    g_sleep_n = 0;
    mockAdd(OK_RESP, g_data[0..262144]);
    mockAdd(OK_RESP, g_data[262144..524288]);
    mockAdd(OK_RESP, g_data[524288..600000]);

    var ar = std.arena.init(g_arena_storage[0..]);
    var t = makeTransport();
    var s = Src{ .bytes = g_data[0..600000], .pos = 0, .step = 65536, .fail_at = NEVER, .fail_kind = 0, .reads = 0 };
    var src = makeSource(&s, 600000, 0);
    var st = up.UploadState{ .version = 1, .offset_lo = 0, .offset_hi = 0, .attempts = 0, .next_delay_ms = 0 };
    var hs = [1]http.Header{.{ .name = "X-Test", .value = "y" }};
    var out = up.UploadResult{ .location = undefined, .location_len = 0 };

    up.uploadStreamWith(&g_upload_io, &t, "PUT", "http://example.com/resume", hs[0..], "application/octet-stream", &src, &st, 262144, &ar, &out) catch @panic("chunks");

    ck(g_req_count == 3, "three chunks");
    ck(g_body_bad == 0 and g_head_bad == 0, "chunk request bytes");
    const h0 = headAt(0);
    const h1 = headAt(1);
    const h2 = headAt(2);
    ck(contains(h0, "Content-Range: bytes 0-262143/600000\r\n"), "chunk0 range");
    ck(contains(h0, "Content-Length: 262144\r\n"), "chunk0 length");
    ck(contains(h1, "Content-Range: bytes 262144-524287/600000\r\n"), "chunk1 range");
    ck(contains(h1, "Content-Length: 262144\r\n"), "chunk1 length");
    ck(contains(h2, "Content-Range: bytes 524288-599999/600000\r\n"), "chunk2 range");
    ck(contains(h2, "Content-Length: 75712\r\n"), "chunk2 length");
    ck(st.offset_lo == 600000 and st.offset_hi == 0, "chunk state offset");
    ck(st.attempts == 0, "chunk state attempts");
}

fn runResume308() void {
    mockReset();
    g_sleep_n = 0;
    mockAdd(RESP308, g_data[0..262144]);
    mockAdd(OK_RESP, g_data[100000..262144]);
    mockAdd(OK_RESP, g_data[262144..300000]);

    var ar = std.arena.init(g_arena_storage[0..]);
    var t = makeTransport();
    var s = Src{ .bytes = g_data[0..300000], .pos = 0, .step = 65536, .fail_at = NEVER, .fail_kind = 0, .reads = 0 };
    var src = makeSource(&s, 300000, 0);
    var st = up.UploadState{ .version = 1, .offset_lo = 0, .offset_hi = 0, .attempts = 0, .next_delay_ms = 0 };
    var hs: [1]http.Header = undefined;
    var out = up.UploadResult{ .location = undefined, .location_len = 0 };

    up.uploadStreamWith(&g_upload_io, &t, "PUT", "http://example.com/resume", hs[0..0], "application/octet-stream", &src, &st, 262144, &ar, &out) catch @panic("resume 308");

    ck(g_req_count == 3, "308 request count");
    ck(g_body_bad == 0 and g_head_bad == 0, "308 request bytes");
    const h1 = headAt(1);
    const h2 = headAt(2);
    ck(contains(h1, "Content-Range: bytes 100000-262143/300000\r\n"), "resume range");
    ck(contains(h1, "Content-Length: 162144\r\n"), "resume length");
    ck(contains(h2, "Content-Range: bytes 262144-299999/300000\r\n"), "tail range");
    ck(contains(h2, "Content-Length: 37856\r\n"), "tail length");
    ck(st.offset_lo == 300000 and st.offset_hi == 0, "308 state offset");
    ck(g_sleep_n == 0, "308 no sleep");
}

// A server that keeps returning 308 with the same Range makes no progress. The
// pre-fix code re-sent the identical request forever because a repeated ack was
// never counted as a failed attempt. The bounded contract: each no-progress 308
// consumes one rung of the existing MAX_ATTEMPTS/backoff ladder, then the chunk
// fails closed with HttpFailed.
fn runNoProgress308() void {
    mockReset();
    g_sleep_n = 0;
    // Request 0 confirms one byte (progress 0 -> 1). Requests 1..8 repeat that
    // same ack (no progress). A trailing 200 lets an unbounded retry finish,
    // proving the pre-fix code succeeds instead of failing closed.
    const STUCK308: []const u8 = "HTTP/1.1 308 Resume Incomplete\r\nRange: bytes=0-0\r\nContent-Length: 0\r\n\r\n";
    mockAdd(STUCK308, g_data[0..262144]);
    var k: usize = 0;
    while (k < 8) : (k += 1) mockAdd(STUCK308, g_data[1..262144]);
    mockAdd(OK_RESP, g_data[1..262144]);

    var ar = std.arena.init(g_arena_big[0..]);
    var t = makeTransport();
    var s = Src{ .bytes = g_data[0..262144], .pos = 0, .step = 65536, .fail_at = NEVER, .fail_kind = 0, .reads = 0 };
    var src = makeSource(&s, 262144, 0);
    var st = up.UploadState{ .version = 1, .offset_lo = 0, .offset_hi = 0, .attempts = 0, .next_delay_ms = 0 };
    var hs: [1]http.Header = undefined;
    var out = up.UploadResult{ .location = undefined, .location_len = 0 };

    var saw = false;
    up.uploadStreamWith(&g_upload_io, &t, "PUT", "http://example.com/resume", hs[0..0], "application/octet-stream", &src, &st, 262144, &ar, &out) catch |e| {
        ck(e == error.HttpFailed, "no-progress 308 fails closed");
        saw = true;
    };
    ck(saw, "no-progress 308 seen");
    ck(g_req_count == 9, "no-progress 308 bounded requests");
    ck(g_sleep_n == 7, "no-progress 308 uses the MAX_ATTEMPTS ladder");
    ck(st.attempts == 7, "no-progress 308 attempts exhausted");
}

fn runRestartResume() void {
    mockReset();
    g_sleep_n = 0;
    mockAdd(OK_RESP, g_data[262144..300000]);

    var ar = std.arena.init(g_arena_storage[0..]);
    var t = makeTransport();
    var s = Src{ .bytes = g_data[0..300000], .pos = 0, .step = 65536, .fail_at = NEVER, .fail_kind = 0, .reads = 0 };
    var src = makeSource(&s, 300000, 0);
    var st = up.UploadState{ .version = 1, .offset_lo = 262144, .offset_hi = 0, .attempts = 0, .next_delay_ms = 0 };
    var hs: [1]http.Header = undefined;
    var out = up.UploadResult{ .location = undefined, .location_len = 0 };

    up.uploadStreamWith(&g_upload_io, &t, "PUT", "http://example.com/resume", hs[0..0], "application/octet-stream", &src, &st, 262144, &ar, &out) catch @panic("restart resume");

    ck(g_req_count == 1, "restart request count");
    ck(g_body_bad == 0 and g_head_bad == 0, "restart request bytes");
    const h0 = headAt(0);
    ck(contains(h0, "Content-Range: bytes 262144-299999/300000\r\n"), "restart range");
    ck(contains(h0, "Content-Length: 37856\r\n"), "restart length");
    ck(st.offset_lo == 300000 and st.offset_hi == 0, "restart state offset");
    ck(s.pos == 300000, "restart source fully consumed");
}

fn runRetryBackoff() void {
    mockReset();
    g_sleep_n = 0;
    mockAdd(ERR500, g_data[0..262144]);
    mockAdd(OK_RESP, g_data[0..262144]);
    mockAdd(OK_RESP, g_data[262144..300000]);

    var ar = std.arena.init(g_arena_storage[0..]);
    var t = makeTransport();
    var s = Src{ .bytes = g_data[0..300000], .pos = 0, .step = 65536, .fail_at = NEVER, .fail_kind = 0, .reads = 0 };
    var src = makeSource(&s, 300000, 0);
    var st = up.UploadState{ .version = 1, .offset_lo = 0, .offset_hi = 0, .attempts = 0, .next_delay_ms = 0 };
    var hs: [1]http.Header = undefined;
    var out = up.UploadResult{ .location = undefined, .location_len = 0 };

    up.uploadStreamWith(&g_upload_io, &t, "PUT", "http://example.com/resume", hs[0..0], "application/octet-stream", &src, &st, 262144, &ar, &out) catch @panic("retry");

    ck(g_req_count == 3, "retry request count");
    ck(g_body_bad == 0 and g_head_bad == 0, "retry request bytes");
    ck(g_sleep_n == 1, "one backoff sleep");
    ck(g_sleeps[0] == up.backoffDelayMs(1), "backoff attempt 1");
    ck(up.backoffDelayMs(1) == 1137, "backoff 1");
    ck(up.backoffDelayMs(2) == 2274, "backoff 2");
    ck(up.backoffDelayMs(3) == 4077, "backoff 3");
    ck(up.backoffDelayMs(4) == 8214, "backoff 4");
    ck(up.backoffDelayMs(5) == 16017, "backoff 5");
    ck(up.backoffDelayMs(6) == 32154, "backoff 6");
    ck(up.backoffDelayMs(7) == 60291, "backoff 7");
    ck(up.backoffDelayMs(1) == up.backoffDelayMs(1), "backoff deterministic");
    ck(st.offset_lo == 300000 and st.offset_hi == 0, "retry state offset");
    ck(st.attempts == 0 and st.next_delay_ms == 0, "retry state cleared");
}

fn runNonRetryableSource() void {
    mockReset();
    g_sleep_n = 0;
    mockAdd(OK_RESP, g_data[0..262144]);

    var ar = std.arena.init(g_arena_storage[0..]);
    var t = makeTransport();
    var s = Src{ .bytes = g_data[0..300000], .pos = 0, .step = 65536, .fail_at = 0, .fail_kind = 2, .reads = 0 };
    var src = makeSource(&s, 300000, 0);
    var st = up.UploadState{ .version = 1, .offset_lo = 0, .offset_hi = 0, .attempts = 0, .next_delay_ms = 0 };
    var hs: [1]http.Header = undefined;
    var out = up.UploadResult{ .location = undefined, .location_len = 0 };

    var saw = false;
    up.uploadStreamWith(&g_upload_io, &t, "PUT", "http://example.com/resume", hs[0..0], "application/octet-stream", &src, &st, 262144, &ar, &out) catch |e| {
        ck(e == error.NonRetryable, "non-retryable source error");
        saw = true;
    };
    ck(saw, "non-retryable source seen");
    ck(g_req_count == 0, "non-retryable source no request");
    ck(s.reads > 0, "non-retryable source read attempted");
    ck(g_sleep_n == 0, "non-retryable source no sleep");
}

fn runNonRetryableHttp() void {
    mockReset();
    g_sleep_n = 0;
    mockAdd(ERR401, g_data[0..1000]);

    var ar = std.arena.init(g_arena_storage[0..]);
    var t = makeTransport();
    var s = Src{ .bytes = g_data[0..1000], .pos = 0, .step = 64, .fail_at = NEVER, .fail_kind = 0, .reads = 0 };
    var src = makeSource(&s, 1000, 0);
    var st = up.UploadState{ .version = 1, .offset_lo = 0, .offset_hi = 0, .attempts = 0, .next_delay_ms = 0 };
    var hs: [1]http.Header = undefined;
    var out = up.UploadResult{ .location = undefined, .location_len = 0 };

    var saw = false;
    up.uploadStreamWith(&g_upload_io, &t, "PUT", "http://example.com/z98/file.bin", hs[0..0], "application/octet-stream", &src, &st, 0, &ar, &out) catch |e| {
        ck(e == error.NonRetryable, "non-retryable http error");
        saw = true;
    };
    ck(saw, "non-retryable http seen");
    ck(g_req_count == 1, "non-retryable http sent once");
    ck(g_sleep_n == 0, "non-retryable http no sleep");
    ck(st.attempts == 0, "non-retryable http no backoff");
}

fn runTooLarge() void {
    mockReset();
    g_sleep_n = 0;

    var ar = std.arena.init(g_arena_storage[0..]);
    var t = makeTransport();
    var s = Src{ .bytes = g_data[0..16], .pos = 0, .step = 16, .fail_at = NEVER, .fail_kind = 0, .reads = 0 };
    var src = makeSource(&s, 5, 1);
    var st = up.UploadState{ .version = 1, .offset_lo = 0, .offset_hi = 0, .attempts = 0, .next_delay_ms = 0 };
    var hs: [1]http.Header = undefined;
    var out = up.UploadResult{ .location = undefined, .location_len = 0 };

    var saw = false;
    up.uploadStreamWith(&g_upload_io, &t, "PUT", "http://example.com/z98/file.bin", hs[0..0], "application/octet-stream", &src, &st, 0, &ar, &out) catch |e| {
        ck(e == error.TooLarge, "too large error");
        saw = true;
    };
    ck(saw, "too large seen");
    ck(g_req_count == 0, "too large no request");
    ck(s.reads == 0, "too large no source read");
    ck(g_sleep_n == 0, "too large no sleep");
}

fn runStateCrc() void {
    var st = up.UploadState{ .version = 1, .offset_lo = 287454020, .offset_hi = 1432778632, .attempts = 3, .next_delay_ms = 16017 };
    var buf: [32]u8 = undefined;
    var n: usize = 0;
    if (up.encodeState(&st, buf[0..])) |v| {
        n = v;
    } else {
        @panic("encode state");
    }
    ck(n == 18, "state encoded length");

    var out = up.UploadState{ .version = 0, .offset_lo = 0, .offset_hi = 0, .attempts = 0, .next_delay_ms = 0 };
    up.decodeState(buf[0..n], &out) catch @panic("decode state");
    ck(out.version == 1, "state version");
    ck(out.offset_lo == 287454020 and out.offset_hi == 1432778632, "state offset roundtrip");
    ck(out.attempts == 3 and out.next_delay_ms == 16017, "state retry roundtrip");

    buf[2] = buf[2] ^ 0xFF;
    var keep = up.UploadState{ .version = 1, .offset_lo = 1, .offset_hi = 2, .attempts = 3, .next_delay_ms = 4 };
    var saw = false;
    up.decodeState(buf[0..n], &keep) catch |e| {
        ck(e == error.BadState, "crc mismatch error");
        saw = true;
    };
    ck(saw, "crc mismatch seen");
    ck(keep.version == 1 and keep.offset_lo == 1 and keep.offset_hi == 2, "rollback offset");
    ck(keep.attempts == 3 and keep.next_delay_ms == 4, "rollback retry");
}

fn runRedaction() void {
    var buf: [256]u8 = undefined;

    if (up.redactHeader("Authorization", "LOW access:secret", buf[0..])) |s| {
        ck(!contains(s, "secret"), "header secret removed");
        ck(contains(s, "REDACTED"), "header redacted marker");
    } else {
        @panic("redact header");
    }

    if (up.redactHeader("X-Test", "value", buf[0..])) |s| {
        ck(eq(s, "X-Test: value"), "non-sensitive header unchanged");
    } else {
        @panic("redact header plain");
    }

    if (up.redactUrl("http://user:pass@example.com/x?token=SECRET&foo=bar", buf[0..])) |s| {
        ck(!contains(s, "pass"), "url password removed");
        ck(!contains(s, "SECRET"), "url token removed");
        ck(contains(s, "REDACTED"), "url redacted marker");
        ck(contains(s, "foo=bar"), "url benign query kept");
        ck(contains(s, "example.com"), "url host kept");
    } else {
        @panic("redact url");
    }
}

fn runLoHi() void {
    ck(up.totalFromHiLo(5, 1) == 4294967301, "hi/lo reassembly");
    ck(up.totalFromHiLo(4294967295, 0) == 4294967295, "lo max");
    ck(up.totalFromHiLo(0, 0) == 0, "zero total");
}

fn runSinglePutRedirect() void {
    mockReset();
    g_sleep_n = 0;
    const redirect_resp: []const u8 = "HTTP/1.1 307 Temporary Redirect\r\nLocation: https://ia800.us.archive.org/redirected.bin\r\nContent-Length: 0\r\n\r\n";
    const created_resp: []const u8 = "HTTP/1.1 201 Created\r\nLocation: https://archive.org/details/z98-test\r\nContent-Length: 0\r\n\r\n";
    mockAdd(redirect_resp, g_data[0..1000]);
    mockAdd(created_resp, g_data[0..1000]);

    var ar = std.arena.init(g_arena_storage[0..]);
    var factory = http.TransportFactory{ .state = @ptrCast(*void, &g_transport_state), .open_fn = mockOpen };
    var policy = http.RedirectPolicy{ .max_hops = 5, .https_only = true, .allow_host_suffix = "archive.org", .forward_sensitive_headers = true };
    var redirect = up.UploadRedirect{ .factory = &factory, .policy = policy };
    var s = Src{ .bytes = g_data[0..1000], .pos = 0, .step = 64, .fail_at = NEVER, .fail_kind = 0, .reads = 0 };
    var src = makeSource(&s, 1000, 0);
    var st = up.UploadState{ .version = 1, .offset_lo = 0, .offset_hi = 0, .attempts = 0, .next_delay_ms = 0 };
    var hs = [1]http.Header{.{ .name = "Authorization", .value = "LOW a:b" }};
    var out = up.UploadResult{ .location = undefined, .location_len = 0 };

    up.uploadPutRedirect(&factory, "PUT", "https://s3.us.archive.org/z98/file.bin", hs[0..], "application/octet-stream", &src, &st, &ar, &out, &redirect) catch @panic("put redirect");

    ck(g_req_count == 2, "redirect two requests");
    ck(g_body_bad == 0 and g_head_bad == 0, "redirect request bytes");
    ck(g_resets == 1, "redirect resets source once");
    ck(out.location_len > 0 and contains(out.location[0..out.location_len], "archive.org/details"), "redirect final location");
    ck(st.offset_lo == 1000 and st.offset_hi == 0, "redirect state offset");
    const h0 = headAt(0);
    const h1 = headAt(1);
    ck(contains(h0, "PUT /z98/file.bin HTTP/1.1\r\n"), "redirect first request");
    ck(contains(h1, "PUT /redirected.bin HTTP/1.1\r\n"), "redirect second request");
    ck(contains(h1, "Host: ia800.us.archive.org\r\n"), "redirect second host");
    ck(contains(h0, "Authorization: LOW a:b\r\n"), "redirect first auth");
    ck(contains(h1, "Authorization: LOW a:b\r\n"), "redirect forwards auth");
    ck(g_sleep_n == 0, "redirect no sleep");
}

fn runPutRedirectGuards() void {
    mockReset();
    g_sleep_n = 0;

    var ar = std.arena.init(g_arena_storage[0..]);
    var factory = http.TransportFactory{ .state = @ptrCast(*void, &g_transport_state), .open_fn = mockOpen };
    var policy = http.RedirectPolicy{ .max_hops = 5, .https_only = true, .allow_host_suffix = "archive.org", .forward_sensitive_headers = true };
    var redirect = up.UploadRedirect{ .factory = &factory, .policy = policy };
    var hs: [1]http.Header = undefined;

    var s = Src{ .bytes = g_data[0..16], .pos = 0, .step = 16, .fail_at = NEVER, .fail_kind = 0, .reads = 0 };
    var src = makeSource(&s, 5, 1);
    var st = up.UploadState{ .version = 1, .offset_lo = 0, .offset_hi = 0, .attempts = 0, .next_delay_ms = 0 };
    var out = up.UploadResult{ .location = undefined, .location_len = 0 };
    var saw_too_large = false;
    up.uploadPutRedirect(&factory, "PUT", "https://s3.us.archive.org/z98/file.bin", hs[0..0], "application/octet-stream", &src, &st, &ar, &out, &redirect) catch |e| {
        ck(e == error.TooLarge, "put redirect too large");
        saw_too_large = true;
    };
    ck(saw_too_large, "put redirect too large seen");
    ck(g_req_count == 0, "put redirect too large no request");
    ck(g_resets == 0, "put redirect too large no reset");
    ck(s.reads == 0, "put redirect too large no source read");

    var s2 = Src{ .bytes = g_data[0..16], .pos = 0, .step = 16, .fail_at = NEVER, .fail_kind = 0, .reads = 0 };
    var src2 = makeSource(&s2, 5, 0);
    var st2 = up.UploadState{ .version = 1, .offset_lo = 1, .offset_hi = 0, .attempts = 0, .next_delay_ms = 0 };
    var saw_mismatch = false;
    up.uploadPutRedirect(&factory, "PUT", "https://s3.us.archive.org/z98/file.bin", hs[0..0], "application/octet-stream", &src2, &st2, &ar, &out, &redirect) catch |e| {
        ck(e == error.ResumeMismatch, "put redirect resume mismatch");
        saw_mismatch = true;
    };
    ck(saw_mismatch, "put redirect resume mismatch seen");
    ck(g_req_count == 0, "put redirect mismatch no request");
    ck(g_resets == 0, "put redirect mismatch no reset");
    ck(s2.reads == 0, "put redirect mismatch no source read");
}

fn runChunkNonRetryableErrors() void {
    mockReset();
    g_sleep_n = 0;
    mockAdd(OK_RESP, g_data[0..1000]);

    var ar = std.arena.init(g_arena_storage[0..]);
    var t = makeTransport();
    var s = Src{ .bytes = g_data[0..1000], .pos = 0, .step = 64, .fail_at = NEVER, .fail_kind = 0, .reads = 0 };
    var src = makeSource(&s, 1000, 0);
    var st = up.UploadState{ .version = 1, .offset_lo = 0, .offset_hi = 0, .attempts = 0, .next_delay_ms = 0 };
    var hs: [1]http.Header = undefined;
    var out = up.UploadResult{ .location = undefined, .location_len = 0 };

    var saw_bad_url = false;
    up.uploadStreamWith(&g_upload_io, &t, "PUT", "not-a-url", hs[0..0], "application/octet-stream", &src, &st, 262144, &ar, &out) catch |e| {
        ck(e == error.NonRetryable, "chunk bad url non-retryable");
        saw_bad_url = true;
    };
    ck(saw_bad_url, "chunk bad url seen");
    ck(g_req_count == 1 and g_head_bad == 1, "chunk bad url no request bytes");
    ck(g_sleep_n == 0, "chunk bad url no sleep");

    mockReset();
    g_sleep_n = 0;
    mockAdd(OK_RESP, g_data[0..1000]);
    var s2 = Src{ .bytes = g_data[0..1000], .pos = 0, .step = 64, .fail_at = NEVER, .fail_kind = 0, .reads = 0 };
    var src2 = makeSource(&s2, 1000, 0);
    var st2 = up.UploadState{ .version = 1, .offset_lo = 0, .offset_hi = 0, .attempts = 0, .next_delay_ms = 0 };
    var hs2 = [1]http.Header{.{ .name = "X-Bad\r", .value = "v" }};
    var saw_bad_header = false;
    up.uploadStreamWith(&g_upload_io, &t, "PUT", "http://example.com/resume", hs2[0..], "application/octet-stream", &src2, &st2, 262144, &ar, &out) catch |e| {
        ck(e == error.NonRetryable, "chunk bad header non-retryable");
        saw_bad_header = true;
    };
    ck(saw_bad_header, "chunk bad header seen");
    ck(g_req_count == 1 and g_head_bad == 1, "chunk bad header no request bytes");
    ck(g_sleep_n == 0, "chunk bad header no sleep");
}

fn runChunkFixedHeaders() void {
    mockReset();
    g_sleep_n = 0;
    mockAdd(OK_RESP, g_data[0..1000]);

    var ar = std.arena.init(g_arena_storage[0..]);
    var t = makeTransport();
    var s = Src{ .bytes = g_data[0..1000], .pos = 0, .step = 64, .fail_at = NEVER, .fail_kind = 0, .reads = 0 };
    var src = makeSource(&s, 1000, 0);
    var st = up.UploadState{ .version = 1, .offset_lo = 0, .offset_hi = 0, .attempts = 0, .next_delay_ms = 0 };
    var hs = [15]http.Header{
        .{ .name = "H00", .value = "v00" },
        .{ .name = "H01", .value = "v01" },
        .{ .name = "H02", .value = "v02" },
        .{ .name = "H03", .value = "v03" },
        .{ .name = "H04", .value = "v04" },
        .{ .name = "H05", .value = "v05" },
        .{ .name = "H06", .value = "v06" },
        .{ .name = "H07", .value = "v07" },
        .{ .name = "H08", .value = "v08" },
        .{ .name = "H09", .value = "v09" },
        .{ .name = "H10", .value = "v10" },
        .{ .name = "H11", .value = "v11" },
        .{ .name = "H12", .value = "v12" },
        .{ .name = "H13", .value = "v13" },
        .{ .name = "H14", .value = "v14" },
    };
    var out = up.UploadResult{ .location = undefined, .location_len = 0 };
    up.uploadStreamWith(&g_upload_io, &t, "PUT", "http://example.com/resume", hs[0..], "application/octet-stream", &src, &st, 262144, &ar, &out) catch @panic("fixed headers");

    ck(g_req_count == 1, "fixed headers one request");
    ck(g_body_bad == 0 and g_head_bad == 0, "fixed headers request bytes");
    const h0 = headAt(0);
    ck(contains(h0, "H00: v00\r\n"), "fixed headers first caller header");
    ck(contains(h0, "H14: v14\r\n"), "fixed headers last caller header");
    ck(contains(h0, "Content-Range: bytes 0-999/1000\r\n"), "fixed headers content-range appended");
    ck(st.offset_lo == 1000 and st.offset_hi == 0, "fixed headers state offset");
    ck(g_sleep_n == 0, "fixed headers no sleep");
}

fn runChunkTooManyHeaders() void {
    mockReset();
    g_sleep_n = 0;

    var ar = std.arena.init(g_arena_storage[0..]);
    var t = makeTransport();
    var s = Src{ .bytes = g_data[0..1000], .pos = 0, .step = 64, .fail_at = NEVER, .fail_kind = 0, .reads = 0 };
    var src = makeSource(&s, 1000, 0);
    var st = up.UploadState{ .version = 1, .offset_lo = 0, .offset_hi = 0, .attempts = 0, .next_delay_ms = 0 };
    var hs = [16]http.Header{
        .{ .name = "H00", .value = "v00" },
        .{ .name = "H01", .value = "v01" },
        .{ .name = "H02", .value = "v02" },
        .{ .name = "H03", .value = "v03" },
        .{ .name = "H04", .value = "v04" },
        .{ .name = "H05", .value = "v05" },
        .{ .name = "H06", .value = "v06" },
        .{ .name = "H07", .value = "v07" },
        .{ .name = "H08", .value = "v08" },
        .{ .name = "H09", .value = "v09" },
        .{ .name = "H10", .value = "v10" },
        .{ .name = "H11", .value = "v11" },
        .{ .name = "H12", .value = "v12" },
        .{ .name = "H13", .value = "v13" },
        .{ .name = "H14", .value = "v14" },
        .{ .name = "H15", .value = "v15" },
    };
    var out = up.UploadResult{ .location = undefined, .location_len = 0 };
    var saw = false;
    up.uploadStreamWith(&g_upload_io, &t, "PUT", "http://example.com/resume", hs[0..], "application/octet-stream", &src, &st, 262144, &ar, &out) catch |e| {
        ck(e == error.NonRetryable, "too many headers non-retryable");
        saw = true;
    };
    ck(saw, "too many headers seen");
    ck(g_req_count == 0, "too many headers no request");
    ck(s.reads == 0, "too many headers no source read");
    ck(g_sleep_n == 0, "too many headers no sleep");
}

fn runPutRedirectDenied() void {
    mockReset();
    g_sleep_n = 0;
    const redirect_resp: []const u8 = "HTTP/1.1 307 Temporary Redirect\r\nLocation: https://evil.example.com/file\r\nContent-Length: 0\r\n\r\n";
    mockAdd(redirect_resp, g_data[0..1000]);

    var ar = std.arena.init(g_arena_storage[0..]);
    var factory = http.TransportFactory{ .state = @ptrCast(*void, &g_transport_state), .open_fn = mockOpen };
    var policy = http.RedirectPolicy{ .max_hops = 5, .https_only = true, .allow_host_suffix = "archive.org", .forward_sensitive_headers = true };
    var redirect = up.UploadRedirect{ .factory = &factory, .policy = policy };
    var s = Src{ .bytes = g_data[0..1000], .pos = 0, .step = 64, .fail_at = NEVER, .fail_kind = 0, .reads = 0 };
    var src = makeSource(&s, 1000, 0);
    var st = up.UploadState{ .version = 1, .offset_lo = 0, .offset_hi = 0, .attempts = 0, .next_delay_ms = 0 };
    var hs = [1]http.Header{.{ .name = "Authorization", .value = "LOW a:b" }};
    var out = up.UploadResult{ .location = undefined, .location_len = 0 };

    var saw = false;
    up.uploadPutRedirect(&factory, "PUT", "https://s3.us.archive.org/z98/file.bin", hs[0..], "application/octet-stream", &src, &st, &ar, &out, &redirect) catch |e| {
        ck(e == error.NonRetryable, "put redirect denied non-retryable");
        saw = true;
    };
    ck(saw, "put redirect denied seen");
    ck(g_req_count == 1, "put redirect denied one request");
    ck(g_resets == 0, "put redirect denied no reset");
    ck(st.attempts == 0, "put redirect denied no backoff");
    ck(g_sleep_n == 0, "put redirect denied no sleep");
}

pub fn main() void {
    fillData();
    g_upload_io = up.uploadIoDefault();
    g_upload_io.sleep_fn = recordSleep;

    runSinglePut();
    runChunks();
    runResume308();
    runNoProgress308();
    runRestartResume();
    runRetryBackoff();
    runNonRetryableSource();
    runNonRetryableHttp();
    runTooLarge();
    runSinglePutRedirect();
    runPutRedirectGuards();
    runPutRedirectDenied();
    runChunkNonRetryableErrors();
    runChunkFixedHeaders();
    runChunkTooManyHeaders();
    runStateCrc();
    runRedaction();
    runLoHi();

    if (g_fail == 0) {
        std.io.write("upload ok\n");
    } else {
        std.io.write("upload FAIL\n");
    }
}
