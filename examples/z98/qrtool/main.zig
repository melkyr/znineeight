// main.zig — qrtool: QR -> BMP export and capacity report (P5-M1 spec §9.2).
//
// Modes:
//   qrtool.exe <payload> <out.bmp>   encode and write a 1-bit BMP at 4 px/module
//   qrtool.exe <payload> --show      Windows-only 80x40 shared cell window
//   qrtool.exe --capacity            print the max payload and version table
//
// The headless BMP path is native and never imports std_gfx: the conditional
// import below resolves std_gfx only on Windows, so the Linux/native core build
// (capacity, BMP, 134/135 boundary) stays headless. The Windows --show path
// paints a retained std_cell.Surface with a two-character-per-module grid and
// the 4-module quiet zone, then presents it through the shared presenter.
//
// A payload above 134 bytes returns TooLong before the output file is opened,
// so no partial BMP is created. If a later header/row/flush write fails, the
// partial file is removed.
//
// Z98 subset only; direct imports (no std barrel except std).

const std = @import("std");
const os = @import("std_os.zig");
const std_cell = @import("std_cell.zig");
const qr = @import("std_qr.zig");
const qr_bmp = @import("../common/qr_bmp.zig");
const parse = @import("std_parse.zig");
const common_cli = @import("../common/cli.zig");

// Only the live arm is resolved. On POSIX this fallback module is never
// referenced: every std_gfx use below is inside the folded @isWindows() arm.
const gfx = if (@isWindows()) @import("std_gfx") else @import("std_os.zig");

const EXIT_OK: i32 = 0;
const EXIT_FAIL: i32 = 1;
const EXIT_ARGS: i32 = 2;

const QRTOOL_MAX_CELLS: usize = 49; // version 6: 41 modules + 8 quiet-zone modules
const QR_ARENA_BUF: usize = 8192;

const SHOW_COLS: u32 = 80;
const SHOW_ROWS: u32 = 40;
const SHOW_CELLS: usize = @intCast(usize, SHOW_COLS * SHOW_ROWS);

// A two-character-per-module grid plus the left/right quiet zone must fit the
// cell window in both axes. Public so the headless core test can assert the
// v4-v6 preview bound without opening a window.
pub const PREVIEW_TOO_LARGE_MSG: []const u8 = "QR too large for preview; use --bmp\n";

pub fn showFits(cdim: usize) bool {
    return cdim * 2 <= @intCast(usize, SHOW_COLS) and cdim <= @intCast(usize, SHOW_ROWS);
}

// Paint the 80x40 retained preview surface for `q` (background palette 15,
// two '#' cells per dark module, spaces for light/quiet-zone modules). Runs
// headless for the native core matrix test; the Windows --show path presents
// this same surface through the shared cell presenter.
pub fn renderShowSurface(surf: *std_cell.Surface, q: *const qr.QrCode) bool {
    const n: usize = @intCast(usize, q.size);
    const cdim: usize = n + 8;
    if (!showFits(cdim)) return false;
    if (surf.cols != @intCast(u16, SHOW_COLS) or surf.rows != @intCast(u16, SHOW_ROWS)) return false;
    var cells: [QRTOOL_MAX_CELLS * QRTOOL_MAX_CELLS]u8 = undefined;
    qr.renderCells(q, cells[0..], cdim);
    std_cell.surfaceClear(surf, 15);
    const xoff: usize = (@intCast(usize, SHOW_COLS) - cdim * 2) / 2;
    const yoff: usize = (@intCast(usize, SHOW_ROWS) - cdim) / 2;
    const rowlen = cdim * 2;
    var rowbuf: [QRTOOL_MAX_CELLS * 2]u8 = undefined;
    var y: usize = 0;
    while (y < cdim) : (y += 1) {
        var x: usize = 0;
        while (x < cdim) : (x += 1) {
            const at = x * 2;
            if (cells[y * cdim + x] != 0) {
                rowbuf[at] = '#';
                rowbuf[at + 1] = '#';
            } else {
                rowbuf[at] = ' ';
                rowbuf[at + 1] = ' ';
            }
        }
        std_cell.surfaceDrawText(surf, @intCast(i32, xoff), @intCast(i32, yoff + y),
            rowbuf[0..rowlen], 0, 15);
    }
    return true;
}

var g_arena_buf: [QR_ARENA_BUF]u8 = undefined;
var g_show_front: [SHOW_CELLS]std_cell.Cell = undefined;
var g_show_back: [SHOW_CELLS]std_cell.Cell = undefined;

fn writeStr(s: []const u8) void {
    if (s.len != 0) std.io.write(s);
}

fn usage() void {
    writeStr("usage: qrtool <payload> <out.bmp> | qrtool <payload> --show | qrtool --capacity\n");
}

