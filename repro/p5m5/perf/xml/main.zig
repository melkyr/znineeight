// p5m5_perf xml — XML throughput metric entry (P5M5 S10 G4/R16).
//
// Streams 4 MiB through std_xml feed/drain and prints a single
// `METRIC xml_throughput ...` line using std.time.highRes()/highResFreq().
// Threshold: >= 3 MB/s. Memory reporting is arena+GPA high-water (the parser
// itself is fixed state; no arena/GPA allocation in the parse loop).
const std = @import("std");
const time = @import("std_time.zig");
const xml = @import("std_xml.zig");

var g_chunk: [65536]u8 = undefined;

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
    if (@sizeOf(xml.Parser) > 16384) @panic("parser fixed storage");
    var i: usize = 0;
    while (i < g_chunk.len) : (i += 1) g_chunk[i] = 'a';

    var p = xml.parserInit(.utf8);
    var out: xml.Node = undefined;
    out.kind = 0;
    var pre: []const u8 = "<r>";
    var ev = xml.feed(&p, pre, &out);
    while (ev != .need_more) {
        if (ev == .malformed) @panic("pre malformed");
        ev = xml.feed(&p, "", &out);
    }

    var total: u64 = 0;
    var t0 = time.highRes();
    var rep: u32 = 0;
    while (rep < 64) : (rep += 1) {
        ev = xml.feed(&p, g_chunk[0..], &out);
        total += @intCast(u64, g_chunk.len);
        while (true) {
            if (ev == .malformed) @panic("parse malformed");
            if (ev == .need_more) break;
            ev = xml.feed(&p, "", &out);
        }
    }
    var suf: []const u8 = "</r>";
    ev = xml.feed(&p, suf, &out);
    while (true) {
        if (ev == .malformed) @panic("suffix malformed");
        if (ev == .need_more) {
            ev = xml.finish(&p, &out);
        } else {
            ev = xml.feed(&p, "", &out);
        }
        if (ev == .eof) break;
    }
    var t1 = time.highRes();
    var freq = time.highResFreq();
    if (freq == 0) @panic("freq");
    var elapsed: u64 = t1 - t0;
    if (elapsed == 0) elapsed = 1;
    const rate: u64 = total * freq / elapsed;
    const pass = rate >= 3000000;
    std.io.write("METRIC xml_throughput value=");
    writeUnsigned(rate);
    std.io.write(" unit=bytes_per_sec threshold=3000000 ");
    if (pass) {
        std.io.write("PASS\n");
    } else {
        std.io.write("FAIL\n");
        std.os.exit(1);
    }
}
