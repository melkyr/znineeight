// main.zig — z98wall: P5-M3 wallpaper composer/setter (spec §8.2).
//
// Task 13 usage (local override; Task 14 keeps it and adds --folder/config):
//   z98wall.exe --once IMAGE.JPG
//
// Flow: stat the encoded source (reject >10,000,000 B), decode with
// max_pixels = 2_000_000, FILL/fit to the primary screen size, stamp the
// deterministic date/credit watermark, stream wall.bmp as an exactly
// screen-sized 24-bit bottom-up BMP, and call std_shell.setWallpaper.
// TooLarge/unreadable/unsupported sources are skipped and the last wallpaper is
// kept; only allocation/write/SPI failures exit non-zero.
//
// Three GPA-backed stage arenas keep the live image-pipeline budget at or below
// 24,000,000 B: source (<=10,000,000 B, freed after decode), decoded image
// (8,000,000 B), JPEG decode scratch (<=6,000,000 B, freed after decode), plus
// the per-image compose arena (8,000,000 B) and fit scratch (8,000,000 B, freed
// after fit). The BMP is streamed one row at a time, so source + screen + BMP
// never coexist. No static 40 MiB BSS.
//
// Z98 subset only; direct imports (no std barrel except std).

const std = @import("std");
const arena_mod = @import("std_arena.zig");
const os = @import("std_os.zig");
const file_mod = @import("std_file.zig");
const bmp = @import("std_bmp.zig");
const cap = @import("std_gdi_capture.zig");
const shell = @import("std_shell.zig");
const std_image = @import("std_image.zig");
const std_png = @import("std_png.zig");
const std_jpeg = @import("std_jpeg.zig");
const std_gif = @import("std_gif.zig");
const std_tga = @import("std_tga.zig");
const std_pnm = @import("std_pnm.zig");
const wall = @import("wall.zig");

const EXIT_OK: i32 = 0;
const EXIT_FAIL: i32 = 1;
const EXIT_ARGS: i32 = 2;

const DECODE_MAX_PIXELS: i32 = 2000000;
const SOURCE_CAP: usize = 10000000;
const IMAGE_BYTES: usize = 8000000;
const SCRATCH_JPEG_BYTES: usize = 6000000;
const COMPOSE_BYTES: usize = 8000000;
const SCRATCH_FIT_BYTES: usize = 8000000;

const WALL_NAME: []const u8 = "wall.bmp";
const PATH_STORE_BYTES: usize = 4096;
const PATH_OUT_BYTES: usize = 4200;

const MSG_TOO_LARGE: []const u8 =
    "z98wall: image too large; keeping last wallpaper\n";
const MSG_UNREADABLE: []const u8 =
    "z98wall: unreadable image; keeping last wallpaper\n";
const MSG_UNSUPPORTED: []const u8 =
    "z98wall: unsupported format; keeping last wallpaper\n";
const MSG_READ: []const u8 =
    "z98wall: cannot read image; keeping last wallpaper\n";
const MSG_OOM: []const u8 = "z98wall: out of memory\n";
const MSG_WRITE: []const u8 = "z98wall: cannot write wall.bmp\n";
const MSG_SET: []const u8 = "z98wall: cannot set wallpaper\n";
const MSG_OK: []const u8 = "z98wall: wallpaper set\n";

const DEC_OK: u8 = 0;
const DEC_TOO_LARGE: u8 = 1;
const DEC_UNREADABLE: u8 = 2;
const DEC_UNSUPPORTED: u8 = 3;
const DEC_OOM: u8 = 4;

const Options = struct {
    once_path: []const u8,
};

fn eq(a: []const u8, b: []const u8) bool {
    return std.str.eql(a, b);
}

fn writeStr(s: []const u8) void {
    if (s.len != 0) std.io.write(s);
}

fn usage() void {
    writeStr("usage: z98wall --once <image>\n");
    writeStr("  formats: PNG/JPEG/GIF/BMP/TGA/PNM\n");
}

fn parseArgs() Options {
    var opt = Options{ .once_path = "" };
    var i: usize = 1;
    while (i < os.argc()) : (i += 1) {
        const a = os.argv(i);
        if (eq(a, "--once")) {
            i += 1;
            if (i >= os.argc() or opt.once_path.len != 0) {
                usage();
                os.exit(EXIT_ARGS);
            }
            opt.once_path = os.argv(i);
        } else {
            usage();
            os.exit(EXIT_ARGS);
        }
    }
    if (opt.once_path.len == 0) {
        usage();
        os.exit(EXIT_ARGS);
    }
    return opt;
}

fn classify(too_large: bool, oom: bool) u8 {
    if (oom) return DEC_OOM;
    if (too_large) return DEC_TOO_LARGE;
    return DEC_UNREADABLE;
}

