// compose_test.zig — native composition gate for examples/z98/z98wall.
//
// No std_gfx and no Windows call: this test stays headless on Linux. For each
// screen size in the M3 matrix (640x480, 800x600, 1024x768, 1280x1024,
// 1600x1200) it composes a solid-source image with the app's real FILL policy
// and top-right calendar layout, then asserts:
//   * the composed image is exactly screen-sized (RGBA8 stride w*4);
//   * the calendar scale is 1x at width <=800 and 2x above that;
//   * margin/right/grid/title/header/credit bounds match the documented policy;
//   * the month/year title is uppercase and right-aligned in the top-right;
//   * the `S M T W T F S` header has one drawn cell per column;
//   * every day 1..N lands in the correct weekday cell for the fixed date;
//   * today's cell has a filled white disc with a transparent day number;
//   * an empty credit leaves the band clean and a non-empty credit is
//     right-aligned under the calendar;
//   * the streamed 24-bit bottom-up BMP header is exactly screen-sized.
//
// It also pins the decode-scale policy shared with z98view (Task 10): ordered
// full/1/2/1/4/1/8 JPEG selection with FILL compose-scratch accounting, PNG
// row-downscale to min(screen, source) per axis, the 4000x2000 -> 1/4 scratch
// case, and the too-large vs scratch-only out-of-memory classification. Two
// scaled-source cases (1000x750 @1600x1200 and 1500x1000 @1024x768) compose
// through the unchanged FILL calendar overlay and assert the exact BMP header.
//
// Fixed dates cover a 31-day month, a 30-day month, February 2024 (leap, 29),
// and Sunday-start alignment (2023-01-01 and 2010-08-01 both start Sunday).
//
// The 1600x1200 case also asserts the stage budget: decoded image + composed
// screen + one full-size fit intermediate <= 24,000,000 B live, and the fit
// scratch arena stays within its 8,000,000 B cap. The compose output arena is
// the app's 8,000,000 B COMPOSE_BYTES, which leaves room for the 5760 B
// calendar cell snapshot on top of a full 1600x1200 screen image.
//
// Optional argv[1] is the BMP path to write/read back (default
// wall_compose.bmp in the current directory); it is removed at the end.
//
// GREEN: prints `compose_test ok`, exits 0.

const std = @import("std");
const arena_mod = @import("std_arena.zig");
const image = @import("std_image.zig");
const f = @import("std_file.zig");
const wall = @import("../wall.zig");

const MAX_W: i32 = 1600;
const MAX_H: i32 = 1200;
const MAX_BYTES: usize = 1600 * 1200 * 4;
const COMPOSE_BYTES: usize = 8000000;
const FIT_SCRATCH_BYTES: usize = 8000000;
const LIVE_BUDGET: usize = 24000000;
const DECODE_MAX_PIXELS: i32 = 2000000;

const PIX_R: u8 = 0x40;
const PIX_G: u8 = 0x80;
const PIX_B: u8 = 0xC0;
const PIX_A: u8 = 0xFF;

const Case = struct {
    w: i32,
    h: i32,
    scale: i32,
    margin: i32,
    date: wall.Date,
    title: []const u8,
    credit: []const u8,
    days: i32,
    first_weekday: i32,
};

// Expected values are the documented policy, written out independently of the
// wall.zig helpers so a layout regression fails the gate.
//   scale   = 1 for w <= 800, else 2
//   margin  = max(8, w/64)
//   cell    = 20*scale x 18*scale; grid = 7 columns x 6 rows
//   title   = margin from the top, right-aligned to w - margin
//   header  = 16*scale below the title, one centered label per column
//   grid    = 16*scale below the header
//   credit  = 2*scale below the grid, right-aligned
const CASES = [_]Case{
    .{
        .w = 640, .h = 480, .scale = 1, .margin = 10,
        .date = wall.Date{ .year = 1998, .month = 6, .day = 25 },
        .title = "JUNE 1998", .credit = "", .days = 30, .first_weekday = 1,
    },
    .{
        .w = 800, .h = 600, .scale = 1, .margin = 12,
        .date = wall.Date{ .year = 1998, .month = 7, .day = 31 },
        .title = "JULY 1998", .credit = "Z98 P5-M3", .days = 31, .first_weekday = 3,
    },
    .{
        .w = 1024, .h = 768, .scale = 2, .margin = 16,
        .date = wall.Date{ .year = 2024, .month = 2, .day = 29 },
        .title = "FEBRUARY 2024", .credit = "LEAP DAY", .days = 29, .first_weekday = 4,
    },
    .{
        .w = 1280, .h = 1024, .scale = 2, .margin = 20,
        .date = wall.Date{ .year = 2023, .month = 1, .day = 15 },
        .title = "JANUARY 2023", .credit = "", .days = 31, .first_weekday = 0,
    },
    .{
        .w = 1600, .h = 1200, .scale = 2, .margin = 25,
        .date = wall.Date{ .year = 2010, .month = 8, .day = 1 },
        .title = "AUGUST 2010", .credit = "Z98 P5-M4", .days = 31, .first_weekday = 0,
    },
};

