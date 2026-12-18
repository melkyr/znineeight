// stdlib_xml_attrs_xmod — attribute normalization, resolved flag, attrs list.
//
// Locally authored cases: CDATA attribute normalization (literal space/tab/LF/
// CR each become one space, no collapse/trim), character references preserved
// verbatim (not normalized again), predefined entities, single/double quotes,
// empty values, whitespace around '=', duplicate attributes, expanded-name
// duplicate detection, unprefixed attributes never inherit default namespace,
// and attr resolved=true only when materialized (entity/ref/normalization).
//
// GREEN: deterministic stdout `xml attrs ok\n` (RUNRC=0).
const std = @import("std");
const xml = @import("std_xml.zig");

var g_nul: [16]u8 = undefined;
var g_fail: u32 = 0;

fn nulAttrDoc() []const u8 {
    var tpl: []const u8 = "<a x='aXb'/>";
    var i: usize = 0;
    while (i < tpl.len) : (i += 1) {
        g_nul[i] = tpl[i];
    }
    g_nul[7] = 0;
    return g_nul[0..tpl.len];
}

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

fn outcome(src: []const u8, enc: xml.Encoding) xml.EventKind {
    var p = xml.parserInit(enc);
    var out: xml.Node = undefined;
    out.kind = 0;
    var ev = xml.feed(&p, src, &out);
    var guard: u32 = 0;
    while (guard < 1000) : (guard += 1) {
        if (ev == .malformed) return .malformed;
        if (ev == .eof) return .eof;
        if (ev == .need_more) {
            ev = xml.finish(&p, &out);
        } else {
            ev = xml.feed(&p, "", &out);
        }
    }
    ck(false, "outcome guard");
    return .malformed;
}

fn oneAttr(src: []const u8, wantValue: []const u8, wantResolved: bool, what: []const u8) void {
    var p = xml.parserInit(.utf8);
    var out: xml.Node = undefined;
    out.kind = 0;
    const ev = startOf(src, &p, &out);
    ck(ev == .start_elem, what);
    ck(out.attr_count == 1, what);
    const at = xml.attrs(&p);
    ck(at.len == 1, what);
    ck(eq(at[0].local, "x"), what);
    ck(eq(at[0].value, wantValue), what);
    ck(at[0].resolved == wantResolved, what);
}

pub fn main() void {
    oneAttr("<a x=' a\tb\nc\rd  '/>", " a b c d  ", true, "literal whitespace normalization");
    oneAttr("<a x='a&#x9;b&#xA;c&#x9;d&#x20;e'/>", "a\tb\nc\td e", true, "char refs not normalized");
    oneAttr("<a x='&#x20;&#x20;'/>", "  ", true, "charref spaces not collapsed");
    oneAttr("<a x='&lt;&gt;&amp;&quot;&apos;'/>", "<>&\"'", true, "predefined entities");
    oneAttr("<a x=\"q'q\"/>", "q'q", false, "double quote plain");
    oneAttr("<a x='d\"d'/>", "d\"d", false, "single quote plain");
    oneAttr("<a x=''/>", "", false, "empty attr");
    oneAttr("<a x = '1'/>", "1", false, "whitespace around eq");
    oneAttr("<a x='&#65;&#x42;'/>", "AB", true, "numeric charrefs");
    oneAttr("<a x='&#x1F600;'/>", "\xF0\x9F\x98\x80", true, "emoji charref");

    // Namespace declaration is consumed (not in attrs), and unprefixed attrs
    // never inherit the default namespace.
    var p = xml.parserInit(.utf8);
    var out: xml.Node = undefined;
    out.kind = 0;
    var ev = startOf("<a xmlns='urn:d' x='1'/>", &p, &out);
    ck(ev == .start_elem and eq(out.ns, "urn:d"), "default elem ns");
    ck(out.attr_count == 1, "xmlns consumed");
    var at = xml.attrs(&p);
    ck(at.len == 1 and eq(at[0].local, "x") and eq(at[0].ns, ""), "unprefixed attr no default ns");

    // Same local name in different namespaces is allowed (expanded names differ).
    var p2 = xml.parserInit(.utf8);
    ev = startOf("<a xmlns:p='u1' xmlns:q='u2' p:x='1' q:x='2'/>", &p2, &out);
    ck(ev == .start_elem and out.attr_count == 2, "two expanded attrs");
    at = xml.attrs(&p2);
    ck(eq(at[0].local, "x") and eq(at[0].ns, "u1") and eq(at[0].value, "1"), "p:x");
    ck(eq(at[1].local, "x") and eq(at[1].ns, "u2") and eq(at[1].value, "2"), "q:x");

    // A plain attribute split across chunks stays resolved=false (content based).
    var p3 = xml.parserInit(.utf8);
    ev = xml.feed(&p3, "<a x='ab", &out);
    while (ev == .start_elem or ev == .text) {
        ev = xml.feed(&p3, "", &out);
    }
    ck(ev == .need_more, "split attr need_more");
    ev = xml.feed(&p3, "cd'/>", &out);
    ck(ev == .start_elem, "split attr start");
    at = xml.attrs(&p3);
    ck(at.len == 1 and eq(at[0].value, "abcd") and !at[0].resolved, "split attr resolved false");

    // Malformed attribute syntax and duplicates.
    // Whitespace is required before another attribute name (but not before
    // '/' or '>' terminating the tag).
    ck(outcome("<a x='1' y='2'/>", .utf8) == .eof, "space between attrs");
    ck(outcome("<a x='1'\ty='2'/>", .utf8) == .eof, "tab between attrs");
    ck(outcome("<a x='1'\ny='2'/>", .utf8) == .eof, "newline between attrs");
    ck(outcome("<a x='1' y='2' />", .utf8) == .eof, "space before self close");
    ck(outcome("<a x='1'/>", .utf8) == .eof, "no space before self close");
    ck(outcome("<a x='1'y='2'/>", .utf8) == .malformed, "missing whitespace between attrs");
    ck(outcome("<a x='1'y='2'>", .utf8) == .malformed, "missing whitespace before attr");
    ck(outcome("<a x='1'/y='2'>", .utf8) == .malformed, "attr after self-close slash");
    ck(outcome("<a x='<'>/>", .utf8) == .malformed, "literal lt in attr");
    ck(outcome("<a x='1' x='2'/>", .utf8) == .malformed, "duplicate attr");
    ck(outcome("<a xmlns:p='u' p:x='1' xmlns:q='u' q:x='2'/>", .utf8) == .malformed, "duplicate expanded attr");
    ck(outcome("<a x/>", .utf8) == .malformed, "missing attr value");
    ck(outcome("<a x=1/>", .utf8) == .malformed, "unquoted attr");
    ck(outcome("<a x='1/>", .utf8) == .malformed, "unclosed attr");
    ck(outcome("<a x='1' / >", .utf8) == .malformed, "space in self close");
    ck(outcome("<a x='&#0;'/>", .utf8) == .malformed, "attr charref zero");
    ck(outcome("<a x='&nope;'/>", .utf8) == .malformed, "attr unknown entity");
    ck(outcome(nulAttrDoc(), .utf8) == .malformed, "attr literal NUL");

    if (g_fail == 0) {
        std.io.write("xml attrs ok\n");
    } else {
        std.io.write("xml attrs FAIL\n");
    }
}
