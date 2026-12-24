// main.zig — z98view: minimal foreground image viewer for P5-M3 (spec §8.1).
//
// Usage:
//   z98view.exe image.png
//   z98view.exe image.jpg --fit
//   z98view.exe image.png --save out.bmp
//   z98view.exe image.png --save out.bmp --esc-test
//
// Decode PNG/JPEG/GIF/BMP/TGA/PNM by std_image.sniff magic, fit the image into
// a window sized to min(image, work area) (capped at 1600x1200), present it
// through the shared std_gfx_px RGB32 surface/presenter (nearest scaled
// present, explicit damage, presenter info/stats and restore full repaint),
// and exit on Esc or window close. `--save` writes the visible image as a
// bottom-up 24-bit BMP. No zoom, tray, or timers.
//
// JPEG and PNG read the source dimensions first and decode at a scaled size.
// JPEG searches full, 1/2, 1/4, 1/8 for the first scale that covers the target
// and fits 2,000,000 pixels, else the least reduction that fits and lets the
// compose pass upscale. PNG row-downscales to min(target, source) per axis when
// at least one axis shrinks. The chosen path is logged (`jpeg-scale=1/2`,
// `png-downscale=WxH`, or `full`). Other formats decode full. A zero/tiny work
// area falls back to 640x480 with a logged reason.
//
// `--esc-test` is the documented self-test hook: after open/fit/present it
// feeds exactly one synthetic Esc through the same event handler the window
// pump uses, prints `z98view: esc-test ok`, and exits 0. `--restore-test` marks
// the pixel surface lost during the pump wait, then asserts the shared restore
// probe triggers a forced full repaint. `--work-area WxH` is the tier seam that
// pins the window target without SPI_GETWORKAREA.
//
// Decode is capped at max_pixels = 2_000_000 and the encoded source at
// 10,000,000 B; either cap prints `image too large`. Allocator failure prints
// `out of memory`. Unsupported formats print the conversion guidance and
// unknown/undecodable data prints `unreadable image`.
//
// Three GPA-backed stage arenas (`source` <=10,000,000 B, `image` 8,000,000 B,
// JPEG `scratch` <=6,000,000 B / fit scratch 8,000,000 B) keep the live
// image-pipeline budget at or below 24,000,000 B; source and decode scratch are
// released before the fit compose arena is allocated. No static 40 MiB BSS.
//
// Z98 subset only; direct imports (no std barrel except std).

const std = @import("std");
const arena_mod = @import("std_arena.zig");
const os = @import("std_os.zig");
const file_mod = @import("std_file.zig");
const bmp = @import("std_bmp.zig");
const cap = @import("std_gdi_capture.zig");
const px = @import("std_gfx_px.zig");
const gfx = @import("std_gfx.zig");
const std_image = @import("std_image.zig");
const std_png = @import("std_png.zig");
const std_jpeg = @import("std_jpeg.zig");
const parse = @import("std_parse.zig");
const load = @import("../common/image_load.zig");
const sel = @import("../common/image_select.zig");
const metrics = @import("../common/present_metrics.zig");

const EXIT_OK: i32 = 0;
const EXIT_FAIL: i32 = 1;
const EXIT_ARGS: i32 = 2;

const DECODE_MAX_PIXELS: i32 = 2000000;
const MAX_VIEW_W: i32 = 1600;
const MAX_VIEW_H: i32 = 1200;
const MAX_ROW_BYTES: usize = ((MAX_VIEW_W * 24 + 31) / 32) * 4;

// Work-area fallback (spec: zero/tiny work area -> 640x480 with a logged
// reason). A work area below this many pixels on either axis is unusable for
// the 640x480-floor window.
const WORK_FALLBACK_W: i32 = 640;
const WORK_FALLBACK_H: i32 = 480;
const WORK_MIN_W: i32 = 64;
const WORK_MIN_H: i32 = 64;

// GPA-backed stage arenas (spec §6/§8.1). The live image-pipeline budget is
// 24,000,000 B: source + decoded image + scratch/one fit intermediate.
const SOURCE_CAP: usize = 10000000;
const IMAGE_BYTES: usize = 8000000;
const SCRATCH_JPEG_BYTES: usize = 6000000;
const COMPOSE_BYTES: usize = 8000000;
const SCRATCH_FIT_BYTES: usize = 8000000;

const TITLE: []const u8 = "z98view";
const UNSUPPORTED_MSG: []const u8 =
    "unsupported format; convert to PNG/JPEG/GIF/BMP/TGA/PNM\n";
const UNSUPPORTED_FEATURE_MSG: []const u8 =
    "unsupported image feature; convert to a basic non-interlaced PNG, JPEG, or BMP\n";
const UNREADABLE_MSG: []const u8 = "unreadable image\n";
const TOO_LARGE_MSG: []const u8 = "image too large\n";
const OOM_MSG: []const u8 = "out of memory\n";
const ESC_MSG: []const u8 = "z98view: esc-test ok\n";
const RESTORE_MSG: []const u8 = "z98view: restore-test ok\n";
const FULL_PATH_MSG: []const u8 = "full\n";
const JPEG_HALF_MSG: []const u8 = "jpeg-scale=1/2\n";
const JPEG_QUARTER_MSG: []const u8 = "jpeg-scale=1/4\n";
const JPEG_EIGHTH_MSG: []const u8 = "jpeg-scale=1/8\n";
const PNG_DOWNSCALE_MSG: []const u8 = "png-downscale=";
const WORK_FALLBACK_MSG: []const u8 =
    "work area too small; using 640x480\n";
