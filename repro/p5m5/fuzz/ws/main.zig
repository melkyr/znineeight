// p5m5_fuzz ws — 10000-seed deterministic malformed/randomized WebSocket fuzz
// under -fsafe (P5M5 S10 G4/R16). Locally authored LCG corpus; both parser
// sides with random chunking; sticky error stability; pass = exit 0.
const std = @import("std");
const ws = @import("std_ws.zig");
const file = @import("std_file.zig");

var g_src: [512]u8 = undefined;
var g_rng: u32 = 0x5EED1234;
var g_seed_buf: [4096]u8 = undefined;
var g_seed_arena_buf: [16384]u8 = undefined;
var g_seed_len: usize = 0;

const SinkState = struct {
    total: u64,
    payload_calls: u32,
    ctrl_calls: u32,
    end_calls: u32,
};

var g_sink: SinkState = undefined;

fn nextRand() u32 {
    g_rng = g_rng *% 1664525 +% 1013904223;
    return g_rng;
}

fn ck(cond: bool, what: []const u8) void {
    if (!cond) @panic(what);
}

fn loadSeeds() void {
    var ar = std.arena.init(g_seed_arena_buf[0..]);
    const data = file.readAll(&ar, "repro/p5m5/fuzz/ws/seeds.list") catch return;
    var i: usize = 0;
    while (i < data.len and i < g_seed_buf.len) : (i += 1) g_seed_buf[i] = data[i];
    g_seed_len = i;
}

fn onPayload(ctx: *void, data: []const u8, final: bool) ws.WsError!void {
    _ = final;
    var st: *SinkState = @ptrCast(*SinkState, ctx);
    st.total += @intCast(u64, data.len);
    st.payload_calls += 1;
    return;
}

fn onControl(ctx: *void, opcode: u8, data: []const u8) ws.WsError!void {
    _ = opcode;
    _ = data;
    var st: *SinkState = @ptrCast(*SinkState, ctx);
    st.ctrl_calls += 1;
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

fn prefixFor(k: u32) []const u8 {
    const idx = k % 20;
    if (idx == 0) return "\x81\x05Hello";
    if (idx == 1) return "\x82\x85\x01\x02\x03\x04";
    if (idx == 2) return "\x89\x7E\x00\x7E";
    if (idx == 3) return "\x09\x00";
    if (idx == 4) return "\xC1\x00";
    if (idx == 5) return "\x83\x00";
    if (idx == 6) return "\x81\xFE\x00\x05";
    if (idx == 7) return "\x81\xFF\x80\x00\x00\x00\x00\x00\x00\x00";
    if (idx == 8) return "\x88\x01\x00";
    if (idx == 9) return "\x88\x02\x03\xE8";
    if (idx == 10) return "\x01\x02\xC3\xA9";
    if (idx == 11) return "\x00\x00";
    if (idx == 12) return "\x81\x02\xC3\x28";
    if (idx == 13) return "\x8A\x00";
    if (idx == 14) return "\x81\x00";
    if (idx == 15) return "\x82\x7F\x00\x00\x00\x00\x00\x10\x00\x01";
    if (idx == 16) return "\x82\x7F";
    if (idx == 17) return "\x81\x7E";
    if (idx == 18) return "\x80\x00";
    return "\x8F\x00";
}

fn buildCase(case_id: u32) []const u8 {
    var len: usize = 0;
    const mode = nextRand() % 4;
    if (mode == 3 and g_seed_len > 0) {
        const start: usize = @intCast(usize, nextRand() % @intCast(u32, g_seed_len));
        var n: usize = @intCast(usize, nextRand() % 50 + 1);
        var i: usize = 0;
        while (i < n and start + i < g_seed_len and len < g_src.len) : (i += 1) {
            g_src[len] = g_seed_buf[start + i];
            len += 1;
        }
        return g_src[0..len];
    }
    if (mode == 0) {
        const n: usize = @intCast(usize, nextRand() % 140);
        var i: usize = 0;
        while (i < n) : (i += 1) {
            g_src[len] = @intCast(u8, nextRand() & 255);
            len += 1;
        }
        return g_src[0..len];
    }
    if (mode == 1) {
        const pre = prefixFor(case_id + (nextRand() % 20));
        var i: usize = 0;
        while (i < pre.len) : (i += 1) {
            g_src[len] = pre[i];
            len += 1;
        }
        const n: usize = @intCast(usize, nextRand() % 45);
        i = 0;
        while (i < n) : (i += 1) {
            g_src[len] = @intCast(u8, nextRand() & 255);
            len += 1;
        }
        return g_src[0..len];
    }
    const pre2 = prefixFor(case_id * 3 + (nextRand() % 20));
    var j: usize = 0;
    while (j < pre2.len) : (j += 1) {
        g_src[len] = pre2[j];
        len += 1;
    }
    var alpha: []const u8 = "\x00\x01\x02\x03\x7F\x80\x81\x88\x89\x8A\xFF ABCxyz";
    const n2: usize = @intCast(usize, nextRand() % 35);
    j = 0;
    while (j < n2) : (j += 1) {
        g_src[len] = alpha[@intCast(usize, nextRand() % @intCast(u32, alpha.len))];
        len += 1;
    }
    return g_src[0..len];
}

fn runCase(src: []const u8, client_side: bool, step_seed: u32) void {
    g_sink.total = 0;
    g_sink.payload_calls = 0;
    g_sink.ctrl_calls = 0;
    g_sink.end_calls = 0;
    var p = ws.parseInit(client_side);
    var sink = mkSink();
    var i: usize = 0;
    var seed = step_seed;
    var step: usize = 1;
    var err_first: u8 = 0;
    var guard: u32 = 0;
    while (i < src.len and guard < 2000) : (guard += 1) {
        if (step == 0) {
            seed = seed *% 1103515245 +% 12345;
            step = @intCast(usize, (seed >> 8) % 7 + 1);
        }
        var n = step;
        if (i + n > src.len) n = src.len - i;
        ws.feed(&p, src[i .. i + n], &sink) catch |e| {
            const id = errId(e);
            ck(id != 0, "err id");
            err_first = id;
            break;
        };
        i += n;
        step = 0;
    }
    if (err_first != 0) {
        var again: u8 = 0;
        ws.feed(&p, "\x81\x00\x82\x01A", &sink) catch |e| {
            again = errId(e);
        };
        ck(again == err_first, "sticky ws err");
    }
}

pub fn main() void {
    loadSeeds();
    var case_id: u32 = 0;
    while (case_id < 10000) : (case_id += 1) {
        const src = buildCase(case_id);
        const cs: bool = (case_id & 1) == 0;
        runCase(src, cs, nextRand());
    }
    std.io.write("FUZZ ws seeds=10000 ok\n");
}
