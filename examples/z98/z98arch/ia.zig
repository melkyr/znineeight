// ia.zig — Internet Archive publish core for z98arch (P5-M4C Task 10).
//
// The file is streamed twice: once to sniff the image magic and compute CRC-32,
// then again as the replayable PUT body. Nothing loads the whole file. The
// upload uses std_upload.uploadPutRedirect with the Task 9C policy for IA:
// max_hops=5, HTTPS-only, host suffix "archive.org", sensitive headers forward
// (IA's 307 may move s3.us.archive.org to an ia*.us.archive.org host).
//
// The deterministic item identifier is ASCII
// `z98-image-<yyyymmdd>-<crc32hex>` (27 bytes; hard cap 100). The upload
// filename is percent-encoded into the request path. Files at/above 4 GiB
// (total_hi != 0) are rejected with TooLarge before any read or PUT.
//
// QR output is a 1-bit BMP of the item URL. The item URL is always <= 128
// bytes (28 + <=100), so it fits std_qr's v6 134-byte capacity; the text-BMP
// fallback is retained for any future over-capacity URL.
//
// Z98 subset only; direct imports (no std barrel except std).

const std = @import("std");
const arena_mod = @import("std_arena.zig");
const file_mod = @import("std_file.zig");
const time = @import("std_time.zig");
const qr = @import("std_qr.zig");
const bmp = @import("std_bmp.zig");
const img = @import("std_image.zig");
const crypto = @import("std_crypto.zig");
const up = @import("std_upload.zig");
const http = @import("std_http.zig");

pub const KEY_FILE: []const u8 = "z98arch.cred";
pub const QR_FILE: []const u8 = "z98arch-qr.bmp";

pub const IDENT_CAP: usize = 100;
pub const ITEM_CAP: usize = 192;
pub const FILE_CAP: usize = 1024;
pub const META_CAP: usize = 192;
pub const PATH_CAP: usize = 512;

pub const QR_SCALE: usize = 4;
const QR_CELL_BUF: usize = 2401;
const QR_ROW_BUF: usize = 64;
const URL_BMP_ROW_BUF: usize = 512;
const IO_BUF: usize = 4096;
const SNIFF_BUF: usize = 512;
const QR_ARENA_BUF: usize = 16384;
const MAX_ATTEMPTS: u8 = 7;

pub const POLICY = http.RedirectPolicy{
    .max_hops = 5,
    .https_only = true,
    .allow_host_suffix = "archive.org",
    .forward_sensitive_headers = true,
};

pub const IaError = error{
    TooLarge,
    NotImage,
    OpenFailed,
    ReadFailed,
    SeekFailed,
    SizeFailed,
    BadTime,
    BadName,
    IdentifierTooLarge,
    PathTooLong,
    BadState,
    ResumeMismatch,
    UploadFailed,
    HttpFailed,
    QrFailed,
};

pub const FileSource = struct {
    f: file_mod.File,
};

pub const PublishResult = struct {
    identifier: [IDENT_CAP]u8,
    identifier_len: usize,
    item_url: [ITEM_CAP]u8,
    item_len: usize,
    file_url: [FILE_CAP]u8,
    file_len: usize,
    metadata_url: [META_CAP]u8,
    metadata_len: usize,
    qr_path: [PATH_CAP]u8,
    qr_len: usize,
    qr_ok: bool,
};

var g_qr_arena_buf: [QR_ARENA_BUF]u8 = undefined;

fn appendStr(dst: []u8, at: *usize, s: []const u8) bool {
    if (at.* + s.len > dst.len) return false;
    var i: usize = 0;
    while (i < s.len) : (i += 1) dst[at.* + i] = s[i];
    at.* += s.len;
    return true;
}

fn appendByte(dst: []u8, at: *usize, c: u8) bool {
    if (at.* >= dst.len) return false;
    dst[at.*] = c;
    at.* += 1;
    return true;
}

fn appendDigits(dst: []u8, at: *usize, value: u32, width: usize) bool {
    var tmp: [10]u8 = undefined;
    var n: usize = 0;
    var v: u32 = value;
    if (v == 0) {
        tmp[0] = '0';
        n = 1;
    }
    while (v > 0) : (v = v / 10) {
        if (n >= tmp.len) return false;
        tmp[n] = @intCast(u8, v % 10 + 48);
        n += 1;
    }
    var pad: usize = 0;
    if (n < width) pad = width - n;
    var k: usize = 0;
    while (k < pad) : (k += 1) {
        if (!appendByte(dst, at, '0')) return false;
    }
    while (n > 0) {
        n -= 1;
        if (!appendByte(dst, at, tmp[n])) return false;
    }
    return true;
}

