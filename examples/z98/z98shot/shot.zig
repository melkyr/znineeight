// shot.zig -- z98shot capture/pixel-source/BMP/path83 writer core.
//
// Public entry points are shared with the resident hub so there is one shot
// writer implementation. Z98 subset only; direct imports (no std barrel except
// std).

const std = @import("std");
const arena_mod = @import("std_arena.zig");
const file_mod = @import("std_file.zig");
const bmp = @import("std_bmp.zig");
const cap = @import("std_gdi_capture.zig");
const pixel_source = @import("../common/pixel_source.zig");
const pixel_win = @import("../common/pixel_source_win.zig");
const path83 = @import("std_path83.zig");
const shell = @import("std_shell.zig");

pub const SHOT_NAME: []const u8 = "SHOT.BMP";
pub const DEFAULT_OUTDIR: []const u8 = "C:\\OUTBOX";
pub const MAX_DELAY_MS: u32 = 30000;

const ROW_BUF: usize = 8192 * 3 + 3;

pub const ShotError = error{
    OutDirFailed,
    PathFailed,
    CaptureFailed,
    WriteFailed,
};

pub const ShotConfig = struct {
    outdir: []const u8,
    delay_ms: u32,
    cursor: bool,
    pnm: ?[]const u8,
};

var g_row_buf: [ROW_BUF]u8 = undefined;

fn writePixelSource(src: pixel_source.PixelSource, arena: *arena_mod.Arena, path: []const u8) ShotError!void {
    var f = file_mod.open(arena, path, file_mod.Mode.Write) catch return error.WriteFailed;
    var w: bmp.BmpWriter = undefined;
    w.file = &f;

    var ok = true;
    var width: i32 = 0;
    var height: i32 = 0;
    if (!src.size(src.ctx, &width, &height)) ok = false;
    if (ok and (width <= 0 or height <= 0)) ok = false;
    if (ok) {
        const row_rgb64: u64 = @intCast(u64, width) * 3;
        const stride64: u64 = ((row_rgb64 + 3) / 4) * 4;
        if (stride64 > @intCast(u64, ROW_BUF)) ok = false;
    }
    if (ok) {
        bmp.write24Header(&w, width, height) catch {
            ok = false;
        };
    }
    if (ok and @intCast(u64, w.row_stride) > @intCast(u64, ROW_BUF)) ok = false;

    if (ok) {
        const rgb_len: usize = @intCast(usize, width) * 3;
        const row_len: usize = @intCast(usize, w.row_stride);
        var y: i32 = height - 1;
        while (ok and y >= 0) : (y -= 1) {
            if (!src.row(src.ctx, y, g_row_buf[0..rgb_len])) {
                ok = false;
                break;
            }
            var i: usize = 0;
            while (i < rgb_len) : (i += 3) {
                const t = g_row_buf[i];
                g_row_buf[i] = g_row_buf[i + 2];
                g_row_buf[i + 2] = t;
            }
            i = rgb_len;
            while (i < row_len) : (i += 1) g_row_buf[i] = 0;
            bmp.writeRow(&w, g_row_buf[0..row_len]) catch {
                ok = false;
            };
        }
    }

    if (ok) {
        bmp.finish(&w) catch {
            ok = false;
        };
    }
    file_mod.close(&f);

    if (!ok) {
        file_mod.remove(path) catch {};
        return error.WriteFailed;
    }
}

fn reserveShotPath(outdir: []const u8, out_path: []u8) ShotError!usize {
    if (outdir.len == 0) return error.PathFailed;
    shell.ensureDir(outdir) catch return error.OutDirFailed;

    var i: usize = 0;
    while (i < out_path.len) : (i += 1) out_path[i] = 0;
    path83.reserveUnique(outdir, SHOT_NAME, out_path) catch return error.PathFailed;

    var path_len: usize = 0;
    while (path_len < out_path.len and out_path[path_len] != 0) : (path_len += 1) {}
    if (path_len == 0) return error.PathFailed;
    return path_len;
}

pub fn writeShot(arena: *arena_mod.Arena, outdir: []const u8, use_cursor: bool, out_path: []u8) ShotError!usize {
    const path_len = try reserveShotPath(outdir, out_path);

    var screen = pixel_win.openScreen(arena) catch return error.CaptureFailed;

    if (use_cursor) {
        cap.drawCursor(&screen.capture) catch |e| {
            if (e != error.CursorFailed) {
                pixel_win.close(&screen);
                return error.CaptureFailed;
            }
        };
    }

    const src = pixel_win.pixelSource(&screen);
    var wrote = true;
    writePixelSource(src, arena, out_path[0..path_len]) catch {
        wrote = false;
    };
    pixel_win.close(&screen);
    if (!wrote) return error.WriteFailed;
    return path_len;
}

pub fn writeShotPnm(arena: *arena_mod.Arena, pnm_path: []const u8, outdir: []const u8, out_path: []u8) ShotError!usize {
    const path_len = try reserveShotPath(outdir, out_path);

    var pnm = pixel_source.openPnm(arena, pnm_path) catch return error.CaptureFailed;
    const src = pixel_source.pixelSource(&pnm);
    var wrote = true;
    writePixelSource(src, arena, out_path[0..path_len]) catch {
        wrote = false;
    };
    pixel_source.close(&pnm);
    if (!wrote) return error.WriteFailed;
    return path_len;
}
