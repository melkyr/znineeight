// stdlib_ws_frames_xmod — std_ws frame codec, parser rules, controls, close.
//
// Locally authored. Covers RFC 6455 masking example, encodeClientFrame length
// forms 0/1/125/126/127 and OutputTooSmall/filled, fresh caller-supplied masks,
// align-safe maskPayload at offsets 0..3, split-at-every-offset parsing for
// client/server sides, RSV/invalid opcode/minimal-length errors, client mask
// requirement both directions, control <=125/unfragmented/interleaved, ping and
// pong identical payload, close helper codes/reason truncation/UTF-8, close
// parser validation, closed terminal, and @sizeOf(WsParser) <= 64 KiB.
// Expected stdout `ws frames ok\n`, rc 0.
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

var g_frame: [70000]u8 = undefined;
var g_flen: usize = 0;
var g_in: [65536]u8 = undefined;
var g_out: [70000]u8 = undefined;

fn resetFrame() void {
    g_flen = 0;
}

fn putByte(b: u8) void {
    g_frame[g_flen] = b;
    g_flen += 1;
}

fn putSlice(s: []const u8) void {
    var i: usize = 0;
    while (i < s.len) : (i += 1) {
        putByte(s[i]);
    }
}

fn putU16BE(v0: u16) void {
    var v: u16 = v0;
    putByte(@intCast(u8, v >> 8));
    putByte(@intCast(u8, v & 0xFF));
}

fn putU64BE(v0: u64) void {
    var v: u64 = v0;
    putByte(@intCast(u8, (v >> 56) & 255));
    putByte(@intCast(u8, (v >> 48) & 255));
    putByte(@intCast(u8, (v >> 40) & 255));
    putByte(@intCast(u8, (v >> 32) & 255));
    putByte(@intCast(u8, (v >> 24) & 255));
    putByte(@intCast(u8, (v >> 16) & 255));
    putByte(@intCast(u8, (v >> 8) & 255));
    putByte(@intCast(u8, v & 255));
}

fn buildServerFrame(opcode: u8, fin: bool, payload: []const u8) void {
    resetFrame();
    var b0: u8 = opcode & 15;
    if (fin) b0 = b0 | 128;
    putByte(b0);
    var n: usize = payload.len;
    if (n <= 125) {
        putByte(@intCast(u8, n));
    } else if (n <= 65535) {
        putByte(126);
        putU16BE(@intCast(u16, n));
    } else {
        putByte(127);
        putU64BE(@intCast(u64, n));
    }
    putSlice(payload);
}

fn buildServerHeader(opcode: u8, fin: bool, len7: u8, ext2: u16, ext8: u64, extra_bits: u8) void {
    resetFrame();
    var b0: u8 = opcode & 15;
    if (fin) b0 = b0 | 128;
    b0 = b0 | extra_bits;
    putByte(b0);
    putByte(len7);
    if (len7 == 126) putU16BE(ext2);
    if (len7 == 127) putU64BE(ext8);
}

const SinkState = struct {
    payload: [1024]u8,
    plen: usize,
    total: u64,
    payload_calls: u32,
    finals: u32,
    last_final: bool,
    end_calls: u32,
    last_end_opcode: u8,
    ctrl_calls: u32,
    last_ctrl_opcode: u8,
    ctrl: [256]u8,
    clen: usize,
    ev: [256]u8,
    nev: usize,
};

var g_sink: SinkState = undefined;

fn resetSink() void {
    g_sink.plen = 0;
    g_sink.total = 0;
    g_sink.payload_calls = 0;
    g_sink.finals = 0;
    g_sink.last_final = false;
    g_sink.end_calls = 0;
    g_sink.last_end_opcode = 0;
    g_sink.ctrl_calls = 0;
    g_sink.last_ctrl_opcode = 0;
    g_sink.clen = 0;
    g_sink.nev = 0;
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
    st.last_final = final;
    if (final) st.finals += 1;
    if (st.nev < st.ev.len) {
        st.ev[st.nev] = 1;
        st.nev += 1;
    }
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
    if (st.nev < st.ev.len) {
        st.ev[st.nev] = 2;
        st.nev += 1;
    }
    return;
}

