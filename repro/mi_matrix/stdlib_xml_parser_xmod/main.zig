// stdlib_xml_parser_xmod — STDLIB std_xml pull-parser contract fixture.
//
// Covers: initial Node.kind none + feed never returns none; empty-chunk drain
// returns need_more; one event per call; finish drains pending event/carry;
// self-closing element emits only start_elem with self_close=true; comments,
// PI, CDATA events; DOCTYPE no event; attrs() list; Node/Attr values and
// resolved flags; namespace-resolved xml:lang; sticky malformed.
//
// GREEN: deterministic stdout `xml parser ok\n` (RUNRC=0).
const std = @import("std");
const xml = @import("std_xml.zig");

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

fn evEq(ev: xml.EventKind, kind: xml.EventKind) bool {
    return ev == kind;
}

fn drainToNeed(p: *xml.Parser, out: *xml.Node, ev0: xml.EventKind) xml.EventKind {
    var ev = ev0;
    while (ev != .need_more) {
        ev = xml.feed(p, "", out);
    }
    return ev;
}

fn feedAll(p: *xml.Parser, out: *xml.Node, src: []const u8, split: usize) xml.EventKind {
    var ev = xml.feed(p, src, out);
    var guard: u32 = 0;
    while (guard < 100) : (guard += 1) {
        if (ev == .need_more) return ev;
        if (ev == .malformed or ev == .eof) return ev;
        if (split > 0) {
            drainToNeed(p, out, ev);
            return .need_more;
        }
        ev = xml.feed(p, "", out);
    }
    ck(false, "loop guard");
    return .malformed;
}

