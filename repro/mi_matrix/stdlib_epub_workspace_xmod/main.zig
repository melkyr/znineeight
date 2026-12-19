// stdlib_epub_workspace_xmod — STDLIB std_epub worst-case workspace/index fixture.
//
// Locally authored deterministic generated archives. Covers transient/reused
// open scratch on a worst-case valid EPUB (container/OPF/nav each at the 2 MiB
// extraction cap, compressed under the archive cap), bounded retained metadata
// in an A5-sized single arena, additive openScratch/openIndexed and
// extractChapterRawIndexed listing/chapter-index reuse, and a 1,000-chapter
// repeated-extraction benchmark that allocates only the chapter per call.
// Expected stdout: `epub workspace ok\n`, rc 0.
const std = @import("std");
const arena_mod = @import("std_arena.zig");
const time = @import("std_time.zig");
const epub = @import("std_epub.zig");
const zgen = @import("../stdlib_epub_zipgen.zig");

const A5_OPEN_ARENA: usize = 2944 * 1024 - 512 * 1024;

var g_fail: u32 = 0;

fn ck(cond: bool, what: []const u8) void {
    if (!cond) {
        g_fail += 1;
        @panic(what);
    }
}

fn eq(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (a[i] != b[i]) return false;
    }
    return true;
}

fn must(p: ?[*]u8, what: []const u8) [*]u8 {
    if (p) |q| return q;
    @panic(what);
}

fn putStr(buf: []u8, at: *usize, s: []const u8) void {
    var i: usize = 0;
    while (i < s.len) : (i += 1) {
        buf[at.*] = s[i];
        at.* += 1;
    }
}

fn putNum(buf: []u8, at: *usize, v: usize) void {
    var tmp: [16]u8 = undefined;
    var n: usize = 0;
    var x = v;
    if (x == 0) {
        buf[at.*] = '0';
        at.* += 1;
        return;
    }
    while (x > 0) : (x = x / 10) {
        tmp[n] = @intCast(u8, '0' + (x % 10));
        n += 1;
    }
    while (n > 0) {
        n -= 1;
        buf[at.*] = tmp[n];
        at.* += 1;
    }
}

fn makeFixed(buf: []u8, prefix: []const u8, suffix: []const u8) void {
    var n: usize = 0;
    putStr(buf, &n, prefix);
    const end: usize = buf.len - suffix.len;
    while (n < end) : (n += 1) buf[n] = ' ';
    var i: usize = 0;
    while (i < suffix.len) : (i += 1) {
        buf[end + i] = suffix[i];
    }
}

const container_prefix = "<container version=\"1.0\" xmlns=\"urn:oasis:names:tc:opendocument:xmlns:container\"><rootfiles><rootfile full-path=\"OEBPS/content.opf\" media-type=\"application/oebps-package+xml\"/></rootfiles>";
const container_suffix = "</container>";
const container_doc = "<container version=\"1.0\" xmlns=\"urn:oasis:names:tc:opendocument:xmlns:container\"><rootfiles><rootfile full-path=\"OEBPS/content.opf\" media-type=\"application/oebps-package+xml\"/></rootfiles></container>";
const opf_prefix = "<package xmlns=\"http://www.idpf.org/2007/opf\" xmlns:dc=\"http://purl.org/dc/elements/1.1/\" version=\"3.0\"><metadata><dc:title>Worst Case</dc:title><dc:creator>Cap Author</dc:creator></metadata><manifest><item id=\"c0\" href=\"Text/ch.xhtml\" media-type=\"application/xhtml+xml\"/><item id=\"nav\" href=\"nav.xhtml\" media-type=\"application/xhtml+xml\" properties=\"nav\"/></manifest><spine><itemref idref=\"c0\"/></spine>";
const opf_suffix = "</package>";
const nav_prefix = "<html xmlns=\"http://www.w3.org/1999/xhtml\" xmlns:epub=\"http://www.idpf.org/2007/ops\"><body><nav epub:type=\"toc\"><ol><li><a href=\"Text/ch.xhtml\">Start</a></li></ol></nav>";
const nav_suffix = "</body></html>";
const ch_worst = "<html xmlns=\"http://www.w3.org/1999/xhtml\"><body><p>Worst chapter</p></body></html>";

