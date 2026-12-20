// stdlib_xml_ns_xmod — namespace resolution and selected namespace cases.
//
// Locally authored coverage of Namespaces in XML 1.0 semantics: URI resolution
// (prefix invariance), unprefixed attributes do not inherit default namespace,
// default undeclaration, innermost shadowing and scope pop, implicit xml prefix
// and reserved bindings, xmlns declarations consumed from attrs(), URI length
// and declaration/scope caps.
//
// GREEN: deterministic stdout `xml ns ok\n` (RUNRC=0).
const std = @import("std");
const xml = @import("std_xml.zig");

var g_doc: [4096]u8 = undefined;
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
    while (guard < 4000) : (guard += 1) {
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
    const r = outcome(src, &p);
    ck(r == .eof, what);
}

fn expectErr(src: []const u8, want: []const u8, what: []const u8) void {
    var p: xml.Parser = undefined;
    const r = outcome(src, &p);
    ck(r == .malformed, what);
    ck(eq(errTag(xml.errorCode(&p)), want), what);
}

fn startOf(src: []const u8, p: *xml.Parser, out: *xml.Node) xml.EventKind {
    var ev = xml.feed(p, src, out);
    var guard: u32 = 0;
    while (guard < 100) : (guard += 1) {
        if (ev == .start_elem or ev == .malformed or ev == .eof) return ev;
        ev = xml.feed(p, "", out);
    }
    ck(false, "startOf guard");
    return .malformed;
}

fn checkElem(src: []const u8, wl: []const u8, wp: []const u8, wn: []const u8, what: []const u8) void {
    var p = xml.parserInit(.utf8);
    var out: xml.Node = undefined;
    out.kind = 0;
    const ev = startOf(src, &p, &out);
    ck(ev == .start_elem, what);
    ck(eq(out.local, wl) and eq(out.prefix, wp) and eq(out.ns, wn), what);
}

fn buildUriDoc(n: usize) []const u8 {
    var pos: usize = 0;
    var pre: []const u8 = "<a xmlns='";
    var i: usize = 0;
    while (i < pre.len) : (i += 1) {
        g_doc[pos] = pre[i];
        pos += 1;
    }
    i = 0;
    while (i < n) : (i += 1) {
        g_doc[pos] = 'x';
        pos += 1;
    }
    var suf: []const u8 = "'/>";
    i = 0;
    while (i < suf.len) : (i += 1) {
        g_doc[pos] = suf[i];
        pos += 1;
    }
    return g_doc[0..pos];
}

fn buildNsNest(depth: usize) []const u8 {
    var pos: usize = 0;
    var open: []const u8 = "<a xmlns:p='u'>";
    var close: []const u8 = "</a>";
    var i: usize = 0;
    while (i < depth) : (i += 1) {
        var j: usize = 0;
        while (j < open.len) : (j += 1) {
            g_doc[pos] = open[j];
            pos += 1;
        }
    }
    i = 0;
    while (i < depth) : (i += 1) {
        var j: usize = 0;
        while (j < close.len) : (j += 1) {
            g_doc[pos] = close[j];
            pos += 1;
        }
    }
    return g_doc[0..pos];
}

