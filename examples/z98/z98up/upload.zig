// upload.zig — YouTube resumable upload for z98up (P5-M4C Task 12).
//
//   POST https://www.googleapis.com/upload/youtube/v3/videos?uploadType=resumable&part=snippet,status
//        Authorization: Bearer, X-Upload-Content-Length/Type, video resource
//        -> 200 + Location: <session URI>
//   PUT <session URI> in 256 KiB chunks via std_upload.uploadStream
//        (Content-Range: bytes <first>-<last>/<total>, 308/Range resume)
//   PUT <session URI> empty body, Content-Range: bytes */<total>
//        -> 308 + Range (reconcile confirmed bytes) or 200 (final resource)
//
// The app's SessionTransport reopens one shared-factory transport per request,
// so the chunked substrate can make many sequential Connection: close requests
// over the same logical session. 5xx status queries retry on the same session
// with the deterministic std_upload backoff. A 404 loses the session and starts
// a new one. The session URI, confirmed lo/hi, and file size+CRC persist
// through state.zig; access tokens never do.
//
// Z98 subset only; direct imports.

const std = @import("std");
const arena_mod = @import("std_arena.zig");
const file_mod = @import("std_file.zig");
const crypto = @import("std_crypto.zig");
const time = @import("std_time.zig");
const json = @import("std_json.zig");
const qr = @import("std_qr.zig");
const bmp = @import("std_bmp.zig");
const img = @import("std_image.zig");
const up = @import("std_upload.zig");
const http = @import("std_http.zig");
const state_mod = @import("state.zig");

pub const UPLOAD_URL: []const u8 = "https://www.googleapis.com/upload/youtube/v3/videos?uploadType=resumable&part=snippet,status";
pub const QR_FILE: []const u8 = "z98up-qr.bmp";
pub const CHUNK_SIZE: usize = 262144;
pub const VIDEO_ID_CAP: usize = 64;
pub const VIDEO_URL_CAP: usize = 256;
pub const PATH_CAP: usize = 512;
pub const RESP_CAP: usize = 65536;
pub const IO_BUF: usize = 16384;
pub const MAX_ATTEMPTS: u8 = 7;

pub const QR_SCALE: usize = 4;
const QR_CELL_BUF: usize = 2401;
const QR_ROW_BUF: usize = 64;
const URL_BMP_ROW_BUF: usize = 2048;
const QR_ARENA_BUF: usize = 16384;

pub var sleep_fn: fn (u32) void = time.sleepMs;

pub const UploadError = error{
    BadFile,
    EmptyFile,
    TooLarge,
    OpenFailed,
    ReadFailed,
    SeekFailed,
    SizeFailed,
    BadResponse,
    HttpFailed,
    NonRetryable,
    SessionLost,
    QrFailed,
    OutOfMemory,
};

pub const SessionOut = struct {
    session: [state_mod.SESSION_CAP]u8,
    session_len: usize,
};

pub const StatusResult = struct {
    status: u16,
    complete: bool,
    confirmed: i64,
    video_id: [VIDEO_ID_CAP]u8,
    video_id_len: usize,
};

pub const Outcome = struct {
    video_id: [VIDEO_ID_CAP]u8,
    video_id_len: usize,
    video_url: [VIDEO_URL_CAP]u8,
    video_url_len: usize,
    complete: bool,
    started_new: bool,
    resumed: bool,
    confirmed_lo: u32,
    confirmed_hi: u32,
};

pub const QrOut = struct {
    path: [PATH_CAP]u8,
    len: usize,
    ok: bool,
};

pub const FileSource = struct {
    f: file_mod.File,
};

const SliceSource = struct {
    data: []const u8,
    pos: usize,
};

const BufSink = struct {
    buf: []u8,
    len: usize,
};

var g_qr_arena_buf: [QR_ARENA_BUF]u8 = undefined;

fn eq(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (a[i] != b[i]) return false;
    }
    return true;
}

fn eqIgnoreCase(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        var ca = a[i];
        var cb = b[i];
        if (ca >= 'A' and ca <= 'Z') ca += 32;
        if (cb >= 'A' and cb <= 'Z') cb += 32;
        if (ca != cb) return false;
    }
    return true;
}

fn startsWith(s: []const u8, prefix: []const u8) bool {
    if (s.len < prefix.len) return false;
    var i: usize = 0;
    while (i < prefix.len) : (i += 1) {
        if (s[i] != prefix[i]) return false;
    }
    return true;
}