fn testWorstCase(gpa: *std.gpa.Gpa, arch: []u8, scratch_buf: []u8, out_buf: []u8, out2_buf: []u8, open_buf: []u8, ext_buf: []u8) void {
    const cap = epub.EPUB_ARCHIVE_MAX;
    const frame = must(std.gpa.gpaAlloc(gpa, cap * 3 + 64, 8), "worst xml alloc");
    const align_pad: usize = (8 - (@ptrToInt(frame) % 8)) % 8;
    const cbuf = frame[align_pad .. align_pad + cap];
    const obuf = frame[align_pad + cap .. align_pad + cap * 2];
    const nbuf = frame[align_pad + cap * 2 .. align_pad + cap * 3];
    makeFixed(cbuf, container_prefix, container_suffix);
    makeFixed(obuf, opf_prefix, opf_suffix);
    makeFixed(nbuf, nav_prefix, nav_suffix);

    var specs: [5]zgen.Entry = undefined;
    specs[0] = .{ .name = "mimetype", .data = "application/epub+zip", .method = 0 };
    specs[1] = .{ .name = "META-INF/container.xml", .data = cbuf, .method = 9 };
    specs[2] = .{ .name = "OEBPS/content.opf", .data = obuf, .method = 9 };
    specs[3] = .{ .name = "OEBPS/nav.xhtml", .data = nbuf, .method = 9 };
    specs[4] = .{ .name = "OEBPS/Text/ch.xhtml", .data = ch_worst, .method = 8 };
    const alen = zgen.build(arch, specs[0..5]);
    ck(alen > 0 and alen <= cap, "worst archive under archive cap");
    ck(alen < 131072, "worst archive compressed small");
    const archive = arch[0..alen];

    // Legacy single-arena open must fit the A5 open sub-arena: the 2 MiB XML
    // extraction buffer is transient (tail scratch), not cumulative retention.
    var ar = arena_mod.init(open_buf[0..]);
    const book = epub.open(&ar, archive) catch {
        @panic("worst-case open failed in A5 open arena");
    };
    ck(eq(book.title, "Worst Case"), "worst title");
    ck(eq(book.author, "Cap Author"), "worst author");
    ck(book.chapters.len == 2, "worst manifest count");
    ck(book.spine_order.len == 1, "worst spine count");
    ck(book.toc.len == 1 and eq(book.toc[0].title, "Start"), "worst toc");
    ck(ar.used < 65536, "old open retained metadata bounded");
    ck(ar.capacity == A5_OPEN_ARENA, "old open restores arena capacity");

    var ex = arena_mod.init(ext_buf[0..]);
    const raw = epub.extractChapterRaw(&ex, archive, book, 0) catch {
        @panic("worst legacy extract");
    };
    ck(eq(raw, ch_worst), "worst legacy chapter exact");

    // Explicit caller scratch + validated listing/index handle.
    var out2 = arena_mod.init(out2_buf);
    var scratch = arena_mod.init(scratch_buf);
    const opened = epub.openIndexed(&out2, &scratch, archive) catch {
        @panic("worst indexed open");
    };
    ck(eq(opened.book.title, "Worst Case"), "indexed title");
    ck(opened.book.toc.len == 1, "indexed toc");
    ck(opened.entries.len == 5, "indexed entry count");
    ck(opened.chapter_entries.len == 1, "indexed chapter entry count");
    ck(opened.chapter_entries[0] != epub.NO_ENTRY, "indexed chapter entry mapped");
    ck(out2.used < 65536, "indexed retained metadata bounded");
    ck(scratch.used <= cap, "indexed scratch bounded to one resource");

    arena_mod.reset(&ex);
    const raw2 = epub.extractChapterRawIndexed(&ex, archive, &opened, 0) catch {
        @panic("worst indexed extract");
    };
    ck(eq(raw2, ch_worst), "worst indexed chapter exact");
    ck(ex.used == raw2.len, "indexed extract allocates chapter only");

    // Convenience scratch-only open preserving the existing EpubBook shape.
    arena_mod.reset(&out2);
    arena_mod.reset(&scratch);
    const book2 = epub.openScratch(&out2, &scratch, archive) catch {
        @panic("worst openScratch");
    };
    ck(eq(book2.title, "Worst Case") and book2.toc.len == 1, "openScratch book");
    ck(out2.used < 65536, "openScratch retained metadata bounded");
    ck(scratch.used <= cap, "openScratch scratch bounded to one resource");
    ck(out2.capacity == 65536 and scratch.capacity == cap, "scratch arenas capacities unchanged");

    // Error path while tail scratch is active restores arena capacity.
    const opf_bad_nav = "<package xmlns=\"http://www.idpf.org/2007/opf\" version=\"3.0\"><metadata><dc:title>Bad Nav</dc:title></metadata><manifest><item id=\"c0\" href=\"Text/ch.xhtml\" media-type=\"application/xhtml+xml\"/><item id=\"nav\" href=\"nav.xhtml\" media-type=\"application/xhtml+xml\" properties=\"nav\"/></manifest><spine><itemref idref=\"c0\"/></spine></package>";
    var bad_specs: [4]zgen.Entry = undefined;
    bad_specs[0] = .{ .name = "META-INF/container.xml", .data = container_doc, .method = 0 };
    bad_specs[1] = .{ .name = "OEBPS/content.opf", .data = opf_bad_nav, .method = 0 };
    bad_specs[2] = .{ .name = "OEBPS/nav.xhtml", .data = "<html", .method = 0 };
    bad_specs[3] = .{ .name = "OEBPS/Text/ch.xhtml", .data = ch_worst, .method = 0 };
    const bad_len = zgen.build(arch, bad_specs[0..4]);
    arena_mod.reset(&ar);
    var err_ok = false;
    epub.open(&ar, arch[0..bad_len]) catch |e| {
        if (e == error.BadManifest) err_ok = true;
    };
    ck(err_ok, "malformed nav returns BadManifest");
    ck(ar.capacity == A5_OPEN_ARENA, "error path restores arena capacity");
}