fn onEnd(ctx: *void, opcode: u8) ws.WsError!void {
    var st: *SinkState = @ptrCast(*SinkState, ctx);
    st.end_calls += 1;
    st.last_end_opcode = opcode;
    if (st.nev < st.ev.len) {
        st.ev[st.nev] = 3;
        st.nev += 1;
    }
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

fn parseSplitAll(frame: []const u8, client_side: bool, want_payload: []const u8) void {
    var split: usize = 0;
    while (split <= frame.len) : (split += 1) {
        resetSink();
        var p = ws.parseInit(client_side);
        var sink = mkSink();
        if (split > 0) ws.feed(&p, frame[0..split], &sink) catch @panic("split feed1");
        if (split < frame.len) ws.feed(&p, frame[split..], &sink) catch @panic("split feed2");
        ck(g_sink.total == @intCast(u64, want_payload.len), "split total");
        ck(eqBytes(g_sink.payload[0..g_sink.plen], want_payload), "split payload");
    }
}

pub fn main() void {
    ck(@sizeOf(ws.WsParser) <= 65536, "parser state <=64 KiB");

    // RFC 6455 §5.7 masking example.
    var rfc_out: [32]u8 = undefined;
    var filled: usize = 0;
    var rfc_mask = [4]u8{ 0x37, 0xFA, 0x21, 0x3D };
    ws.encodeClientFrame(rfc_out[0..], 1, true, "Hello", rfc_mask, &filled) catch @panic("rfc encode");
    var rfc_want = [11]u8{ 0x81, 0x85, 0x37, 0xFA, 0x21, 0x3D, 0x7F, 0x9F, 0x4D, 0x51, 0x58 };
    ck(filled == 11, "rfc filled");
    ck(eqBytes(rfc_out[0..filled], rfc_want[0..]), "rfc masked bytes");

    // OutputTooSmall leaves filled == 0 and writes no partial success.
    var short_out: [10]u8 = undefined;
    filled = 99;
    var got_short: bool = false;
    ws.encodeClientFrame(short_out[0..], 1, true, "Hello", rfc_mask, &filled) catch |e| {
        ck(e == error.OutputTooSmall, "encode OutputTooSmall");
        got_short = true;
    };
    ck(got_short, "encode short reported");
    ck(filled == 0, "encode short filled reset");

    // encode lengths 0/1/125/126/65535/65536; fill payload pattern.
    var i: usize = 0;
    while (i < g_in.len) : (i += 1) g_in[i] = @intCast(u8, (i * 7 + 3) & 255);
    var enc_mask = [4]u8{ 1, 2, 3, 4 };
    var lens = [6]usize{ 0, 1, 125, 126, 65535, 65536 };
    var li: usize = 0;
    while (li < lens.len) : (li += 1) {
        resetSink();
        const n = lens[li];
        filled = 0;
        ws.encodeClientFrame(g_out[0..], 2, true, g_in[0..n], enc_mask, &filled) catch @panic("len encode");
        var hdr: usize = 2;
        if (n >= 126 and n <= 65535) hdr = 4;
        if (n > 65535) hdr = 10;
        ck(filled == hdr + 4 + n, "len filled");
        ck((g_out[0] & 0x80) != 0, "fin bit");
        ck((g_out[0] & 15) == 2, "binary opcode");
        ck((g_out[1] & 128) != 0, "mask bit set");
        if (n <= 125) {
            ck((g_out[1] & 127) == @intCast(u8, n), "7-bit len");
        } else if (n <= 65535) {
            ck((g_out[1] & 127) == 126, "126 marker");
            ck(g_out[2] == @intCast(u8, n >> 8), "126 hi");
            ck(g_out[3] == @intCast(u8, n & 255), "126 lo");
        } else {
            ck((g_out[1] & 127) == 127, "127 marker");
            var k: usize = 0;
            while (k < 8) : (k += 1) {
                var wantb: u8 = 0;
                if (k == 5) wantb = 1;
                ck(g_out[2 + k] == wantb, "127 be bytes");
            }
        }
        // Round-trip through server-side parser (expects masked client frames).
        var p = ws.parseInit(false);
        var sink = mkSink();
        ws.feed(&p, g_out[0..filled], &sink) catch @panic("len parse masked");
        ck(g_sink.total == @intCast(u64, n), "len parse total");
        ck(g_sink.payload_calls >= 1, "len parse payload called");
        ck(g_sink.end_calls == 1, "len parse end");
    }

    // Fresh caller-supplied mask per frame: identical payload, distinct masks.
    var f1: [32]u8 = undefined;
    var f2: [32]u8 = undefined;
    var fl1: usize = 0;
    var fl2: usize = 0;
    var m1 = [4]u8{ 0x11, 0x22, 0x33, 0x44 };
    var m2 = [4]u8{ 0x55, 0x66, 0x77, 0x88 };
    ws.encodeClientFrame(f1[0..], 1, true, "same", m1, &fl1) catch @panic("mask1");
    ws.encodeClientFrame(f2[0..], 1, true, "same", m2, &fl2) catch @panic("mask2");
    ck(fl1 == fl2, "fresh mask len");
    ck(!eqBytes(f1[0..fl1], f2[0..fl2]), "fresh mask differs");
    ck(f1[2] == 0x11 and f2[2] == 0x55, "fresh mask header keys");
    // Both parse back to identical payload.
    resetSink();
    var pm = ws.parseInit(false);
    var sinkm = mkSink();
    ws.feed(&pm, f1[0..fl1], &sinkm) catch @panic("mask1 parse");
    ck(eqBytes(g_sink.payload[0..g_sink.plen], "same"), "mask1 payload");
    resetSink();
    pm = ws.parseInit(false);
    ws.feed(&pm, f2[0..fl2], &sinkm) catch @panic("mask2 parse");
    ck(eqBytes(g_sink.payload[0..g_sink.plen], "same"), "mask2 payload");

    // maskPayload align-safe at every pointer alignment and length; XOR is involutive.
    var mbuf: [64]u8 = undefined;
    var off: usize = 0;
    while (off < 4) : (off += 1) {
        var len: usize = 0;
        while (len < 21) : (len += 1) {
            var j: usize = 0;
            while (j < mbuf.len) : (j += 1) mbuf[j] = @intCast(u8, (j * 13 + 5) & 255);
            var before: [64]u8 = undefined;
            j = 0;
            while (j < mbuf.len) : (j += 1) before[j] = mbuf[j];
            var mm = [4]u8{ 0xA1, 0xB2, 0xC3, 0xD4 };
            ws.maskPayload(mbuf[off .. off + len], mm);
            j = 0;
            while (j < len) : (j += 1) {
                ck(mbuf[off + j] == (before[off + j] ^ mm[j & 3]), "mask scalar expected");
            }
            ws.maskPayload(mbuf[off .. off + len], mm);
            j = 0;
            while (j < len) : (j += 1) {
                ck(mbuf[off + j] == before[off + j], "mask involution");
            }
        }
    }

    // Split-offset parsing for unmasked server frames (client_side = true).
    buildServerFrame(1, true, "Hello");
    var sframe_len = g_flen;
    var sframe_copy: [32]u8 = undefined;
    var ci: usize = 0;
    while (ci < sframe_len) : (ci += 1) sframe_copy[ci] = g_frame[ci];
    parseSplitAll(sframe_copy[0..sframe_len], true, "Hello");
    ck(g_sink.end_calls == 1 and g_sink.last_end_opcode == 1, "split end");

    // Length 126 frame split every offset (133 bytes total).
    var pay126: [126]u8 = undefined;
    i = 0;
    while (i < 126) : (i += 1) pay126[i] = @intCast(u8, i);
    buildServerFrame(2, true, pay126[0..]);
    var f126: [200]u8 = undefined;
    var n126 = g_flen;
    i = 0;
    while (i < n126) : (i += 1) f126[i] = g_frame[i];
    parseSplitAll(f126[0..n126], true, pay126[0..]);

    // Length 127 frame (65536 bytes): parse in one feed and a few split points.
    var pay65536: [65536]u8 = undefined;
    i = 0;
    while (i < 65536) : (i += 1) pay65536[i] = @intCast(u8, (i * 3) & 255);
    buildServerFrame(2, true, pay65536[0..]);
    var f127: [65560]u8 = undefined;
    var n127 = g_flen;
    i = 0;
    while (i < n127) : (i += 1) f127[i] = g_frame[i];
    resetSink();
    var p127 = ws.parseInit(true);
    var sink127 = mkSink();
    ws.feed(&p127, f127[0..n127], &sink127) catch @panic("127 parse");
    ck(g_sink.total == 65536, "127 total");
    ck(g_sink.end_calls == 1, "127 end");
    var splits = [3]usize{ 1, 10, 32768 };
    var si: usize = 0;
    while (si < splits.len) : (si += 1) {
        resetSink();
        p127 = ws.parseInit(true);
        const sp = splits[si];
        ws.feed(&p127, f127[0..sp], &sink127) catch @panic("127 split1");
        ws.feed(&p127, f127[sp..n127], &sink127) catch @panic("127 split2");
        ck(g_sink.total == 65536, "127 split total");
    }

    // Server-side parser expects masked client frames; encode split all offsets.
    var cf: [32]u8 = undefined;
    var cfl: usize = 0;
    ws.encodeClientFrame(cf[0..], 1, true, "Hi!", m1, &cfl) catch @panic("encode client");
    parseSplitAll(cf[0..cfl], false, "Hi!");

    // Client mask requirement both directions.
    buildServerFrame(1, true, "x");
    var xbuf: [16]u8 = undefined;
    var xlen = g_flen;
    i = 0;
    while (i < xlen) : (i += 1) xbuf[i] = g_frame[i];
    resetSink();
    var pc = ws.parseInit(false);
    var sink = mkSink();
    feedExpectErr(&pc, xbuf[0..xlen], &sink, 3); // server rejects unmasked client frame
    resetSink();
    pc = ws.parseInit(true);
    feedExpectErr(&pc, cf[0..cfl], &sink, 3); // client rejects masked server frame

    // RSV bits all rejected (including RSV1 permessage-deflate).
    var rsv_bits = [3]u8{ 0x40, 0x20, 0x10 };
    var ri: usize = 0;
    while (ri < 3) : (ri += 1) {
        buildServerHeader(1, true, 0, 0, 0, rsv_bits[ri]);
        resetSink();
        pc = ws.parseInit(true);
        feedExpectErr(&pc, g_frame[0..g_flen], &sink, 3);
    }

    // Invalid opcodes 3..7 and B..F rejected.
    var bad_ops = [10]u8{ 3, 4, 5, 6, 7, 11, 12, 13, 14, 15 };
    var bi: usize = 0;
    while (bi < bad_ops.len) : (bi += 1) {
        buildServerHeader(bad_ops[bi], true, 0, 0, 0, 0);
        resetSink();
        pc = ws.parseInit(true);
        feedExpectErr(&pc, g_frame[0..g_flen], &sink, 3);
    }

    // Length encoding errors: non-minimal 126/127, 127 MSB set.
    buildServerHeader(1, true, 126, 5, 0, 0); // len 5 must use 7-bit
    resetSink();
    pc = ws.parseInit(true);
    feedExpectErr(&pc, g_frame[0..g_flen], &sink, 3);
    buildServerHeader(1, true, 127, 0, 126, 0); // <=65535 must use 126
    resetSink();
    pc = ws.parseInit(true);
    feedExpectErr(&pc, g_frame[0..g_flen], &sink, 3);
    buildServerHeader(1, true, 127, 0, 0x8000000000000000, 0);
    resetSink();
    pc = ws.parseInit(true);
    feedExpectErr(&pc, g_frame[0..g_flen], &sink, 3);

    // Control frames: >125, fragmented, invalid close length 1.
    buildServerHeader(9, true, 126, 126, 0, 0);
    resetSink();
    pc = ws.parseInit(true);
    feedExpectErr(&pc, g_frame[0..g_flen], &sink, 3);
    buildServerHeader(9, false, 0, 0, 0, 0);
    resetSink();
    pc = ws.parseInit(true);
    feedExpectErr(&pc, g_frame[0..g_flen], &sink, 3);
    buildServerHeader(10, false, 0, 0, 0, 0);
    resetSink();
    pc = ws.parseInit(true);
    feedExpectErr(&pc, g_frame[0..g_flen], &sink, 3);
    buildServerHeader(8, false, 0, 0, 0, 0);
    resetSink();
    pc = ws.parseInit(true);
    feedExpectErr(&pc, g_frame[0..g_flen], &sink, 3);

    // Ping parsed, pongFrame identical payload; helper limits.
    buildServerFrame(9, true, "ping-body");
    resetSink();
    pc = ws.parseInit(true);
    ws.feed(&pc, g_frame[0..g_flen], &sink) catch @panic("ping parse");
    ck(g_sink.ctrl_calls == 1, "ping control calls");
    ck(g_sink.last_ctrl_opcode == 9, "ping opcode");
    ck(eqBytes(g_sink.ctrl[0..g_sink.clen], "ping-body"), "ping payload");
    var pong_out: [64]u8 = undefined;
    const pong_n = ws.pongFrame("ping-body", pong_out[0..]) catch @panic("pong frame");
    ck(pong_n == 11, "pong len");
    ck(pong_out[0] == 0x8A, "pong hdr opcode");
    ck(pong_out[1] == 9, "pong len byte");
    ck(eqBytes(pong_out[2..pong_n], "ping-body"), "pong identical payload");
    var pong_long_ok: bool = false;
    var pong_long: [200]u8 = undefined;
    _ = ws.pongFrame(pong_long[0..126], pong_long[0..]) catch |e| {
        ck(e == error.ProtocolError, "pong >125 ProtocolError");
        pong_long_ok = true;
    };
    ck(pong_long_ok, "pong >125 rejected");
    var pong_small_ok: bool = false;
    _ = ws.pongFrame("ping-body", pong_out[0..10]) catch |e| {
        ck(e == error.OutputTooSmall, "pong OutputTooSmall");
        pong_small_ok = true;
    };
    ck(pong_small_ok, "pong small rejected");

    // Interleaved control within fragmented text message.
    resetSink();
    pc = ws.parseInit(true);
    buildServerFrame(1, false, "Hel");
    ws.feed(&pc, g_frame[0..g_flen], &sink) catch @panic("frag1");
    buildServerFrame(9, true, "p");
    ws.feed(&pc, g_frame[0..g_flen], &sink) catch @panic("frag ping");
    buildServerFrame(10, true, "p");
    ws.feed(&pc, g_frame[0..g_flen], &sink) catch @panic("frag pong");
    buildServerFrame(0, true, "lo");
    ws.feed(&pc, g_frame[0..g_flen], &sink) catch @panic("frag2");
    ck(g_sink.total == 5, "interleave total");
    ck(eqBytes(g_sink.payload[0..g_sink.plen], "Hello"), "interleave bytes");
    ck(g_sink.ctrl_calls == 2, "interleave controls");
    ck(g_sink.last_ctrl_opcode == 10, "interleave last control pong");
    ck(eqBytes(g_sink.ctrl[0..g_sink.clen], "p"), "interleave control payload");
    ck(g_sink.end_calls == 2, "interleave end frames");
    ck(g_sink.finals == 1, "interleave finals");

    // Close helper: codes, truncation to 123, UTF-8 boundary, validation.
    var close_out: [300]u8 = undefined;
    const cn = ws.closeFrame(1000, "bye", close_out[0..]) catch @panic("closeFrame");
    ck(cn == 7, "close len");
    ck(close_out[0] == 0x88, "close opcode");
    ck(close_out[1] == 5, "close payload len5");
    ck(close_out[2] == 0x03 and close_out[3] == 0xE8, "close code 1000 be");
    ck(eqBytes(close_out[4..cn], "bye"), "close reason");

    var long_reason: [200]u8 = undefined;
    i = 0;
    while (i < long_reason.len) : (i += 1) long_reason[i] = 'a';
    const cn2 = ws.closeFrame(4000, long_reason[0..], close_out[0..]) catch @panic("close trunc");
    ck(cn2 == 127, "close truncate total len"); // 2 hdr + 2 code + 123 reason
    ck(close_out[1] == 125, "close truncate payload 125");
    ck(close_out[2] == 0x0F and close_out[3] == 0xA0, "close code 4000 be");
    ck(close_out[126] == 'a', "close last truncated reason");

    var utf_reason: [125]u8 = undefined;
    i = 0;
    while (i < 122) : (i += 1) utf_reason[i] = 'b';
    utf_reason[122] = 0xC3;
    utf_reason[123] = 0xA9; // 2-byte codepoint would cross 123-byte limit
    const cn3 = ws.closeFrame(1000, utf_reason[0..124], close_out[0..]) catch @panic("close utf trunc");
    ck(cn3 == 126, "close utf truncate total"); // 2 + 2 + 122
    ck(close_out[1] == 124, "close utf payload 124");
    ck(close_out[125] == 'b', "close utf last byte");

    var badcodes = [7]u16{ 0, 999, 1004, 1005, 1006, 1012, 2999 };
    var bci: usize = 0;
    while (bci < badcodes.len) : (bci += 1) {
        var okc: bool = false;
        _ = ws.closeFrame(badcodes[bci], "", close_out[0..]) catch |e| {
            ck(e == error.ProtocolError, "closeFrame invalid code ProtocolError");
            okc = true;
        };
        ck(okc, "closeFrame invalid code rejected");
    }
    var okc2: bool = false;
    var badreason = [2]u8{ 0xFF, 0xFF };
    _ = ws.closeFrame(1000, badreason[0..], close_out[0..]) catch |e| {
        ck(e == error.Utf8Error, "closeFrame bad reason Utf8Error");
        okc2 = true;
    };
    ck(okc2, "closeFrame bad reason rejected");

    // Close parser: valid code/reason, invalid codes/len1/bad reason/closed.
    buildServerFrame(8, true, "\x03\xE8bye");
    resetSink();
    pc = ws.parseInit(true);
    ws.feed(&pc, g_frame[0..g_flen], &sink) catch @panic("close parse");
    ck(g_sink.ctrl_calls == 1 and g_sink.last_ctrl_opcode == 8, "close parse event");
    ck(eqBytes(g_sink.ctrl[0..g_sink.clen], "\x03\xE8bye"), "close parse payload");
    feedExpectErr(&pc, g_frame[0..g_flen], &sink, 8); // Closed after close

    // Close is terminal within a multi-frame chunk: trailing bytes ignored.
    var close_buf: [300]u8 = undefined;
    const cbn = ws.closeFrame(1000, "bye", close_buf[0..]) catch @panic("close combo build");
    buildServerFrame(1, true, "trailing");
    var combo: [512]u8 = undefined;
    var combo_len: usize = 0;
    i = 0;
    while (i < cbn) : (i += 1) {
        combo[combo_len] = close_buf[i];
        combo_len += 1;
    }
    i = 0;
    while (i < g_flen) : (i += 1) {
        combo[combo_len] = g_frame[i];
        combo_len += 1;
    }
    resetSink();
    pc = ws.parseInit(true);
    ws.feed(&pc, combo[0..combo_len], &sink) catch @panic("close combo parse");
    ck(ws.isClosed(&pc), "close combo closed");
    ck(g_sink.ctrl_calls == 1 and g_sink.last_ctrl_opcode == 8, "close combo only control");
    ck(g_sink.payload_calls == 0 and g_sink.end_calls == 0, "close combo no data callbacks");
    ck(eqBytes(g_sink.ctrl[0..g_sink.clen], "\x03\xE8bye"), "close combo payload");
    feedExpectErr(&pc, g_frame[0..g_flen], &sink, 8);
    ck(g_sink.ctrl_calls == 1 and g_sink.payload_calls == 0, "close combo stays closed");

    buildServerFrame(8, true, "\x03"); // length 1
    resetSink();
    pc = ws.parseInit(true);
    feedExpectErr(&pc, g_frame[0..g_flen], &sink, 3);

    var bad_close_codes = [10]u16{ 0, 999, 1004, 1005, 1006, 1012, 1015, 2999, 5000, 65535 };
    bci = 0;
    while (bci < bad_close_codes.len) : (bci += 1) {
        var cb: [2]u8 = undefined;
        cb[0] = @intCast(u8, bad_close_codes[bci] >> 8);
        cb[1] = @intCast(u8, bad_close_codes[bci] & 255);
        buildServerFrame(8, true, cb[0..]);
        resetSink();
        pc = ws.parseInit(true);
        feedExpectErr(&pc, g_frame[0..g_flen], &sink, 3);
    }

    // Valid close codes accepted.
    var good_codes = [12]u16{ 1000, 1001, 1002, 1003, 1007, 1008, 1009, 1010, 1011, 3000, 4000, 4999 };
    bci = 0;
    while (bci < good_codes.len) : (bci += 1) {
        var cg: [2]u8 = undefined;
        cg[0] = @intCast(u8, good_codes[bci] >> 8);
        cg[1] = @intCast(u8, good_codes[bci] & 255);
        buildServerFrame(8, true, cg[0..]);
        resetSink();
        pc = ws.parseInit(true);
        ws.feed(&pc, g_frame[0..g_flen], &sink) catch @panic("good close code");
        ck(g_sink.ctrl_calls == 1 and g_sink.last_ctrl_opcode == 8, "good close event");
    }

    // Close reason invalid UTF-8 -> Utf8Error.
    buildServerFrame(8, true, "\x03\xE8\xFF");
    resetSink();
    pc = ws.parseInit(true);
    feedExpectErr(&pc, g_frame[0..g_flen], &sink, 5);

    // Empty close payload valid.
    buildServerFrame(8, true, "");
    resetSink();
    pc = ws.parseInit(true);
    ws.feed(&pc, g_frame[0..g_flen], &sink) catch @panic("empty close");
    ck(g_sink.ctrl_calls == 1 and g_sink.clen == 0, "empty close event");

    if (g_fail == 0) {
        std.io.write("ws frames ok\n");
    } else {
        std.io.write("ws frames FAIL\n");
    }
}
