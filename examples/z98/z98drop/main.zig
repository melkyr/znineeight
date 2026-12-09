// main.zig -- z98drop: foreground LAN upload/download for P5-M2 (spec §9.2).
//
// `z98drop` runs the shared drop engine under one std_resident task with no
// tray. The default foreground driver uses a non-blocking listener and
// std_net.select under openTest; `--qr` instead opens a real resident window
// and runs the resident message loop, ticks drop.poll from WM_TIMER, and shows
// a QR window (or a local BMP fallback) once the listener is up. Logs go to
// drop.log in the writable directory, never stdout.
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
const drop = @import("drop.zig");

const ARENA_BUF: usize = 65536;
const EXIT_FAIL: i32 = 1;
const EXIT_OK: i32 = 0;
const PATH_BUF: usize = 512;
const URL_CAP: usize = 200;
const QR_ARENA_BUF: usize = 8192;
const QR_NAME: []const u8 = "z98drop-qr.bmp";
const QR_SCALE: usize = 4;
const QR_CELL_BUF: usize = 1369;
const QR_ROW_BUF: usize = 160;
const URL_BMP_ROW_BUF: usize = 256;
const QR_TIMER_MS: u32 = 100;
const QS_ALLINPUT: u32 = 0x04FF;
const PM_REMOVE: u32 = 0x0001;
const MSG_BYTES: usize = 64;

pub extern "stdcall" fn MsgWaitForMultipleObjectsEx(n_count: u32, handles: *void, timeout: u32, mask: u32, flags: u32) u32;
pub extern "stdcall" fn PeekMessageA(msg: *void, hwnd: *void, min: u32, max: u32, remove: u32) i32;
pub extern "stdcall" fn TranslateMessage(msg: *const void) i32;
pub extern "stdcall" fn DispatchMessageA(msg: *const void) i32;

var g_arena_buf: [ARENA_BUF]u8 = undefined;
var g_qr_arena_buf: [QR_ARENA_BUF]u8 = undefined;
var g_drop: drop.Drop = undefined;
var g_qr_mode: bool = false;
var g_base_buf: [PATH_BUF]u8 = undefined;
var g_base_len: usize = 0;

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

fn isDigit(c: u8) bool {
    return c >= '0' and c <= '9';
}

// Dotted IPv4 only, bounded to the 15-byte QR budget. A configured host that
// fails this check falls back to std_net.lanAddress.
fn validDottedIp(s: []const u8) bool {
    if (s.len == 0 or s.len > 15) return false;
    var dots: u32 = 0;
    var value: u32 = 0;
    var digits: usize = 0;
    var i: usize = 0;
    while (i < s.len) : (i += 1) {
        const c = s[i];
        if (c == '.') {
            if (digits == 0 or value > 255) return false;
            dots += 1;
            value = 0;
            digits = 0;
        } else if (isDigit(c)) {
            value = value * 10 + @intCast(u32, c - '0');
            digits += 1;
            if (digits > 3) return false;
        } else {
            return false;
        }
    }
    if (digits == 0 or value > 255) return false;
    return dots == 3;
}

const TASKS = [1]resident.Task{
    resident.Task{
        .name = "drop",
        .init = dropInit,
        .tick = dropTick,
        .command = dropCommand,
        .message = dropMessage,
        .shutdown = dropShutdown,
    },
};

fn dropInit(ctx: *resident.Ctx) resident.ResError!void {
    if (!g_qr_mode) return;
    if (!initDrop(g_base_buf[0..g_base_len])) return error.WindowFailed;
    if (!resident.timerSet(ctx.r, 0, QR_TIMER_MS)) {
        drop.logLine(&g_drop, "z98drop: qr timer failed");
    }
}

fn dropTick(ctx: *resident.Ctx) void {
    drop.tick(&g_drop);
    if (g_qr_mode) {
        drop.poll(&g_drop, 0);
        _ = resident.pollQrWindow(ctx.r);
    }
}

fn dropCommand(ctx: *resident.Ctx, id: u32) void {
    _ = ctx;
    _ = id;
}

fn dropMessage(ctx: *resident.Ctx, msg: u32, wparam: u32, lparam: i32) void {
    _ = ctx;
    if (msg == resident.WM_SOCKET) drop.asyncEvent(&g_drop, wparam, lparam);
}

fn dropShutdown(ctx: *resident.Ctx) void {
    _ = ctx;
    drop.shutdown(&g_drop);
}

fn writableBase(arena: *arena_mod.Arena) []const u8 {
    return shell.writableDir(arena) catch return "";
}

fn initDrop(base: []const u8) bool {
    drop.init(&g_drop, base, nullVoid()) catch return false;
    drop.setConsole(&g_drop, true);
    drop.announceListen(&g_drop);
    return true;
}

