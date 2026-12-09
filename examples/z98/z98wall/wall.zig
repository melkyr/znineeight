// wall.zig — z98wall composition policy, local-date calendar, BMP output.
//
// The app owns the wallpaper style policy (spec §5/§8.2): z98wall composes with
// FILL (cover the screen, center-crop the overflow) so a screen-sized BMP never
// depends on Windows stretching. The overlay is a top-right calendar drawn with
// std_image's 8x16 font. The date comes from main.zig's GetLocalTime; wall.zig
// stays headless/native-testable and takes a Date. The optional credit line
// comes from wall.ini `credit=` (default empty).
//
// Calendar policy (documented in README.md/WIN98.md):
//   scale  = 1 when screen width <= 800, else 2;
//   margin = max(8, width/64) (integer division);
//   right  = width - margin;
//   title  = uppercase month name + year, right-aligned at the top margin;
//   header = `S M T W T F S` (Sunday start), one label per column;
//   grid   = 7 columns x 6 rows, cell 20*scale x 18*scale, right-aligned;
//   today  = filled white disc (r=9*scale) with the day number transparent
//            (cell snapshot -> disc -> restore glyph pixels from the snapshot);
//   credit = optional line 2*scale under the grid, right-aligned, same scale.
//
// This module is headless/native-testable: it imports only std_image, std_bmp,
// and std_file (no Windows calls). main.zig owns decode, GPA stages, screen
// metrics, local time, and std_shell.setWallpaper.

const std = @import("std");
const arena_mod = @import("std_arena.zig");
const image = @import("std_image.zig");
const bmp = @import("std_bmp.zig");
const file_mod = @import("std_file.zig");

// FILL = cover/crop. FIT (letterbox) is the documented alternative; the app
// selects FILL for wallpaper.
pub const MODE: u8 = image.FILL;

pub const WATERMARK_RGB: u32 = 0x00FFFFFF;
pub const WATERMARK_ALPHA: u8 = 255;

// Widest screen in the M3 matrix (1600) at 24 bpp, 4-byte padded.
pub const MAX_ROW_BYTES: usize = ((1600 * 24 + 31) / 32) * 4;

const MAX_CELL_W: i32 = 40;
const MAX_CELL_H: i32 = 36;
const MAX_CELL_BYTES: usize = 40 * 36 * 4;

pub const Date = struct {
    year: i32,
    month: i32,
    day: i32,
};

pub const Layout = struct {
    scale: i32,
    margin: i32,
    right: i32,
    title_x: i32,
    title_y: i32,
    header_y: i32,
    grid_x: i32,
    grid_y: i32,
    cell_w: i32,
    cell_h: i32,
    credit_y: i32,
};

pub const WallError = error{ OpenFailed, WriteFailed, InvalidSize, OutOfMemory };

const MONTH_NAMES = [_][]const u8{
    "JANUARY", "FEBRUARY", "MARCH", "APRIL", "MAY", "JUNE",
    "JULY", "AUGUST", "SEPTEMBER", "OCTOBER", "NOVEMBER", "DECEMBER",
};

const WEEKDAY_LETTERS = [_]u8{ 'S', 'M', 'T', 'W', 'T', 'F', 'S' };

pub fn calendarScale(w: i32) i32 {
    if (w <= 800) return 1;
    return 2;
}

pub fn calendarMargin(w: i32) i32 {
    const m: i32 = w / 64;
    if (m < 8) return 8;
    return m;
}

// --- decode scale policy ----------------------------------------------------
//
// Same ordered search as z98view Task 10: full, 1/2, 1/4, 1/8; choose the first
// scale whose output covers the screen target and fits max_px, else the least
// reduction that fits. Wallpaper always composes to the screen with FILL, so
// every candidate also pays the fitCrop first-pass intermediate
// (nw * src.h * 4). Exhaustion is classified: no scale under max_px is
// too_large; scales that fit max_px but exhaust the scratch/24 MB budget are
// out_of_memory.