fn copyInto(dst: []u8, src: []const u8) usize {
    var n = src.len;
    if (n > dst.len) n = dst.len;
    var i: usize = 0;
    while (i < n) : (i += 1) dst[i] = src[i];
    return n;
}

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

fn appendI64(dst: []u8, at: *usize, v: i64) bool {
    if (v < 0) return false;
    var tmp: [20]u8 = undefined;
    var n: usize = 0;
    var x = v;
    if (x == 0) {
        tmp[0] = '0';
        n = 1;
    }
    while (x > 0) : (x = x / 10) {
        if (n >= tmp.len) return false;
        tmp[n] = @intCast(u8, x % 10 + 48);
        n += 1;
    }
    if (at.* + n > dst.len) return false;
    var i: usize = 0;
    while (i < n) : (i += 1) dst[at.* + i] = tmp[n - 1 - i];
    at.* += n;
    return true;
}

fn basename(path: []const u8) []const u8 {
    var start: usize = 0;
    var i: usize = 0;
    while (i < path.len) : (i += 1) {
        if (path[i] == '/' or path[i] == '\\') start = i + 1;
    }
    return path[start..];
}

fn extIs(name: []const u8, ext: []const u8) bool {
    if (name.len < ext.len) return false;
    return eqIgnoreCase(name[name.len - ext.len ..], ext);
}

pub fn contentTypeFor(path: []const u8) []const u8 {
    const name = basename(path);
    if (extIs(name, ".mp4") or extIs(name, ".m4v")) return "video/mp4";
    if (extIs(name, ".mov")) return "video/quicktime";
    if (extIs(name, ".avi")) return "video/x-msvideo";
    if (extIs(name, ".mkv")) return "video/x-matroska";
    if (extIs(name, ".webm")) return "video/webm";
    if (extIs(name, ".mpeg") or extIs(name, ".mpg")) return "video/mpeg";
    if (extIs(name, ".wmv")) return "video/x-ms-wmv";
    return "application/octet-stream";
}

fn titleFromFilename(name: []const u8, out: []u8) []const u8 {
    var n: usize = 0;
    var i: usize = 0;
    while (i < name.len and n < out.len) : (i += 1) {
        var c = name[i];
        if (c < 32 or c > 126) c = ' ';
        out[n] = c;
        n += 1;
    }
    while (n > 0 and out[n - 1] == ' ') n -= 1;
    if (n == 0) {
        n = copyInto(out, "Z98 upload");
    }
    return out[0..n];
}

fn bufJsonString(b: *std.buf.Buf, s: []const u8) UploadError!void {
    std.buf.appendByte(b, '"') catch return error.OutOfMemory;
    var i: usize = 0;
    while (i < s.len) : (i += 1) {
        const c = s[i];
        if (c == '"' or c == '\\') {
            std.buf.appendByte(b, '\\') catch return error.OutOfMemory;
            std.buf.appendByte(b, c) catch return error.OutOfMemory;
        } else {
            std.buf.appendByte(b, c) catch return error.OutOfMemory;
        }
    }
    std.buf.appendByte(b, '"') catch return error.OutOfMemory;
}

fn buildVideoResource(arena: *arena_mod.Arena, filename: []const u8) UploadError![]const u8 {
    var title_buf: [100]u8 = undefined;
    const title = titleFromFilename(filename, title_buf[0..]);
    var b = std.buf.init(arena);
    std.buf.append(&b, "{\"snippet\":{\"title\":") catch return error.OutOfMemory;
    try bufJsonString(&b, title);
    std.buf.append(&b, ",\"description\":\"Uploaded from Z98\"},\"status\":{\"privacyStatus\":\"private\"}}") catch return error.OutOfMemory;
    return std.buf.slice(&b);
}

fn buildBearer(arena: *arena_mod.Arena, access_token: []const u8) UploadError![]const u8 {
    const need: usize = 7 + access_token.len;
    const buf = arena_mod.alloc(arena, need) catch return error.OutOfMemory;
    var at: usize = 0;
    if (!appendStr(buf[0..need], &at, "Bearer ")) return error.OutOfMemory;
    if (!appendStr(buf[0..need], &at, access_token)) return error.OutOfMemory;
    return buf[0..at];
}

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

