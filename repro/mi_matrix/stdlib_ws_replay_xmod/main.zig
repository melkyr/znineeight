// stdlib_ws_replay_xmod — locally authored WebSocket replay vectors.
//
// Provenance: locally authored vectors only (RFC 6455 handshake/masking
// examples and locally constructed framing/control/fragmentation/close/UTF-8/
// size-cap sequences). No Autobahn or external corpus is copied or vendored;
// this fixture does NOT claim Autobahn conformance (optional operator-supplied
// Z98_AUTOBAHN_DIR is a later S10 hook). Replays recorded byte streams with
// fixed chunk boundaries. Expected stdout `ws replay ok\n`, rc 0.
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

const SinkState = struct {
    payload: [256]u8,
    plen: usize,
    total: u64,
    payload_calls: u32,
    finals: u32,
    end_calls: u32,
    ctrl_calls: u32,
    last_ctrl_opcode: u8,
    ctrl: [64]u8,
    clen: usize,
    ev: [128]u8,
    nev: usize,
};

var g_sink: SinkState = undefined;

fn resetSink() void {
    g_sink.plen = 0;
    g_sink.total = 0;
    g_sink.payload_calls = 0;
    g_sink.finals = 0;
    g_sink.end_calls = 0;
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
    _ = opcode;
    var st: *SinkState = @ptrCast(*SinkState, ctx);
    st.end_calls += 1;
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
    ck(got == want, "replay unexpected error");
}

pub fn main() void {
    // Vector 1: handshake accept RFC 6455 example.
    var ar_buf: [512]u8 = undefined;
    var ar = std.arena.init(ar_buf[0..]);
    const accept = ws.acceptValue(&ar, "dGhlIHNhbXBsZSBub25jZQ==") catch @panic("replay accept");
    ck(eqBytes(accept, "s3pPLMBiTxaQ9kYGzzhZRbK+xOo="), "replay accept vector");
    ck(ws.verifyAccept("dGhlIHNhbXBsZSBub25jZQ==", accept), "replay verify");

    // Vector 2: masked client text frame RFC example decoded by server parser.
    var mask = [4]u8{ 0x37, 0xFA, 0x21, 0x3D };
    var enc: [32]u8 = undefined;
    var flen: usize = 0;
    ws.encodeClientFrame(enc[0..], 1, true, "Hello", mask, &flen) catch @panic("replay encode");
    var rfc_want = [11]u8{ 0x81, 0x85, 0x37, 0xFA, 0x21, 0x3D, 0x7F, 0x9F, 0x4D, 0x51, 0x58 };
    ck(eqBytes(enc[0..flen], rfc_want[0..]), "replay masked vector bytes");
    resetSink();
    var sink = mkSink();
    var p = ws.parseInit(false);
    ws.feed(&p, enc[0..flen], &sink) catch @panic("replay decode masked");
    ck(eqBytes(g_sink.payload[0..g_sink.plen], "Hello"), "replay masked payload");

    // Vector 3: recorded unmasked server frame stream, fixed chunk boundaries.
    // text "Hello"; ping "p"; fragmented "AB" + pong "p" + continuation "CD";
    // close 1000 "bye".
    var stream: []const u8 = "\x81\x05Hello\x89\x01p\x01\x02AB\x8A\x01p\x80\x02CD\x88\x05\x03\xE8bye";
    var chunks = [7]usize{ 1, 2, 5, 7, 6, 8, 100 };
    resetSink();
    p = ws.parseInit(true);
    var off: usize = 0;
    var ci: usize = 0;
    while (ci < chunks.len) : (ci += 1) {
        if (off >= stream.len) break;
        var n = chunks[ci];
        if (off + n > stream.len) n = stream.len - off;
        ws.feed(&p, stream[off .. off + n], &sink) catch @panic("replay stream feed");
        off += n;
    }
    ck(off == stream.len, "replay stream fully consumed");
    ck(eqBytes(g_sink.payload[0..g_sink.plen], "HelloABCD"), "replay payload assembled");
    ck(g_sink.finals == 2, "replay finals text+fragment");
    ck(g_sink.ctrl_calls == 3, "replay controls ping pong close");
    ck(g_sink.last_ctrl_opcode == 8, "replay last close");
    ck(eqBytes(g_sink.ctrl[0..g_sink.clen], "\x03\xE8bye"), "replay close payload");
    ck(g_sink.end_calls == 3, "replay data frame ends");
    feedExpectErr(&p, "\x81\x00", &sink, 8);

    // Vector 4: UTF-8 failure in fragmented text.
    resetSink();
    p = ws.parseInit(true);
    var utf_bad: []const u8 = "\x01\x02\xC3\x28\x80\x00";
    feedExpectErr(&p, utf_bad, &sink, 5);
    feedExpectErr(&p, "\x81\x00", &sink, 5);

    // Vector 5: size cap header-only (1048577) -> TooLarge sticky.
    resetSink();
    p = ws.parseInit(true);
    var cap: []const u8 = "\x82\x7F\x00\x00\x00\x00\x00\x10\x00\x01";
    feedExpectErr(&p, cap, &sink, 6);
    feedExpectErr(&p, "\x82\x00", &sink, 6);

    // Vector 6: wrong RSV1/permessage-deflate rejected (1002).
    resetSink();
    p = ws.parseInit(true);
    var rsv1: []const u8 = "\xC1\x00";
    feedExpectErr(&p, rsv1, &sink, 3);

    // Vector 7: fresh caller masks produce distinct wire frames.
    var out1: [16]u8 = undefined;
    var out2: [16]u8 = undefined;
    var l1: usize = 0;
    var l2: usize = 0;
    var ma = [4]u8{ 1, 2, 3, 4 };
    var mb = [4]u8{ 9, 8, 7, 6 };
    ws.encodeClientFrame(out1[0..], 1, true, "hi", ma, &l1) catch @panic("replay fresh1");
    ws.encodeClientFrame(out2[0..], 1, true, "hi", mb, &l2) catch @panic("replay fresh2");
    ck(l1 == l2, "replay fresh len");
    ck(!eqBytes(out1[0..l1], out2[0..l2]), "replay fresh differs");

    if (g_fail == 0) {
        std.io.write("ws replay ok\n");
    } else {
        std.io.write("ws replay FAIL\n");
    }
}
