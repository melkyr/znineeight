// atproto.zig — Bluesky / AT Protocol publish core for z98sky (P5-M4C 11).
//
// Flow: createSession (app password) -> decode/downscale the image -> encode a
// fixed-Huffman PNG -> uploadBlob (<= 1,000,000 bytes) -> createRecord with an
// `app.bsky.feed.post` and an `app.bsky.embed.images` embed -> web post URL.
//
// The long edge is downscaled to <= 1000 px. If the encoded PNG is still above
// the blob limit, the image is retried at 20% smaller dimensions for at most 4
// attempts; if none fit, the post falls back to text only and reports the
// reason. `createdAt` is always std_time.formatIso8601UtcMillis
// (YYYY-MM-DDTHH:MM:SS.000Z). Text is ASCII and capped at 300 bytes.
//
// A 401 on uploadBlob/createRecord triggers one refreshSession and a retry.
// The app password and JWTs are never formatted into output or errors; the
// credential file goes through examples/z98/common/cred.zig.
//
// QR output is a 1-bit BMP. The post URL is
// https://bsky.app/profile/<handle-or-did>/post/<rkey>; when it exceeds
// std_qr.MAX_URL (134) the same path writes a text BMP and the caller still
// prints the URL.
//
// Z98 subset only; direct imports (no std barrel except std).

const std = @import("std");
const arena_mod = @import("std_arena.zig");
const file_mod = @import("std_file.zig");
const time = @import("std_time.zig");
const json = @import("std_json.zig");
const jsonw = @import("std_jsonw.zig");
const parse_mod = @import("std_parse.zig");
const qr = @import("std_qr.zig");
const bmp = @import("std_bmp.zig");
const img = @import("std_image.zig");
const png_mod = @import("std_png.zig");
const pngenc_mod = @import("std_pngenc.zig");
const jpeg_mod = @import("std_jpeg.zig");
const gif_mod = @import("std_gif.zig");
const tga_mod = @import("std_tga.zig");
const pnm_mod = @import("std_pnm.zig");
const http = @import("std_http.zig");

pub const CRED_FILE: []const u8 = "z98sky.cred";
pub const QR_FILE: []const u8 = "z98sky-qr.bmp";
pub const URL_CREATE_SESSION: []const u8 = "https://bsky.social/xrpc/com.atproto.server.createSession";
pub const URL_REFRESH_SESSION: []const u8 = "https://bsky.social/xrpc/com.atproto.server.refreshSession";
pub const URL_UPLOAD_BLOB: []const u8 = "https://bsky.social/xrpc/com.atproto.repo.uploadBlob";
pub const URL_CREATE_RECORD: []const u8 = "https://bsky.social/xrpc/com.atproto.repo.createRecord";

pub const MAX_BLOB: usize = 1000000;
pub const MAX_TEXT: usize = 300;
pub const LONG_EDGE: i32 = 1000;
pub const MAX_ATTEMPTS: u8 = 4;
pub const DECODE_MAX_PIXELS: i32 = 4000000;

pub const JWT_CAP: usize = 4096;
pub const HANDLE_CAP: usize = 256;
pub const DID_CAP: usize = 256;
pub const PASS_CAP: usize = 1024;
pub const BLOB_CAP: usize = 1024;
pub const URI_CAP: usize = 512;
pub const URL_CAP: usize = 1024;
pub const PATH_CAP: usize = 512;
pub const REASON_CAP: usize = 128;
pub const RESP_CAP: usize = 65536;

pub const QR_SCALE: usize = 4;
const QR_CELL_BUF: usize = 2401;
const QR_ROW_BUF: usize = 64;
const URL_BMP_ROW_BUF: usize = 2048;
const QR_ARENA_BUF: usize = 16384;

pub const SkyError = error{
    BadCredential,
    BadSession,
    AuthFailed,
    RefreshFailed,
    UploadFailed,
    PostFailed,
    BlobTooLarge,
    NotImage,
    BadImage,
    TextTooLong,
    BadText,
    BadJson,
    UrlTooLong,
    HttpFailed,
    OutOfMemory,
};