pub const SelectStatus = enum(u8) { ok = 0, too_large = 1, out_of_memory = 2 };

pub const ScaleChoice = struct {
    status: SelectStatus,
    denom: i32,
    w: i32,
    h: i32,
};

pub const PngChoice = struct {
    status: SelectStatus,
    w: i32,
    h: i32,
    downscale: bool,
};

pub fn scaledDims(src_w: i32, src_h: i32, denom: i32) image.Dim {
    return image.Dim{
        .w = (src_w + denom - 1) / denom,
        .h = (src_h + denom - 1) / denom,
    };
}

// Mirror fitCrop's FILL first pass: boxH and bilinearH both allocate
// nw * src.h * 4 in the fit scratch arena. A copy (nw/nh equal to the source)
// allocates nothing.
pub fn composeScratchBytes(src_w: i32, src_h: i32, dw: i32, dh: i32) i64 {
    const lhs: i64 = @intCast(i64, src_w) * @intCast(i64, dh);
    const rhs: i64 = @intCast(i64, src_h) * @intCast(i64, dw);
    var nw: i32 = 0;
    var nh: i32 = 0;
    if (lhs > rhs) {
        nh = dh;
        nw = @intCast(i32, (@intCast(i64, src_w) * @intCast(i64, dh)) / @intCast(i64, src_h));
    } else {
        nw = dw;
        nh = @intCast(i32, (@intCast(i64, src_h) * @intCast(i64, dw)) / @intCast(i64, src_w));
    }
    if (nw < dw) nw = dw;
    if (nh < dh) nh = dh;
    if (nw == src_w and nh == src_h) return 0;
    return @intCast(i64, nw) * @intCast(i64, src_h) * 4;
}

fn jpegCandidateValid(src_w: i32, src_h: i32, tgt_w: i32, tgt_h: i32,
    denom: i32, max_px: i32, scratch_bytes: usize, need_cover: bool) bool {
    const d = scaledDims(src_w, src_h, denom);
    const out_px: i64 = @intCast(i64, d.w) * @intCast(i64, d.h);
    if (out_px > @intCast(i64, max_px)) return false;
    if (need_cover and !(d.w >= tgt_w and d.h >= tgt_h)) return false;
    const scratch = composeScratchBytes(d.w, d.h, tgt_w, tgt_h);
    if (scratch > @intCast(i64, scratch_bytes)) return false;
    return true;
}

fn jpegMaxPixelsOk(src_w: i32, src_h: i32, denom: i32, max_px: i32) bool {
    const d = scaledDims(src_w, src_h, denom);
    const out_px: i64 = @intCast(i64, d.w) * @intCast(i64, d.h);
    return out_px <= @intCast(i64, max_px);
}

pub fn chooseJpegScale(src_w: i32, src_h: i32, tgt_w: i32, tgt_h: i32,
    max_px: i32, scratch_bytes: usize) ScaleChoice {
    const denoms = [_]i32{ 1, 2, 4, 8 };
    var i: usize = 0;
    while (i < 4) : (i += 1) {
        if (jpegCandidateValid(src_w, src_h, tgt_w, tgt_h, denoms[i],
            max_px, scratch_bytes, true)) {
            const d = scaledDims(src_w, src_h, denoms[i]);
            return ScaleChoice{ .status = .ok, .denom = denoms[i], .w = d.w, .h = d.h };
        }
    }
    var max_px_fit_any = false;
    i = 0;
    while (i < 4) : (i += 1) {
        if (jpegMaxPixelsOk(src_w, src_h, denoms[i], max_px)) max_px_fit_any = true;
        if (jpegCandidateValid(src_w, src_h, tgt_w, tgt_h, denoms[i],
            max_px, scratch_bytes, false)) {
            const d = scaledDims(src_w, src_h, denoms[i]);
            return ScaleChoice{ .status = .ok, .denom = denoms[i], .w = d.w, .h = d.h };
        }
    }
    if (max_px_fit_any) {
        return ScaleChoice{ .status = .out_of_memory, .denom = 0, .w = 0, .h = 0 };
    }
    return ScaleChoice{ .status = .too_large, .denom = 0, .w = 0, .h = 0 };
}