const OPENING_IMAGE_MSG: []const u8 = "Opening image...\n";
const OPENING_PNG_MSG: []const u8 = "Opening PNG image...\n";
const OPENING_JPEG_MSG: []const u8 = "Opening JPEG image...\n";
const OPENING_GIF_MSG: []const u8 = "Opening GIF image...\n";
const OPENING_BMP_MSG: []const u8 = "Opening BMP image...\n";
const OPENING_TGA_MSG: []const u8 = "Opening TGA image...\n";
const OPENING_PNM_MSG: []const u8 = "Opening PNM image...\n";

// SPI_GETWORKAREA (winuser.h). Declared locally so the app stays independent of
// the shell PAL; user32 is already in the Win9x link line.
const SPI_GETWORKAREA: u32 = 0x0030;

const WinRect = struct { left: i32, top: i32, right: i32, bottom: i32 };

pub extern "stdcall" fn SystemParametersInfoA(uiAction: u32, uiParam: u32,
    pvParam: *void, fWinIni: u32) i32;

var g_row_buf: [MAX_ROW_BYTES]u8 = undefined;

const Options = struct {
    path: []const u8,
    save_path: []const u8,
    fit: bool,
    esc_test: bool,
    restore_test: bool,
    work_w: i32,
    work_h: i32,
    present_bench: bool,
    bench_mode: []const u8,
    bench_scenario: []const u8,
    bench_frames: u32,
    bench_windowed: bool,
    bench_verify: bool,
    bench_presenter: []const u8,
};

const BENCH_W: i32 = 240;
const BENCH_H: i32 = 120;
const BENCH_HW_MAX: usize = 128;
const Z98VIEW_BENCH_HASH_PAN: u32 = 3744991173;
const Z98VIEW_BENCH_HASH_SCALE: u32 = 438023749;

const Dims = struct { w: i32, h: i32 };

fn eq(a: []const u8, b: []const u8) bool {
    return std.str.eql(a, b);
}

fn writeStr(s: []const u8) void {
    if (s.len != 0) std.io.write(s);
}

fn writeU32(v: u32) void {
    if (v == 0) {
        writeStr("0");
        return;
    }
    var tmp: [12]u8 = undefined;
    var n: usize = 0;
    var x: u32 = v;
    while (x > 0) : (x = x / 10) {
        tmp[n] = @intCast(u8, 48 + (x % 10));
        n += 1;
    }
    var out: [12]u8 = undefined;
    var i: usize = 0;
    while (i < n) : (i += 1) out[i] = tmp[n - 1 - i];
    std.io.write(out[0..n]);
}

fn openingMsg(fmt: std_image.SniffFormat) []const u8 {
    switch (fmt) {
        .png => return OPENING_PNG_MSG,
        .jpeg => return OPENING_JPEG_MSG,
        .gif => return OPENING_GIF_MSG,
        .bmp => return OPENING_BMP_MSG,
        .tga => return OPENING_TGA_MSG,
        .pnm => return OPENING_PNM_MSG,
        else => return OPENING_IMAGE_MSG,
    }
}

fn usage() void {
    writeStr("usage: z98view <image> [--fit] [--save out.bmp] [--esc-test] [--restore-test] [--work-area WxH]\n");
    writeStr("  formats: PNG/JPEG/GIF/BMP/TGA/PNM\n");
}

fn tooLarge() noreturn {
    writeStr(TOO_LARGE_MSG);
    os.exit(EXIT_FAIL);
}

fn unreadable() noreturn {
    writeStr(UNREADABLE_MSG);
    os.exit(EXIT_FAIL);
}

fn unsupported() noreturn {
    writeStr(UNSUPPORTED_MSG);
    os.exit(EXIT_FAIL);
}

fn unsupportedFeature() noreturn {
    writeStr(UNSUPPORTED_FEATURE_MSG);
    os.exit(EXIT_FAIL);
}

fn outOfMemory() noreturn {
    writeStr(OOM_MSG);
    os.exit(EXIT_FAIL);
}
// Catch-expression helpers: Z98 lowers a noreturn catch *block* poorly here,
// so failures produce a never-returned value of the expected type instead.
fn failImage(too_large: bool, oom: bool, unsupported_feature: bool) std_image.Image {
    if (oom) outOfMemory();
    if (too_large) tooLarge();
    if (unsupported_feature) unsupportedFeature();
    unreadable();
    return undefined;
}

// Same noreturn classification for a dimension probe, whose success type is
// std_image.Dim rather than Image.
fn failDim(too_large: bool, oom: bool, unsupported_feature: bool) std_image.Dim {
    if (oom) outOfMemory();
    if (too_large) tooLarge();
    if (unsupported_feature) unsupportedFeature();
    unreadable();
    return undefined;
}

fn dimsOrFail(src: []const u8) std_image.Dim {
    var d: std_image.Dim = undefined;
    const st = load.dims(src, &d);
    if (st == .ok) return d;
    return failDim(st == .too_large, st == .oom, st == .unsupported);
}

fn failRead() []const u8 {
    writeStr("cannot read image\n");
    os.exit(EXIT_FAIL);
    return "";
}

fn failWindow() *px.Gfx {
    writeStr("z98view: could not open window\n");
    os.exit(EXIT_FAIL);
    return undefined;
}

fn isFlag(a: []const u8) bool {
    return a.len > 0 and a[0] == '-';
}

