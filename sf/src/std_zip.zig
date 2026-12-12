// std_zip.zig — Z98 std lib L4: PKZIP central-directory list + entry extract.
//
// Contract (P5-M3 §7.2): single-shot, caller-provided destination buffer, no
// hidden heap. `list` copies entry names into the caller's arena; `extract`
// decompresses/verifies one central-directory entry. Supported methods are 0
// (stored) and 8 (deflate, RFC 1951). General-purpose bit 3 (data descriptor)
// is handled by trusting the central-directory sizes/CRC. Encrypted and ZIP64
// archives return `Unsupported`; structurally broken archives return
// `BadArchive` / `BadEntry`; a payload CRC-32 mismatch returns `CrcMismatch`.
//
// CRC-32 is the shared `std_crypto.crc32`; deflate is the shared
// `std_deflate.inflateRaw`.
const arena_mod = @import("std_arena.zig");
const deflate = @import("std_deflate.zig");
const crypto = @import("std_crypto.zig");

pub const Arena = arena_mod.Arena;

pub const ZipError = error{
    BadArchive,
    BadEntry,
    Unsupported,
    CrcMismatch,
    TooLarge,
    OutOfMemory,
};

pub const Entry = struct {
    name: []const u8,
    method: u16,
    crc32: u32,
    compressed: u32,
    uncompressed: u32,
    local_offset: u32,
};

const SIG_LOCAL: u32 = 0x04034B50;
const SIG_CENTRAL: u32 = 0x02014B50;
const SIG_EOCD: u32 = 0x06054B50;

fn r16(src: []const u8, p: usize) ZipError!u16 {
    if (p > src.len or src.len - p < 2) return error.BadArchive;
    return @intCast(u16, src[p]) | (@intCast(u16, src[p + 1]) << 8);
}

fn r32(src: []const u8, p: usize) ZipError!u32 {
    if (p > src.len or src.len - p < 4) return error.BadArchive;
    var v: u32 = @intCast(u32, src[p]);
    v |= @intCast(u32, src[p + 1]) << 8;
    v |= @intCast(u32, src[p + 2]) << 16;
    v |= @intCast(u32, src[p + 3]) << 24;
    return v;
}

fn l16(src: []const u8, p: usize) ZipError!u16 {
    if (p > src.len or src.len - p < 2) return error.BadEntry;
    return @intCast(u16, src[p]) | (@intCast(u16, src[p + 1]) << 8);
}

fn l32(src: []const u8, p: usize) ZipError!u32 {
    if (p > src.len or src.len - p < 4) return error.BadEntry;
    var v: u32 = @intCast(u32, src[p]);
    v |= @intCast(u32, src[p + 1]) << 8;
    v |= @intCast(u32, src[p + 2]) << 16;
    v |= @intCast(u32, src[p + 3]) << 24;
    return v;
}

// Find the end-of-central-directory record. The comment length must land
// exactly at EOF so a signature byte sequence inside a comment is not used.
fn findEocd(src: []const u8) ZipError!usize {
    if (src.len < 22) return error.BadArchive;
    const last: usize = src.len - 22;
    const min: usize = if (src.len >= 22 + 65535) src.len - 22 - 65535 else 0;
    var idx: usize = last;
    while (true) {
        if (src[idx] == 0x50 and src[idx + 1] == 0x4B and
            src[idx + 2] == 0x05 and src[idx + 3] == 0x06)
        {
            const clen = r16(src, idx + 20) catch 0xFFFF;
            if (idx + 22 + @intCast(usize, clen) == src.len) return idx;
        }
        if (idx == min) break;
        idx -= 1;
    }
    return error.BadArchive;
}

fn hasZip64Extra(extra: []const u8) bool {
    var p: usize = 0;
    while (p + 4 <= extra.len) {
        const id: u16 = @intCast(u16, extra[p]) | (@intCast(u16, extra[p + 1]) << 8);
        const sz: usize = @intCast(usize, extra[p + 2]) | (@intCast(usize, extra[p + 3]) << 8);
        if (id == 0x0001) return true;
        p += 4 + sz;
    }
    return false;
}

