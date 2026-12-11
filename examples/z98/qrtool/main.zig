// main.zig — qrtool: QR -> BMP export and capacity report (P5-M1 spec §9.2).
//
// Modes:
//   qrtool.exe <payload> <out.bmp>   encode and write a 1-bit BMP at 4 px/module
//   qrtool.exe <payload> --show      Windows-only 80x40 std_gfx cell window
//   qrtool.exe --capacity            print the max payload and version table
//
// The headless BMP path is native and never imports std_gfx: the conditional
// import below resolves std_gfx only on Windows, so the Linux/native core build
// (capacity, BMP, 134/135 boundary) stays headless. The Windows --show path is
// a two-character-per-module cell grid with the 4-module quiet zone.
//
// A payload above 134 bytes returns TooLong before the output file is opened,
// so no partial BMP is created. If a later header/row/flush write fails, the
// partial file is removed.
//
// Z98 subset only; direct imports (no std barrel except std).

const std = @import("std");
const os = @import("std_os.zig");
const file_mod = @import("std_file.zig");
const bmp = @import("std_bmp.zig");
const qr = @import("std_qr.zig");
const parse = @import("std_parse.zig");

// Only the live arm is resolved. On POSIX this fallback module is never
// referenced: every std_gfx use below is inside the folded @isWindows() arm.
const gfx = if (@isWindows()) @import("std_gfx") else @import("std_os.zig");

const EXIT_OK: i32 = 0;
const EXIT_FAIL: i32 = 1;
const EXIT_ARGS: i32 = 2;

const QR_SCALE: u8 = 4;
const QRTOOL_MAX_CELLS: usize = 49; // version 6: 41 modules + 8 quiet-zone modules
const QR_MAX_DIM: usize = QRTOOL_MAX_CELLS * @intCast(usize, QR_SCALE);
const QR_MAX_MONO: usize = QR_MAX_DIM * QR_MAX_DIM;
const QR_MAX_STRIDE: usize = 64;
const QR_ARENA_BUF: usize = 8192;

const SHOW_COLS: u32 = 80;
const SHOW_ROWS: u32 = 40;

// A two-character-per-module grid plus the left/right quiet zone must fit the
// cell window in both axes. Public so the headless core test can assert the
// v4-v6 preview bound without opening a window.
pub const PREVIEW_TOO_LARGE_MSG: []const u8 = "QR too large for preview; use --bmp\n";

pub fn showFits(cdim: usize) bool {
    return cdim * 2 <= @intCast(usize, SHOW_COLS) and cdim <= @intCast(usize, SHOW_ROWS);
}

const BMP_BIT = [8]u8{ 0x80, 0x40, 0x20, 0x10, 0x08, 0x04, 0x02, 0x01 };

var g_arena_buf: [QR_ARENA_BUF]u8 = undefined;
var g_mono: [QR_MAX_MONO]u8 = undefined;

fn eq(a: []const u8, b: []const u8) bool {
    return std.str.eql(a, b);
}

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

// Pack the top-down 0/255 mono pixels into bottom-up 1-bit BMP rows. The BMP
// palette is black(index 0)/white(index 1), so a QR dark module (255) becomes
// bit 0 and every light/quiet pixel becomes bit 1.
fn writeBmp(arena: *std.arena.Arena, path: []const u8, q: *const qr.QrCode) ?i64 {
    const n: usize = @intCast(usize, q.size);
    const dim: usize = (n + 8) * @intCast(usize, QR_SCALE);
    if (dim > QR_MAX_DIM) return null;
    qr.renderMono(q, QR_SCALE, g_mono[0..], dim);

    var file = file_mod.open(arena, path, file_mod.Mode.Write) catch return null;
    var w: bmp.BmpWriter = undefined;
    w.file = &file;

    var ok = true;
    var out_size: i64 = 0;
    bmp.write1BitHeader(&w, @intCast(i32, dim), @intCast(i32, dim)) catch {
        ok = false;
    };

    var rowbuf: [QR_MAX_STRIDE]u8 = undefined;
    if (ok) {
        const stride: usize = @intCast(usize, w.row_stride);
        if (stride > QR_MAX_STRIDE) {
            ok = false;
        } else {
            var by: usize = 0;
            while (ok and by < dim) : (by += 1) {
                var i: usize = 0;
                while (i < stride) : (i += 1) rowbuf[i] = 0;
                const src = (dim - 1 - by) * dim;
                var x: usize = 0;
                while (x < dim) : (x += 1) {
                    if (g_mono[src + x] == 0) {
                        const bi = x >> 3;
                        rowbuf[bi] = rowbuf[bi] | BMP_BIT[x & 7];
                    }
                }
                bmp.writeRow(&w, rowbuf[0..stride]) catch {
                    ok = false;
                };
            }
        }
    }

    if (ok) {
        bmp.finish(&w) catch {
            ok = false;
        };
    }
    if (ok) {
        out_size = file_mod.size(&file) catch 0;
        if (out_size <= 0) ok = false;
    }
    file_mod.close(&file);
    if (!ok) {
        file_mod.remove(path) catch {};
        return null;
    }
    return out_size;
}


pub fn main(argc: i32, argv: [*][*]u8) void {
    os.initArgs(argc, argv);

    if (os.argc() < 2) {
        usage();
        os.exit(EXIT_ARGS);
    }

    const first = os.argv(1);
    if (eq(first, "--capacity")) {
        if (os.argc() != 2) {
            usage();
            os.exit(EXIT_ARGS);
        }
        printCapacity();
        os.exit(EXIT_OK);
    }

    const show = os.argc() == 3 and eq(os.argv(2), "--show");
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
            var cells: [QRTOOL_MAX_CELLS * QRTOOL_MAX_CELLS]u8 = undefined;
            qr.renderCells(&q, cells[0..], cdim);

            if (!showFits(cdim)) {
                writeStr(PREVIEW_TOO_LARGE_MSG);
                os.exit(EXIT_FAIL);
            }

            const g = gfx.gfxOpen("qrtool QR", SHOW_COLS, SHOW_ROWS) catch {
                writeStr("qrtool: could not open window\n");
                os.exit(EXIT_FAIL);
            };
            const xoff: u32 = @intCast(u32, (@intCast(usize, SHOW_COLS) - cdim * 2) / 2);
            const yoff: u32 = @intCast(u32, (@intCast(usize, SHOW_ROWS) - cdim) / 2);
            const rowlen = cdim * 2;
            var rowbuf: [QRTOOL_MAX_CELLS * 2]u8 = undefined;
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
                if (!gfx.gfxBeginFrame(g)) {
                    std.time.sleepMs(16);
                    continue;
                }
                gfx.gfxClear(g, 15);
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
                    gfx.gfxDrawText(g, xoff, yoff + @intCast(u32, y),
                        rowbuf[0..rowlen], 0, 15);
                }
                if (!gfx.gfxEndFrame(g)) {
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
