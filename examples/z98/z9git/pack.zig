// pack.zig -- Git pack v2 / idx v2 reader.
//
// The idx is loaded whole (it is a compact lookup table); the pack itself is
// never mapped or slurped: every access goes through a 1 MiB sliding window
// over std_file seek/read.  A single entry's compressed payload is copied
// through that window into one arena scratch buffer bounded by the entry's
// declared uncompressed size (deflate can expand at most a little), and
// inflateZlib's `used` reports the exact end of the stream.
//
// idx v2 layout: magic ff 74 4f 63, version 2, 256-entry fanout, sorted 20-byte
// names, CRC32 table, 31-bit offsets (MSB = large-offset indirection), 8-byte
// large offsets, pack SHA-1, idx SHA-1.  Both trailer checksums are verified.
//
// pack v2 layout: "PACK", version 2, object count, entry*, pack SHA-1.  Entry
// headers carry a 3-bit type and a base-128 size; OFS_DELTA adds Git's
// relative-offset encoding, REF_DELTA a 20-byte base id.

const arena_mod = @import("std_arena.zig");
const file_mod = @import("std_file.zig");
const crypto = @import("std_crypto.zig");
const mem_mod = @import("std_mem.zig");
const deflate = @import("std_deflate.zig");


// Work buffers for the external idx (scratch, base cache, sort chunks) are
// allocated outside the app arena and released when the idx is done, so several
// packs in one clone do not accumulate their per-pack scratch.  Both mappings
// are pagefile-backed and the OS may page them.
extern "c" fn mmap(addr: *void, length: usize, prot: i32, flags: i32, fd: i32, offset: i32) *void;
extern "c" fn munmap(addr: *void, length: usize) i32;
extern "stdcall" fn VirtualAlloc(addr: *void, size: usize, alloc_type: u32, protect: u32) *void;
extern "stdcall" fn VirtualFree(addr: *void, size: usize, free_type: u32) i32;

fn nullVoid() *void {
    return @ptrCast(*void, @intToPtr(*void, 0));
}

// Windows file-backed big mappings: CreateFileMappingA/MapViewOfFile are
// resolved through LoadLibraryA/GetProcAddress so the 9x import whitelist does
// not change. LoadLibraryA/GetProcAddress/CloseHandle are already whitelisted.
const CreateFileMappingFn = extern "stdcall" fn(hFile: *void, attrs: *void, protect: u32, maxHigh: u32, maxLow: u32, name: *void) *void;
const MapViewOfFileFn = extern "stdcall" fn(hMap: *void, access: u32, offHigh: u32, offLow: u32, n: usize) *void;
const UnmapViewOfFileFn = extern "stdcall" fn(addr: *void) i32;
extern "stdcall" fn LoadLibraryA(name: [*]const u8) *void;
extern "stdcall" fn GetProcAddress(mod: *void, name: [*]const u8) *void;
extern "stdcall" fn CloseHandle(h: *void) i32;

var g_fmap_state: u8 = 0;
var g_create_mapping: CreateFileMappingFn = undefined;
var g_map_view: MapViewOfFileFn = undefined;
var g_unmap_view: UnmapViewOfFileFn = undefined;

const FMAP_MAX: usize = 128;
const FMAP_PATH_BYTES: usize = 512;
var g_fmap_ptrs: [FMAP_MAX]usize = undefined;
var g_fmap_lens: [FMAP_MAX]usize = undefined;
var g_fmap_paths: [FMAP_MAX][FMAP_PATH_BYTES]u8 = undefined;
var g_fmap_n: usize = 0;

fn resolveFmapApi() void {
    if (@isWindows()) {
        if (g_fmap_state != 0) return;
        g_fmap_state = 2;
        const lib = LoadLibraryA("kernel32.dll");
        if (@ptrToInt(lib) == 0) return;
        const cf = GetProcAddress(lib, "CreateFileMappingA");
        const mv = GetProcAddress(lib, "MapViewOfFile");
        const uv = GetProcAddress(lib, "UnmapViewOfFile");
        if (@ptrToInt(cf) == 0 or @ptrToInt(mv) == 0 or @ptrToInt(uv) == 0) return;
        g_create_mapping = @ptrCast(CreateFileMappingFn, cf);
        g_map_view = @ptrCast(MapViewOfFileFn, mv);
        g_unmap_view = @ptrCast(UnmapViewOfFileFn, uv);
        g_fmap_state = 1;
    }
}