const BENCH_COUNT: usize = 1000;
const ch_bench = "<p>Many chapter</p>";

var g_names: [BENCH_COUNT][24]u8 = undefined;
var g_name_lens: [BENCH_COUNT]usize = undefined;

fn makeBenchNames() void {
    var i: usize = 0;
    while (i < BENCH_COUNT) : (i += 1) {
        var at: usize = 0;
        putStr(g_names[i][0..], &at, "Text/ch");
        putNum(g_names[i][0..], &at, i);
        putStr(g_names[i][0..], &at, ".xhtml");
        g_name_lens[i] = at;
    }
}

fn buildBenchOpf(buf: []u8) usize {
    var at: usize = 0;
    putStr(buf, &at, "<package xmlns=\"http://www.idpf.org/2007/opf\" xmlns:dc=\"http://purl.org/dc/elements/1.1/\" version=\"3.0\"><metadata><dc:title>Many</dc:title></metadata><manifest>");
    var i: usize = 0;
    while (i < BENCH_COUNT) : (i += 1) {
        putStr(buf, &at, "<item id=\"c");
        putNum(buf, &at, i);
        putStr(buf, &at, "\" href=\"Text/ch");
        putNum(buf, &at, i);
        putStr(buf, &at, ".xhtml\" media-type=\"application/xhtml+xml\"/>");
    }
    putStr(buf, &at, "</manifest><spine>");
    i = 0;
    while (i < BENCH_COUNT) : (i += 1) {
        putStr(buf, &at, "<itemref idref=\"c");
        putNum(buf, &at, i);
        putStr(buf, &at, "\"/>");
    }
    putStr(buf, &at, "</spine></package>");
    return at;
}