// Decode into `out` and return a status code. An out-param avoids returning a
// struct that carries an `undefined` image field (Z98 lowers that inner
// `undefined` to an int in the emitted C).
fn decode(src: []const u8, image_arena: *arena_mod.Arena,
    scratch: *arena_mod.Arena, out: *std_image.Image) u8 {
    const fmt = std_image.sniff(src);
    switch (fmt) {
        .png => {
            out.* = std_png.decode(src, image_arena, DECODE_MAX_PIXELS) catch |e| return classify(e == error.TooLarge, e == error.OutOfMemory);
            return DEC_OK;
        },
        .jpeg => {
            out.* = std_jpeg.decode(src, image_arena, scratch, DECODE_MAX_PIXELS) catch |e| return classify(e == error.TooLarge, e == error.OutOfMemory);
            return DEC_OK;
        },
        .gif => {
            out.* = std_gif.decode(src, image_arena, DECODE_MAX_PIXELS) catch |e| return classify(e == error.TooLarge, e == error.OutOfMemory);
            return DEC_OK;
        },
        .bmp => {
            out.* = bmp.read(src, image_arena, DECODE_MAX_PIXELS) catch |e| return classify(e == error.TooLarge, e == error.OutOfMemory);
            return DEC_OK;
        },
        .tga => {
            out.* = std_tga.decode(src, image_arena, DECODE_MAX_PIXELS) catch |e| return classify(e == error.TooLarge, e == error.OutOfMemory);
            return DEC_OK;
        },
        .pnm => {
            out.* = std_pnm.decode(src, image_arena, DECODE_MAX_PIXELS) catch |e| return classify(e == error.TooLarge, e == error.OutOfMemory);
            return DEC_OK;
        },
        .unsupported => return DEC_UNSUPPORTED,
        .unknown => return DEC_UNREADABLE,
        else => return DEC_UNREADABLE,
    }
}

fn screenSize() cap.ScreenMetrics {
    var sm = cap.ScreenMetrics{ .width = 1024, .height = 768 };
    const got = cap.screenMetrics() catch return sm;
    if (got.width > 0 and got.height > 0) {
        sm.width = got.width;
        sm.height = got.height;
    }
    return sm;
}

fn failGpa() std.gpa.Gpa {
    writeStr(MSG_OOM);
    os.exit(EXIT_FAIL);
    return undefined;
}

fn oomPtr() [*]u8 {
    writeStr(MSG_OOM);
    os.exit(EXIT_FAIL);
    return undefined;
}

fn allocStage(g: *std.gpa.Gpa, size: usize) [*]u8 {
    const p = std.gpa.gpaAlloc(g, size, 8) orelse return oomPtr();
    return p;
}

fn buildWallPath(out: []u8) []const u8 {
    var store: [PATH_STORE_BYTES]u8 = undefined;
    var ar = arena_mod.init(store[0..]);
    const cwd = os.cwd(&ar) catch return WALL_NAME;
    const sep: u8 = if (@isWindows()) '\\' else '/';
    if (cwd.len + 1 + WALL_NAME.len >= out.len) return WALL_NAME;
    var i: usize = 0;
    while (i < cwd.len) : (i += 1) out[i] = cwd[i];
    out[cwd.len] = sep;
    var j: usize = 0;
    while (j < WALL_NAME.len) : (j += 1) out[cwd.len + 1 + j] = WALL_NAME[j];
    return out[0..cwd.len + 1 + WALL_NAME.len];
}

// Catch-expression helpers. Z98 lowers a noreturn catch *block* poorly (it
// emits a fallthrough value of the wrong type), so failures return a
// never-returned value of the expected type instead, as in z98view.
fn failOpen() file_mod.File {
    writeStr(MSG_READ);
    os.exit(EXIT_OK);
    return undefined;
}

fn failSize(f: *file_mod.File) i64 {
    file_mod.close(f);
    writeStr(MSG_READ);
    os.exit(EXIT_OK);
    return -1;
}

fn failReadAll(oom: bool, g: *std.gpa.Gpa, ptr: [*]u8) []const u8 {
    _ = std.gpa.gpaFree(g, ptr);
    if (oom) {
        writeStr(MSG_OOM);
        os.exit(EXIT_FAIL);
    }
    writeStr(MSG_READ);
    os.exit(EXIT_OK);
    return "";
}

fn failCompose(oom: bool, g: *std.gpa.Gpa, fit_ptr: [*]u8,
    compose_ptr: [*]u8, img_ptr: [*]u8) std_image.Image {
    _ = std.gpa.gpaFree(g, fit_ptr);
    _ = std.gpa.gpaFree(g, compose_ptr);
    _ = std.gpa.gpaFree(g, img_ptr);
    if (oom) {
        writeStr(MSG_OOM);
        os.exit(EXIT_FAIL);
    }
    writeStr(MSG_TOO_LARGE);
    os.exit(EXIT_OK);
    return undefined;
}

