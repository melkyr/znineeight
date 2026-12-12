// main.zig -- z98clip: clipboard handoff for P5-M4C Task 13.
//
// z98clip is a standalone resident server. One std_resident task owns the
// listener through WSAAsyncSelect; the app runs the resident message loop
// itself (pollQrWindow then PeekMessage/MsgWait) and never starts a second
// pump. The listener binds all LAN interfaces and is not shared with z98drop.
//
// Default off unless resident.ini's [clip] section sets clip_enabled=1. The
// per-run token lives in clip.state; clip.log records the listen and TTL
// lines. clip_ttl defaults to 300 s and is clamped to 3600 s. While active the
// tray tip says clipboard sharing is on. Once the URL is available the app
// shows a QR window, or writes a 1-bit BMP fallback (URL text when the URL is
// longer than the 134-byte QR cap).
//
// Z98 subset only; direct imports (no std barrel beyond std).

const std = @import("std");
const arena_mod = @import("std_arena.zig");
const os = @import("std_os.zig");
const shell = @import("std_shell.zig");
const resident = @import("std_resident.zig");
const net = @import("std_net.zig");
const qr = @import("std_qr.zig");
const bmp = @import("std_bmp.zig");
const img = @import("std_image.zig");
const file_mod = @import("std_file.zig");
const parse = @import("std_parse.zig");
const time = @import("std_time.zig");
const clip = @import("clip.zig");

const EXIT_FAIL: i32 = 1;
const EXIT_OK: i32 = 0;
const PATH_BUF: usize = 512;
const URL_CAP: usize = 256;
const QR_ARENA_BUF: usize = 8192;
const QR_NAME: []const u8 = "z98clip-qr.bmp";
const QR_SCALE: usize = 4;
const QR_CELL_BUF: usize = 2401;
const QR_ROW_BUF: usize = 160;
const URL_BMP_ROW_BUF: usize = 512;
const TTL_TIMER_MS: u32 = 1000;
const QS_ALLINPUT: u32 = 0x04FF;
const PM_REMOVE: u32 = 0x0001;
const MSG_BYTES: usize = 64;

pub extern "stdcall" fn MsgWaitForMultipleObjectsEx(n_count: u32, handles: *void, timeout: u32, mask: u32, flags: u32) u32;
pub extern "stdcall" fn PeekMessageA(msg: *void, hwnd: *void, min: u32, max: u32, remove: u32) i32;
pub extern "stdcall" fn TranslateMessage(msg: *const void) i32;
pub extern "stdcall" fn DispatchMessageA(msg: *const void) i32;

var g_arena_buf: [65536]u8 = undefined;
var g_qr_arena_buf: [QR_ARENA_BUF]u8 = undefined;
var g_clip: clip.Clip = undefined;
var g_base_buf: [PATH_BUF]u8 = undefined;
var g_base_len: usize = 0;
var g_start_ms: u32 = 0;
var g_ttl_ms: u32 = 0;

fn nullVoid() *void {
    return @ptrCast(*void, @intToPtr(*void, 0));
}

fn eq(a: []const u8, b: []const u8) bool {
    return std.str.eql(a, b);
}

fn copyTo(dst: []u8, src: []const u8) usize {
    var n: usize = src.len;
    if (n > dst.len) n = dst.len;
    var i: usize = 0;
    while (i < n) : (i += 1) dst[i] = src[i];
    return n;
}

fn joinPath(dir: []const u8, name: []const u8, out: []u8) ?[]const u8 {
    var sep = false;
    if (dir.len > 0) {
        const last = dir[dir.len - 1];
        if (last != '\\' and last != '/') sep = true;
    }
    var need = dir.len + name.len;
    if (sep) need += 1;
    if (need > out.len) return null;
    var at: usize = 0;
    var i: usize = 0;
    while (i < dir.len) : (i += 1) {
        out[at] = dir[i];
        at += 1;
    }
    if (sep) {
        out[at] = '\\';
        at += 1;
    }
    i = 0;
    while (i < name.len) : (i += 1) {
        out[at] = name[i];
        at += 1;
    }
    return out[0..need];
}

fn appendStr(dst: []u8, at: *usize, s: []const u8) bool {
    if (at.* + s.len > dst.len) return false;
    var i: usize = 0;
    while (i < s.len) : (i += 1) dst[at.* + i] = s[i];
    at.* += s.len;
    return true;
}

fn appendByte(dst: []u8, at: *usize, c: u8) bool {
    if (at.* >= dst.len) return false;
    dst[at.*] = c;
    at.* += 1;
    return true;
}

const TASKS = [1]resident.Task{
    resident.Task{
        .name = "clip",
        .init = clipInit,
        .tick = clipTick,
        .command = clipCommand,
        .message = clipMessage,
        .shutdown = clipShutdown,
    },
};

fn clipInit(ctx: *resident.Ctx) resident.ResError!void {
    clip.start(&g_clip, g_base_buf[0..g_base_len], ctx.hwnd) catch return error.WindowFailed;
}