fn logCandidates(cands: []const net.IpAddr) void {
    var i: usize = 0;
    while (i < cands.len) : (i += 1) {
        var ipb: [16]u8 = undefined;
        const ip = net.formatIp(ipb[0..], cands[i]);
        var msg: [64]u8 = undefined;
        var p: usize = 0;
        _ = appendStr(msg[0..], &p, "z98drop: lan candidate ");
        _ = appendStr(msg[0..], &p, ip);
        drop.logLine(&g_drop, msg[0..p]);
    }
}

fn buildUploadUrl(out: []u8) ?[]const u8 {
    var lan_buf: [16]u8 = undefined;
    var host: []const u8 = drop.hostSlice(&g_drop);
    if (!validDottedIp(host)) {
        var cands: [8]net.IpAddr = undefined;
        const n = net.lanCandidates(&cands);
        if (n > 1) logCandidates(cands[0..n]);
        host = net.lanAddress(lan_buf[0..], drop.lanIpSlice(&g_drop)) orelse return null;
    }
    var p: usize = 0;
    if (!appendStr(out, &p, "http://")) return null;
    if (!appendStr(out, &p, host)) return null;
    if (!appendByte(out, &p, ':')) return null;
    var nb: [16]u8 = undefined;
    if (!appendStr(out, &p, parse.utoa64(nb[0..], @intCast(u64, drop.portOf(&g_drop))))) return null;
    if (!appendStr(out, &p, "/?t=")) return null;
    if (!appendStr(out, &p, drop.tokenSlice(&g_drop))) return null;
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

// A URL beyond the v1-v3 QR capacity cannot become a QR image, so the
// over-length fallback is a 1-bit BMP of the URL text (8x16 ROM glyphs). It is
// still a local BMP export the user can read or open without a window.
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
        drop.logLine(&g_drop, "z98drop: qr bmp path failed");
        return;
    };
    var ok = false;
    if (drop.qrUrlFits(url)) {
        ok = writeQrBmp(url, path);
    } else {
        ok = writeUrlBmp(url, path);
    }
    if (!ok) {
        drop.logLine(&g_drop, "z98drop: qr bmp write failed");
        return;
    }
    drop.logLine(&g_drop, "z98drop: qr bmp");
}

fn showQr(r: *resident.Resident) void {
    var url_buf: [URL_CAP]u8 = undefined;
    const url = buildUploadUrl(url_buf[0..]) orelse {
        drop.logLine(&g_drop, "z98drop: qr url unavailable");
        return;
    };
    var log_buf: [URL_CAP + 32]u8 = undefined;
    var lp: usize = 0;
    _ = appendStr(log_buf[0..], &lp, "z98drop: qr url ");
    _ = appendStr(log_buf[0..], &lp, url);
    drop.logLine(&g_drop, log_buf[0..lp]);
    if (!drop.qrUrlFits(url)) {
        drop.logLine(&g_drop, "z98drop: qr url too long");
        writeQrFallback(url);
        return;
    }
    resident.showQrWindow(r, url, "z98drop QR") catch {
        drop.logLine(&g_drop, "z98drop: qr window failed");
        writeQrFallback(url);
        return;
    };
    drop.logLine(&g_drop, "z98drop: qr window");
}

fn run(base: []const u8) void {
    if (!initDrop(base)) os.exit(EXIT_FAIL);

    var ctxs: [1]resident.Ctx = undefined;
    const r = resident.openTest(TASKS[0..], ctxs[0..]);

    while (r.running) {
        resident.dispatchMessage(r, resident.WM_TIMER, 0, 0);
        drop.poll(&g_drop, 500);
    }

    drop.shutdown(&g_drop);
    os.exit(EXIT_OK);
}

// Bounded resident pump that mirrors z98res: poll the QR window before
// dispatch so Esc/click is seen, then drain queued messages. Never a blocking
// GetMessage pump, a second resident.run, or gfxPxWaitEvent.
fn runQrLoop(r: *resident.Resident) void {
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

fn runQr(base: []const u8) i32 {
    g_qr_mode = true;
    g_base_len = copyTo(g_base_buf[0..], base);
    const r = resident.open("z98drop", TASKS[0..]) catch return EXIT_FAIL;
    showQr(r);
    runQrLoop(r);
    resident.close(r);
    drop.shutdown(&g_drop);
    return EXIT_OK;
}

pub fn main(argc: i32, argv: [*][*]u8) void {
    os.initArgs(argc, argv);
    var arena = arena_mod.init(g_arena_buf[0..]);
    const base = writableBase(&arena);
    if (base.len == 0) os.exit(EXIT_FAIL);
    var want_qr = false;
    var i: usize = 1;
    while (i < os.argc()) : (i += 1) {
        if (eq(os.argv(i), "--qr")) want_qr = true;
    }
    if (want_qr) {
        const code = runQr(base);
        os.exit(code);
    }
    run(base);
}