fn hexByte(b: u8) u8 {
    if (b < 10) return @intCast(u8, b + 48);
    return @intCast(u8, b - 10 + 97);
}

fn appendHex32(dst: []u8, at: *usize, value: u32) bool {
    var shift: u5 = 28;
    while (true) {
        const nib: u8 = @intCast(u8, (value >> shift) & 15);
        if (!appendByte(dst, at, hexByte(nib))) return false;
        if (shift == 0) break;
        shift -= 4;
    }
    return true;
}

fn isSafeUrlByte(c: u8) bool {
    if (c >= 'A' and c <= 'Z') return true;
    if (c >= 'a' and c <= 'z') return true;
    if (c >= '0' and c <= '9') return true;
    if (c == '-' or c == '_' or c == '.' or c == '~') return true;
    return false;
}

fn appendPercentEncoded(dst: []u8, at: *usize, src: []const u8) bool {
    var i: usize = 0;
    while (i < src.len) : (i += 1) {
        const c = src[i];
        if (isSafeUrlByte(c)) {
            if (!appendByte(dst, at, c)) return false;
        } else {
            if (!appendByte(dst, at, '%')) return false;
            if (!appendByte(dst, at, hexByte(c >> 4))) return false;
            if (!appendByte(dst, at, hexByte(c & 15))) return false;
        }
    }
    return true;
}

fn basename(path: []const u8) []const u8 {
    var start: usize = 0;
    var i: usize = 0;
    while (i < path.len) : (i += 1) {
        if (path[i] == '/' or path[i] == '\\') start = i + 1;
    }
    return path[start..];
}

pub fn buildIdentifier(crc: u32, now_unix: i64, out: []u8) IaError![]const u8 {
    const st = time.unixToSystemTime(now_unix) catch return error.BadTime;
    if (st.year < 1 or st.year > 9999) return error.BadTime;
    var p: usize = 0;
    if (!appendStr(out, &p, "z98-image-")) return error.IdentifierTooLarge;
    if (!appendDigits(out, &p, @intCast(u32, st.year), 4)) return error.IdentifierTooLarge;
    if (!appendDigits(out, &p, @intCast(u32, st.month), 2)) return error.IdentifierTooLarge;
    if (!appendDigits(out, &p, @intCast(u32, st.day), 2)) return error.IdentifierTooLarge;
    if (!appendByte(out, &p, '-')) return error.IdentifierTooLarge;
    if (!appendHex32(out, &p, crc)) return error.IdentifierTooLarge;
    if (p > IDENT_CAP) return error.IdentifierTooLarge;
    return out[0..p];
}

fn buildItemUrl(id: []const u8, out: []u8) ?[]const u8 {
    var p: usize = 0;
    if (!appendStr(out, &p, "https://archive.org/details/")) return null;
    if (!appendStr(out, &p, id)) return null;
    return out[0..p];
}

fn buildFileUrl(id: []const u8, filename: []const u8, out: []u8) ?[]const u8 {
    var p: usize = 0;
    if (!appendStr(out, &p, "https://archive.org/download/")) return null;
    if (!appendStr(out, &p, id)) return null;
    if (!appendByte(out, &p, '/')) return null;
    if (!appendPercentEncoded(out, &p, filename)) return null;
    return out[0..p];
}

fn buildMetadataUrl(id: []const u8, out: []u8) ?[]const u8 {
    var p: usize = 0;
    if (!appendStr(out, &p, "https://archive.org/metadata/")) return null;
    if (!appendStr(out, &p, id)) return null;
    return out[0..p];
}

fn buildUploadUrl(id: []const u8, filename: []const u8, out: []u8) ?[]const u8 {
    var p: usize = 0;
    if (!appendStr(out, &p, "https://s3.us.archive.org/")) return null;
    if (!appendStr(out, &p, id)) return null;
    if (!appendByte(out, &p, '/')) return null;
    if (!appendPercentEncoded(out, &p, filename)) return null;
    return out[0..p];
}