fn sliceSourceRead(ctx: *void, dst: []u8) http.HttpError!usize {
    const s: *SliceSource = @ptrCast(*SliceSource, ctx);
    if (s.pos >= s.data.len) return 0;
    var n = s.data.len - s.pos;
    if (n > dst.len) n = dst.len;
    var i: usize = 0;
    while (i < n) : (i += 1) dst[i] = s.data[s.pos + i];
    s.pos += n;
    return n;
}

fn sinkWrite(ctx: *void, data: []const u8) http.HttpError!void {
    const s: *BufSink = @ptrCast(*BufSink, ctx);
    if (s.len + data.len > s.buf.len) return error.TooLarge;
    var i: usize = 0;
    while (i < data.len) : (i += 1) s.buf[s.len + i] = data[i];
    s.len += data.len;
}

fn discardWrite(ctx: *void, data: []const u8) http.HttpError!void {
    _ = ctx;
    _ = data;
    return;
}

// --- reconnecting session transport ----------------------------------------

pub const SessionTransport = struct {
    factory: *http.TransportFactory,
    url: []const u8,
    current: http.HttpTransport,
    have_current: bool,
    compact_arena: ?*arena_mod.Arena,
    compact_base: usize,
    compact_base_set: bool,
    wrote_head: bool,
};

fn stWrite(ctx: *void, data: []const u8) !usize {
    const s: *SessionTransport = @ptrCast(*SessionTransport, ctx);
    if (!s.have_current) {
        s.current = s.factory.open_fn(s.factory.state, s.url) catch |e| return e;
        s.have_current = true;
        s.wrote_head = false;
    }
    const n = try s.current.write_fn(s.current.state, data);
    if (!s.wrote_head) {
        s.wrote_head = true;
        if (s.compact_arena) |ar| {
            if (n == data.len) {
                if (!s.compact_base_set) {
                    const head_addr = @ptrToInt(data.ptr);
                    const arena_addr = @ptrToInt(ar.data);
                    if (head_addr >= arena_addr) {
                        s.compact_base = head_addr - arena_addr;
                        s.compact_base_set = true;
                    }
                }
                if (s.compact_base_set and s.compact_base <= ar.used) {
                    ar.used = s.compact_base;
                }
            }
        }
    }
    return n;
}

fn stRead(ctx: *void, dst: []u8) !usize {
    const s: *SessionTransport = @ptrCast(*SessionTransport, ctx);
    if (!s.have_current) return error.BadResponse;
    return s.current.read_fn(s.current.state, dst);
}

fn stClose(ctx: *void) void {
    const s: *SessionTransport = @ptrCast(*SessionTransport, ctx);
    if (s.have_current) {
        s.current.close_fn(s.current.state);
        s.have_current = false;
    }
}

pub fn initSessionTransport(st: *SessionTransport, factory: *http.TransportFactory,
    url: []const u8, out: *http.HttpTransport) void {
    st.factory = factory;
    st.url = url;
    st.have_current = false;
    st.compact_arena = null;
    st.compact_base = 0;
    st.compact_base_set = false;
    st.wrote_head = false;
    out.* = .{
        .state = @ptrCast(*void, st),
        .read_fn = stRead,
        .write_fn = stWrite,
        .close_fn = stClose,
    };
}

// Compact the HTTP scratch arena back to the start of the request head after
// each request head is written. std_http allocates a 1 MiB stream buffer per
// request from the caller arena; uploadStream keeps the chunk buffer below this
// base, so this bounds a multi-chunk upload instead of growing by 1 MiB per
// chunk. The response headers live above the base and are only discarded when
// the next request head is written (after uploadStream has consumed them).
pub fn compactSessionTransport(st: *SessionTransport, arena: *arena_mod.Arena) void {
    st.compact_arena = arena;
    st.compact_base = 0;
    st.compact_base_set = false;
}

// --- file identity / early eligibility -------------------------------------

pub fn inspectFile(path: []const u8, scratch: *arena_mod.Arena, out: *state_mod.Identity) UploadError!void {
    _ = scratch;
    var fbuf: [64]u8 = undefined;
    var far = arena_mod.init(fbuf[0..]);
    const f = file_mod.open(&far, path, file_mod.Mode.Read) catch return error.OpenFailed;
    const total = file_mod.size(&f) catch {
        file_mod.close(&f);
        return error.SizeFailed;
    };
    if (total < 0) {
        file_mod.close(&f);
        return error.SizeFailed;
    }
    if (total == 0) {
        file_mod.close(&f);
        return error.EmptyFile;
    }
    var state = crypto.crc32Init();
    var buf: [IO_BUF]u8 = undefined;
    while (true) {
        const n = file_mod.read(&f, buf[0..]) catch {
            file_mod.close(&f);
            return error.ReadFailed;
        };
        if (n == 0) break;
        state = crypto.crc32Update(state, buf[0..n]);
    }
    file_mod.close(&f);
    out.size_lo = @intCast(u32, total & 4294967295);
    out.size_hi = @intCast(u32, (total >> 32) & 4294967295);
    out.crc = crypto.crc32Final(state);
}