var g_src: [MAX_BYTES]u8 = undefined;
// The compose output arena matches main.zig COMPOSE_BYTES so the screen image
// plus the 5760 B calendar snapshot fit as they do in the app.
var g_out: [COMPOSE_BYTES]u8 = undefined;
var g_scratch: [FIT_SCRATCH_BYTES]u8 = undefined;
var g_row: [wall.MAX_ROW_BYTES]u8 = undefined;
var g_fail: u32 = 0;

fn ck(what: []const u8, cond: bool) void {
    std.io.write(what);
    if (cond) {
        std.io.write(" 1\n");
    } else {
        std.io.write(" 0\n");
        g_fail += 1;
    }
}

fn eq(a: []const u8, b: []const u8) bool {
    return std.str.eql(a, b);
}

fn le16(b: []const u8, off: usize) u16 {
    var v: u16 = @intCast(u16, b[off]);
    v = v | (@intCast(u16, b[off + 1]) << 8);
    return v;
}

fn le32(b: []const u8, off: usize) u32 {
    var v: u32 = @intCast(u32, b[off]);
    v = v | (@intCast(u32, b[off + 1]) << 8);
    v = v | (@intCast(u32, b[off + 2]) << 16);
    v = v | (@intCast(u32, b[off + 3]) << 24);
    return v;
}

fn fillSrc(w: i32, h: i32) image.Image {
    const stride: usize = @intCast(usize, w) * 4;
    const n: usize = stride * @intCast(usize, h);
    var i: usize = 0;
    while (i < n) : (i += 4) {
        g_src[i] = PIX_R;
        g_src[i + 1] = PIX_G;
        g_src[i + 2] = PIX_B;
        g_src[i + 3] = PIX_A;
    }
    return image.Image{
        .w = w,
        .h = h,
        .stride = stride,
        .pixels = g_src[0..n],
        .fmt = image.RGBA8,
    };
}

fn isSolid(im: image.Image, x: i32, y: i32) bool {
    const off: usize = @intCast(usize, y) * im.stride + @intCast(usize, x) * 4;
    return im.pixels[off] == PIX_R and im.pixels[off + 1] == PIX_G and
        im.pixels[off + 2] == PIX_B and im.pixels[off + 3] == PIX_A;
}

fn isWhite(im: image.Image, x: i32, y: i32) bool {
    const off: usize = @intCast(usize, y) * im.stride + @intCast(usize, x) * 4;
    return im.pixels[off] == 0xFF and im.pixels[off + 1] == 0xFF and
        im.pixels[off + 2] == 0xFF and im.pixels[off + 3] == 0xFF;
}

fn countWhite(im: image.Image, x0: i32, y0: i32, cw: i32, ch: i32) i32 {
    var n: i32 = 0;
    var y: i32 = y0;
    while (y < y0 + ch) : (y += 1) {
        if (y < 0 or y >= im.h) continue;
        var x: i32 = x0;
        while (x < x0 + cw) : (x += 1) {
            if (x < 0 or x >= im.w) continue;
            if (isWhite(im, x, y)) n += 1;
        }
    }
    return n;
}

fn countSolid(im: image.Image, x0: i32, y0: i32, cw: i32, ch: i32) i32 {
    var n: i32 = 0;
    var y: i32 = y0;
    while (y < y0 + ch) : (y += 1) {
        if (y < 0 or y >= im.h) continue;
        var x: i32 = x0;
        while (x < x0 + cw) : (x += 1) {
            if (x < 0 or x >= im.w) continue;
            if (isSolid(im, x, y)) n += 1;
        }
    }
    return n;
}

