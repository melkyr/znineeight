// stdlib_xml_limits_xmod — caps, chunked text, scratch limits, parser size.
//
// Pins: name limit 256, attrs 64, raw text events <=8192 split only on code
// point boundaries, attr value cap 8192, comment/CDATA/PI scratch cap 8192,
// and @sizeOf(Parser) <= 16384. Depth and namespace caps are pinned in the
// security/ns fixtures.
//
// GREEN: deterministic stdout `xml limits ok\n` (RUNRC=0).
const std = @import("std");
const xml = @import("std_xml.zig");

var g_doc: [50000]u8 = undefined;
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

fn errTag(e: xml.XmlError) []const u8 {
    if (e == error.BadUtf8) return "BadUtf8";
    if (e == error.TooDeep) return "TooDeep";
    if (e == error.TooManyAttrs) return "TooManyAttrs";
    if (e == error.NameTooLong) return "NameTooLong";
    if (e == error.TooManyNs) return "TooManyNs";
    if (e == error.TextTooLong) return "TextTooLong";
    if (e == error.UnsupportedEncoding) return "UnsupportedEncoding";
    if (e == error.OutOfMemory) return "OutOfMemory";
    return "Malformed";
}

fn outcome(src: []const u8, p_out: *xml.Parser) xml.EventKind {
    var p = xml.parserInit(.utf8);
    var out: xml.Node = undefined;
    out.kind = 0;
    var ev = xml.feed(&p, src, &out);
    var guard: u32 = 0;
    while (guard < 5000) : (guard += 1) {
        if (ev == .malformed) {
            p_out.* = p;
            return .malformed;
        }
        if (ev == .eof) {
            p_out.* = p;
            return .eof;
        }
        if (ev == .need_more) {
            ev = xml.finish(&p, &out);
        } else {
            ev = xml.feed(&p, "", &out);
        }
    }
    ck(false, "outcome guard");
    return .malformed;
}

fn expectOk(src: []const u8, what: []const u8) void {
    var p: xml.Parser = undefined;
    ck(outcome(src, &p) == .eof, what);
}

fn expectErr(src: []const u8, want: []const u8, what: []const u8) void {
    var p: xml.Parser = undefined;
    ck(outcome(src, &p) == .malformed, what);
    ck(eq(errTag(xml.errorCode(&p)), want), what);
}

fn buildWrapped(pre: []const u8, post: []const u8, n: usize, ch: u8) []const u8 {
    var pos: usize = 0;
    var i: usize = 0;
    while (i < pre.len) : (i += 1) {
        g_doc[pos] = pre[i];
        pos += 1;
    }
    i = 0;
    while (i < n) : (i += 1) {
        g_doc[pos] = ch;
        pos += 1;
    }
    i = 0;
    while (i < post.len) : (i += 1) {
        g_doc[pos] = post[i];
        pos += 1;
    }
    return g_doc[0..pos];
}

fn buildName(n: usize) []const u8 {
    var pos: usize = 0;
    g_doc[pos] = '<';
    pos += 1;
    var i: usize = 0;
    while (i < n) : (i += 1) {
        g_doc[pos] = 'n';
        pos += 1;
    }
    g_doc[pos] = '/';
    pos += 1;
    g_doc[pos] = '>';
    pos += 1;
    return g_doc[0..pos];
}

fn buildAttrName(n: usize) []const u8 {
    var pos: usize = 0;
    var pre: []const u8 = "<a ";
    var i: usize = 0;
    while (i < pre.len) : (i += 1) {
        g_doc[pos] = pre[i];
        pos += 1;
    }
    i = 0;
    while (i < n) : (i += 1) {
        g_doc[pos] = 'n';
        pos += 1;
    }
    var suf: []const u8 = "='1'/>";
    i = 0;
    while (i < suf.len) : (i += 1) {
        g_doc[pos] = suf[i];
        pos += 1;
    }
    return g_doc[0..pos];
}

fn appendDec2(pos: *usize, v: usize) void {
    const tens: u8 = @intCast(u8, v / 10);
    const ones: u8 = @intCast(u8, v % 10);
    g_doc[pos.*] = 'a';
    pos.* += 1;
    g_doc[pos.*] = @intCast(u8, '0' + tens);
    pos.* += 1;
    g_doc[pos.*] = @intCast(u8, '0' + ones);
    pos.* += 1;
}

