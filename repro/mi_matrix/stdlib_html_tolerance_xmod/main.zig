// stdlib_html_tolerance_xmod — std_html tolerance/entities/placeholder fixture.
//
// Covers script/style/head dropping, comments/PIs, display:none inheritance,
// entities (XML five + 30-entry HTML table + numeric + unknown literal),
// UTF-8/BadUtf8->Malformed, malformed fragments, case-insensitive tags/attrs,
// unquoted attrs, duplicate attrs FIRST wins, void tags/hr, omitted closes,
// MathML/SVG/ruby placeholders, and xml:base/document base resolution.
//
// GREEN: deterministic stdout `html tolerance ok\n` (RUNRC=0).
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

fn parseErrTag(ar: *std.arena.Arena, src: []const u8) []const u8 {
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

pub fn main() void {
    var ar = std.arena.init(g_arena_buf[0..]);
    var tb: [512]u8 = undefined;

    // 1. script/style/head dropped (including raw tag-like script text).
    var d = parseOrPanic(&ar, "<head><title>H</title><style>.x{color:red}</style></head><body><p>Vis</p><script>bad <p>tag</p></script><style>.y{}</style><p>After</p></body>");
    ck(d.blocks.len == 2, "drop block count");
    ck(eq(blockText(d.blocks[0], tb[0..]), "Vis"), "drop first");
    ck(eq(blockText(d.blocks[1], tb[0..]), "After"), "drop second");

    // 2. display:none inheritance and no other CSS.
    ar = std.arena.init(g_arena_buf[0..]);
    d = parseOrPanic(&ar, "<p>a<span style=\"DISPLAY : none\">hidden</span>b<span style=\"color:red\">vis</span></p>");
    ck(d.blocks.len == 1 and eq(blockText(d.blocks[0], tb[0..]), "abvis"), "display none inline");

    ar = std.arena.init(g_arena_buf[0..]);
    d = parseOrPanic(&ar, "<p>keep<span style=\"display:nonex\">x</span></p>");
    ck(d.blocks.len == 1 and eq(blockText(d.blocks[0], tb[0..]), "keepx"), "display nonex stays");

    ar = std.arena.init(g_arena_buf[0..]);
    d = parseOrPanic(&ar, "<div style=\"display:none\"><p>no</p><span style=\"display:block\">no</span></div><p>yes</p>");
    ck(d.blocks.len == 1 and eq(blockText(d.blocks[0], tb[0..]), "yes"), "display none nested");

    // Hidden base/placeholder elements are dropped before their handling.
    ar = std.arena.init(g_arena_buf[0..]);
    d = parseOrPanic(&ar, "<base style=\"display:none\" href=\"http://bad.example/x/\"><p><a href=\"f\">l</a></p>");
    ck(d.links.len == 1 and eq(d.links[0].href, "f"), "hidden base ignored");
    ar = std.arena.init(g_arena_buf[0..]);
    d = parseOrPanic(&ar, "<div style=\"display:none\"><base href=\"http://bad.example/x/\"></div><p><a href=\"f\">l</a></p>");
    ck(d.links.len == 1 and eq(d.links[0].href, "f"), "inherited hidden base ignored");
    ar = std.arena.init(g_arena_buf[0..]);
    d = parseOrPanic(&ar, "<p>a</p><svg style=\"display:none\"><text>hidden</text></svg><ruby style=\"display:none\">hidden</ruby><p>b</p>");
    ck(d.blocks.len == 2 and eq(blockText(d.blocks[0], tb[0..]), "a") and eq(blockText(d.blocks[1], tb[0..]), "b"), "hidden placeholders dropped");

    // 3. Entities: XML five + 30 HTML named + numeric + unknown literal.
    ar = std.arena.init(g_arena_buf[0..]);
    d = parseOrPanic(&ar, "<p>&amp; &lt; &gt; &quot; &apos; &nbsp;&copy;&reg;&trade;&hellip;&mdash;&ndash;&lsquo;&rsquo;&ldquo;&rdquo;&bull;&deg;&plusmn;&laquo;&raquo;&times;&divide;&euro;&pound;&yen;&cent;&sect;&para;&middot;&sup2;&sup3;&frac12;&frac14;&frac34;</p>");
    const want_ent = "& < > \" ' \xc2\xa0\xc2\xa9\xc2\xae\xe2\x84\xa2\xe2\x80\xa6\xe2\x80\x94\xe2\x80\x93\xe2\x80\x98\xe2\x80\x99\xe2\x80\x9c\xe2\x80\x9d\xe2\x80\xa2\xc2\xb0\xc2\xb1\xc2\xab\xc2\xbb\xc3\x97\xc3\xb7\xe2\x82\xac\xc2\xa3\xc2\xa5\xc2\xa2\xc2\xa7\xc2\xb6\xc2\xb7\xc2\xb2\xc2\xb3\xc2\xbd\xc2\xbc\xc2\xbe";
    ck(d.blocks.len == 1 and eq(blockText(d.blocks[0], tb[0..]), want_ent), "entity table");

    ar = std.arena.init(g_arena_buf[0..]);
    d = parseOrPanic(&ar, "<p>&bogus; &missing &amp &#65;&#x42; &#0;</p>");
    ck(d.blocks.len == 1 and eq(blockText(d.blocks[0], tb[0..]), "&bogus; &missing &amp AB &#0;"), "unknown/numeric entities");

    ar = std.arena.init(g_arena_buf[0..]);
    d = parseOrPanic(&ar, "<p>caf\xc3\xa9 \xe2\x9c\x93 \xf0\x9f\x98\x80</p>");
    ck(d.blocks.len == 1 and eq(blockText(d.blocks[0], tb[0..]), "caf\xc3\xa9 \xe2\x9c\x93 \xf0\x9f\x98\x80"), "literal utf8");

    var bad_src = [_]u8{ '<', 'p', '>', 0xff, '<', '/', 'p', '>' };
    ar = std.arena.init(g_arena_buf[0..]);
    ck(eq(parseErrTag(&ar, bad_src[0..]), "Malformed"), "bad utf8 malformed");

    // 4. Malformed fragments / comments / PIs / literal angle+amp.
    ar = std.arena.init(g_arena_buf[0..]);
    d = parseOrPanic(&ar, "<p>unclosed <b>bold");
    ck(d.blocks.len == 1 and eq(blockText(d.blocks[0], tb[0..]), "unclosed bold"), "unclosed tags eof");
    ck(blockHasStyle(d.blocks[0], .strong), "unclosed bold style");

    ar = std.arena.init(g_arena_buf[0..]);
    d = parseOrPanic(&ar, "</div><p>stray</p></span>");
    ck(d.blocks.len == 1 and eq(blockText(d.blocks[0], tb[0..]), "stray"), "stray closes ignored");

    ar = std.arena.init(g_arena_buf[0..]);
    d = parseOrPanic(&ar, "<p>a < b & c</p>");
    ck(d.blocks.len == 1 and eq(blockText(d.blocks[0], tb[0..]), "a < b & c"), "literal lt amp");

    ar = std.arena.init(g_arena_buf[0..]);
    d = parseOrPanic(&ar, "<p>a<!-- hidden -->b<?pi ignore?>c</p>");
    ck(d.blocks.len == 1 and eq(blockText(d.blocks[0], tb[0..]), "abc"), "comment pi skipped");

    ar = std.arena.init(g_arena_buf[0..]);
    d = parseOrPanic(&ar, "<p>x</p><!-- unclosed");
    ck(d.blocks.len == 1 and eq(blockText(d.blocks[0], tb[0..]), "x"), "unclosed comment skipped");

    // 5. Case-insensitive tags/attrs, unquoted attrs, duplicate FIRST wins.
    ar = std.arena.init(g_arena_buf[0..]);
    d = parseOrPanic(&ar, "<P><B>bold</B></P><IMG ALT=z>");
    ck(d.blocks.len == 2 and d.blocks[0].kind == .para, "case blocks");
    ck(blockHasStyle(d.blocks[0], .strong) and eq(blockText(d.blocks[0], tb[0..]), "bold"), "case strong");
    ck(d.blocks[1].kind == .image and eq(blockText(d.blocks[1], tb[0..]), "z"), "case unquoted alt");

    ar = std.arena.init(g_arena_buf[0..]);
    d = parseOrPanic(&ar, "<a href=\"http://first\" href=\"http://second\">x</a><img alt=one alt=two>");
    ck(d.links.len == 1 and eq(d.links[0].href, "http://first"), "duplicate href first");
    ck(d.blocks.len == 2 and d.blocks[1].kind == .image and eq(blockText(d.blocks[1], tb[0..]), "one"), "duplicate alt first");

    // 6. Void tags/hr and omitted p/heading closes.
    ar = std.arena.init(g_arena_buf[0..]);
    d = parseOrPanic(&ar, "<p>a<br id=x>b</p><hr><p>c</p>");
    ck(d.blocks.len == 4, "void/hr blocks");
    ck(eq(blockText(d.blocks[0], tb[0..]), "a") and eq(blockText(d.blocks[1], tb[0..]), "b"), "void br");
    ck(d.blocks[2].kind == .rule, "hr rule");
    ck(eq(blockText(d.blocks[3], tb[0..]), "c"), "hr after");

    ar = std.arena.init(g_arena_buf[0..]);
    d = parseOrPanic(&ar, "<p>one<div>two</div>");
    ck(d.blocks.len == 2 and eq(blockText(d.blocks[0], tb[0..]), "one") and eq(blockText(d.blocks[1], tb[0..]), "two"), "p closed by div");

    ar = std.arena.init(g_arena_buf[0..]);
    d = parseOrPanic(&ar, "<h1>one<h2>two<p>three</p>");
    ck(d.blocks.len == 3, "heading omitted count");
    ck(d.blocks[0].kind == .h1 and d.blocks[1].kind == .h2 and d.blocks[2].kind == .para, "heading omitted kinds");

    // 7. MathML/SVG/ruby placeholders drop their subtrees.
    ar = std.arena.init(g_arena_buf[0..]);
    d = parseOrPanic(&ar, "<p>a<math><mi>x</mi></math>b<svg><circle/></svg>c<ruby>\xe6\xbc\xa2<rt>kan</rt></ruby>d</p>");
    ck(d.blocks.len == 1, "placeholder block count");
    ck(eq(blockText(d.blocks[0], tb[0..]), "a[unsupported: math]b[unsupported: svg]c[unsupported: ruby]d"), "placeholders");

    ar = std.arena.init(g_arena_buf[0..]);
    d = parseOrPanic(&ar, "<p>x<svg/></p>");
    ck(d.blocks.len == 1 and eq(blockText(d.blocks[0], tb[0..]), "x[unsupported: svg]"), "selfclosing placeholder");

    // 8. Document base and xml:base resolution; fragments retained.
    ar = std.arena.init(g_arena_buf[0..]);
    d = parseOrPanic(&ar, "<base href=\"http://example.com/dir/page.html\"><p><a href=\"other.html#f\">x</a><a href=\"../up\">y</a><a href=\"/root\">z</a></p>");
    ck(d.links.len == 3, "base links count");
    ck(eq(d.links[0].href, "http://example.com/dir/other.html#f"), "base rel fragment");
    ck(eq(d.links[1].href, "http://example.com/up"), "base dotdot");
    ck(eq(d.links[2].href, "http://example.com/root"), "base root");

    ar = std.arena.init(g_arena_buf[0..]);
    d = parseOrPanic(&ar, "<div xml:base=\"http://x/a/\"><div xml:base=\"b/\"><a href=\"c\">l</a></div></div>");
    ck(d.links.len == 1 and eq(d.links[0].href, "http://x/a/b/c"), "xml base nested");

    if (g_fail == 0) {
        std.io.write("html tolerance ok\n");
    } else {
        std.io.write("html tolerance FAIL\n");
    }
}