pub fn main() void {
    var out: xml.Node = undefined;
    out.kind = 0;
    ck(out.kind == 0, "initial out kind none");

    // Initial empty feed returns need_more, never none.
    var p = xml.parserInit(.utf8);
    var ev = xml.feed(&p, "", &out);
    ck(evEq(ev, .need_more), "initial empty need_more");
    ck(out.kind == @intCast(u8, xml.EventKind.need_more), "need_more kind byte");
    ev = xml.feed(&p, "", &out);
    ck(evEq(ev, .need_more), "repeat empty need_more");

    // Full event stream over a mixed document.
    var doc: []const u8 = "<r a='1' b='x&amp;y' xml:lang='en'><c/><![CDATA[cd]]><!-- hi --><?pi data?><t>ok</t></r>";
    ev = xml.feed(&p, doc, &out);
    ck(evEq(ev, .start_elem), "start r");
    ck(eq(out.local, "r"), "r local");
    ck(out.depth == 0, "r depth 0");
    ck(!out.self_close, "r not self close");
    ck(out.attr_count == 3, "r attr count");
    const at = xml.attrs(&p);
    ck(at.len == 3, "attrs len");
    ck(eq(at[0].local, "a") and eq(at[0].value, "1") and !at[0].resolved, "attr a");
    ck(eq(at[0].ns, ""), "attr a no ns");
    ck(eq(at[1].local, "b") and eq(at[1].value, "x&y") and at[1].resolved, "attr b entity resolved");
    ck(eq(at[2].local, "lang") and eq(at[2].value, "en") and !at[2].resolved, "attr xml lang");
    ck(eq(at[2].ns, "http://www.w3.org/XML/1998/namespace"), "attr xml ns");

    ev = xml.feed(&p, "", &out);
    ck(evEq(ev, .start_elem), "start c");
    ck(eq(out.local, "c") and out.self_close and out.depth == 1, "c self close depth 1");
    ck(out.attr_count == 0, "c no attrs");

    ev = xml.feed(&p, "", &out);
    ck(evEq(ev, .cdata), "cdata event");
    ck(eq(out.text, "cd"), "cdata text");

    ev = xml.feed(&p, "", &out);
    ck(evEq(ev, .comment), "comment event");
    ck(eq(out.text, " hi "), "comment text");

    ev = xml.feed(&p, "", &out);
    ck(evEq(ev, .pi), "pi event");
    ck(eq(out.local, "pi") and eq(out.text, "data"), "pi target/data");

    ev = xml.feed(&p, "", &out);
    ck(evEq(ev, .start_elem) and eq(out.local, "t"), "start t");

    ev = xml.feed(&p, "", &out);
    ck(evEq(ev, .text) and eq(out.text, "ok"), "text ok");

    ev = xml.feed(&p, "", &out);
    ck(evEq(ev, .end_elem) and eq(out.local, "t") and out.depth == 1, "end t");

    ev = xml.feed(&p, "", &out);
    ck(evEq(ev, .end_elem) and eq(out.local, "r") and out.depth == 0, "end r");

    ev = xml.feed(&p, "", &out);
    ck(evEq(ev, .need_more), "drain exhausted");

    ev = xml.finish(&p, &out);
    ck(evEq(ev, .eof), "finish eof");
    ev = xml.finish(&p, &out);
    ck(evEq(ev, .eof), "repeat finish eof");

    // DOCTYPE is skipped with no event; comment/PI still emit.
    var q = xml.parserInit(.utf8);
    ev = xml.feed(&q, "<!DOCTYPE r [<!ENTITY e 'v'>]><r/>", &out);
    ck(evEq(ev, .start_elem) and eq(out.local, "r") and out.self_close, "doctype skipped to root");
    ev = xml.finish(&q, &out);
    ck(evEq(ev, .eof), "doctype doc eof");

    // finish drains pending events without an explicit empty feed drain.
    var f = xml.parserInit(.utf8);
    ev = xml.feed(&f, "<a>tail</a>", &out);
    ck(evEq(ev, .start_elem) and eq(out.local, "a"), "finish pending start");
    ev = xml.finish(&f, &out);
    ck(evEq(ev, .text) and eq(out.text, "tail"), "finish drains text");
    ev = xml.finish(&f, &out);
    ck(evEq(ev, .end_elem) and eq(out.local, "a"), "finish drains end");
    ev = xml.finish(&f, &out);
    ck(evEq(ev, .eof), "finish drains eof");

    // Empty-chunk drain after each event and multi-chunk carry.
    var c = xml.parserInit(.utf8);
    ev = xml.feed(&c, "<ro", &out);
    ck(evEq(ev, .need_more), "partial tag need_more");
    ev = xml.feed(&c, "ot>hi</root>", &out);
    ck(evEq(ev, .start_elem) and eq(out.local, "root"), "split tag start");
    ev = xml.feed(&c, "", &out);
    ck(evEq(ev, .text) and eq(out.text, "hi"), "split text");
    ev = xml.feed(&c, "", &out);
    ck(evEq(ev, .end_elem) and eq(out.local, "root"), "split end");
    ev = xml.feed(&c, "", &out);
    ck(evEq(ev, .need_more), "split drained");
    ev = xml.finish(&c, &out);
    ck(evEq(ev, .eof), "split eof");

    // Sticky malformed: every further feed returns malformed immediately.
    var m = xml.parserInit(.utf8);
    ev = xml.feed(&m, "<a></b>", &out);
    while (ev != .malformed and ev != .eof) {
        ev = xml.feed(&m, "", &out);
    }
    ck(evEq(ev, .malformed), "mismatched end malformed");
    ck(xml.errorCode(&m) == error.Malformed, "mismatch error code");
    ev = xml.feed(&m, "<x/>", &out);
    ck(evEq(ev, .malformed), "sticky feed malformed");
    ck(xml.errorCode(&m) == error.Malformed, "sticky error code");
    ev = xml.finish(&m, &out);
    ck(evEq(ev, .malformed), "sticky finish malformed");

    if (g_fail == 0) {
        std.io.write("xml parser ok\n");
    } else {
        std.io.write("xml parser FAIL\n");
    }
}