fn contentType(fmt: img.SniffFormat) ?[]const u8 {
    if (fmt == .png) return "image/png";
    if (fmt == .jpeg) return "image/jpeg";
    if (fmt == .gif) return "image/gif";
    if (fmt == .bmp) return "image/bmp";
    if (fmt == .tga) return "image/x-tga";
    if (fmt == .pnm) return "image/x-portable-anymap";
    return null;
}

fn sourceRead(src: *up.UploadSource, dst: []u8) IaError!usize {
    const n = src.read_fn(src.ctx, dst) catch return error.ReadFailed;
    return n;
}

fn sourceReset(src: *up.UploadSource) IaError!void {
    src.reset_fn(src.ctx) catch return error.SeekFailed;
}

fn sniffSource(src: *up.UploadSource) IaError![]const u8 {
    var hdr: [SNIFF_BUF]u8 = undefined;
    var got: usize = 0;
    while (got < hdr.len) {
        const n = try sourceRead(src, hdr[got..]);
        if (n == 0) break;
        got += n;
    }
    try sourceReset(src);
    const ctype = contentType(img.sniff(hdr[0..got])) orelse return error.NotImage;
    return ctype;
}

fn crcSource(src: *up.UploadSource) IaError!u32 {
    var state = crypto.crc32Init();
    var buf: [IO_BUF]u8 = undefined;
    while (true) {
        const n = try sourceRead(src, buf[0..]);
        if (n == 0) break;
        state = crypto.crc32Update(state, buf[0..n]);
    }
    try sourceReset(src);
    return crypto.crc32Final(state);
}

pub fn fileSourceInit(src: *FileSource, f: file_mod.File, total: i64) up.UploadSource {
    src.f = f;
    return up.UploadSource{
        .ctx = @ptrCast(*void, src),
        .read_fn = fileSourceRead,
        .reset_fn = fileSourceReset,
        .total_lo = @intCast(u32, total & 4294967295),
        .total_hi = @intCast(u32, (total >> 32) & 4294967295),
    };
}

fn fileSourceRead(ctx: *void, dst: []u8) up.UploadError!usize {
    const s: *FileSource = @ptrCast(*FileSource, ctx);
    return file_mod.read(&s.f, dst) catch return error.ReadFailed;
}

fn fileSourceReset(ctx: *void) up.UploadError!void {
    const s: *FileSource = @ptrCast(*FileSource, ctx);
    _ = file_mod.seek(&s.f, 0, file_mod.SeekWhence.Set) catch return error.ReadFailed;
}

pub fn publishFile(factory: *http.TransportFactory, key: []const u8,
    path: []const u8, now_unix: i64, work_arena: *arena_mod.Arena,
    out: *PublishResult) IaError!void {
    const name = basename(path);
    if (name.len == 0) return error.BadName;

    var fbuf: [64]u8 = undefined;
    var far = arena_mod.init(fbuf[0..]);
    const f = file_mod.open(&far, path, file_mod.Mode.Read) catch return error.OpenFailed;
    const total = file_mod.size(&f) catch {
        file_mod.close(&f);
        return error.SizeFailed;
    };
    if (total < 0) {
        file_mod.close(&f);
        return error.SizeFailed;
    }
    const hi: u32 = @intCast(u32, (total >> 32) & 4294967295);
    if (hi != 0) {
        file_mod.close(&f);
        return error.TooLarge;
    }

    var fs: FileSource = undefined;
    const src = fileSourceInit(&fs, f, total);
    const r = publishSource(factory, key, name, now_unix, &src, work_arena, out);
    file_mod.close(&f);
    return r;
}

