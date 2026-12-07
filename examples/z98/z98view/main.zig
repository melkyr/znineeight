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
// through std_gfx_px (DD-first with the stdlib GDI banded fallback), and exit
// on Esc or window close. `--save` writes the visible image as a bottom-up
// 24-bit BMP. No zoom, tray, or timers.
//
// `--esc-test` is the documented self-test hook: after open/fit/present it
// feeds exactly one synthetic Esc through the same event handler the window
// pump uses, prints `z98view: esc-test ok`, and exits 0.
//
// Decode is capped at max_pixels = 2_000_000; TooLarge prints
// `image too large`. Unsupported formats print the conversion guidance and
// unknown/undecodable data prints `unreadable image`.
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
const std_gif = @import("std_gif.zig");
const std_tga = @import("std_tga.zig");
const std_pnm = @import("std_pnm.zig");

const EXIT_OK: i32 = 0;
const EXIT_FAIL: i32 = 1;
const EXIT_ARGS: i32 = 2;

const DECODE_MAX_PIXELS: i32 = 2000000;
const MAX_VIEW_W: i32 = 1600;
const MAX_VIEW_H: i32 = 1200;
const MAX_ROW_BYTES: usize = ((MAX_VIEW_W * 24 + 31) / 32) * 4;

// The decoder arena holds the source bytes plus the decoded/fitted RGBA image.
// A 2M-pixel cap is 8 MiB of RGBA; JPEG planes and an EXIF rotation can add
// several more buffers before the call returns.
const ARENA_BUF: usize = 40 * 1024 * 1024;

const TITLE: []const u8 = "z98view";
const UNSUPPORTED_MSG: []const u8 =
    "unsupported format; convert to PNG/JPEG/GIF/BMP/TGA/PNM\n";
const UNREADABLE_MSG: []const u8 = "unreadable image\n";
const TOO_LARGE_MSG: []const u8 = "image too large\n";
const ESC_MSG: []const u8 = "z98view: esc-test ok\n";

// SPI_GETWORKAREA (winuser.h). Declared locally so the app stays independent of
// the shell PAL; user32 is already in the Win9x link line.
const SPI_GETWORKAREA: u32 = 0x0030;

const WinRect = struct { left: i32, top: i32, right: i32, bottom: i32 };

pub extern "stdcall" fn SystemParametersInfoA(uiAction: u32, uiParam: u32,
    pvParam: *void, fWinIni: u32) i32;

var g_arena_buf: [ARENA_BUF]u8 = undefined;
var g_row_buf: [MAX_ROW_BYTES]u8 = undefined;

const Options = struct {
    path: []const u8,
    save_path: []const u8,
    fit: bool,
    esc_test: bool,
};

fn eq(a: []const u8, b: []const u8) bool {
    return std.str.eql(a, b);
}

fn writeStr(s: []const u8) void {
    if (s.len != 0) std.io.write(s);
}

