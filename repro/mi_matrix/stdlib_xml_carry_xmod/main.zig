// stdlib_xml_carry_xmod — exhaustive carry-split fixture for std_xml.
//
// For each locally authored XML corpus document, the canonical event stream
// (consecutive text events concatenated) is hashed whole, byte-by-byte, and
// with a two-chunk split at every single byte offset. All hashes must match.
// Covers BOM/decl, comments, CDATA, PI, DOCTYPE internal subset, entities and
// character references, attribute quotes/values, UTF-8 multibyte tokens, and
// ISO-8859-1 transcoding.
//
// GREEN: deterministic stdout `xml carry ok\n` (RUNRC=0).
const std = @import("std");
const xml = @import("std_xml.zig");

var g_fail: u32 = 0;

fn ck(cond: bool, what: []const u8) void {
    if (!cond) {
        g_fail += 1;
        @panic(what);
    }
}

const HashState = struct {
    h: u64,
    text_buf: [4096]u8,
    text_len: usize,
    in_text: bool,
};

fn mixByte(hs: *HashState, b: u8) void {
    hs.h = hs.h ^ @intCast(u64, b);
    hs.h = hs.h *% 1099511628211;
}

fn mixU32(hs: *HashState, v: u32) void {
    mixByte(hs, @intCast(u8, v & 0xFF));
    mixByte(hs, @intCast(u8, (v >> 8) & 0xFF));
    mixByte(hs, @intCast(u8, (v >> 16) & 0xFF));
    mixByte(hs, @intCast(u8, (v >> 24) & 0xFF));
}

fn mixSlice(hs: *HashState, s: []const u8) void {
    mixU32(hs, @intCast(u32, s.len));
    var i: usize = 0;
    while (i < s.len) : (i += 1) {
        mixByte(hs, s[i]);
    }
}

fn flushText(hs: *HashState) void {
    if (!hs.in_text) return;
    mixByte(hs, 1);
    mixSlice(hs, hs.text_buf[0..hs.text_len]);
    hs.text_len = 0;
    hs.in_text = false;
}

fn hashEvent(hs: *HashState, p: *const xml.Parser, ev: xml.EventKind, out: *const xml.Node) void {
    if (ev == .text) {
        ck(hs.text_len + out.text.len <= 4096, "text hash buffer");
        var i: usize = 0;
        while (i < out.text.len) : (i += 1) {
            hs.text_buf[hs.text_len + i] = out.text[i];
        }
        hs.text_len += out.text.len;
        hs.in_text = true;
        return;
    }
    flushText(hs);
    if (ev == .start_elem) {
        mixByte(hs, 2);
        mixSlice(hs, out.local);
        mixSlice(hs, out.prefix);
        mixSlice(hs, out.ns);
        mixU32(hs, @intCast(u32, out.attr_count));
        mixU32(hs, @intCast(u32, out.depth));
        mixByte(hs, if (out.self_close) 1 else 0);
        const at = xml.attrs(p);
        var ai: usize = 0;
        while (ai < at.len) : (ai += 1) {
            mixSlice(hs, at[ai].local);
            mixSlice(hs, at[ai].ns);
            mixSlice(hs, at[ai].value);
            mixByte(hs, if (at[ai].resolved) 1 else 0);
        }
        return;
    }
    if (ev == .end_elem) {
        mixByte(hs, 3);
        mixSlice(hs, out.local);
        mixSlice(hs, out.prefix);
        mixSlice(hs, out.ns);
        mixU32(hs, @intCast(u32, out.depth));
        return;
    }
    if (ev == .cdata) {
        mixByte(hs, 4);
        mixSlice(hs, out.text);
        return;
    }
    if (ev == .comment) {
        mixByte(hs, 5);
        mixSlice(hs, out.text);
        return;
    }
    if (ev == .pi) {
        mixByte(hs, 6);
        mixSlice(hs, out.local);
        mixSlice(hs, out.text);
        return;
    }
    if (ev == .eof) {
        mixByte(hs, 7);
        return;
    }
    if (ev == .malformed) {
        mixByte(hs, 8);
        return;
    }
}