fn dayDigits(day: i32) i32 {
    if (day < 10) return 1;
    return 2;
}

fn writeBmpCheck(path: []const u8, img: image.Image, c: Case) void {
    var wstore: [1]u8 = undefined;
    var warena = arena_mod.init(wstore[0..]);
    wall.writeBmp(path, img, g_row[0..], &warena) catch {
        ck("bmp_write", false);
        return;
    };

    var rstore: [1]u8 = undefined;
    var rarena = arena_mod.init(rstore[0..]);
    var file = f.open(&rarena, path, f.Mode.Read) catch {
        ck("bmp_open", false);
        return;
    };
    var hdr: [54]u8 = undefined;
    const got = f.read(&file, hdr[0..]) catch {
        f.close(&file);
        ck("bmp_read", false);
        return;
    };
    f.close(&file);

    ck("bmp_header_len", got == 54);
    ck("bmp_magic", hdr[0] == 'B' and hdr[1] == 'M');
    ck("bmp_offbits", le32(hdr[0..], 10) == 54);
    ck("bmp_infosize", le32(hdr[0..], 14) == 40);
    ck("bmp_width", le32(hdr[0..], 18) == @intCast(u32, c.w));
    ck("bmp_height", le32(hdr[0..], 22) == @intCast(u32, c.h));
    ck("bmp_planes", le16(hdr[0..], 26) == 1);
    ck("bmp_bpp", le16(hdr[0..], 28) == 24);
    ck("bmp_compression", le32(hdr[0..], 30) == 0);
    const stride: u32 = ((@intCast(u32, c.w) * 24 + 31) / 32) * 4;
    ck("bmp_imagesize", le32(hdr[0..], 34) == stride * @intCast(u32, c.h));
}

fn checkBudget(out: image.Image, scratch_used: usize) void {
    const decoded: usize = MAX_BYTES;
    const screen: usize = out.pixels.len;
    const intermediate: usize = MAX_BYTES;
    const live: usize = decoded + screen + intermediate;
    ck("scratch_cap", scratch_used <= FIT_SCRATCH_BYTES);
    ck("stage_budget", live <= LIVE_BUDGET);
    std.io.write("compose_test stage live=");
    std.io.printInt(@intCast(i32, live));
    std.io.write("\n");
}

fn checkLayout(c: Case, layout: wall.Layout) void {
    const right: i32 = c.w - c.margin;
    const cell_w: i32 = 20 * c.scale;
    const cell_h: i32 = 18 * c.scale;
    const grid_w: i32 = 7 * cell_w;
    const grid_x: i32 = right - grid_w;
    const title_y: i32 = c.margin;
    const header_y: i32 = title_y + 16 * c.scale;
    const grid_y: i32 = header_y + 16 * c.scale;
    const grid_bottom: i32 = grid_y + 6 * cell_h;
    const credit_y: i32 = grid_bottom + 2 * c.scale;
    const title_x: i32 = right - @intCast(i32, c.title.len) * 8 * c.scale;

    ck("scale", wall.calendarScale(c.w) == c.scale);
    ck("layout_scale", layout.scale == c.scale);
    ck("margin", wall.calendarMargin(c.w) == c.margin);
    ck("layout_margin", layout.margin == c.margin);
    ck("layout_right", layout.right == right);
    ck("top_right_grid", grid_x + grid_w == right);
    ck("layout_grid_x", layout.grid_x == grid_x);
    ck("layout_title_x", layout.title_x == title_x);
    ck("layout_title_y", layout.title_y == title_y);
    ck("layout_header_y", layout.header_y == header_y);
    ck("layout_grid_y", layout.grid_y == grid_y);
    ck("layout_cell_w", layout.cell_w == cell_w);
    ck("layout_cell_h", layout.cell_h == cell_h);
    ck("layout_credit_y", layout.credit_y == credit_y);
    ck("layout_bottom", layout.grid_y + 6 * layout.cell_h == grid_bottom);
    ck("calendar_fits", grid_bottom <= c.h);

    var month_buf: [24]u8 = undefined;
    const month_title = wall.monthTitle(c.date, month_buf[0..]);
    ck("month_title", eq(month_title, c.title));
    ck("days_in_month", wall.daysInMonth(c.date.year, c.date.month) == c.days);
    ck("first_weekday", wall.firstWeekday(c.date.year, c.date.month) == c.first_weekday);
}

