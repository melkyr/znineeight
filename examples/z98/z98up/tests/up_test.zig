// up_test.zig — native recorded-transport gate for examples/z98/z98up.
//
// Drives oauth.zig / upload.zig / state.zig through
// examples/z98/common/mock_http.zig (no socket, DNS, or TLS). Recorded
// responses live in tests/fixtures/*.http. The test asserts:
//   device/code shape, authorization_pending -> slow_down(+5 s) -> success,
//   access_denied, expired_token, refreshSession, the user_code banner,
//   session-init Location, status query, 5xx status retry on the same session,
//   256 KiB Content-Range alignment, resume after restart, a fresh start,
//   early file eligibility, state CRC/persistence, quota text, QR BMPs,
//   and refresh/client token redaction.
//
// Build/run (repo root):
//   "$ZIG" -fsafe -o "$OUT" examples/z98/z98up/tests/up_test.zig
//   sh "$OUT/build_target.sh" linux "$OUT/up_test"
//   "$OUT/up_test" examples/z98/z98up/tests/fixtures "$OUT/case"

const std = @import("std");
const arena_mod = @import("std_arena.zig");
const file_mod = @import("std_file.zig");
const crypto = @import("std_crypto.zig");
const http = @import("std_http.zig");
const up = @import("std_upload.zig");
const mock_http = @import("../../common/mock_http.zig");
const cred = @import("../../common/cred.zig");
const oauth = @import("../oauth.zig");
const upload = @import("../upload.zig");
const state = @import("../state.zig");

const DEVICE_CODE: []const u8 = "device-code-123";
const USER_CODE: []const u8 = "GQVQ-JKEC";
const VERIFY_URL: []const u8 = "https://www.google.com/device";
const CLIENT_ID: []const u8 = "client-id-123";
const CLIENT_SECRET: []const u8 = "client-secret-456";
const ACCESS1: []const u8 = "access-token-1";
const ACCESS2: []const u8 = "access-token-2";
const REFRESH1: []const u8 = "refresh-token-1";
const VIDEO_ID: []const u8 = "vid123ABC";
const VIDEO_URL: []const u8 = "https://youtu.be/vid123ABC";
const SESSION: []const u8 = "https://www.googleapis.com/upload/youtube/v3/videos?uploadType=resumable&upload_id=SESSION123";

const FIX_BUF: usize = 131072;
const MOCK_BUF: usize = 524288;
const WORK_BUF: usize = 4 * 1024 * 1024;
const SCRATCH_BUF: usize = 2 * 1024 * 1024;
const RESP_BUF: usize = 65536;

var g_fix_buf: [FIX_BUF]u8 = undefined;
var g_fix_arena = arena_mod.init(g_fix_buf[0..]);
var g_mock_buf: [MOCK_BUF]u8 = undefined;
var g_mock_arena = arena_mod.init(g_mock_buf[0..]);
var g_work_buf: [WORK_BUF]u8 = undefined;
var g_work_arena = arena_mod.init(g_work_buf[0..]);
var g_scratch_buf: [SCRATCH_BUF]u8 = undefined;
var g_scratch_arena = arena_mod.init(g_scratch_buf[0..]);
var g_resp: [RESP_BUF]u8 = undefined;
var g_big_data: [600000]u8 = undefined;
var g_resume_data: [300000]u8 = undefined;
var g_chunk_buf: [2 * 1024 * 1024]u8 = undefined;
var g_chunk_arena = arena_mod.init(g_chunk_buf[0..]);
var g_long_loc_resp: [4096]u8 = undefined;
var g_not_found: []const u8 = "HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\n\r\n";

var g_device_code: []const u8 = "";
var g_pending: []const u8 = "";
var g_slowdown: []const u8 = "";
var g_denied: []const u8 = "";
var g_expired: []const u8 = "";
var g_success: []const u8 = "";
var g_refresh: []const u8 = "";
var g_start: []const u8 = "";
var g_status_308: []const u8 = "";
var g_status_done: []const u8 = "";
var g_status_5xx: []const u8 = "";
var g_chunk_a: []const u8 = "";
var g_chunk_b: []const u8 = "";
var g_chunk_done: []const u8 = "";

var g_oauth_sleeps: [16]u32 = undefined;
var g_oauth_n: usize = 0;
var g_up_sleeps: [16]u32 = undefined;
var g_up_n: usize = 0;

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

fn readFixture(dir: []const u8, name: []const u8) []const u8 {
    var p: [512]u8 = undefined;
    const path = joinPath(dir, name, p[0..]) orelse @panic("fixture path");
    return file_mod.readAll(&g_fix_arena, path) catch @panic("fixture read");
}

fn loadFixtures(dir: []const u8) void {
    g_device_code = readFixture(dir, "device_code.http");
    g_pending = readFixture(dir, "token_pending.http");
    g_slowdown = readFixture(dir, "token_slowdown.http");
    g_denied = readFixture(dir, "token_denied.http");
    g_expired = readFixture(dir, "token_expired.http");
    g_success = readFixture(dir, "token_success.http");
    g_refresh = readFixture(dir, "token_refresh.http");
    g_start = readFixture(dir, "start.http");
    g_status_308 = readFixture(dir, "status_308.http");
    g_status_done = readFixture(dir, "status_done.http");
    g_status_5xx = readFixture(dir, "status_5xx.http");
    g_chunk_a = readFixture(dir, "chunk_a_308.http");
    g_chunk_b = readFixture(dir, "chunk_b_308.http");
    g_chunk_done = readFixture(dir, "chunk_done.http");
}