fn parseWorkArea(s: []const u8) Dims {
    var i: usize = 0;
    while (i < s.len and s[i] != 'x' and s[i] != 'X') : (i += 1) {}
    if (i >= s.len) return .{ .w = -1, .h = -1 };
    const w = parse.parseInt(s[0..i]) orelse return .{ .w = -1, .h = -1 };
    const h = parse.parseInt(s[i + 1 ..]) orelse return .{ .w = -1, .h = -1 };
    return .{ .w = w, .h = h };
}

fn parseArgs() Options {
    var opt = Options{
        .path = "",
        .save_path = "",
        .fit = false,
        .esc_test = false,
        .restore_test = false,
        .work_w = -1,
        .work_h = -1,
        .present_bench = false,
        .bench_mode = "legacy",
        .bench_scenario = "all",
        .bench_frames = 30,
        .bench_windowed = false,
        .bench_verify = false,
        .bench_presenter = "auto",
    };
    var i: usize = 1;
    while (i < os.argc()) : (i += 1) {
        const a = os.argv(i);
        if (eq(a, "--fit")) {
            opt.fit = true;
        } else if (eq(a, "--esc-test")) {
            opt.esc_test = true;
        } else if (eq(a, "--restore-test")) {
            opt.restore_test = true;
        } else if (eq(a, "--save")) {
            i += 1;
            if (i >= os.argc()) {
                usage();
                os.exit(EXIT_ARGS);
            }
            opt.save_path = os.argv(i);
        } else if (eq(a, "--work-area")) {
            i += 1;
            if (i >= os.argc()) {
                usage();
                os.exit(EXIT_ARGS);
            }
            const wa = parseWorkArea(os.argv(i));
            opt.work_w = wa.w;
            opt.work_h = wa.h;
        } else if (eq(a, "--present-bench")) {
            opt.present_bench = true;
        } else if (eq(a, "--mode")) {
            i += 1;
            if (i >= os.argc()) {
                usage();
                os.exit(EXIT_ARGS);
            }
            opt.bench_mode = os.argv(i);
        } else if (eq(a, "--scenario")) {
            i += 1;
            if (i >= os.argc()) {
                usage();
                os.exit(EXIT_ARGS);
            }
            opt.bench_scenario = os.argv(i);
        } else if (eq(a, "--frames")) {
            i += 1;
            if (i >= os.argc()) {
                usage();
                os.exit(EXIT_ARGS);
            }
            const fv = parse.parseInt(os.argv(i)) orelse 0;
            if (fv <= 0) {
                usage();
                os.exit(EXIT_ARGS);
            }
            opt.bench_frames = @intCast(u32, fv);
        } else if (eq(a, "--headless")) {
            opt.bench_windowed = false;
        } else if (eq(a, "--windowed")) {
            opt.bench_windowed = true;
        } else if (eq(a, "--verify")) {
            opt.bench_verify = true;
        } else if (eq(a, "--presenter")) {
            i += 1;
            if (i >= os.argc()) {
                usage();
                os.exit(EXIT_ARGS);
            }
            opt.bench_presenter = os.argv(i);
        } else if (isFlag(a)) {
            usage();
            os.exit(EXIT_ARGS);
        } else {
            if (opt.path.len != 0) {
                usage();
                os.exit(EXIT_ARGS);
            }
            opt.path = a;
        }
    }
    if (opt.path.len == 0) {
        usage();
        os.exit(EXIT_ARGS);
    }
    return opt;
}

fn normalizeWorkArea(w: i32, h: i32) cap.ScreenMetrics {
    if (w < WORK_MIN_W or h < WORK_MIN_H) {
        writeStr(WORK_FALLBACK_MSG);
        return .{ .width = WORK_FALLBACK_W, .height = WORK_FALLBACK_H };
    }
    return .{ .width = w, .height = h };
}

fn workArea(ow: i32, oh: i32) cap.ScreenMetrics {
    // --work-area pins the target for the tier; it bypasses SPI_GETWORKAREA.
    if (ow >= 0 and oh >= 0) return normalizeWorkArea(ow, oh);

    var w: i32 = 0;
    var h: i32 = 0;
    const sm = cap.screenMetrics() catch cap.ScreenMetrics{ .width = 0, .height = 0 };
    w = sm.width;
    h = sm.height;
    if (@isWindows()) {
        var rc = WinRect{ .left = 0, .top = 0, .right = 0, .bottom = 0 };
        if (SystemParametersInfoA(SPI_GETWORKAREA, 0,
            @ptrCast(*void, &rc), 0) != 0) {
            const rw = rc.right - rc.left;
            const rh = rc.bottom - rc.top;
            if (rw > 0 and rh > 0) {
                w = rw;
                h = rh;
            }
        }
    }
    return normalizeWorkArea(w, h);
}

fn decode(src: []const u8,
    image_arena: *arena_mod.Arena,
    scratch: *arena_mod.Arena) std_image.Image {
    var img: std_image.Image = undefined;
    const st = load.decodeAll(src, image_arena, scratch, DECODE_MAX_PIXELS, &img);
    if (st == .ok) return img;
    return failImage(st == .too_large, st == .oom, st == .unsupported);
}

fn targetDims(src_w: i32, src_h: i32, wa: cap.ScreenMetrics) Dims {
    var w = src_w;
    var h = src_h;
    if (w > wa.width) w = wa.width;
    if (h > wa.height) h = wa.height;
    if (w > MAX_VIEW_W) w = MAX_VIEW_W;
    if (h > MAX_VIEW_H) h = MAX_VIEW_H;
    if (w < 1) w = 1;
    if (h < 1) h = 1;
    return .{ .w = w, .h = h };
}