pub fn fileSourceInit(src: *FileSource, f: file_mod.File, total: i64) up.UploadSource {
    src.f = f;
    return up.UploadSource{
        .ctx = @ptrCast(*void, src),
        .read_fn = fileSourceRead,
        .reset_fn = fileSourceReset,
        .total_lo = @intCast(u32, total & 4294967295),
        .total_hi = @intCast(u32, (total >> 32) & 4294967295),
    };
}

fn fileSourceRead(ctx: *void, dst: []u8) up.UploadError!usize {
    const s: *FileSource = @ptrCast(*FileSource, ctx);
    return file_mod.read(&s.f, dst) catch return error.ReadFailed;
}

fn fileSourceReset(ctx: *void) up.UploadError!void {
    const s: *FileSource = @ptrCast(*FileSource, ctx);
    _ = file_mod.seek(&s.f, 0, file_mod.SeekWhence.Set) catch return error.ReadFailed;
}

// --- start / status ---------------------------------------------------------

pub fn startSession(factory: *http.TransportFactory, access_token: []const u8,
    filename: []const u8, total: i64, ctype: []const u8,
    scratch: *arena_mod.Arena, arena: *arena_mod.Arena,
    out: *SessionOut) UploadError!void {
    out.session_len = 0;
    if (access_token.len == 0 or filename.len == 0) return error.BadFile;
    if (total <= 0) return error.BadFile;

    arena_mod.reset(scratch);
    const body = try buildVideoResource(arena, filename);
    const bearer = try buildBearer(arena, access_token);
    var size_buf: [24]u8 = undefined;
    var sp: usize = 0;
    if (!appendI64(size_buf[0..], &sp, total)) return error.BadFile;

    var headers: [3]http.Header = undefined;
    headers[0] = .{ .name = "Authorization", .value = bearer };
    headers[1] = .{ .name = "X-Upload-Content-Length", .value = size_buf[0..sp] };
    headers[2] = .{ .name = "X-Upload-Content-Type", .value = ctype };

    var t = factory.open_fn(factory.state, UPLOAD_URL) catch |e| {
        if (e == error.OutOfMemory) return error.OutOfMemory;
        return error.HttpFailed;
    };
    var src = SliceSource{ .data = body, .pos = 0 };
    var rsrc = http.RequestSource{ .state = @ptrCast(*void, &src), .read_fn = sliceSourceRead };
    var sink_state: u8 = 0;
    var rsink = http.ResponseSink{ .state = @ptrCast(*void, &sink_state), .write_fn = discardWrite };
    var head: http.Response = undefined;
    http.httpRequestBodyOver(scratch, &t, "POST", UPLOAD_URL, headers[0..], body.len,
        "application/json; charset=UTF-8", "", &rsrc, &rsink, &head) catch |e| {
        if (e == error.OutOfMemory) return error.OutOfMemory;
        return error.HttpFailed;
    };
    if (head.status != 200) return error.BadResponse;
    const loc = findHeader(head, "Location");
    if (loc.len == 0 or loc.len > state_mod.SESSION_CAP) return error.BadResponse;
    out.session_len = copyInto(out.session[0..], loc);
}

fn parseRangeEnd(value: []const u8) i64 {
    if (value.len == 0) return 0;
    var p: usize = 0;
    if (value.len >= 6 and eqIgnoreCase(value[0..6], "bytes=")) {
        p = 6;
    } else if (value.len >= 6 and eqIgnoreCase(value[0..6], "bytes ")) {
        p = 6;
    } else {
        return -1;
    }
    while (p < value.len and value[p] >= '0' and value[p] <= '9') : (p += 1) {}
    if (p >= value.len or value[p] != '-') return -1;
    p += 1;
    var any = false;
    var end: i64 = 0;
    while (p < value.len and value[p] >= '0' and value[p] <= '9') : (p += 1) {
        if (end > 900000000000000000) return -1;
        end = end * 10 + @intCast(i64, value[p] - 48);
        any = true;
    }
    if (!any) return -1;
    return end + 1;
}