fn oauthSleep(ms: u32) void {
    if (g_oauth_n < g_oauth_sleeps.len) {
        g_oauth_sleeps[g_oauth_n] = ms;
        g_oauth_n += 1;
    }
}

fn upSleep(ms: u32) void {
    if (g_up_n < g_up_sleeps.len) {
        g_up_sleeps[g_up_n] = ms;
        g_up_n += 1;
    }
}

fn openMock(state_ptr: *void, url: []const u8) http.HttpError!http.HttpTransport {
    const f: *mock_http.TransportFactory = @ptrCast(*mock_http.TransportFactory, state_ptr);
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
    arena_mod.reset(&g_scratch_arena);
    mock_http.init(m, &g_mock_arena, ex) catch return false;
    return true;
}

const Mem = struct {
    data: []const u8,
    pos: usize,
    reads: u32,
    resets: u32,
};

fn memRead(ctx: *void, dst: []u8) up.UploadError!usize {
    const m: *Mem = @ptrCast(*Mem, ctx);
    m.reads += 1;
    if (m.pos >= m.data.len) return 0;
    var n = m.data.len - m.pos;
    if (n > dst.len) n = dst.len;
    var i: usize = 0;
    while (i < n) : (i += 1) dst[i] = m.data[m.pos + i];
    m.pos += n;
    return n;
}

fn memReset(ctx: *void) up.UploadError!void {
    const m: *Mem = @ptrCast(*Mem, ctx);
    m.pos = 0;
    m.resets += 1;
}

fn memSource(m: *Mem) up.UploadSource {
    return up.UploadSource{
        .ctx = @ptrCast(*void, m),
        .read_fn = memRead,
        .reset_fn = memReset,
        .total_lo = @intCast(u32, m.data.len),
        .total_hi = 0,
    };
}

fn setSession(p: *state.Persisted, s: []const u8) void {
    var n = s.len;
    if (n > state.SESSION_CAP) n = state.SESSION_CAP;
    var i: usize = 0;
    while (i < n) : (i += 1) p.session[i] = s[i];
    p.session_len = n;
}

fn sampleIdentity(total: i64, crc: u32) state.Identity {
    return state.Identity{
        .size_lo = @intCast(u32, total & 4294967295),
        .size_hi = @intCast(u32, (total >> 32) & 4294967295),
        .crc = crc,
    };
}

// --- device flow ------------------------------------------------------------

fn runDeviceCode() void {
    var ex: [1]mock_http.Exchange = undefined;
    ex[0] = .{ .request = "", .response = g_device_code };
    var mock: mock_http.MockHttp = undefined;
    ck(initMock(&mock, ex[0..]), "device code mock init");
    var mtf: mock_http.TransportFactory = undefined;
    var fac: http.TransportFactory = undefined;
    makeFactory(&mock, &mtf, &fac);
    var dc: oauth.DeviceCode = undefined;
    oauth.requestDeviceCode(&fac, CLIENT_ID, &g_scratch_arena, &g_work_arena, &dc) catch @panic("request device code");
    ck(mock_http.openCount(&mock) == 1, "device code one connection");
    const req = mock_http.requestAt(&mock, 0);
    ck(contains(req, "POST /device/code HTTP/1.1\r\n"), "device code request line");
    ck(contains(req, "Host: oauth2.googleapis.com\r\n"), "device code host");
    ck(contains(req, "Content-Type: application/x-www-form-urlencoded\r\n"), "device code form type");
    ck(contains(req, "client_id=client-id-123&scope=https%3A%2F%2Fwww.googleapis.com%2Fauth%2Fyoutube"), "device code body");
    ck(eq(dc.device_code[0..dc.device_code_len], DEVICE_CODE), "device code parsed");
    ck(eq(dc.user_code[0..dc.user_code_len], USER_CODE), "user code parsed");
    ck(eq(dc.verification_url[0..dc.verification_url_len], VERIFY_URL), "verification url parsed");
    ck(dc.expires_in == 1800 and dc.interval == 5, "device code timing");
}