fn fmapTrack(p: *void, path: []const u8) bool {
    if (g_fmap_n >= FMAP_MAX) return false;
    const idx = g_fmap_n;
    g_fmap_ptrs[idx] = @ptrToInt(p);
    var n = path.len;
    if (n > FMAP_PATH_BYTES) n = FMAP_PATH_BYTES;
    var i: usize = 0;
    while (i < n) : (i += 1) g_fmap_paths[idx][i] = path[i];
    g_fmap_lens[idx] = n;
    g_fmap_n += 1;
    return true;
}

fn fmapFree(p: *void) bool {
    const v = @ptrToInt(p);
    var i: usize = 0;
    while (i < g_fmap_n) : (i += 1) {
        if (g_fmap_ptrs[i] == v) {
            if (g_fmap_state == 1) _ = g_unmap_view(p);
            if (g_fmap_lens[i] != 0) {
                file_mod.remove(g_fmap_paths[i][0..g_fmap_lens[i]]) catch {};
            }
            const last = g_fmap_n - 1;
            if (i != last) {
                g_fmap_ptrs[i] = g_fmap_ptrs[last];
                g_fmap_lens[i] = g_fmap_lens[last];
                var k: usize = 0;
                while (k < g_fmap_lens[last]) : (k += 1) {
                    g_fmap_paths[i][k] = g_fmap_paths[last][k];
                }
            }
            g_fmap_n = last;
            return true;
        }
    }
    return false;
}

pub fn dynAlloc(n0: usize) ?[]u8 {
    var n = n0;
    if (n == 0) n = 1;
    if (@isWindows()) {
        const p = VirtualAlloc(nullVoid(), n, 0x1000 + 0x2000, 0x04);
        if (@ptrToInt(p) == 0) return null;
        return @ptrCast([*]u8, p)[0..n];
    } else {
        const p = mmap(nullVoid(), n, 3, 2 + 0x20, -1, 0);
        if (@ptrToInt(p) >= 0xFFFFF000) return null;
        return @ptrCast([*]u8, p)[0..n];
    }
}

pub fn dynFree(buf: []u8) void {
    if (buf.len == 0) return;
    if (@isWindows()) {
        if (fmapFree(@ptrCast(*void, buf.ptr))) return;
        _ = VirtualFree(@ptrCast(*void, buf.ptr), 0, 0x8000);
    } else {
        _ = munmap(@ptrCast(*void, buf.ptr), buf.len);
    }
}

// Large object/delta-base buffers are file-backed where possible: a temp file in
// the destination git dir is sized, mapped shared, then unlinked immediately.
// The pages live on temp disk/pagefile, not the app arena; the 32-bit address
// space remains the hard ceiling. Windows falls back to VirtualAlloc (Win9x has
// no cheap file mapping through this layer).
var g_tmp_dir: [4096]u8 = undefined;
var g_tmp_dir_len: usize = 0;
var g_tmp_seq: u32 = 0;

pub fn setTempDir(dir: []const u8) void {
    if (dir.len == 0 or dir.len >= g_tmp_dir.len) {
        g_tmp_dir_len = 0;
        return;
    }
    var i: usize = 0;
    while (i < dir.len) : (i += 1) g_tmp_dir[i] = dir[i];
    g_tmp_dir_len = dir.len;
}
fn putDecimal(dst: []u8, value: u64) usize {
    var tmp: [20]u8 = undefined;
    var n: usize = 0;
    var v = value;
    if (v == 0) {
        dst[0] = '0';
        return 1;
    }
    while (v != 0) {
        tmp[n] = @intCast(u8, v % 10) + '0';
        n += 1;
        v = v / 10;
    }
    var i: usize = 0;
    while (i < n) : (i += 1) dst[i] = tmp[n - 1 - i];
    return n;
}

