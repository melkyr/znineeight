// stdlib_xml_encoding_xmod — encoding, BOM, XML declaration, UTF-8 helpers.
//
// Covers UTF-8 BOM strip, UTF-16/32 BOM UnsupportedEncoding, accepted
// declarations UTF-8 / ISO-8859-1 case-insensitive (strict whitespace/version), withdrawn aliases rejected,
// BOM/declaration conflict Malformed, Latin-1 normalization to UTF-8 across
// text/names/attrs/comments/CDATA/PI, strict RFC 3629 validateUtf8, and
// decodeEntities (five predefined entities, numeric refs, caps, errors).
//
// GREEN: deterministic stdout `xml encoding ok\n` (RUNRC=0).
const std = @import("std");
const xml = @import("std_xml.zig");

var g_arena_buf: [32768]u8 = undefined;
var g_in: [8300]u8 = undefined;
var g_ipos: usize = 0;
var g_fail: u32 = 0;

fn putb(b: u8) void {
    g_in[g_ipos] = b;
    g_ipos += 1;
}

fn bomDoc(kind: u8) []const u8 {
    g_ipos = 0;
    if (kind == 1) {
        putb(0xFF); putb(0xFE); putb(0x3C); putb(0x00); putb(0x72); putb(0x00); putb(0x2F); putb(0x00); putb(0x3E); putb(0x00);
    } else if (kind == 2) {
        putb(0xFE); putb(0xFF); putb(0x00); putb(0x3C); putb(0x00); putb(0x72); putb(0x00); putb(0x2F); putb(0x00); putb(0x3E);
    } else if (kind == 3) {
        putb(0xFF); putb(0xFE); putb(0x00); putb(0x00); putb(0x3C); putb(0x00); putb(0x00); putb(0x00); putb(0x72); putb(0x00); putb(0x00); putb(0x00); putb(0x2F); putb(0x00); putb(0x00); putb(0x00); putb(0x3E); putb(0x00); putb(0x00); putb(0x00);
    } else {
        putb(0x00); putb(0x00); putb(0xFE); putb(0xFF); putb(0x00); putb(0x00); putb(0x00); putb(0x3C); putb(0x00); putb(0x00); putb(0x00); putb(0x72); putb(0x00); putb(0x00); putb(0x00); putb(0x2F); putb(0x00); putb(0x00); putb(0x00); putb(0x3E);
    }
    return g_in[0..g_ipos];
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

fn outcome(src: []const u8, enc: xml.Encoding, p_out: *xml.Parser) xml.EventKind {
    var p = xml.parserInit(enc);
    var out: xml.Node = undefined;
    out.kind = 0;
    var ev = xml.feed(&p, src, &out);
    var guard: u32 = 0;
    while (guard < 1000) : (guard += 1) {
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

fn expectOk(src: []const u8, enc: xml.Encoding, what: []const u8) void {
    var p: xml.Parser = undefined;
    ck(outcome(src, enc, &p) == .eof, what);
}

fn expectErr(src: []const u8, enc: xml.Encoding, want: []const u8, what: []const u8) void {
    var p: xml.Parser = undefined;
    ck(outcome(src, enc, &p) == .malformed, what);
    ck(eq(errTag(xml.errorCode(&p)), want), what);
}

fn collectText(src: []const u8, enc: xml.Encoding, buf: []u8) usize {
    var p = xml.parserInit(enc);
    var out: xml.Node = undefined;
    out.kind = 0;
    var len: usize = 0;
    var ev = xml.feed(&p, src, &out);
    var guard: u32 = 0;
    while (guard < 1000) : (guard += 1) {
        if (ev == .text) {
            ck(len + out.text.len <= buf.len, "collect cap");
            var i: usize = 0;
            while (i < out.text.len) : (i += 1) {
                buf[len] = out.text[i];
                len += 1;
            }
        }
        if (ev == .malformed or ev == .eof) return len;
        if (ev == .need_more) {
            ev = xml.finish(&p, &out);
        } else {
            ev = xml.feed(&p, "", &out);
        }
    }
    ck(false, "collect guard");
    return len;
}

fn expectDecode(src: []const u8, want: []const u8, what: []const u8) void {
    var ar = std.arena.init(g_arena_buf[0..]);
    const got = xml.decodeEntities(&ar, src) catch @panic(what);
    ck(eq(got, want), what);
}

fn expectDecodeErr(src: []const u8, want: []const u8, what: []const u8) void {
    var ar = std.arena.init(g_arena_buf[0..]);
    const got = xml.decodeEntities(&ar, src) catch |e| {
        ck(eq(errTag(e), want), what);
        return;
    };
    _ = got;
    ck(false, what);
}

fn expectDecodeArenaErr(ar: *std.arena.Arena, src: []const u8, want: []const u8, what: []const u8) void {
    const got = xml.decodeEntities(ar, src) catch |e| {
        ck(eq(errTag(e), want), what);
        return;
    };
    _ = got;
    ck(false, what);
}

pub fn main() void {
    // validateUtf8 strict RFC 3629.
    ck(xml.validateUtf8(""), "utf8 empty");
    ck(xml.validateUtf8("ascii"), "utf8 ascii");
    ck(xml.validateUtf8("\xC3\xA9"), "utf8 2byte");
    ck(xml.validateUtf8("\xE2\x82\xAC"), "utf8 3byte");
    ck(xml.validateUtf8("\xF0\x9F\x98\x80"), "utf8 4byte");
    ck(!xml.validateUtf8("\xC0\x80"), "utf8 overlong 2");
    ck(!xml.validateUtf8("\xE0\x80\x80"), "utf8 overlong 3");
    ck(!xml.validateUtf8("\xF0\x80\x80\x80"), "utf8 overlong 4");
    ck(!xml.validateUtf8("\xED\xA0\x80"), "utf8 surrogate");
    ck(!xml.validateUtf8("\xF4\x90\x80\x80"), "utf8 above max");
    ck(!xml.validateUtf8("\xC3"), "utf8 truncated 2");
    ck(!xml.validateUtf8("\xE2\x82"), "utf8 truncated 3");
    ck(!xml.validateUtf8("\x80"), "utf8 lone continuation");
    ck(!xml.validateUtf8("\xF5\x80\x80\x80"), "utf8 invalid lead");

    // decodeEntities.
    expectDecode("a&lt;b&gt;c&amp;d&quot;e&apos;f", "a<b>c&d\"e'f", "decode five");
    expectDecode("&#65;&#x1F600;", "A\xF0\x9F\x98\x80", "decode numeric");
    expectDecode("caf\xC3\xA9", "caf\xC3\xA9", "decode raw utf8");
    expectDecode("", "", "decode empty");
    expectDecodeErr("\xC0\x80", "BadUtf8", "decode invalid literal utf8");
    expectDecodeErr("&nope;", "Malformed", "decode unknown entity");
    expectDecodeErr("&amp", "Malformed", "decode missing semi");
    expectDecodeErr("&#0;", "Malformed", "decode charref zero");
    expectDecodeErr("&#xD800;", "Malformed", "decode charref surrogate");
    expectDecodeErr("&#x110000;", "Malformed", "decode charref max");
    expectDecodeErr("&#99999999999999999999;", "Malformed", "decode charref overflow");
    expectDecodeErr("&#x1;", "Malformed", "decode charref control");
    expectDecodeErr("&#x;", "Malformed", "decode charref no digits");

    // decodeEntities output cap 8192 => TextTooLong and arena OOM mapping.
    var i: usize = 0;
    while (i < 8193) : (i += 1) g_in[i] = 'a';
    var ar_full = std.arena.init(g_arena_buf[0..]);
    expectDecodeArenaErr(&ar_full, g_in[0..8193], "TextTooLong", "decode cap TextTooLong");
    var zero_buf: [0]u8 = undefined;
    var ar_zero = std.arena.init(zero_buf[0..]);
    expectDecodeArenaErr(&ar_zero, "abc", "OutOfMemory", "decode oom OutOfMemory");
    // Output cap is checked before allocation: tiny arena still TextTooLong.
    var tiny_buf: [0]u8 = undefined;
    var ar_tiny = std.arena.init(tiny_buf[0..]);
    i = 0;
    while (i < 8193) : (i += 1) g_in[i] = 'a';
    expectDecodeArenaErr(&ar_tiny, g_in[0..8193], "TextTooLong", "decode cap before allocation");
    // Encoded input longer than the scratch cap allocates only decoded output.
    i = 0;
    while (i < 1660) : (i += 1) {
        g_in[i * 5] = '&';
        g_in[i * 5 + 1] = 'a';
        g_in[i * 5 + 2] = 'm';
        g_in[i * 5 + 3] = 'p';
        g_in[i * 5 + 4] = ';';
    }
    var small_buf: [1700]u8 = undefined;
    var ar_small = std.arena.init(small_buf[0..]);
    const decoded_small = xml.decodeEntities(&ar_small, g_in[0..8300]) catch @panic("decode encoded long input");
    ck(decoded_small.len == 1660, "decode encoded long len");
    var di: usize = 0;
    while (di < 1660) : (di += 1) ck(decoded_small[di] == '&', "decode encoded long bytes");
    ck(ar_small.used == 1660, "decode allocates exact output");

    // BOM handling.
    expectOk("\xEF\xBB\xBF<r/>", .utf8, "utf8 bom stripped");
    expectOk("\xEF\xBB\xBF<?xml version='1.0' encoding='UTF-8'?><r/>", .utf8, "bom with utf8 decl");
    expectErr("\xEF\xBB\xBF<?xml version='1.0' encoding='ISO-8859-1'?><r/>", .utf8, "Malformed", "bom decl conflict");
    expectErr(bomDoc(1), .utf8, "UnsupportedEncoding", "utf16le bom");
    expectErr(bomDoc(2), .utf8, "UnsupportedEncoding", "utf16be bom");
    expectErr(bomDoc(3), .utf8, "UnsupportedEncoding", "utf32le bom");
    expectErr(bomDoc(4), .utf8, "UnsupportedEncoding", "utf32be bom");

    // Declaration spellings.
    expectOk("<?xml version='1.0'?><r/>", .utf8, "decl version only");
    expectOk("<?xml version=\"1.0\" encoding=\"utf-8\"?><r/>", .utf8, "decl utf-8 lower");
    expectOk("<?xml version=\"1.0\" encoding=\"UtF-8\"?><r/>", .utf8, "decl utf-8 mixed");
    expectOk("<?xml version=\"1.0\" encoding=\"iso-8859-1\"?><r/>", .utf8, "decl iso lower");
    expectOk("<?xml version=\"1.0\" encoding=\"ISO-8859-1\" standalone=\"yes\"?><r/>", .utf8, "decl iso standalone");
    expectOk("<?xml version=\"1.0\" standalone=\"no\"?><r/>", .utf8, "decl standalone only");
    expectErr("<?xml version='1.0' encoding='US-ASCII'?><r/>", .utf8, "UnsupportedEncoding", "decl us-ascii withdrawn");
    expectErr("<?xml version='1.0' encoding='UTF8'?><r/>", .utf8, "UnsupportedEncoding", "decl utf8 withdrawn");
    expectErr("<?xml version='1.0' encoding='LATIN1'?><r/>", .utf8, "UnsupportedEncoding", "decl latin1 withdrawn");
    expectErr("<?xml version='1.0' encoding='UTF-16'?><r/>", .utf8, "UnsupportedEncoding", "decl utf16");
    expectErr("<?xml?><r/>", .utf8, "Malformed", "decl no attrs");
    expectErr("<?xml encoding='UTF-8'?><r/>", .utf8, "Malformed", "decl missing version");
    expectErr("<?xml version='1.0' foo='bar'?><r/>", .utf8, "Malformed", "decl unknown attr");
    expectErr("<?xml version='1.0' encoding=UTF-8?><r/>", .utf8, "Malformed", "decl unquoted");
    expectErr("<<r/>", .utf8, "Malformed", "bad tag open");
    expectErr("<?xml version='1.0' encoding='UTF-8' standalone='maybe'?><r/>", .utf8, "Malformed", "decl bad standalone");
    expectErr(" <?xml version='1.0'?><r/>", .utf8, "Malformed", "decl after whitespace");
    expectErr("<?xml version='1.0'encoding='UTF-8'?><r/>", .utf8, "Malformed", "decl missing ws between attrs");
    expectErr("<?xml version='1.0' encoding='UTF-8'standalone='yes'?><r/>", .utf8, "Malformed", "decl missing ws before standalone");
    expectErr("<?xml version='1.x'?><r/>", .utf8, "Malformed", "decl bad version non-digit");
    expectErr("<?xml version='1.'?><r/>", .utf8, "Malformed", "decl bad version no minor digits");
    expectErr("<?xml version='1'?><r/>", .utf8, "Malformed", "decl bad version no dot");
    expectOk("<?xml version='1.1'?><r/>", .utf8, "decl version 1.1 ok");
    expectOk("<?xml version='1.10'?><r/>", .utf8, "decl version 1.10 digits ok");

    // Latin-1 transcoding no decl (explicit init) and declaration switch.
    var txt: [64]u8 = undefined;
    var n = collectText("<?xml version='1.0' encoding='ISO-8859-1'?><r>\xE9</r>", .utf8, txt[0..]);
    ck(n == 2 and eq(txt[0..2], "\xC3\xA9"), "decl iso text transcode");
    n = collectText("<r>\xE9</r>", .latin1, txt[0..]);
    ck(n == 2 and eq(txt[0..2], "\xC3\xA9"), "latin1 init text transcode");
    n = collectText("<r>\xC3\xA9</r>", .utf8, txt[0..]);
    ck(n == 2 and eq(txt[0..2], "\xC3\xA9"), "utf8 default");

    // Latin-1 across names, attrs, comment, CDATA, PI, and text.
    var lp = xml.parserInit(.latin1);
    var out: xml.Node = undefined;
    out.kind = 0;
    var ev = xml.feed(&lp, "<\xE9 \xF6='\xFC'><!--\xF6--><![CDATA[\xF1]]><?pi \xFC?>\xE9</\xE9>", &out);
    ck(ev == .start_elem and eq(out.local, "\xC3\xA9"), "latin1 element name");
    var at = xml.attrs(&lp);
    ck(at.len == 1 and eq(at[0].local, "\xC3\xB6") and eq(at[0].value, "\xC3\xBC") and at[0].resolved, "latin1 attr");
    ev = xml.feed(&lp, "", &out);
    ck(ev == .comment and eq(out.text, "\xC3\xB6"), "latin1 comment");
    ev = xml.feed(&lp, "", &out);
    ck(ev == .cdata and eq(out.text, "\xC3\xB1"), "latin1 cdata");
    ev = xml.feed(&lp, "", &out);
    ck(ev == .pi and eq(out.local, "pi") and eq(out.text, "\xC3\xBC"), "latin1 pi");
    ev = xml.feed(&lp, "", &out);
    ck(ev == .text and eq(out.text, "\xC3\xA9"), "latin1 text");
    ev = xml.feed(&lp, "", &out);
    ck(ev == .end_elem and eq(out.local, "\xC3\xA9"), "latin1 end name");

    // Parser BadUtf8 rejection.
    expectErr("<r>\xC0\x80</r>", .utf8, "BadUtf8", "parser overlong");
    expectErr("<r>\xED\xA0\x80</r>", .utf8, "BadUtf8", "parser surrogate");
    expectErr("<r>\xF4\x90\x80\x80</r>", .utf8, "BadUtf8", "parser above max");
    expectErr("<r>\xE2\x28\xA1</r>", .utf8, "BadUtf8", "parser invalid continuation");
    expectErr("<r a='\xC0\x80'/>", .utf8, "BadUtf8", "parser attr overlong");
    expectErr("<r>\xC3</r>", .utf8, "BadUtf8", "parser truncated");

    if (g_fail == 0) {
        std.io.write("xml encoding ok\n");
    } else {
        std.io.write("xml encoding FAIL\n");
    }
}