fn runPollFlow() void {
    var ex: [3]mock_http.Exchange = undefined;
    ex[0] = .{ .request = "", .response = g_pending };
    ex[1] = .{ .request = "", .response = g_slowdown };
    ex[2] = .{ .request = "", .response = g_success };
    var mock: mock_http.MockHttp = undefined;
    ck(initMock(&mock, ex[0..]), "poll mock init");
    var mtf: mock_http.TransportFactory = undefined;
    var fac: http.TransportFactory = undefined;
    makeFactory(&mock, &mtf, &fac);
    g_oauth_n = 0;
    oauth.sleep_fn = oauthSleep;
    var tok: oauth.Token = undefined;
    oauth.pollDeviceToken(&fac, CLIENT_ID, CLIENT_SECRET, DEVICE_CODE, 5, 1800,
        &g_scratch_arena, &g_work_arena, &tok) catch @panic("poll token");
    ck(mock_http.openCount(&mock) == 3, "poll three connections");
    ck(g_oauth_n == 2 and g_oauth_sleeps[0] == 5000 and g_oauth_sleeps[1] == 10000,
        "pending 5s then slow_down +5s");
    ck(eq(tok.access_token[0..tok.access_len], ACCESS1), "poll access token");
    ck(eq(tok.refresh_token[0..tok.refresh_len], REFRESH1), "poll refresh token");
    const req = mock_http.requestAt(&mock, 0);
    ck(contains(req, "POST /token HTTP/1.1\r\n"), "poll token request line");
    ck(contains(req, "client_id=client-id-123"), "poll client id");
    ck(contains(req, "client_secret=client-secret-456"), "poll client secret");
    ck(contains(req, "device_code=device-code-123"), "poll device code");
    ck(contains(req, "grant_type=urn%3Aietf%3Aparams%3Aoauth%3Agrant-type%3Adevice_code"), "poll grant type");
}

fn runDenied() void {
    var ex: [1]mock_http.Exchange = undefined;
    ex[0] = .{ .request = "", .response = g_denied };
    var mock: mock_http.MockHttp = undefined;
    ck(initMock(&mock, ex[0..]), "denied mock init");
    var mtf: mock_http.TransportFactory = undefined;
    var fac: http.TransportFactory = undefined;
    makeFactory(&mock, &mtf, &fac);
    oauth.sleep_fn = oauthSleep;
    var tok: oauth.Token = undefined;
    var denied = false;
    oauth.pollDeviceToken(&fac, CLIENT_ID, CLIENT_SECRET, DEVICE_CODE, 5, 1800,
        &g_scratch_arena, &g_work_arena, &tok) catch |e| {
        if (e == error.AccessDenied) denied = true;
    };
    ck(denied, "access_denied rejected");
}

fn runExpired() void {
    var ex: [1]mock_http.Exchange = undefined;
    ex[0] = .{ .request = "", .response = g_expired };
    var mock: mock_http.MockHttp = undefined;
    ck(initMock(&mock, ex[0..]), "expired mock init");
    var mtf: mock_http.TransportFactory = undefined;
    var fac: http.TransportFactory = undefined;
    makeFactory(&mock, &mtf, &fac);
    oauth.sleep_fn = oauthSleep;
    var tok: oauth.Token = undefined;
    var expired = false;
    oauth.pollDeviceToken(&fac, CLIENT_ID, CLIENT_SECRET, DEVICE_CODE, 5, 1800,
        &g_scratch_arena, &g_work_arena, &tok) catch |e| {
        if (e == error.ExpiredToken) expired = true;
    };
    ck(expired, "expired_token rejected");
}

fn runRefresh() void {
    var ex: [1]mock_http.Exchange = undefined;
    ex[0] = .{ .request = "", .response = g_refresh };
    var mock: mock_http.MockHttp = undefined;
    ck(initMock(&mock, ex[0..]), "refresh mock init");
    var mtf: mock_http.TransportFactory = undefined;
    var fac: http.TransportFactory = undefined;
    makeFactory(&mock, &mtf, &fac);
    var tok: oauth.Token = undefined;
    oauth.refreshSession(&fac, CLIENT_ID, CLIENT_SECRET, REFRESH1,
        &g_scratch_arena, &g_work_arena, &tok) catch @panic("refresh session");
    ck(eq(tok.access_token[0..tok.access_len], ACCESS2), "refreshed access");
    const req = mock_http.requestAt(&mock, 0);
    ck(contains(req, "grant_type=refresh_token"), "refresh grant");
    ck(contains(req, "refresh_token=refresh-token-1"), "refresh token field");
    ck(contains(req, "client_id=client-id-123"), "refresh client id");
    ck(contains(req, "client_secret=client-secret-456"), "refresh client secret");
}

fn runBanner() void {
    var buf: [256]u8 = undefined;
    const b = oauth.bannerUserCode(USER_CODE, buf[0..]) orelse @panic("banner");
    ck(contains(b, "user_code: GQVQ-JKEC"), "banner raw user code");
    ck(contains(b, "G Q V Q - J K E C"), "banner large spaced code");
    ck(contains(b, "+"), "banner box");
}

// --- upload primitives ------------------------------------------------------

fn runStart() void {
    var ex: [1]mock_http.Exchange = undefined;
    ex[0] = .{ .request = "", .response = g_start };
    var mock: mock_http.MockHttp = undefined;
    ck(initMock(&mock, ex[0..]), "start mock init");
    var mtf: mock_http.TransportFactory = undefined;
    var fac: http.TransportFactory = undefined;
    makeFactory(&mock, &mtf, &fac);
    var sess: upload.SessionOut = undefined;
    upload.startSession(&fac, ACCESS1, "clip.mp4", 600000, "video/mp4",
        &g_scratch_arena, &g_work_arena, &sess) catch @panic("start session");
    const req = mock_http.requestAt(&mock, 0);
    ck(contains(req, "POST /upload/youtube/v3/videos?uploadType=resumable&part=snippet,status HTTP/1.1\r\n"), "start request line");
    ck(contains(req, "Host: www.googleapis.com\r\n"), "start host");
    ck(contains(req, "Authorization: Bearer access-token-1\r\n"), "start bearer");
    ck(contains(req, "Content-Type: application/json; charset=UTF-8\r\n"), "start content type");
    ck(contains(req, "X-Upload-Content-Length: 600000\r\n"), "start upload length");
    ck(contains(req, "X-Upload-Content-Type: video/mp4\r\n"), "start upload type");
    ck(contains(req, "\"snippet\""), "start snippet");
    ck(contains(req, "\"title\":\"clip.mp4\""), "start title");
    ck(contains(req, "\"status\""), "start status");
    ck(contains(req, "\"privacyStatus\":\"private\""), "start privacy");
    ck(eq(sess.session[0..sess.session_len], SESSION), "start location");
}

