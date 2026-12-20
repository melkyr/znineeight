// ingest_test.zig — native helper gate for z98wall `--ingest` (P5-M4C Task 14).
//
// No socket, DNS, or TLS. Covers:
//   * CRC dedupe against COLLECT\MANIFEST.INI slots;
//   * sniff-format -> 8.3 slot extension and CRC-derived slot id;
//   * ntfy topic validation and the pinned https://ntfy.sh/ URL;
//   * the optional ntfy POST body/headers through examples/z98/common/mock_http;
//   * a `dims FILE` mode used by tier_ingest.sh to prove std_jpeg applies EXIF
//     orientation (a 4000x2000 JPEG with orientation 6 decodes as 2000x4000).
//
// Build/run (repo root):
//   "$ZIG" -fsafe -o "$OUT" examples/z98/z98wall/tests/ingest_test.zig
//   sh "$OUT/build_target.sh" linux "$OUT/ingest_test"
//   "$OUT/ingest_test" selftest
//   "$OUT/ingest_test" dims FILE

const std = @import("std");
const arena_mod = @import("std_arena.zig");
const file_mod = @import("std_file.zig");
const http = @import("std_http.zig");
const std_image = @import("std_image.zig");
const std_jpeg = @import("std_jpeg.zig");
const mock_http = @import("../../common/mock_http.zig");
const cache = @import("../cache.zig");
const ingest = @import("../ingest.zig");

const WORK_BYTES: usize = 65536;
const FIX_BYTES: usize = 200000;

var g_fail: u32 = 0;
var g_work_buf: [WORK_BYTES]u8 = undefined;
var g_mock_buf: [WORK_BYTES]u8 = undefined;
var g_file_buf: [FIX_BYTES]u8 = undefined;
var g_image_buf: [64 * 1024 * 1024]u8 = undefined;
var g_scratch_buf: [64 * 1024 * 1024]u8 = undefined;

fn eq(a: []const u8, b: []const u8) bool {
    return std.str.eql(a, b);
}

fn has(body: []const u8, needle: []const u8) bool {
    if (std.str.indexOf(body, needle)) |_| return true;
    return false;
}

fn ck(what: []const u8, cond: bool) void {
    std.io.write(what);
    if (cond) {
        std.io.write(" 1\n");
    } else {
        std.io.write(" 0\n");
        g_fail += 1;
    }
}

fn openMock(state: *void, url: []const u8) http.HttpError!http.HttpTransport {
    const f: *mock_http.TransportFactory = @ptrCast(*mock_http.TransportFactory, state);
    return f.open_fn(f.state, url) catch |e| {
        if (e == error.OutOfMemory) return error.OutOfMemory;
        return error.ConnectFailed;
    };
}

fn makeFactory(m: *mock_http.MockHttp, mtf: *mock_http.TransportFactory,
    fac: *http.TransportFactory) void {
    mtf.* = mock_http.factory(m);
    fac.* = http.TransportFactory{
        .state = @ptrCast(*void, mtf),
        .open_fn = openMock,
    };
}

fn initMock(m: *mock_http.MockHttp, ex: []const mock_http.Exchange) bool {
    arena_mod.reset(&g_work_arena);
    arena_mod.reset(&g_mock_arena);
    mock_http.init(m, &g_mock_arena, ex) catch return false;
    return true;
}

var g_work_arena: arena_mod.Arena = undefined;
var g_mock_arena: arena_mod.Arena = undefined;