pub fn main() void {
    checkElem("<D:prop xmlns:D='DAV:'/>", "prop", "D", "DAV:", "D prefix");
    checkElem("<d:prop xmlns:d='DAV:'/>", "prop", "d", "DAV:", "d prefix");
    checkElem("<prop xmlns='DAV:'/>", "prop", "", "DAV:", "default ns");
    checkElem("<a xmlns:p='urn:a&amp;b'><p:x/></a>", "a", "", "", "outer");
    checkElem("<a xmlns='u1' xmlns:p='p1'><p:b/></a>", "a", "", "u1", "outer default");
    checkElem("<a xmlns='u1' xmlns:p='p1'><p:b/></a>", "a", "", "u1", "outer default 2");

    // URI with entity materializes before namespace binding.
    var p = xml.parserInit(.utf8);
    var out: xml.Node = undefined;
    out.kind = 0;
    var ev = startOf("<a xmlns:p='urn:a&amp;b'><p:x/></a>", &p, &out);
    ck(ev == .start_elem and out.attr_count == 0, "ns decl consumed");
    ev = xml.feed(&p, "", &out);
    ck(ev == .start_elem and eq(out.local, "x") and eq(out.prefix, "p") and eq(out.ns, "urn:a&b"), "decoded ns uri");

    // Innermost wins, default undeclare, and scope pop restore.
    var sp = xml.parserInit(.utf8);
    ev = xml.feed(&sp, "<a xmlns='u1'><b xmlns='u2'><c/></b><d xmlns=''/></a>", &out);
    ck(ev == .start_elem and eq(out.local, "a") and eq(out.ns, "u1"), "scope a");
    ev = xml.feed(&sp, "", &out);
    ck(ev == .start_elem and eq(out.local, "b") and eq(out.ns, "u2"), "scope b");
    ev = xml.feed(&sp, "", &out);
    ck(ev == .start_elem and eq(out.local, "c") and eq(out.ns, "u2"), "scope inner c");
    ev = xml.feed(&sp, "", &out);
    ck(ev == .end_elem and eq(out.local, "b") and eq(out.ns, "u2"), "end b");
    ev = xml.feed(&sp, "", &out);
    ck(ev == .start_elem and eq(out.local, "d") and eq(out.ns, ""), "default undeclared");
    ev = xml.feed(&sp, "", &out);
    ck(ev == .end_elem and eq(out.local, "a") and eq(out.ns, "u1"), "scope restore a");

    // Shadowed prefix and scope pop.
    checkElem("<a xmlns:p='u1'><b xmlns:p='u2'><p:x/></b><p:y/></a>", "a", "", "", "shadow outer");
    var sh = xml.parserInit(.utf8);
    ev = xml.feed(&sh, "<a xmlns:p='u1'><b xmlns:p='u2'><p:x/></b><p:y/></a>", &out);
    ev = xml.feed(&sh, "", &out);
    ev = xml.feed(&sh, "", &out);
    ck(ev == .start_elem and eq(out.local, "x") and eq(out.ns, "u2"), "shadow inner");
    ev = xml.feed(&sh, "", &out);
    ev = xml.feed(&sh, "", &out);
    ck(ev == .start_elem and eq(out.local, "y") and eq(out.ns, "u1"), "shadow restored");

    // Implicit xml prefix resolves for elements and attributes; redeclare same
    // URI allowed, different URI malformed.
    checkElem("<xml:x/>", "x", "xml", "http://www.w3.org/XML/1998/namespace", "implicit xml elem");
    var xp = xml.parserInit(.utf8);
    ev = startOf("<a xml:lang='en' xml:space='preserve' xml:base='u'/>", &xp, &out);
    ck(ev == .start_elem and out.attr_count == 3, "xml attrs count");
    var at = xml.attrs(&xp);
    ck(eq(at[0].local, "lang") and eq(at[0].ns, "http://www.w3.org/XML/1998/namespace"), "xml lang ns");
    ck(eq(at[1].local, "space") and eq(at[1].ns, "http://www.w3.org/XML/1998/namespace"), "xml space ns");
    ck(eq(at[2].local, "base") and eq(at[2].ns, "http://www.w3.org/XML/1998/namespace"), "xml base ns");
    expectOk("<a xmlns:xml='http://www.w3.org/XML/1998/namespace' xml:lang='en'/>", "xml redeclare same");
    expectErr("<a xmlns:xml='urn:other'/>", "Malformed", "xml redeclare different");
    expectErr("<a xmlns:xmlns='u'/>", "Malformed", "xmlns prefix decl");
    expectErr("<a xmlns:p='http://www.w3.org/XML/1998/namespace'/>", "Malformed", "xml uri on other prefix");
    expectErr("<a xmlns:p='http://www.w3.org/2000/xmlns/'/>", "Malformed", "xmlns uri binding");
    expectErr("<p:a/>", "Malformed", "undeclared elem prefix");
    expectErr("<a p:x='1'/>", "Malformed", "undeclared attr prefix");
    expectErr("<a xmlns:p='u' xmlns:p='v'/>", "Malformed", "duplicate ns decl");

    // URI limit 1024 allowed / 1025 NameTooLong.
    var d1024 = buildUriDoc(1024);
    var lp = xml.parserInit(.utf8);
    ev = startOf(d1024, &lp, &out);
    ck(ev == .start_elem and out.ns.len == 1024, "uri 1024 allowed");
    var d1025 = buildUriDoc(1025);
    expectErr(d1025, "NameTooLong", "uri 1025");

    // 8 declarations/scope allowed; 9 => TooManyNs.
    expectOk("<a xmlns:a='0' xmlns:b='1' xmlns:c='2' xmlns:d='3' xmlns:e='4' xmlns:f='5' xmlns:g='6' xmlns:h='7'/>", "8 ns decls");
    expectErr("<a xmlns:a='0' xmlns:b='1' xmlns:c='2' xmlns:d='3' xmlns:e='4' xmlns:f='5' xmlns:g='6' xmlns:h='7' xmlns:i='8'/>", "TooManyNs", "9 ns decls");

    // 32 namespace scopes allowed; 33 => TooDeep.
    var n32 = buildNsNest(32);
    expectOk(n32, "32 ns scopes");
    var n33 = buildNsNest(33);
    expectErr(n33, "TooDeep", "33 ns scopes");

    if (g_fail == 0) {
        std.io.write("xml ns ok\n");
    } else {
        std.io.write("xml ns FAIL\n");
    }
}
