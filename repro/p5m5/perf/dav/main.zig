// p5m5_perf dav — 1000-entry PROPFIND streaming metrics (G4/R16).
//
// Thresholds: <= 300 ms; parser+entry resident arena+GPA high-water <= 64 KB.
// Timing uses std.time.highRes()/highResFreq().
const std = @import("std");
const dav = @import("std_dav.zig");
const http = @import("std_http.zig");
const time = @import("std_time.zig");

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
var g_count: usize = 0;
var g_size_sum: u64 = 0;
var g_resp: [400000]u8 = undefined;
var g_storage: [131072]u8 = undefined;

fn writeUnsigned(v: u64) void {
    if (v == 0) {
        std.io.writeByte('0');
        return;
    }
    var buf: [20]u8 = undefined;
    var n: usize = 0;
    var x = v;
    while (x > 0) {
        buf[n] = '0' + @intCast(u8, x % 10);
        n += 1;
        x = x / 10;
    }
    while (n > 0) {
        n -= 1;
        std.io.writeByte(buf[n]);
    }
}

fn hopRead(state: *void, buf: []u8) !usize {
    var h: *Hop = @ptrCast(*Hop, state);
    if (h.pos >= h.resp.len) return 0;
    if (buf.len == 0) return 0;
    var n: usize = 4096;
    const remain = h.resp.len - h.pos;
    if (n > remain) n = remain;
    if (n > buf.len) n = buf.len;
    var i: usize = 0;
    while (i < n) : (i += 1) buf[i] = h.resp[h.pos + i];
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

fn countEmit(state: *void, e: *const dav.Entry) dav.DavError!void {
    _ = state;
    g_count += 1;
    g_size_sum += e.size;
    return;
}

fn put(s: []const u8) void {
    var i: usize = 0;
    while (i < s.len) : (i += 1) {
        g_resp[g_len] = s[i];
        g_len += 1;
    }
}

var g_len: usize = 0;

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
    dav.propfindDepth1(&c, "", &sink) catch @panic("propfind");
    var t1 = time.highRes();
    var freq = time.highResFreq();
    if (g_count != 1000 or g_size_sum != 1000) @panic("entries");
    if (freq == 0) @panic("freq");
    var elapsed: u64 = t1 - t0;
    var ms: u64 = (elapsed * 1000 + freq - 1) / freq;
    if (ms == 0) ms = 1;
    const pass_time = elapsed * 1000 <= 300 * freq;
    const used: u64 = @intCast(u64, ar.used);
    const pass_mem = ar.used <= 65536;

    std.io.write("METRIC dav_propfind_ms value=");
    writeUnsigned(ms);
    std.io.write(" unit=ms threshold=300 ");
    if (pass_time) {
        std.io.write("PASS\n");
    } else {
        std.io.write("FAIL\n");
    }
    std.io.write("METRIC dav_listing_bytes value=");
    writeUnsigned(used);
    std.io.write(" unit=bytes threshold=65536 ");
    if (pass_mem) {
        std.io.write("PASS\n");
    } else {
        std.io.write("FAIL\n");
    }
    if (!pass_time or !pass_mem) std.os.exit(1);
}
