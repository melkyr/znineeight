// main.zig — z98wall: P5-M3 wallpaper composer/setter (spec §8.2).
//
// Worker usage: no-arg `z98wall.exe --once` performs one configured
// rotation/fetch tick; `--once IMAGE.JPG` is the local override; `--resident`
// is a synchronous self-test tick only.
//
// Flow: stat the encoded source (reject >10,000,000 B), decode with
// max_pixels = 2_000_000, FILL/fit to the primary screen size, stamp the
// top-right calendar for the PC's local date (plus optional wall.ini credit),
// stream wall.bmp as an exactly screen-sized 24-bit bottom-up BMP, and call
// std_shell.setWallpaper.
// TooLarge/unreadable/unsupported sources are skipped and the last wallpaper is
// kept; only allocation/write/SPI failures exit non-zero.
//
// Three GPA-backed stage arenas keep the live image-pipeline budget at or below
// 24,000,000 B: source (<=10,000,000 B, freed after decode), decoded image
// (8,000,000 B), JPEG decode scratch (<=6,000,000 B, freed after decode), plus
// the per-image compose arena (8,000,000 B) and fit scratch (8,000,000 B, freed
// after fit). The BMP is streamed one row at a time, so source + screen + BMP
// never coexist. No static 40 MiB BSS. Worker/scratch buffers (folder store,
// abs path, BMP row, Manifest, calendar cell) are GPA/arena-backed, and one
// cleanup helper calls gpaDeinit on success and every error path.
//
// Z98 subset only; direct imports (no std barrel except std).

const std = @import("std");
const arena_mod = @import("std_arena.zig");
const os = @import("std_os.zig");
const file_mod = @import("std_file.zig");
const bmp = @import("std_bmp.zig");
const cap = @import("std_gdi_capture.zig");
const shell = @import("std_shell.zig");
const resident = @import("std_resident.zig");
const std_image = @import("std_image.zig");
const std_png = @import("std_png.zig");
const std_jpeg = @import("std_jpeg.zig");
const std_gif = @import("std_gif.zig");
const std_tga = @import("std_tga.zig");
const std_pnm = @import("std_pnm.zig");
const crypto = @import("std_crypto.zig");
const http = @import("std_http.zig");
const tls_http = @import("../common/tls_http.zig");
const wall = @import("wall.zig");
const cache = @import("cache.zig");
const fetch = @import("fetch.zig");
const ingest = @import("ingest.zig");

const EXIT_OK: i32 = 0;
const EXIT_FAIL: i32 = 1;
const EXIT_ARGS: i32 = 2;

const DECODE_MAX_PIXELS: i32 = 2000000;
const SOURCE_CAP: usize = 10000000;
const IMAGE_BYTES: usize = 8000000;
const SCRATCH_JPEG_BYTES: usize = 6000000;
const COMPOSE_BYTES: usize = 8000000;
const SCRATCH_FIT_BYTES: usize = 8000000;
const NTFY_NET_BYTES: usize = 8 * 1024 * 1024;

const WALL_NAME: []const u8 = "wall.bmp";
const WALL_INI: []const u8 = "wall.ini";
const PATH_STORE_BYTES: usize = 4096;
const PATH_OUT_BYTES: usize = 4200;
const FOLDER_STORE_BYTES: usize = 65536;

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
const MSG_FETCH: []const u8 =
    "z98wall: fetch unsupported; keeping last wallpaper\n";
const MSG_FETCH_FAIL: []const u8 =
    "z98wall: fetch failed; keeping last wallpaper\n";
const MSG_MANIFEST: []const u8 =
    "z98wall: manifest unreadable; keeping last wallpaper\n";
const MSG_EMPTY: []const u8 =
    "z98wall: collection empty; keeping last wallpaper\n";
const MSG_SCALE_FULL: []const u8 = "z98wall: scale=full\n";
const MSG_SCALE_HALF: []const u8 = "z98wall: scale=1/2\n";
const MSG_SCALE_QUARTER: []const u8 = "z98wall: scale=1/4\n";
const MSG_SCALE_EIGHTH: []const u8 = "z98wall: scale=1/8\n";
const MSG_PNG_DOWNSCALE: []const u8 = "z98wall: png-downscale=";
const MSG_INGEST_ACCEPT: []const u8 = "z98wall: ingest accept\n";
const MSG_INGEST_DUPLICATE: []const u8 =
    "z98wall: ingest duplicate\n";
const MSG_INGEST_UNSUPPORTED: []const u8 =
    "z98wall: ingest reject unsupported\n";
const MSG_INGEST_OVERSIZED: []const u8 =
    "z98wall: ingest reject oversized\n";
const MSG_INGEST_UNREADABLE: []const u8 =
    "z98wall: ingest reject unreadable\n";
const MSG_INGEST_MOVE: []const u8 =
    "z98wall: ingest move failed\n";
const MSG_INGEST_NTFY_OK: []const u8 = "z98wall: ingest ntfy ok\n";
const MSG_INGEST_NTFY_FAIL: []const u8 = "z98wall: ingest ntfy failed\n";

const DEC_OK: u8 = 0;
const DEC_TOO_LARGE: u8 = 1;
const DEC_UNREADABLE: u8 = 2;
const DEC_UNSUPPORTED: u8 = 3;
const DEC_OOM: u8 = 4;