pub fn choosePngScale(src_w: i32, src_h: i32, tgt_w: i32, tgt_h: i32,
    max_px: i32) PngChoice {
    var dw = tgt_w;
    var dh = tgt_h;
    if (dw > src_w) dw = src_w;
    if (dh > src_h) dh = src_h;
    if (dw == src_w and dh == src_h) {
        return PngChoice{ .status = .ok, .w = dw, .h = dh, .downscale = false };
    }
    const out_px: i64 = @intCast(i64, dw) * @intCast(i64, dh);
    if (out_px > @intCast(i64, max_px)) {
        return PngChoice{ .status = .too_large, .w = 0, .h = 0, .downscale = false };
    }
    return PngChoice{ .status = .ok, .w = dw, .h = dh, .downscale = true };
}

fn isLeapYear(y: i32) bool {
    if (y % 4 != 0) return false;
    if (y % 100 != 0) return true;
    return y % 400 == 0;
}

pub fn daysInMonth(y: i32, m: i32) i32 {
    if (m == 1 or m == 3 or m == 5 or m == 7 or m == 8 or m == 10 or m == 12) return 31;
    if (m == 4 or m == 6 or m == 9 or m == 11) return 30;
    if (m == 2) {
        if (isLeapYear(y)) return 29;
        return 28;
    }
    return 0;
}

// Howard Hinnant days_from_civil, matching std_time's public helper. Kept local
// so wall.zig imports no OS/PAL module; the calendar only needs the weekday of
// the first of the month.
fn daysFromCivil(y_in: i32, m_in: i32, d_in: i32) i64 {
    var y: i64 = @intCast(i64, y_in);
    const m: i64 = @intCast(i64, m_in);
    const d: i64 = @intCast(i64, d_in);
    if (m <= 2) y -= 1;
    const era = if (y >= 0) y / 400 else (y - 399) / 400;
    const yoe = y - era * 400;
    var mp = m - 3;
    if (m <= 2) mp = m + 9;
    const doy = (153 * mp + 2) / 5 + d - 1;
    const doe = yoe * 365 + yoe / 4 - yoe / 100 + doy;
    return era * 146097 + doe - 719468;
}

// 0 = Sunday .. 6 = Saturday.
pub fn firstWeekday(y: i32, m: i32) i32 {
    const days = daysFromCivil(y, m, 1);
    var w: i64 = (days + 4) % 7;
    if (w < 0) w += 7;
    return @intCast(i32, w);
}

// Uppercase `MONTH YYYY` in `out`; returns the written slice.
pub fn monthTitle(date: Date, out: []u8) []const u8 {
    var mi: i32 = date.month - 1;
    if (mi < 0 or mi > 11) mi = 0;
    const name = MONTH_NAMES[@intCast(usize, mi)];
    var n: usize = 0;
    while (n < name.len and n < out.len) : (n += 1) out[n] = name[n];
    if (n < out.len) {
        out[n] = ' ';
        n += 1;
    }
    var y: i32 = date.year;
    if (y < 0) y = 0;
    if (y > 9999) y = 9999;
    var div: i32 = 1000;
    while (div > 0) : (div = div / 10) {
        if (n < out.len) {
            const d: i32 = (y / div) % 10;
            out[n] = @intCast(u8, '0' + d);
            n += 1;
        }
    }
    return out[0..n];
}

