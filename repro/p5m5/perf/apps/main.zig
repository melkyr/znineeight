// p5m5_perf apps — representative app-workload peak memory metrics (G4/R16).
//
// Measures the three app-shaped stdlib workloads in fresh arenas:
//   z98dav  : 1000-entry PROPFIND streaming listing
//   z98feed : 100-item RSS parse + HTML -> flow layout
//   z98epub : deterministic EPUB open + chapter extraction + parse/layout
// Peak is arena+GPA high-water (no GPA allocations on these paths); threshold
// all three apps peak < 3 MiB (3145728 bytes). A7 measures the built apps.
const std = @import("std");
const dav = @import("std_dav.zig");
const http = @import("std_http.zig");
const rss = @import("std_rss.zig");
const html = @import("std_html.zig");
const flow = @import("std_flow.zig");
const epub = @import("std_epub.zig");
const zgen = @import("../../../mi_matrix/stdlib_epub_zipgen.zig");

const APP_LIMIT: u64 = 3145728;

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
var g_dav_arena: [131072]u8 = undefined;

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
    var ar = std.arena.init(g_dav_arena[0..]);
    g_hop = Hop{ .resp = g_resp[0..g_resp_len], .pos = 0, .req = undefined, .req_len = 0, .closes = 0 };
    g_factory = http.TransportFactory{ .state = @ptrCast(*void, &g_empty), .open_fn = hopOpen };
    var c = dav.clientInit(&ar, "http://example.com/dav/", "Bearer tok", &g_factory) catch @panic("dav client");
    var sink = dav.EntrySink{ .ctx = @ptrCast(*void, &g_empty), .emit_fn = countEmit };
    g_count = 0;
    dav.propfindDepth1(&c, "", &sink) catch @panic("dav propfind");
    if (g_count != 1000) @panic("dav count");
    return ar.used;
}

var g_feed_arena: [262144]u8 = undefined;
var g_feed_doc: [65536]u8 = undefined;

fn measureFeed() usize {
    var pre: []const u8 = "<rss version=\"2.0\"><channel><title>Perf</title><link>https://e/</link><description>d</description>";
    var items: []const u8 = "<item><title>Item</title><link>https://e/x</link><guid>g</guid><description>&lt;p&gt;body text here&lt;/p&gt;</description></item>";
    var post: []const u8 = "</channel></rss>";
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
    var ar = std.arena.init(g_feed_arena[0..]);
    const feed = rss.parse(&ar, g_feed_doc[0..doc_n]) catch @panic("rss parse");
    if (feed.items.len != 100) @panic("rss count");
    const hdoc = html.parse(&ar, "<h1>Article</h1><p>Read <a href=\"http://e/1\">this</a> and <em>that</em>.</p><ul><li>one</li><li>two</li></ul>") catch @panic("html parse");
    const lines = flow.layout(hdoc, 60, &ar) catch @panic("flow layout");
    const pages = flow.paginate(lines, 20, &ar) catch @panic("flow paginate");
    if (pages.len == 0) @panic("feed pages");
    return ar.used;
}

var g_epub_arena: [524288]u8 = undefined;
var g_arch: [65536]u8 = undefined;

fn measureEpub() usize {
    const container = "<container version=\"1.0\" xmlns=\"urn:oasis:names:tc:opendocument:xmlns:container\"><rootfiles><rootfile full-path=\"OEBPS/content.opf\" media-type=\"application/oebps-package+xml\"/></rootfiles></container>";
    const opf = "<package xmlns=\"http://www.idpf.org/2007/opf\" xmlns:dc=\"http://purl.org/dc/elements/1.1/\" version=\"3.0\"><metadata><dc:title>T</dc:title><dc:creator>A</dc:creator></metadata><manifest><item id=\"c0\" href=\"Text/ch.xhtml\" media-type=\"application/xhtml+xml\"/></manifest><spine><itemref idref=\"c0\"/></spine></package>";
    const ch = "<html xmlns=\"http://www.w3.org/1999/xhtml\"><body><h1>Chapter</h1><p>Body <a href=\"#n\">link</a>.</p><img alt=\"Pic\"/></body></html>";
    var specs: [4]zgen.Entry = undefined;
    specs[0] = .{ .name = "META-INF/container.xml", .data = container, .method = 0 };
    specs[1] = .{ .name = "OEBPS/content.opf", .data = opf, .method = 0 };
    specs[2] = .{ .name = "OEBPS/Text/ch.xhtml", .data = ch, .method = 8 };
    specs[3] = .{ .name = "mimetype", .data = "application/epub+zip", .method = 0 };
    const arch_len = zgen.build(g_arch[0..], specs[0..4]);
    var ar = std.arena.init(g_epub_arena[0..]);
    const book = epub.open(&ar, g_arch[0..arch_len]) catch @panic("epub open");
    const raw = epub.extractChapterRaw(&ar, g_arch[0..arch_len], book, 0) catch @panic("epub extract");
    const doc = epub.parseChapterDoc(&ar, raw) catch @panic("epub doc");
    const lines = flow.layout(doc, 60, &ar) catch @panic("epub layout");
    const pages = flow.paginate(lines, 20, &ar) catch @panic("epub paginate");
    if (pages.len == 0) @panic("epub pages");
    return ar.used;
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
    const dav_peak: u64 = @intCast(u64, measureDav());
    const feed_peak: u64 = @intCast(u64, measureFeed());
    const epub_peak: u64 = @intCast(u64, measureEpub());
    var all_pass = true;
    if (!printMetric("app_z98dav_peak", dav_peak, APP_LIMIT)) all_pass = false;
    if (!printMetric("app_z98feed_peak", feed_peak, APP_LIMIT)) all_pass = false;
    if (!printMetric("app_z98epub_peak", epub_peak, APP_LIMIT)) all_pass = false;
    var peak = dav_peak;
    if (feed_peak > peak) peak = feed_peak;
    if (epub_peak > peak) peak = epub_peak;
    if (!printMetric("apps_peak", peak, APP_LIMIT)) all_pass = false;
    if (!all_pass) std.os.exit(1);
}