pub const Session = struct {
    access_jwt: [JWT_CAP]u8,
    access_len: usize,
    refresh_jwt: [JWT_CAP]u8,
    refresh_len: usize,
    handle: [HANDLE_CAP]u8,
    handle_len: usize,
    did: [DID_CAP]u8,
    did_len: usize,
};

pub const Blob = struct {
    link: [BLOB_CAP]u8,
    link_len: usize,
    mime: [64]u8,
    mime_len: usize,
    size: i64,
    json: [BLOB_CAP]u8,
    json_len: usize,
};

pub const Prepared = struct {
    have_blob: bool,
    bytes: []const u8,
    attempts: u8,
    reason: [REASON_CAP]u8,
    reason_len: usize,
};

pub const PublishResult = struct {
    uri: [URI_CAP]u8,
    uri_len: usize,
    url: [URL_CAP]u8,
    url_len: usize,
    used_image: bool,
    attempts: u8,
    reason: [REASON_CAP]u8,
    reason_len: usize,
    qr_path: [PATH_CAP]u8,
    qr_len: usize,
    qr_ok: bool,
};

const Reply = struct {
    status: u16,
    body: []u8,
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

fn copyInto(dst: []u8, src: []const u8) usize {
    var n: usize = src.len;
    if (n > dst.len) n = dst.len;
    var i: usize = 0;
    while (i < n) : (i += 1) dst[i] = src[i];
    return n;
}

fn setString(dst: []u8, len: *usize, s: []const u8) SkyError!void {
    if (s.len > dst.len) return error.BadSession;
    len.* = copyInto(dst, s);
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

fn startsWith(s: []const u8, prefix: []const u8) bool {
    if (s.len < prefix.len) return false;
    var i: usize = 0;
    while (i < prefix.len) : (i += 1) {
        if (s[i] != prefix[i]) return false;
    }
    return true;
}

fn splitCredential(cred: []const u8, handle: *[]const u8, password: *[]const u8) SkyError!void {
    var colon: usize = cred.len;
    var i: usize = 0;
    while (i < cred.len) : (i += 1) {
        const ch = cred[i];
        if (ch < 32 or ch > 126) return error.BadCredential;
        if (ch == ':' and colon == cred.len) colon = i;
    }
    if (colon == 0 or colon == cred.len or colon + 1 == cred.len) return error.BadCredential;
    handle.* = cred[0..colon];
    password.* = cred[colon + 1 ..];
    if (handle.*.len > HANDLE_CAP or password.*.len > PASS_CAP) return error.BadCredential;
}

pub fn validateText(text: []const u8) SkyError!void {
    if (text.len > MAX_TEXT) return error.TextTooLong;
    var i: usize = 0;
    while (i < text.len) : (i += 1) {
        const c = text[i];
        if (c < 32 or c > 126) return error.BadText;
    }
}

// Build the default post text from the input filename: printable ASCII only,
// capped at 300 bytes, with a stable fallback for an empty result.
pub fn textFromFilename(name: []const u8, out: []u8) []const u8 {
    var n: usize = 0;
    var i: usize = 0;
    while (i < name.len and n < MAX_TEXT) : (i += 1) {
        const c = name[i];
        if (c >= 32 and c <= 126 and c != '"' and c != '\\') {
            out[n] = c;
            n += 1;
        }
    }
    if (n == 0) {
        const fallback = "Posted from Z98";
        n = copyInto(out, fallback);
    }
    return out[0..n];
}

pub fn blobFits(len: usize) bool {
    return len <= MAX_BLOB;
}

pub fn checkBlobSize(len: usize) SkyError!void {
    if (!blobFits(len)) return error.BlobTooLarge;
}

pub fn initialDims(w: i32, h: i32, out: *img.Dim) void {
    var tw: i32 = w;
    var th: i32 = h;
    if (w >= h and w > LONG_EDGE) {
        tw = LONG_EDGE;
        const nh: i64 = (@intCast(i64, h) * LONG_EDGE) / @intCast(i64, w);
        th = @intCast(i32, nh);
        if (th < 1) th = 1;
    } else if (h > LONG_EDGE) {
        th = LONG_EDGE;
        const nw: i64 = (@intCast(i64, w) * LONG_EDGE) / @intCast(i64, h);
        tw = @intCast(i32, nw);
        if (tw < 1) tw = 1;
    }
    out.* = .{ .w = tw, .h = th };
}

pub fn shrinkDims(w: i32, h: i32, out: *img.Dim) void {
    var nw: i32 = @intCast(i32, (@intCast(i64, w) * 4) / 5);
    var nh: i32 = @intCast(i32, (@intCast(i64, h) * 4) / 5);
    if (nw < 1) nw = 1;
    if (nh < 1) nh = 1;
    out.* = .{ .w = nw, .h = nh };
}

fn sliceSourceRead(ctx: *void, dst: []u8) http.HttpError!usize {
    const s: *SliceSource = @ptrCast(*SliceSource, ctx);
    if (s.pos >= s.data.len) return 0;
    var n: usize = s.data.len - s.pos;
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

fn httpPost(factory: *http.TransportFactory, url: []const u8, bearer: ?[]const u8,
    content_type: []const u8, body: []const u8, scratch: *arena_mod.Arena,
    resp_buf: []u8) SkyError!Reply {
    arena_mod.reset(scratch);

    var hdr_buf: [1]http.Header = undefined;
    var headers: []http.Header = hdr_buf[0..0];
    if (bearer) |tok| {
        const need: usize = 7 + tok.len;
        const vbuf = arena_mod.alloc(scratch, need) catch return error.OutOfMemory;
        var at: usize = 0;
        if (!appendStr(vbuf[0..need], &at, "Bearer ")) return error.OutOfMemory;
        if (!appendStr(vbuf[0..need], &at, tok)) return error.OutOfMemory;
        hdr_buf[0] = .{ .name = "Authorization", .value = vbuf[0..at] };
        headers = hdr_buf[0..1];
    }

    var t = factory.open_fn(factory.state, url) catch |e| {
        if (e == error.OutOfMemory) return error.OutOfMemory;
        return error.HttpFailed;
    };

    var sink = BufSink{ .buf = resp_buf, .len = 0 };
    var src = SliceSource{ .data = body, .pos = 0 };
    var rsrc = http.RequestSource{ .state = @ptrCast(*void, &src), .read_fn = sliceSourceRead };
    var rsink = http.ResponseSink{ .state = @ptrCast(*void, &sink), .write_fn = sinkWrite };
    var head: http.Response = undefined;
    http.httpRequestBodyOver(scratch, &t, "POST", url, headers, body.len,
        content_type, "application/json", &rsrc, &rsink, &head) catch |e| {
        if (e == error.OutOfMemory) return error.OutOfMemory;
        return error.HttpFailed;
    };
    return Reply{ .status = head.status, .body = resp_buf[0..sink.len] };
}

fn skipValue(p: *json.Parser, arena: *arena_mod.Arena, first: json.JsonEvent) SkyError!void {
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
        ev = json.next(p, arena) catch return error.BadJson;
    }
}

fn parseRef(p: *json.Parser, arena: *arena_mod.Arena, first: json.JsonEvent, out: *Blob) SkyError!void {
    switch (first) {
        .object_begin => {},
        else => return error.BadJson,
    }
    while (true) {
        const ev = json.next(p, arena) catch return error.BadJson;
        switch (ev) {
            .object_end => return,
            .key => |k| {
                const v = json.next(p, arena) catch return error.BadJson;
                if (eq(k, "$link")) {
                    switch (v) {
                        .string => |s| {
                            if (s.len > out.link.len) return error.BadJson;
                            out.link_len = copyInto(out.link[0..], s);
                        },
                        else => return error.BadJson,
                    }
                } else {
                    try skipValue(p, arena, v);
                }
            },
            else => return error.BadJson,
        }
    }
}

fn parseBlobObject(p: *json.Parser, arena: *arena_mod.Arena, out: *Blob) SkyError!void {
    while (true) {
        const ev = json.next(p, arena) catch return error.BadJson;
        switch (ev) {
            .object_end => return,
            .key => |k| {
                const v = json.next(p, arena) catch return error.BadJson;
                if (eq(k, "ref")) {
                    try parseRef(p, arena, v, out);
                } else if (eq(k, "mimeType")) {
                    switch (v) {
                        .string => |s| {
                            if (s.len > out.mime.len) return error.BadJson;
                            out.mime_len = copyInto(out.mime[0..], s);
                        },
                        else => return error.BadJson,
                    }
                } else if (eq(k, "size")) {
                    switch (v) {
                        .number => |s| out.size = parse_mod.parseInt64(s) orelse return error.BadJson,
                        else => return error.BadJson,
                    }
                } else {
                    try skipValue(p, arena, v);
                }
            },
            else => return error.BadJson,
        }
    }
}

fn finalizeBlob(out: *Blob) SkyError!void {
    if (out.link_len == 0 or out.mime_len == 0 or out.size < 0) return error.BadJson;
    var w = jsonw.init(out.json[0..]);
    jsonw.objBegin(&w) catch return error.BadJson;
    jsonw.objKey(&w, "$type") catch return error.BadJson;
    jsonw.str(&w, "blob") catch return error.BadJson;
    jsonw.objKey(&w, "ref") catch return error.BadJson;
    jsonw.objBegin(&w) catch return error.BadJson;
    jsonw.objKey(&w, "$link") catch return error.BadJson;
    jsonw.str(&w, out.link[0..out.link_len]) catch return error.BadJson;
    jsonw.objEnd(&w) catch return error.BadJson;
    jsonw.objKey(&w, "mimeType") catch return error.BadJson;
    jsonw.str(&w, out.mime[0..out.mime_len]) catch return error.BadJson;
    jsonw.objKey(&w, "size") catch return error.BadJson;
    jsonw.int(&w, out.size) catch return error.BadJson;
    jsonw.objEnd(&w) catch return error.BadJson;
    const body = jsonw.finish(&w) catch return error.BadJson;
    out.json_len = body.len;
}

fn parseSessionBody(body: []const u8, arena: *arena_mod.Arena, out: *Session) SkyError!void {
    out.access_len = 0;
    out.refresh_len = 0;
    out.handle_len = 0;
    out.did_len = 0;
    var p = json.init(body);
    const first = json.next(&p, arena) catch return error.BadSession;
    switch (first) {
        .object_begin => {},
        else => return error.BadSession,
    }
    while (true) {
        const ev = json.next(&p, arena) catch return error.BadSession;
        switch (ev) {
            .object_end => break,
            .key => |k| {
                const v = json.next(&p, arena) catch return error.BadSession;
                if (eq(k, "accessJwt")) {
                    switch (v) {
                        .string => |s| try setString(out.access_jwt[0..], &out.access_len, s),
                        else => return error.BadSession,
                    }
                } else if (eq(k, "refreshJwt")) {
                    switch (v) {
                        .string => |s| try setString(out.refresh_jwt[0..], &out.refresh_len, s),
                        else => return error.BadSession,
                    }
                } else if (eq(k, "handle")) {
                    switch (v) {
                        .string => |s| try setString(out.handle[0..], &out.handle_len, s),
                        else => return error.BadSession,
                    }
                } else if (eq(k, "did")) {
                    switch (v) {
                        .string => |s| try setString(out.did[0..], &out.did_len, s),
                        else => return error.BadSession,
                    }
                } else {
                    try skipValue(&p, arena, v);
                }
            },
            else => return error.BadSession,
        }
    }
    if (out.access_len == 0 or out.refresh_len == 0 or out.did_len == 0) {
        return error.BadSession;
    }
    if (out.handle_len == 0) {
        out.handle_len = copyInto(out.handle[0..], out.did[0..out.did_len]);
    }
}

pub fn createSession(factory: *http.TransportFactory, handle: []const u8,
    password: []const u8, arena: *arena_mod.Arena, scratch: *arena_mod.Arena,
    out: *Session) SkyError!void {
    if (handle.len == 0 or password.len == 0) return error.BadCredential;
    const cap: usize = handle.len + password.len + 64;
    const buf = arena_mod.alloc(arena, cap) catch return error.OutOfMemory;
    var w = jsonw.init(buf[0..cap]);
    jsonw.objBegin(&w) catch return error.BadJson;
    jsonw.objKey(&w, "identifier") catch return error.BadJson;
    jsonw.str(&w, handle) catch return error.BadJson;
    jsonw.objKey(&w, "password") catch return error.BadJson;
    jsonw.str(&w, password) catch return error.BadJson;
    jsonw.objEnd(&w) catch return error.BadJson;
    const body = jsonw.finish(&w) catch return error.BadJson;
    const resp = arena_mod.alloc(arena, RESP_CAP) catch return error.OutOfMemory;

    const r = try httpPost(factory, URL_CREATE_SESSION,
        null, "application/json", body, scratch, resp[0..RESP_CAP]);
    if (r.status != 200) return error.AuthFailed;
    try parseSessionBody(r.body, arena, out);
}

pub fn refreshSession(factory: *http.TransportFactory, refresh_jwt: []const u8,
    arena: *arena_mod.Arena, scratch: *arena_mod.Arena, out: *Session) SkyError!void {
    if (refresh_jwt.len == 0) return error.RefreshFailed;
    const resp = arena_mod.alloc(arena, RESP_CAP) catch return error.OutOfMemory;
    const r = try httpPost(factory, URL_REFRESH_SESSION,
        refresh_jwt, "", "", scratch, resp[0..RESP_CAP]);
    if (r.status != 200) return error.RefreshFailed;
    try parseSessionBody(r.body, arena, out);
}

pub fn uploadBlob(factory: *http.TransportFactory, access_jwt: []const u8,
    png: []const u8, arena: *arena_mod.Arena, scratch: *arena_mod.Arena,
    out: *Blob) SkyError!u16 {
    try checkBlobSize(png.len);
    out.link_len = 0;
    out.mime_len = 0;
    out.size = 0;
    out.json_len = 0;
    const resp = arena_mod.alloc(arena, RESP_CAP) catch return error.OutOfMemory;
    const r = try httpPost(factory, URL_UPLOAD_BLOB,
        access_jwt, "image/png", png, scratch, resp[0..RESP_CAP]);
    if (r.status != 200) return r.status;

    var p = json.init(r.body);
    const first = json.next(&p, arena) catch return error.BadJson;
    switch (first) {
        .object_begin => {},
        else => return error.BadJson,
    }
    while (true) {
        const ev = json.next(&p, arena) catch return error.BadJson;
        switch (ev) {
            .object_end => break,
            .key => |k| {
                const v = json.next(&p, arena) catch return error.BadJson;
                if (eq(k, "blob")) {
                    switch (v) {
                        .object_begin => {},
                        else => return error.BadJson,
                    }
                    try parseBlobObject(&p, arena, out);
                } else {
                    try skipValue(&p, arena, v);
                }
            },
            else => return error.BadJson,
        }
    }
    try finalizeBlob(out);
    return r.status;
}

fn rkeyFromUri(uri: []const u8, out: []u8) SkyError![]const u8 {
    var start: usize = uri.len;
    while (start > 0) {
        start -= 1;
        if (uri[start] == '/') {
            start += 1;
            break;
        }
    }
    if (start >= uri.len) return error.BadJson;
    const rkey = uri[start..];
    if (rkey.len == 0 or rkey.len > out.len) return error.BadJson;
    _ = copyInto(out, rkey);
    return out[0..rkey.len];
}

pub fn buildPostUrl(profile: []const u8, rkey: []const u8, out: []u8) SkyError![]const u8 {
    if (profile.len == 0 or rkey.len == 0) return error.BadJson;
    var at: usize = 0;
    if (!appendStr(out, &at, "https://bsky.app/profile/")) return error.UrlTooLong;
    if (!appendStr(out, &at, profile)) return error.UrlTooLong;
    if (!appendStr(out, &at, "/post/")) return error.UrlTooLong;
    if (!appendStr(out, &at, rkey)) return error.UrlTooLong;
    return out[0..at];
}

fn parseCreateRecordBody(body: []const u8, arena: *arena_mod.Arena, uri: []u8, uri_len: *usize) SkyError!void {
    var p = json.init(body);
    const first = json.next(&p, arena) catch return error.BadJson;
    switch (first) {
        .object_begin => {},
        else => return error.BadJson,
    }
    while (true) {
        const ev = json.next(&p, arena) catch return error.BadJson;
        switch (ev) {
            .object_end => break,
            .key => |k| {
                const v = json.next(&p, arena) catch return error.BadJson;
                if (eq(k, "uri")) {
                    switch (v) {
                        .string => |s| {
                            if (s.len > uri.len) return error.BadJson;
                            uri_len.* = copyInto(uri, s);
                        },
                        else => return error.BadJson,
                    }
                } else {
                    try skipValue(&p, arena, v);
                }
            },
            else => return error.BadJson,
        }
    }
    if (uri_len.* == 0) return error.BadJson;
}

pub fn createPost(factory: *http.TransportFactory, session: *const Session,
    text: []const u8, now_unix: i64, have_blob: bool, blob: *const Blob,
    arena: *arena_mod.Arena, scratch: *arena_mod.Arena, out: *PublishResult) SkyError!u16 {
    try validateText(text);
    var created_buf: [32]u8 = undefined;
    const createdAt = time.formatIso8601UtcMillis(now_unix, created_buf[0..]) orelse return error.BadText;

    const cap: usize = 4096;
    const buf = arena_mod.alloc(arena, cap) catch return error.OutOfMemory;
    var w = jsonw.init(buf[0..cap]);
    jsonw.objBegin(&w) catch return error.BadJson;
    jsonw.objKey(&w, "repo") catch return error.BadJson;
    jsonw.str(&w, session.did[0..session.did_len]) catch return error.BadJson;
    jsonw.objKey(&w, "collection") catch return error.BadJson;
    jsonw.str(&w, "app.bsky.feed.post") catch return error.BadJson;
    jsonw.objKey(&w, "record") catch return error.BadJson;
    jsonw.objBegin(&w) catch return error.BadJson;
    jsonw.objKey(&w, "$type") catch return error.BadJson;
    jsonw.str(&w, "app.bsky.feed.post") catch return error.BadJson;
    jsonw.objKey(&w, "text") catch return error.BadJson;
    jsonw.str(&w, text) catch return error.BadJson;
    jsonw.objKey(&w, "createdAt") catch return error.BadJson;
    jsonw.str(&w, createdAt) catch return error.BadJson;
    if (have_blob) {
        jsonw.objKey(&w, "embed") catch return error.BadJson;
        jsonw.objBegin(&w) catch return error.BadJson;
        jsonw.objKey(&w, "$type") catch return error.BadJson;
        jsonw.str(&w, "app.bsky.embed.images") catch return error.BadJson;
        jsonw.objKey(&w, "images") catch return error.BadJson;
        jsonw.arrayBegin(&w) catch return error.BadJson;
        jsonw.objBegin(&w) catch return error.BadJson;
        jsonw.objKey(&w, "alt") catch return error.BadJson;
        jsonw.str(&w, "") catch return error.BadJson;
        jsonw.objKey(&w, "image") catch return error.BadJson;
        jsonw.raw(&w, blob.json[0..blob.json_len]) catch return error.BadJson;
        jsonw.objEnd(&w) catch return error.BadJson;
        jsonw.arrayEnd(&w) catch return error.BadJson;
        jsonw.objEnd(&w) catch return error.BadJson;
    }
    jsonw.objEnd(&w) catch return error.BadJson;
    jsonw.objEnd(&w) catch return error.BadJson;
    const body = jsonw.finish(&w) catch return error.BadJson;

    const resp = arena_mod.alloc(arena, RESP_CAP) catch return error.OutOfMemory;
    const r = try httpPost(factory, URL_CREATE_RECORD,
        session.access_jwt[0..session.access_len], "application/json", body,
        scratch, resp[0..RESP_CAP]);
    if (r.status != 200) return r.status;

    var uri_buf: [URI_CAP]u8 = undefined;
    var uri_len: usize = 0;
    try parseCreateRecordBody(r.body, arena, uri_buf[0..], &uri_len);
    out.uri_len = copyInto(out.uri[0..], uri_buf[0..uri_len]);
    var rkey_buf: [256]u8 = undefined;
    const rkey = try rkeyFromUri(out.uri[0..out.uri_len], rkey_buf[0..]);
    const profile = if (session.handle_len > 0)
        session.handle[0..session.handle_len]
    else
        session.did[0..session.did_len];
    const url = try buildPostUrl(profile, rkey, out.url[0..]);
    out.url_len = url.len;
    return r.status;
}

fn decodeSource(src: []const u8, arena: *arena_mod.Arena) SkyError!img.Image {
    const fmt = img.sniff(src);
    switch (fmt) {
        .png => {
            const d = png_mod.pngDimensions(src) catch return error.BadImage;
            var id: img.Dim = undefined;
            initialDims(d.w, d.h, &id);
            if (id.w != d.w or id.h != d.h) {
                return png_mod.decodeScaled(src, arena, arena, DECODE_MAX_PIXELS, id.w, id.h) catch return error.BadImage;
            }
            return png_mod.decode(src, arena, arena, DECODE_MAX_PIXELS) catch return error.BadImage;
        },
        .jpeg => {
            const d = jpeg_mod.jpegDimensions(src) catch return error.BadImage;
            var scale = jpeg_mod.JpegScale.full;
            const pixels: i64 = @intCast(i64, d.w) * @intCast(i64, d.h);
            if (pixels > @intCast(i64, DECODE_MAX_PIXELS)) {
                if (pixels / 4 <= @intCast(i64, DECODE_MAX_PIXELS)) {
                    scale = .half;
                } else if (pixels / 16 <= @intCast(i64, DECODE_MAX_PIXELS)) {
                    scale = .quarter;
                } else {
                    scale = .eighth;
                }
            }
            return jpeg_mod.decodeScaled(src, arena, arena, DECODE_MAX_PIXELS, scale) catch return error.BadImage;
        },
        .bmp => return decodeBmp(src, arena),
        .gif => return gif_mod.decode(src, arena, DECODE_MAX_PIXELS) catch return error.BadImage,
        .tga => return tga_mod.decode(src, arena, DECODE_MAX_PIXELS) catch return error.BadImage,
        .pnm => return pnm_mod.decode(src, arena, DECODE_MAX_PIXELS) catch return error.BadImage,
        else => return error.NotImage,
    }
}

fn decodeBmp(src: []const u8, arena: *arena_mod.Arena) SkyError!img.Image {
    return bmp.read(src, arena, DECODE_MAX_PIXELS) catch return error.BadImage;
}

pub fn prepareBlob(src: []const u8, max_blob: usize, image_arena: *arena_mod.Arena,
    work_arena: *arena_mod.Arena, out: *Prepared) SkyError!void {
    out.have_blob = false;
    out.bytes = src[0..0];
    out.attempts = 0;
    out.reason_len = 0;

    const base = try decodeSource(src, image_arena);
    var tw: i32 = base.w;
    var th: i32 = base.h;
    var id: img.Dim = undefined;
    initialDims(base.w, base.h, &id);
    tw = id.w;
    th = id.h;

    const out_buf = arena_mod.alloc(work_arena, max_blob + 1) catch return error.OutOfMemory;
    const ws = arena_mod.alloc(work_arena, 65536) catch return error.OutOfMemory;

    var attempt: u8 = 0;
    while (attempt < MAX_ATTEMPTS) : (attempt += 1) {
        if (attempt > 0) {
            var sd: img.Dim = undefined;
            shrinkDims(tw, th, &sd);
            tw = sd.w;
            th = sd.h;
        }
        var cur = base;
        if (tw != base.w or th != base.h) {
            cur = img.boxDownscale(base, tw, th, image_arena) catch |e| {
                if (e == error.OutOfMemory) return error.OutOfMemory;
                return error.BadImage;
            };
        }
        const n = pngenc_mod.encodeCompressed(cur, out_buf[0 .. max_blob + 1], ws[0..65536]) catch |e| {
            if (e == error.OutputFull) {
                out.attempts = attempt + 1;
                continue;
            }
            if (e == error.OutOfMemory) return error.OutOfMemory;
            return error.BadImage;
        };
        out.attempts = attempt + 1;
        if (n != 0 and n <= max_blob) {
            out.have_blob = true;
            out.bytes = out_buf[0..n];
            return;
        }
    }
    const reason = "image too large";
    out.reason_len = copyInto(out.reason[0..], reason);
    return;
}

pub fn publishImageWithLimit(factory: *http.TransportFactory, cred: []const u8,
    src: []const u8, filename: []const u8, text: []const u8, now_unix: i64,
    max_blob: usize, image_arena: *arena_mod.Arena, work_arena: *arena_mod.Arena,
    scratch: *arena_mod.Arena, out: *PublishResult) SkyError!void {
    _ = filename;
    out.uri_len = 0;
    out.url_len = 0;
    out.used_image = false;
    out.attempts = 0;
    out.reason_len = 0;
    out.qr_len = 0;
    out.qr_ok = false;

    var handle: []const u8 = undefined;
    var password: []const u8 = undefined;
    try splitCredential(cred, &handle, &password);

    var session: Session = undefined;
    try createSession(factory, handle, password, work_arena, scratch, &session);

    var prep: Prepared = undefined;
    try prepareBlob(src, max_blob, image_arena, work_arena, &prep);
    out.used_image = prep.have_blob;
    out.attempts = prep.attempts;
    out.reason_len = copyInto(out.reason[0..], prep.reason[0..prep.reason_len]);

    var blob: Blob = undefined;
    if (prep.have_blob) {
        var st = try uploadBlob(factory, session.access_jwt[0..session.access_len],
            prep.bytes, work_arena, scratch, &blob);
        if (st == 401) {
            var refreshed: Session = undefined;
            try refreshSession(factory, session.refresh_jwt[0..session.refresh_len],
                work_arena, scratch, &refreshed);
            session = refreshed;
            st = try uploadBlob(factory, session.access_jwt[0..session.access_len],
                prep.bytes, work_arena, scratch, &blob);
        }
        if (st != 200) return error.UploadFailed;
    }

    var st2 = try createPost(factory, &session, text, now_unix, prep.have_blob, &blob,
        work_arena, scratch, out);
    if (st2 == 401) {
        var refreshed: Session = undefined;
        try refreshSession(factory, session.refresh_jwt[0..session.refresh_len],
            work_arena, scratch, &refreshed);
        session = refreshed;
        st2 = try createPost(factory, &session, text, now_unix, prep.have_blob, &blob,
            work_arena, scratch, out);
    }
    if (st2 != 200) return error.PostFailed;
    out.used_image = prep.have_blob;
}

pub fn publishImage(factory: *http.TransportFactory, cred: []const u8,
    src: []const u8, filename: []const u8, text: []const u8, now_unix: i64,
    image_arena: *arena_mod.Arena, work_arena: *arena_mod.Arena,
    scratch: *arena_mod.Arena, out: *PublishResult) SkyError!void {
    return publishImageWithLimit(factory, cred, src, filename, text, now_unix,
        MAX_BLOB, image_arena, work_arena, scratch, out);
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

pub fn writeQr(url: []const u8, dir: []const u8, out: *PublishResult) bool {
    out.qr_len = 0;
    out.qr_ok = false;
    const path = joinPath(dir, QR_FILE, out.qr_path[0..]) orelse return false;
    out.qr_len = path.len;

    var ok = false;
    if (url.len <= qr.MAX_URL) {
        var q: qr.QrCode = undefined;
        qr.encodeBytes(url, &q) catch {
            out.qr_len = 0;
            return false;
        };
        ok = writeQrBmp(path, &q);
    } else {
        ok = writeUrlBmp(url, path);
    }
    if (!ok) {
        out.qr_len = 0;
        return false;
    }
    out.qr_ok = true;
    return true;
}