fn handleEvent(hs: *HashState, p: *xml.Parser, ev0: xml.EventKind, out: *xml.Node, done: *bool) void {
    var ev = ev0;
    while (ev != .need_more) {
        hashEvent(hs, p, ev, out);
        if (ev == .eof or ev == .malformed) {
            done.* = true;
            return;
        }
        ev = xml.feed(p, "", out);
    }
}

fn runHash(src: []const u8, enc: xml.Encoding, split: usize) u64 {
    var p = xml.parserInit(enc);
    var out: xml.Node = undefined;
    out.kind = 0;
    var hs = HashState{ .h = 1469598103934665603, .text_buf = undefined, .text_len = 0, .in_text = false };
    var i: usize = 0;
    var done = false;
    while (i < src.len and !done) {
        var n = split;
        if (n == 0) n = src.len - i;
        if (i + n > src.len) n = src.len - i;
        const ev = xml.feed(&p, src[i .. i + n], &out);
        i += n;
        handleEvent(&hs, &p, ev, &out, &done);
    }
    var guard: u32 = 0;
    while (!done and guard < 200) : (guard += 1) {
        const ev = xml.finish(&p, &out);
        handleEvent(&hs, &p, ev, &out, &done);
    }
    ck(done, "run did not finish");
    flushText(&hs);
    return hs.h;
}

fn checkDoc(src: []const u8, enc: xml.Encoding, what: []const u8) void {
    const whole = runHash(src, enc, 0);
    const bytewise = runHash(src, enc, 1);
    ck(whole == bytewise, what);
    var at: usize = 1;
    while (at < src.len) : (at += 1) {
        const h = runHash(src, enc, at);
        ck(h == whole, what);
    }
}

pub fn main() void {
    checkDoc("<r a='1' b=\"2\" xmlns='u' xmlns:p='v'><p:c x='a&amp;b'/><!-- co-m --><![CDATA[a]]]b]]><?pi d?><t>Hello \xC3\xA9 &#x1F600; world</t></r>", .utf8, "mixed");
    checkDoc("<!DOCTYPE r [<!ELEMENT r ANY><!ENTITY e 'a>b'><!-- [ ] -->]><r x='a&#x9;b\tc'>t</r>", .utf8, "doctype");
    checkDoc("<?xml version='1.0' encoding='UTF-8'?><r/>", .utf8, "decl utf8");
    checkDoc("\xEF\xBB\xBF<?xml version='1.0' encoding='UTF-8'?><r>\xC3\xA9</r>", .utf8, "bom decl");
    checkDoc("<?xml version='1.0' encoding='ISO-8859-1'?><r a='\xE9'>\xE9</r>", .utf8, "iso decl");
    checkDoc("<r a='\xE9'><!--\xF6--><![CDATA[\xF1]]><?pi \xFC?>\xE9</r>", .latin1, "latin1 no decl");
    checkDoc("<é ö='ü'>\xC3\xA9\xF0\x9F\x98\x80</é>", .utf8, "utf8 names");
    checkDoc("<r><!-- a-b- --><?pi a?b?c?><![CDATA[a]]]></r>", .utf8, "dash/qmark/cdata");
    checkDoc("<a xmlns='u1' xmlns:p='p1'><b xmlns='u2'><p:c/></b><d xmlns=''/></a>", .utf8, "ns scopes");
    checkDoc("<a x='' y=\"q'q\" z='d\"d'/>", .utf8, "quotes");
    checkDoc("<a>&lt;&gt;&amp;&quot;&apos;&#65;&#x42;&#x9;</a>", .utf8, "entities refs");
    checkDoc("<a b='x\ty\nz\r&#x9;w'/>", .utf8, "attr norm");

    if (g_fail == 0) {
        std.io.write("xml carry ok\n");
    } else {
        std.io.write("xml carry FAIL\n");
    }
}