// Day number as 1 or 2 digits.
fn dayText(day: i32, out: []u8) []const u8 {
    var d: i32 = day;
    if (d < 1) d = 1;
    if (d > 99) d = 99;
    if (d < 10) {
        out[0] = @intCast(u8, '0' + d);
        return out[0..1];
    }
    out[0] = @intCast(u8, '0' + (d / 10) % 10);
    out[1] = @intCast(u8, '0' + d % 10);
    return out[0..2];
}

pub fn calendarLayout(w: i32, date: Date) Layout {
    const scale = calendarScale(w);
    const margin = calendarMargin(w);
    const right = w - margin;
    const cell_w = 20 * scale;
    const cell_h = 18 * scale;
    const grid_x = right - 7 * cell_w;
    const title_y = margin;
    const header_y = title_y + 16 * scale;
    const grid_y = header_y + 16 * scale;
    const credit_y = grid_y + 6 * cell_h + 2 * scale;
    var title_buf: [24]u8 = undefined;
    const title = monthTitle(date, title_buf[0..]);
    const title_x = right - @intCast(i32, title.len) * 8 * scale;
    return Layout{
        .scale = scale,
        .margin = margin,
        .right = right,
        .title_x = title_x,
        .title_y = title_y,
        .header_y = header_y,
        .grid_x = grid_x,
        .grid_y = grid_y,
        .cell_w = cell_w,
        .cell_h = cell_h,
        .credit_y = credit_y,
    };
}

fn drawDisc(out: image.Image, cx: i32, cy: i32, r: i32) void {
    var dy: i32 = -r;
    while (dy <= r) : (dy += 1) {
        var dx: i32 = -r;
        while (dx <= r) : (dx += 1) {
            if (dx * dx + dy * dy > r * r) continue;
            const px: i32 = cx + dx;
            const py: i32 = cy + dy;
            if (px < 0 or px >= out.w or py < 0 or py >= out.h) continue;
            const off: usize = @intCast(usize, py) * out.stride + @intCast(usize, px) * 4;
            out.pixels[off] = 0xFF;
            out.pixels[off + 1] = 0xFF;
            out.pixels[off + 2] = 0xFF;
            out.pixels[off + 3] = 0xFF;
        }
    }
}

// Copy a cell into a tightly packed cw*4 snapshot before the disc is drawn.
fn snapshotCell(out: image.Image, x0: i32, y0: i32, cw: i32, ch: i32,
    snap: []u8) void {
    if (cw <= 0 or ch <= 0) return;
    const need: usize = @intCast(usize, cw) * @intCast(usize, ch) * 4;
    if (snap.len < need) return;
    var y: i32 = 0;
    while (y < ch) : (y += 1) {
        var x: i32 = 0;
        while (x < cw) : (x += 1) {
            const px: i32 = x0 + x;
            const py: i32 = y0 + y;
            const dst: usize = (@intCast(usize, y) * @intCast(usize, cw)
                + @intCast(usize, x)) * 4;
            if (px < 0 or px >= out.w or py < 0 or py >= out.h) {
                snap[dst] = 0;
                snap[dst + 1] = 0;
                snap[dst + 2] = 0;
                snap[dst + 3] = 0;
                continue;
            }
            const src: usize = @intCast(usize, py) * out.stride + @intCast(usize, px) * 4;
            snap[dst] = out.pixels[src];
            snap[dst + 1] = out.pixels[src + 1];
            snap[dst + 2] = out.pixels[src + 2];
            snap[dst + 3] = out.pixels[src + 3];
        }
    }
}

