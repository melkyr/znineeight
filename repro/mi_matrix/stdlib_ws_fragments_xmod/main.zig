// stdlib_ws_fragments_xmod — std_ws fragmentation, UTF-8, close and sticky state.
//
// Locally authored. Covers public fragment state frag_opcode/frag_len/frag_count
// with max 1024, continuation ordering, incremental UTF-8 validation across
// chunks and fragments (valid multibyte, invalid lead/overlong/surrogate/
// >U+10FFFF/truncated/cross-fragment), binary bypass, all valid/invalid close
// codes, close length 1, close reason UTF-8, error->close-code mapping, sticky
// terminal errors, and Closed after a valid close. Expected stdout
// `ws fragments ok\n`, rc 0.
const std = @import("std");
const ws = @import("std_ws.zig");

var g_fail: u32 = 0;

fn ck(cond: bool, what: []const u8) void {
    if (!cond) {
        g_fail += 1;
        @panic(what);
    }
}

fn eqBytes(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (a[i] != b[i]) return false;
    }
    return true;
}

var g_frame: [512]u8 = undefined;
var g_flen: usize = 0;

fn resetFrame() void {
    g_flen = 0;
}

fn putByte(b: u8) void {
    g_frame[g_flen] = b;
    g_flen += 1;
}

fn putSlice(s: []const u8) void {
    var i: usize = 0;
    while (i < s.len) : (i += 1) putByte(s[i]);
}

fn buildFrame(opcode: u8, fin: bool, payload: []const u8) void {
    resetFrame();
    var b0: u8 = opcode & 15;
    if (fin) b0 = b0 | 128;
    putByte(b0);
    var n: usize = payload.len;
    if (n <= 125) {
        putByte(@intCast(u8, n));
    } else if (n <= 65535) {
        putByte(126);
        putByte(@intCast(u8, n >> 8));
        putByte(@intCast(u8, n & 255));
    } else {
        @panic("fixture frame too large");
    }
    putSlice(payload);
}

const SinkState = struct {
    payload: [2048]u8,
    plen: usize,
    total: u64,
    payload_calls: u32,
    finals: u32,
    end_calls: u32,
    last_end_opcode: u8,
    ctrl_calls: u32,
    last_ctrl_opcode: u8,
    ctrl: [128]u8,
    clen: usize,
};

var g_sink: SinkState = undefined;

fn resetSink() void {
    g_sink.plen = 0;
    g_sink.total = 0;
    g_sink.payload_calls = 0;
    g_sink.finals = 0;
    g_sink.end_calls = 0;
    g_sink.last_end_opcode = 0;
    g_sink.ctrl_calls = 0;
    g_sink.last_ctrl_opcode = 0;
    g_sink.clen = 0;
}

fn onPayload(ctx: *void, data: []const u8, final: bool) ws.WsError!void {
    var st: *SinkState = @ptrCast(*SinkState, ctx);
    st.payload_calls += 1;
    st.total += @intCast(u64, data.len);
    var i: usize = 0;
    while (i < data.len and st.plen < st.payload.len) : (i += 1) {
        st.payload[st.plen] = data[i];
        st.plen += 1;
    }
    if (final) st.finals += 1;
    return;
}

fn onControl(ctx: *void, opcode: u8, data: []const u8) ws.WsError!void {
    var st: *SinkState = @ptrCast(*SinkState, ctx);
    st.ctrl_calls += 1;
    st.last_ctrl_opcode = opcode;
    st.clen = 0;
    var i: usize = 0;
    while (i < data.len and st.clen < st.ctrl.len) : (i += 1) {
        st.ctrl[st.clen] = data[i];
        st.clen += 1;
    }
    return;
}

