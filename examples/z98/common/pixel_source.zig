// pixel_source.zig — neutral RGB8 pixel source plus a streaming binary PNM file.
//
// The injectable source is exactly `PixelSource {ctx,size,row}` from design
// §7.1: `row` fills caller storage with tightly packed RGB8 and never exposes a
// full-page allocation. The PNM implementation accepts binary PGM (P5) and PPM
// (P6) with maxval 1..255, skips header comments, and scales samples to 0..255.
// The Windows GDI screen source lives in `pixel_source_win.zig`.

const arena_mod = @import("std_arena.zig");
const file_mod = @import("std_file.zig");

pub const PixelSource = struct {
    ctx: *void,
    size: fn (*void, *i32, *i32) bool,
    row: fn (*void, i32, []u8) bool,
};

pub const PixelError = error{
    OpenFailed,
    ReadFailed,
    BadHeader,
    Unsupported,
    TooLarge,
};

pub const PnmSource = struct {
    file: file_mod.File,
    width: i32,
    height: i32,
    channels: u8,
    maxval: u32,
    data_off: i64,
    row_bytes: usize,
};

const HEADER_MAX: usize = 4096;
const MAX_DIM: u64 = 2147483647;
const PNM_MAX_WIDTH: u64 = 8192;
const PNM_MAX_HEIGHT: u64 = 8192;
const PNM_MAX_PIXELS: u64 = 4_000_000;

const Parser = struct {
    src: []const u8,
    pos: usize,
};

fn isSpace(c: u8) bool {
    return c == ' ' or c == '\t' or c == '\n' or c == '\r' or c == 11 or c == 12;
}

fn skipSpace(p: *Parser) void {
    while (p.pos < p.src.len) {
        const c = p.src[p.pos];
        if (isSpace(c)) {
            p.pos += 1;
            continue;
        }
        if (c == '#') {
            while (p.pos < p.src.len) {
                const d = p.src[p.pos];
                p.pos += 1;
                if (d == '\n' or d == '\r') break;
            }
            continue;
        }
        break;
    }
}

fn readUInt(p: *Parser) PixelError!u32 {
    skipSpace(p);
    if (p.pos >= p.src.len) return error.BadHeader;
    var v: u64 = 0;
    var any = false;
    while (p.pos < p.src.len) {
        const c = p.src[p.pos];
        if (c < '0' or c > '9') break;
        any = true;
        v = v * 10 + @intCast(u64, c - '0');
        if (v > MAX_DIM) return error.BadHeader;
        p.pos += 1;
    }
    if (!any) return error.BadHeader;
    return @intCast(u32, v);
}

fn readPrefix(f: *file_mod.File, buf: []u8) PixelError!usize {
    var n: usize = 0;
    while (n < buf.len) {
        const got = file_mod.read(f, buf[n..]) catch return error.ReadFailed;
        if (got == 0) break;
        n += got;
    }
    return n;
}

