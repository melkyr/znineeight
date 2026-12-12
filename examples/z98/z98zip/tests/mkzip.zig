// mkzip.zig — deterministic fixture generator for tier_zip.sh.
//
// Builds five small archives under the directory given as argv[1] (or "."):
//   good.zip       stored.txt (method 0) + deflated.txt (method 8, embedded
//                  RFC 1951 stream)
//   traversal.zip  ok.txt + ../evil.txt   (dot-dot traversal)
//   absolute.zip   /abs.txt               (absolute path)
//   drive.zip      C:\evil.txt            (drive path)
//   crcbad.zip     bad.txt with a wrong declared CRC-32 (0xDEADBEEF)
//
// All CRCs except crcbad's are computed with std_crypto.crc32. The deflate
// stream is the fixed 27-byte RFC 1951 output for the 36-byte
// "deflated payload: hello hello hello\n" (the same vector the std_zip KAT
// uses). Native/headless; no host zip/compression tool is involved.
//
// GREEN: writes the five files and prints `mkzip ok`.

const std = @import("std");
const file_mod = @import("std_file.zig");
const crypto = @import("std_crypto.zig");

const DEFLATE_STREAM = [_]u8{
    0x4B, 0x49, 0x4D, 0xCB, 0x49, 0x2C, 0x49, 0x4D, 0x51, 0x28, 0x48, 0xAC, 0xCC, 0xC9, 0x4F, 0x4C,
    0xB1, 0x52, 0xC8, 0x48, 0xCD, 0xC9, 0xC9, 0x47, 0x26, 0xB9, 0x00,
};

const STORED_PAYLOAD = "stored payload\n";
const DEFLATED_PAYLOAD = "deflated payload: hello hello hello\n";

const MAX_OUT: usize = 8192;
var g_out: [MAX_OUT]u8 = undefined;

const EntrySpec = struct {
    name: []const u8,
    method: u16,
    crc: u32,
    comp: []const u8,
    usizev: u32,
};

fn put16(at: usize, v: u16) void {
    g_out[at] = @intCast(u8, v & 255);
    g_out[at + 1] = @intCast(u8, (v >> 8) & 255);
}

fn put32(at: usize, v: u32) void {
    g_out[at] = @intCast(u8, v & 255);
    g_out[at + 1] = @intCast(u8, (v >> 8) & 255);
    g_out[at + 2] = @intCast(u8, (v >> 16) & 255);
    g_out[at + 3] = @intCast(u8, (v >> 24) & 255);
}

fn buildArchive(entries: []const EntrySpec) usize {
    var at: usize = 0;
    var offsets: [8]u32 = undefined;
    var i: usize = 0;
    while (i < entries.len) : (i += 1) {
        const e = entries[i];
        offsets[i] = @intCast(u32, at);
        put32(at, 0x04034B50);
        put16(at + 4, 20);
        put16(at + 6, 0);
        put16(at + 8, e.method);
        put16(at + 10, 0);
        put16(at + 12, 0);
        put32(at + 14, e.crc);
        put32(at + 18, @intCast(u32, e.comp.len));
        put32(at + 22, e.usizev);
        put16(at + 26, @intCast(u16, e.name.len));
        put16(at + 28, 0);
        at += 30;
        var j: usize = 0;
        while (j < e.name.len) : (j += 1) { g_out[at + j] = e.name[j]; }
        at += e.name.len;
        j = 0;
        while (j < e.comp.len) : (j += 1) { g_out[at + j] = e.comp[j]; }
        at += e.comp.len;
    }
    const cd_start = at;
    i = 0;
    while (i < entries.len) : (i += 1) {
        const e = entries[i];
        put32(at, 0x02014B50);
        put16(at + 4, 20);
        put16(at + 6, 20);
        put16(at + 8, 0);
        put16(at + 10, e.method);
        put16(at + 12, 0);
        put16(at + 14, 0);
        put32(at + 16, e.crc);
        put32(at + 20, @intCast(u32, e.comp.len));
        put32(at + 24, e.usizev);
        put16(at + 28, @intCast(u16, e.name.len));
        put16(at + 30, 0);
        put16(at + 32, 0);
        put16(at + 34, 0);
        put16(at + 36, 0);
        put32(at + 38, 0);
        put32(at + 42, offsets[i]);
        at += 46;
        var j: usize = 0;
        while (j < e.name.len) : (j += 1) { g_out[at + j] = e.name[j]; }
        at += e.name.len;
    }
    const cd_size = at - cd_start;
    put32(at, 0x06054B50);
    put16(at + 4, 0);
    put16(at + 6, 0);
    put16(at + 8, @intCast(u16, entries.len));
    put16(at + 10, @intCast(u16, entries.len));
    put32(at + 12, @intCast(u32, cd_size));
    put32(at + 16, @intCast(u32, cd_start));
    put16(at + 20, 0);
    at += 22;
    return at;
}