fn runStatus308() void {
    var ex: [1]mock_http.Exchange = undefined;
    ex[0] = .{ .request = "", .response = g_status_308 };
    var mock: mock_http.MockHttp = undefined;
    ck(initMock(&mock, ex[0..]), "status 308 mock init");
    var mtf: mock_http.TransportFactory = undefined;
    var fac: http.TransportFactory = undefined;
    makeFactory(&mock, &mtf, &fac);
    var sr: upload.StatusResult = undefined;
    upload.statusQuery(&fac, ACCESS1, SESSION, 600000, &g_scratch_arena,
        &g_work_arena, g_resp[0..], &sr) catch @panic("status 308");
    ck(sr.status == 308 and !sr.complete, "status 308 incomplete");
    ck(sr.confirmed == 262144, "status 308 confirmed");
    const req = mock_http.requestAt(&mock, 0);
    ck(contains(req, "PUT /upload/youtube/v3/videos?uploadType=resumable&upload_id=SESSION123 HTTP/1.1\r\n"), "status request line");
    ck(contains(req, "Authorization: Bearer access-token-1\r\n"), "status bearer");
    ck(contains(req, "Content-Range: bytes */600000\r\n"), "status content range");
    ck(contains(req, "Content-Length: 0\r\n"), "status zero length");
    ck(eq(mock_http.urlAt(&mock, 0), SESSION), "status same session");
}

fn runStatus5xx() void {
    var ex: [2]mock_http.Exchange = undefined;
    ex[0] = .{ .request = "", .response = g_status_5xx };
    ex[1] = .{ .request = "", .response = g_status_308 };
    var mock: mock_http.MockHttp = undefined;
    ck(initMock(&mock, ex[0..]), "status 5xx mock init");
    var mtf: mock_http.TransportFactory = undefined;
    var fac: http.TransportFactory = undefined;
    makeFactory(&mock, &mtf, &fac);
    g_up_n = 0;
    upload.sleep_fn = upSleep;
    var sr: upload.StatusResult = undefined;
    upload.statusQuery(&fac, ACCESS1, SESSION, 600000, &g_scratch_arena,
        &g_work_arena, g_resp[0..], &sr) catch |e| {
        if (e == error.HttpFailed) @panic("status5xx HttpFailed");
        if (e == error.SessionLost) @panic("status5xx SessionLost");
        if (e == error.NonRetryable) @panic("status5xx NonRetryable");
        if (e == error.BadResponse) @panic("status5xx BadResponse");
        if (e == error.OutOfMemory) @panic("status5xx OutOfMemory");
        @panic("status5xx other");
    };
    ck(mock_http.openCount(&mock) == 2, "status 5xx two connections");
    ck(g_up_n == 1, "status 5xx one backoff");
    ck(eq(mock_http.urlAt(&mock, 0), SESSION), "status 5xx first session");
    ck(eq(mock_http.urlAt(&mock, 1), SESSION), "status 5xx same session");
    ck(sr.confirmed == 262144, "status 5xx then confirmed");
}

fn runChunkAlignment(workdir: []const u8) void {
    var ex: [3]mock_http.Exchange = undefined;
    ex[0] = .{ .request = "", .response = g_chunk_a };
    ex[1] = .{ .request = "", .response = g_chunk_b };
    ex[2] = .{ .request = "", .response = g_chunk_done };
    var mock: mock_http.MockHttp = undefined;
    ck(initMock(&mock, ex[0..]), "chunk mock init");
    var mtf: mock_http.TransportFactory = undefined;
    var fac: http.TransportFactory = undefined;
    makeFactory(&mock, &mtf, &fac);

    var i: usize = 0;
    while (i < g_big_data.len) : (i += 1) g_big_data[i] = @intCast(u8, i % 251);
    var mem = Mem{ .data = g_big_data[0..], .pos = 0, .reads = 0, .resets = 0 };
    var src = memSource(&mem);
    const identity = sampleIdentity(600000, 0);
    var p = state.empty();
    setSession(&p, SESSION);
    state.setIdentity(&p, &identity);
    state.setConfirmed(&p, 0);

    arena_mod.reset(&g_chunk_arena);
    var sp: [512]u8 = undefined;
    const state_path = joinPath(workdir, "chunk.state", sp[0..]) orelse @panic("chunk state path");
    upload.pushChunks(&fac, ACCESS1, SESSION, 600000, "video/mp4", &src, &p, state_path,
        &g_chunk_arena) catch @panic("chunks");
    ck(mock_http.openCount(&mock) == 3, "three 256 KiB chunks");
    ck(contains(mock_http.requestAt(&mock, 0), "Content-Range: bytes 0-262143/600000\r\n"), "chunk 0 range");
    ck(contains(mock_http.requestAt(&mock, 0), "Content-Length: 262144\r\n"), "chunk 0 length");
    ck(contains(mock_http.requestAt(&mock, 1), "Content-Range: bytes 262144-524287/600000\r\n"), "chunk 1 range");
    ck(contains(mock_http.requestAt(&mock, 1), "Content-Length: 262144\r\n"), "chunk 1 length");
    ck(contains(mock_http.requestAt(&mock, 2), "Content-Range: bytes 524288-599999/600000\r\n"), "chunk 2 range");
    ck(contains(mock_http.requestAt(&mock, 2), "Content-Length: 75712\r\n"), "chunk 2 length");
    ck(contains(mock_http.requestAt(&mock, 0), "Authorization: Bearer access-token-1\r\n"), "chunk bearer");
    ck(eq(mock_http.urlAt(&mock, 0), SESSION) and eq(mock_http.urlAt(&mock, 2), SESSION), "chunks same session");
    ck(state.confirmedSize(&p) == 600000, "chunks confirmed total");
}

