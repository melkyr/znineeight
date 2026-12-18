// p5m5 external Autobahn-replay runner (operator hook).
// Reads one recorded frame-stream file and prints `OK` or a WsError tag.
// usage: conformance_runner <file> [client_side: 0|1 (default 1)]
// Locally authored; no external suite vendored.
const std = @import("std");
const ws = @import("std_ws.zig");
const file = @import("std_file.zig");
const os = @import("std_os.zig");

var g_arena_buf: [4194304]u8 = undefined;
var g_sink_bytes: u64 = 0;

fn onPayload(ctx: *void, data: []const u8, final: bool) ws.WsError!void {
    _ = ctx;
    _ = final;
    g_sink_bytes += @intCast(u64, data.len);
    return;
}

fn onControl(ctx: *void, opcode: u8, data: []const u8) ws.WsError!void {
    _ = ctx;
    _ = opcode;
    _ = data;
    return;
}

fn onEnd(ctx: *void, opcode: u8) ws.WsError!void {
    _ = ctx;
    _ = opcode;
    return;
}

fn errTag(e: ws.WsError) []const u8 {
    if (e == error.OutOfMemory) return "OutOfMemory";
    if (e == error.Malformed) return "Malformed";
    if (e == error.ProtocolError) return "ProtocolError";
    if (e == error.BadAccept) return "BadAccept";
    if (e == error.Utf8Error) return "Utf8Error";
    if (e == error.TooLarge) return "TooLarge";
    if (e == error.OutputTooSmall) return "OutputTooSmall";
    if (e == error.Closed) return "Closed";
    return "Malformed";
}

pub fn main(argc: i32, argv: [*]*const u8) void {
    os.initArgs(argc, argv);
    if (os.argc() < 2) {
        std.io.write("USAGE\n");
        os.exit(2);
        return;
    }
    var client_side = true;
    if (os.argc() >= 3) {
        const flag = os.argv(2);
        if (flag.len > 0 and flag[0] == '0') client_side = false;
    }
    var ar = std.arena.init(g_arena_buf[0..]);
    const src = file.readAll(&ar, os.argv(1)) catch {
        std.io.write("READ_ERROR\n");
        os.exit(2);
        return;
    };
    g_sink_bytes = 0;
    var sink = ws.FrameSink{
        .ctx = @ptrCast(*void, &g_sink_bytes),
        .payload_fn = onPayload,
        .control_fn = onControl,
        .end_frame_fn = onEnd,
    };
    var p = ws.parseInit(client_side);
    var i: usize = 0;
    while (i < src.len) {
        var n: usize = 17;
        if (i + n > src.len) n = src.len - i;
        ws.feed(&p, src[i .. i + n], &sink) catch |e| {
            std.io.write(errTag(e));
            std.io.writeByte('\n');
            os.exit(0);
            return;
        };
        i += n;
    }
    std.io.write("OK\n");
    os.exit(0);
}
