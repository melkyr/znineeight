// p5m5_perf ws — WebSocket masking throughput metric (G4/R16).
//
// Threshold: maskPayload >= 30 MB/s over 32 MiB using
// std.time.highRes()/highResFreq(). Memory is arena+GPA high-water (fixed
// working buffer <= 64 KiB, parser state <= 64 KiB).
const std = @import("std");
const time = @import("std_time.zig");
const ws = @import("std_ws.zig");

var g_buf: [65536]u8 = undefined;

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

pub fn main() void {
    if (@sizeOf(ws.WsParser) > 65536) @panic("parser state");
    if (g_buf.len > 65536) @panic("mask buffer");
    var i: usize = 0;
    while (i < g_buf.len) : (i += 1) g_buf[i] = @intCast(u8, (i * 29 + 7) & 255);
    var mask = [4]u8{ 0x37, 0xFA, 0x21, 0x3D };
    ws.maskPayload(g_buf[0..], mask);

    const reps: u32 = 512;
    const total: u64 = @intCast(u64, g_buf.len) * @intCast(u64, reps);
    var t0 = time.highRes();
    var r: u32 = 0;
    while (r < reps) : (r += 1) ws.maskPayload(g_buf[0..], mask);
    var t1 = time.highRes();
    var freq = time.highResFreq();
    if (freq == 0) @panic("freq");
    var elapsed: u64 = t1 - t0;
    if (elapsed == 0) elapsed = 1;
    const rate: u64 = total * freq / elapsed;
    const pass = rate >= 30000000;

    std.io.write("METRIC ws_mask_bytes_per_sec value=");
    writeUnsigned(rate);
    std.io.write(" unit=bytes_per_sec threshold=30000000 ");
    if (pass) {
        std.io.write("PASS\n");
    } else {
        std.io.write("FAIL\n");
        std.os.exit(1);
    }
}