fn runSelftest() void {
    var m: cache.Manifest = undefined;
    cache.emptyManifest(5, &m);
    ck("manifest empty: no crc", ingest.findCrc(&m, 0x12345678) == null);
    const idx = cache.addSlotMeta(&m, "ing-AABBCCDD", "IMG000.PNG", 0xAABBCCDD,
        "", "", 0, 0, 123, 0);
    ck("manifest add slot", idx != null);
    ck("manifest crc found", ingest.findCrc(&m, 0xAABBCCDD) != null);
    ck("manifest other crc absent", ingest.findCrc(&m, 0xAABBCCDE) == null);

    ck("ext png", eq(ingest.extForFormat(std_image.SniffFormat.png), "PNG"));
    ck("ext jpeg", eq(ingest.extForFormat(std_image.SniffFormat.jpeg), "JPG"));
    ck("ext gif", eq(ingest.extForFormat(std_image.SniffFormat.gif), "GIF"));
    ck("ext bmp", eq(ingest.extForFormat(std_image.SniffFormat.bmp), "BMP"));
    ck("ext tga", eq(ingest.extForFormat(std_image.SniffFormat.tga), "TGA"));
    ck("ext pnm", eq(ingest.extForFormat(std_image.SniffFormat.pnm), "PNM"));
    ck("ext unsupported empty", ingest.extForFormat(std_image.SniffFormat.unsupported).len == 0);

    var hexbuf: [8]u8 = undefined;
    const hex = ingest.crcHex(0x07F0FF7A, hexbuf[0..]) orelse "";
    ck("crc hex", eq(hex, "07F0FF7A"));
    var idbuf: [12]u8 = undefined;
    const id = ingest.ingestId(0x07F0FF7A, idbuf[0..]) orelse "";
    ck("ingest id", eq(id, "ing-07F0FF7A"));

    ck("topic valid", ingest.validTopic("my-topic_1"));
    ck("topic empty invalid", !ingest.validTopic(""));
    ck("topic slash invalid", !ingest.validTopic("a/b"));
    ck("topic 65 invalid", !ingest.validTopic("AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA"));
    var urlbuf: [128]u8 = undefined;
    const url = ingest.ntfyUrl("my-topic_1", urlbuf[0..]) orelse "";
    ck("ntfy url https", eq(url, "https://ntfy.sh/my-topic_1"));
    ck("ntfy url rejects bad topic", ingest.ntfyUrl("a/b", urlbuf[0..]) == null);

    const ex = [_]mock_http.Exchange{
        .{
            .request = "POST /my-topic_1 HTTP/1.1\r\nHost: ntfy.sh\r\nContent-Length: 16\r\nContent-Type: text/plain\r\nConnection: close\r\n\r\nnew photo: IMG0\n",
            .response = "HTTP/1.1 200 OK\r\nContent-Length: 0\r\nConnection: close\r\n\r\n",
        },
        .{
            .request = "POST /bad HTTP/1.1\r\nHost: ntfy.sh\r\nContent-Length: 2\r\nContent-Type: text/plain\r\nConnection: close\r\n\r\nhi",
            .response = "HTTP/1.1 500 Internal Server Error\r\nContent-Length: 0\r\nConnection: close\r\n\r\n",
        },
    };
    var mh: mock_http.MockHttp = undefined;
    if (initMock(&mh, ex[0..])) {
        var mtf: mock_http.TransportFactory = undefined;
        var fac: http.TransportFactory = undefined;
        makeFactory(&mh, &mtf, &fac);
        var ar = arena_mod.init(g_work_buf[0..]);
        const status = ingest.sendNtfy(&fac, "my-topic_1", "new photo: IMG0\n", &ar) catch 0;
        ck("ntfy 2xx accepted", status == 200);
        ck("ntfy url passed to transport", eq(mock_http.urlAt(&mh, 0), "https://ntfy.sh/my-topic_1"));
        ck("ntfy request method", has(mock_http.requestAt(&mh, 0), "POST /my-topic_1 HTTP/1.1\r\n"));
        ck("ntfy request body", has(mock_http.requestAt(&mh, 0), "new photo: IMG0\n"));
        ck("ntfy plaintext content type", has(mock_http.requestAt(&mh, 0), "Content-Type: text/plain\r\n"));
        arena_mod.reset(&ar);
    } else {
        ck("mock init", false);
    }
    if (initMock(&mh, ex[1..])) {
        var mtf: mock_http.TransportFactory = undefined;
        var fac: http.TransportFactory = undefined;
        makeFactory(&mh, &mtf, &fac);
        var ar = arena_mod.init(g_work_buf[0..]);
        var non2xx = false;
        ingest.sendNtfy(&fac, "bad", "hi", &ar) catch |err| {
            if (err == error.Http) non2xx = true;
        };
        ck("ntfy non-2xx rejected", non2xx);
        arena_mod.reset(&ar);
    } else {
        ck("mock init 2", false);
    }
}

fn runDims(path: []const u8) i32 {
    var ar_file = arena_mod.init(g_file_buf[0..]);
    const src = file_mod.readAll(&ar_file, path) catch {
        std.io.write("read failed\n");
        return 1;
    };
    var image_arena = arena_mod.init(g_image_buf[0..]);
    var scratch = arena_mod.init(g_scratch_buf[0..]);
    const img = std_jpeg.decode(src, &image_arena, &scratch, 20000000) catch {
        std.io.write("decode failed\n");
        return 1;
    };
    std.io.printInt(img.w);
    std.io.write("x");
    std.io.printInt(img.h);
    std.io.write("\n");
    return 0;
}

fn argAt(argv: [*][*]u8, i: usize) []const u8 {
    const p: [*]const u8 = @ptrCast([*]const u8, argv[i]);
    var n: usize = 0;
    while (p[n] != 0) : (n += 1) {}
    return p[0..n];
}

pub fn main(argc: i32, argv: [*][*]u8) void {
    g_work_arena = arena_mod.init(g_work_buf[0..]);
    g_mock_arena = arena_mod.init(g_mock_buf[0..]);
    if (argc < 2) {
        std.io.write("usage: ingest_test selftest | dims FILE\n");
        std.os.exit(2);
    }
    const mode = argAt(argv, 1);
    if (eq(mode, "selftest")) {
        runSelftest();
        if (g_fail != 0) {
            std.os.exit(1);
        }
        std.io.write("ingest_test ok\n");
        std.os.exit(0);
    }
    if (eq(mode, "dims")) {
        if (argc < 3) std.os.exit(2);
        std.os.exit(runDims(argAt(argv, 2)));
    }
    std.os.exit(2);
}
