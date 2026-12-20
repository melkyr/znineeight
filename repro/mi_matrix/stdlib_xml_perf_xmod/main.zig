// stdlib_xml_perf_xmod — fixed parser size and throughput >=3 MB/s gate.
//
// Measures streaming text parsing through feed()/drain over 4 MiB of payload
// using std.time.highRes()/highResFreq(), and asserts @sizeOf(Parser) <= 16384.
// Timing is not printed (golden output is fixed); a slow host panics.
//
// GREEN: deterministic stdout `xml perf ok\n` (RUNRC=0).
const std = @import("std");
const time = @import("std_time.zig");
const xml = @import("std_xml.zig");

var g_chunk: [65536]u8 = undefined;
var g_fail: u32 = 0;

fn ck(cond: bool, what: []const u8) void {
    if (!cond) {
        g_fail += 1;
        @panic(what);
    }
}

pub fn main() void {
    ck(@sizeOf(xml.Parser) <= 16384, "parser fixed storage <=16 KiB");

    var i: usize = 0;
    while (i < g_chunk.len) : (i += 1) {
        g_chunk[i] = 'a';
    }

    var p = xml.parserInit(.utf8);
    var out: xml.Node = undefined;
    out.kind = 0;
    var pre: []const u8 = "<r>";
    var ev = xml.feed(&p, pre, &out);
    while (ev != .need_more) {
        ck(ev != .malformed, "pre malformed");
        ev = xml.feed(&p, "", &out);
    }

    var total: u64 = 0;
    var t0 = time.highRes();
    var rep: u32 = 0;
    while (rep < 64) : (rep += 1) {
        ev = xml.feed(&p, g_chunk[0..], &out);
        total += @intCast(u64, g_chunk.len);
        while (true) {
            ck(ev != .malformed, "parse malformed");
            if (ev == .need_more) break;
            ev = xml.feed(&p, "", &out);
        }
    }
    var suf: []const u8 = "</r>";
    ev = xml.feed(&p, suf, &out);
    while (true) {
        ck(ev != .malformed, "suffix malformed");
        if (ev == .need_more) {
            ev = xml.finish(&p, &out);
        } else {
            ev = xml.feed(&p, "", &out);
        }
        if (ev == .eof) break;
    }
    var t1 = time.highRes();
    var freq = time.highResFreq();
    if (t1 > t0) {
        const lhs: u64 = total * freq;
        const rhs: u64 = @intCast(u64, 3000000) * (t1 - t0);
        ck(lhs >= rhs, "throughput >= 3 MB/s");
    } else {
        ck(freq > @intCast(u64, 0), "freq positive");
    }

    if (g_fail == 0) {
        std.io.write("xml perf ok\n");
    } else {
        std.io.write("xml perf FAIL\n");
    }
}