pub fn list(src: []const u8, arena: *Arena) ZipError![]Entry {
    const eocd = try findEocd(src);
    const disk = try r16(src, eocd + 4);
    const cd_disk = try r16(src, eocd + 6);
    const on_disk = try r16(src, eocd + 8);
    const total16 = try r16(src, eocd + 10);
    const cd_size32 = try r32(src, eocd + 12);
    const cd_off32 = try r32(src, eocd + 16);

    if (disk != 0 or cd_disk != 0 or on_disk != total16) return error.Unsupported;
    if (total16 == 0xFFFF or cd_size32 == 0xFFFFFFFF or cd_off32 == 0xFFFFFFFF) {
        return error.Unsupported;
    }

    const total: usize = @intCast(usize, total16);
    const cd_start: usize = @intCast(usize, cd_off32);
    const cd_size: usize = @intCast(usize, cd_size32);
    if (cd_start > src.len or cd_size > src.len - cd_start) return error.BadArchive;
    const cd_end: usize = cd_start + cd_size;
    if (cd_end > eocd) return error.BadArchive;
    if (total > cd_size / 46) return error.BadArchive;

    const raw = arena_mod.alloc(arena, total * @sizeOf(Entry)) catch return error.OutOfMemory;
    const entries = @ptrCast([*]Entry, raw)[0..total];

    var off: usize = cd_start;
    var i: usize = 0;
    while (i < total) : (i += 1) {
        if (off > cd_end or cd_end - off < 46) return error.BadArchive;
        if (try r32(src, off) != SIG_CENTRAL) return error.BadArchive;

        const flags = try r16(src, off + 8);
        const method = try r16(src, off + 10);
        const crc = try r32(src, off + 16);
        const csize = try r32(src, off + 20);
        const usizev = try r32(src, off + 24);
        const nlen: usize = @intCast(usize, try r16(src, off + 28));
        const elen: usize = @intCast(usize, try r16(src, off + 30));
        const clen: usize = @intCast(usize, try r16(src, off + 32));
        const disk_start = try r16(src, off + 34);
        const local_off = try r32(src, off + 42);

        if ((flags & 0x0001) != 0 or (flags & 0x0040) != 0) return error.Unsupported;
        if (method != 0 and method != 8) return error.Unsupported;
        if (csize == 0xFFFFFFFF or usizev == 0xFFFFFFFF or
            local_off == 0xFFFFFFFF or disk_start == 0xFFFF)
        {
            return error.Unsupported;
        }

        const rec_end = off + 46 + nlen + elen + clen;
        if (rec_end > cd_end) return error.BadArchive;
        const name_start = off + 46;
        const extra_start = name_start + nlen;
        if (hasZip64Extra(src[extra_start .. extra_start + elen])) {
            return error.Unsupported;
        }

        const name_src = src[name_start .. name_start + nlen];
        const nbuf = arena_mod.alloc(arena, nlen) catch return error.OutOfMemory;
        const name_dst = nbuf[0..nlen];
        var k: usize = 0;
        while (k < nlen) : (k += 1) name_dst[k] = name_src[k];

        entries[i] = Entry{
            .name = name_dst,
            .method = method,
            .crc32 = crc,
            .compressed = csize,
            .uncompressed = usizev,
            .local_offset = local_off,
        };
        off = rec_end;
    }
    return entries;
}

pub fn extract(src: []const u8, entry: Entry, dst: []u8) ZipError!usize {
    const lo: usize = @intCast(usize, entry.local_offset);
    if (lo > src.len or src.len - lo < 30) return error.BadEntry;
    if (try l32(src, lo) != SIG_LOCAL) return error.BadEntry;

    const flags = try l16(src, lo + 6);
    const method = try l16(src, lo + 8);
    const lcrc = try l32(src, lo + 14);
    const lcsize = try l32(src, lo + 18);
    const lusize = try l32(src, lo + 22);
    const nlen: usize = @intCast(usize, try l16(src, lo + 26));
    const elen: usize = @intCast(usize, try l16(src, lo + 28));

    if ((flags & 0x0001) != 0 or (flags & 0x0040) != 0) return error.Unsupported;
    if (method != entry.method) return error.BadEntry;
    if (nlen != entry.name.len) return error.BadEntry;
    if (lo + 30 > src.len or src.len - (lo + 30) < nlen + elen) return error.BadEntry;

    const name_start = lo + 30;
    var k: usize = 0;
    while (k < nlen) : (k += 1) {
        if (src[name_start + k] != entry.name[k]) return error.BadEntry;
    }

    // Without bit 3 the local header carries the same CRC/sizes as the central
    // directory; cross-check them so a mismatched local header is rejected.
    if ((flags & 0x0008) == 0) {
        if (lcrc != entry.crc32 or lcsize != entry.compressed or
            lusize != entry.uncompressed)
        {
            return error.BadEntry;
        }
    }

    const dstart = name_start + nlen + elen;
    if (dstart > src.len) return error.BadEntry;
    const csize: usize = @intCast(usize, entry.compressed);
    if (csize > src.len - dstart) return error.BadEntry;

    const comp = src[dstart .. dstart + csize];
    var op: usize = 0;
    if (entry.method == 0) {
        const usizev: usize = @intCast(usize, entry.uncompressed);
        if (entry.compressed != entry.uncompressed) return error.BadEntry;
        if (usizev > dst.len) return error.TooLarge;
        k = 0;
        while (k < usizev) : (k += 1) dst[k] = comp[k];
        op = usizev;
    } else if (entry.method == 8) {
        var used: usize = 0;
        const n = deflate.inflateRaw(comp, dst, &used) catch |e| {
            if (e == error.OutputTooSmall) return error.TooLarge;
            return error.BadEntry;
        };
        if (used != csize) return error.BadEntry;
        op = @intCast(usize, n);
    } else {
        return error.Unsupported;
    }

    if (op != @intCast(usize, entry.uncompressed)) return error.BadEntry;
    if (crypto.crc32(dst[0..op]) != entry.crc32) return error.CrcMismatch;
    return op;
}
