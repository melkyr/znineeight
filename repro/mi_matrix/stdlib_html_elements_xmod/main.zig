// stdlib_html_elements_xmod — std_html element policy fixture.
//
// Covers p/div/br, h1-h6, lists/ordinals/nesting, blockquote, pre/code,
// inline style precedence/nesting, link numbering/fragments/plain-text
// fallback, img alt placeholders, and baseline flow integration.
//
// GREEN: deterministic stdout `html elements ok\n` (RUNRC=0).
const std = @import("std");
const flow = @import("std_flow.zig");
const html = @import("std_html.zig");

var g_arena_buf: [262144]u8 = undefined;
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

fn parseOrPanic(ar: *std.arena.Arena, src: []const u8) flow.Doc {
    const d = html.parse(ar, src) catch {
        @panic("html parse failed");
    };
    return d;
}

fn blockText(b: flow.Block, out: []u8) []const u8 {
    var n: usize = 0;
    var i: usize = 0;
    while (i < b.spans.len) : (i += 1) {
        const t = b.spans[i].text;
        var j: usize = 0;
        while (j < t.len) : (j += 1) {
            if (n < out.len) {
                out[n] = t[j];
                n += 1;
            }
        }
    }
    return out[0..n];
}

fn blockHasStyle(b: flow.Block, st: flow.Style) bool {
    var i: usize = 0;
    while (i < b.spans.len) : (i += 1) {
        if (b.spans[i].style == st) return true;
    }
    return false;
}

fn spanTextStyle(b: flow.Block, want: []const u8, outStyle: *flow.Style) bool {
    var i: usize = 0;
    while (i < b.spans.len) : (i += 1) {
        if (eq(b.spans[i].text, want)) {
            outStyle.* = b.spans[i].style;
            return true;
        }
    }
    return false;
}

fn lineText(l: flow.Line, out: []u8) []const u8 {
    var n: usize = 0;
    var i: usize = 0;
    while (i < l.runs.len) : (i += 1) {
        const t = l.runs[i].text;
        var j: usize = 0;
        while (j < t.len) : (j += 1) {
            if (n < out.len) {
                out[n] = t[j];
                n += 1;
            }
        }
    }
    return out[0..n];
}