fn buildTempPath(out: []u8) usize {
    if (g_tmp_dir_len == 0) return 0;
    var n: usize = 0;
    var i: usize = 0;
    while (i < g_tmp_dir_len) : (i += 1) out[n + i] = g_tmp_dir[i];
    n += g_tmp_dir_len;
    if (out[n - 1] != '/' and out[n - 1] != '\\') {
        if (n + 1 >= out.len) return 0;
        out[n] = '/';
        n += 1;
    }
    const prefix: []const u8 = "z9big-";
    if (n + prefix.len + 16 >= out.len) return 0;
    i = 0;
    while (i < prefix.len) : (i += 1) out[n + i] = prefix[i];
    n += prefix.len;
    n += putDecimal(out[n..], @intCast(u64, g_tmp_seq));
    g_tmp_seq += 1;
    const suffix: []const u8 = ".tmp";
    if (n + suffix.len >= out.len) return 0;
    i = 0;
    while (i < suffix.len) : (i += 1) out[n + i] = suffix[i];
    n += suffix.len;
    return n;
}

pub fn dynAllocFile(arena: *arena_mod.Arena, n0: usize) ?[]u8 {
    var n = n0;
    if (n == 0) n = 1;
    if (g_tmp_dir_len == 0) return dynAlloc(n);
    var pb: [4096]u8 = undefined;
    const plen = buildTempPath(pb[0..]);
    if (plen == 0) return dynAlloc(n);
    const f = file_mod.open(arena, pb[0..plen], file_mod.Mode.ReadWrite) catch return dynAlloc(n);
    var ok = true;
    _ = file_mod.seek(&f, @intCast(i64, n - 1), file_mod.SeekWhence.Set) catch {
        ok = false;
    };
    if (ok) {
        var z: [1]u8 = [_]u8{0};
        const w = file_mod.write(&f, z[0..]) catch 0;
        if (w != 1) ok = false;
    }
    if (!ok) {
        file_mod.close(&f);
        file_mod.remove(pb[0..plen]) catch {};
        return dynAlloc(n);
    }
    if (@isWindows()) {
        resolveFmapApi();
        if (g_fmap_state != 1) {
            file_mod.close(&f);
            file_mod.remove(pb[0..plen]) catch {};
            return dynAlloc(n);
        }
        const hm = g_create_mapping(f.handle, nullVoid(), 0x04, 0, 0, nullVoid());
        if (@ptrToInt(hm) == 0) {
            file_mod.close(&f);
            file_mod.remove(pb[0..plen]) catch {};
            return dynAlloc(n);
        }
        const p = g_map_view(hm, 0xF001F, 0, 0, n);
        _ = CloseHandle(hm);
        file_mod.close(&f);
        if (@ptrToInt(p) == 0) {
            file_mod.remove(pb[0..plen]) catch {};
            return dynAlloc(n);
        }
        if (!fmapTrack(p, pb[0..plen])) {
            _ = g_unmap_view(p);
            file_mod.remove(pb[0..plen]) catch {};
            return dynAlloc(n);
        }
        return @ptrCast([*]u8, p)[0..n];
    }
    const fd: i32 = @intCast(i32, @ptrToInt(f.handle));
    const p = mmap(nullVoid(), n, 3, 1, fd, 0);
    file_mod.close(&f);
    file_mod.remove(pb[0..plen]) catch {};
    if (@ptrToInt(p) >= 0xFFFFF000) return dynAlloc(n);
    return @ptrCast([*]u8, p)[0..n];
}

pub const ObjectId = [20]u8;

pub const Kind = enum(u8) {
    commit = 1,
    tree = 2,
    blob = 3,
    tag = 4,
    ofs_delta = 6,
    ref_delta = 7,
};

const WINDOW_SIZE: usize = 1024 * 1024;
const MAX_U64: u64 = 0xFFFFFFFFFFFFFFFF;
const MAX_U32: u64 = 0xFFFFFFFF;

pub const Idx = struct {
    // The idx stays on disk. Only the 1 KiB fanout is resident; names, CRCs,
    // offsets and the large-offset table are read on demand, so a 24 MiB idx
    // (git/git) does not consume the arena.
    file: file_mod.File,
    file_size: u64,
    names_off: u64,
    crc_off: u64,
    offs_off: u64,
    large_off: u64,
    large_end: u64,
    count: usize,
    pack_id: ObjectId,
    fanout: [256]u32,
};

pub const Pack = struct {
    file: file_mod.File,
    file_size: u64,
    idx: Idx,
    win: []u8,
    win_start: u64,
    win_len: usize,
    count: u32,
};