fn buildAttrs(count: usize) []const u8 {
    var pos: usize = 0;
    var pre: []const u8 = "<a ";
    var i: usize = 0;
    while (i < pre.len) : (i += 1) {
        g_doc[pos] = pre[i];
        pos += 1;
    }
    i = 0;
    while (i < count) : (i += 1) {
        appendDec2(&pos, i);
        var eqv: []const u8 = "='v' ";
        var j: usize = 0;
        while (j < eqv.len) : (j += 1) {
            g_doc[pos] = eqv[j];
            pos += 1;
        }
    }
    var suf: []const u8 = "/>";
    i = 0;
    while (i < suf.len) : (i += 1) {
        g_doc[pos] = suf[i];
        pos += 1;
    }
    return g_doc[0..pos];
}

fn buildUtf8Text(cps: usize) []const u8 {
    var pos: usize = 0;
    var pre: []const u8 = "<r>";
    var i: usize = 0;
    while (i < pre.len) : (i += 1) {
        g_doc[pos] = pre[i];
        pos += 1;
    }
    i = 0;
    while (i < cps) : (i += 1) {
        g_doc[pos] = 0xC3;
        pos += 1;
        g_doc[pos] = 0xA9;
        pos += 1;
    }
    var post: []const u8 = "</r>";
    i = 0;
    while (i < post.len) : (i += 1) {
        g_doc[pos] = post[i];
        pos += 1;
    }
    return g_doc[0..pos];
}

fn checkTextChunks(src: []const u8, want_total: usize, even_only: bool, what: []const u8) void {
    var p = xml.parserInit(.utf8);
    var out: xml.Node = undefined;
    out.kind = 0;
    var total: usize = 0;
    var events: u32 = 0;
    var ev = xml.feed(&p, src, &out);
    var guard: u32 = 0;
    while (guard < 2000) : (guard += 1) {
        if (ev == .text) {
            ck(out.text.len <= 8192, what);
            if (even_only) ck(out.text.len % 2 == 0, what);
            total += out.text.len;
            events += 1;
        }
        if (ev == .eof) break;
        ck(ev != .malformed, what);
        if (ev == .need_more) {
            ev = xml.finish(&p, &out);
        } else {
            ev = xml.feed(&p, "", &out);
        }
    }
    ck(ev == .eof, what);
    ck(total == want_total, what);
    ck(events >= 2, what);
}

pub fn main() void {
    ck(@sizeOf(xml.Parser) <= 16384, "parser size <= 16384");

    // Name limit 256 allowed, 257 NameTooLong (element and attribute).
    var nm = buildName(256);
    expectOk(nm, "name 256");
    var nm257 = buildName(257);
    expectErr(nm257, "NameTooLong", "name 257");
    var an = buildAttrName(256);
    expectOk(an, "attr name 256");
    var an257 = buildAttrName(257);
    expectErr(an257, "NameTooLong", "attr name 257");

    // Attributes 64 allowed, 65 TooManyAttrs.
    var a64 = buildAttrs(64);
    expectOk(a64, "attrs 64");
    var a65 = buildAttrs(65);
    expectErr(a65, "TooManyAttrs", "attrs 65");

    // Raw text events <=8192, split at codepoint boundaries, concatenate.
    var txt = buildWrapped("<r>", "</r>", 20000, 'a');
    checkTextChunks(txt, 20000, false, "text chunk 20000");
    var utxt = buildUtf8Text(9000);
    checkTextChunks(utxt, 18000, true, "utf8 text chunk");

    // Attribute value cap 8192.
    var v8192 = buildWrapped("<a x='", "'/>", 8192, 'v');
    expectOk(v8192, "attr value 8192");
    var v8193 = buildWrapped("<a x='", "'/>", 8193, 'v');
    expectErr(v8193, "TextTooLong", "attr value 8193");

    // Comment/CDATA/PI scratch cap 8192.
    var c8192 = buildWrapped("<r><!--", "--></r>", 8192, 'c');
    expectOk(c8192, "comment 8192");
    var c8193 = buildWrapped("<r><!--", "--></r>", 8193, 'c');
    expectErr(c8193, "TextTooLong", "comment 8193");
    var d8192 = buildWrapped("<r><![CDATA[", "]]></r>", 8192, 'd');
    expectOk(d8192, "cdata 8192");
    var d8193 = buildWrapped("<r><![CDATA[", "]]></r>", 8193, 'd');
    expectErr(d8193, "TextTooLong", "cdata 8193");
    var p_ok = buildWrapped("<r><?pi ", "?></r>", 8000, 'p');
    expectOk(p_ok, "pi 8000");
    var p_bad = buildWrapped("<r><?pi ", "?></r>", 8200, 'p');
    expectErr(p_bad, "TextTooLong", "pi too long");

    if (g_fail == 0) {
        std.io.write("xml limits ok\n");
    } else {
        std.io.write("xml limits FAIL\n");
    }
}
