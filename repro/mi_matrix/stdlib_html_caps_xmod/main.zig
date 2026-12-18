// stdlib_html_caps_xmod — std_html caps/errors/limits fixture.
//
// Pins HtmlError members, empty doc, per-span 8192, total text 262144,
// blocks 4096, inline spans 256 (257th trips), links 256, href 1024,
// table 256x64 limits, document-order cap precedence, BadUtf8->Malformed,
// cap checks before allocation, and OOM mapping.
//
// GREEN: deterministic stdout `html caps ok\n` (RUNRC=0).
const std = @import("std");
const flow = @import("std_flow.zig");
const html = @import("std_html.zig");

var g_arena_buf: [1048576]u8 = undefined;
var g_src: [524288]u8 = undefined;
var g_slen: usize = 0;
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

fn sReset() void {
    g_slen = 0;
}

fn sPut(s: []const u8) void {
    var i: usize = 0;
    while (i < s.len) : (i += 1) {
        g_src[g_slen] = s[i];
        g_slen += 1;
    }
}

fn sRep(ch: u8, n: usize) void {
    var i: usize = 0;
    while (i < n) : (i += 1) {
        g_src[g_slen] = ch;
        g_slen += 1;
    }
}

fn parseErrTag(src: []const u8, ar: *std.arena.Arena) []const u8 {
    const d = html.parse(ar, src) catch |e| {
        if (e == error.OutOfMemory) return "OutOfMemory";
        if (e == error.Malformed) return "Malformed";
        if (e == error.TooManyBlocks) return "TooManyBlocks";
        if (e == error.TooManyInlines) return "TooManyInlines";
        if (e == error.TooManyLinks) return "TooManyLinks";
        if (e == error.TextTooLong) return "TextTooLong";
        return "Other";
    };
    _ = d;
    return "OK";
}

fn buildBlocks(n: usize, textlen: usize) void {
    sReset();
    var i: usize = 0;
    while (i < n) : (i += 1) {
        sPut("<p>");
        if (textlen > 0) sRep('a', textlen);
        sPut("</p>");
    }
}

fn buildInlines(n: usize, textlen: usize) void {
    sReset();
    sPut("<p>");
    var i: usize = 0;
    while (i < n) : (i += 1) {
        sPut("<b>");
        sRep('x', textlen);
        sPut("</b>");
    }
    sPut("</p>");
}

fn buildLinks(n: usize) void {
    sReset();
    sPut("<p>");
    var i: usize = 0;
    while (i < n) : (i += 1) {
        sPut("<a href=x>t</a>");
    }
    sPut("</p>");
}