fn clipTick(ctx: *resident.Ctx) void {
    clip.tick(&g_clip);
    const now = time.ticksMs();
    if (now -% g_start_ms >= g_ttl_ms) {
        clip.logLine(&g_clip, "z98clip: ttl expired");
        resident.close(ctx.r);
    }
}

fn clipCommand(ctx: *resident.Ctx, id: u32) void {
    _ = ctx;
    _ = id;
}

fn clipMessage(ctx: *resident.Ctx, msg: u32, wparam: u32, lparam: i32) void {
    _ = ctx;
    if (msg == resident.WM_SOCKET) clip.asyncEvent(&g_clip, wparam, lparam);
}

fn clipShutdown(ctx: *resident.Ctx) void {
    _ = ctx;
    clip.shutdown(&g_clip);
}

fn writableBase(arena: *arena_mod.Arena) []const u8 {
    return shell.writableDir(arena) catch return "";
}

// The configured [clip] host is used verbatim as the URL host; an empty host
// selects the LAN address (with resident.ini's [resident] lan_ip override).
fn buildClipUrl(out: []u8) ?[]const u8 {
    var lan_buf: [16]u8 = undefined;
    var host: []const u8 = clip.hostSlice(&g_clip);
    if (host.len == 0) {
        if (net.lanAddress(lan_buf[0..], clip.lanIpSlice(&g_clip))) |selected| {
            host = selected;
        } else {
            const ip = net.localIp() catch return null;
            host = net.formatIp(lan_buf[0..], ip);
        }
    }
    var p: usize = 0;
    if (!appendStr(out, &p, "http://")) return null;
    if (!appendStr(out, &p, host)) return null;
    if (!appendByte(out, &p, ':')) return null;
    var nb: [16]u8 = undefined;
    if (!appendStr(out, &p, parse.utoa64(nb[0..], @intCast(u64, clip.portOf(&g_clip))))) return null;
    if (!appendStr(out, &p, "/clip?t=")) return null;
    if (!appendStr(out, &p, clip.tokenSlice(&g_clip))) return null;
    return out[0..p];
}

fn qrPath(out: []u8) ?[]const u8 {
    return joinPath(g_base_buf[0..g_base_len], QR_NAME, out);
}

// 1-bit BMP: QR cells expanded at QR_SCALE with the standard 4-module quiet
// zone. renderCells returns 1 for a dark module, so the packed bit is inverted
// to match std_bmp's palette (index 0 black, index 1 white).
fn writeQrBmp(url: []const u8, path: []const u8) bool {
    var q: qr.QrCode = undefined;
    qr.encodeBytes(url, &q) catch return false;

    var arena = arena_mod.init(g_qr_arena_buf[0..]);
    arena_mod.reset(&arena);
    var f = file_mod.open(&arena, path, file_mod.Mode.Write) catch return false;
    var w: bmp.BmpWriter = undefined;
    w.file = &f;

    const n: usize = @intCast(usize, q.size);
    const cells: usize = n + 8;
    const dim: usize = cells * QR_SCALE;
    const stride_i: i32 = @intCast(i32, ((dim * 1 + 31) / 32) * 4);
    const stride: usize = @intCast(usize, stride_i);

    var ok = true;
    bmp.write1BitHeader(&w, @intCast(i32, dim), @intCast(i32, dim)) catch {
        ok = false;
    };

    var cellbuf: [QR_CELL_BUF]u8 = undefined;
    qr.renderCells(&q, cellbuf[0..], cells);

    var row: [QR_ROW_BUF]u8 = undefined;
    var y: i32 = @intCast(i32, dim) - 1;
    while (ok and y >= 0) : (y -= 1) {
        var z: usize = 0;
        while (z < stride) : (z += 1) row[z] = 0;
        const cy: usize = @intCast(usize, y) / QR_SCALE;
        var px: usize = 0;
        while (px < dim) : (px += 1) {
            const cx = px / QR_SCALE;
            if (cellbuf[cy * cells + cx] == 0) {
                const mask: u32 = @intCast(u32, 1) << @intCast(u32, 7 - (px & 7));
                row[px >> 3] = row[px >> 3] | @intCast(u8, mask);
            }
        }
        bmp.writeRow(&w, row[0..stride]) catch {
            ok = false;
        };
    }
    if (ok) {
        bmp.finish(&w) catch {
            ok = false;
        };
    }
    file_mod.close(&f);
    if (!ok) {
        file_mod.remove(path) catch {};
        return false;
    }
    return true;
}