fn skipValue(p: *json.Parser, arena: *arena_mod.Arena, first: json.JsonEvent) UploadError!void {
    var depth: usize = 0;
    var ev = first;
    while (true) {
        switch (ev) {
            .object_begin => depth += 1,
            .array_begin => depth += 1,
            .object_end => {
                if (depth > 0) depth -= 1;
            },
            .array_end => {
                if (depth > 0) depth -= 1;
            },
            else => {},
        }
        if (depth == 0) return;
        ev = json.next(p, arena) catch return error.BadResponse;
    }
}

fn parseVideoId(body: []const u8, arena: *arena_mod.Arena, out: *StatusResult) UploadError!void {
    out.video_id_len = 0;
    var p = json.init(body);
    const first = json.next(&p, arena) catch return error.BadResponse;
    switch (first) {
        .object_begin => {},
        else => return error.BadResponse,
    }
    while (true) {
        const ev = json.next(&p, arena) catch return error.BadResponse;
        switch (ev) {
            .object_end => break,
            .key => |k| {
                const v = json.next(&p, arena) catch return error.BadResponse;
                if (eq(k, "id")) {
                    switch (v) {
                        .string => |s| {
                            if (s.len > VIDEO_ID_CAP) return error.BadResponse;
                            out.video_id_len = copyInto(out.video_id[0..], s);
                        },
                        else => return error.BadResponse,
                    }
                } else {
                    try skipValue(&p, arena, v);
                }
            },
            else => return error.BadResponse,
        }
    }
    if (out.video_id_len == 0) return error.BadResponse;
}

// `scratch` must be distinct from `arena`: it is reset before every status
// attempt so the std_http 1 MiB stream buffer does not accumulate across a 5xx
// retry. `arena` keeps the bearer text and 2 KB response buffer alive.
pub fn statusQuery(factory: *http.TransportFactory, access_token: []const u8,
    session: []const u8, total: i64, scratch: *arena_mod.Arena,
    arena: *arena_mod.Arena, resp_buf: []u8, out: *StatusResult) UploadError!void {
    out.status = 0;
    out.complete = false;
    out.confirmed = 0;
    out.video_id_len = 0;
    if (session.len == 0 or total <= 0) return error.BadFile;

    const bearer = try buildBearer(arena, access_token);
    var range_buf: [64]u8 = undefined;
    var rp: usize = 0;
    if (!appendStr(range_buf[0..], &rp, "bytes */")) return error.BadFile;
    if (!appendI64(range_buf[0..], &rp, total)) return error.BadFile;

    var headers: [2]http.Header = undefined;
    headers[0] = .{ .name = "Authorization", .value = bearer };
    headers[1] = .{ .name = "Content-Range", .value = range_buf[0..rp] };

    var attempts: u8 = 0;
    while (true) {
        arena_mod.reset(scratch);
        var st: SessionTransport = undefined;
        var t: http.HttpTransport = undefined;
        initSessionTransport(&st, factory, session, &t);
        var sink = BufSink{ .buf = resp_buf, .len = 0 };
        var src = SliceSource{ .data = "", .pos = 0 };
        var rsrc = http.RequestSource{ .state = @ptrCast(*void, &src), .read_fn = sliceSourceRead };
        var rsink = http.ResponseSink{ .state = @ptrCast(*void, &sink), .write_fn = sinkWrite };
        var head: http.Response = undefined;
        http.httpRequestBodyOver(scratch, &t, "PUT", session, headers[0..], 0, "", "",
            &rsrc, &rsink, &head) catch |e| {
            if (e == error.OutOfMemory) return error.OutOfMemory;
            return error.HttpFailed;
        };
        out.status = head.status;
        if (isSuccess(head.status)) {
            out.complete = true;
            out.confirmed = total;
            try parseVideoId(resp_buf[0..sink.len], scratch, out);
            return;
        }
        if (head.status == 308) {
            const ack = parseRangeEnd(findHeader(head, "Range"));
            if (ack < 0 or ack > total) return error.BadResponse;
            out.confirmed = ack;
            return;
        }
        if (head.status == 404) return error.SessionLost;
        if (isTransient(head.status)) {
            if (attempts >= MAX_ATTEMPTS) return error.HttpFailed;
            attempts += 1;
            sleep_fn(up.backoffDelayMs(attempts));
            continue;
        }
        return error.NonRetryable;
    }
}