fn testRepeatedExtraction(gpa: *std.gpa.Gpa, bench_arch: []u8, opf_buf: []u8, out_buf: []u8, scratch_buf: []u8, ext_buf: []u8) void {
    makeBenchNames();
    const oplen = buildBenchOpf(opf_buf);
    var specs: [BENCH_COUNT + 2]zgen.Entry = undefined;
    var sn: usize = 0;
    specs[sn] = .{ .name = "META-INF/container.xml", .data = container_doc, .method = 0 };
    sn += 1;
    specs[sn] = .{ .name = "OEBPS/content.opf", .data = opf_buf[0..oplen], .method = 0 };
    sn += 1;
    // Prefix archive chapter paths with the OPF directory.
    var path_names: [BENCH_COUNT][30]u8 = undefined;
    var path_lens: [BENCH_COUNT]usize = undefined;
    var i: usize = 0;
    while (i < BENCH_COUNT) : (i += 1) {
        var at: usize = 0;
        putStr(path_names[i][0..], &at, "OEBPS/Text/ch");
        putNum(path_names[i][0..], &at, i);
        putStr(path_names[i][0..], &at, ".xhtml");
        path_lens[i] = at;
        specs[i + 2] = .{ .name = path_names[i][0..path_lens[i]], .data = ch_bench, .method = 8 };
        sn += 1;
    }
    const alen = zgen.build(bench_arch, specs[0..sn]);
    ck(alen > 0 and alen <= epub.EPUB_ARCHIVE_MAX, "bench archive under cap");
    const archive = bench_arch[0..alen];

    var out_ar = arena_mod.init(out_buf);
    var scratch = arena_mod.init(scratch_buf);
    const opened = epub.openIndexed(&out_ar, &scratch, archive) catch {
        @panic("bench indexed open");
    };
    ck(opened.book.title.len == 4 and eq(opened.book.title, "Many"), "bench title");
    ck(opened.book.chapters.len == BENCH_COUNT, "bench manifest count");
    ck(opened.book.spine_order.len == BENCH_COUNT, "bench spine count");
    ck(opened.entries.len == BENCH_COUNT + 2, "bench entry count");
    ck(opened.chapter_entries.len == BENCH_COUNT, "bench chapter map count");
    ck(opened.chapter_entries[0] != epub.NO_ENTRY and opened.chapter_entries[BENCH_COUNT - 1] != epub.NO_ENTRY, "bench chapter map bounds");

    var ex_ar = arena_mod.init(ext_buf[0..]);
    var max_used: usize = 0;
    const t0 = time.highRes();
    var ci: u32 = 0;
    while (ci < @intCast(u32, BENCH_COUNT)) : (ci += 1) {
        arena_mod.reset(&ex_ar);
        const raw = epub.extractChapterRawIndexed(&ex_ar, archive, &opened, ci) catch {
            @panic("bench indexed extract");
        };
        ck(raw.len == ch_bench.len and eq(raw, ch_bench), "bench chapter exact");
        if (ex_ar.used > max_used) max_used = ex_ar.used;
    }
    const t1 = time.highRes();
    const freq = time.highResFreq();
    if (freq == 0) @panic("bench freq");
    ck(max_used == ch_bench.len, "bench chapter-only per-call allocation");
    if (t1 >= t0) {
        const elapsed = t1 - t0;
        ck(elapsed * 1000 <= 3000 * freq, "bench 1000 indexed extractions <3s");
    }
}

pub fn main() void {
    var cfg = std.gpa.gpaConfigTarget64();
    var gpa = std.gpa.gpaInit(cfg) catch @panic("workspace gpa init");

    const arch_ptr = must(std.gpa.gpaAlloc(&gpa, 131072, 8), "arch alloc");
    const scratch_ptr = must(std.gpa.gpaAlloc(&gpa, epub.EPUB_ARCHIVE_MAX, 8), "scratch alloc");
    const out_ptr = must(std.gpa.gpaAlloc(&gpa, 65536, 8), "out alloc");
    const out2_ptr = must(std.gpa.gpaAlloc(&gpa, 65536, 8), "out2 alloc");
    const open_ptr = must(std.gpa.gpaAlloc(&gpa, A5_OPEN_ARENA, 8), "open alloc");
    const ext_ptr = must(std.gpa.gpaAlloc(&gpa, 8192, 8), "ext alloc");
    testWorstCase(&gpa, arch_ptr[0..131072], scratch_ptr[0..epub.EPUB_ARCHIVE_MAX],
        out_ptr[0..65536], out2_ptr[0..65536], open_ptr[0..A5_OPEN_ARENA], ext_ptr[0..8192]);

    const bench_arch_ptr = must(std.gpa.gpaAlloc(&gpa, 524288, 8), "bench arch alloc");
    const opf_ptr = must(std.gpa.gpaAlloc(&gpa, 262144, 8), "bench opf alloc");
    const bench_out_ptr = must(std.gpa.gpaAlloc(&gpa, 524288, 8), "bench out alloc");
    const bench_scratch_ptr = must(std.gpa.gpaAlloc(&gpa, 262144, 8), "bench scratch alloc");
    testRepeatedExtraction(&gpa, bench_arch_ptr[0..524288], opf_ptr[0..262144],
        bench_out_ptr[0..524288], bench_scratch_ptr[0..262144], ext_ptr[0..8192]);

    if (g_fail == 0) {
        std.io.write("epub workspace ok\n");
    } else {
        std.io.write("epub workspace FAIL\n");
    }
}