pub const RawEntry = struct {
    kind: Kind,
    size: u64,
    base_off: u64,
    base_id: ObjectId,
    payload: []u8,
    payload_off: u64,
    payload_len: usize,
    big: bool,
};

fn be32(b: []const u8, off: usize) u32 {
    var v: u32 = @intCast(u32, b[off]);
    v = (v << 8) | @intCast(u32, b[off + 1]);
    v = (v << 8) | @intCast(u32, b[off + 2]);
    v = (v << 8) | @intCast(u32, b[off + 3]);
    return v;
}

fn be64(b: []const u8, off: usize) u64 {
    var v: u64 = 0;
    var i: usize = 0;
    while (i < 8) : (i += 1) {
        v = (v << 8) | @intCast(u64, b[off + i]);
    }
    return v;
}

fn addU64(a: u64, b: u64) !u64 {
    if (a > MAX_U64 - b) return error.Corrupt;
    return a + b;
}

fn mulU64(a: u64, b: u64) !u64 {
    if (a != 0 and b > MAX_U64 / a) return error.Corrupt;
    return a * b;
}

fn sha1Slice(data: []const u8, out: *ObjectId) void {
    var h = crypto.sha1Init();
    crypto.sha1Update(&h, data);
    crypto.sha1Final(&h, out);
}


pub fn readAt(p: *Pack, off: u64, dst: []u8) !void {
    var done: usize = 0;
    while (done < dst.len) {
        const cur = try addU64(off, @intCast(u64, done));
        const win_end = try addU64(p.win_start, @intCast(u64, p.win_len));
        if (p.win_len == 0 or cur < p.win_start or cur >= win_end) {
            try fillWindow(p, cur);
            if (p.win_len == 0) return error.Corrupt;
        }
        const rel: usize = @intCast(usize, cur - p.win_start);
        if (rel >= p.win_len) return error.Corrupt;
        var n: usize = dst.len - done;
        const avail = p.win_len - rel;
        if (n > avail) n = avail;
        if (n == 0) return error.Corrupt;
        mem_mod.copyU8(dst.ptr + done, p.win.ptr + rel, n);
        done += n;
    }
}

fn fillWindow(p: *Pack, off: u64) !void {
    if (off >= p.file_size) return error.Corrupt;
    var remaining = p.file_size - off;
    var want: usize = WINDOW_SIZE;
    if (remaining < @intCast(u64, WINDOW_SIZE)) want = @intCast(usize, remaining);
    if (want == 0) return error.Corrupt;
    if (off > 0x7FFFFFFFFFFFFFFF) return error.Corrupt;
    _ = file_mod.seek(&p.file, @intCast(i64, off), file_mod.SeekWhence.Set) catch return error.Corrupt;
    var got: usize = 0;
    while (got < want) {
        const r = file_mod.read(&p.file, p.win[got..want]) catch return error.Corrupt;
        if (r == 0) break;
        got += r;
    }
    p.win_start = off;
    p.win_len = got;
}

fn readByte(p: *Pack, off: u64) !u8 {
    var b: [1]u8 = undefined;
    try readAt(p, off, b[0..1]);
    return b[0];
}

pub fn typeFromKind(k: u8) !Kind {
    if (k == 1) return Kind.commit;
    if (k == 2) return Kind.tree;
    if (k == 3) return Kind.blob;
    if (k == 4) return Kind.tag;
    if (k == 6) return Kind.ofs_delta;
    if (k == 7) return Kind.ref_delta;
    return error.Corrupt;
}

fn readHeaderSize(p: *Pack, pos: *u64, first: u8) !u64 {
    var c: u8 = first;
    var size: u64 = @intCast(u64, c & 0x0F);
    var shift: usize = 4;
    while ((c & 0x80) != 0) {
        c = try readByte(p, pos.*);
        pos.* = try addU64(pos.*, 1);
        if (shift >= 64) return error.Corrupt;
        const bits: u64 = @intCast(u64, c & 0x7F);
        const sh: u64 = @intCast(u64, shift);
        if (bits > (MAX_U64 >> sh)) return error.Corrupt;
        const add = bits << sh;
        size = try addU64(size, add);
        shift += 7;
    }
    return size;
}