// Restore only the glyph pixels from the pre-disc snapshot so the day number
// shows the wallpaper through the white disc; the disc remains elsewhere.
fn restoreGlyph(out: image.Image, snap: []const u8, x0: i32, y0: i32,
    cw: i32, ch: i32, x: i32, y: i32, text: []const u8, scale: i32) void {
    if (cw <= 0 or ch <= 0 or scale <= 0) return;
    const need: usize = @intCast(usize, cw) * @intCast(usize, ch) * 4;
    if (snap.len < need) return;
    var ci: usize = 0;
    while (ci < text.len) : (ci += 1) {
        var code: u8 = text[ci];
        if (code < 32 or code > 126) code = 32;
        const gi: usize = @intCast(usize, code - 32);
        var gy: i32 = 0;
        while (gy < 16) : (gy += 1) {
            const bits: u8 = image.GLYPHS[gi][@intCast(usize, gy)];
            if (bits == 0) continue;
            var mask: u8 = 0x80;
            var gx: i32 = 0;
            while (gx < 8) : (gx += 1) {
                if ((bits & mask) != 0) {
                    var sy: i32 = 0;
                    while (sy < scale) : (sy += 1) {
                        var sx: i32 = 0;
                        while (sx < scale) : (sx += 1) {
                            const px: i32 = x + @intCast(i32, ci) * 8 * scale
                                + gx * scale + sx;
                            const py: i32 = y + gy * scale + sy;
                            if (px < 0 or px >= out.w or py < 0 or py >= out.h) continue;
                            const rx: i32 = px - x0;
                            const ry: i32 = py - y0;
                            if (rx < 0 or rx >= cw or ry < 0 or ry >= ch) continue;
                            const src: usize = (@intCast(usize, ry) * @intCast(usize, cw)
                                + @intCast(usize, rx)) * 4;
                            const dst: usize = @intCast(usize, py) * out.stride
                                + @intCast(usize, px) * 4;
                            out.pixels[dst] = snap[src];
                            out.pixels[dst + 1] = snap[src + 1];
                            out.pixels[dst + 2] = snap[src + 2];
                            out.pixels[dst + 3] = snap[src + 3];
                        }
                    }
                }
                mask = mask >> 1;
            }
        }
    }
}

fn drawCalendar(out: image.Image, date: Date, credit: []const u8,
    snap_buf: []u8) void {
    const l = calendarLayout(out.w, date);
    var title_buf: [24]u8 = undefined;
    const title = monthTitle(date, title_buf[0..]);
    image.drawText8x16(out.pixels, out.w, out.h, out.stride,
        l.title_x, l.title_y, title, l.scale, WATERMARK_RGB, WATERMARK_ALPHA);

    var col: i32 = 0;
    while (col < 7) : (col += 1) {
        var letter: [1]u8 = undefined;
        letter[0] = WEEKDAY_LETTERS[@intCast(usize, col)];
        const hx: i32 = l.grid_x + col * l.cell_w + (l.cell_w - 8 * l.scale) / 2;
        image.drawText8x16(out.pixels, out.w, out.h, out.stride,
            hx, l.header_y, letter[0..], l.scale,
            WATERMARK_RGB, WATERMARK_ALPHA);
    }

    const days = daysInMonth(date.year, date.month);
    const first = firstWeekday(date.year, date.month);
    var day: i32 = 1;
    while (day <= days) : (day += 1) {
        const index: i32 = first + day - 1;
        const row: i32 = index / 7;
        const col2: i32 = index % 7;
        const cell_x: i32 = l.grid_x + col2 * l.cell_w;
        const cell_y: i32 = l.grid_y + row * l.cell_h;
        var day_buf: [2]u8 = undefined;
        const text = dayText(day, day_buf[0..]);
        const text_w: i32 = @intCast(i32, text.len) * 8 * l.scale;
        const dx: i32 = cell_x + (l.cell_w - text_w) / 2;
        const dy: i32 = cell_y + (l.cell_h - 16 * l.scale) / 2;
        if (day == date.day) {
            snapshotCell(out, cell_x, cell_y, l.cell_w, l.cell_h, snap_buf);
            const cx: i32 = cell_x + l.cell_w / 2;
            const cy: i32 = cell_y + l.cell_h / 2;
            drawDisc(out, cx, cy, 9 * l.scale);
            restoreGlyph(out, snap_buf, cell_x, cell_y, l.cell_w, l.cell_h,
                dx, dy, text, l.scale);
        } else {
            image.drawText8x16(out.pixels, out.w, out.h, out.stride,
                dx, dy, text, l.scale, WATERMARK_RGB, WATERMARK_ALPHA);
        }
    }

    if (credit.len != 0) {
        const credit_w: i32 = @intCast(i32, credit.len) * 8 * l.scale;
        const credit_x: i32 = l.right - credit_w;
        image.drawText8x16(out.pixels, out.w, out.h, out.stride,
            credit_x, l.credit_y, credit, l.scale,
            WATERMARK_RGB, WATERMARK_ALPHA);
    }
}

