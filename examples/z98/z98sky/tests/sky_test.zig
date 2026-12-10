// sky_test.zig — native recorded-transport gate for examples/z98/z98sky.
//
// Drives atproto.zig through examples/z98/common/mock_http.zig (no socket, DNS,
// or TLS). Recorded responses live in tests/fixtures/*.http. The test asserts:
// createSession success/auth failure, refreshSession, uploadBlob shape and
// 1 MB boundary, createRecord JSON (exact createdAt .000Z + blob embed),
// output post URL, 401 -> refresh -> retry, text-only fallback when no image
// attempt fits, downscale termination, 300/301 text cap, and the >134 URL BMP.
//
// Build/run (repo root):
//   "$ZIG" -fsafe -o "$OUT" examples/z98/z98sky/tests/sky_test.zig
//   sh "$OUT/build_target.sh" linux "$OUT/sky_test"
//   "$OUT/sky_test" examples/z98/z98sky/tests/fixtures "$OUT/case"

const std = @import("std");
const arena_mod = @import("std_arena.zig");
const file_mod = @import("std_file.zig");
const http = @import("std_http.zig");
const img = @import("std_image.zig");
const mock_http = @import("../../common/mock_http.zig");
const sky = @import("../atproto.zig");

const NOW: i64 = 1767225600;
const HANDLE: []const u8 = "user.bsky.social";
const DID: []const u8 = "did:plc:abc123";
const ACCESS1: []const u8 = "access-token-1";
const REFRESH1: []const u8 = "refresh-token-1";
const ACCESS2: []const u8 = "access-token-2";
const REFRESH2: []const u8 = "refresh-token-2";
const RKEY: []const u8 = "3kabcde7xyz12";
const URI: []const u8 = "at://did:plc:abc123/app.bsky.feed.post/3kabcde7xyz12";
const POST_URL: []const u8 = "https://bsky.app/profile/user.bsky.social/post/3kabcde7xyz12";
const BLOB_LINK: []const u8 = "bafkreiexamplebloblink";
const CONTENT = [_]u8{
    0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a,
    0x00, 0x00, 0x00, 0x0d, 0x49, 0x48, 0x44, 0x52,
    0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
    0x08, 0x06, 0x00, 0x00, 0x00, 0x1f, 0x15, 0xc4,
    0x89, 0x00, 0x00, 0x00, 0x0d, 0x49, 0x44, 0x41,
    0x54, 0x78, 0xda, 0x63, 0x64, 0xf8, 0xcf, 0x50,
    0x0f, 0x00, 0x03, 0x86, 0x01, 0x80, 0x5a, 0x34,
    0x7d, 0x6b, 0x00, 0x00, 0x00, 0x00, 0x49, 0x45,
    0x4e, 0x44, 0xae, 0x42, 0x60, 0x82,
};

const FIX_BUF: usize = 65536;
const MOCK_BUF: usize = 524288;
const WORK_BUF: usize = 4 * 1024 * 1024;
const IMAGE_BUF: usize = 4 * 1024 * 1024;

var g_fix_buf: [FIX_BUF]u8 = undefined;
var g_fix_arena = arena_mod.init(g_fix_buf[0..]);
var g_mock_buf: [MOCK_BUF]u8 = undefined;
var g_mock_arena = arena_mod.init(g_mock_buf[0..]);
var g_work_buf: [WORK_BUF]u8 = undefined;
var g_work_arena = arena_mod.init(g_work_buf[0..]);
var g_image_buf: [IMAGE_BUF]u8 = undefined;
var g_image_arena = arena_mod.init(g_image_buf[0..]);

var g_session_ok: []const u8 = "";
var g_session_auth: []const u8 = "";
var g_refresh_ok: []const u8 = "";
var g_upload_ok: []const u8 = "";
var g_upload_auth: []const u8 = "";
var g_record_ok: []const u8 = "";