fn usage() void {
    writeStr("usage: z98view <image> [--fit] [--save out.bmp] [--esc-test]\n");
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
// Catch-expression helpers: Z98 lowers a noreturn catch *block* poorly here,
// so failures produce a never-returned value of the expected type instead.
fn failImage(too_large: bool) std_image.Image {
    if (too_large) tooLarge();
    unreadable();
    return undefined;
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

fn parseArgs() Options {
    var opt = Options{
        .path = "",
        .save_path = "",
        .fit = false,
        .esc_test = false,
    };
    var i: usize = 1;
    while (i < os.argc()) : (i += 1) {
        const a = os.argv(i);
        if (eq(a, "--fit")) {
            opt.fit = true;
        } else if (eq(a, "--esc-test")) {
            opt.esc_test = true;
        } else if (eq(a, "--save")) {
            i += 1;
            if (i >= os.argc()) {
                usage();
                os.exit(EXIT_ARGS);
            }
            opt.save_path = os.argv(i);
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

fn workArea() cap.ScreenMetrics {
    var wa = cap.ScreenMetrics{ .width = 1024, .height = 768 };
    const sm = cap.screenMetrics() catch return wa;
    wa.width = sm.width;
    wa.height = sm.height;
    if (@isWindows()) {
        var rc = WinRect{ .left = 0, .top = 0, .right = 0, .bottom = 0 };
        if (SystemParametersInfoA(SPI_GETWORKAREA, 0,
            @ptrCast(*void, &rc), 0) != 0) {
            const w = rc.right - rc.left;
            const h = rc.bottom - rc.top;
            if (w > 0 and h > 0) {
                wa.width = w;
                wa.height = h;
            }
        }
    }
    if (wa.width <= 0) wa.width = 1024;
    if (wa.height <= 0) wa.height = 768;
    return wa;
}

fn decode(src: []const u8, arena: *arena_mod.Arena) std_image.Image {
    const fmt = std_image.sniff(src);
    switch (fmt) {
        .png => return std_png.decode(src, arena, DECODE_MAX_PIXELS) catch |e| failImage(e == error.TooLarge),
        .jpeg => return std_jpeg.decode(src, arena, DECODE_MAX_PIXELS) catch |e| failImage(e == error.TooLarge),
        .gif => return std_gif.decode(src, arena, DECODE_MAX_PIXELS) catch |e| failImage(e == error.TooLarge),
        .bmp => return bmp.read(src, arena, DECODE_MAX_PIXELS) catch |e| failImage(e == error.TooLarge),
        .tga => return std_tga.decode(src, arena, DECODE_MAX_PIXELS) catch |e| failImage(e == error.TooLarge),
        .pnm => return std_pnm.decode(src, arena, DECODE_MAX_PIXELS) catch |e| failImage(e == error.TooLarge),
        .unsupported => unsupported(),
        .unknown => unreadable(),
        else => unreadable(),
    }
    return undefined;
}

const Dims = struct { w: i32, h: i32 };

fn viewDims(img: std_image.Image) Dims {
    const wa = workArea();
    var w = img.w;
    var h = img.h;
    if (w > wa.width) w = wa.width;
    if (h > wa.height) h = wa.height;
    if (w > MAX_VIEW_W) w = MAX_VIEW_W;
    if (h > MAX_VIEW_H) h = MAX_VIEW_H;
    if (w < 1) w = 1;
    if (h < 1) h = 1;
    return .{ .w = w, .h = h };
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

fn present(g: *px.Gfx, img: std_image.Image, vw: i32, vh: i32) bool {
    const sf = px.gfxPxLock(g) catch return false;
    if (sf.pitch <= 0) {
        px.gfxPxUnlock(g);
        return false;
    }
    var maxw: i32 = vw;
    if (maxw > @intCast(i32, sf.w)) maxw = @intCast(i32, sf.w);
    var maxh: i32 = vh;
    if (maxh > @intCast(i32, sf.h)) maxh = @intCast(i32, sf.h);
    var y: i32 = 0;
    while (y < maxh) : (y += 1) {
        const srow: usize = @intCast(usize, y) * img.stride;
        const drow: usize = @intCast(usize, y) * @intCast(usize, sf.pitch);
        var x: i32 = 0;
        while (x < maxw) : (x += 1) {
            const off: usize = srow + @intCast(usize, x) * 4;
            const r: u32 = @intCast(u32, img.pixels[off]);
            const gg: u32 = @intCast(u32, img.pixels[off + 1]);
            const b: u32 = @intCast(u32, img.pixels[off + 2]);
            const c: u16 = @intCast(u16,
                ((r >> 3) << 11) | ((gg >> 2) << 5) | (b >> 3));
            const dst: usize = drow + @intCast(usize, x) * 2;
            sf.pixels[dst] = @intCast(u8, @intCast(u32, c) & 255);
            sf.pixels[dst + 1] = @intCast(u8, @intCast(u32, c) >> 8);
        }
    }
    px.gfxPxUnlock(g);
    px.gfxPxPresent(g, 0, 0, maxw, maxh);
    return true;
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
fn pump(g: *px.Gfx, esc_test: bool) void {
    var inject = esc_test;
    while (true) {
        var ev: gfx.Event = undefined;
        if (inject) {
            ev = escEvent();
            inject = false;
        } else if (px.gfxPxPollEvent(g, &ev)) {
            // ev populated by the pump
        } else {
            _ = px.gfxPxWaitEvent(g, 50);
            continue;
        }
        if (shouldQuit(&ev)) {
            if (esc_test) writeStr(ESC_MSG);
            return;
        }
    }
}

pub fn main(argc: i32, argv: [*][*]u8) void {
    os.initArgs(argc, argv);
    const opt = parseArgs();

    var arena = arena_mod.init(g_arena_buf[0..]);
    const src = file_mod.readAll(&arena, opt.path) catch failRead();

    const img = decode(src, &arena);

    const vd = viewDims(img);
    var shown = img;
    if (opt.fit) {
        shown = std_image.fitCrop(img, vd.w, vd.h, std_image.FIT, &arena) catch |e| failImage(e == error.TooLarge or e == error.OutOfMemory);
    }

    if (opt.save_path.len != 0) {
        if (!saveBmp(&arena, opt.save_path, shown, vd.w, vd.h)) {
            writeStr("cannot save image\n");
            os.exit(EXIT_FAIL);
        }
    }

    const g = px.gfxPxOpen(TITLE, @intCast(u32, vd.w), @intCast(u32, vd.h)) catch failWindow();
    if (!present(g, shown, vd.w, vd.h)) {
        writeStr("z98view: could not present image\n");
        px.gfxPxClose(g);
        os.exit(EXIT_FAIL);
    }
    pump(g, opt.esc_test);
    px.gfxPxClose(g);
    os.exit(EXIT_OK);
}