fn onEnd(ctx: *void, opcode: u8) ws.WsError!void {
    var st: *SinkState = @ptrCast(*SinkState, ctx);
    st.end_calls += 1;
    st.last_end_opcode = opcode;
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

fn feedOk(p: *ws.WsParser, bytes: []const u8, sink: *ws.FrameSink) void {
    ws.feed(p, bytes, sink) catch @panic("feed failed");
}

pub fn main() void {
    var sink = mkSink();

    // Fragment state progression and callbacks.
    resetSink();
    var p = ws.parseInit(true);
    buildFrame(1, false, "Hel");
    feedOk(&p, g_frame[0..g_flen], &sink);
    ck(p.frag_opcode == 1, "frag opcode 1");
    ck(p.frag_len == 3, "frag len 3");
    ck(p.frag_count == 1, "frag count 1");
    ck(g_sink.payload_calls == 1 and g_sink.finals == 0, "frag first callbacks");
    ck(g_sink.end_calls == 1 and g_sink.last_end_opcode == 1, "frag first end");

    buildFrame(0, false, "lo");
    feedOk(&p, g_frame[0..g_flen], &sink);
    ck(p.frag_opcode == 1, "frag opcode stays 1");
    ck(p.frag_len == 5, "frag len 5");
    ck(p.frag_count == 2, "frag count 2");
    ck(g_sink.end_calls == 2 and g_sink.last_end_opcode == 0, "frag second end opcode 0");

    buildFrame(0, true, "!");
    feedOk(&p, g_frame[0..g_flen], &sink);
    ck(p.frag_opcode == 0, "frag opcode reset");
    ck(p.frag_len == 0, "frag len reset");
    ck(p.frag_count == 0, "frag count reset");
    ck(g_sink.total == 6, "frag total bytes");
    ck(eqBytes(g_sink.payload[0..g_sink.plen], "Hello!"), "frag reassembled");
    ck(g_sink.finals == 1, "frag final once");
    ck(g_sink.end_calls == 3 and g_sink.last_end_opcode == 0, "frag final end");

    // Continuation without start.
    resetSink();
    p = ws.parseInit(true);
    buildFrame(0, true, "x");
    feedExpectErr(&p, g_frame[0..g_flen], &sink, 3);

    // New data frame while fragment active.
    resetSink();
    p = ws.parseInit(true);
    buildFrame(1, false, "a");
    feedOk(&p, g_frame[0..g_flen], &sink);
    buildFrame(2, true, "b");
    feedExpectErr(&p, g_frame[0..g_flen], &sink, 3);

    // Binary fragmentation valid, and binary invalid UTF-8 bytes pass through.
    resetSink();
    p = ws.parseInit(true);
    buildFrame(2, false, "\xFF\xFE");
    feedOk(&p, g_frame[0..g_flen], &sink);
    ck(p.frag_opcode == 2, "binary frag opcode");
    buildFrame(0, true, "\x80\x81");
    feedOk(&p, g_frame[0..g_flen], &sink);
    ck(g_sink.total == 4, "binary total");
    ck(g_sink.finals == 1, "binary final");
    ck(g_sink.payload[0] == 0xFF and g_sink.payload[3] == 0x81, "binary bytes preserved");

    // Max fragments: 1024 frames allowed (initial + 1023 continuations).
    resetSink();
    p = ws.parseInit(true);
    buildFrame(1, false, "a");
    feedOk(&p, g_frame[0..g_flen], &sink);
    var k: u16 = 1;
    while (k < 1023) : (k += 1) {
        buildFrame(0, false, "a");
        feedOk(&p, g_frame[0..g_flen], &sink);
    }
    ck(p.frag_count == 1023, "frag count 1023");
    buildFrame(0, true, "a");
    feedOk(&p, g_frame[0..g_flen], &sink);
    ck(p.frag_count == 0, "frag 1024 completed");
    ck(g_sink.total == 1024, "frag 1024 payload total");
    ck(g_sink.finals == 1, "frag 1024 final");

    // 1025th fragment rejected.
    resetSink();
    p = ws.parseInit(true);
    buildFrame(1, false, "a");
    feedOk(&p, g_frame[0..g_flen], &sink);
    k = 1;
    while (k < 1024) : (k += 1) {
        buildFrame(0, false, "a");
        feedOk(&p, g_frame[0..g_flen], &sink);
    }
    ck(p.frag_count == 1024, "frag count 1024 nonfinal");
    buildFrame(0, true, "a");
    feedExpectErr(&p, g_frame[0..g_flen], &sink, 3);

    // UTF-8 valid across feed chunks and fragments.
    resetSink();
    p = ws.parseInit(true);
    buildFrame(1, true, "\xC3\xA9\xE2\x82\xAC");
    feedOk(&p, g_frame[0..5], &sink);
    feedOk(&p, g_frame[5..g_flen], &sink);
    ck(g_sink.total == 5, "utf8 chunked total");
    ck(g_sink.finals == 1, "utf8 chunked final");

    resetSink();
    p = ws.parseInit(true);
    buildFrame(1, false, "\xC3");
    feedOk(&p, g_frame[0..g_flen], &sink);
    buildFrame(0, true, "\xA9");
    feedOk(&p, g_frame[0..g_flen], &sink);
    ck(g_sink.total == 2, "utf8 split fragments total");
    ck(g_sink.finals == 1, "utf8 split fragments final");

    // UTF-8 failure classes.
    var bad_utf = [5][]const u8{ "\xFF", "\xC0\x80", "\xED\xA0\x80", "\xF4\x90\x80\x80", "\xC3" };
    var ui: usize = 0;
    while (ui < bad_utf.len) : (ui += 1) {
        resetSink();
        p = ws.parseInit(true);
        buildFrame(1, true, bad_utf[ui]);
        feedExpectErr(&p, g_frame[0..g_flen], &sink, 5);
        // Sticky same error on further input.
        feedExpectErr(&p, g_frame[0..g_flen], &sink, 5);
    }

    // Incomplete codepoint at end of final frame -> Utf8Error, but okay across
    // non-final fragment.
    resetSink();
    p = ws.parseInit(true);
    buildFrame(1, false, "\xC3");
    feedOk(&p, g_frame[0..g_flen], &sink);
    buildFrame(0, true, "");
    feedExpectErr(&p, g_frame[0..g_flen], &sink, 5);

    // Cross-fragment invalid continuation.
    resetSink();
    p = ws.parseInit(true);
    buildFrame(1, false, "\xC3");
    feedOk(&p, g_frame[0..g_flen], &sink);
    buildFrame(0, true, "\x28");
    feedExpectErr(&p, g_frame[0..g_flen], &sink, 5);

    // Close codes in parser: all valid, invalid, len 1, reason UTF8.
    var good_codes = [12]u16{ 1000, 1001, 1002, 1003, 1007, 1008, 1009, 1010, 1011, 3000, 4000, 4999 };
    var ci: usize = 0;
    while (ci < good_codes.len) : (ci += 1) {
        var cg: [2]u8 = undefined;
        cg[0] = @intCast(u8, good_codes[ci] >> 8);
        cg[1] = @intCast(u8, good_codes[ci] & 255);
        resetSink();
        p = ws.parseInit(true);
        buildFrame(8, true, cg[0..]);
        feedOk(&p, g_frame[0..g_flen], &sink);
        ck(g_sink.ctrl_calls == 1 and g_sink.last_ctrl_opcode == 8, "valid close code event");
        feedExpectErr(&p, g_frame[0..g_flen], &sink, 8);
    }

    var bad_codes = [9]u16{ 0, 999, 1004, 1005, 1006, 1012, 1015, 2999, 5000 };
    ci = 0;
    while (ci < bad_codes.len) : (ci += 1) {
        var cb: [2]u8 = undefined;
        cb[0] = @intCast(u8, bad_codes[ci] >> 8);
        cb[1] = @intCast(u8, bad_codes[ci] & 255);
        resetSink();
        p = ws.parseInit(true);
        buildFrame(8, true, cb[0..]);
        feedExpectErr(&p, g_frame[0..g_flen], &sink, 3);
    }

    resetSink();
    p = ws.parseInit(true);
    buildFrame(8, true, "\x03");
    feedExpectErr(&p, g_frame[0..g_flen], &sink, 3);

    resetSink();
    p = ws.parseInit(true);
    buildFrame(8, true, "\x03\xE8\xC3\x28");
    feedExpectErr(&p, g_frame[0..g_flen], &sink, 5);

    resetSink();
    p = ws.parseInit(true);
    buildFrame(8, true, "\x03\xE8ok");
    feedOk(&p, g_frame[0..g_flen], &sink);
    ck(g_sink.ctrl_calls == 1 and g_sink.clen == 4, "close reason valid");
    ck(g_sink.ctrl[2] == 'o' and g_sink.ctrl[3] == 'k', "close reason bytes");

    // Error -> close code mapping helper.
    ck(ws.errorCloseCode(error.ProtocolError) == 1002, "map protocol 1002");
    ck(ws.errorCloseCode(error.Utf8Error) == 1007, "map utf8 1007");
    ck(ws.errorCloseCode(error.TooLarge) == 1009, "map too large 1009");

    if (g_fail == 0) {
        std.io.write("ws fragments ok\n");
    } else {
        std.io.write("ws fragments FAIL\n");
    }
}