// A URL beyond the v6 QR capacity cannot become a QR image, so the over-length
// fallback is a 1-bit BMP of the URL text (8x16 ROM glyphs).
fn writeUrlBmp(url: []const u8, path: []const u8) bool {
    if (url.len == 0) return false;
    const width: usize = 8 * url.len + 8;
    const height: usize = 16;
    const stride: usize = ((width + 31) / 32) * 4;
    if (stride > URL_BMP_ROW_BUF) return false;

    var arena = arena_mod.init(g_qr_arena_buf[0..]);
    arena_mod.reset(&arena);
    var f = file_mod.open(&arena, path, file_mod.Mode.Write) catch return false;
    var w: bmp.BmpWriter = undefined;
    w.file = &f;

    var ok = true;
    bmp.write1BitHeader(&w, @intCast(i32, width), @intCast(i32, height)) catch {
        ok = false;
    };

    var row: [URL_BMP_ROW_BUF]u8 = undefined;
    var my: usize = 0;
    while (ok and my < height) : (my += 1) {
        var z: usize = 0;
        while (z < stride) : (z += 1) row[z] = 0xFF;
        const gy: usize = height - 1 - my;
        var ci: usize = 0;
        while (ci < url.len) : (ci += 1) {
            var code: u8 = url[ci];
            if (code < 32 or code > 126) code = 32;
            const gi: usize = @intCast(usize, code - 32);
            const bits: u8 = img.GLYPHS[gi][gy];
            if (bits == 0) continue;
            var mask: u8 = 0x80;
            var gx: usize = 0;
            while (gx < 8) : (gx += 1) {
                if ((bits & mask) != 0) {
                    const px: usize = 4 + ci * 8 + gx;
                    const bit: u32 = @intCast(u32, 1) << @intCast(u32, 7 - (px & 7));
                    row[px >> 3] = row[px >> 3] & ~@intCast(u8, bit);
                }
                mask = mask >> 1;
            }
        }
        bmp.writeRow(&w, row[0..stride]) catch {
            ok = false;
        };
    }
    if (ok) {
        bmp.finish(&w) catch {
            ok = false;
        };
    }
    file_mod.close(&f);
    if (!ok) {
        file_mod.remove(path) catch {};
        return false;
    }
    return true;
}

fn writeQrFallback(url: []const u8) void {
    var pb: [PATH_BUF]u8 = undefined;
    const path = qrPath(pb[0..]) orelse {
        clip.logLine(&g_clip, "z98clip: qr bmp path failed");
        return;
    };
    var ok = false;
    if (url.len <= qr.MAX_URL) {
        ok = writeQrBmp(url, path);
    } else {
        ok = writeUrlBmp(url, path);
    }
    if (!ok) {
        clip.logLine(&g_clip, "z98clip: qr bmp write failed");
        return;
    }
    clip.logLine(&g_clip, "z98clip: qr bmp");
}

fn showQr(r: *resident.Resident) void {
    var url_buf: [URL_CAP]u8 = undefined;
    const url = buildClipUrl(url_buf[0..]) orelse {
        clip.logLine(&g_clip, "z98clip: qr url unavailable");
        return;
    };
    if (url.len > qr.MAX_URL) {
        clip.logLine(&g_clip, "z98clip: qr url too long");
        writeQrFallback(url);
        return;
    }
    resident.showQrWindow(r, url, "z98clip QR") catch {
        clip.logLine(&g_clip, "z98clip: qr window failed");
        writeQrFallback(url);
        return;
    };
    clip.logLine(&g_clip, "z98clip: qr window");
}

// Bounded resident pump that mirrors z98res: poll the QR window before
// dispatch so Esc/click is seen, then drain queued messages. Never a blocking
// GetMessage pump, a second resident.run, or gfxPxWaitEvent.
fn runMessageLoop(r: *resident.Resident) void {
    while (r.running) {
        _ = resident.pollQrWindow(r);
        var msg: [MSG_BYTES]u8 = undefined;
        var got = false;
        while (PeekMessageA(@ptrCast(*void, &msg[0]), nullVoid(), 0, 0, PM_REMOVE) != 0) {
            got = true;
            _ = TranslateMessage(@ptrCast(*const void, &msg[0]));
            _ = DispatchMessageA(@ptrCast(*const void, &msg[0]));
        }
        if (!r.running) break;
        if (!got) _ = MsgWaitForMultipleObjectsEx(0, nullVoid(), 100, QS_ALLINPUT, 0);
    }
}

fn run() void {
    const r = resident.open("z98clip", TASKS[0..]) catch {
        clip.logLine(&g_clip, "z98clip: resident open failed");
        os.exit(EXIT_FAIL);
    };
    g_start_ms = time.ticksMs();
    g_ttl_ms = clip.ttlSecondsOf(&g_clip) * 1000;
    _ = resident.timerSet(r, 0, TTL_TIMER_MS);
    _ = resident.trayTip(r, "z98clip: clipboard sharing active");
    clip.logLine(&g_clip, "z98clip: tray tip");
    showQr(r);
    runMessageLoop(r);
    resident.close(r);
    clip.shutdown(&g_clip);
    os.exit(EXIT_OK);
}

pub fn main(argc: i32, argv: [*][*]u8) void {
    os.initArgs(argc, argv);
    var arena = arena_mod.init(g_arena_buf[0..]);
    const base = writableBase(&arena);
    if (base.len == 0) os.exit(EXIT_FAIL);
    g_base_len = copyTo(g_base_buf[0..], base);

    clip.loadConfig(&g_clip, g_base_buf[0..g_base_len]);
    if (!clip.enabledOf(&g_clip)) os.exit(EXIT_OK);
    run();
}