// --- chunk push / orchestration --------------------------------------------

pub fn pushChunks(factory: *http.TransportFactory, access_token: []const u8,
    session: []const u8, total: i64, ctype: []const u8, source: *up.UploadSource,
    persisted: *state_mod.Persisted, state_path: []const u8,
    arena: *arena_mod.Arena) UploadError!void {
    if (session.len == 0 or total <= 0) return error.BadFile;
    const bearer = try buildBearer(arena, access_token);
    var headers: [1]http.Header = undefined;
    headers[0] = .{ .name = "Authorization", .value = bearer };

    var ustate = up.UploadState{
        .version = 1,
        .offset_lo = persisted.confirmed_lo,
        .offset_hi = persisted.confirmed_hi,
        .attempts = 0,
        .next_delay_ms = 0,
    };
    var ures = up.UploadResult{ .location = undefined, .location_len = 0 };
    var st: SessionTransport = undefined;
    var t: http.HttpTransport = undefined;
    initSessionTransport(&st, factory, session, &t);
    compactSessionTransport(&st, arena);

    up.uploadStream(&t, "PUT", session, headers[0..], ctype, source, &ustate,
        CHUNK_SIZE, arena, &ures) catch |e| {
        const at = up.totalFromHiLo(ustate.offset_lo, ustate.offset_hi);
        if (at >= 0) state_mod.setConfirmed(persisted, at);
        state_mod.save(persisted, state_path) catch {};
        if (e == error.TooLarge) return error.TooLarge;
        if (e == error.ReadFailed) return error.ReadFailed;
        if (e == error.NonRetryable) return error.NonRetryable;
        return error.HttpFailed;
    };
    state_mod.setConfirmed(persisted, total);
    state_mod.save(persisted, state_path) catch return error.BadResponse;
}

pub fn uploadSource(factory: *http.TransportFactory, access_token: []const u8,
    filename: []const u8, identity: *const state_mod.Identity, source: *up.UploadSource,
    persisted: *state_mod.Persisted, state_path: []const u8,
    scratch: *arena_mod.Arena, arena: *arena_mod.Arena, out: *Outcome) UploadError!void {
    out.video_id_len = 0;
    out.video_url_len = 0;
    out.complete = false;
    out.started_new = false;
    out.resumed = false;
    out.confirmed_lo = 0;
    out.confirmed_hi = 0;

    const total = state_mod.identitySize(identity);
    if (total <= 0) return error.BadFile;
    if (source.total_lo != identity.size_lo or source.total_hi != identity.size_hi) {
        return error.BadFile;
    }
    const ctype = contentTypeFor(filename);

    if (persisted.session_len > 0 and !state_mod.matches(persisted, identity)) {
        state_mod.clearSession(persisted);
        state_mod.clear(state_path);
    }

    if (persisted.session_len > 0 and state_mod.matches(persisted, identity)) {
        var sres: StatusResult = undefined;
        statusQuery(factory, access_token, persisted.session[0..persisted.session_len],
            total, scratch, arena, arena_alloc_resp(arena) catch return error.OutOfMemory, &sres) catch |e| {
            if (e == error.SessionLost) {
                state_mod.clearSession(persisted);
                state_mod.clear(state_path);
            } else {
                return e;
            }
        };
        if (persisted.session_len > 0) {
            if (sres.complete) {
                out.complete = true;
                out.resumed = true;
                out.video_id_len = copyInto(out.video_id[0..], sres.video_id[0..sres.video_id_len]);
                const url = buildVideoUrl(sres.video_id[0..sres.video_id_len], out.video_url[0..]) orelse return error.BadResponse;
                out.video_url_len = url.len;
                state_mod.setConfirmed(persisted, total);
                state_mod.save(persisted, state_path) catch return error.BadResponse;
                out.confirmed_lo = persisted.confirmed_lo;
                out.confirmed_hi = persisted.confirmed_hi;
                return;
            }
            if (sres.confirmed < 0 or sres.confirmed > total) return error.BadResponse;
            state_mod.setConfirmed(persisted, sres.confirmed);
            state_mod.save(persisted, state_path) catch return error.BadResponse;
            out.resumed = true;
        }
    }

    if (persisted.session_len == 0) {
        var sess: SessionOut = undefined;
        try startSession(factory, access_token, filename, total, ctype, scratch, arena, &sess);
        persisted.session_len = copyInto(persisted.session[0..], sess.session[0..sess.session_len]);
        state_mod.setIdentity(persisted, identity);
        state_mod.setConfirmed(persisted, 0);
        state_mod.save(persisted, state_path) catch return error.BadResponse;
        out.started_new = true;
    }

    try pushChunks(factory, access_token, persisted.session[0..persisted.session_len],
        total, ctype, source, persisted, state_path, arena);

    var sres: StatusResult = undefined;
    try statusQuery(factory, access_token, persisted.session[0..persisted.session_len],
        total, scratch, arena, arena_alloc_resp(arena) catch return error.OutOfMemory, &sres);
    if (!sres.complete) return error.BadResponse;
    out.complete = true;
    out.video_id_len = copyInto(out.video_id[0..], sres.video_id[0..sres.video_id_len]);
    const url = buildVideoUrl(sres.video_id[0..sres.video_id_len], out.video_url[0..]) orelse return error.BadResponse;
    out.video_url_len = url.len;
    state_mod.setConfirmed(persisted, total);
    state_mod.save(persisted, state_path) catch return error.BadResponse;
    out.confirmed_lo = persisted.confirmed_lo;
    out.confirmed_hi = persisted.confirmed_hi;
}

