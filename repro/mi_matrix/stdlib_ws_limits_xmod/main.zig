// stdlib_ws_limits_xmod — std_ws aggregate message cap and fixed-state limits.
//
// Locally authored. Streams payload bytes without storing a full message:
// exactly 1_048_576 aggregate bytes are accepted for single and fragmented
// messages; 1_048_577 is TooLarge at the header (no payload consumed); 64-bit
// length MSB set is ProtocolError; huge declared lengths are TooLarge; parser
// fixed state is <=64 KiB; errors are sticky. Expected stdout `ws limits ok\n`,
// rc 0.
const std = @import("std");
const ws = @import("std_ws.zig");

var g_fail: u32 = 0;

fn ck(cond: bool, what: []const u8) void {
    if (!cond) {
        g_fail += 1;
        @panic(what);
    }
}

const SinkState = struct {
    total: u64,
    payload_calls: u32,
    end_calls: u32,
    finals: u32,
};

var g_sink: SinkState = undefined;
var g_chunk: [16384]u8 = undefined;
var g_hdr: [16]u8 = undefined;
var g_hlen: usize = 0;

fn resetSink() void {
    g_sink.total = 0;
    g_sink.payload_calls = 0;
    g_sink.end_calls = 0;
    g_sink.finals = 0;
}

fn onPayload(ctx: *void, data: []const u8, final: bool) ws.WsError!void {
    var st: *SinkState = @ptrCast(*SinkState, ctx);
    st.total += @intCast(u64, data.len);
    st.payload_calls += 1;
    if (final) st.finals += 1;
    return;
}

fn onControl(ctx: *void, opcode: u8, data: []const u8) ws.WsError!void {
    _ = ctx;
    _ = opcode;
    _ = data;
    return;
}

fn onEnd(ctx: *void, opcode: u8) ws.WsError!void {
    _ = opcode;
    var st: *SinkState = @ptrCast(*SinkState, ctx);
    st.end_calls += 1;
    return;
}

fn mkSink() ws.FrameSink {
    return ws.FrameSink{
        .ctx = @ptrCast(*void, &g_sink),
        .payload_fn = onPayload,
        .control_fn = onControl,
        .end_frame_fn = onEnd,
    };
}

fn errId(e: ws.WsError) u8 {
    if (e == error.OutOfMemory) return 1;
    if (e == error.Malformed) return 2;
    if (e == error.ProtocolError) return 3;
    if (e == error.BadAccept) return 4;
    if (e == error.Utf8Error) return 5;
    if (e == error.TooLarge) return 6;
    if (e == error.OutputTooSmall) return 7;
    return 8;
}

fn feedExpectErr(p: *ws.WsParser, bytes: []const u8, sink: *ws.FrameSink, want: u8) void {
    var got: u8 = 0;
    ws.feed(p, bytes, sink) catch |e| {
        got = errId(e);
    };
    ck(got == want, "unexpected feed error tag");
}

fn buildHeader(opcode: u8, fin: bool, len: u64) void {
    g_hlen = 0;
    var b0: u8 = opcode & 15;
    if (fin) b0 = b0 | 128;
    g_hdr[g_hlen] = b0;
    g_hlen += 1;
    if (len <= 125) {
        g_hdr[g_hlen] = @intCast(u8, len);
        g_hlen += 1;
    } else if (len <= 65535) {
        g_hdr[g_hlen] = 126;
        g_hlen += 1;
        g_hdr[g_hlen] = @intCast(u8, len >> 8);
        g_hlen += 1;
        g_hdr[g_hlen] = @intCast(u8, len & 255);
        g_hlen += 1;
    } else {
        g_hdr[g_hlen] = 127;
        g_hlen += 1;
        var sh: u32 = 56;
        var i: u32 = 0;
        while (i < 8) : (i += 1) {
            g_hdr[g_hlen] = @intCast(u8, (len >> sh) & 255);
            g_hlen += 1;
            if (sh >= 8) sh -= 8;
        }
    }
}

