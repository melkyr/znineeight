// stdlib_xml_security_xmod — XML security, entity scope, depth, malformed EOF.
//
// XXE and billion-laughs are impossible by construction: DOCTYPE/internal
// subset is skipped without parsing declarations and no custom entity is ever
// registered. Locally authored tests also cover depth 64/65, predefined and
// numeric references (bounds/surrogate/control/overflow), `]]>` in CharData,
// unclosed constructs at finish(), and comments/PIs.
//
// GREEN: deterministic stdout `xml security ok\n` (RUNRC=0).
const std = @import("std");
const xml = @import("std_xml.zig");

var g_doc: [4096]u8 = undefined;
var g_text: [512]u8 = undefined;
var g_bad: [32]u8 = undefined;
var g_fail: u32 = 0;

fn withBadByte(tpl: []const u8, idx: usize, val: u8) []const u8 {
    var i: usize = 0;
    while (i < tpl.len) : (i += 1) {
        g_bad[i] = tpl[i];
    }
    g_bad[idx] = val;
    return g_bad[0..tpl.len];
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

fn expectErr(src: []const u8, want: []const u8, what: []const u8) void {
    var p: xml.Parser = undefined;
    const r = outcome(src, &p);
    ck(r == .malformed, what);
    ck(eq(errTag(xml.errorCode(&p)), want), what);
}

fn expectOk(src: []const u8, what: []const u8) void {
    var p: xml.Parser = undefined;
    ck(outcome(src, &p) == .eof, what);
}

fn collectText(src: []const u8, p_out: *xml.Parser) []const u8 {
    var p = xml.parserInit(.utf8);
    var out: xml.Node = undefined;
    out.kind = 0;
    var len: usize = 0;
    var ev = xml.feed(&p, src, &out);
    var guard: u32 = 0;
    while (guard < 1000) : (guard += 1) {
        if (ev == .text) {
            ck(len + out.text.len <= 512, "text collect cap");
            var i: usize = 0;
            while (i < out.text.len) : (i += 1) {
                g_text[len] = out.text[i];
                len += 1;
            }
        }
        if (ev == .malformed) {
            p_out.* = p;
            return g_text[0..len];
        }
        if (ev == .eof) {
            p_out.* = p;
            return g_text[0..len];
        }
        if (ev == .need_more) {
            ev = xml.finish(&p, &out);
        } else {
            ev = xml.feed(&p, "", &out);
        }
    }
    ck(false, "collect guard");
    return g_text[0..len];
}

fn buildDepth(depth: usize) []const u8 {
    var pos: usize = 0;
    var open: []const u8 = "<a>";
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

fn buildEndNamePair(n: usize, last_end: u8) []const u8 {
    var pos: usize = 0;
    g_doc[pos] = '<';
    pos += 1;
    var i: usize = 0;
    while (i < n) : (i += 1) {
        g_doc[pos] = 'a';
        pos += 1;
    }
    g_doc[pos] = '>';
    pos += 1;
    g_doc[pos] = '<';
    pos += 1;
    g_doc[pos] = '/';
    pos += 1;
    i = 0;
    while (i < n - 1) : (i += 1) {
        g_doc[pos] = 'a';
        pos += 1;
    }
    g_doc[pos] = last_end;
    pos += 1;
    g_doc[pos] = '>';
    pos += 1;
    return g_doc[0..pos];
}

pub fn main() void {
    // DOCTYPE internal subset skipped (including quoted '>' and brackets),
    // external SYSTEM/PUBLIC never resolved, no custom entities registered.
    expectOk("<!DOCTYPE r [<!ENTITY e 'a>b'><!ELEMENT r (#PCDATA)>]><r/>", "doctype subset skip");
    expectOk("<!DOCTYPE r SYSTEM 'http://example.invalid/x.dtd'><r/>", "doctype external skip");
    expectErr("<!DOCTYPE r [<!ENTITY xxe SYSTEM 'file:///etc/passwd'>]><r>&xxe;</r>", "Malformed", "xxe unknown entity");
    expectErr("<!DOCTYPE r [<!ENTITY a 'aaaaaaaaaa'><!ENTITY b '&a;&a;&a;&a;&a;'><!ENTITY c '&b;&b;&b;&b;&b;'>]><r>&c;</r>", "Malformed", "billion laughs unknown entity");
    expectErr("<r><!DOCTYPE x></r>", "Malformed", "doctype inside root");
    expectErr("<r/><!DOCTYPE x>", "Malformed", "doctype after root");
    expectErr("<!DOCTYPE a><!DOCTYPE b><r/>", "Malformed", "two doctypes");

    // Comments and PIs emitted; invalid comment / late xml decl rejected.
    var p = xml.parserInit(.utf8);
    var out: xml.Node = undefined;
    out.kind = 0;
    var ev = xml.feed(&p, "<!-- c --><?pi d?><r/>", &out);
    ck(ev == .comment and eq(out.text, " c "), "comment event");
    ev = xml.feed(&p, "", &out);
    ck(ev == .pi and eq(out.local, "pi") and eq(out.text, "d"), "pi event");
    ev = xml.feed(&p, "", &out);
    ck(ev == .start_elem and eq(out.local, "r"), "root after comments");
    ev = xml.finish(&p, &out);
    ck(ev == .eof, "comment doc eof");
    expectErr("<r><!-- a--b --></r>", "Malformed", "double dash in comment");
    expectErr("<r><?xml version='1.0'?></r>", "Malformed", "late xml decl");
    expectErr("<?xml version='1.0'?> <!-- ok --> <?xml version='1.0'?><r/>", "Malformed", "second xml decl");
    expectErr("<![CDATA[x]]><r/>", "Malformed", "cdata outside root");

    // Depth: root=0; 64 open elements ok, 65th TooDeep.
    var d64 = buildDepth(64);
    expectOk(d64, "depth 64 allowed");
    var d65 = buildDepth(65);
    expectErr(d65, "TooDeep", "depth 65");

    // Adversarial end-tag matching: exact raw QName required (not just length
    // or an order-insensitive/permuted fingerprint).
    expectErr("<ab></ba>", "Malformed", "end name permutation");
    expectErr("<abc></acb>", "Malformed", "end name swap");
    expectErr("<p:a xmlns:p='u' xmlns:q='u'></q:a>", "Malformed", "end prefix mismatch same uri");
    expectErr("<a><b></a></b>", "Malformed", "crossed end tags");
    var em = buildEndNamePair(255, 'b');
    expectErr(em, "Malformed", "long same-length end mismatch");
    var lm = buildEndNamePair(255, 'a');
    expectOk(lm, "long exact end match");

    // Predefined entities and numeric references.
    var cp: xml.Parser = undefined;
    var t = collectText("<r>&lt;&gt;&amp;&quot;&apos;</r>", &cp);
    ck(eq(t, "<>&\"'"), "five predefined entities");
    t = collectText("<r>&#65;&#x42;&#x9;</r>", &cp);
    ck(eq(t, "AB\t"), "numeric dec/hex");
    t = collectText("<r>&#x1F600;&#x10FFFF;</r>", &cp);
    ck(eq(t, "\xF0\x9F\x98\x80\xF4\x8F\xBF\xBF"), "numeric max/emoji");
    expectErr("<r>&#0;</r>", "Malformed", "charref zero");
    expectErr("<r>&#xD800;</r>", "Malformed", "charref surrogate lo");
    expectErr("<r>&#xDFFF;</r>", "Malformed", "charref surrogate hi");
    expectErr("<r>&#x110000;</r>", "Malformed", "charref above max");
    expectErr("<r>&#99999999999999999999;</r>", "Malformed", "charref overflow");
    expectErr("<r>&#x1;</r>", "Malformed", "charref control");
    expectErr("<r>&#xFFFE;</r>", "Malformed", "charref nonchar");
    expectErr("<r>&#x;</r>", "Malformed", "charref no digits");
    expectErr("<r>&#;</r>", "Malformed", "charref empty");
    expectErr("<r>&nope;</r>", "Malformed", "unknown named entity");
    expectErr("<r>&amp</r>", "Malformed", "entity missing semicolon");
    expectErr("<r>&;</r>", "Malformed", "empty entity");

    // Malformed literals and unclosed constructs at EOF.
    expectErr("<r>]]></r>", "Malformed", "cdata end in text");
    expectErr(withBadByte("<r aX='1'/>", 4, 1), "Malformed", "illegal control in attr");
    expectErr(withBadByte("<r>X</r>", 3, 0), "Malformed", "literal NUL");
    expectErr("<r>", "Malformed", "unclosed element");
    expectErr("<r><!-- x", "Malformed", "unclosed comment");
    expectErr("<r><![CDATA[x", "Malformed", "unclosed cdata");
    expectErr("<r><?pi x", "Malformed", "unclosed pi");
    expectErr("<!DOCTYPE r [", "Malformed", "unclosed doctype");
    expectErr("<r a='x", "Malformed", "unclosed attribute");
    expectErr("<r>&amp", "Malformed", "unclosed entity");
    expectErr("<r></r", "Malformed", "unclosed end tag");
    expectErr("<r", "Malformed", "unclosed tag name");

    if (g_fail == 0) {
        std.io.write("xml security ok\n");
    } else {
        std.io.write("xml security FAIL\n");
    }
}