fn arena_alloc_resp(arena: *arena_mod.Arena) UploadError![]u8 {
    const p = arena_mod.alloc(arena, RESP_CAP) catch return error.OutOfMemory;
    return p[0..RESP_CAP];
}

pub fn uploadFile(factory: *http.TransportFactory, access_token: []const u8,
    path: []const u8, identity: *const state_mod.Identity,
    persisted: *state_mod.Persisted, state_path: []const u8,
    scratch: *arena_mod.Arena, arena: *arena_mod.Arena, out: *Outcome) UploadError!void {
    var fbuf: [64]u8 = undefined;
    var far = arena_mod.init(fbuf[0..]);
    const f = file_mod.open(&far, path, file_mod.Mode.Read) catch return error.OpenFailed;
    const total = file_mod.size(&f) catch {
        file_mod.close(&f);
        return error.SizeFailed;
    };
    if (total <= 0) {
        file_mod.close(&f);
        if (total == 0) return error.EmptyFile;
        return error.SizeFailed;
    }
    if (total != state_mod.identitySize(identity)) {
        file_mod.close(&f);
        return error.BadFile;
    }
    var fs: FileSource = undefined;
    const src = fileSourceInit(&fs, f, total);
    const r = uploadSource(factory, access_token, basename(path), identity, &src,
        persisted, state_path, scratch, arena, out);
    file_mod.close(&f);
    return r;
}

// --- video URL / quota / QR -------------------------------------------------

pub fn buildVideoUrl(id: []const u8, out: []u8) ?[]const u8 {
    if (id.len == 0) return null;
    var at: usize = 0;
    if (!appendStr(out, &at, "https://youtu.be/")) return null;
    if (!appendStr(out, &at, id)) return null;
    return out[0..at];
}

pub fn quotaText(out: []u8) []const u8 {
    const s = "quota: videos.insert 1 unit; 100/day bucket (10000/day overall); resets midnight PT";
    const n = copyInto(out, s);
    return out[0..n];
}

fn joinPath(dir: []const u8, name: []const u8, out: []u8) ?[]const u8 {
    var sep = false;
    if (dir.len > 0) {
        const last = dir[dir.len - 1];
        if (last != '\\' and last != '/') sep = true;
    }
    var need = dir.len + name.len;
    if (sep) need += 1;
    if (need > out.len) return null;
    var at: usize = 0;
    var i: usize = 0;
    while (i < dir.len) : (i += 1) {
        out[at] = dir[i];
        at += 1;
    }
    if (sep) {
        out[at] = '\\';
        if (!@isWindows()) out[at] = '/';
        at += 1;
    }
    i = 0;
    while (i < name.len) : (i += 1) {
        out[at] = name[i];
        at += 1;
    }
    return out[0..need];
}

