// p5m5_perf apps — production-sized app-core perf/memory gate (G4/R16, PE1-015).
//
// Measures the production app-core workloads at tier sizes:
//   z98dav  : production ui.State + 1000-entry PROPFIND in 512 KiB work arena
//   z98feed : production reader ui.State + 2 MiB GPA work arena, 100-item RSS
//             parse and 50 KiB HTML -> flow layout/paginate
//   z98epub : production library import with 2944 KiB GPA work arena on the
//             cap-sized and metadata-heavy fixtures (A5 <5 MiB import budget)
// Metrics mirror the production tiers: state + arena used (dav), static state
// + GPA live (feed), and GPA archive+workspace high-water (epub). Runtime apps
// stay <3 MiB; the EPUB import exception follows the A5 <5 MiB operator budget.
const std = @import("std");
const arena_mod = @import("std_arena.zig");
const file_mod = @import("std_file.zig");
const dav = @import("std_dav.zig");
const http = @import("std_http.zig");
const rss = @import("std_rss.zig");
const html = @import("std_html.zig");
const flow = @import("std_flow.zig");
const std_epub = @import("std_epub.zig");
const dav_ui = @import("../../../../examples/z98/z98dav/ui.zig");
const feed_ui = @import("../../../../examples/z98/z98feed/ui.zig");
const library = @import("../../../../examples/z98/z98epub/library.zig");

@cInclude("<sys/stat.h>");
extern "c" fn mkdir(path: [*]const u8, mode: u32) i32;
extern "c" fn rmdir(path: [*]const u8) i32;

const APP_LIMIT: u64 = 3145728;
const EPUB_IMPORT_LIMIT: u64 = 5242880;
const DAV_WORK_BYTES: usize = 512 * 1024;
const FEED_WORK_BYTES: usize = 2 * 1024 * 1024;
const EPUB_BASE: []const u8 = "/tmp/p5m5_perf_apps_epub";

const Hop = struct {
    resp: []const u8,
    pos: usize,
    req: [1024]u8,
    req_len: usize,
    closes: u32,
};

var g_empty: [1]u8 = undefined;
var g_factory: http.TransportFactory = undefined;
var g_hop: Hop = undefined;
var g_count: usize = 0;
var g_resp: [400000]u8 = undefined;
var g_resp_len: usize = 0;
var g_dav_arena: [DAV_WORK_BYTES]u8 = undefined;
var g_feed_doc: [65536]u8 = undefined;
var g_feed_html: [65536]u8 = undefined;
var g_clean_buf: [65536]u8 = undefined;

fn writeUnsigned(v: u64) void {
    if (v == 0) {
        std.io.writeByte('0');
        return;
    }
    var buf: [20]u8 = undefined;
    var n: usize = 0;
    var x = v;
    while (x > 0) {
        buf[n] = '0' + @intCast(u8, x % 10);
        n += 1;
        x = x / 10;
    }
    while (n > 0) {
        n -= 1;
        std.io.writeByte(buf[n]);
    }
}

fn hopRead(state: *void, buf: []u8) !usize {
    var h: *Hop = @ptrCast(*Hop, state);
    if (h.pos >= h.resp.len) return 0;
    if (buf.len == 0) return 0;
    var n: usize = 4096;
    const remain = h.resp.len - h.pos;
    if (n > remain) n = remain;
    if (n > buf.len) n = buf.len;
    var i: usize = 0;
    while (i < n) : (i += 1) buf[i] = h.resp[h.pos + i];
    h.pos += n;
    return n;
}

fn hopWrite(state: *void, data: []const u8) !usize {
    var h: *Hop = @ptrCast(*Hop, state);
    var i: usize = 0;
    while (i < data.len and h.req_len < h.req.len) : (i += 1) {
        h.req[h.req_len] = data[i];
        h.req_len += 1;
    }
    return data.len;
}

fn hopClose(state: *void, force: bool) http.CloseStatus {
    _ = force;
    var h: *Hop = @ptrCast(*Hop, state);
    h.closes += 1;
    return http.CloseStatus.closed;
}

fn hopOpen(state: *void, url: []const u8) http.HttpError!http.HttpTransport {
    _ = state;
    _ = url;
    return http.HttpTransport{
        .state = @ptrCast(*void, &g_hop),
        .read_fn = hopRead,
        .write_fn = hopWrite,
        .close_fn = hopClose,
    };
}

fn countEmit(state: *void, e: *const dav.Entry) dav.DavError!void {
    _ = state;
    _ = e;
    g_count += 1;
    return;
}

fn respPut(s: []const u8) void {
    var i: usize = 0;
    while (i < s.len) : (i += 1) {
        g_resp[g_resp_len] = s[i];
        g_resp_len += 1;
    }
}