const JpegChoice = struct { scale: std_jpeg.JpegScale, w: i32, h: i32 };

fn jpegCandidateValid(src: std_image.Dim, tgt: Dims, denom: i32, fit: bool, need_cover: bool) bool {
    const d = sel.scaledDims(src.w, src.h, denom);
    const out_px = @intCast(i64, d.w) * @intCast(i64, d.h);
    if (out_px > DECODE_MAX_PIXELS) return false;
    if (need_cover and !(d.w >= tgt.w and d.h >= tgt.h)) return false;
    // The default path only composes when the scaled image is under-sized; --fit
    // always composes. Reject a scale whose compose intermediate exceeds the
    // 8 MB fit-scratch arena so the next reduction gets a chance.
    const compose = fit or (d.w < tgt.w or d.h < tgt.h);
    if (compose) {
        const scratch = sel.composeScratchBytes(d.w, d.h, tgt.w, tgt.h, fit);
        if (scratch > @intCast(i64, SCRATCH_FIT_BYTES)) return false;
    }
    return true;
}

// Ordered full, 1/2, 1/4, 1/8: the first scale whose output covers the target,
// fits max_px, and whose compose intermediate fits the fit scratch. If none
// covers, the least reduction that fits max_px and the compose scratch (so
// 4000x3000 is 1/4, not 1/8); fitCrop upscales it in compose. Exhaustion is
// classified separately: no scale under max_px is `image too large`; scales
// that fit max_px but all exceed the scratch/24 MB budget are `out of memory`.
fn chooseJpeg(src: std_image.Dim, tgt: Dims, fit: bool) JpegChoice {
    const scales = [_]std_jpeg.JpegScale{ .full, .half, .quarter, .eighth };
    var i: usize = 0;
    while (i < 4) : (i += 1) {
        const denom = @intCast(i32, @enumToInt(scales[i]));
        if (jpegCandidateValid(src, tgt, denom, fit, true)) {
            const d = sel.scaledDims(src.w, src.h, denom);
            return .{ .scale = scales[i], .w = d.w, .h = d.h };
        }
    }
    var max_px_fit_any = false;
    i = 0;
    while (i < 4) : (i += 1) {
        const denom = @intCast(i32, @enumToInt(scales[i]));
        if (sel.jpegMaxPixelsOk(src.w, src.h, denom, DECODE_MAX_PIXELS)) max_px_fit_any = true;
        if (jpegCandidateValid(src, tgt, denom, fit, false)) {
            const d = sel.scaledDims(src.w, src.h, denom);
            return .{ .scale = scales[i], .w = d.w, .h = d.h };
        }
    }
    if (max_px_fit_any) outOfMemory();
    tooLarge();
    return .{ .scale = .full, .w = 0, .h = 0 };
}

fn logJpegChoice(scale: std_jpeg.JpegScale) void {
    switch (scale) {
        .half => writeStr(JPEG_HALF_MSG),
        .quarter => writeStr(JPEG_QUARTER_MSG),
        .eighth => writeStr(JPEG_EIGHTH_MSG),
        else => writeStr(FULL_PATH_MSG),
    }
}

const PngChoice = struct { w: i32, h: i32, downscale: bool };

// Row downscale when at least one axis shrinks and the destination fits max_px.
// For a mixed-axis target, min(target, source) per axis; compose upscales any
// remaining short axis.
fn choosePng(src: std_image.Dim, tgt: Dims) PngChoice {
    var dw = tgt.w;
    var dh = tgt.h;
    if (dw > src.w) dw = src.w;
    if (dh > src.h) dh = src.h;
    if (dw == src.w and dh == src.h) {
        return .{ .w = dw, .h = dh, .downscale = false };
    }
    const out_px = @intCast(i64, dw) * @intCast(i64, dh);
    if (out_px > DECODE_MAX_PIXELS) tooLarge();
    return .{ .w = dw, .h = dh, .downscale = true };
}

fn logPngChoice(pc: PngChoice) void {
    if (!pc.downscale) {
        writeStr(FULL_PATH_MSG);
        return;
    }
    writeStr(PNG_DOWNSCALE_MSG);
    std.io.printInt(pc.w);
    writeStr("x");
    std.io.printInt(pc.h);
    writeStr("\n");
}

fn saveBmp(arena: *arena_mod.Arena, path: []const u8,
    img: std_image.Image, vw: i32, vh: i32) bool {
    var f = file_mod.open(arena, path, file_mod.Mode.Write) catch {
        return false;
    };
    var w = bmp.BmpWriter{
        .file = &f,
        .width = 0,
        .height = 0,
        .bpp = 0,
        .row_stride = 0,
        .rows_written = 0,
    };
    bmp.write24Header(&w, vw, vh) catch {
        file_mod.close(&f);
        file_mod.remove(path) catch {};
        return false;
    };
    const stride: usize = @intCast(usize, w.row_stride);
    var y: i32 = vh - 1;
    while (y >= 0) : (y -= 1) {
        const srow: usize = @intCast(usize, y) * img.stride;
        var x: i32 = 0;
        while (x < vw) : (x += 1) {
            const off: usize = srow + @intCast(usize, x) * 4;
            const dst: usize = @intCast(usize, x) * 3;
            g_row_buf[dst] = img.pixels[off + 2];
            g_row_buf[dst + 1] = img.pixels[off + 1];
            g_row_buf[dst + 2] = img.pixels[off];
        }
        const used: usize = @intCast(usize, vw) * 3;
        var p: usize = used;
        while (p < stride) : (p += 1) g_row_buf[p] = 0;
        bmp.writeRow(&w, g_row_buf[0..stride]) catch {
            file_mod.close(&f);
            file_mod.remove(path) catch {};
            return false;
        };
    }
    var ok: bool = true;
    bmp.finish(&w) catch {
        ok = false;
    };
    file_mod.close(&f);
    if (!ok) {
        file_mod.remove(path) catch {};
        return false;
    }
    return true;
}