pub fn publishSource(factory: *http.TransportFactory, key: []const u8,
    filename: []const u8, now_unix: i64, source: *up.UploadSource,
    work_arena: *arena_mod.Arena, out: *PublishResult) IaError!void {
    out.identifier_len = 0;
    out.item_len = 0;
    out.file_len = 0;
    out.metadata_len = 0;
    out.qr_len = 0;
    out.qr_ok = false;

    if (source.total_hi != 0) return error.TooLarge;
    if (key.len == 0) return error.UploadFailed;
    if (filename.len == 0) return error.BadName;

    const ctype = try sniffSource(source);
    const crc = try crcSource(source);
    const id = try buildIdentifier(crc, now_unix, out.identifier[0..]);
    out.identifier_len = id.len;

    const item = buildItemUrl(id, out.item_url[0..]) orelse return error.PathTooLong;
    out.item_len = item.len;
    const file_url = buildFileUrl(id, filename, out.file_url[0..]) orelse return error.PathTooLong;
    out.file_len = file_url.len;
    const meta = buildMetadataUrl(id, out.metadata_url[0..]) orelse return error.PathTooLong;
    out.metadata_len = meta.len;

    var upload_url_buf: [FILE_CAP]u8 = undefined;
    const upload_url = buildUploadUrl(id, filename, upload_url_buf[0..]) orelse return error.PathTooLong;

    var auth_buf: [2080]u8 = undefined;
    var ap: usize = 0;
    if (!appendStr(auth_buf[0..], &ap, "LOW ")) return error.UploadFailed;
    if (!appendStr(auth_buf[0..], &ap, key)) return error.UploadFailed;

    var size_buf: [24]u8 = undefined;
    var sp: usize = 0;
    if (!appendDigits(size_buf[0..], &sp, source.total_lo, 1)) return error.UploadFailed;

    var headers: [7]http.Header = undefined;
    headers[0] = .{ .name = "Authorization", .value = auth_buf[0..ap] };
    headers[1] = .{ .name = "x-archive-auto-make-bucket", .value = "1" };
    headers[2] = .{ .name = "x-archive-meta-mediatype", .value = "image" };
    headers[3] = .{ .name = "x-archive-meta-collection", .value = "opensource" };
    headers[4] = .{ .name = "x-archive-meta-title", .value = id };
    headers[5] = .{ .name = "x-archive-queue-derive", .value = "0" };
    headers[6] = .{ .name = "x-archive-size-hint", .value = size_buf[0..sp] };

    var ustate = up.UploadState{
        .version = 1,
        .offset_lo = 0,
        .offset_hi = 0,
        .attempts = 0,
        .next_delay_ms = 0,
    };
    var ures = up.UploadResult{ .location = undefined, .location_len = 0 };
    var redirect = up.UploadRedirect{ .factory = factory, .policy = POLICY };

    while (true) {
        arena_mod.reset(work_arena);
        up.uploadPutRedirect(factory, "PUT", upload_url, headers[0..], ctype,
            source, &ustate, work_arena, &ures, &redirect) catch |e| {
            if (e == error.TooLarge) return error.TooLarge;
            if (e == error.ReadFailed) return error.ReadFailed;
            if (e == error.NonRetryable) return error.UploadFailed;
            if (e == error.ResumeMismatch) return error.ResumeMismatch;
            if (e == error.BadState) return error.BadState;
            if (e == error.HttpFailed) {
                if (ustate.attempts >= MAX_ATTEMPTS) return error.HttpFailed;
                up.sleep_fn(ustate.next_delay_ms);
                try sourceReset(source);
                continue;
            }
            return error.HttpFailed;
        };
        break;
    }
}

fn joinPath(dir: []const u8, name: []const u8, out: []u8) ?[]const u8 {
    var sep = false;
    if (dir.len > 0) {
        const last = dir[dir.len - 1];
        if (last != '\\' and last != '/') sep = true;
    }
    var need = dir.len + name.len;
    if (sep) need += 1;
    if (need > out.len) return null;
    var at: usize = 0;
    var i: usize = 0;
    while (i < dir.len) : (i += 1) {
        out[at] = dir[i];
        at += 1;
    }
    if (sep) {
        out[at] = '\\';
        if (!@isWindows()) out[at] = '/';
        at += 1;
    }
    i = 0;
    while (i < name.len) : (i += 1) {
        out[at] = name[i];
        at += 1;
    }
    return out[0..need];
}