fn checkTitle(out: image.Image, c: Case, layout: wall.Layout) void {
    const right: i32 = c.w - c.margin;
    const title_x: i32 = right - @intCast(i32, c.title.len) * 8 * c.scale;
    const title_band: i32 = 16 * c.scale;
    ck("title_pixels", countWhite(out, title_x, layout.title_y,
        @intCast(i32, c.title.len) * 8 * c.scale, title_band) > 0);
    ck("title_right_aligned", countWhite(out, right - 8 * c.scale,
        layout.title_y, 8 * c.scale, title_band) > 0);
    if (title_x > 0) {
        ck("title_left_clean", countWhite(out, 0, layout.title_y,
            title_x, title_band) == 0);
    }
}

fn checkHeader(out: image.Image, c: Case, layout: wall.Layout) void {
    var col: i32 = 0;
    var hits: i32 = 0;
    while (col < 7) : (col += 1) {
        const hx: i32 = layout.grid_x + col * layout.cell_w +
            (layout.cell_w - 8 * c.scale) / 2;
        if (countWhite(out, hx, layout.header_y, 8 * c.scale, 16 * c.scale) > 0) {
            hits += 1;
        }
    }
    ck("header_columns", hits == 7);
    ck("header_bounds", layout.grid_x + 7 * layout.cell_w == layout.right);
}

fn checkDays(out: image.Image, c: Case, layout: wall.Layout) void {
    const today: i32 = c.date.day;
    var hits: i32 = 0;
    var disc_ok = false;
    var transparent_ok = false;
    var day: i32 = 1;
    while (day <= c.days) : (day += 1) {
        const index: i32 = c.first_weekday + day - 1;
        const row: i32 = index / 7;
        const col: i32 = index % 7;
        const digits: i32 = dayDigits(day);
        const cell_x: i32 = layout.grid_x + col * layout.cell_w;
        const cell_y: i32 = layout.grid_y + row * layout.cell_h;
        const text_w: i32 = digits * 8 * c.scale;
        const day_x: i32 = cell_x + (layout.cell_w - text_w) / 2;
        const day_y: i32 = cell_y + (layout.cell_h - 16 * c.scale) / 2;
        if (day == today) {
            const whites: i32 = countWhite(out, cell_x, cell_y,
                layout.cell_w, layout.cell_h);
            const glyph_white: i32 = countWhite(out, day_x, day_y,
                text_w, 16 * c.scale);
            const glyph_solid: i32 = countSolid(out, day_x, day_y,
                text_w, 16 * c.scale);
            disc_ok = whites > 150 * c.scale * c.scale;
            transparent_ok = glyph_white > 0 and glyph_solid > 0;
            if (disc_ok and transparent_ok) hits += 1;
        } else {
            if (countWhite(out, day_x, day_y, text_w, 16 * c.scale) > 0) {
                hits += 1;
            }
        }
    }
    ck("day_cells_drawn", hits == c.days);
    ck("today_disc", disc_ok);
    ck("today_number_transparent", transparent_ok);

    const after: i32 = c.first_weekday + c.days;
    if (after < 42) {
        const row: i32 = after / 7;
        const col: i32 = after % 7;
        const cell_x: i32 = layout.grid_x + col * layout.cell_w;
        const cell_y: i32 = layout.grid_y + row * layout.cell_h;
        ck("trailing_cell_empty", countWhite(out, cell_x, cell_y,
            layout.cell_w, layout.cell_h) == 0);
    }
}

fn checkCredit(out: image.Image, c: Case, layout: wall.Layout) void {
    const right: i32 = c.w - c.margin;
    if (c.credit.len == 0) {
        ck("credit_empty_clean", countWhite(out, c.margin, layout.credit_y,
            right - c.margin, 16 * c.scale) == 0);
        return;
    }
    const credit_w: i32 = @intCast(i32, c.credit.len) * 8 * c.scale;
    const credit_x: i32 = right - credit_w;
    ck("credit_pixels", countWhite(out, credit_x, layout.credit_y,
        credit_w, 16 * c.scale) > 0);
    ck("credit_right_aligned", countWhite(out, right - 8 * c.scale,
        layout.credit_y, 8 * c.scale, 16 * c.scale) > 0);
    if (credit_x > c.margin) {
        ck("credit_left_clean", countWhite(out, c.margin, layout.credit_y,
            credit_x - c.margin, 16 * c.scale) == 0);
    }
}

