// arch_test.zig — native recorded-transport gate for examples/z98/z98arch.
//
// Drives ia.publishSource through examples/z98/common/mock_http.zig (no socket,
// DNS, or TLS). Recorded responses live in tests/fixtures/*.http. The test
// asserts the PUT line, LOW auth shape, IA metadata headers, exact
// Content-Length, Expect: 100-continue, streamed body bytes, deterministic
// identifier, output URLs, QR BMP, 307 redirect/replay, 401/403 rejection,
// same/different content identifiers, transient retry, non-image rejection,
// and total_hi != 0 -> TooLarge with no read and no PUT.
//
// Build/run (repo root):
//   "$ZIG" -fsafe -o "$OUT" examples/z98/z98arch/tests/arch_test.zig
//   sh "$OUT/build_target.sh" linux "$OUT/arch_test"
//   "$OUT/arch_test" examples/z98/z98arch/tests/fixtures "$OUT/case"

const std = @import("std");
const arena_mod = @import("std_arena.zig");
const file_mod = @import("std_file.zig");
const crypto = @import("std_crypto.zig");
const http = @import("std_http.zig");
const up = @import("std_upload.zig");
const mock_http = @import("../../common/mock_http.zig");
const ia = @import("../ia.zig");

const NOW: i64 = 1767225600;
const ID: []const u8 = "z98-image-20260101-fafa9da4";
const ID_DIFF: []const u8 = "z98-image-20260101-d7f87229";
const CONTENT = [_]u8{
    0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a,
    0x00, 0x00, 0x00, 0x0d, 0x49, 0x48, 0x44, 0x52,
    0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
    0x08, 0x06, 0x00, 0x00, 0x00, 0x1f, 0x15, 0xc4,
    0x89, 0x00, 0x00, 0x00, 0x0d, 0x49, 0x44, 0x41,
    0x54, 0x78, 0x9c, 0x63, 0x60, 0x00, 0x00, 0x00,
    0x02, 0x00, 0x01, 0xe2, 0x21, 0xbc, 0x33, 0x00,
    0x00, 0x00, 0x00, 0x49, 0x45, 0x4e, 0x44, 0xae,
    0x42, 0x60, 0x82,
};

const FIX_BUF: usize = 65536;
const MOCK_BUF: usize = 262144;
const WORK_BUF: usize = 2 * 1024 * 1024;

var g_fix_buf: [FIX_BUF]u8 = undefined;
var g_fix_arena = arena_mod.init(g_fix_buf[0..]);
var g_mock_buf: [MOCK_BUF]u8 = undefined;
var g_mock_arena = arena_mod.init(g_mock_buf[0..]);
var g_work_buf: [WORK_BUF]u8 = undefined;
var g_work_arena = arena_mod.init(g_work_buf[0..]);
var g_sleeps: u32 = 0;
var g_up_io: up.UploadIo = undefined;

var g_created: []const u8 = "";
var g_continue_created: []const u8 = "";
var g_redirect: []const u8 = "";
var g_unauthorized: []const u8 = "";
var g_forbidden: []const u8 = "";
var g_slowdown: []const u8 = "";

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
    const created_path = joinPath(dir, "created.http", p[0..]) orelse return false;
    g_created = file_mod.readAll(&g_fix_arena, created_path) catch return false;

    var p2: [512]u8 = undefined;
    const cont_path = joinPath(dir, "continue_created.http", p2[0..]) orelse return false;
    g_continue_created = file_mod.readAll(&g_fix_arena, cont_path) catch return false;

    var p3: [512]u8 = undefined;
    const redir_path = joinPath(dir, "redirect_307.http", p3[0..]) orelse return false;
    g_redirect = file_mod.readAll(&g_fix_arena, redir_path) catch return false;

    var p4: [512]u8 = undefined;
    const unauth_path = joinPath(dir, "unauthorized.http", p4[0..]) orelse return false;
    g_unauthorized = file_mod.readAll(&g_fix_arena, unauth_path) catch return false;

    var p5: [512]u8 = undefined;
    const forbid_path = joinPath(dir, "forbidden.http", p5[0..]) orelse return false;
    g_forbidden = file_mod.readAll(&g_fix_arena, forbid_path) catch return false;

    var p6: [512]u8 = undefined;
    const slow_path = joinPath(dir, "slowdown.http", p6[0..]) orelse return false;
    g_slowdown = file_mod.readAll(&g_fix_arena, slow_path) catch return false;
    return true;
}

