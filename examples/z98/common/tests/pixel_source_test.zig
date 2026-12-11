// pixel_source_test.zig — native gate for the neutral PNM PixelSource.

const std = @import("std");
const arena_mod = @import("std_arena.zig");
const file_mod = @import("std_file.zig");
const ps = @import("../pixel_source.zig");

const ARENA_BYTES: usize = 64 * 1024;
var g_arena_buf: [ARENA_BYTES]u8 = undefined;
var g_fail: u32 = 0;

const P6_PATH: []const u8 = "z98_pixel_source_test.ppm";
const P5_PATH: []const u8 = "z98_pixel_source_test.pgm";
const COMMENT_PATH: []const u8 = "z98_pixel_source_comment.ppm";
const TRUNC_PATH: []const u8 = "z98_pixel_source_trunc.pgm";
const OVER_WIDTH_PATH: []const u8 = "z98_pixel_source_over_width.ppm";
const OVER_HEIGHT_PATH: []const u8 = "z98_pixel_source_over_height.pgm";
const OVER_PIXELS_PATH: []const u8 = "z98_pixel_source_over_pixels.pgm";
const OVER_ROW_PATH: []const u8 = "z98_pixel_source_over_row.ppm";
const EXACT_PIXELS_PATH: []const u8 = "z98_pixel_source_exact_pixels.pgm";

const over_width = "P6\n8193 1\n255\n";
const over_height = "P5\n1 8193\n255\n";
const over_pixels = "P5\n2000 2001\n255\n";
const over_row = "P6\n2147483647 1\n255\n";
const exact_pixels = "P5\n2000 2000\n255\n";

fn ck(what: []const u8, cond: bool) void {
    std.io.write(what);
    if (cond) {
        std.io.write(" 1\n");
    } else {
        std.io.write(" 0\n");
        g_fail += 1;
    }
}

const p6 = [_]u8{
    'P', '6', '\n', '2', ' ', '2', '\n', '2', '5', '5', '\n',
    255, 0, 0, 0, 255, 0,
    0, 0, 255, 10, 20, 30,
};
const p5 = [_]u8{ 'P', '5', '\n', '2', ' ', '1', '\n', '1', '5', '\n', 0, 15 };
const comment = [_]u8{
    'P', '6', '\n', '#', ' ', 'c', 'o', 'm', 'm', 'e', 'n', 't', '\n',
    '1', ' ', '1', '\n', '2', '5', '5', '\n',
    1, 2, 3,
};
const trunc = [_]u8{ 'P', '5', '\n', '4', ' ', '1', '\n', '2', '5', '5', '\n', 7 };
const p6_r0 = [_]u8{ 255, 0, 0, 0, 255, 0 };
const p6_r1 = [_]u8{ 0, 0, 255, 10, 20, 30 };
const p5_r0 = [_]u8{ 0, 0, 0, 255, 255, 255 };
const comment_r0 = [_]u8{ 1, 2, 3 };

fn boolBytes(row: []const u8, want: []const u8) bool {
    if (row.len != want.len) return false;
    var i: usize = 0;
    while (i < want.len) : (i += 1) {
        if (row[i] != want[i]) return false;
    }
    return true;
}

fn openExpectTooLarge(path: []const u8) bool {
    var ar = arena_mod.init(g_arena_buf[0..]);
    var pnm = ps.openPnm(&ar, path) catch |e| return e == error.TooLarge;
    ps.close(&pnm);
    return false;
}

fn openExpectOk(path: []const u8) bool {
    var ar = arena_mod.init(g_arena_buf[0..]);
    var pnm = ps.openPnm(&ar, path) catch return false;
    ps.close(&pnm);
    return true;
}

fn removeAll() void {
    file_mod.remove(P6_PATH) catch {};
    file_mod.remove(P5_PATH) catch {};
    file_mod.remove(COMMENT_PATH) catch {};
    file_mod.remove(TRUNC_PATH) catch {};
    file_mod.remove(OVER_WIDTH_PATH) catch {};
    file_mod.remove(OVER_HEIGHT_PATH) catch {};
    file_mod.remove(OVER_PIXELS_PATH) catch {};
    file_mod.remove(OVER_ROW_PATH) catch {};
    file_mod.remove(EXACT_PIXELS_PATH) catch {};
}