fn checkCase(c: Case, bmp_path: []const u8) void {
    const src = fillSrc(c.w, c.h);

    const layout = wall.calendarLayout(c.w, c.date);
    checkLayout(c, layout);

    var out_arena = arena_mod.init(g_out[0..COMPOSE_BYTES]);
    var scratch = arena_mod.init(g_scratch[0..FIT_SCRATCH_BYTES]);
    const out = wall.compose(c.w, c.h, src, c.date, c.credit,
        &out_arena, &scratch) catch |e| {
        if (e == error.OutOfMemory) {
            std.io.write("compose_test: compose out of memory\n");
        } else {
            std.io.write("compose_test: compose failed\n");
        }
        g_fail += 1;
        return;
    };

    ck("out_w", out.w == c.w);
    ck("out_h", out.h == c.h);
    ck("out_stride", out.stride == @intCast(usize, c.w) * 4);
    ck("out_bytes", out.pixels.len == @intCast(usize, c.w) * @intCast(usize, c.h) * 4);

    checkTitle(out, c, layout);
    checkHeader(out, c, layout);
    checkDays(out, c, layout);
    checkCredit(out, c, layout);

    // One row above the title is untouched in this same-size FILL case.
    if (layout.title_y >= 1) {
        ck("outside_clean", isSolid(out, layout.grid_x, layout.title_y - 1));
    }

    writeBmpCheck(bmp_path, out, c);

    if (c.w == MAX_W and c.h == MAX_H) {
        checkBudget(out, scratch.used);
    }
}

// Decode-scale policy: same ordered search as Task 10, but the wallpaper always
// composes to the screen (FILL), so every candidate pays its compose
// intermediate. Independent cases pin the chosen scale plus the two exhaustion
// classes (too large vs scratch-only out of memory).
fn checkJpegScale() void {
    var c = wall.chooseJpegScale(3000, 2000, 1024, 768,
        DECODE_MAX_PIXELS, FIT_SCRATCH_BYTES);
    ck("jpeg_3000_half_1024", c.status == .ok and c.denom == 2);
    ck("jpeg_3000_half_dims", c.w == 1500 and c.h == 1000);

    c = wall.chooseJpegScale(3000, 2000, 1600, 1200,
        DECODE_MAX_PIXELS, FIT_SCRATCH_BYTES);
    ck("jpeg_3000_half_1600", c.status == .ok and c.denom == 2);

    c = wall.chooseJpegScale(4000, 3000, 1024, 768,
        DECODE_MAX_PIXELS, FIT_SCRATCH_BYTES);
    ck("jpeg_4000_quarter_1024", c.status == .ok and c.denom == 4);
    ck("jpeg_4000_quarter_dims", c.w == 1000 and c.h == 750);

    c = wall.chooseJpegScale(4000, 3000, 1600, 1200,
        DECODE_MAX_PIXELS, FIT_SCRATCH_BYTES);
    ck("jpeg_4000_quarter_1600", c.status == .ok and c.denom == 4);

    // 4000x2000 @1600x1200: 1/2 fits max_px (2,000,000) but its FILL compose
    // intermediate is 2400x1000*4 = 9,600,000 B > 8 MB, so 1/4 is chosen.
    c = wall.chooseJpegScale(4000, 2000, 1600, 1200,
        DECODE_MAX_PIXELS, FIT_SCRATCH_BYTES);
    ck("jpeg_2x1_scratch_quarter", c.status == .ok and c.denom == 4);

    c = wall.chooseJpegScale(800, 600, 640, 480,
        DECODE_MAX_PIXELS, FIT_SCRATCH_BYTES);
    ck("jpeg_small_full", c.status == .ok and c.denom == 1);

    // 12000x12000: 1/8 is 1500x1500 = 2,250,000 > 2,000,000, so no scale can
    // decode at all -> too large, not out of memory.
    c = wall.chooseJpegScale(12000, 12000, 1024, 768,
        DECODE_MAX_PIXELS, FIT_SCRATCH_BYTES);
    ck("jpeg_maxpx_too_large", c.status == .too_large);

    // 100x12000: every scale fits max_px, but FILL compose scratch is >8 MB
    // even at 1/8 (1600x1500*4 = 9,600,000 B) -> scratch-only out of memory.
    c = wall.chooseJpegScale(100, 12000, 1600, 1200,
        DECODE_MAX_PIXELS, FIT_SCRATCH_BYTES);
    ck("jpeg_scratch_oom", c.status == .out_of_memory);
}