fn recordSleep(ms: u32) void {
    _ = ms;
    g_sleeps += 1;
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
    mock_http.init(m, &g_mock_arena, ex) catch return false;
    return true;
}

fn checkHeaders(req: []const u8) void {
    ck(contains(req, "PUT /z98-image-20260101-fafa9da4/my%20photo.png HTTP/1.1\r\n"), "put line + percent filename");
    ck(contains(req, "Host: s3.us.archive.org\r\n"), "host");
    ck(contains(req, "Authorization: LOW ACCESS:SECRET\r\n"), "LOW auth header");
    ck(contains(req, "x-archive-auto-make-bucket: 1\r\n"), "create on put");
    ck(contains(req, "x-archive-meta-mediatype: image\r\n"), "meta mediatype");
    ck(contains(req, "x-archive-meta-collection: opensource\r\n"), "meta collection");
    ck(contains(req, "x-archive-meta-title: z98-image-20260101-fafa9da4\r\n"), "meta ascii title");
    ck(contains(req, "x-archive-queue-derive: 0\r\n"), "queue derive 0");
    ck(contains(req, "x-archive-size-hint: 67\r\n"), "size hint");
    ck(contains(req, "Content-Type: image/png\r\n"), "content type");
    ck(contains(req, "Content-Length: 67\r\n"), "exact content length");
    ck(contains(req, "Expect: 100-continue\r\n"), "expect 100-continue");
    ck(contains(req, "\r\n\r\n"), "header terminator");
}

fn checkBodyAndResult(m: *mock_http.MockHttp, out: *ia.PublishResult) void {
    const req = mock_http.requestAt(m, 0);
    ck(req.len >= CONTENT.len and eq(req[req.len - CONTENT.len ..], CONTENT[0..]), "streamed body bytes");
    ck(eq(mock_http.urlAt(m, 0), "https://s3.us.archive.org/z98-image-20260101-fafa9da4/my%20photo.png"), "upload url");
    ck(eq(out.identifier[0..out.identifier_len], ID), "deterministic identifier");
    ck(eq(out.item_url[0..out.item_len], "https://archive.org/details/z98-image-20260101-fafa9da4"), "item url");
    ck(eq(out.file_url[0..out.file_len], "https://archive.org/download/z98-image-20260101-fafa9da4/my%20photo.png"), "file url");
    ck(eq(out.metadata_url[0..out.metadata_len], "https://archive.org/metadata/z98-image-20260101-fafa9da4"), "metadata url");
}

fn runSuccess(fixture: []const u8, workdir: []const u8) void {
    var ex: [1]mock_http.Exchange = undefined;
    ex[0] = .{ .request = "", .response = fixture };
    var mock: mock_http.MockHttp = undefined;
    ck(initMock(&mock, ex[0..]), "mock init");
    var mtf: mock_http.TransportFactory = undefined;
    var fac: http.TransportFactory = undefined;
    makeFactory(&mock, &mtf, &fac);

    var mem = Mem{ .data = CONTENT[0..], .pos = 0, .reads = 0, .resets = 0 };
    var src = memSource(&mem);
    var out: ia.PublishResult = undefined;
    ia.publishSourceWithIo(&g_up_io, &fac, "ACCESS:SECRET", "my photo.png", NOW, &src, &g_work_arena, &out) catch @panic("success upload");
    ck(mock_http.openCount(&mock) == 1, "one PUT connection");
    checkHeaders(mock_http.requestAt(&mock, 0));
    checkBodyAndResult(&mock, &out);
    ck(mock_http.closedAt(&mock, 0), "transport closed");

    ck(ia.writeQr(out.item_url[0..out.item_len], workdir, &out), "qr/bmp write");
    ck(out.qr_ok, "qr flag");
    var raw: [2]u8 = undefined;
    var rb: [64]u8 = undefined;
    var ra = arena_mod.init(rb[0..]);
    var f = file_mod.open(&ra, out.qr_path[0..out.qr_len], file_mod.Mode.Read) catch @panic("qr open");
    const got = file_mod.read(&f, raw[0..]) catch @panic("qr read");
    file_mod.close(&f);
    ck(got == 2 and raw[0] == 'B' and raw[1] == 'M', "qr bmp header");
}