fn measureDav() usize {
    g_resp_len = 0;
    respPut("HTTP/1.1 207 Multi-Status\r\n\r\n");
    respPut("<D:multistatus xmlns:D=\"DAV:\">");
    var i: usize = 0;
    while (i < 1000) : (i += 1) {
        respPut("<D:response><D:href>/dav/f.txt</D:href><D:propstat><D:prop><D:getcontentlength>1</D:getcontentlength></D:prop><D:status>HTTP/1.1 200 OK</D:status></D:propstat></D:response>");
    }
    respPut("</D:multistatus>");
    var ar = arena_mod.init(g_dav_arena[0..]);
    g_hop = Hop{ .resp = g_resp[0..g_resp_len], .pos = 0, .req = undefined, .req_len = 0, .closes = 0 };
    g_factory = http.TransportFactory{ .state = @ptrCast(*void, &g_empty), .open_fn = hopOpen };
    var c = dav.clientInit(&ar, "http://example.com/dav/", "Bearer tok", &g_factory) catch @panic("dav client");
    var sink = dav.EntrySink{ .ctx = @ptrCast(*void, &g_empty), .emit_fn = countEmit };
    g_count = 0;
    dav.propfindDepth1(&c, "", &sink) catch @panic("dav propfind");
    if (g_count != 1000) @panic("dav count");
    return @sizeOf(dav_ui.State) + ar.used;
}

fn buildFeedDoc() usize {
    const pre: []const u8 = "<rss version=\"2.0\"><channel><title>Perf</title><link>https://e/</link><description>d</description>";
    const items: []const u8 = "<item><title>Item</title><link>https://e/x</link><guid>g</guid><description>&lt;p&gt;body text here&lt;/p&gt;</description></item>";
    const post: []const u8 = "</channel></rss>";
    var doc_n: usize = 0;
    var k: usize = 0;
    while (k < pre.len) : (k += 1) {
        g_feed_doc[doc_n] = pre[k];
        doc_n += 1;
    }
    var j: usize = 0;
    while (j < 100) : (j += 1) {
        k = 0;
        while (k < items.len) : (k += 1) {
            g_feed_doc[doc_n] = items[k];
            doc_n += 1;
        }
    }
    k = 0;
    while (k < post.len) : (k += 1) {
        g_feed_doc[doc_n] = post[k];
        doc_n += 1;
    }
    return doc_n;
}

fn buildFeedHtml() usize {
    const para: []const u8 = "<p>The quick brown fox jumps over the lazy dog while the reader lays out a production-sized article preview.</p>";
    var n: usize = 0;
    var i: usize = 0;
    while (i < 380) : (i += 1) {
        var k: usize = 0;
        while (k < para.len) : (k += 1) {
            g_feed_html[n] = para[k];
            n += 1;
        }
    }
    return n;
}

fn measureFeed(gpa: *std.gpa.Gpa) usize {
    const doc_n = buildFeedDoc();
    const html_n = buildFeedHtml();
    const work_ptr = std.gpa.gpaAlloc(gpa, FEED_WORK_BYTES, 8) orelse @panic("feed work alloc");
    var ar = arena_mod.init(work_ptr[0..FEED_WORK_BYTES]);
    const feed = rss.parse(&ar, g_feed_doc[0..doc_n]) catch @panic("rss parse");
    if (feed.items.len != 100) @panic("rss count");
    const hdoc = html.parse(&ar, g_feed_html[0..html_n]) catch @panic("html parse");
    const lines = flow.layout(hdoc, 60, &ar) catch @panic("flow layout");
    const pages = flow.paginate(lines, 20, &ar) catch @panic("flow paginate");
    if (pages.len == 0) @panic("feed pages");
    const stats = std.gpa.gpaStats(gpa);
    const live: usize = stats.small_bytes + stats.medium_bytes + stats.large_bytes;
    const peak = @sizeOf(feed_ui.State) + live;
    _ = std.gpa.gpaFree(gpa, work_ptr);
    return peak;
}

fn cstr(s: []const u8, out: []u8) bool {
    if (s.len >= out.len) return false;
    var i: usize = 0;
    while (i < s.len) : (i += 1) out[i] = s[i];
    out[s.len] = 0;
    return true;
}

fn eq(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (a[i] != b[i]) return false;
    }
    return true;
}

fn joinPath(dir: []const u8, name: []const u8, out: []u8) ?[]const u8 {
    var sep = false;
    if (dir.len > 0) {
        const last = dir[dir.len - 1];
        if (last != '/' and last != '\\') sep = true;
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
        out[at] = '/';
        at += 1;
    }
    i = 0;
    while (i < name.len) : (i += 1) {
        out[at] = name[i];
        at += 1;
    }
    return out[0..need];
}

fn makeDir(path: []const u8) bool {
    if (file_mod.exists(path)) return true;
    var b: [512]u8 = undefined;
    if (!cstr(path, b[0..])) return false;
    if (mkdir(@ptrCast([*]const u8, &b[0]), @intCast(u32, 493)) != 0) return file_mod.exists(path);
    return true;
}

fn removeDirRaw(path: []const u8) void {
    if (!file_mod.exists(path)) return;
    var b: [512]u8 = undefined;
    if (!cstr(path, b[0..])) return;
    _ = rmdir(@ptrCast([*]const u8, &b[0]));
}

