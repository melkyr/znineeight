// stdlib_ws_perf_xmod — std_ws masking throughput and fixed memory gate.
//
// Locally authored. Measures maskPayload and encodeClientFrame over 32 MiB
// (64 KiB buffer x 512 iterations) with std.time.highRes()/highResFreq() and
// requires >=30 MB/s; asserts @sizeOf(WsParser) <=65536 and that the masking
// working buffer is <=64 KiB. Timing is asserted internally (not printed), so
// stdout is fixed. Expected stdout `ws perf ok\n`, rc 0.
const std = @import("std");
const time = @import("std_time.zig");
const ws = @import("std_ws.zig");

var g_fail: u32 = 0;

fn ck(cond: bool, what: []const u8) void {
    if (!cond) {
        g_fail += 1;
        @panic(what);
    }
}

var g_buf: [65536]u8 = undefined;
var g_enc: [65600]u8 = undefined;

pub fn main() void {
    ck(@sizeOf(ws.WsParser) <= 65536, "parser state <=64 KiB");
    ck(g_buf.len <= 65536, "mask working buffer <=64 KiB");

    var i: usize = 0;
    while (i < g_buf.len) : (i += 1) g_buf[i] = @intCast(u8, (i * 29 + 7) & 255);
    var mask = [4]u8{ 0x37, 0xFA, 0x21, 0x3D };

    // Warm-up one pass.
    ws.maskPayload(g_buf[0..], mask);

    const reps: u32 = 512;
    const total: u64 = @intCast(u64, g_buf.len) * @intCast(u64, reps);
    var t0 = time.highRes();
    var r: u32 = 0;
    while (r < reps) : (r += 1) {
        ws.maskPayload(g_buf[0..], mask);
    }
    var t1 = time.highRes();
    var freq = time.highResFreq();
    ck(freq > 0, "freq positive");
    if (t1 > t0) {
        const lhs: u64 = total * freq;
        const rhs: u64 = 30000000 * (t1 - t0);
        ck(lhs >= rhs, "maskPayload >=30 MB/s");
    }

    // encodeClientFrame over the same 32 MiB payload volume.
    var filled: usize = 0;
    t0 = time.highRes();
    r = 0;
    while (r < reps) : (r += 1) {
        ws.encodeClientFrame(g_enc[0..], 2, true, g_buf[0..], mask, &filled) catch @panic("perf encode");
    }
    t1 = time.highRes();
    freq = time.highResFreq();
    ck(filled == g_buf.len + 14, "encode 64 KiB frame length");
    if (t1 > t0) {
        const lhs: u64 = total * freq;
        const rhs: u64 = 30000000 * (t1 - t0);
        ck(lhs >= rhs, "encodeClientFrame >=30 MB/s");
    }

    if (g_fail == 0) {
        std.io.write("ws perf ok\n");
    } else {
        std.io.write("ws perf FAIL\n");
    }
}