fn renderView(g: *px.Gfx, img: std_image.Image, vw: i32, vh: i32,
    ox: i32, oy: i32) bool {
    const sw: i32 = @intCast(i32, g.opaque.w);
    const sh: i32 = @intCast(i32, g.opaque.h);
    if (sw <= 0 or sh <= 0) return false;
    const need: usize = @intCast(usize, sw) * @intCast(usize, sh);
    const lock_opt = px.gfxPxRgb32Lock(g);
    if (lock_opt) |slice0| {
        var slice = slice0;
        if (slice.len < need) {
            px.gfxPxRgb32Unlock(g);
            return false;
        }
        var maxw: i32 = vw;
        if (maxw > sw) maxw = sw;
        var maxh: i32 = vh;
        if (maxh > sh) maxh = sh;
        if (maxw < 0) maxw = 0;
        if (maxh < 0) maxh = 0;
        const wu: usize = @intCast(usize, sw);
        var y: i32 = 0;
        while (y < maxh) : (y += 1) {
            var sy: i32 = oy + y;
            if (sy >= img.h) sy = img.h - 1;
            if (sy < 0) sy = 0;
            const srow: usize = @intCast(usize, sy) * img.stride;
            const drow: usize = @intCast(usize, y) * wu;
            var x: i32 = 0;
            while (x < maxw) : (x += 1) {
                var sx: i32 = ox + x;
                if (sx >= img.w) sx = img.w - 1;
                if (sx < 0) sx = 0;
                const off: usize = srow + @intCast(usize, sx) * 4;
                const r: u32 = @intCast(u32, img.pixels[off]);
                const gg: u32 = @intCast(u32, img.pixels[off + 1]);
                const b: u32 = @intCast(u32, img.pixels[off + 2]);
                slice[drow + @intCast(usize, x)] =
                    (r << 16) | (gg << 8) | b;
            }
        }
        px.gfxPxDamage(g, 0, 0, maxw, maxh);
        px.gfxPxRgb32Unlock(g);
        return true;
    }
    return false;
}

fn presentImage(g: *px.Gfx, img: std_image.Image, vw: i32, vh: i32,
    ox: i32, oy: i32, scale: u8) bool {
    if (!renderView(g, img, vw, vh, ox, oy)) return false;
    if (!px.gfxPxPresentScaled(g, scale, 0)) return false;
    px.gfxPxClearFullRepaint(g);
    return true;
}

fn present(g: *px.Gfx, img: std_image.Image, vw: i32, vh: i32) bool {
    return presentImage(g, img, vw, vh, 0, 0, 1);
}

fn benchPresenterValid(s: []const u8) bool {
    return eq(s, "auto") or eq(s, "gdi") or eq(s, "glyph") or
        eq(s, "memory") or eq(s, "d3d7");
}

fn benchGpaBytes(g: *std.gpa.Gpa) u64 {
    const st = std.gpa.gpaStats(g);
    const total: usize = st.small_bytes + st.medium_bytes + st.large_bytes;
    return @intCast(u64, total);
}

// Hash the RGB32 memory surface projected to the pinned RGB565 benchmark
// stream; scale maps each destination pixel back to its nearest source cell.
fn hashView565(g: *px.Gfx, scale: i32) u32 {
    const dump = px.gfxPxDump(g);
    const need: usize = @intCast(usize, BENCH_W) * @intCast(usize, BENCH_H) * 4;
    if (dump.len != need) return 0;
    var s: i32 = scale;
    if (s < 1) s = 1;
    var h: u32 = 2166136261;
    var y: i32 = 0;
    while (y < BENCH_H) : (y += 1) {
        const sy: i32 = y / s;
        var x: i32 = 0;
        while (x < BENCH_W) : (x += 1) {
            const sx: i32 = x / s;
            const off: usize = (@intCast(usize, sy) *
                @intCast(usize, BENCH_W) + @intCast(usize, sx)) * 4;
            const v: u32 = @intCast(u32, dump[off]) |
                (@intCast(u32, dump[off + 1]) << 8) |
                (@intCast(u32, dump[off + 2]) << 16) |
                (@intCast(u32, dump[off + 3]) << 24);
            const r8: u32 = (v >> 16) & 255;
            const g8: u32 = (v >> 8) & 255;
            const b8: u32 = v & 255;
            const c: u16 = @intCast(u16,
                ((r8 >> 3) << 11) | ((g8 >> 2) << 5) | (b8 >> 3));
            h = (h ^ @intCast(u32, c & 255)) *% 16777619;
            h = (h ^ @intCast(u32, c >> 8)) *% 16777619;
        }
    }
    return h;
}