fn feedZeros(p: *ws.WsParser, sink: *ws.FrameSink, n: u64) void {
    var rem: u64 = n;
    while (rem > 0) {
        var take: usize = g_chunk.len;
        if (rem < @intCast(u64, take)) take = @intCast(usize, rem);
        ws.feed(p, g_chunk[0..take], sink) catch @panic("feed zeros failed");
        rem -= @intCast(u64, take);
    }
}

pub fn main() void {
    ck(@sizeOf(ws.WsParser) <= 65536, "parser state <=64 KiB");
    var i: usize = 0;
    while (i < g_chunk.len) : (i += 1) g_chunk[i] = 0;
    var sink = mkSink();

    // Exact 1_048_576 single frame accepted; streaming no full-message buffer.
    resetSink();
    var p = ws.parseInit(true);
    buildHeader(2, true, 1048576);
    ws.feed(&p, g_hdr[0..g_hlen], &sink) catch @panic("cap header exact");
    feedZeros(&p, &sink, 1048576);
    ck(g_sink.total == 1048576, "cap exact total");
    ck(g_sink.end_calls == 1 and g_sink.finals == 1, "cap exact end");

    // 1_048_577 single frame -> TooLarge immediately at header, sticky.
    resetSink();
    p = ws.parseInit(true);
    buildHeader(2, true, 1048577);
    feedExpectErr(&p, g_hdr[0..g_hlen], &sink, 6);
    buildHeader(2, true, 1);
    feedExpectErr(&p, g_hdr[0..g_hlen], &sink, 6);
    ck(ws.errorCloseCode(error.TooLarge) == 1009, "TooLarge close 1009");

    // Fragmented aggregate exactly at cap accepted.
    resetSink();
    p = ws.parseInit(true);
    buildHeader(2, false, 600000);
    ws.feed(&p, g_hdr[0..g_hlen], &sink) catch @panic("agg header1");
    feedZeros(&p, &sink, 600000);
    ck(p.frag_len == 600000, "agg frag len1");
    buildHeader(0, true, 448576);
    ws.feed(&p, g_hdr[0..g_hlen], &sink) catch @panic("agg header2");
    feedZeros(&p, &sink, 448576);
    ck(g_sink.total == 1048576, "agg exact total");
    ck(g_sink.end_calls == 2 and g_sink.finals == 1, "agg exact final");
    ck(p.frag_len == 0 and p.frag_opcode == 0 and p.frag_count == 0, "agg state reset");

    // Fragmented aggregate one over -> TooLarge at second header before payload.
    resetSink();
    p = ws.parseInit(true);
    buildHeader(2, false, 600000);
    ws.feed(&p, g_hdr[0..g_hlen], &sink) catch @panic("agg over header1");
    feedZeros(&p, &sink, 600000);
    buildHeader(0, true, 448577);
    feedExpectErr(&p, g_hdr[0..g_hlen], &sink, 6);
    feedExpectErr(&p, g_hdr[0..g_hlen], &sink, 6);

    // Huge declared lengths fail TooLarge, not overflow; MSB set is ProtocolError.
    resetSink();
    p = ws.parseInit(true);
    buildHeader(2, true, 1099511627776);
    feedExpectErr(&p, g_hdr[0..g_hlen], &sink, 6);

    resetSink();
    p = ws.parseInit(true);
    buildHeader(2, true, 9223372036854775808);
    feedExpectErr(&p, g_hdr[0..g_hlen], &sink, 3);

    // Data frame header at exact cap with header only does not error; only >cap.
    resetSink();
    p = ws.parseInit(true);
    buildHeader(2, true, 1048576);
    ws.feed(&p, g_hdr[0..g_hlen], &sink) catch @panic("exact header alone");
    ck(p.frag_len == 1048576, "exact frag_len at header");
    ck(g_sink.total == 0, "header alone no payload bytes");

    if (g_fail == 0) {
        std.io.write("ws limits ok\n");
    } else {
        std.io.write("ws limits FAIL\n");
    }
}