fn runResume(workdir: []const u8) void {
    var ex: [3]mock_http.Exchange = undefined;
    ex[0] = .{ .request = "", .response = g_status_308 };
    ex[1] = .{ .request = "", .response = g_chunk_done };
    ex[2] = .{ .request = "", .response = g_status_done };
    var mock: mock_http.MockHttp = undefined;
    ck(initMock(&mock, ex[0..]), "resume mock init");
    var mtf: mock_http.TransportFactory = undefined;
    var fac: http.TransportFactory = undefined;
    makeFactory(&mock, &mtf, &fac);

    var i: usize = 0;
    while (i < g_resume_data.len) : (i += 1) g_resume_data[i] = @intCast(u8, (i + 7) % 251);
    var mem = Mem{ .data = g_resume_data[0..], .pos = 0, .reads = 0, .resets = 0 };
    var src = memSource(&mem);
    const identity = sampleIdentity(300000, 0x12345678);
    var p = state.empty();
    setSession(&p, SESSION);
    state.setIdentity(&p, &identity);
    state.setConfirmed(&p, 262144);

    var sp: [512]u8 = undefined;
    const state_path = joinPath(workdir, "resume.state", sp[0..]) orelse @panic("resume state path");
    var outcome: upload.Outcome = undefined;
    upload.uploadSource(&fac, ACCESS1, "clip.mp4", &identity, &src, &p, state_path,
        &g_scratch_arena, &g_work_arena, &outcome) catch @panic("resume upload");
    ck(mock_http.openCount(&mock) == 3, "resume status+chunk+status");
    ck(contains(mock_http.requestAt(&mock, 0), "Content-Range: bytes */300000\r\n"), "resume status query");
    ck(contains(mock_http.requestAt(&mock, 1), "Content-Range: bytes 262144-299999/300000\r\n"), "resume chunk from confirmed");
    ck(!contains(mock_http.requestAt(&mock, 0), "POST "), "resume no start post");
    ck(outcome.complete, "resume complete");
    ck(eq(outcome.video_id[0..outcome.video_id_len], VIDEO_ID), "resume video id");
    ck(eq(outcome.video_url[0..outcome.video_url_len], VIDEO_URL), "resume video url");
    ck(state.confirmedSize(&p) == 300000, "resume confirmed total");

    var loaded = state.empty();
    state.load(&g_work_arena, state_path, &loaded) catch @panic("resume state load");
    ck(state.confirmedSize(&loaded) == 300000, "resume state persisted");
    ck(eq(loaded.session[0..loaded.session_len], SESSION), "resume session persisted");
}

fn buildLongLocationResp() []const u8 {
    const prefix: []const u8 = "HTTP/1.1 200 OK\r\nLocation: ";
    const suffix: []const u8 = "\r\nContent-Length: 0\r\n\r\n";
    const over: usize = state.SESSION_CAP + 1;
    var p: usize = 0;
    var i: usize = 0;
    while (i < prefix.len) : (i += 1) {
        g_long_loc_resp[p] = prefix[i];
        p += 1;
    }
    i = 0;
    while (i < over) : (i += 1) {
        g_long_loc_resp[p] = 'a';
        p += 1;
    }
    i = 0;
    while (i < suffix.len) : (i += 1) {
        g_long_loc_resp[p] = suffix[i];
        p += 1;
    }
    return g_long_loc_resp[0..p];
}