fn runRedirect() void {
    var ex: [2]mock_http.Exchange = undefined;
    ex[0] = .{ .request = "", .response = g_redirect };
    ex[1] = .{ .request = "", .response = g_created };
    var mock: mock_http.MockHttp = undefined;
    ck(initMock(&mock, ex[0..]), "redirect mock init");
    var mtf: mock_http.TransportFactory = undefined;
    var fac: http.TransportFactory = undefined;
    makeFactory(&mock, &mtf, &fac);
    var mem = Mem{ .data = CONTENT[0..], .pos = 0, .reads = 0, .resets = 0 };
    var src = memSource(&mem);
    var out: ia.PublishResult = undefined;
    ia.publishSourceWithIo(&g_up_io, &fac, "ACCESS:SECRET", "my photo.png", NOW, &src, &g_work_arena, &out) catch @panic("redirect upload");
    ck(mock_http.openCount(&mock) == 2, "redirect two connections");
    ck(eq(mock_http.urlAt(&mock, 1), "https://ia800.us.archive.org/redirected"), "redirect target url");
    ck(contains(mock_http.requestAt(&mock, 1), "Authorization: LOW ACCESS:SECRET\r\n"), "redirect forwards auth");
    const req1 = mock_http.requestAt(&mock, 1);
    ck(req1.len >= CONTENT.len and eq(req1[req1.len - CONTENT.len ..], CONTENT[0..]), "redirect replays body");
    ck(eq(out.identifier[0..out.identifier_len], ID), "redirect identifier");
}

fn runAuthFailure(fixture: []const u8) void {
    var ex: [1]mock_http.Exchange = undefined;
    ex[0] = .{ .request = "", .response = fixture };
    var mock: mock_http.MockHttp = undefined;
    ck(initMock(&mock, ex[0..]), "auth mock init");
    var mtf: mock_http.TransportFactory = undefined;
    var fac: http.TransportFactory = undefined;
    makeFactory(&mock, &mtf, &fac);
    var mem = Mem{ .data = CONTENT[0..], .pos = 0, .reads = 0, .resets = 0 };
    var src = memSource(&mem);
    var out: ia.PublishResult = undefined;
    var rejected = false;
    ia.publishSourceWithIo(&g_up_io, &fac, "ACCESS:SECRET", "my photo.png", NOW, &src, &g_work_arena, &out) catch |e| {
        if (e == error.UploadFailed) rejected = true;
    };
    ck(rejected, "auth failure rejected");
    ck(mock_http.openCount(&mock) == 1, "auth failure one put");
}

fn runIdentifiers() void {
    var a: [ia.IDENT_CAP]u8 = undefined;
    var b: [ia.IDENT_CAP]u8 = undefined;
    var c: [ia.IDENT_CAP]u8 = undefined;
    const s1 = ia.buildIdentifier(0xfafa9da4, NOW, a[0..]) catch @panic("ident 1");
    const s2 = ia.buildIdentifier(0xfafa9da4, NOW, b[0..]) catch @panic("ident 2");
    const s3 = ia.buildIdentifier(0xd7f87229, NOW, c[0..]) catch @panic("ident 3");
    ck(eq(s1, s2), "same content same id");
    ck(!eq(s1, s3), "different content different id");
    ck(eq(s1, ID), "first id exact");
    ck(eq(s3, ID_DIFF), "second id exact");
    ck(s1.len <= ia.IDENT_CAP, "id ascii cap");
}