fn readOfsDistance(p: *Pack, pos: *u64) !u64 {
    var c = try readByte(p, pos.*);
    pos.* = try addU64(pos.*, 1);
    var dist: u64 = @intCast(u64, c & 0x7F);
    while ((c & 0x80) != 0) {
        if (dist > (MAX_U64 >> 7) - 1) return error.Corrupt;
        dist = (dist + 1) << 7;
        c = try readByte(p, pos.*);
        pos.* = try addU64(pos.*, 1);
        const bits: u64 = @intCast(u64, c & 0x7F);
        dist = try addU64(dist, bits);
    }
    return dist;
}

const Inflated = struct {
    data: []u8,
    used: usize,
    big: bool,
};

fn decompressEntry(arena: *arena_mod.Arena, p: *Pack, payload_off: u64, size: u64) !Inflated {
    if (size > MAX_U32) return error.Corrupt;
    const usize_size: usize = @intCast(usize, size);
    const out_raw = arena_mod.alloc(arena, usize_size) catch return error.OutOfMemory;
    const out: []u8 = out_raw[0..usize_size];

    if (payload_off > p.file_size) return error.Corrupt;
    const after_header = p.file_size - 20;
    if (payload_off > after_header) return error.Corrupt;
    const remaining: u64 = after_header - payload_off;

    var slack: u64 = size / 4;
    if (slack < 1024) slack = 1024;
    var cap64 = try addU64(size, slack);
    if (cap64 > remaining) cap64 = remaining;
    if (cap64 > MAX_U32) cap64 = MAX_U32;
    if (cap64 == 0) return error.Corrupt;
    const cap: usize = @intCast(usize, cap64);
    const in_raw = arena_mod.alloc(arena, cap) catch return error.OutOfMemory;
    try readAt(p, payload_off, in_raw[0..cap]);

    var used: usize = 0;
    const got = deflate.inflateZlib(in_raw[0..cap], out, &used) catch return error.Corrupt;
    if (@intCast(u64, got) != size) return error.Corrupt;
    if (used > cap) return error.Corrupt;
    const end = try addU64(payload_off, @intCast(u64, used));
    if (end > after_header) return error.Corrupt;
    return Inflated{ .data = out, .used = used, .big = false };
}

fn decompressEntryBig(arena: *arena_mod.Arena, p: *Pack, payload_off: u64, size: u64) !Inflated {
    if (size > MAX_U32) return error.Corrupt;
    const usize_size: usize = @intCast(usize, size);
    const out_raw = dynAllocFile(arena, usize_size) orelse return error.OutOfMemory;
    const out: []u8 = out_raw[0..usize_size];
    if (payload_off > p.file_size) {
        dynFree(out_raw);
        return error.Corrupt;
    }
    const after_header = p.file_size - 20;
    if (payload_off > after_header) {
        dynFree(out_raw);
        return error.Corrupt;
    }
    const remaining: u64 = after_header - payload_off;

    var slack: u64 = size / 4;
    if (slack < 1024) slack = 1024;
    var cap64 = try addU64(size, slack);
    if (cap64 > remaining) cap64 = remaining;
    if (cap64 > MAX_U32) cap64 = MAX_U32;
    if (cap64 == 0) {
        dynFree(out_raw);
        return error.Corrupt;
    }
    const cap: usize = @intCast(usize, cap64);
    const in_raw = dynAllocFile(arena, cap) orelse {
        dynFree(out_raw);
        return error.OutOfMemory;
    };
    readAt(p, payload_off, in_raw[0..cap]) catch {
        dynFree(in_raw);
        dynFree(out_raw);
        return error.Corrupt;
    };

    var used: usize = 0;
    const got = deflate.inflateZlib(in_raw[0..cap], out, &used) catch {
        dynFree(in_raw);
        dynFree(out_raw);
        return error.Corrupt;
    };
    dynFree(in_raw);
    if (@intCast(u64, got) != size) {
        dynFree(out_raw);
        return error.Corrupt;
    }
    if (used > cap) {
        dynFree(out_raw);
        return error.Corrupt;
    }
    const end = try addU64(payload_off, @intCast(u64, used));
    if (end > after_header) {
        dynFree(out_raw);
        return error.Corrupt;
    }
    return Inflated{ .data = out, .used = used, .big = true };
}