fn run() void {
    removeAll();
    file_mod.writeAll(P6_PATH, p6[0..]) catch {
        ck("write_p6", false);
        return;
    };
    file_mod.writeAll(P5_PATH, p5[0..]) catch {
        ck("write_p5", false);
        return;
    };
    file_mod.writeAll(COMMENT_PATH, comment[0..]) catch {
        ck("write_comment", false);
        return;
    };
    file_mod.writeAll(TRUNC_PATH, trunc[0..]) catch {
        ck("write_trunc", false);
        return;
    };
    file_mod.writeAll(OVER_WIDTH_PATH, over_width[0..]) catch {
        ck("write_over_width", false);
        return;
    };
    file_mod.writeAll(OVER_HEIGHT_PATH, over_height[0..]) catch {
        ck("write_over_height", false);
        return;
    };
    file_mod.writeAll(OVER_PIXELS_PATH, over_pixels[0..]) catch {
        ck("write_over_pixels", false);
        return;
    };
    file_mod.writeAll(OVER_ROW_PATH, over_row[0..]) catch {
        ck("write_over_row", false);
        return;
    };
    file_mod.writeAll(EXACT_PIXELS_PATH, exact_pixels[0..]) catch {
        ck("write_exact_pixels", false);
        return;
    };

    var ar = arena_mod.init(g_arena_buf[0..]);
    var pnm = ps.openPnm(&ar, P6_PATH) catch {
        ck("p6_open", false);
        removeAll();
        return;
    };
    ck("p6_open", true);
    const src = ps.pixelSource(&pnm);
    var w: i32 = 0;
    var h: i32 = 0;
    ck("p6_size", src.size(src.ctx, &w, &h) and w == 2 and h == 2);
    var row: [6]u8 = undefined;
    const r0 = src.row(src.ctx, 0, row[0..]);
    ck("p6_row0", r0 and boolBytes(row[0..], p6_r0[0..]));
    const r1 = src.row(src.ctx, 1, row[0..]);
    ck("p6_row1", r1 and boolBytes(row[0..], p6_r1[0..]));
    var short: [3]u8 = undefined;
    ck("p6_short_row", !src.row(src.ctx, 0, short[0..]));
    ck("p6_bad_y", !src.row(src.ctx, 2, row[0..]));
    ck("p6_bad_y_neg", !src.row(src.ctx, -1, row[0..]));
    ps.close(&pnm);

    var pgm = ps.openPnm(&ar, P5_PATH) catch {
        ck("p5_open", false);
        removeAll();
        return;
    };
    ck("p5_open", true);
    const gsrc = ps.pixelSource(&pgm);
    var gw: i32 = 0;
    var gh: i32 = 0;
    ck("p5_size", gsrc.size(gsrc.ctx, &gw, &gh) and gw == 2 and gh == 1);
    const g0 = gsrc.row(gsrc.ctx, 0, row[0..]);
    ck("p5_row_scale", g0 and boolBytes(row[0..], p5_r0[0..]));
    ps.close(&pgm);

    var cm = ps.openPnm(&ar, COMMENT_PATH) catch {
        ck("comment_open", false);
        removeAll();
        return;
    };
    ck("comment_open", true);
    const csrc = ps.pixelSource(&cm);
    var cw: i32 = 0;
    var ch: i32 = 0;
    ck("comment_size", csrc.size(csrc.ctx, &cw, &ch) and cw == 1 and ch == 1);
    const cr = csrc.row(csrc.ctx, 0, row[0..3]);
    ck("comment_row", cr and boolBytes(row[0..3], comment_r0[0..]));
    ps.close(&cm);

    var tm = ps.openPnm(&ar, TRUNC_PATH) catch {
        ck("trunc_open", false);
        removeAll();
        return;
    };
    ck("trunc_open", true);
    const tsrc = ps.pixelSource(&tm);
    var trunc_row: [12]u8 = undefined;
    ck("trunc_row_reject", !tsrc.row(tsrc.ctx, 0, trunc_row[0..]));
    ps.close(&tm);

    ck("pnm_reject_over_width", openExpectTooLarge(OVER_WIDTH_PATH));
    ck("pnm_reject_over_height", openExpectTooLarge(OVER_HEIGHT_PATH));
    ck("pnm_reject_over_pixels", openExpectTooLarge(OVER_PIXELS_PATH));
    ck("pnm_reject_row_overflow", openExpectTooLarge(OVER_ROW_PATH));
    ck("pnm_exact_pixel_cap_ok", openExpectOk(EXACT_PIXELS_PATH));

    removeAll();
    if (g_fail != 0) {
        std.io.write("pixel_source_test FAIL\n");
        std.os.exit(1);
    }
    std.io.write("pixel_source_test ok\n");
}

pub fn main() void {
    run();
}