fn runPresentBench(gpa: *std.gpa.Gpa, img: std_image.Image,
    opt: *const Options) void {
    if (!eq(opt.bench_mode, "legacy") and !eq(opt.bench_mode, "shared")) {
        writeStr("z98view: --mode must be legacy or shared\n");
        os.exit(EXIT_ARGS);
    }
    if (!benchPresenterValid(opt.bench_presenter)) {
        writeStr("z98view: --presenter must be auto|gdi|glyph|memory|d3d7\n");
        os.exit(EXIT_ARGS);
    }
    var scenarios: [2]metrics.Scenario = undefined;
    var n: usize = 0;
    if (eq(opt.bench_scenario, "all")) {
        scenarios[0] = .pixel_pan;
        scenarios[1] = .pixel_scale;
        n = 2;
    } else if (eq(opt.bench_scenario, "pixel_pan")) {
        scenarios[0] = .pixel_pan;
        n = 1;
    } else if (eq(opt.bench_scenario, "pixel_scale")) {
        scenarios[0] = .pixel_scale;
        n = 1;
    } else {
        writeStr("z98view: unsupported --scenario (use pixel_pan, pixel_scale, all)\n");
        os.exit(EXIT_ARGS);
    }
    const mem_bytes = benchGpaBytes(gpa);
    var hw_buf: [BENCH_HW_MAX]u8 = undefined;
    var hw: []const u8 = "unspecified";
    if (os.env("PRESENT_HARDWARE")) |v| {
        if (v.len != 0) {
            var hn: usize = v.len;
            if (hn > hw_buf.len) hn = hw_buf.len;
            var hi: usize = 0;
            while (hi < hn) : (hi += 1) hw_buf[hi] = v[hi];
            hw = hw_buf[0..hn];
        }
    }
    var idx: usize = 0;
    while (idx < n) : (idx += 1) {
        const sc = scenarios[idx];
        var gfxp: *px.Gfx = undefined;
        if (opt.bench_windowed) {
            gfxp = px.gfxPxOpenRgb32("z98view bench", @intCast(u32, BENCH_W),
                @intCast(u32, BENCH_H)) catch {
                writeStr("z98view: bench gfxPxOpenRgb32 failed\n");
                os.exit(EXIT_FAIL);
                return;
            };
        } else {
            gfxp = px.gfxPxOpenRgb32Memory(@intCast(u32, BENCH_W),
                @intCast(u32, BENCH_H)) catch {
                writeStr("z98view: bench gfxPxOpenRgb32Memory failed\n");
                os.exit(EXIT_FAIL);
                return;
            };
        }
        const info = px.gfxPxPresenterInfo(gfxp);
        const presenter = info.name;
        const fallback = gfxp.opaque.fallback;
        var sample = metrics.Sample{
            .mode = opt.bench_mode,
            .scenario = metrics.scenarioName(sc),
            .app = "z98view",
            .hardware = hw,
            .presenter = presenter,
            .fallback = fallback,
            .cells = 0,
            .runs = 0,
            .presents = 0,
            .skips = 0,
            .glyph_blits = 0,
            .glyph_hits = 0,
            .glyph_misses = 0,
            .fills = 0,
            .scroll_us = 0,
            .paint_us = 0,
            .present_us = 0,
            .total_us = 0,
            .mem_bytes = mem_bytes,
        };
        const freq = std.time.highResFreq();
        const total_start = std.time.highRes();
        var paint_us: u64 = 0;
        var present_us: u64 = 0;
        var last_scale: i32 = 1;
        var f: u32 = 0;
        while (f < opt.bench_frames) : (f += 1) {
            var ox: i32 = 0;
            var oy: i32 = 0;
            var scale: i32 = 1;
            if (sc == .pixel_pan) {
                const span_x = img.w - BENCH_W;
                const span_y = img.h - BENCH_H;
                var mx = span_x;
                if (mx < 0) mx = 0;
                var my = span_y;
                if (my < 0) my = 0;
                ox = @intCast(i32, (f * 3) % @intCast(u32, mx + 1));
                oy = @intCast(i32, (f * 2) % @intCast(u32, my + 1));
            } else {
                scale = 1 + @intCast(i32, f % 4);
                const sw: i32 = (BENCH_W + scale - 1) / scale;
                const sh: i32 = (BENCH_H + scale - 1) / scale;
                var mx = img.w - sw;
                if (mx < 0) mx = 0;
                var my = img.h - sh;
                if (my < 0) my = 0;
                ox = @intCast(i32, (f * 5) % @intCast(u32, mx + 1));
                oy = @intCast(i32, (f * 3) % @intCast(u32, my + 1));
            }
            last_scale = scale;
            const t0 = std.time.highRes();
            const ok = renderView(gfxp, img, BENCH_W, BENCH_H, ox, oy);
            const t1 = std.time.highRes();
            paint_us += metrics.ticksToUs(t1 - t0, freq);
            if (!ok) {
                writeStr("z98view: bench render failed\n");
                px.gfxPxClose(gfxp);
                os.exit(EXIT_FAIL);
                return;
            }
            const tp0 = std.time.highRes();
            const presented = px.gfxPxPresentScaled(gfxp,
                @intCast(u8, scale), 0);
            const tp1 = std.time.highRes();
            present_us += metrics.ticksToUs(tp1 - tp0, freq);
            if (!presented) {
                writeStr("z98view: bench present failed\n");
                px.gfxPxClose(gfxp);
                os.exit(EXIT_FAIL);
                return;
            }
            px.gfxPxClearFullRepaint(gfxp);
        }
        const total_end = std.time.highRes();
        sample.total_us = metrics.ticksToUs(total_end - total_start, freq);
        sample.paint_us = paint_us;
        sample.present_us = present_us;
        var pst: px.PresenterStats = undefined;
        px.gfxPxPresenterStats(gfxp, &pst);
        sample.presents = pst.presents;
        sample.skips = pst.clean_skips;
        if (opt.bench_verify) {
            if (sample.presents == 0) {
                writeStr("z98view: VERIFY FAIL active zero presents\n");
                px.gfxPxClose(gfxp);
                os.exit(EXIT_FAIL);
                return;
            }
            if (pst.presents != opt.bench_frames or
                pst.pixel_rects != opt.bench_frames or
                gfxp.opaque.damage_count != 0) {
                writeStr("z98view: VERIFY FAIL presenter stats\n");
                px.gfxPxClose(gfxp);
                os.exit(EXIT_FAIL);
                return;
            }
            if (!opt.bench_windowed) {
                const h = hashView565(gfxp, last_scale);
                if (opt.bench_frames == 30 and sc == .pixel_scale) {
                    if (h != Z98VIEW_BENCH_HASH_SCALE) {
                        writeStr("z98view: VERIFY FAIL scenario=pixel_scale hash=");
                        writeU32(h);
                        writeStr("\n");
                        px.gfxPxClose(gfxp);
                        os.exit(EXIT_FAIL);
                        return;
                    }
                } else if (opt.bench_frames == 30 and sc == .pixel_pan) {
                    if (h != Z98VIEW_BENCH_HASH_PAN) {
                        writeStr("z98view: VERIFY FAIL scenario=pixel_pan hash=");
                        writeU32(h);
                        writeStr("\n");
                        px.gfxPxClose(gfxp);
                        os.exit(EXIT_FAIL);
                        return;
                    }
                } else if (h == 0) {
                    writeStr("z98view: VERIFY FAIL empty pixel hash\n");
                    px.gfxPxClose(gfxp);
                    os.exit(EXIT_FAIL);
                    return;
                }
            }
        }
        var lbuf: [1024]u8 = undefined;
        const line = metrics.formatLine(&sample, lbuf[0..]) orelse {
            writeStr("z98view: formatLine failed\n");
            px.gfxPxClose(gfxp);
            os.exit(EXIT_FAIL);
            return;
        };
        std.io.write(line);
        std.io.write("\n");
        px.gfxPxClose(gfxp);
    }
    os.exit(EXIT_OK);
}