fn writeQrBmp(path: []const u8, q: *const qr.QrCode) bool {
    var ar = arena_mod.init(g_qr_arena_buf[0..]);
    arena_mod.reset(&ar);
    var f = file_mod.open(&ar, path, file_mod.Mode.Write) catch return false;
    var w: bmp.BmpWriter = undefined;
    w.file = &f;

    const n: usize = @intCast(usize, q.size);
    const cells: usize = n + 8;
    const dim: usize = cells * QR_SCALE;
    const stride_i: i32 = @intCast(i32, ((dim + 31) / 32) * 4);
    const stride: usize = @intCast(usize, stride_i);

    var ok = true;
    bmp.write1BitHeader(&w, @intCast(i32, dim), @intCast(i32, dim)) catch {
        ok = false;
    };

    var cellbuf: [QR_CELL_BUF]u8 = undefined;
    qr.renderCells(q, cellbuf[0..], cells);

    var row: [QR_ROW_BUF]u8 = undefined;
    var y: i32 = @intCast(i32, dim) - 1;
    while (ok and y >= 0) : (y -= 1) {
        var z: usize = 0;
        while (z < stride) : (z += 1) row[z] = 0;
        const cy: usize = @intCast(usize, y) / QR_SCALE;
        var px: usize = 0;
        while (px < dim) : (px += 1) {
            const cx = px / QR_SCALE;
            if (cellbuf[cy * cells + cx] == 0) {
                const mask: u32 = @intCast(u32, 1) << @intCast(u32, 7 - (px & 7));
                row[px >> 3] = row[px >> 3] | @intCast(u8, mask);
            }
        }
        bmp.writeRow(&w, row[0..stride]) catch {
            ok = false;
        };
    }
    if (ok) {
        bmp.finish(&w) catch {
            ok = false;
        };
    }
    file_mod.close(&f);
    if (!ok) {
        file_mod.remove(path) catch {};
        return false;
    }
    return true;
}

fn writeUrlBmp(url: []const u8, path: []const u8) bool {
    if (url.len == 0) return false;
    const width: usize = 8 * url.len + 8;
    const height: usize = 16;
    const stride: usize = ((width + 31) / 32) * 4;
    if (stride > URL_BMP_ROW_BUF) return false;

    var ar = arena_mod.init(g_qr_arena_buf[0..]);
    arena_mod.reset(&ar);
    var f = file_mod.open(&ar, path, file_mod.Mode.Write) catch return false;
    var w: bmp.BmpWriter = undefined;
    w.file = &f;

    var ok = true;
    bmp.write1BitHeader(&w, @intCast(i32, width), @intCast(i32, height)) catch {
        ok = false;
    };

    var row: [URL_BMP_ROW_BUF]u8 = undefined;
    var my: usize = 0;
    while (ok and my < height) : (my += 1) {
        var z: usize = 0;
        while (z < stride) : (z += 1) row[z] = 0xFF;
        const gy: usize = height - 1 - my;
        var ci: usize = 0;
        while (ci < url.len) : (ci += 1) {
            var code: u8 = url[ci];
            if (code < 32 or code > 126) code = 32;
            const gi: usize = @intCast(usize, code - 32);
            const bits: u8 = img.GLYPHS[gi][gy];
            if (bits == 0) continue;
            var mask: u8 = 0x80;
            var gx: usize = 0;
            while (gx < 8) : (gx += 1) {
                if ((bits & mask) != 0) {
                    const px: usize = 4 + ci * 8 + gx;
                    const bit: u32 = @intCast(u32, 1) << @intCast(u32, 7 - (px & 7));
                    row[px >> 3] = row[px >> 3] & ~@intCast(u8, bit);
                }
                mask = mask >> 1;
            }
        }
        bmp.writeRow(&w, row[0..stride]) catch {
            ok = false;
        };
    }
    if (ok) {
        bmp.finish(&w) catch {
            ok = false;
        };
    }
    file_mod.close(&f);
    if (!ok) {
        file_mod.remove(path) catch {};
        return false;
    }
    return true;
}

pub fn writeQr(url: []const u8, dir: []const u8, out: *QrOut) bool {
    out.len = 0;
    out.ok = false;
    const path = joinPath(dir, QR_FILE, out.path[0..]) orelse return false;
    out.len = path.len;

    var ok = false;
    if (url.len <= qr.MAX_URL) {
        var q: qr.QrCode = undefined;
        qr.encodeBytes(url, &q) catch {
            out.len = 0;
            return false;
        };
        ok = writeQrBmp(path, &q);
    } else {
        ok = writeUrlBmp(url, path);
    }
    if (!ok) {
        out.len = 0;
        return false;
    }
    out.ok = true;
    return true;
}