fn runIdentityMismatch(workdir: []const u8) void {
    var ex: [4]mock_http.Exchange = undefined;
    ex[0] = .{ .request = "", .response = g_start };
    ex[1] = .{ .request = "", .response = g_chunk_done };
    ex[2] = .{ .request = "", .response = g_chunk_done };
    ex[3] = .{ .request = "", .response = g_status_done };
    var mock: mock_http.MockHttp = undefined;
    ck(initMock(&mock, ex[0..]), "identity mismatch mock init");
    var mtf: mock_http.TransportFactory = undefined;
    var fac: http.TransportFactory = undefined;
    makeFactory(&mock, &mtf, &fac);

    var i: usize = 0;
    while (i < g_resume_data.len) : (i += 1) g_resume_data[i] = @intCast(u8, (i + 11) % 251);
    var mem = Mem{ .data = g_resume_data[0..], .pos = 0, .reads = 0, .resets = 0 };
    var src = memSource(&mem);
    const fresh_identity = sampleIdentity(300000, 0x22222222);
    const old_identity = sampleIdentity(300000, 0x11111111);
    var p = state.empty();
    setSession(&p, SESSION);
    state.setIdentity(&p, &old_identity);
    state.setConfirmed(&p, 12345);

    var sp: [512]u8 = undefined;
    const state_path = joinPath(workdir, "mismatch.state", sp[0..]) orelse @panic("mismatch state path");
    state.save(&p, state_path) catch @panic("mismatch state save");
    var outcome: upload.Outcome = undefined;
    upload.uploadSource(&fac, ACCESS1, "clip.mp4", &fresh_identity, &src, &p, state_path,
        &g_scratch_arena, &g_work_arena, &outcome) catch @panic("identity mismatch upload");

    ck(mock_http.openCount(&mock) == 4, "identity mismatch start+chunks+status");
    ck(contains(mock_http.requestAt(&mock, 0), "POST /upload/youtube/v3/videos?"), "identity mismatch starts new");
    ck(!contains(mock_http.requestAt(&mock, 0), "Content-Range: bytes */"), "identity mismatch no stale status query");
    ck(outcome.complete and outcome.started_new, "identity mismatch complete new");
    ck(eq(p.session[0..p.session_len], SESSION), "identity mismatch session set");
    ck(state.confirmedSize(&p) == 300000, "identity mismatch confirmed total");
}

fn runSessionLost(workdir: []const u8) void {
    var ex: [5]mock_http.Exchange = undefined;
    ex[0] = .{ .request = "", .response = g_not_found };
    ex[1] = .{ .request = "", .response = g_start };
    ex[2] = .{ .request = "", .response = g_chunk_done };
    ex[3] = .{ .request = "", .response = g_chunk_done };
    ex[4] = .{ .request = "", .response = g_status_done };
    var mock: mock_http.MockHttp = undefined;
    ck(initMock(&mock, ex[0..]), "session lost mock init");
    var mtf: mock_http.TransportFactory = undefined;
    var fac: http.TransportFactory = undefined;
    makeFactory(&mock, &mtf, &fac);

    var i: usize = 0;
    while (i < g_resume_data.len) : (i += 1) g_resume_data[i] = @intCast(u8, (i + 13) % 251);
    var mem = Mem{ .data = g_resume_data[0..], .pos = 0, .reads = 0, .resets = 0 };
    var src = memSource(&mem);
    const identity = sampleIdentity(300000, 0x33333333);
    var p = state.empty();
    setSession(&p, SESSION);
    state.setIdentity(&p, &identity);
    state.setConfirmed(&p, 262144);

    var sp: [512]u8 = undefined;
    const state_path = joinPath(workdir, "sessionlost.state", sp[0..]) orelse @panic("sessionlost state path");
    state.save(&p, state_path) catch @panic("sessionlost state save");
    var outcome: upload.Outcome = undefined;
    upload.uploadSource(&fac, ACCESS1, "clip.mp4", &identity, &src, &p, state_path,
        &g_scratch_arena, &g_work_arena, &outcome) catch @panic("session lost upload");

    ck(mock_http.openCount(&mock) == 5, "session lost status+start+chunks+status");
    ck(contains(mock_http.requestAt(&mock, 0), "Content-Range: bytes */300000"), "session lost first status query");
    ck(!contains(mock_http.requestAt(&mock, 0), "POST "), "session lost first request is not start");
    ck(contains(mock_http.requestAt(&mock, 1), "POST /upload/youtube/v3/videos?"), "session lost restarts after 404");
    ck(outcome.complete and outcome.started_new, "session lost complete new");
    ck(eq(p.session[0..p.session_len], SESSION), "session lost session set");
    ck(state.confirmedSize(&p) == 300000, "session lost confirmed total");
}

fn runLongLocation() void {
    var ex: [1]mock_http.Exchange = undefined;
    ex[0] = .{ .request = "", .response = buildLongLocationResp() };
    var mock: mock_http.MockHttp = undefined;
    ck(initMock(&mock, ex[0..]), "long location mock init");
    var mtf: mock_http.TransportFactory = undefined;
    var fac: http.TransportFactory = undefined;
    makeFactory(&mock, &mtf, &fac);
    var sess: upload.SessionOut = undefined;
    var saw = false;
    upload.startSession(&fac, ACCESS1, "clip.mp4", 600000, "video/mp4",
        &g_scratch_arena, &g_work_arena, &sess) catch |e| {
        if (e == error.BadResponse) saw = true;
    };
    ck(saw, "session location over 2 KB rejected");
    ck(mock_http.openCount(&mock) == 1, "long location one connection");
}