pub fn packOpen(arena: *arena_mod.Arena, pack_path: []const u8, idx: *Idx, out: *Pack) !void {
    const file = file_mod.open(arena, pack_path, file_mod.Mode.Read) catch return error.OpenFailed;
    out.file = file;
    const fsz = file_mod.size(&out.file) catch return error.OpenFailed;
    if (fsz < 12 + 20) return error.Corrupt;
    out.file_size = @intCast(u64, fsz);
    out.idx = idx.*;
    const win_raw = arena_mod.alloc(arena, WINDOW_SIZE) catch return error.OutOfMemory;
    out.win = win_raw[0..WINDOW_SIZE];
    out.win_start = 0;
    out.win_len = 0;
    out.count = 0;

    var hdr: [12]u8 = undefined;
    try readAt(out, 0, hdr[0..12]);
    if (hdr[0] != 'P' or hdr[1] != 'A' or hdr[2] != 'C' or hdr[3] != 'K') return error.Corrupt;
    if (be32(hdr[0..], 4) != 2) return error.Corrupt;
    out.count = be32(hdr[0..], 8);
    if (@intCast(usize, out.count) != out.idx.count) return error.Corrupt;

    // Streaming SHA-1 over everything except the 20-byte pack trailer.
    var h = crypto.sha1Init();
    var off: u64 = 0;
    const body_end = out.file_size - 20;
    var chunk: [4096]u8 = undefined;
    while (off < body_end) {
        var n: usize = 4096;
        const left = body_end - off;
        if (left < @intCast(u64, n)) n = @intCast(usize, left);
        try readAt(out, off, chunk[0..n]);
        crypto.sha1Update(&h, chunk[0..n]);
        off += @intCast(u64, n);
    }
    var trailer: ObjectId = undefined;
    crypto.sha1Final(&h, &trailer);
    var on_disk: [20]u8 = undefined;
    try readAt(out, body_end, on_disk[0..20]);
    var i: usize = 0;
    while (i < 20) : (i += 1) {
        if (trailer[i] != on_disk[i]) return error.Corrupt;
        if (on_disk[i] != out.idx.pack_id[i]) return error.Corrupt;
    }
}

// Open a pack without an idx.  Used only by idxSynthesize: entry parsing and
// the sliding window need file_size, not the idx lookup table.
pub fn packOpenRaw(arena: *arena_mod.Arena, pack_path: []const u8) !Pack {
    const file = file_mod.open(arena, pack_path, file_mod.Mode.Read) catch return error.OpenFailed;
    var p: Pack = undefined;
    p.file = file;
    const fsz = file_mod.size(&p.file) catch return error.OpenFailed;
    if (fsz < 12 + 20) return error.Corrupt;
    p.file_size = @intCast(u64, fsz);
    const win_raw = arena_mod.alloc(arena, WINDOW_SIZE) catch return error.OutOfMemory;
    p.win = win_raw[0..WINDOW_SIZE];
    p.win_start = 0;
    p.win_len = 0;
    p.count = 0;

    var hdr: [12]u8 = undefined;
    try readAt(&p, 0, hdr[0..12]);
    if (hdr[0] != 'P' or hdr[1] != 'A' or hdr[2] != 'C' or hdr[3] != 'K') return error.Corrupt;
    if (be32(hdr[0..], 4) != 2) return error.Corrupt;
    p.count = be32(hdr[0..], 8);

    var h = crypto.sha1Init();
    var off: u64 = 0;
    const body_end = p.file_size - 20;
    var chunk: [4096]u8 = undefined;
    while (off < body_end) {
        var n: usize = 4096;
        const left = body_end - off;
        if (left < @intCast(u64, n)) n = @intCast(usize, left);
        try readAt(&p, off, chunk[0..n]);
        crypto.sha1Update(&h, chunk[0..n]);
        off += @intCast(u64, n);
    }
    var trailer: ObjectId = undefined;
    crypto.sha1Final(&h, &trailer);
    var on_disk: [20]u8 = undefined;
    try readAt(&p, body_end, on_disk[0..20]);
    var i: usize = 0;
    while (i < 20) : (i += 1) {
        if (trailer[i] != on_disk[i]) return error.Corrupt;
    }
    return p;
}

const EntryHeader = struct {
    kind: Kind,
    size: u64,
    base_off: u64,
    base_id: ObjectId,
    payload_off: u64,
};