fn rmTree(arena: *arena_mod.Arena, dir: []const u8) void {
    if (!file_mod.exists(dir)) return;
    var d = file_mod.openDir(arena, dir) catch {
        file_mod.remove(dir) catch {};
        return;
    };
    while (file_mod.readDir(arena, &d) catch null) |e| {
        if (eq(e.name, ".") or eq(e.name, "..")) continue;
        var pbuf: [1024]u8 = undefined;
        const p = joinPath(dir, e.name, pbuf[0..]) orelse continue;
        if (e.is_dir) {
            rmTree(arena, p);
        } else {
            file_mod.remove(p) catch {};
        }
    }
    file_mod.closeDir(&d);
    removeDirRaw(dir);
}

fn readFixture(gpa: *std.gpa.Gpa, path: []const u8) []u8 {
    var tiny: [1]u8 = undefined;
    var ta = arena_mod.init(tiny[0..]);
    var f = file_mod.open(&ta, path, file_mod.Mode.Read) catch @panic("epub fixture open");
    const sz = file_mod.size(&f) catch {
        file_mod.close(&f);
        @panic("epub fixture size");
    };
    file_mod.close(&f);
    if (sz < 0 or sz > @intCast(i64, std_epub.EPUB_ARCHIVE_MAX)) @panic("epub fixture cap");
    const n: usize = @intCast(usize, sz);
    const p = std.gpa.gpaAlloc(gpa, n, 8) orelse @panic("epub archive alloc");
    var ar = arena_mod.init(p[0..n]);
    const got = file_mod.readAll(&ar, path) catch @panic("epub fixture read");
    if (got.len != n) @panic("epub fixture short read");
    return p[0..n];
}

fn runImportPeak(gpa: *std.gpa.Gpa, clean: *arena_mod.Arena, fixture_path: []const u8) usize {
    arena_mod.reset(clean);
    rmTree(clean, EPUB_BASE);
    if (!makeDir(EPUB_BASE)) @panic("epub base mkdir");
    const arch = readFixture(gpa, fixture_path);
    const work_ptr = std.gpa.gpaAlloc(gpa, library.WORK_ARENA_BYTES, 8) orelse @panic("epub work alloc");
    var work = arena_mod.init(work_ptr[0..library.WORK_ARENA_BYTES]);
    const res = library.importBytes(&work, EPUB_BASE, arch) catch @panic("epub import");
    const stats = std.gpa.gpaStats(gpa);
    const live: usize = stats.small_bytes + stats.medium_bytes + stats.large_bytes;
    arena_mod.reset(&work);
    library.remove(&work, EPUB_BASE, res.slot) catch @panic("epub cleanup remove");
    _ = std.gpa.gpaFree(gpa, work_ptr);
    _ = std.gpa.gpaFree(gpa, arch);
    arena_mod.reset(clean);
    rmTree(clean, EPUB_BASE);
    return live;
}

fn measureEpub(gpa: *std.gpa.Gpa) usize {
    var clean = arena_mod.init(g_clean_buf[0..]);
    var peak = runImportPeak(gpa, &clean, "examples/z98/z98epub/tests/fixtures/cap_sized.epub");
    const heavy = runImportPeak(gpa, &clean, "examples/z98/z98epub/tests/fixtures/metadata_heavy.epub");
    if (heavy > peak) peak = heavy;
    return peak;
}

fn printMetric(name: []const u8, value: u64, threshold: u64) bool {
    const pass = value < threshold;
    std.io.write("METRIC ");
    std.io.write(name);
    std.io.write(" value=");
    writeUnsigned(value);
    std.io.write(" unit=bytes threshold=");
    writeUnsigned(threshold);
    if (pass) {
        std.io.write(" PASS\n");
    } else {
        std.io.write(" FAIL\n");
    }
    return pass;
}

pub fn main() void {
    var cfg = std.gpa.gpaConfigTarget64();
    var gpa = std.gpa.gpaInit(cfg) catch @panic("apps perf gpa init");
    const dav_peak: u64 = @intCast(u64, measureDav());
    const feed_peak: u64 = @intCast(u64, measureFeed(&gpa));
    const epub_peak: u64 = @intCast(u64, measureEpub(&gpa));
    var all_pass = true;
    if (!printMetric("app_z98dav_peak", dav_peak, APP_LIMIT)) all_pass = false;
    if (!printMetric("app_z98feed_peak", feed_peak, APP_LIMIT)) all_pass = false;
    if (!printMetric("app_z98epub_peak", epub_peak, EPUB_IMPORT_LIMIT)) all_pass = false;
    var runtime_peak = dav_peak;
    if (feed_peak > runtime_peak) runtime_peak = feed_peak;
    if (!printMetric("apps_runtime_peak", runtime_peak, APP_LIMIT)) all_pass = false;
    var peak = runtime_peak;
    if (epub_peak > peak) peak = epub_peak;
    if (!printMetric("apps_peak", peak, EPUB_IMPORT_LIMIT)) all_pass = false;
    if (!all_pass) std.os.exit(1);
}