pub fn main() void {
    var ar = std.arena.init(g_arena_buf[0..]);
    var tb: [256]u8 = undefined;
    var tb2: [256]u8 = undefined;

    // 1. p/div/br blocks.
    var d = parseOrPanic(&ar, "<p>one</p><p>two</p>");
    ck(d.blocks.len == 2, "p block count");
    ck(d.blocks[0].kind == .para and eq(blockText(d.blocks[0], tb[0..]), "one"), "p block0");
    ck(d.blocks[1].kind == .para and eq(blockText(d.blocks[1], tb[0..]), "two"), "p block1");

    ar = std.arena.init(g_arena_buf[0..]);
    d = parseOrPanic(&ar, "<div>alpha</div><div>beta</div>");
    ck(d.blocks.len == 2, "div block count");
    ck(eq(blockText(d.blocks[0], tb[0..]), "alpha") and eq(blockText(d.blocks[1], tb[0..]), "beta"), "div blocks");

    ar = std.arena.init(g_arena_buf[0..]);
    d = parseOrPanic(&ar, "<p>a<br>b</p>");
    ck(d.blocks.len == 2, "br block break count");
    ck(eq(blockText(d.blocks[0], tb[0..]), "a") and eq(blockText(d.blocks[1], tb[0..]), "b"), "br blocks");

    // 2. h1-h6 blocks.
    ar = std.arena.init(g_arena_buf[0..]);
    d = parseOrPanic(&ar, "<h1>H1</h1><h2>H2</h2><h3>H3</h3><h4>H4</h4><h5>H5</h5><h6>H6</h6>");
    ck(d.blocks.len == 6, "heading count");
    var hi: usize = 0;
    while (hi < 6) : (hi += 1) {
        if (hi == 0) ck(d.blocks[hi].kind == .h1, "h1 kind");
        if (hi == 1) ck(d.blocks[hi].kind == .h2, "h2 kind");
        if (hi == 2) ck(d.blocks[hi].kind == .h3, "h3 kind");
        if (hi == 3) ck(d.blocks[hi].kind == .h4, "h4 kind");
        if (hi == 4) ck(d.blocks[hi].kind == .h5, "h5 kind");
        if (hi == 5) ck(d.blocks[hi].kind == .h6, "h6 kind");
    }

    // 3. Lists, ordinals, nesting, li outside list.
    ar = std.arena.init(g_arena_buf[0..]);
    d = parseOrPanic(&ar, "<ul><li>a</li><li>b</li></ul>");
    ck(d.blocks.len == 2, "ul count");
    ck(d.blocks[0].kind == .li and d.blocks[0].indent == 1 and d.blocks[0].ordinal == 0, "ul item0");
    ck(d.blocks[1].kind == .li and d.blocks[1].ordinal == 0 and eq(blockText(d.blocks[1], tb[0..]), "b"), "ul item1");

    ar = std.arena.init(g_arena_buf[0..]);
    d = parseOrPanic(&ar, "<ol start=\"5\"><li>a<li>b</ol>");
    ck(d.blocks.len == 2, "ol count");
    ck(d.blocks[0].ordinal == 5 and d.blocks[1].ordinal == 6, "ol start/omitted close");

    ar = std.arena.init(g_arena_buf[0..]);
    d = parseOrPanic(&ar, "<ul><li>outer<ul><li>inner</li></ul></li></ul>");
    ck(d.blocks.len == 2, "nested list count");
    ck(d.blocks[0].kind == .li and d.blocks[0].indent == 1 and eq(blockText(d.blocks[0], tb[0..]), "outer"), "nested outer");
    ck(d.blocks[1].kind == .li and d.blocks[1].indent == 2 and eq(blockText(d.blocks[1], tb[0..]), "inner"), "nested inner");

    ar = std.arena.init(g_arena_buf[0..]);
    d = parseOrPanic(&ar, "<li>outside</li>");
    ck(d.blocks.len == 1 and d.blocks[0].kind == .li and d.blocks[0].indent == 0 and d.blocks[0].ordinal == 0, "li outside list");

    // 4. Blockquote.
    ar = std.arena.init(g_arena_buf[0..]);
    d = parseOrPanic(&ar, "<blockquote>quoted</blockquote>");
    ck(d.blocks.len == 1 and d.blocks[0].kind == .quote, "quote kind");
    var lines = flow.layout(d, 40, &ar) catch {
        @panic("layout quote");
    };
    ck(lines.len == 1 and eq(lineText(lines[0], tb[0..]), "  quoted"), "quote indent");

    // 5. Pre/code.
    ar = std.arena.init(g_arena_buf[0..]);
    d = parseOrPanic(&ar, "<pre>\nline1\n  line2\n</pre>");
    ck(d.blocks.len == 1 and d.blocks[0].kind == .pre, "pre kind");
    ck(eq(blockText(d.blocks[0], tb[0..]), "line1\n  line2"), "pre trim and ws");

    ar = std.arena.init(g_arena_buf[0..]);
    d = parseOrPanic(&ar, "<pre>a<br>b</pre>");
    ck(d.blocks.len == 1 and eq(blockText(d.blocks[0], tb[0..]), "a\nb"), "pre br newline");

    ar = std.arena.init(g_arena_buf[0..]);
    d = parseOrPanic(&ar, "<p>use <code>x = 1</code> now</p>");
    ck(d.blocks.len == 1, "code para count");
    ck(blockHasStyle(d.blocks[0], .code), "inline code style");
    var st: flow.Style = .normal;
    ck(spanTextStyle(d.blocks[0], "x = 1", &st) and st == .code, "inline code span");

    // 6. Inline styles, precedence, nesting.
    ar = std.arena.init(g_arena_buf[0..]);
    d = parseOrPanic(&ar, "<p><b>bold</b> plain <i>em</i></p>");
    ck(blockHasStyle(d.blocks[0], .strong) and blockHasStyle(d.blocks[0], .emph), "inline styles");
    ck(spanTextStyle(d.blocks[0], "bold", &st) and st == .strong, "strong span");
    ck(spanTextStyle(d.blocks[0], "em", &st) and st == .emph, "emph span");

    ar = std.arena.init(g_arena_buf[0..]);
    d = parseOrPanic(&ar, "<p><strong>a<em>b</em>c</strong></p>");
    ck(spanTextStyle(d.blocks[0], "b", &st) and st == .strong, "strong precedence over emph");

    ar = std.arena.init(g_arena_buf[0..]);
    d = parseOrPanic(&ar, "<p><strong>a<a href=\"http://e/x\">b</a>c</strong></p>");
    ck(d.links.len == 1, "link inside strong count");
    ck(spanTextStyle(d.blocks[0], "b", &st) and st == .link, "link precedence over strong");

    // 7. Links numbered, fragments retained, empty/missing href plain text.
    ar = std.arena.init(g_arena_buf[0..]);
    d = parseOrPanic(&ar, "<p><a href=\"http://a\">one</a> and <a href=\"http://b#f\">two</a></p>");
    ck(d.links.len == 2, "links count");
    ck(eq(d.links[0].href, "http://a") and d.links[0].ordinal == 1, "link0");
    ck(eq(d.links[1].href, "http://b#f") and d.links[1].ordinal == 2, "link1 fragment");
    ck(blockHasStyle(d.blocks[0], .link), "link style");
    lines = flow.layout(d, 80, &ar) catch {
        @panic("layout links");
    };
    ck(lines.len == 1 and eq(lineText(lines[0], tb[0..]), "[1] one and [2] two"), "link markers");

    ar = std.arena.init(g_arena_buf[0..]);
    d = parseOrPanic(&ar, "<p><a>plain</a><a href=\"\">also</a></p>");
    ck(d.links.len == 0, "empty href no link");
    ck(!blockHasStyle(d.blocks[0], .link), "empty href plain style");
    ck(eq(blockText(d.blocks[0], tb[0..]), "plainalso"), "empty href text");

    // 8. img alt placeholders.
    ar = std.arena.init(g_arena_buf[0..]);
    d = parseOrPanic(&ar, "<p>before</p><img src=\"x\" alt=\"A cat\"><img src=\"y\"><img src=\"z\" alt=\"\">");
    ck(d.blocks.len == 4, "image block count");
    ck(d.blocks[0].kind == .para and eq(blockText(d.blocks[0], tb[0..]), "before"), "image before");
    ck(d.blocks[1].kind == .image and eq(blockText(d.blocks[1], tb[0..]), "A cat"), "image alt");
    ck(d.blocks[2].kind == .image and d.blocks[2].spans.len == 0, "image missing alt");
    ck(d.blocks[3].kind == .image and d.blocks[3].spans.len == 0, "image empty alt");
    lines = flow.layout(d, 60, &ar) catch {
        @panic("layout images");
    };
    var foundAlt = false;
    var foundPlain = false;
    var li: usize = 0;
    while (li < lines.len) : (li += 1) {
        const lt = lineText(lines[li], tb2[0..]);
        if (eq(lt, "[image: A cat]")) foundAlt = true;
        if (eq(lt, "[image]")) foundPlain = true;
    }
    ck(foundAlt and foundPlain, "image placeholders flow");

    if (g_fail == 0) {
        std.io.write("html elements ok\n");
    } else {
        std.io.write("html elements FAIL\n");
    }
}