fn escEvent() gfx.Event {
    var ev: gfx.Event = undefined;
    ev.kind = gfx.EventKind.key_down;
    ev.ch = 27;
    ev.code = 0x1B;
    ev.x = 0;
    ev.y = 0;
    ev.px = 0;
    ev.py = 0;
    ev.button = 0;
    ev.wheel = 0;
    ev.cols = 0;
    ev.rows = 0;
    ev.mods = 0;
    return ev;
}

fn shouldQuit(ev: *gfx.Event) bool {
    if (ev.kind == gfx.EventKind.close) return true;
    if (ev.kind == gfx.EventKind.key_down) {
        if (ev.code == 0x1B or ev.ch == 27) return true;
    }
    return false;
}

// One event loop for real window input and the synthetic Esc self-test. The
// test hook injects its event through shouldQuit, exactly like a pumped key.
// Probe shared restore every pass (including after wait timeouts) so a surface
// lost while idle is restored and arms full repaint before the next present.
fn pump(g: *px.Gfx, img: std_image.Image, vw: i32, vh: i32,
    esc_test: bool, restore_test: bool) bool {
    var inject = esc_test;
    var inject_restore = restore_test;
    while (true) {
        _ = px.gfxPxRestore(g);
        if (px.gfxPxNeedsFullRepaint(g)) {
            if (!present(g, img, vw, vh)) return false;
            if (restore_test) {
                var pst: px.PresenterStats = undefined;
                px.gfxPxPresenterStats(g, &pst);
                if (pst.presents != 2 or pst.pixel_rects != 2 or
                    pst.forced_presents != 1 or
                    px.gfxPxNeedsFullRepaint(g) or
                    g.opaque.damage_count != 0) return false;
                writeStr(RESTORE_MSG);
                return true;
            }
        }
        var ev: gfx.Event = undefined;
        if (inject) {
            ev = escEvent();
            inject = false;
        } else if (px.gfxPxPollEvent(g, &ev)) {
            // ev populated by the pump
        } else {
            _ = px.gfxPxWaitEvent(g, 50);
            if (inject_restore) {
                inject_restore = false;
                if (!px.gfxPxTestRestore(g)) return false;
            }
            continue;
        }
        if (shouldQuit(&ev)) {
            if (esc_test) writeStr(ESC_MSG);
            return true;
        }
    }
    return false;
}

fn oomPtr() [*]u8 {
    outOfMemory();
    return undefined;
}

fn allocStage(g: *std.gpa.Gpa, size: usize) [*]u8 {
    const p = std.gpa.gpaAlloc(g, size, 8) orelse return oomPtr();
    return p;
}

fn failGpa() std.gpa.Gpa {
    outOfMemory();
    return undefined;
}

fn failFile() file_mod.File {
    writeStr("cannot read image\n");
    os.exit(EXIT_FAIL);
    return undefined;
}

fn failReadSize() i64 {
    writeStr("cannot read image\n");
    os.exit(EXIT_FAIL);
    return -1;
}

fn failReadAll(oom: bool) []const u8 {
    if (oom) outOfMemory();
    writeStr("cannot read image\n");
    os.exit(EXIT_FAIL);
    return "";
}