pub fn openPnm(arena: *arena_mod.Arena, path: []const u8) PixelError!PnmSource {
    var f = file_mod.open(arena, path, file_mod.Mode.Read) catch return error.OpenFailed;
    var header: [HEADER_MAX]u8 = undefined;
    const n = readPrefix(&f, header[0..]) catch |e| {
        file_mod.close(&f);
        return e;
    };
    if (n < 2) {
        file_mod.close(&f);
        return error.BadHeader;
    }
    const src = header[0..n];
    if (src[0] != 'P') {
        file_mod.close(&f);
        return error.BadHeader;
    }
    const kind = src[1];
    if (kind == '1' or kind == '2' or kind == '3' or kind == '4' or kind == '7') {
        file_mod.close(&f);
        return error.Unsupported;
    }
    if (kind != '5' and kind != '6') {
        file_mod.close(&f);
        return error.BadHeader;
    }
    const channels: u8 = if (kind == '6') 3 else 1;

    var p = Parser{ .src = src, .pos = 2 };
    const w32 = readUInt(&p) catch |e| {
        file_mod.close(&f);
        return e;
    };
    const h32 = readUInt(&p) catch |e| {
        file_mod.close(&f);
        return e;
    };
    const maxval = readUInt(&p) catch |e| {
        file_mod.close(&f);
        return e;
    };
    if (w32 == 0 or h32 == 0 or maxval == 0) {
        file_mod.close(&f);
        return error.BadHeader;
    }
    if (maxval > 255) {
        file_mod.close(&f);
        return error.Unsupported;
    }
    if (p.pos >= src.len) {
        file_mod.close(&f);
        return error.BadHeader;
    }
    const delim = src[p.pos];
    if (delim == '\r') {
        p.pos += 1;
        if (p.pos < src.len and src[p.pos] == '\n') p.pos += 1;
    } else if (isSpace(delim)) {
        p.pos += 1;
    } else {
        file_mod.close(&f);
        return error.BadHeader;
    }

    const w64: u64 = @intCast(u64, w32);
    const h64: u64 = @intCast(u64, h32);
    if (w64 > PNM_MAX_WIDTH or h64 > PNM_MAX_HEIGHT) {
        file_mod.close(&f);
        return error.TooLarge;
    }
    if (w64 * h64 > PNM_MAX_PIXELS) {
        file_mod.close(&f);
        return error.TooLarge;
    }
    const row_bytes64 = w64 * @intCast(u64, channels);
    if (row_bytes64 > 0xFFFFFFFF) {
        file_mod.close(&f);
        return error.TooLarge;
    }
    const row_bytes: usize = @intCast(usize, row_bytes64);
    return PnmSource{
        .file = f,
        .width = @intCast(i32, w32),
        .height = @intCast(i32, h32),
        .channels = channels,
        .maxval = maxval,
        .data_off = @intCast(i64, p.pos),
        .row_bytes = row_bytes,
    };
}

pub fn close(src: *PnmSource) void {
    file_mod.close(&src.file);
}

fn readExact(f: *file_mod.File, out: []u8) bool {
    var off: usize = 0;
    while (off < out.len) {
        const n = file_mod.read(f, out[off..]) catch return false;
        if (n == 0) return false;
        off += n;
    }
    return true;
}

fn scaleByte(v: u8, maxval: u32) u8 {
    if (maxval == 255) return v;
    return @intCast(u8, (@intCast(u64, v) * 255) / @intCast(u64, maxval));
}

fn pnmSize(ctx: *void, w: *i32, h: *i32) bool {
    const src: *PnmSource = @ptrCast(*PnmSource, ctx);
    w.* = src.width;
    h.* = src.height;
    return true;
}

fn pnmRow(ctx: *void, y: i32, out: []u8) bool {
    const src: *PnmSource = @ptrCast(*PnmSource, ctx);
    if (y < 0 or y >= src.height) return false;
    const width64: u64 = @intCast(u64, src.width);
    const rgb_bytes64 = width64 * 3;
    if (rgb_bytes64 > @intCast(u64, out.len)) return false;
    const width: usize = @intCast(usize, src.width);
    const off = src.data_off + @intCast(i64, y) * @intCast(i64, src.row_bytes);
    _ = file_mod.seek(&src.file, off, file_mod.SeekWhence.Set) catch return false;

    if (src.channels == 3) {
        if (!readExact(&src.file, out[0..src.row_bytes])) return false;
        if (src.maxval != 255) {
            var i: usize = 0;
            while (i < src.row_bytes) : (i += 1) out[i] = scaleByte(out[i], src.maxval);
        }
        return true;
    }

    if (!readExact(&src.file, out[0..width])) return false;
    if (src.maxval != 255) {
        var i: usize = 0;
        while (i < width) : (i += 1) out[i] = scaleByte(out[i], src.maxval);
    }
    var i: usize = width;
    while (i > 0) {
        i -= 1;
        const v = out[i];
        out[i * 3] = v;
        out[i * 3 + 1] = v;
        out[i * 3 + 2] = v;
    }
    return true;
}

pub fn pixelSource(src: *PnmSource) PixelSource {
    return PixelSource{
        .ctx = @ptrCast(*void, src),
        .size = pnmSize,
        .row = pnmRow,
    };
}