fn failWrite(g: *std.gpa.Gpa, compose_ptr: [*]u8, img_ptr: [*]u8) void {
    _ = std.gpa.gpaFree(g, compose_ptr);
    _ = std.gpa.gpaFree(g, img_ptr);
    writeStr(MSG_WRITE);
    os.exit(EXIT_FAIL);
}

fn failSet() void {
    writeStr(MSG_SET);
    os.exit(EXIT_FAIL);
}

pub fn main(argc: i32, argv: [*][*]u8) void {
    os.initArgs(argc, argv);
    const opt = parseArgs();

    var cfg = std.gpa.gpaConfigTarget64();
    var g = std.gpa.gpaInit(cfg) catch failGpa();

    const sm = screenSize();

    // Open and stat the source before allocating the source arena: a file over
    // the 10,000,000 B cap is skipped without being allocated or read.
    var tiny: [1]u8 = undefined;
    var file_arena = arena_mod.init(tiny[0..]);
    var f = file_mod.open(&file_arena, opt.once_path, file_mod.Mode.Read) catch failOpen();
    const sz = file_mod.size(&f) catch failSize(&f);
    file_mod.close(&f);
    if (sz < 0) {
        writeStr(MSG_READ);
        os.exit(EXIT_OK);
    }
    const src_len: usize = @intCast(usize, sz);
    if (src_len == 0) {
        writeStr(MSG_UNREADABLE);
        os.exit(EXIT_OK);
    }
    if (src_len > SOURCE_CAP) {
        writeStr(MSG_TOO_LARGE);
        os.exit(EXIT_OK);
    }

    const src_ptr = allocStage(&g, src_len);
    var source_arena = arena_mod.init(src_ptr[0..src_len]);
    const src = file_mod.readAll(&source_arena, opt.once_path) catch |e| failReadAll(e == error.OutOfMemory, &g, src_ptr);

    const img_ptr = allocStage(&g, IMAGE_BYTES);
    var image_arena = arena_mod.init(img_ptr[0..IMAGE_BYTES]);
    const scratch_ptr = allocStage(&g, SCRATCH_JPEG_BYTES);
    var scratch_arena = arena_mod.init(scratch_ptr[0..SCRATCH_JPEG_BYTES]);

    var decoded_img: std_image.Image = undefined;
    const dec_status = decode(src, &image_arena, &scratch_arena, &decoded_img);

    // Stage boundary: release the encoded source and decode scratch before the
    // compose arena is allocated.
    _ = std.gpa.gpaFree(&g, src_ptr);
    _ = std.gpa.gpaFree(&g, scratch_ptr);

    if (dec_status != DEC_OK) {
        _ = std.gpa.gpaFree(&g, img_ptr);
        if (dec_status == DEC_OOM) {
            writeStr(MSG_OOM);
            os.exit(EXIT_FAIL);
        }
        if (dec_status == DEC_TOO_LARGE) {
            writeStr(MSG_TOO_LARGE);
        } else if (dec_status == DEC_UNSUPPORTED) {
            writeStr(MSG_UNSUPPORTED);
        } else {
            writeStr(MSG_UNREADABLE);
        }
        os.exit(EXIT_OK);
    }

    const compose_ptr = allocStage(&g, COMPOSE_BYTES);
    var compose_arena = arena_mod.init(compose_ptr[0..COMPOSE_BYTES]);
    const fit_scratch_ptr = allocStage(&g, SCRATCH_FIT_BYTES);
    var fit_scratch = arena_mod.init(fit_scratch_ptr[0..SCRATCH_FIT_BYTES]);

    const composed = wall.compose(sm.width, sm.height, decoded_img,
        &compose_arena, &fit_scratch) catch |e| failCompose(e == error.OutOfMemory, &g, fit_scratch_ptr, compose_ptr, img_ptr);
    _ = std.gpa.gpaFree(&g, fit_scratch_ptr);

    var row_buf: [wall.MAX_ROW_BYTES]u8 = undefined;
    var path_arena_store: [1]u8 = undefined;
    var path_arena = arena_mod.init(path_arena_store[0..]);
    wall.writeBmp(WALL_NAME, composed, row_buf[0..], &path_arena) catch failWrite(&g, compose_ptr, img_ptr);

    // The BMP is complete and streamed; the screen image can go before SPI.
    _ = std.gpa.gpaFree(&g, compose_ptr);
    _ = std.gpa.gpaFree(&g, img_ptr);

    var abs_buf: [PATH_OUT_BYTES]u8 = undefined;
    const abs_path = buildWallPath(abs_buf[0..]);
    shell.setWallpaper(abs_path) catch failSet();
    writeStr(MSG_OK);
    os.exit(EXIT_OK);
}