// Exact Win32 SYSTEMTIME field layout (eight WORD/u16 fields in order). The
// calendar uses the PC's local date; the portable/UTC std_time path is not
// involved, so main.zig owns this small local declaration.
const WinSystemTime = struct {
    year: u16,
    month: u16,
    day_of_week: u16,
    day: u16,
    hour: u16,
    minute: u16,
    second: u16,
    millis: u16,
};

extern "stdcall" fn GetLocalTime(lpSystemTime: *WinSystemTime) void;

fn localDate() wall.Date {
    var wst: WinSystemTime = undefined;
    GetLocalTime(&wst);
    return wall.Date{
        .year = @intCast(i32, wst.year),
        .month = @intCast(i32, wst.month),
        .day = @intCast(i32, wst.day),
    };
}

const Options = struct {
    once: bool,
    once_path: []const u8,
    folder_path: []const u8,
    resident: bool,
    ingest_path: []const u8,
};

fn eq(a: []const u8, b: []const u8) bool {
    return std.str.eql(a, b);
}

fn writeStr(s: []const u8) void {
    if (s.len != 0) std.io.write(s);
}

fn usage() void {
    writeStr("usage: z98wall [--once [image]] [--folder <dir>] [--ingest <file>] [--resident]\n");
    writeStr("  --once            one configured rotation/fetch tick (worker)\n");
    writeStr("  --once <image>    local image override\n");
    writeStr("  --ingest <file>   add one inbox photo to COLLECT and set it\n");
    writeStr("  no option         use wall.ini mode (folder/collection/fetch)\n");
    writeStr("  formats: PNG/JPEG/GIF/BMP/TGA/PNM\n");
}

fn isOptionArg(a: []const u8) bool {
    return a.len >= 2 and a[0] == '-' and a[1] == '-';
}