fn runFreshUpload(workdir: []const u8) void {
    var ex: [5]mock_http.Exchange = undefined;
    ex[0] = .{ .request = "", .response = g_start };
    ex[1] = .{ .request = "", .response = g_chunk_a };
    ex[2] = .{ .request = "", .response = g_chunk_b };
    ex[3] = .{ .request = "", .response = g_chunk_done };
    ex[4] = .{ .request = "", .response = g_status_done };
    var mock: mock_http.MockHttp = undefined;
    ck(initMock(&mock, ex[0..]), "fresh mock init");
    var mtf: mock_http.TransportFactory = undefined;
    var fac: http.TransportFactory = undefined;
    makeFactory(&mock, &mtf, &fac);

    var i: usize = 0;
    while (i < g_big_data.len) : (i += 1) g_big_data[i] = @intCast(u8, (i + 3) % 251);
    var mem = Mem{ .data = g_big_data[0..], .pos = 0, .reads = 0, .resets = 0 };
    var src = memSource(&mem);
    const identity = sampleIdentity(600000, 0xaabbccdd);
    var p = state.empty();

    var sp: [512]u8 = undefined;
    const state_path = joinPath(workdir, "fresh.state", sp[0..]) orelse @panic("fresh state path");
    var outcome: upload.Outcome = undefined;
    upload.uploadSource(&fac, ACCESS1, "clip.mp4", &identity, &src, &p, state_path,
        &g_scratch_arena, &g_work_arena, &outcome) catch @panic("fresh upload");
    ck(mock_http.openCount(&mock) == 5, "fresh start+chunks+status");
    ck(contains(mock_http.requestAt(&mock, 0), "POST /upload/youtube/v3/videos?"), "fresh start post");
    ck(eq(p.session[0..p.session_len], SESSION), "fresh session from Location");
    ck(contains(mock_http.requestAt(&mock, 1), "Content-Range: bytes 0-262143/600000\r\n"), "fresh first chunk");
    ck(outcome.complete and outcome.started_new, "fresh complete");
    ck(eq(outcome.video_id[0..outcome.video_id_len], VIDEO_ID), "fresh video id");
    ck(state.confirmedSize(&p) == 600000, "fresh confirmed total");
}

// --- eligibility / state / output ------------------------------------------

fn runEligibility(workdir: []const u8) void {
    var p: [512]u8 = undefined;
    const missing = joinPath(workdir, "missing.mp4", p[0..]) orelse @panic("missing path");
    var identity: state.Identity = undefined;
    var open_failed = false;
    upload.inspectFile(missing, &g_scratch_arena, &identity) catch |e| {
        if (e == error.OpenFailed) open_failed = true;
    };
    ck(open_failed, "missing file rejected early");

    var p2: [512]u8 = undefined;
    const empty = joinPath(workdir, "empty.mp4", p2[0..]) orelse @panic("empty path");
    file_mod.writeAll(empty, "") catch @panic("write empty");
    var empty_failed = false;
    upload.inspectFile(empty, &g_scratch_arena, &identity) catch |e| {
        if (e == error.EmptyFile) empty_failed = true;
    };
    ck(empty_failed, "empty file rejected early");

    var ex: [1]mock_http.Exchange = undefined;
    ex[0] = .{ .request = "", .response = g_start };
    var mock: mock_http.MockHttp = undefined;
    ck(initMock(&mock, ex[0..]), "eligibility mock init");
    var mtf: mock_http.TransportFactory = undefined;
    var fac: http.TransportFactory = undefined;
    makeFactory(&mock, &mtf, &fac);
    const zero = sampleIdentity(0, 0);
    var mem = Mem{ .data = "", .pos = 0, .reads = 0, .resets = 0 };
    var src = memSource(&mem);
    var persisted = state.empty();
    var outcome: upload.Outcome = undefined;
    var bad = false;
    var sp: [512]u8 = undefined;
    const state_path = joinPath(workdir, "zero.state", sp[0..]) orelse @panic("zero state path");
    upload.uploadSource(&fac, ACCESS1, "clip.mp4", &zero, &src, &persisted, state_path,
        &g_scratch_arena, &g_work_arena, &outcome) catch |e| {
        if (e == error.BadFile) bad = true;
    };
    ck(bad, "zero identity BadFile");
    ck(mock_http.openCount(&mock) == 0, "eligible check no network");
}

fn runState(workdir: []const u8) void {
    var sp: [512]u8 = undefined;
    const path = joinPath(workdir, "roundtrip.state", sp[0..]) orelse @panic("state path");
    const identity = sampleIdentity(300000, 0x12345678);
    var p = state.empty();
    setSession(&p, SESSION);
    state.setIdentity(&p, &identity);
    state.setConfirmed(&p, 262144);
    state.save(&p, path) catch @panic("state save");

    var loaded = state.empty();
    state.load(&g_work_arena, path, &loaded) catch @panic("state load");
    ck(eq(loaded.session[0..loaded.session_len], SESSION), "state session roundtrip");
    ck(state.confirmedSize(&loaded) == 262144, "state confirmed roundtrip");
    ck(loaded.size_lo == identity.size_lo and loaded.size_hi == identity.size_hi and loaded.crc == identity.crc, "state identity roundtrip");
    ck(state.matches(&loaded, &identity), "state identity match");

    var bad_state = false;
    var bad = state.empty();
    state.decode("version=9\nsession=x\n", &bad) catch |e| {
        if (e == error.BadState) bad_state = true;
    };
    ck(bad_state, "state bad version rejected");

    state.clear(path);
    ck(!file_mod.exists(path), "state clear removed file");
}