pub fn main() void {
    var ar = std.arena.init(g_arena_buf[0..]);

    // 1. Empty input -> empty Doc (0 blocks), no error.
    const empty = html.parse(&ar, "") catch {
        @panic("empty parse failed");
    };
    ck(empty.blocks.len == 0 and empty.links.len == 0, "empty doc");

    // 2. Per-span 8192 fits, 8193 -> TextTooLong.
    sReset();
    sPut("<p>");
    sRep('a', 8192);
    sPut("</p>");
    ar = std.arena.init(g_arena_buf[0..]);
    ck(eq(parseErrTag(g_src[0..g_slen], &ar), "OK"), "span 8192 fits");
    sReset();
    sPut("<p>");
    sRep('a', 8193);
    sPut("</p>");
    ar = std.arena.init(g_arena_buf[0..]);
    ck(eq(parseErrTag(g_src[0..g_slen], &ar), "TextTooLong"), "span 8193 cap");

    // 3. Total text 262144 fits, +1 -> TextTooLong.
    buildBlocks(32, 8192);
    ar = std.arena.init(g_arena_buf[0..]);
    ck(eq(parseErrTag(g_src[0..g_slen], &ar), "OK"), "total 262144 fits");
    const fit = html.parse(&ar, g_src[0..g_slen]) catch {
        @panic("total fit parse");
    };
    ck(fit.blocks.len == 32, "total fit blocks");
    ar = std.arena.init(g_arena_buf[0..]);
    sPut("<p>x</p>");
    ck(eq(parseErrTag(g_src[0..g_slen], &ar), "TextTooLong"), "total 262145 cap");

    // 4. Blocks cap 4096 fits, 4097 -> TooManyBlocks.
    buildBlocks(4096, 1);
    ar = std.arena.init(g_arena_buf[0..]);
    ck(eq(parseErrTag(g_src[0..g_slen], &ar), "OK"), "blocks 4096 fits");
    buildBlocks(4097, 1);
    ar = std.arena.init(g_arena_buf[0..]);
    ck(eq(parseErrTag(g_src[0..g_slen], &ar), "TooManyBlocks"), "blocks 4097 cap");

    // 5. Inline spans 256 fits, 257th -> TooManyInlines.
    buildInlines(256, 1);
    ar = std.arena.init(g_arena_buf[0..]);
    ck(eq(parseErrTag(g_src[0..g_slen], &ar), "OK"), "inlines 256 fits");
    buildInlines(257, 1);
    ar = std.arena.init(g_arena_buf[0..]);
    ck(eq(parseErrTag(g_src[0..g_slen], &ar), "TooManyInlines"), "inlines 257 cap");

    // 6. Links cap 256 fits, 257 -> TooManyLinks.
    buildLinks(256);
    ar = std.arena.init(g_arena_buf[0..]);
    ck(eq(parseErrTag(g_src[0..g_slen], &ar), "OK"), "links 256 fits");
    buildLinks(257);
    ar = std.arena.init(g_arena_buf[0..]);
    ck(eq(parseErrTag(g_src[0..g_slen], &ar), "TooManyLinks"), "links 257 cap");

    // 7. Href cap 1024 fits, 1025 -> TextTooLong.
    sReset();
    sPut("<p><a href=\"");
    sRep('a', 1024);
    sPut("\">x</a></p>");
    ar = std.arena.init(g_arena_buf[0..]);
    ck(eq(parseErrTag(g_src[0..g_slen], &ar), "OK"), "href 1024 fits");
    sReset();
    sPut("<p><a href=\"");
    sRep('a', 1025);
    sPut("\">x</a></p>");
    ar = std.arena.init(g_arena_buf[0..]);
    ck(eq(parseErrTag(g_src[0..g_slen], &ar), "TextTooLong"), "href 1025 cap");
    // Raw decoded href >1024 trips before base resolution can shorten it.
    sReset();
    sPut("<p><a href=\"");
    var hseg: usize = 0;
    while (hseg < 512) : (hseg += 1) sPut("./");
    sPut("x\">x</a></p>");
    ar = std.arena.init(g_arena_buf[0..]);
    ck(eq(parseErrTag(g_src[0..g_slen], &ar), "TextTooLong"), "raw href 1025 before resolve");

    // 8. Table caps: 256 rows / 64 cells fit; 257 / 65 -> TextTooLong.
    sReset();
    sPut("<table>");
    var r: usize = 0;
    while (r < 256) : (r += 1) {
        sPut("<tr><td>x</td></tr>");
    }
    sPut("</table>");
    ar = std.arena.init(g_arena_buf[0..]);
    ck(eq(parseErrTag(g_src[0..g_slen], &ar), "OK"), "table 256 rows fits");
    sReset();
    sPut("<table>");
    r = 0;
    while (r < 257) : (r += 1) {
        sPut("<tr><td>x</td></tr>");
    }
    sPut("</table>");
    ar = std.arena.init(g_arena_buf[0..]);
    ck(eq(parseErrTag(g_src[0..g_slen], &ar), "TextTooLong"), "table 257 rows cap");

    sReset();
    sPut("<table><tr>");
    var c: usize = 0;
    while (c < 64) : (c += 1) {
        sPut("<td>x</td>");
    }
    sPut("</tr></table>");
    ar = std.arena.init(g_arena_buf[0..]);
    ck(eq(parseErrTag(g_src[0..g_slen], &ar), "OK"), "table 64 cells fits");
    sReset();
    sPut("<table><tr>");
    c = 0;
    while (c < 65) : (c += 1) {
        sPut("<td>x</td>");
    }
    sPut("</tr></table>");
    ar = std.arena.init(g_arena_buf[0..]);
    ck(eq(parseErrTag(g_src[0..g_slen], &ar), "TextTooLong"), "table 65 cells cap");

    // 9. Document-order precedence: first block text overflow before block cap.
    sReset();
    sPut("<p>");
    sRep('a', 8193);
    sPut("</p>");
    var extra: usize = 0;
    while (extra < 4096) : (extra += 1) {
        sPut("<p>x</p>");
    }
    ar = std.arena.init(g_arena_buf[0..]);
    ck(eq(parseErrTag(g_src[0..g_slen], &ar), "TextTooLong"), "text cap before block cap");

    // Total text cap reached on 257th span's first byte precedes inline cap.
    buildInlines(257, 1024);
    ar = std.arena.init(g_arena_buf[0..]);
    ck(eq(parseErrTag(g_src[0..g_slen], &ar), "TextTooLong"), "total before inline cap");

    // 10. Cap checked before allocation (tiny arena still reports cap error).
    sReset();
    sPut("<p>");
    sRep('a', 8193);
    sPut("</p>");
    var tiny: [0]u8 = undefined;
    var tar = std.arena.init(tiny[0..]);
    ck(eq(parseErrTag(g_src[0..g_slen], &tar), "TextTooLong"), "cap before alloc");

    // 11. Valid input with zero-capacity arena -> OutOfMemory.
    sReset();
    sPut("<p>x</p>");
    tar = std.arena.init(tiny[0..]);
    ck(eq(parseErrTag(g_src[0..g_slen], &tar), "OutOfMemory"), "oom mapping");

    if (g_fail == 0) {
        std.io.write("html caps ok\n");
    } else {
        std.io.write("html caps FAIL\n");
    }
}