fn checkPngScale() void {
    var p = wall.choosePngScale(1000, 800, 640, 480, DECODE_MAX_PIXELS);
    ck("png_1000_640", p.status == .ok and p.downscale and
        p.w == 640 and p.h == 480);

    p = wall.choosePngScale(1000, 800, 1024, 768, DECODE_MAX_PIXELS);
    ck("png_1000_1024", p.status == .ok and p.downscale and
        p.w == 1000 and p.h == 768);

    p = wall.choosePngScale(1000, 800, 1280, 1024, DECODE_MAX_PIXELS);
    ck("png_1000_1280_full", p.status == .ok and !p.downscale and
        p.w == 1000 and p.h == 800);

    p = wall.choosePngScale(1601, 1250, 1600, 1200, DECODE_MAX_PIXELS);
    ck("png_huge_1600", p.status == .ok and p.downscale and
        p.w == 1600 and p.h == 1200);

    p = wall.choosePngScale(4000, 3000, 1600, 1200, DECODE_MAX_PIXELS);
    ck("png_4000_1600", p.status == .ok and p.downscale and
        p.w == 1600 and p.h == 1200);
}

// A scaled decode result (smaller than the screen) still fills the screen
// through wall.compose with the unchanged FILL calendar overlay.
fn checkScaledCompose(c: Case, src_w: i32, src_h: i32,
    bmp_path: []const u8) void {
    const src = fillSrc(src_w, src_h);
    const layout = wall.calendarLayout(c.w, c.date);
    checkLayout(c, layout);

    var out_arena = arena_mod.init(g_out[0..COMPOSE_BYTES]);
    var scratch = arena_mod.init(g_scratch[0..FIT_SCRATCH_BYTES]);
    const out = wall.compose(c.w, c.h, src, c.date, c.credit,
        &out_arena, &scratch) catch |e| {
        if (e == error.OutOfMemory) {
            std.io.write("compose_test: scaled compose out of memory\n");
        } else {
            std.io.write("compose_test: scaled compose failed\n");
        }
        g_fail += 1;
        return;
    };

    ck("scaled_out_w", out.w == c.w);
    ck("scaled_out_h", out.h == c.h);
    ck("scaled_out_stride", out.stride == @intCast(usize, c.w) * 4);
    ck("scaled_out_bytes", out.pixels.len ==
        @intCast(usize, c.w) * @intCast(usize, c.h) * 4);
    checkTitle(out, c, layout);
    checkHeader(out, c, layout);
    checkDays(out, c, layout);
    checkCredit(out, c, layout);
    ck("scaled_scratch_cap", scratch.used <= FIT_SCRATCH_BYTES);
    writeBmpCheck(bmp_path, out, c);
}

fn argAt(argv: [*][*]u8, i: usize) []const u8 {
    const p: [*]const u8 = @ptrCast([*]const u8, argv[i]);
    var n: usize = 0;
    while (p[n] != 0) : (n += 1) {}
    return p[0..n];
}

fn mainInner(bmp_path: []const u8) void {
    var ci: usize = 0;
    while (ci < CASES.len) : (ci += 1) {
        checkCase(CASES[ci], bmp_path);
    }
    checkJpegScale();
    checkPngScale();
    checkScaledCompose(CASES[4], 1000, 750, bmp_path);
    checkScaledCompose(CASES[2], 1500, 1000, bmp_path);
    f.remove(bmp_path) catch {};

    if (g_fail != 0) {
        std.io.write("compose_test FAIL\n");
        std.os.exit(1);
    }
    std.io.write("compose_test ok\n");
}

pub fn main(argc: i32, argv: [*][*]u8) void {
    if (argc >= 2) {
        mainInner(argAt(argv, 1));
    } else {
        mainInner("wall_compose.bmp");
    }
}