// Fit/fill the decoded image to exactly screen_w x screen_h and stamp the
// top-right calendar. `arena` receives the composed screen image; `scratch` is
// the single fit intermediate.
pub fn compose(screen_w: i32, screen_h: i32, src: image.Image, date: Date,
    credit: []const u8, arena: *arena_mod.Arena, scratch: *arena_mod.Arena) image.ImageError!image.Image {
    const out = try image.fitCrop(src, screen_w, screen_h, MODE, arena, scratch);
    // The largest calendar cell snapshot (40x36 RGBA = 5760 B) comes from the
    // compose arena, which has room for the screen image plus this overlay; the
    // fit scratch may already be full of the intermediate.
    const snap = arena_mod.alloc(arena, MAX_CELL_BYTES) catch return error.OutOfMemory;
    drawCalendar(out, date, credit, snap[0..MAX_CELL_BYTES]);
    return out;
}


// Stream a bottom-up 24-bit BI_RGB BMP (40-byte BITMAPINFOHEADER, offset 54,
// rows written bottom-to-top) from an RGBA8 image. Only one row lives in
// `row_buf`, so the full BMP never coexists with the screen image.
pub fn writeBmp(path: []const u8, img: image.Image, row_buf: []u8,
    arena: *arena_mod.Arena) WallError!void {
    const stride64: i64 = ((@intCast(i64, img.w) * 24 + 31) / 32) * 4;
    if (img.w <= 0 or img.h <= 0 or stride64 <= 0) return error.InvalidSize;
    if (@intCast(usize, stride64) > row_buf.len) return error.InvalidSize;
    const stride: usize = @intCast(usize, stride64);

    var file = file_mod.open(arena, path, file_mod.Mode.Write) catch {
        return error.OpenFailed;
    };
    var w = bmp.BmpWriter{
        .file = &file,
        .width = 0,
        .height = 0,
        .bpp = 0,
        .row_stride = 0,
        .rows_written = 0,
    };
    bmp.write24Header(&w, img.w, img.h) catch {
        file_mod.close(&file);
        file_mod.remove(path) catch {};
        return error.WriteFailed;
    };

    var y: i32 = img.h - 1;
    while (y >= 0) : (y -= 1) {
        const srow: usize = @intCast(usize, y) * img.stride;
        var x: i32 = 0;
        while (x < img.w) : (x += 1) {
            const off: usize = srow + @intCast(usize, x) * 4;
            const dst: usize = @intCast(usize, x) * 3;
            row_buf[dst] = img.pixels[off + 2];
            row_buf[dst + 1] = img.pixels[off + 1];
            row_buf[dst + 2] = img.pixels[off];
        }
        var p: usize = @intCast(usize, img.w) * 3;
        while (p < stride) : (p += 1) row_buf[p] = 0;
        bmp.writeRow(&w, row_buf[0..stride]) catch {
            file_mod.close(&file);
            file_mod.remove(path) catch {};
            return error.WriteFailed;
        };
    }

    bmp.finish(&w) catch {
        file_mod.close(&file);
        file_mod.remove(path) catch {};
        return error.WriteFailed;
    };
    file_mod.close(&file);
}
