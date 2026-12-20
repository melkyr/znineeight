// p5m5_fuzz dav — 10000-seed deterministic malformed/randomized DAV fuzz
// under -fsafe (P5M5 S10 G4/R16).
//
// Locally authored LCG generator builds random/mutated HTTP status/header/
// multistatus bodies and paths, drives std_dav.propfindDepth1 over an in-memory
// transport, and catches every DavError. Pass = no trap/crash, exit 0.
const std = @import("std");
const dav = @import("std_dav.zig");
const http = @import("std_http.zig");

const Hop = struct {
    resp: []const u8,
    pos: usize,
    req: [512]u8,
    req_len: usize,
    closes: u32,
};

var g_hop: Hop = undefined;
var g_empty: [1]u8 = undefined;
var g_factory: http.TransportFactory = undefined;
var g_resp: [4096]u8 = undefined;
var g_resp_len: usize = 0;
var g_storage: [131072]u8 = undefined;
var g_rng: u32 = 0xDA7F0225;
var g_count: usize = 0;

fn nextRand() u32 {
    g_rng = g_rng *% 1664525 +% 1013904223;
    return g_rng;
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

fn put(s: []const u8) void {
    var i: usize = 0;
    while (i < s.len and g_resp_len < g_resp.len) : (i += 1) {
        g_resp[g_resp_len] = s[i];
        g_resp_len += 1;
    }
}

fn putRand(n: usize) void {
    var alpha: []const u8 = "<>/!?=\\\"'&;[]-#0123456789abcXYZ:D \t\r\n";
    var i: usize = 0;
    while (i < n and g_resp_len < g_resp.len) : (i += 1) {
        const ai: usize = @intCast(usize, nextRand() % @intCast(u32, alpha.len));
        g_resp[g_resp_len] = alpha[ai];
        g_resp_len += 1;
    }
}

fn buildResponse(case_id: u32) void {
    g_resp_len = 0;
    const mode = nextRand() % 6;
    if (mode == 0) {
        const n: usize = @intCast(usize, nextRand() % 180);
        var i: usize = 0;
        while (i < n and g_resp_len < g_resp.len) : (i += 1) {
            g_resp[g_resp_len] = @intCast(u8, nextRand() & 255);
            g_resp_len += 1;
        }
        return;
    }
    if (mode == 1) {
        put("HTTP/1.1 200 OK\r\nContent-Length: 0\r\n\r\n");
        return;
    }
    if (mode == 2) {
        put("HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\n\r\n");
        return;
    }
    if (mode == 3) {
        put("HTTP/1.1 302 Found\r\nLocation: ");
        putRand(24);
        put("\r\n\r\n");
        return;
    }
    put("HTTP/1.1 207 Multi-Status\r\n\r\n");
    if (mode == 4) {
        put("<D:multistatus xmlns:D=\"DAV:\">");
        putRand(@intCast(usize, nextRand() % 220));
        put("</D:multistatus>");
    } else {
        put("<D:multistatus xmlns:D=\"DAV:\"><D:response><D:href>/dav/");
        putRand(@intCast(usize, nextRand() % 40));
        put("</D:href><D:propstat><D:prop><D:getcontentlength>");
        putRand(@intCast(usize, nextRand() % 6));
        put("</D:getcontentlength></D:prop><D:status>");
        if ((case_id & 1) == 0) {
            put("HTTP/1.1 200 OK");
        } else {
            put("HTTP/1.1 404 Not Found");
        }
        put("</D:status></D:propstat></D:response>");
        if ((nextRand() & 3) == 0) putRand(12);
        put("</D:multistatus>");
    }
}

fn emit(state: *void, e: *const dav.Entry) dav.DavError!void {
    _ = state;
    _ = e;
    g_count += 1;
    return;
}

fn buildPath(case_id: u32) []const u8 {
    var path: [64]u8 = undefined;
    const n: usize = @intCast(usize, nextRand() % 40);
    var alpha: []const u8 = "abcXYZ0123/..\\%: -_\x01";
    var i: usize = 0;
    while (i < n) : (i += 1) {
        const ai: usize = @intCast(usize, nextRand() % @intCast(u32, alpha.len));
        path[i] = alpha[ai];
    }
    // Store into a static scratch buffer per case.
    var j: usize = 0;
    while (j < n) : (j += 1) g_path_buf[j] = path[j];
    g_path_len = n;
    return g_path_buf[0..g_path_len];
}

var g_path_buf: [64]u8 = undefined;
var g_path_len: usize = 0;

pub fn main() void {
    var case_id: u32 = 0;
    while (case_id < 10000) : (case_id += 1) {
        buildResponse(case_id);
        const path = buildPath(case_id);
        var ar = std.arena.init(g_storage[0..]);
        g_hop = Hop{
            .resp = g_resp[0..g_resp_len],
            .pos = 0,
            .req = undefined,
            .req_len = 0,
            .closes = 0,
        };
        g_factory = http.TransportFactory{ .state = @ptrCast(*void, &g_empty), .open_fn = hopOpen };
        var c = dav.clientInit(&ar, "http://example.com/dav/", "Bearer tok", &g_factory) catch @panic("client");
        var sink = dav.EntrySink{ .ctx = @ptrCast(*void, &g_empty), .emit_fn = emit };
        g_count = 0;
        dav.propfindDepth1(&c, path, &sink) catch {};
    }
    std.io.write("FUZZ dav seeds=10000 ok\n");
}