pub fn main(argc: i32, argv: [*][*]u8) void {
    os.initArgs(argc, argv);
    const opt = parseArgs();

    var cfg = std.gpa.gpaConfigTarget64();
    var g = std.gpa.gpaInit(cfg) catch failGpa();

    // Open and stat the source before allocating the source arena. A file over
    // the 10,000,000 B cap is rejected without allocating or reading it.
    var tiny: [1]u8 = undefined;
    var file_arena = arena_mod.init(tiny[0..]);
    var f = file_mod.open(&file_arena, opt.path, file_mod.Mode.Read) catch failFile();
    const sz = file_mod.size(&f) catch failReadSize();
    file_mod.close(&f);
    if (sz < 0) failRead();
    const src_len: usize = @intCast(usize, sz);
    if (src_len > SOURCE_CAP) tooLarge();
    if (src_len == 0) unreadable();

    const src_ptr = allocStage(&g, src_len);
    var source_arena = arena_mod.init(src_ptr[0..src_len]);
    const src = file_mod.readAll(&source_arena, opt.path) catch |e| failReadAll(e == error.OutOfMemory);

    const fmt = std_image.sniff(src);
    writeStr(openingMsg(fmt));

    const img_ptr = allocStage(&g, IMAGE_BYTES);
    var image_arena = arena_mod.init(img_ptr[0..IMAGE_BYTES]);
    const scratch_ptr = allocStage(&g, SCRATCH_JPEG_BYTES);
    var scratch_arena = arena_mod.init(scratch_ptr[0..SCRATCH_JPEG_BYTES]);

    var wa = workArea(opt.work_w, opt.work_h);
    if (opt.present_bench) {
        wa = cap.ScreenMetrics{ .width = MAX_VIEW_W, .height = MAX_VIEW_H };
    }

    var img: std_image.Image = undefined;
    var tgt: Dims = undefined;
    switch (fmt) {
        .jpeg => {
            const sd = dimsOrFail(src);
            tgt = targetDims(sd.w, sd.h, wa);
            const choice = chooseJpeg(sd, tgt, opt.fit);
            logJpegChoice(choice.scale);
            img = std_jpeg.decodeScaled(src, &image_arena, &scratch_arena,
                DECODE_MAX_PIXELS, choice.scale) catch |e| failImage(e == error.TooLarge, e == error.OutOfMemory, e == error.Unsupported);
        },
        .png => {
            const sd = dimsOrFail(src);
            tgt = targetDims(sd.w, sd.h, wa);
            const choice = choosePng(sd, tgt);
            logPngChoice(choice);
            if (choice.downscale) {
                img = std_png.decodeScaled(src, &image_arena, &scratch_arena, DECODE_MAX_PIXELS,
                    choice.w, choice.h) catch |e| failImage(e == error.TooLarge, e == error.OutOfMemory, e == error.Unsupported);
            } else {
                img = std_png.decode(src, &image_arena, &scratch_arena, DECODE_MAX_PIXELS) catch |e| failImage(e == error.TooLarge, e == error.OutOfMemory, e == error.Unsupported);
            }
        },
        .unsupported => unsupported(),
        else => {
            img = decode(src, &image_arena, &scratch_arena);
            tgt = targetDims(img.w, img.h, wa);
            writeStr(FULL_PATH_MSG);
        },
    }

    // Stage boundary: release the encoded source and decode scratch before the
    // fit compose arena is allocated.
    _ = std.gpa.gpaFree(&g, src_ptr);
    _ = std.gpa.gpaFree(&g, scratch_ptr);

    var shown = img;
    var compose_ptr: [*]u8 = undefined;
    var have_compose = false;
    // A scaled decode can be smaller than the window target (for example a
    // 4000x3000 JPEG at 1/4 is 1000x750); fitCrop upscales it in the compose
    // arena. The default path fills the window; --fit letterboxes.
    if (opt.fit or img.w < tgt.w or img.h < tgt.h) {
        compose_ptr = allocStage(&g, COMPOSE_BYTES);
        have_compose = true;
        var compose_arena = arena_mod.init(compose_ptr[0..COMPOSE_BYTES]);
        const fit_scratch_ptr = allocStage(&g, SCRATCH_FIT_BYTES);
        var fit_scratch = arena_mod.init(fit_scratch_ptr[0..SCRATCH_FIT_BYTES]);
        const mode: u8 = if (opt.fit) std_image.FIT else std_image.FILL;
        shown = std_image.fitCrop(img, tgt.w, tgt.h, mode,
            &compose_arena, &fit_scratch) catch |e| failImage(e == error.TooLarge, e == error.OutOfMemory, false);
        _ = std.gpa.gpaFree(&g, fit_scratch_ptr);
    }

    if (opt.save_path.len != 0) {
        if (!saveBmp(&image_arena, opt.save_path, shown, tgt.w, tgt.h)) {
            writeStr("cannot save image\n");
            os.exit(EXIT_FAIL);
        }
    }

    if (opt.present_bench) {
        runPresentBench(&g, shown, &opt);
    }

    const gfxp = px.gfxPxOpenRgb32(TITLE, @intCast(u32, tgt.w),
        @intCast(u32, tgt.h)) catch failWindow();
    if (!present(gfxp, shown, tgt.w, tgt.h)) {
        writeStr("z98view: could not present image\n");
        px.gfxPxClose(gfxp);
        os.exit(EXIT_FAIL);
    }
    if (!pump(gfxp, shown, tgt.w, tgt.h, opt.esc_test, opt.restore_test)) {
        writeStr("z98view: could not present image\n");
        px.gfxPxClose(gfxp);
        os.exit(EXIT_FAIL);
    }
    px.gfxPxClose(gfxp);

    if (have_compose) _ = std.gpa.gpaFree(&g, compose_ptr);
    _ = std.gpa.gpaFree(&g, img_ptr);
    os.exit(EXIT_OK);
}