fn parseEntryHeader(p: *Pack, offset: u64) !EntryHeader {
    if (offset >= p.file_size) return error.Corrupt;
    var pos: u64 = offset;
    const first = try readByte(p, pos);
    pos = try addU64(pos, 1);
    const kind_u8: u8 = (first >> 4) & 0x07;
    const kind = try typeFromKind(kind_u8);
    const size = try readHeaderSize(p, &pos, first);

    var base_off: u64 = 0;
    var base_id: ObjectId = undefined;
    var bi: usize = 0;
    while (bi < 20) : (bi += 1) base_id[bi] = 0;

    if (kind == Kind.ofs_delta) {
        const dist = try readOfsDistance(p, &pos);
        if (dist == 0 or dist > offset) return error.Corrupt;
        base_off = offset - dist;
    } else if (kind == Kind.ref_delta) {
        var tmp: [20]u8 = undefined;
        try readAt(p, pos, tmp[0..20]);
        bi = 0;
        while (bi < 20) : (bi += 1) base_id[bi] = tmp[bi];
        pos = try addU64(pos, 20);
    }
    return EntryHeader{ .kind = kind, .size = size, .base_off = base_off, .base_id = base_id, .payload_off = pos };
}

pub fn readEntry(arena: *arena_mod.Arena, p: *Pack, offset: u64) !RawEntry {
    const h = try parseEntryHeader(p, offset);
    const got = try decompressEntry(arena, p, h.payload_off, h.size);
    var out: RawEntry = undefined;
    out.kind = h.kind;
    out.size = h.size;
    out.base_off = h.base_off;
    var bi: usize = 0;
    while (bi < 20) : (bi += 1) out.base_id[bi] = h.base_id[bi];
    out.payload = got.data;
    out.payload_off = h.payload_off;
    out.payload_len = got.used;
    out.big = got.big;
    return out;
}

pub fn readEntryBig(arena: *arena_mod.Arena, p: *Pack, offset: u64) !RawEntry {
    const h = try parseEntryHeader(p, offset);
    const got = try decompressEntryBig(arena, p, h.payload_off, h.size);
    var out: RawEntry = undefined;
    out.kind = h.kind;
    out.size = h.size;
    out.base_off = h.base_off;
    var bi: usize = 0;
    while (bi < 20) : (bi += 1) out.base_id[bi] = h.base_id[bi];
    out.payload = got.data;
    out.payload_off = h.payload_off;
    out.payload_len = got.used;
    out.big = got.big;
    return out;
}

pub fn readEntryMaybeBig(scratch: *arena_mod.Arena, p: *Pack, offset: u64) !RawEntry {
    // Only the actual large/overflow condition falls back to the mmap path.
    // Corruption and real allocation failures propagate unchanged, and the
    // size check is against this scratch (not the whole process) so a 27 MiB
    // object does not depend on the caller's arena having a contiguous half.
    const h = try parseEntryHeader(p, offset);
    const avail: usize = if (scratch.used >= scratch.capacity) 0 else scratch.capacity - scratch.used;
    // decompressEntry allocates the output (size) plus an input window of about
    // size + size/4. Require roughly four times the object size to remain so a
    // near-threshold object cannot consume the output then fail the input alloc.
    if (h.size > @intCast(u64, scratch.capacity / 4) or h.size > @intCast(u64, avail / 4)) {
        return readEntryBig(scratch, p, offset);
    }
    return readEntry(scratch, p, offset);
}

const pack_index = @import("pack_index.zig");

pub const PrefixInfo = pack_index.PrefixInfo;

pub fn idxClose(idx: *Idx) void {
    pack_index.idxClose(idx);
}

pub fn idxLoad(arena: *arena_mod.Arena, path: []const u8, out: *Idx) !void {
    return pack_index.idxLoad(arena, path, out);
}

pub fn idxFind(idx: *Idx, id: ObjectId) !?u64 {
    return pack_index.idxFind(idx, id);
}

pub fn idxSynthesize(arena: *arena_mod.Arena, pack_path: []const u8, idx_path: []const u8) !void {
    return pack_index.idxSynthesize(arena, pack_path, idx_path);
}

pub fn prefixFinalize(arena: *arena_mod.Arena, src_path: []const u8, dst_pack: []const u8, dst_idx: []const u8, out: *PrefixInfo) !void {
    return pack_index.prefixFinalize(arena, src_path, dst_pack, dst_idx, out);
}
