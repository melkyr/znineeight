// stdlib_dav_perf_xmod — STDLIB std_dav 1000-entry streaming perf/memory gate.
//
// Streams a 1000-entry multistatus over a recorded transport in multiple sink
// chunks (4096-byte transport reads, 32 KiB HTTP stream buffer). Asserts all
// entries arrive, elapsed time <=300 ms via std.time.highRes()/highResFreq(),
// and resident arena allocation (including the fixed 32 KiB HTTP stream
// buffer) <=64 KiB. Timing is not printed; a slow host panics.
//
// GREEN: deterministic stdout `dav perf ok\n` (RUNRC=0).
const std = @import("std");
const dav = @import("std_dav.zig");
const http = @import("std_http.zig");
const time = @import("std_time.zig");

var g_fail: u32 = 0;

fn ck(cond: bool, what: []const u8) void {
    if (!cond) {
        g_fail += 1;
        @panic(what);
    }
}

const Hop = struct {
    resp: []const u8,
    pos: usize,
    req: [1024]u8,
    req_len: usize,
    closes: u32,
};

var g_hop: Hop = undefined;
var g_empty: [1]u8 = undefined;
var g_factory: http.TransportFactory = undefined;

fn hopRead(state: *void, buf: []u8) !usize {
    var h: *Hop = @ptrCast(*Hop, state);
    if (h.pos >= h.resp.len) return 0;
    if (buf.len == 0) return 0;
    var n: usize = 4096;
    const remain = h.resp.len - h.pos;
    if (n > remain) n = remain;
    if (n > buf.len) n = buf.len;
    var i: usize = 0;
    while (i < n) : (i += 1) {
        buf[i] = h.resp[h.pos + i];
    }
    h.pos += n;
    return n;
}

fn hopWrite(state: *void, data: []const u8) !usize {
    var h: *Hop = @ptrCast(*Hop, state);
    var i: usize = 0;
    while (i < data.len and h.req_len < h.req.len) : (i += 1) {
        h.req[h.req_len] = data[i];
        h.req_len += 1;
    }
    return data.len;
}

fn hopClose(state: *void, force: bool) http.CloseStatus {
    _ = force;
    var h: *Hop = @ptrCast(*Hop, state);
    h.closes += 1;
    return http.CloseStatus.closed;
}

fn hopOpen(state: *void, url: []const u8) http.HttpError!http.HttpTransport {
    _ = state;
    _ = url;
    return http.HttpTransport{
        .state = @ptrCast(*void, &g_hop),
        .read_fn = hopRead,
        .write_fn = hopWrite,
        .close_fn = hopClose,
    };
}

var g_count: usize = 0;
var g_size_sum: u64 = 0;

fn countEmit(state: *void, e: *const dav.Entry) dav.DavError!void {
    _ = state;
    g_count += 1;
    g_size_sum += e.size;
    return;
}

var g_resp: [400000]u8 = undefined;
var g_len: usize = 0;

fn put(s: []const u8) void {
    var i: usize = 0;
    while (i < s.len) : (i += 1) {
        g_resp[g_len] = s[i];
        g_len += 1;
    }
}

var g_storage: [131072]u8 = undefined;

pub fn main() void {
    g_len = 0;
    put("HTTP/1.1 207 Multi-Status\r\n\r\n");
    put("<D:multistatus xmlns:D=\"DAV:\">");
    var i: usize = 0;
    while (i < 1000) : (i += 1) {
        put("<D:response><D:href>/dav/f.txt</D:href><D:propstat><D:prop><D:getcontentlength>1</D:getcontentlength><D:getetag>\"e\"</D:getetag></D:prop><D:status>HTTP/1.1 200 OK</D:status></D:propstat></D:response>");
    }
    put("</D:multistatus>");

    var ar = std.arena.init(g_storage[0..]);
    g_hop = Hop{
        .resp = g_resp[0..g_len],
        .pos = 0,
        .req = undefined,
        .req_len = 0,
        .closes = 0,
    };
    g_factory = http.TransportFactory{ .state = @ptrCast(*void, &g_empty), .open_fn = hopOpen };
    var c = dav.clientInit(&ar, "http://example.com/dav/", "Bearer tok", &g_factory) catch @panic("client");
    var sink = dav.EntrySink{ .ctx = @ptrCast(*void, &g_empty), .emit_fn = countEmit };

    g_count = 0;
    g_size_sum = 0;
    var t0 = time.highRes();
    dav.propfindDepth1(&c, "", &sink) catch @panic("perf propfind");
    var t1 = time.highRes();
    var freq = time.highResFreq();

    ck(g_count == 1000, "1000 entries");
    ck(g_size_sum == 1000, "1000 size sum");
    ck(g_hop.closes == 1, "transport closed");
    ck(ar.used <= 65536, "resident listing <=64KB");

    if (t1 > t0) {
        ck(freq > 0, "freq positive");
        const elapsed_units: u64 = t1 - t0;
        const lhs: u64 = elapsed_units * @intCast(u64, 1000);
        const rhs: u64 = @intCast(u64, 300) * freq;
        ck(lhs <= rhs, "1000 entries <=300ms");
    }

    if (g_fail == 0) {
        std.io.write("dav perf ok\n");
    } else {
        std.io.write("dav perf FAIL\n");
    }
}