fn runTooLarge() void {
    var ex: [1]mock_http.Exchange = undefined;
    ex[0] = .{ .request = "", .response = g_created };
    var mock: mock_http.MockHttp = undefined;
    ck(initMock(&mock, ex[0..]), "too large mock init");
    var mtf: mock_http.TransportFactory = undefined;
    var fac: http.TransportFactory = undefined;
    makeFactory(&mock, &mtf, &fac);
    var mem = Mem{ .data = CONTENT[0..], .pos = 0, .reads = 0, .resets = 0 };
    var src = memSource(&mem);
    src.total_lo = 0;
    src.total_hi = 1;
    var out: ia.PublishResult = undefined;
    var too_large = false;
    ia.publishSourceWithIo(&g_up_io, &fac, "ACCESS:SECRET", "my photo.png", NOW, &src, &g_work_arena, &out) catch |e| {
        if (e == error.TooLarge) too_large = true;
    };
    ck(too_large, "4 GiB rejected TooLarge");
    ck(mem.reads == 0, "too large no read");
    ck(mock_http.openCount(&mock) == 0, "too large no put");
}

fn runNotImage() void {
    var ex: [1]mock_http.Exchange = undefined;
    ex[0] = .{ .request = "", .response = g_created };
    var mock: mock_http.MockHttp = undefined;
    ck(initMock(&mock, ex[0..]), "not image mock init");
    var mtf: mock_http.TransportFactory = undefined;
    var fac: http.TransportFactory = undefined;
    makeFactory(&mock, &mtf, &fac);
    const text = "not an image";
    var mem = Mem{ .data = text, .pos = 0, .reads = 0, .resets = 0 };
    var src = memSource(&mem);
    var out: ia.PublishResult = undefined;
    var not_image = false;
    ia.publishSourceWithIo(&g_up_io, &fac, "ACCESS:SECRET", "my photo.png", NOW, &src, &g_work_arena, &out) catch |e| {
        if (e == error.NotImage) not_image = true;
    };
    ck(not_image, "non-image rejected");
    ck(mock_http.openCount(&mock) == 0, "non-image no put");
}

fn runRetry() void {
    var ex: [2]mock_http.Exchange = undefined;
    ex[0] = .{ .request = "", .response = g_slowdown };
    ex[1] = .{ .request = "", .response = g_created };
    var mock: mock_http.MockHttp = undefined;
    ck(initMock(&mock, ex[0..]), "retry mock init");
    var mtf: mock_http.TransportFactory = undefined;
    var fac: http.TransportFactory = undefined;
    makeFactory(&mock, &mtf, &fac);
    var mem = Mem{ .data = CONTENT[0..], .pos = 0, .reads = 0, .resets = 0 };
    var src = memSource(&mem);
    var out: ia.PublishResult = undefined;
    g_sleeps = 0;
    ia.publishSourceWithIo(&g_up_io, &fac, "ACCESS:SECRET", "my photo.png", NOW, &src, &g_work_arena, &out) catch @panic("retry upload");
    ck(mock_http.openCount(&mock) == 2, "transient retry two puts");
    ck(g_sleeps == 1, "one backoff sleep");
    ck(mem.resets == 3, "source reset before retry");
    const req1 = mock_http.requestAt(&mock, 1);
    ck(req1.len >= CONTENT.len and eq(req1[req1.len - CONTENT.len ..], CONTENT[0..]), "retry replays body");
}

fn run(fixture_dir: []const u8, workdir: []const u8) void {
    ck(loadFixtures(fixture_dir), "fixtures loaded");
    g_up_io = up.uploadIoDefault();
    g_up_io.sleep_fn = recordSleep;

    ck(crypto.crc32(CONTENT[0..]) == 0xfafa9da4, "fixture crc");
    runSuccess(g_continue_created, workdir);
    runRedirect();
    runAuthFailure(g_unauthorized);
    runAuthFailure(g_forbidden);
    runIdentifiers();
    runTooLarge();
    runNotImage();
    runRetry();
    std.io.write("arch_test ok\n");
}

pub fn main(argc: i32, argv: [*][*]u8) void {
    std.os.initArgs(argc, argv);
    if (std.os.argc() < 3) {
        std.io.write("usage: arch_test <fixtures> <workdir>\n");
        std.os.exit(2);
    }
    run(std.os.argv(1), std.os.argv(2));
    std.os.exit(0);
}
