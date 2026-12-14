// lan_http_pump_test.zig — byte/drain gate for the shared LAN HTTP pump.
const std = @import("std");
const lan = @import("../lan_http.zig");
const http1 = @import("std_http1.zig");

var g_cap: [8192]u8 = undefined;
var g_cap_len: usize = 0;
var g_block = false;
var g_fail: u32 = 0;
fn ck(what: []const u8, cond: bool) void {
    std.io.write(what);
    if (cond) { std.io.write(" 1\n"); } else { std.io.write(" 0\n"); g_fail += 1; }
}
fn eq(a: []const u8, b: []const u8) bool { return a.len == b.len and std.str.eql(a, b); }
fn capSend(w: *http1.Conn, data: []const u8) http1.HttpError!usize {
    _ = w;
    var i: usize = 0;
    while (i < data.len and g_cap_len < g_cap.len) : (i += 1) {
        g_cap[g_cap_len] = data[i];
        g_cap_len += 1;
    }
    return data.len;
}
fn blockOnceSend(w: *http1.Conn, data: []const u8) http1.HttpError!usize {
    if (!g_block) {
        g_block = true;
        return error.WouldBlock;
    }
    return capSend(w, data);
}
fn memSend(w: *http1.Conn, data: []const u8) http1.HttpError!usize {
    _ = w;
    return data.len;
}
fn makeConn(out: []u8, send: http1.SendFn) http1.Conn {
    return http1.Conn{
        .fd = -1,
        .out = out,
        .used = 0,
        .sent = 0,
        .want_write = false,
        .closed = false,
        .send = send,
    };
}

fn run() void {
    var work: [4096]u8 = undefined;
    g_cap_len = 0;

    var w = makeConn(work[0..], capSend);
    ck("write_head", lan.writeHead(&w, 200, "OK", "text/plain", 5));
    var sent: usize = 0;
    var hdone: bool = false;
    ck("pump_done", lan.pumpBuffered(&w, "HELLO", &sent, &hdone) == lan.Pump.done);
    ck("pump_hdone", hdone and sent == 5);
    ck("wire_bytes", eq(g_cap[0..g_cap_len],
        "HTTP/1.1 200 OK\r\nContent-Type: text/plain\r\nContent-Length: 5\r\nConnection: close\r\n\r\nHELLO"));

    g_cap_len = 0;
    g_block = false;
    var w2 = makeConn(work[0..], blockOnceSend);
    ck("write_head2", lan.writeHead(&w2, 200, "OK", "text/plain", 5));
    var sent2: usize = 0;
    var hdone2: bool = false;
    ck("pump_more", lan.pumpBuffered(&w2, "HELLO", &sent2, &hdone2) == lan.Pump.more);
    ck("pump_done2", lan.pumpBuffered(&w2, "HELLO", &sent2, &hdone2) == lan.Pump.done);
    ck("wire_bytes2", eq(g_cap[0..g_cap_len],
        "HTTP/1.1 200 OK\r\nContent-Type: text/plain\r\nContent-Length: 5\r\nConnection: close\r\n\r\nHELLO"));

    var eb: [32]u8 = undefined;
    ck("error_body", eq(lan.errorBody("Not Found", eb[0..]), "Not Found\n"));
    var tiny: [4]u8 = undefined;
    const tb = lan.errorBody("Not Found", tiny[0..]);
    ck("error_body_bounded", tb.len <= tiny.len);

    var mem: [64]u8 = undefined;
    var w3 = makeConn(mem[0..], memSend);
    lan.resetW(&w3, -1, mem[0..]);
    ck("reset_w", w3.used == 0 and w3.sent == 0);

    if (g_fail != 0) { std.io.write("lan_http_pump_test FAIL\n"); std.os.exit(1); }
    std.io.write("lan_http_pump_test ok\n");
}
pub fn main() void { run(); }