fn ck(cond: bool, what: []const u8) void {
    if (!cond) @panic(what);
    std.io.write("ok - ");
    std.io.write(what);
    std.io.write("\n");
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

fn copyInto(dst: []u8, src: []const u8) usize {
    var n: usize = src.len;
    if (n > dst.len) n = dst.len;
    var i: usize = 0;
    while (i < n) : (i += 1) dst[i] = src[i];
    return n;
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

fn loadFixtures(dir: []const u8) bool {
    var p: [512]u8 = undefined;
    const p1 = joinPath(dir, "session_ok.http", p[0..]) orelse return false;
    g_session_ok = file_mod.readAll(&g_fix_arena, p1) catch return false;
    var p2: [512]u8 = undefined;
    const p2p = joinPath(dir, "session_unauthorized.http", p2[0..]) orelse return false;
    g_session_auth = file_mod.readAll(&g_fix_arena, p2p) catch return false;
    var p3: [512]u8 = undefined;
    const p3p = joinPath(dir, "refresh_ok.http", p3[0..]) orelse return false;
    g_refresh_ok = file_mod.readAll(&g_fix_arena, p3p) catch return false;
    var p4: [512]u8 = undefined;
    const p4p = joinPath(dir, "upload_blob.http", p4[0..]) orelse return false;
    g_upload_ok = file_mod.readAll(&g_fix_arena, p4p) catch return false;
    var p5: [512]u8 = undefined;
    const p5p = joinPath(dir, "upload_unauthorized.http", p5[0..]) orelse return false;
    g_upload_auth = file_mod.readAll(&g_fix_arena, p5p) catch return false;
    var p6: [512]u8 = undefined;
    const p6p = joinPath(dir, "create_record.http", p6[0..]) orelse return false;
    g_record_ok = file_mod.readAll(&g_fix_arena, p6p) catch return false;
    return true;
}

fn openMock(state: *void, url: []const u8) http.HttpError!http.HttpTransport {
    const f: *mock_http.TransportFactory = @ptrCast(*mock_http.TransportFactory, state);
    return f.open_fn(f.state, url) catch |e| {
        if (e == error.OutOfMemory) return error.OutOfMemory;
        return error.ConnectFailed;
    };
}

fn makeFactory(m: *mock_http.MockHttp, mtf: *mock_http.TransportFactory, fac: *http.TransportFactory) void {
    mtf.* = mock_http.factory(m);
    fac.* = http.TransportFactory{
        .state = @ptrCast(*void, mtf),
        .open_fn = openMock,
    };
}

fn initMock(m: *mock_http.MockHttp, ex: []const mock_http.Exchange) bool {
    arena_mod.reset(&g_mock_arena);
    arena_mod.reset(&g_work_arena);
    arena_mod.reset(&g_image_arena);
    mock_http.init(m, &g_mock_arena, ex) catch return false;
    return true;
}

fn sampleSession(out: *sky.Session) void {
    out.access_len = copyInto(out.access_jwt[0..], ACCESS1);
    out.refresh_len = copyInto(out.refresh_jwt[0..], REFRESH1);
    out.handle_len = copyInto(out.handle[0..], HANDLE);
    out.did_len = copyInto(out.did[0..], DID);
}

fn runSessionSuccess() void {
    var ex: [1]mock_http.Exchange = undefined;
    ex[0] = .{ .request = "", .response = g_session_ok };
    var mock: mock_http.MockHttp = undefined;
    ck(initMock(&mock, ex[0..]), "session mock init");
    var mtf: mock_http.TransportFactory = undefined;
    var fac: http.TransportFactory = undefined;
    makeFactory(&mock, &mtf, &fac);
    var sess: sky.Session = undefined;
    sky.createSession(&fac, HANDLE, "app-pass", &g_work_arena, &g_image_arena, &sess) catch @panic("create session");
    ck(mock_http.openCount(&mock) == 1, "session one connection");
    const req = mock_http.requestAt(&mock, 0);
    ck(contains(req, "POST /xrpc/com.atproto.server.createSession HTTP/1.1\r\n"), "session request line");
    ck(contains(req, "Host: bsky.social\r\n"), "session host");
    ck(contains(req, "Content-Type: application/json\r\n"), "session content type");
    ck(contains(req, "{\"identifier\":\"user.bsky.social\",\"password\":\"app-pass\"}"), "session json body");
    ck(eq(sess.access_jwt[0..sess.access_len], ACCESS1), "session access jwt");
    ck(eq(sess.refresh_jwt[0..sess.refresh_len], REFRESH1), "session refresh jwt");
    ck(eq(sess.handle[0..sess.handle_len], HANDLE), "session handle");
    ck(eq(sess.did[0..sess.did_len], DID), "session did");
}

fn runSessionAuthFailure() void {
    var ex: [1]mock_http.Exchange = undefined;
    ex[0] = .{ .request = "", .response = g_session_auth };
    var mock: mock_http.MockHttp = undefined;
    ck(initMock(&mock, ex[0..]), "auth mock init");
    var mtf: mock_http.TransportFactory = undefined;
    var fac: http.TransportFactory = undefined;
    makeFactory(&mock, &mtf, &fac);
    var sess: sky.Session = undefined;
    var rejected = false;
    sky.createSession(&fac, HANDLE, "wrong", &g_work_arena, &g_image_arena, &sess) catch |e| {
        if (e == error.AuthFailed) rejected = true;
    };
    ck(rejected, "session auth failure rejected");
    ck(mock_http.openCount(&mock) == 1, "session auth one connection");
}

fn runRefresh() void {
    var ex: [1]mock_http.Exchange = undefined;
    ex[0] = .{ .request = "", .response = g_refresh_ok };
    var mock: mock_http.MockHttp = undefined;
    ck(initMock(&mock, ex[0..]), "refresh mock init");
    var mtf: mock_http.TransportFactory = undefined;
    var fac: http.TransportFactory = undefined;
    makeFactory(&mock, &mtf, &fac);
    var sess: sky.Session = undefined;
    sky.refreshSession(&fac, REFRESH1, &g_work_arena, &g_image_arena, &sess) catch @panic("refresh session");
    const req = mock_http.requestAt(&mock, 0);
    ck(contains(req, "POST /xrpc/com.atproto.server.refreshSession HTTP/1.1\r\n"), "refresh request line");
    ck(contains(req, "Authorization: Bearer refresh-token-1\r\n"), "refresh bearer");
    ck(eq(sess.access_jwt[0..sess.access_len], ACCESS2), "refreshed access jwt");
    ck(eq(sess.refresh_jwt[0..sess.refresh_len], REFRESH2), "refreshed refresh jwt");
}

fn runUploadBlob() void {
    var ex: [1]mock_http.Exchange = undefined;
    ex[0] = .{ .request = "", .response = g_upload_ok };
    var mock: mock_http.MockHttp = undefined;
    ck(initMock(&mock, ex[0..]), "upload mock init");
    var mtf: mock_http.TransportFactory = undefined;
    var fac: http.TransportFactory = undefined;
    makeFactory(&mock, &mtf, &fac);
    var blob: sky.Blob = undefined;
    const st = sky.uploadBlob(&fac, ACCESS1, CONTENT[0..], &g_work_arena, &g_image_arena, &blob) catch @panic("upload blob");
    ck(st == 200, "upload status 200");
    const req = mock_http.requestAt(&mock, 0);
    ck(contains(req, "POST /xrpc/com.atproto.repo.uploadBlob HTTP/1.1\r\n"), "upload request line");
    ck(contains(req, "Authorization: Bearer access-token-1\r\n"), "upload bearer");
    ck(contains(req, "Content-Type: image/png\r\n"), "upload content type");
    ck(req.len >= CONTENT.len and eq(req[req.len - CONTENT.len ..], CONTENT[0..]), "upload raw png body");
    ck(eq(blob.link[0..blob.link_len], BLOB_LINK), "blob link");
    ck(eq(blob.mime[0..blob.mime_len], "image/png"), "blob mime");
    ck(blob.size == 67, "blob size");
}

fn runBlobBoundary() void {
    ck(sky.blobFits(1000000), "blob 1,000,000 fits");
    ck(!sky.blobFits(1000001), "blob 1,000,001 rejected");
    sky.checkBlobSize(1000000) catch @panic("1MB boundary rejected");
    var too_large = false;
    sky.checkBlobSize(1000001) catch |e| {
        if (e == error.BlobTooLarge) too_large = true;
    };
    ck(too_large, "checkBlobSize 1,000,001 TooLarge");
}

fn runCreateRecord() void {
    var ex: [2]mock_http.Exchange = undefined;
    ex[0] = .{ .request = "", .response = g_upload_ok };
    ex[1] = .{ .request = "", .response = g_record_ok };
    var mock: mock_http.MockHttp = undefined;
    ck(initMock(&mock, ex[0..]), "record mock init");
    var mtf: mock_http.TransportFactory = undefined;
    var fac: http.TransportFactory = undefined;
    makeFactory(&mock, &mtf, &fac);
    var blob: sky.Blob = undefined;
    _ = sky.uploadBlob(&fac, ACCESS1, CONTENT[0..], &g_work_arena, &g_image_arena, &blob) catch @panic("record upload");

    var sess: sky.Session = undefined;
    sampleSession(&sess);
    var out: sky.PublishResult = undefined;
    const st = sky.createPost(&fac, &sess, "hello", NOW, true, &blob, &g_work_arena, &g_image_arena, &out) catch @panic("create record");
    ck(st == 200, "record status 200");
    const req = mock_http.requestAt(&mock, 1);
    ck(contains(req, "POST /xrpc/com.atproto.repo.createRecord HTTP/1.1\r\n"), "record request line");
    ck(contains(req, "Authorization: Bearer access-token-1\r\n"), "record bearer");
    const body = "{\"repo\":\"did:plc:abc123\",\"collection\":\"app.bsky.feed.post\",\"record\":{\"$type\":\"app.bsky.feed.post\",\"text\":\"hello\",\"createdAt\":\"2026-01-01T00:00:00.000Z\",\"embed\":{\"$type\":\"app.bsky.embed.images\",\"images\":[{\"alt\":\"\",\"image\":{\"$type\":\"blob\",\"ref\":{\"$link\":\"bafkreiexamplebloblink\"},\"mimeType\":\"image/png\",\"size\":67}}]}}}";
    ck(contains(req, body), "createRecord exact json shape");
    ck(contains(req, "\"createdAt\":\"2026-01-01T00:00:00.000Z\""), "createdAt exact millis Z");
    ck(eq(out.uri[0..out.uri_len], URI), "record uri");
    ck(eq(out.url[0..out.url_len], POST_URL), "post url");
}

fn runTextCap() void {
    var t300: [300]u8 = undefined;
    var i: usize = 0;
    while (i < t300.len) : (i += 1) t300[i] = 'A';
    sky.validateText(t300[0..]) catch @panic("300-byte text rejected");
    ck(true, "300-byte text accepted");

    var t301: [301]u8 = undefined;
    i = 0;
    while (i < t301.len) : (i += 1) t301[i] = 'A';
    var too_long = false;
    sky.validateText(t301[0..]) catch |e| {
        if (e == error.TextTooLong) too_long = true;
    };
    ck(too_long, "301-byte text rejected");

    var ex: [1]mock_http.Exchange = undefined;
    ex[0] = .{ .request = "", .response = g_record_ok };
    var mock: mock_http.MockHttp = undefined;
    ck(initMock(&mock, ex[0..]), "text cap mock init");
    var mtf: mock_http.TransportFactory = undefined;
    var fac: http.TransportFactory = undefined;
    makeFactory(&mock, &mtf, &fac);
    var sess: sky.Session = undefined;
    sampleSession(&sess);
    var blob: sky.Blob = undefined;
    var out: sky.PublishResult = undefined;
    var rejected = false;
    sky.createPost(&fac, &sess, t301[0..], NOW, false, &blob, &g_work_arena, &g_image_arena, &out) catch |e| {
        if (e == error.TextTooLong) rejected = true;
    };
    ck(rejected, "301 text rejected before any request");
    ck(mock_http.openCount(&mock) == 0, "301 text no connection");
}

fn runDownscale() void {
    var d: img.Dim = undefined;
    sky.initialDims(4000, 3000, &d);
    ck(d.w == 1000 and d.h == 750, "long edge 4000x3000 -> 1000x750");
    sky.initialDims(500, 4000, &d);
    ck(d.w == 125 and d.h == 1000, "long edge 500x4000 -> 125x1000");
    sky.shrinkDims(1000, 800, &d);
    ck(d.w == 800 and d.h == 640, "retry 20% smaller");

    var prep: sky.Prepared = undefined;
    sky.prepareBlob(CONTENT[0..], 20, &g_image_arena, &g_work_arena, &prep) catch @panic("prepare termination");
    ck(!prep.have_blob, "impossible blob limit -> no image");
    ck(prep.attempts == 4, "downscale loop stops at 4 attempts");
    ck(prep.reason_len > 0, "downscale loop reports reason");

    arena_mod.reset(&g_work_arena);
    arena_mod.reset(&g_image_arena);
    var ok: sky.Prepared = undefined;
    sky.prepareBlob(CONTENT[0..], sky.MAX_BLOB, &g_image_arena, &g_work_arena, &ok) catch |e| {
        if (e == error.OutOfMemory) @panic("prepare MAX_BLOB OutOfMemory");
        if (e == error.NotImage) @panic("prepare MAX_BLOB NotImage");
        if (e == error.BadImage) @panic("prepare MAX_BLOB BadImage");
        @panic("prepare MAX_BLOB other");
    };
    ck(ok.have_blob, "1x1 png fits MAX_BLOB");
}

fn runPublishSuccess(workdir: []const u8) void {
    var ex: [3]mock_http.Exchange = undefined;
    ex[0] = .{ .request = "", .response = g_session_ok };
    ex[1] = .{ .request = "", .response = g_upload_ok };
    ex[2] = .{ .request = "", .response = g_record_ok };
    var mock: mock_http.MockHttp = undefined;
    ck(initMock(&mock, ex[0..]), "publish mock init");
    var mtf: mock_http.TransportFactory = undefined;
    var fac: http.TransportFactory = undefined;
    makeFactory(&mock, &mtf, &fac);
    var out: sky.PublishResult = undefined;
    sky.publishImage(&fac, "user.bsky.social:app-pass", CONTENT[0..], "photo.png",
        "hello", NOW, &g_image_arena, &g_work_arena, &g_image_arena, &out) catch |e| {
        if (e == error.NotImage) @panic("publish NotImage");
        if (e == error.BadImage) @panic("publish BadImage");
        if (e == error.AuthFailed) @panic("publish AuthFailed");
        if (e == error.RefreshFailed) @panic("publish RefreshFailed");
        if (e == error.UploadFailed) @panic("publish UploadFailed");
        if (e == error.PostFailed) @panic("publish PostFailed");
        if (e == error.BadJson) @panic("publish BadJson");
        if (e == error.HttpFailed) @panic("publish HttpFailed");
        if (e == error.OutOfMemory) @panic("publish OutOfMemory");
        if (e == error.BlobTooLarge) @panic("publish BlobTooLarge");
        if (e == error.TextTooLong) @panic("publish TextTooLong");
        if (e == error.BadText) @panic("publish BadText");
        if (e == error.BadSession) @panic("publish BadSession");
        if (e == error.UrlTooLong) @panic("publish UrlTooLong");
        if (e == error.BadCredential) @panic("publish BadCredential");
        @panic("publish unknown");
    };
    ck(mock_http.openCount(&mock) == 3, "publish session+upload+record");
    ck(out.used_image, "publish used image");
    ck(out.attempts == 1, "publish encoded first attempt");
    ck(eq(out.uri[0..out.uri_len], URI), "publish uri");
    ck(eq(out.url[0..out.url_len], POST_URL), "publish url");
    ck(sky.writeQr(out.url[0..out.url_len], workdir, &out), "publish qr write");
    ck(out.qr_ok, "publish qr flag");
    var raw: [2]u8 = undefined;
    var rb: [64]u8 = undefined;
    var ra = arena_mod.init(rb[0..]);
    var f = file_mod.open(&ra, out.qr_path[0..out.qr_len], file_mod.Mode.Read) catch @panic("qr open");
    const got = file_mod.read(&f, raw[0..]) catch @panic("qr read");
    file_mod.close(&f);
    ck(got == 2 and raw[0] == 'B' and raw[1] == 'M', "publish qr bmp header");
}

fn runPublishRefresh() void {
    var ex: [5]mock_http.Exchange = undefined;
    ex[0] = .{ .request = "", .response = g_session_ok };
    ex[1] = .{ .request = "", .response = g_upload_auth };
    ex[2] = .{ .request = "", .response = g_refresh_ok };
    ex[3] = .{ .request = "", .response = g_upload_ok };
    ex[4] = .{ .request = "", .response = g_record_ok };
    var mock: mock_http.MockHttp = undefined;
    ck(initMock(&mock, ex[0..]), "refresh publish mock init");
    var mtf: mock_http.TransportFactory = undefined;
    var fac: http.TransportFactory = undefined;
    makeFactory(&mock, &mtf, &fac);
    var out: sky.PublishResult = undefined;
    sky.publishImage(&fac, "user.bsky.social:app-pass", CONTENT[0..], "photo.png",
        "hello", NOW, &g_image_arena, &g_work_arena, &g_image_arena, &out) catch @panic("publish refresh");
    ck(mock_http.openCount(&mock) == 5, "refresh path five connections");
    ck(contains(mock_http.requestAt(&mock, 1), "Authorization: Bearer access-token-1\r\n"), "first upload old access");
    ck(contains(mock_http.requestAt(&mock, 2), "Authorization: Bearer refresh-token-1\r\n"), "refresh uses refresh token");
    ck(contains(mock_http.requestAt(&mock, 3), "Authorization: Bearer access-token-2\r\n"), "retry upload new access");
    ck(contains(mock_http.requestAt(&mock, 4), "Authorization: Bearer access-token-2\r\n"), "record new access");
    ck(out.used_image, "refresh publish used image");
}

fn runTextOnlyFallback() void {
    var ex: [2]mock_http.Exchange = undefined;
    ex[0] = .{ .request = "", .response = g_session_ok };
    ex[1] = .{ .request = "", .response = g_record_ok };
    var mock: mock_http.MockHttp = undefined;
    ck(initMock(&mock, ex[0..]), "text-only mock init");
    var mtf: mock_http.TransportFactory = undefined;
    var fac: http.TransportFactory = undefined;
    makeFactory(&mock, &mtf, &fac);
    var out: sky.PublishResult = undefined;
    sky.publishImageWithLimit(&fac, "user.bsky.social:app-pass", CONTENT[0..],
        "photo.png", "hello", NOW, 20, &g_image_arena, &g_work_arena, &g_image_arena, &out) catch @panic("text-only publish");
    ck(mock_http.openCount(&mock) == 2, "text-only skips upload");
    ck(!out.used_image, "text-only has no image");
    ck(out.attempts == 4, "text-only four attempts");
    ck(out.reason_len > 0, "text-only reason");
    ck(!contains(mock_http.requestAt(&mock, 1), "\"embed\""), "text-only create has no embed");
    ck(eq(out.url[0..out.url_len], POST_URL), "text-only post url");
}

fn runLongUrlBmp(workdir: []const u8) void {
    var handle_buf: [120]u8 = undefined;
    var i: usize = 0;
    while (i < handle_buf.len) : (i += 1) handle_buf[i] = 'a';
    var url_buf: [sky.URL_CAP]u8 = undefined;
    const url = sky.buildPostUrl(handle_buf[0..], RKEY, url_buf[0..]) catch @panic("long url");
    ck(url.len > 134, "long post url exceeds 134");
    var out: sky.PublishResult = undefined;
    ck(sky.writeQr(url, workdir, &out), "long url text bmp");
    ck(out.qr_ok, "long url bmp flag");
    var raw: [2]u8 = undefined;
    var rb: [64]u8 = undefined;
    var ra = arena_mod.init(rb[0..]);
    var f = file_mod.open(&ra, out.qr_path[0..out.qr_len], file_mod.Mode.Read) catch @panic("long qr open");
    const got = file_mod.read(&f, raw[0..]) catch @panic("long qr read");
    file_mod.close(&f);
    ck(got == 2 and raw[0] == 'B' and raw[1] == 'M', "long url bmp header");
}

fn run(fixture_dir: []const u8, workdir: []const u8) void {
    ck(loadFixtures(fixture_dir), "fixtures loaded");
    runSessionSuccess();
    runSessionAuthFailure();
    runRefresh();
    runUploadBlob();
    runBlobBoundary();
    runCreateRecord();
    runTextCap();
    runDownscale();
    runPublishSuccess(workdir);
    runPublishRefresh();
    runTextOnlyFallback();
    runLongUrlBmp(workdir);
    std.io.write("sky_test ok\n");
}

pub fn main(argc: i32, argv: [*][*]u8) void {
    std.os.initArgs(argc, argv);
    if (std.os.argc() < 3) {
        std.io.write("usage: sky_test <fixtures> <workdir>\n");
        std.os.exit(2);
    }
    run(std.os.argv(1), std.os.argv(2));
    std.os.exit(0);
}