fn runQuota() void {
    var buf: [256]u8 = undefined;
    const q = upload.quotaText(buf[0..]);
    ck(contains(q, "quota:"), "quota label");
    ck(contains(q, "1"), "quota cost");
    ck(contains(q, "100"), "quota bucket");
}

fn runQr(workdir: []const u8) void {
    var q: upload.QrOut = undefined;
    ck(upload.writeQr(VERIFY_URL, workdir, &q), "verification qr write");
    ck(q.ok and q.len > 0, "verification qr flag");
    var raw: [2]u8 = undefined;
    var rb: [64]u8 = undefined;
    var ra = arena_mod.init(rb[0..]);
    var f = file_mod.open(&ra, q.path[0..q.len], file_mod.Mode.Read) catch @panic("qr open");
    const got = file_mod.read(&f, raw[0..]) catch @panic("qr read");
    file_mod.close(&f);
    ck(got == 2 and raw[0] == 'B' and raw[1] == 'M', "verification qr bmp");

    var long_buf: [200]u8 = undefined;
    var i: usize = 0;
    while (i < long_buf.len) : (i += 1) long_buf[i] = 'a';
    var url_buf: [256]u8 = undefined;
    var up_at: usize = copyInto(url_buf[0..], "https://x.example/");
    up_at += copyInto(url_buf[up_at..], long_buf[0..]);
    var q2: upload.QrOut = undefined;
    ck(upload.writeQr(url_buf[0..up_at], workdir, &q2), "long url bmp write");
    ck(q2.ok, "long url bmp flag");
    var raw2: [2]u8 = undefined;
    var rb2: [64]u8 = undefined;
    var ra2 = arena_mod.init(rb2[0..]);
    var f2 = file_mod.open(&ra2, q2.path[0..q2.len], file_mod.Mode.Read) catch @panic("long qr open");
    const got2 = file_mod.read(&f2, raw2[0..]) catch @panic("long qr read");
    file_mod.close(&f2);
    ck(got2 == 2 and raw2[0] == 'B' and raw2[1] == 'M', "long url bmp");
}

fn runRedaction(workdir: []const u8) void {
    cred.installCrashRedaction();
    var cp: [512]u8 = undefined;
    const client_path = joinPath(workdir, "redact.client", cp[0..]) orelse @panic("client path");
    var rp: [512]u8 = undefined;
    const refresh_path = joinPath(workdir, "redact.cred", rp[0..]) orelse @panic("refresh path");

    var cslot: cred.CredentialSlot = undefined;
    state.saveClient(&cslot, client_path, "client-id-123:client-secret-456") catch @panic("save client");
    var rslot: cred.CredentialSlot = undefined;
    state.saveRefreshToken(&rslot, refresh_path, REFRESH1) catch @panic("save refresh");

    const raw = "leak refresh-token-1 client-id-123:client-secret-456 access-token-1";
    var text: [128]u8 = undefined;
    const n = copyInto(text[0..], raw);
    cred.redactCrashState(text[0..n]);
    ck(!contains(text[0..n], REFRESH1), "refresh token redacted");
    ck(!contains(text[0..n], "client-id-123:client-secret-456"), "client secret redacted");
    ck(eq(cred.redactForLog(&rslot), "[redacted]"), "redactForLog hides token");

    var sp: [512]u8 = undefined;
    const state_path = joinPath(workdir, "redact.state", sp[0..]) orelse @panic("redact state path");
    const identity = sampleIdentity(10, 0x01020304);
    var p = state.empty();
    setSession(&p, SESSION);
    state.setIdentity(&p, &identity);
    state.save(&p, state_path) catch @panic("redact state save");
    var sb: [1024]u8 = undefined;
    var sa = arena_mod.init(sb[0..]);
    const body = file_mod.readAll(&sa, state_path) catch @panic("redact state read");
    ck(!contains(body, REFRESH1), "state file has no refresh token");
    ck(!contains(body, "access-token"), "state file has no access token");
}

fn run(fixture_dir: []const u8, workdir: []const u8) void {
    loadFixtures(fixture_dir);
    ck(crypto.crc32("hello") != 0, "crypto available");
    up.sleep_fn = upSleep;

    runDeviceCode();
    runPollFlow();
    runDenied();
    runExpired();
    runRefresh();
    runBanner();
    runStart();
    runStatus308();
    runStatus5xx();
    runChunkAlignment(workdir);
    runResume(workdir);
    runIdentityMismatch(workdir);
    runSessionLost(workdir);
    runLongLocation();
    runFreshUpload(workdir);
    runEligibility(workdir);
    runState(workdir);
    runQuota();
    runQr(workdir);
    runRedaction(workdir);
    std.io.write("up_test ok\n");
}

pub fn main(argc: i32, argv: [*][*]u8) void {
    std.os.initArgs(argc, argv);
    if (std.os.argc() < 3) {
        std.io.write("usage: up_test <fixtures> <workdir>\n");
        std.os.exit(2);
    }
    run(std.os.argv(1), std.os.argv(2));
    std.os.exit(0);
}