fn join(dir: []const u8, name: []const u8, out: []u8) []const u8 {
    var at: usize = 0;
    var i: usize = 0;
    while (i < dir.len) : (i += 1) { out[at] = dir[i]; at += 1; }
    if (dir.len == 0 or dir[dir.len - 1] != '/') { out[at] = '/'; at += 1; }
    i = 0;
    while (i < name.len) : (i += 1) { out[at] = name[i]; at += 1; }
    return out[0..at];
}

fn writeArchive(outdir: []const u8, name: []const u8, entries: []const EntrySpec) void {
    const len = buildArchive(entries);
    var path: [512]u8 = undefined;
    const p = join(outdir, name, path[0..]);
    file_mod.writeAll(p, g_out[0..len]) catch @panic("mkzip write");
}

pub fn main(argc: i32, argv: [*][*]u8) void {
    std.os.initArgs(argc, argv);
    var outdir: []const u8 = ".";
    if (std.os.argc() > 1) outdir = std.os.argv(1);

    var good: [2]EntrySpec = undefined;
    good[0] = EntrySpec{ .name = "stored.txt", .method = 0, .crc = crypto.crc32(STORED_PAYLOAD), .comp = STORED_PAYLOAD, .usizev = 15 };
    good[1] = EntrySpec{ .name = "deflated.txt", .method = 8, .crc = crypto.crc32(DEFLATED_PAYLOAD), .comp = DEFLATE_STREAM[0..], .usizev = 36 };
    writeArchive(outdir, "good.zip", good[0..]);

    var traversal: [2]EntrySpec = undefined;
    traversal[0] = EntrySpec{ .name = "ok.txt", .method = 0, .crc = crypto.crc32("ok\n"), .comp = "ok\n", .usizev = 3 };
    traversal[1] = EntrySpec{ .name = "../evil.txt", .method = 0, .crc = crypto.crc32("evil\n"), .comp = "evil\n", .usizev = 5 };
    writeArchive(outdir, "traversal.zip", traversal[0..]);

    var absolute: [1]EntrySpec = undefined;
    absolute[0] = EntrySpec{ .name = "/abs.txt", .method = 0, .crc = crypto.crc32("abs\n"), .comp = "abs\n", .usizev = 4 };
    writeArchive(outdir, "absolute.zip", absolute[0..]);

    var drive: [1]EntrySpec = undefined;
    drive[0] = EntrySpec{ .name = "C:\\evil.txt", .method = 0, .crc = crypto.crc32("evil\n"), .comp = "evil\n", .usizev = 5 };
    writeArchive(outdir, "drive.zip", drive[0..]);

    var crcbad: [1]EntrySpec = undefined;
    crcbad[0] = EntrySpec{ .name = "bad.txt", .method = 0, .crc = 0xDEADBEEF, .comp = STORED_PAYLOAD, .usizev = 15 };
    writeArchive(outdir, "crcbad.zip", crcbad[0..]);

    std.io.write("mkzip ok\n");
}