fn parseArgs() Options {
    var opt = Options{
        .once = false,
        .once_path = "",
        .folder_path = "",
        .resident = false,
        .ingest_path = "",
    };
    var i: usize = 1;
    while (i < os.argc()) : (i += 1) {
        const a = os.argv(i);
        if (eq(a, "--once")) {
            if (opt.once or opt.once_path.len != 0) {
                usage();
                cleanupExit(EXIT_ARGS);
            }
            opt.once = true;
            // An image argument is optional: no image means one configured
            // rotation/fetch tick (the worker entry point).
            if (i + 1 < os.argc()) {
                const nxt = os.argv(i + 1);
                if (!isOptionArg(nxt)) {
                    i += 1;
                    opt.once_path = os.argv(i);
                }
            }
        } else if (eq(a, "--folder")) {
            i += 1;
            if (i >= os.argc() or opt.folder_path.len != 0) {
                usage();
                cleanupExit(EXIT_ARGS);
            }
            opt.folder_path = os.argv(i);
        } else if (eq(a, "--ingest")) {
            i += 1;
            if (i >= os.argc() or opt.ingest_path.len != 0 or isOptionArg(os.argv(i))) {
                usage();
                cleanupExit(EXIT_ARGS);
            }
            opt.ingest_path = os.argv(i);
        } else if (eq(a, "--resident")) {
            opt.resident = true;
        } else {
            usage();
            cleanupExit(EXIT_ARGS);
        }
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
            out.* = std_png.decode(src, image_arena, scratch, DECODE_MAX_PIXELS) catch |e| return classify(e == error.TooLarge, e == error.OutOfMemory);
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

fn scaleStatus(status: wall.SelectStatus) u8 {
    if (status == .out_of_memory) return DEC_OOM;
    if (status == .too_large) return DEC_TOO_LARGE;
    return DEC_OK;
}

fn jpegScaleFor(denom: i32) std_jpeg.JpegScale {
    if (denom == 2) return .half;
    if (denom == 4) return .quarter;
    if (denom == 8) return .eighth;
    return .full;
}

fn logJpegScale(denom: i32) void {
    if (denom == 2) {
        writeStr(MSG_SCALE_HALF);
        return;
    }
    if (denom == 4) {
        writeStr(MSG_SCALE_QUARTER);
        return;
    }
    if (denom == 8) {
        writeStr(MSG_SCALE_EIGHTH);
        return;
    }
    writeStr(MSG_SCALE_FULL);
}

fn logPngDownscale(w: i32, h: i32) void {
    writeStr(MSG_PNG_DOWNSCALE);
    std.io.printInt(w);
    writeStr("x");
    std.io.printInt(h);
    writeStr("\n");
}

// Decode at the screen target: JPEG picks a scaled IDCT and PNG row-downscales
// through the Task 10 policy in wall.zig; other formats keep full decode. The
// chosen path is logged. Selection failure is classified as too large vs out of
// memory; the caller keeps the last wallpaper for TooLarge/Unreadable.
fn decodeForScreen(src: []const u8, sm: cap.ScreenMetrics,
    image_arena: *arena_mod.Arena, scratch: *arena_mod.Arena,
    out: *std_image.Image) u8 {
    const fmt = std_image.sniff(src);
    switch (fmt) {
        .jpeg => {
            const sd = std_jpeg.jpegDimensions(src) catch |e| return classify(e == error.TooLarge, e == error.OutOfMemory);
            const choice = wall.chooseJpegScale(sd.w, sd.h, sm.width, sm.height,
                DECODE_MAX_PIXELS, SCRATCH_FIT_BYTES);
            const st = scaleStatus(choice.status);
            if (st != DEC_OK) return st;
            logJpegScale(choice.denom);
            out.* = std_jpeg.decodeScaled(src, image_arena, scratch,
                DECODE_MAX_PIXELS, jpegScaleFor(choice.denom)) catch |e| return classify(e == error.TooLarge, e == error.OutOfMemory);
            return DEC_OK;
        },
        .png => {
            const sd = std_png.pngDimensions(src) catch |e| return classify(e == error.TooLarge, e == error.OutOfMemory);
            const choice = wall.choosePngScale(sd.w, sd.h, sm.width, sm.height,
                DECODE_MAX_PIXELS);
            const st = scaleStatus(choice.status);
            if (st != DEC_OK) return st;
            if (choice.downscale) {
                logPngDownscale(choice.w, choice.h);
                out.* = std_png.decodeScaled(src, image_arena, scratch, DECODE_MAX_PIXELS,
                    choice.w, choice.h) catch |e| return classify(e == error.TooLarge, e == error.OutOfMemory);
            } else {
                writeStr(MSG_SCALE_FULL);
                out.* = std_png.decode(src, image_arena, scratch, DECODE_MAX_PIXELS) catch |e| return classify(e == error.TooLarge, e == error.OutOfMemory);
            }
            return DEC_OK;
        },
        else => {
            const st = decode(src, image_arena, scratch, out);
            if (st == DEC_OK) writeStr(MSG_SCALE_FULL);
            return st;
        },
    }
}

// Single exit helper: deinit the process GPA (freeing every live stage) before
// terminating. Every path routes here instead of calling os.exit directly.
fn cleanupExit(code: i32) noreturn {
    if (g_wall_gpa_live) {
        std.gpa.gpaDeinit(&g_wall_gpa);
        g_wall_gpa_live = false;
    }
    os.exit(code);
}

fn failGpa() std.gpa.Gpa {
    writeStr(MSG_OOM);
    cleanupExit(EXIT_FAIL);
    return undefined;
}

fn initGpa() void {
    if (g_wall_gpa_live) return;
    var gcfg = std.gpa.gpaConfigTarget64();
    g_wall_gpa = std.gpa.gpaInit(gcfg) catch failGpa();
    g_wall_gpa_live = true;
}

fn oomPtr() [*]u8 {
    writeStr(MSG_OOM);
    cleanupExit(EXIT_FAIL);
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
fn readSource(g: *std.gpa.Gpa, path: []const u8, arena: *arena_mod.Arena,
    src_ptr: [*]u8) ?[]const u8 {
    const src = file_mod.readAll(arena, path) catch |e| {
        _ = std.gpa.gpaFree(g, src_ptr);
        if (e == error.OutOfMemory) {
            writeStr(MSG_OOM);
            cleanupExit(EXIT_FAIL);
        }
        writeStr(MSG_READ);
        return null;
    };
    return src;
}

fn failCompose(oom: bool, g: *std.gpa.Gpa, fit_ptr: [*]u8,
    compose_ptr: [*]u8, img_ptr: [*]u8) std_image.Image {
    _ = std.gpa.gpaFree(g, fit_ptr);
    _ = std.gpa.gpaFree(g, compose_ptr);
    _ = std.gpa.gpaFree(g, img_ptr);
    if (oom) {
        writeStr(MSG_OOM);
        cleanupExit(EXIT_FAIL);
    }
    writeStr(MSG_TOO_LARGE);
    cleanupExit(EXIT_OK);
    return undefined;
}

fn failWrite(g: *std.gpa.Gpa, compose_ptr: [*]u8, img_ptr: [*]u8) void {
    _ = std.gpa.gpaFree(g, compose_ptr);
    _ = std.gpa.gpaFree(g, img_ptr);
    writeStr(MSG_WRITE);
    cleanupExit(EXIT_FAIL);
}

fn failSet() void {
    writeStr(MSG_SET);
    cleanupExit(EXIT_FAIL);
}

const IMG_OK: i32 = 0;
const IMG_SKIP: i32 = 1;
const IMG_BADCRC: i32 = 2;
const IMG_MISSING: i32 = 3;

// Apply the already-written wall.bmp and log the success line. Kept separate
// from compose/write so ingest can delay the desktop change until the
// collection move and manifest save have succeeded.
fn applyWall(g: *std.gpa.Gpa) void {
    const abs_ptr = allocStage(g, PATH_OUT_BYTES);
    const abs_path = buildWallPath(abs_ptr[0..PATH_OUT_BYTES]);
    shell.setWallpaper(abs_path) catch failSet();
    _ = std.gpa.gpaFree(g, abs_ptr);
    writeStr(MSG_OK);
}

// Decode one chosen encoded original, compose, stream wall.bmp, and (when
// `apply` is true) set it. Ingest calls with apply=false, then sets only after
// the collection move and manifest save succeed.
// Returns IMG_OK (decoded/composed), IMG_SKIP (source skipped, keep last
// wallpaper), IMG_BADCRC (CRC mismatch) or IMG_MISSING (open/stat/read
// failure): the collection caller rotates past BADCRC/MISSING in the same run.
// Allocation/BMP-write/SPI failures exit non-zero through the helpers above.
fn runImage(g: *std.gpa.Gpa, path: []const u8, check_crc: bool,
    want_crc: u32, credit: []const u8, apply: bool) i32 {
    const sm = screenSize();

    // Open and stat the source before allocating the source arena: a file over
    // the 10,000,000 B cap is skipped without being allocated or read.
    var tiny: [1]u8 = undefined;
    var file_arena = arena_mod.init(tiny[0..]);
    var f = file_mod.open(&file_arena, path, file_mod.Mode.Read) catch {
        writeStr(MSG_READ);
        return IMG_MISSING;
    };
    const sz = file_mod.size(&f) catch {
        file_mod.close(&f);
        writeStr(MSG_READ);
        return IMG_MISSING;
    };
    file_mod.close(&f);
    if (sz < 0) {
        writeStr(MSG_READ);
        return IMG_MISSING;
    }
    const src_len: usize = @intCast(usize, sz);
    if (src_len == 0) {
        writeStr(MSG_UNREADABLE);
        return IMG_MISSING;
    }
    if (src_len > SOURCE_CAP) {
        writeStr(MSG_TOO_LARGE);
        return IMG_SKIP;
    }

    const src_ptr = allocStage(g, src_len);
    var source_arena = arena_mod.init(src_ptr[0..src_len]);
    const src = readSource(g, path, &source_arena, src_ptr) orelse return IMG_MISSING;
    if (check_crc and !cache.crcMatches(src, want_crc)) {
        _ = std.gpa.gpaFree(g, src_ptr);
        writeStr(MSG_UNREADABLE);
        return IMG_BADCRC;
    }

    const img_ptr = allocStage(g, IMAGE_BYTES);
    var image_arena = arena_mod.init(img_ptr[0..IMAGE_BYTES]);
    const scratch_ptr = allocStage(g, SCRATCH_JPEG_BYTES);
    var scratch_arena = arena_mod.init(scratch_ptr[0..SCRATCH_JPEG_BYTES]);

    var decoded_img: std_image.Image = undefined;
    const dec_status = decodeForScreen(src, sm, &image_arena, &scratch_arena,
        &decoded_img);

    // Stage boundary: release the encoded source and decode scratch before the
    // compose arena is allocated.
    _ = std.gpa.gpaFree(g, src_ptr);
    _ = std.gpa.gpaFree(g, scratch_ptr);

    if (dec_status != DEC_OK) {
        _ = std.gpa.gpaFree(g, img_ptr);
        if (dec_status == DEC_OOM) {
            writeStr(MSG_OOM);
            cleanupExit(EXIT_FAIL);
        }
        if (dec_status == DEC_TOO_LARGE) {
            writeStr(MSG_TOO_LARGE);
        } else if (dec_status == DEC_UNSUPPORTED) {
            writeStr(MSG_UNSUPPORTED);
        } else {
            writeStr(MSG_UNREADABLE);
        }
        return IMG_SKIP;
    }

    const compose_ptr = allocStage(g, COMPOSE_BYTES);
    var compose_arena = arena_mod.init(compose_ptr[0..COMPOSE_BYTES]);
    const fit_scratch_ptr = allocStage(g, SCRATCH_FIT_BYTES);
    var fit_scratch = arena_mod.init(fit_scratch_ptr[0..SCRATCH_FIT_BYTES]);

    const composed = wall.compose(sm.width, sm.height, decoded_img,
        localDate(), credit,
        &compose_arena, &fit_scratch) catch |e| failCompose(e == error.OutOfMemory, g, fit_scratch_ptr, compose_ptr, img_ptr);
    _ = std.gpa.gpaFree(g, fit_scratch_ptr);

    const row_ptr = allocStage(g, wall.MAX_ROW_BYTES);
    var path_arena_store: [1]u8 = undefined;
    var path_arena = arena_mod.init(path_arena_store[0..]);
    wall.writeBmp(WALL_NAME, composed, row_ptr[0..wall.MAX_ROW_BYTES], &path_arena) catch failWrite(g, compose_ptr, img_ptr);
    _ = std.gpa.gpaFree(g, row_ptr);

    // The BMP is complete and streamed; the screen image can go before SPI.
    _ = std.gpa.gpaFree(g, compose_ptr);
    _ = std.gpa.gpaFree(g, img_ptr);

    if (apply) applyWall(g);
    return IMG_OK;
}

// Folder mode: scan the directory, skip unsupported/unreadable files (each
// runImage logs the generic reason), and set the first usable image. If none
// is usable, the last wallpaper stays.
fn runFolder(g: *std.gpa.Gpa, dir: []const u8, credit: []const u8) i32 {
    const store_ptr = allocStage(g, FOLDER_STORE_BYTES);
    var ar = arena_mod.init(store_ptr[0..FOLDER_STORE_BYTES]);
    var d = file_mod.openDir(&ar, dir) catch {
        _ = std.gpa.gpaFree(g, store_ptr);
        writeStr(MSG_READ);
        return EXIT_OK;
    };
    var saw_candidate = false;
    while (true) {
        const ent_opt = file_mod.readDir(&ar, &d) catch null;
        if (ent_opt) |ent| {
            if (!ent.is_dir and !cache.isDotName(ent.name)) {
                var pbuf: [cache.MAX_PATH]u8 = undefined;
                if (cache.join(dir, ent.name, pbuf[0..])) |p| {
                    saw_candidate = true;
                    const st = runImage(g, p, false, 0, credit, true);
                    if (st == IMG_OK) {
                        file_mod.closeDir(&d);
                        _ = std.gpa.gpaFree(g, store_ptr);
                        return EXIT_OK;
                    }
                }
            }
        } else {
            break;
        }
    }
    file_mod.closeDir(&d);
    _ = std.gpa.gpaFree(g, store_ptr);
    if (!saw_candidate) writeStr(MSG_EMPTY);
    return EXIT_OK;
}

// Collection mode: load MANIFEST.INI, rotate from `next`, verify the slot file
// CRC, and try the next slot only on a CRC/missing-file skip. A corrupt or
// truncated manifest, an empty collection, or an unsupported/unreadable source
// keeps the last wallpaper.
fn runCollection(g: *std.gpa.Gpa, dir: []const u8, keep: u32,
    credit: []const u8) i32 {
    const m_ptr = allocStage(g, @sizeOf(cache.Manifest));
    const m: *cache.Manifest = @ptrCast(*cache.Manifest, m_ptr);
    if (!cache.loadManifest(dir, keep, m)) {
        _ = std.gpa.gpaFree(g, m_ptr);
        writeStr(MSG_MANIFEST);
        return EXIT_OK;
    }
    var attempts: u32 = 0;
    while (attempts < m.keep) : (attempts += 1) {
        var idx: u32 = 0;
        if (cache.selectNext(m)) |i| {
            idx = i;
        } else {
            break;
        }
        if (!cache.saveManifest(dir, m)) {
            _ = std.gpa.gpaFree(g, m_ptr);
            writeStr(MSG_WRITE);
            return EXIT_FAIL;
        }
        var pbuf: [cache.MAX_PATH]u8 = undefined;
        if (cache.slotPath(dir, cache.slotFile(m, idx), pbuf[0..])) |p| {
            const st = runImage(g, p, true, cache.slotCrc(m, idx), credit, true);
            if (st == IMG_OK) {
                _ = std.gpa.gpaFree(g, m_ptr);
                return EXIT_OK;
            }
            if (st == IMG_BADCRC or st == IMG_MISSING) continue;
            _ = std.gpa.gpaFree(g, m_ptr);
            return EXIT_OK;
        }
        _ = std.gpa.gpaFree(g, m_ptr);
        writeStr(MSG_MANIFEST);
        return EXIT_OK;
    }
    _ = std.gpa.gpaFree(g, m_ptr);
    writeStr(MSG_EMPTY);
    return EXIT_OK;
}

// --- ingest (P5-M4C Task 14) ------------------------------------------------

fn baseName(path: []const u8) []const u8 {
    var at: usize = path.len;
    var i: usize = path.len;
    while (i > 0) : (i -= 1) {
        const c = path[i - 1];
        if (c == '\\' or c == '/') {
            at = i;
            break;
        }
        at = i - 1;
    }
    return path[at..];
}

fn isPathSep(c: u8) bool {
    return c == '\\' or c == '/';
}

fn upperByte(c: u8) u8 {
    if (c >= 'a' and c <= 'z') return @intCast(u8, c - 32);
    return c;
}

// Ingest is spawned with an absolute path under COLLECT\INBOX (or
// COLLECT\INBOX\WORK); derive the collection from that path so the worker does
// not depend on its cwd or a separately-resolved wall.ini. Falls back to the
// configured collection for direct CLI use outside an INBOX tree.
fn collectionFromPath(path: []const u8, fallback: []const u8) []const u8 {
    var i: usize = 0;
    while (i + 5 <= path.len) : (i += 1) {
        if (upperByte(path[i]) != 'I' or upperByte(path[i + 1]) != 'N'
            or upperByte(path[i + 2]) != 'B' or upperByte(path[i + 3]) != 'O'
            or upperByte(path[i + 4]) != 'X') {
            continue;
        }
        if (i != 0 and !isPathSep(path[i - 1])) continue;
        if (i + 5 != path.len and !isPathSep(path[i + 5])) continue;
        if (i == 0) return fallback;
        var end: usize = i;
        if (isPathSep(path[end - 1])) end -= 1;
        if (end == 0) return fallback;
        return path[0..end];
    }
    return fallback;
}

fn statSize(path: []const u8) ?usize {
    var tiny: [1]u8 = undefined;
    var ar = arena_mod.init(tiny[0..]);
    var f = file_mod.open(&ar, path, file_mod.Mode.Read) catch return null;
    const sz = file_mod.size(&f) catch {
        file_mod.close(&f);
        return null;
    };
    file_mod.close(&f);
    if (sz < 0) return null;
    return @intCast(usize, sz);
}

fn ensureIngestDirs(collection: []const u8) bool {
    var ibuf: [cache.MAX_PATH]u8 = undefined;
    var rbuf: [cache.MAX_PATH]u8 = undefined;
    shell.ensureDir(collection) catch return false;
    const inbox = cache.join(collection, "INBOX", ibuf[0..]) orelse return false;
    shell.ensureDir(inbox) catch return false;
    const reject = cache.join(inbox, "REJECT", rbuf[0..]) orelse return false;
    shell.ensureDir(reject) catch return false;
    return true;
}

// Move a rejected original into COLLECT\INBOX\REJECT so the poller never sees
// it again, then log the reason. A move failure leaves it in INBOX (the next
// poll retries); the last wallpaper is untouched either way.
fn rejectOriginal(collection: []const u8, path: []const u8,
    reason: []const u8) void {
    if (!ensureIngestDirs(collection)) {
        writeStr(reason);
        return;
    }
    const name = baseName(path);
    var ibuf: [cache.MAX_PATH]u8 = undefined;
    var rbuf: [cache.MAX_PATH]u8 = undefined;
    var tbuf: [cache.MAX_PATH]u8 = undefined;
    const inbox = cache.join(collection, "INBOX", ibuf[0..]) orelse {
        writeStr(reason);
        return;
    };
    const reject = cache.join(inbox, "REJECT", rbuf[0..]) orelse {
        writeStr(reason);
        return;
    };
    if (name.len == 0 or cache.join(reject, name, tbuf[0..]) == null) {
        writeStr(reason);
        return;
    }
    const target = cache.join(reject, name, tbuf[0..]) orelse {
        writeStr(reason);
        return;
    };
    file_mod.remove(target) catch {};
    file_mod.rename(path, target) catch {
        writeStr(MSG_INGEST_MOVE);
        return;
    };
    writeStr(reason);
}

fn openTlsAdapter(state: *void, url: []const u8) http.HttpError!http.HttpTransport {
    const f: *tls_http.TransportFactory = @ptrCast(*tls_http.TransportFactory, state);
    return f.open_fn(f.state, url) catch |e| {
        if (e == error.OutOfMemory) return error.OutOfMemory;
        return error.ConnectFailed;
    };
}

fn sendIngestNtfy(g: *std.gpa.Gpa, cfg: *cache.Config, fname: []const u8) void {
    const topic = cache.ntfyTopicSlice(cfg);
    if (topic.len == 0) return;
    const net_ptr = std.gpa.gpaAlloc(g, NTFY_NET_BYTES, 8) orelse {
        writeStr(MSG_INGEST_NTFY_FAIL);
        return;
    };
    var net_arena = arena_mod.init(net_ptr[0..NTFY_NET_BYTES]);
    var rf: tls_http.RealFactory = undefined;
    tls_http.realFactoryInit(&rf, &net_arena);
    var factory = http.TransportFactory{
        .state = @ptrCast(*void, &rf.factory),
        .open_fn = openTlsAdapter,
    };
    var msg: [160]u8 = undefined;
    var at: usize = 0;
    var prefix: []const u8 = "new photo: ";
    var i: usize = 0;
    while (i < prefix.len and at < msg.len) : (i += 1) {
        msg[at] = prefix[i];
        at += 1;
    }
    i = 0;
    while (i < fname.len and at < msg.len - 1) : (i += 1) {
        msg[at] = fname[i];
        at += 1;
    }
    msg[at] = '\n';
    at += 1;
    ingest.sendNtfy(&factory, topic, msg[0..at], &net_arena) catch {
        _ = std.gpa.gpaFree(g, net_ptr);
        writeStr(MSG_INGEST_NTFY_FAIL);
        return;
    };
    _ = std.gpa.gpaFree(g, net_ptr);
    writeStr(MSG_INGEST_NTFY_OK);
}

// One worker run for `z98wall --ingest <file>`. The file is validated, checked
// against the 10,000,000 B source stage (part of the unchanged 24,000,000 B
// image-pipeline budget), sniffed for the M3 formats, CRC-deduped against
// COLLECT\MANIFEST.INI, decoded/composed/set through the same runImage path
// (JPEG EXIF orientation is applied there), then the original is moved into
// COLLECT as IMGnnn.EXT and the manifest is updated. Unsupported, oversized,
// duplicate, and unreadable originals move to COLLECT\INBOX\REJECT.
fn runIngest(g: *std.gpa.Gpa, path: []const u8, cfg: *cache.Config) i32 {
    const collection = collectionFromPath(path, cache.collectionSlice(cfg));
    if (path.len == 0 or isOptionArg(path) or baseName(path).len == 0) {
        writeStr(MSG_READ);
        return EXIT_ARGS;
    }
    if (!ensureIngestDirs(collection)) {
        writeStr(MSG_READ);
        return EXIT_FAIL;
    }
    const sz = statSize(path) orelse {
        writeStr(MSG_READ);
        return EXIT_FAIL;
    };
    if (sz == 0) {
        rejectOriginal(collection, path, MSG_INGEST_UNREADABLE);
        return EXIT_OK;
    }
    if (sz > SOURCE_CAP) {
        rejectOriginal(collection, path, MSG_INGEST_OVERSIZED);
        return EXIT_OK;
    }

    const src_ptr = allocStage(g, sz);
    var src_arena = arena_mod.init(src_ptr[0..sz]);
    const src = file_mod.readAll(&src_arena, path) catch {
        _ = std.gpa.gpaFree(g, src_ptr);
        writeStr(MSG_READ);
        return EXIT_FAIL;
    };
    const fmt = std_image.sniff(src);
    if (fmt == .unsupported) {
        _ = std.gpa.gpaFree(g, src_ptr);
        rejectOriginal(collection, path, MSG_INGEST_UNSUPPORTED);
        return EXIT_OK;
    }
    if (fmt == .unknown) {
        _ = std.gpa.gpaFree(g, src_ptr);
        rejectOriginal(collection, path, MSG_INGEST_UNREADABLE);
        return EXIT_OK;
    }
    const crc = crypto.crc32(src);
    _ = std.gpa.gpaFree(g, src_ptr);

    const m_ptr = allocStage(g, @sizeOf(cache.Manifest));
    const m: *cache.Manifest = @ptrCast(*cache.Manifest, m_ptr);
    var mpath_buf: [cache.MAX_PATH]u8 = undefined;
    const mpath = cache.manifestPath(collection, mpath_buf[0..]) orelse {
        _ = std.gpa.gpaFree(g, m_ptr);
        writeStr(MSG_MANIFEST);
        return EXIT_FAIL;
    };
    if (file_mod.exists(mpath)) {
        if (!cache.loadManifest(collection, cfg.keep, m)) {
            _ = std.gpa.gpaFree(g, m_ptr);
            writeStr(MSG_MANIFEST);
            return EXIT_FAIL;
        }
    } else {
        cache.emptyManifest(cfg.keep, m);
    }
    if (ingest.findCrc(m, crc) != null) {
        _ = std.gpa.gpaFree(g, m_ptr);
        rejectOriginal(collection, path, MSG_INGEST_DUPLICATE);
        return EXIT_OK;
    }

    // Decode/compose/set through the existing 24,000,000 B pipeline. A skip
    // (unsupported feature, truncation, too large after scaling) is rejected;
    // a fatal allocation/write/SPI failure exits non-zero for the poller to
    // isolate.
    const st = runImage(g, path, false, 0, cache.creditSlice(cfg), false);
    if (st != IMG_OK) {
        _ = std.gpa.gpaFree(g, m_ptr);
        if (st == IMG_MISSING) {
            writeStr(MSG_READ);
            return EXIT_FAIL;
        }
        rejectOriginal(collection, path, MSG_INGEST_UNREADABLE);
        return EXIT_OK;
    }

    const slot = cache.nextFetchSlot(m) orelse {
        _ = std.gpa.gpaFree(g, m_ptr);
        writeStr(MSG_WRITE);
        return EXIT_FAIL;
    };
    var id_buf: [12]u8 = undefined;
    const id = ingest.ingestId(crc, id_buf[0..]) orelse {
        _ = std.gpa.gpaFree(g, m_ptr);
        writeStr(MSG_WRITE);
        return EXIT_FAIL;
    };
    const ext = ingest.extForFormat(fmt);
    var fn_buf: [24]u8 = undefined;
    const fn_len = cache.slotFileName(slot, ext, fn_buf[0..]) orelse {
        _ = std.gpa.gpaFree(g, m_ptr);
        writeStr(MSG_WRITE);
        return EXIT_FAIL;
    };
    const fname = fn_buf[0..fn_len];

    var old_fn_buf: [cache.MAX_FILE]u8 = undefined;
    const old_file = cache.slotFile(m, slot);
    var old_len: usize = old_file.len;
    if (old_len > old_fn_buf.len) old_len = old_fn_buf.len;
    var i: usize = 0;
    while (i < old_len) : (i += 1) old_fn_buf[i] = old_file[i];

    if (cache.addSlotMeta(m, id, fname, crc, "", cache.creditSlice(cfg),
        0, 0, @intCast(u32, sz), 0) == null) {
        _ = std.gpa.gpaFree(g, m_ptr);
        writeStr(MSG_WRITE);
        return EXIT_FAIL;
    }

    var target_buf: [cache.MAX_PATH]u8 = undefined;
    const target = cache.slotPath(collection, fname, target_buf[0..]) orelse {
        _ = std.gpa.gpaFree(g, m_ptr);
        writeStr(MSG_WRITE);
        return EXIT_FAIL;
    };
    file_mod.remove(target) catch {};
    file_mod.rename(path, target) catch {
        _ = std.gpa.gpaFree(g, m_ptr);
        writeStr(MSG_INGEST_MOVE);
        return EXIT_FAIL;
    };
    if (!cache.saveManifest(collection, m)) {
        file_mod.rename(target, path) catch {};
        _ = std.gpa.gpaFree(g, m_ptr);
        writeStr(MSG_MANIFEST);
        return EXIT_FAIL;
    }
    if (old_len > 0 and !eq(old_fn_buf[0..old_len], fname)) {
        var old_buf: [cache.MAX_PATH]u8 = undefined;
        if (cache.slotPath(collection, old_fn_buf[0..old_len], old_buf[0..])) |old_path| {
            file_mod.remove(old_path) catch {};
        }
    }
    _ = std.gpa.gpaFree(g, m_ptr);
    // Move + manifest are durable before the desktop changes; a failure above
    // leaves the previous wallpaper in place.
    applyWall(g);
    writeStr(MSG_INGEST_ACCEPT);
    sendIngestNtfy(g, cfg, fname);
    return EXIT_OK;
}

fn failList() fetch.FetchList {
    writeStr(MSG_OOM);
    cleanupExit(EXIT_FAIL);
    return undefined;
}

// Fetch mode: one metadata-first fetch through the real std_tls_io adapter.
// Static/custom/NASA/Wikimedia metadata is gated before any image GET; images
// stream through a GPA-backed 16 KiB caller buffer to a temp file, then move
// into a free COLLECT slot. Up to min(keep,5) slots fill per run. A 304 or any
// fetch failure keeps the last wallpaper. On `updated`, main decodes the
// newest filled slot through the same decode/compose/set path.
fn runFetch(g: *std.gpa.Gpa, cfg: *cache.Config) i32 {
    const now = fetch.currentUnix();
    if (!fetch.supported(cfg, now)) {
        writeStr(MSG_FETCH);
        return EXIT_OK;
    }
    const FETCH_ARENA_BYTES: usize = 8 * 1024 * 1024;
    const fetch_ptr = allocStage(g, FETCH_ARENA_BYTES);
    var fetch_arena = arena_mod.init(fetch_ptr[0..FETCH_ARENA_BYTES]);
    const dl_ptr = allocStage(g, fetch.DOWNLOAD_BUF_BYTES);
    var list = fetch.initList(&fetch_arena, fetch.MAX_ITEMS) catch failList();

    var rfal: fetch.RealFactory = undefined;
    fetch.realFactoryInit(&rfal, &fetch_arena);
    var st: fetch.FetchState = undefined;
    fetch.initState(&st);
    const out = fetch.fetchOnce(&fetch_arena, &rfal.factory, cfg,
        cache.collectionSlice(cfg), &st, now, dl_ptr[0..fetch.DOWNLOAD_BUF_BYTES], &list);

    // Every fetch stage lives in the fetch arena or the two GPA stages; release
    // both before the decode pipeline allocates its own arenas.
    _ = std.gpa.gpaFree(g, dl_ptr);
    _ = std.gpa.gpaFree(g, fetch_ptr);

    if (out.status != fetch.FetchStatus.updated) {
        if (out.status == fetch.FetchStatus.err) writeStr(MSG_FETCH_FAIL);
        return EXIT_OK;
    }
    const m_ptr = allocStage(g, @sizeOf(cache.Manifest));
    const m: *cache.Manifest = @ptrCast(*cache.Manifest, m_ptr);
    if (!cache.loadManifest(cache.collectionSlice(cfg), cfg.keep, m)) {
        _ = std.gpa.gpaFree(g, m_ptr);
        writeStr(MSG_MANIFEST);
        return EXIT_OK;
    }
    var pbuf: [cache.MAX_PATH]u8 = undefined;
    if (cache.slotPath(cache.collectionSlice(cfg), cache.slotFile(m, @intCast(u32, out.slot)), pbuf[0..])) |p| {
        _ = runImage(g, p, true, cache.slotCrc(m, @intCast(u32, out.slot)),
            cache.creditSlice(cfg), true);
    } else {
        writeStr(MSG_MANIFEST);
    }
    _ = std.gpa.gpaFree(g, m_ptr);
    return EXIT_OK;
}

// --- resident (hourly) ------------------------------------------------------

const HOURLY_MS: u32 = 3600000;

var g_wall_gpa: std.gpa.Gpa = undefined;
var g_wall_gpa_live: bool = false;
var g_wall_cfg: *cache.Config = undefined;

// One hourly task, driven synchronously by the WM_TIMER tick. Production
// hosting (z98res tray + message loop) remains PENDING from M2; the
// self-test/once tick below runs the decode/compose/set path through
// std_resident.openTest without claiming a tray, window, or mutex.
const TASKS = [1]resident.Task{
    resident.Task{
        .name = "wall",
        .init = wallInit,
        .tick = wallTick,
        .command = wallCommand,
        .message = wallMessage,
        .shutdown = wallShutdown,
    },
};

fn wallInit(ctx: *resident.Ctx) resident.ResError!void {
    _ = ctx;
}

fn runConfigured(g: *std.gpa.Gpa, cfg: *cache.Config) i32 {
    if (cfg.mode == cache.Mode.fetch) return runFetch(g, cfg);
    if (cfg.mode == cache.Mode.collection) {
        return runCollection(g, cache.collectionSlice(cfg), cfg.keep,
            cache.creditSlice(cfg));
    }
    return runFolder(g, cache.folderSlice(cfg), cache.creditSlice(cfg));
}

fn runResidentWork(g: *std.gpa.Gpa, cfg: *cache.Config) void {
    _ = runConfigured(g, cfg);
}

fn wallTick(ctx: *resident.Ctx) void {
    runResidentWork(&g_wall_gpa, g_wall_cfg);
    _ = resident.timerSet(ctx.r, 0, HOURLY_MS);
}

fn wallCommand(ctx: *resident.Ctx, id: u32) void {
    _ = ctx;
    _ = id;
}

fn wallMessage(ctx: *resident.Ctx, msg: u32, wparam: u32, lparam: i32) void {
    _ = ctx;
    _ = msg;
    _ = wparam;
    _ = lparam;
}

fn wallShutdown(ctx: *resident.Ctx) void {
    _ = ctx;
}

// --resident: register the hourly wall task through std_resident and run one
// synchronous tick via openTest (no tray, window, or mutex). Real z98res
// hosting and the tray message loop remain PENDING from M2.
fn runResident(cfg: *cache.Config) void {
    g_wall_cfg = cfg;
    initGpa();

    var ctxs: [1]resident.Ctx = undefined;
    const r = resident.openTest(TASKS[0..], ctxs[0..]);
    resident.dispatchMessage(r, resident.WM_TIMER, 0, 0);
}

pub fn main(argc: i32, argv: [*][*]u8) void {
    os.initArgs(argc, argv);
    const opt = parseArgs();

    var cfg: cache.Config = undefined;
    cache.defaultConfig(&cfg);
    cache.loadConfig(WALL_INI, &cfg);
    if (opt.folder_path.len != 0) {
        cache.setFolder(&cfg, opt.folder_path);
        cfg.mode = cache.Mode.folder;
    }

    initGpa();

    if (opt.ingest_path.len != 0) {
        cleanupExit(runIngest(&g_wall_gpa, opt.ingest_path, &cfg));
    }

    if (opt.resident) {
        runResident(&cfg);
        cleanupExit(EXIT_OK);
    }

    if (opt.once_path.len != 0) {
        _ = runImage(&g_wall_gpa, opt.once_path, false, 0,
            cache.creditSlice(&cfg), true);
        cleanupExit(EXIT_OK);
    }

    // No-arg `--once` (the worker entry point) and a bare invocation both run
    // exactly one configured rotation/fetch tick, then exit through cleanup.
    cleanupExit(runConfigured(&g_wall_gpa, &cfg));
}
