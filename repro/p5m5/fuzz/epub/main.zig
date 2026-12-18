// p5m5_fuzz epub — 10000-seed deterministic malformed/randomized EPUB fuzz
// under -fsafe (P5M5 S10 G4/R16). Locally authored LCG corpus: random bytes,
// PKZIP-prefixed junk, and mutations of a locally generated valid archive.
// Every EpubError is caught; pass = no trap/crash, exit 0.
const std = @import("std");
const epub = @import("std_epub.zig");
const file = @import("std_file.zig");
const zgen = @import("../../../mi_matrix/stdlib_epub_zipgen.zig");

var g_arch: [65536]u8 = undefined;
var g_arch_len: usize = 0;
var g_fuzz: [1024]u8 = undefined;
var g_open_buf: [131072]u8 = undefined;
var g_rng: u32 = 0xE9B0F022;
var g_seed_buf: [4096]u8 = undefined;
var g_seed_arena_buf: [16384]u8 = undefined;
var g_seed_len: usize = 0;

fn nextRand() u32 {
    g_rng = g_rng *% 1664525 +% 1013904223;
    return g_rng;
}

fn loadSeeds() void {
    var ar = std.arena.init(g_seed_arena_buf[0..]);
    const data = file.readAll(&ar, "repro/p5m5/fuzz/epub/seeds.list") catch return;
    var i: usize = 0;
    while (i < data.len and i < g_seed_buf.len) : (i += 1) g_seed_buf[i] = data[i];
    g_seed_len = i;
}

fn buildValid() void {
    var container: []const u8 = "<container version=\"1.0\" xmlns=\"urn:oasis:names:tc:opendocument:xmlns:container\"><rootfiles><rootfile full-path=\"OEBPS/content.opf\" media-type=\"application/oebps-package+xml\"/></rootfiles></container>";
    var opf: []const u8 = "<package xmlns=\"http://www.idpf.org/2007/opf\" xmlns:dc=\"http://purl.org/dc/elements/1.1/\" version=\"3.0\"><metadata><dc:title>T</dc:title><dc:creator>A</dc:creator></metadata><manifest><item id=\"c0\" href=\"Text/ch.xhtml\" media-type=\"application/xhtml+xml\"/></manifest><spine><itemref idref=\"c0\"/></spine></package>";
    var ch: []const u8 = "<html xmlns=\"http://www.w3.org/1999/xhtml\"><body><h1>Chapter</h1><p>Body</p></body></html>";
    var specs: [4]zgen.Entry = undefined;
    specs[0] = .{ .name = "META-INF/container.xml", .data = container, .method = 0 };
    specs[1] = .{ .name = "OEBPS/content.opf", .data = opf, .method = 0 };
    specs[2] = .{ .name = "OEBPS/Text/ch.xhtml", .data = ch, .method = 8 };
    specs[3] = .{ .name = "mimetype", .data = "application/epub+zip", .method = 0 };
    g_arch_len = zgen.build(g_arch[0..], specs[0..4]);
}

fn tryOpen(data: []const u8) void {
    var ar = std.arena.init(g_open_buf[0..]);
    const book = epub.open(&ar, data) catch return;
    const raw = epub.extractChapterRaw(&ar, data, book, 0) catch return;
    _ = epub.parseChapterDoc(&ar, raw) catch return;
}

fn buildCase(case_id: u32) []const u8 {
    var len: usize = 0;
    const mode = nextRand() % 5;
    if (mode == 4 and g_seed_len > 0) {
        const start: usize = @intCast(usize, nextRand() % @intCast(u32, g_seed_len));
        var n: usize = @intCast(usize, nextRand() % 200 + 1);
        var i: usize = 0;
        while (i < n and start + i < g_seed_len and len < g_fuzz.len) : (i += 1) {
            g_fuzz[len] = g_seed_buf[start + i];
            len += 1;
        }
        return g_fuzz[0..len];
    }
    if (mode == 0) {
        const n: usize = @intCast(usize, nextRand() % 240);
        var i: usize = 0;
        while (i < n) : (i += 1) {
            g_fuzz[len] = @intCast(u8, nextRand() & 255);
            len += 1;
        }
        return g_fuzz[0..len];
    }
    if (mode == 1) {
        var n: usize = g_arch_len;
        if (n > g_fuzz.len) n = g_fuzz.len;
        var i: usize = 0;
        while (i < n) : (i += 1) g_fuzz[i] = g_arch[i];
        len = n;
        const muts: u32 = nextRand() % 6 + 1;
        var m: u32 = 0;
        while (m < muts and len > 0) : (m += 1) {
            const p: usize = @intCast(usize, nextRand() % @intCast(u32, len));
            g_fuzz[p] = @intCast(u8, nextRand() & 255);
        }
        return g_fuzz[0..len];
    }
    if (mode == 2) {
        g_fuzz[0] = 0x50;
        g_fuzz[1] = 0x4B;
        g_fuzz[2] = 0x03;
        g_fuzz[3] = 0x04;
        len = 4;
        const extra: usize = @intCast(usize, nextRand() % 180);
        var i: usize = 0;
        while (i < extra and len < g_fuzz.len) : (i += 1) {
            g_fuzz[len] = @intCast(u8, nextRand() & 255);
            len += 1;
        }
        return g_fuzz[0..len];
    }
    // mode 3: truncated/rotated valid archive.
    const rot: usize = @intCast(usize, nextRand() % @intCast(u32, g_arch_len));
    var n: usize = g_arch_len - rot;
    if (n > g_fuzz.len) n = g_fuzz.len;
    var i: usize = 0;
    while (i < n) : (i += 1) g_fuzz[i] = g_arch[rot + i];
    len = n;
    const trunc: usize = @intCast(usize, nextRand() % 5);
    if (len > trunc) len -= trunc;
    return g_fuzz[0..len];
}

pub fn main() void {
    loadSeeds();
    buildValid();
    var case_id: u32 = 0;
    while (case_id < 10000) : (case_id += 1) {
        const src = buildCase(case_id);
        tryOpen(src);
    }
    std.io.write("FUZZ epub seeds=10000 ok\n");
}