fn tooLong() void {
    writeStr("qrtool: payload too long (max 134 bytes)\n");
}

fn printCapacity() void {
    writeStr("max_payload=134\n");
    writeStr("mode=byte ecc=L\n");
    writeStr("version=1 size=21 data_codewords=19 ecc_codewords=7 capacity=17\n");
    writeStr("version=2 size=25 data_codewords=34 ecc_codewords=10 capacity=32\n");
    writeStr("version=3 size=29 data_codewords=55 ecc_codewords=15 capacity=53\n");
    writeStr("version=4 size=33 data_codewords=80 ecc_codewords=20 capacity=78\n");
    writeStr("version=5 size=37 data_codewords=108 ecc_codewords=26 capacity=106\n");
    writeStr("version=6 size=41 data_codewords=136 ecc_codewords=36 capacity=134\n");
}

// Delegate to the shared QR/BMP writer; it reproduces the previous
// renderMono bytes via renderCells and returns the finished file size.
fn writeBmp(arena: *std.arena.Arena, path: []const u8, q: *const qr.QrCode) ?i64 {
    return qr_bmp.writeQrSized(arena, path, q);
}


pub fn main(argc: i32, argv: [*][*]u8) void {
    os.initArgs(argc, argv);

    if (os.argc() < 2) {
        usage();
        os.exit(EXIT_ARGS);
    }

    const first = os.argv(1);
    if (common_cli.eq(first, "--capacity")) {
        if (os.argc() != 2) {
            usage();
            os.exit(EXIT_ARGS);
        }
        printCapacity();
        os.exit(EXIT_OK);
    }

    const show = os.argc() == 3 and common_cli.eq(os.argv(2), "--show");
    if (!show and os.argc() != 3) {
        usage();
        os.exit(EXIT_ARGS);
    }

    var q: qr.QrCode = undefined;
    qr.encodeBytes(first, &q) catch |e| {
        if (e == error.TooLong) {
            tooLong();
        } else {
            writeStr("qrtool: encode failed\n");
        }
        os.exit(EXIT_FAIL);
    };

    if (show) {
        if (@isWindows()) {
            const n: usize = @intCast(usize, q.size);
            const cdim: usize = n + 8;
            if (!showFits(cdim)) {
                writeStr(PREVIEW_TOO_LARGE_MSG);
                os.exit(EXIT_FAIL);
            }

            const g = gfx.gfxOpen("qrtool QR", SHOW_COLS, SHOW_ROWS) catch {
                writeStr("qrtool: could not open window\n");
                os.exit(EXIT_FAIL);
            };
            var surf: std_cell.Surface = undefined;
            if (!std_cell.surfaceInit(&surf, g_show_front[0..], g_show_back[0..],
                @intCast(u16, SHOW_COLS), @intCast(u16, SHOW_ROWS)))
            {
                gfx.gfxClose(g);
                writeStr("qrtool: preview surface init failed\n");
                os.exit(EXIT_FAIL);
            }
            if (!renderShowSurface(&surf, &q)) {
                gfx.gfxClose(g);
                writeStr(PREVIEW_TOO_LARGE_MSG);
                os.exit(EXIT_FAIL);
            }
            std_cell.surfaceInvalidateAll(&surf);
            gfx.gfxInvalidateAll(g);
            var ready = false;
            var quit = false;
            while (!quit) {
                var ev: gfx.Event = undefined;
                while (gfx.gfxPollEvent(g, &ev)) {
                    if (ev.kind == .close) quit = true;
                    if (ev.kind == .key_down and
                        (ev.ch == 'q' or ev.ch == 'Q' or ev.code == 27))
                    {
                        quit = true;
                    }
                }
                if (quit) break;
                if (!gfx.gfxPresentCells(g, &surf)) {
                    std.time.sleepMs(16);
                    continue;
                }
                if (!ready) {
                    writeStr("qrtool: show ready 80x40\n");
                    ready = true;
                }
                std.time.sleepMs(16);
            }
            gfx.gfxClose(g);
            os.exit(EXIT_OK);
        } else {
            writeStr("qrtool: --show is Windows-only\n");
            os.exit(EXIT_FAIL);
        }
    }

    const path = os.argv(2);
    var arena = std.arena.init(g_arena_buf[0..]);
    if (writeBmp(&arena, path, &q)) |sz| {
        writeStr("qrtool: wrote ");
        writeStr(path);
        writeStr(" (");
        var nb: [24]u8 = undefined;
        writeStr(parse.utoa64(nb[0..], @intCast(u64, sz)));
        writeStr(" bytes)\n");
        os.exit(EXIT_OK);
    } else {
        writeStr("qrtool: BMP write failed\n");
        os.exit(EXIT_FAIL);
    }
}