fn writeQrBmp(path: []const u8, q: *const qr.QrCode) bool {
    var ar = arena_mod.init(g_qr_arena_buf[0..]);
    arena_mod.reset(&ar);
    var f = file_mod.open(&ar, path, file_mod.Mode.Write) catch return false;
    var w: bmp.BmpWriter = undefined;
    w.file = &f;

    const n: usize = @intCast(usize, q.size);
    const cells: usize = n + 8;
    const dim: usize = cells * QR_SCALE;
    const stride_i: i32 = @intCast(i32, ((dim + 31) / 32) * 4);
    const stride: usize = @intCast(usize, stride_i);

    var ok = true;
    bmp.write1BitHeader(&w, @intCast(i32, dim), @intCast(i32, dim)) catch {
        ok = false;
    };

    var cellbuf: [QR_CELL_BUF]u8 = undefined;
    qr.renderCells(q, cellbuf[0..], cells);

    var row: [QR_ROW_BUF]u8 = undefined;
    var y: i32 = @intCast(i32, dim) - 1;
    while (ok and y >= 0) : (y -= 1) {
        var z: usize = 0;
        while (z < stride) : (z += 1) row[z] = 0;
        const cy: usize = @intCast(usize, y) / QR_SCALE;
        var px: usize = 0;
        while (px < dim) : (px += 1) {
            const cx = px / QR_SCALE;
            if (cellbuf[cy * cells + cx] == 0) {
                const mask: u32 = @intCast(u32, 1) << @intCast(u32, 7 - (px & 7));
                row[px >> 3] = row[px >> 3] | @intCast(u8, mask);
            }
        }
        bmp.writeRow(&w, row[0..stride]) catch {
            ok = false;
        };
    }
    if (ok) {
        bmp.finish(&w) catch {
            ok = false;
        };
    }
    file_mod.close(&f);
    if (!ok) {
        file_mod.remove(path) catch {};
        return false;
    }
    return true;
}

fn writeUrlBmp(url: []const u8, path: []const u8) bool {
    if (url.len == 0) return false;
    const width: usize = 8 * url.len + 8;
    const height: usize = 16;
    const stride: usize = ((width + 31) / 32) * 4;
    if (stride > URL_BMP_ROW_BUF) return false;

    var ar = arena_mod.init(g_qr_arena_buf[0..]);
    arena_mod.reset(&ar);
    var f = file_mod.open(&ar, path, file_mod.Mode.Write) catch return false;
    var w: bmp.BmpWriter = undefined;
    w.file = &f;

    var ok = true;
    bmp.write1BitHeader(&w, @intCast(i32, width), @intCast(i32, height)) catch {
        ok = false;
    };

    var row: [URL_BMP_ROW_BUF]u8 = undefined;
    var my: usize = 0;
    while (ok and my < height) : (my += 1) {
        var z: usize = 0;
        while (z < stride) : (z += 1) row[z] = 0xFF;
        const gy: usize = height - 1 - my;
        var ci: usize = 0;
        while (ci < url.len) : (ci += 1) {
            var code: u8 = url[ci];
            if (code < 32 or code > 126) code = 32;
            const gi: usize = @intCast(usize, code - 32);
            const bits: u8 = img.GLYPHS[gi][gy];
            if (bits == 0) continue;
            var mask: u8 = 0x80;
            var gx: usize = 0;
            while (gx < 8) : (gx += 1) {
                if ((bits & mask) != 0) {
                    const px: usize = 4 + ci * 8 + gx;
                    const bit: u32 = @intCast(u32, 1) << @intCast(u32, 7 - (px & 7));
                    row[px >> 3] = row[px >> 3] & ~@intCast(u8, bit);
                }
                mask = mask >> 1;
            }
        }
        bmp.writeRow(&w, row[0..stride]) catch {
            ok = false;
        };
    }
    if (ok) {
        bmp.finish(&w) catch {
            ok = false;
        };
    }
    file_mod.close(&f);
    if (!ok) {
        file_mod.remove(path) catch {};
        return false;
    }
    return true;
}

pub fn writeQr(item_url: []const u8, dir: []const u8, out: *PublishResult) bool {
    out.qr_len = 0;
    out.qr_ok = false;
    const path = joinPath(dir, QR_FILE, out.qr_path[0..]) orelse return false;
    out.qr_len = path.len;

    var ok = false;
    if (item_url.len <= qr.MAX_URL) {
        var q: qr.QrCode = undefined;
        qr.encodeBytes(item_url, &q) catch {
            out.qr_len = 0;
            return false;
        };
        ok = writeQrBmp(path, &q);
    } else {
        ok = writeUrlBmp(item_url, path);
    }
    if (!ok) {
        out.qr_len = 0;
        return false;
    }
    out.qr_ok = true;
    return true;
}
