// stdlib_gemini_xmod — STDLIB std_gemini (P5-M4D §6.6) pure-codec GREEN
// fixture.
//
// Drives the pure Gemini codec with caller buffers only (no TLS, no sockets,
// no app state):
//   - response header: all status classes 1x/2x/3x/4x/5x/6x, a 1024-byte
//     meta limit, the consumed header length, and malformed/oversize rejects
//   - geminiRedirect: 3x target resolution (relative + absolute), non-3x and
//     empty-meta rejects, and IDN reject
//   - geminiResolveUri: relative/root/query/absolute/protocol-relative paths,
//     dot-segment normalization, percent encoding, preserved escapes, and IDN
//     reject
//   - text/gemini lines: all six kinds, preformat toggle, link extraction,
//     CRLF handling, and a stable cached re-render
//
// GREEN (contract): deterministic byte-exact stdout `gemini codec ok\n`
// (RUNRC=0). Any mismatch increments g_fail and calls @panic.
const std = @import("std");
const gem = @import("std_gemini.zig");

var g_fail: u32 = 0;

fn ck(cond: bool, what: []const u8) void {
    if (!cond) {
        g_fail += 1;
        @panic(what);
    }
}

fn eqBytes(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (a[i] != b[i]) return false;
    }
    return true;
}

fn expectHeader(src: []const u8, want: u16, want_meta: []const u8, what: []const u8) void {
    var meta: [1024]u8 = undefined;
    var used: usize = 0;
    const st = gem.geminiHeader(src, meta[0..], &used) orelse {
        ck(false, what);
        return;
    };
    ck(st == want, what);
    ck(used == want_meta.len + 5, what);
    ck(eqBytes(meta[0..used - 5], want_meta), what);
}

fn expectHeaderNull(src: []const u8, what: []const u8) void {
    var meta: [1024]u8 = undefined;
    var used: usize = 0;
    const st = gem.geminiHeader(src, meta[0..], &used);
    ck(st == null, what);
}

fn expectResolve(base: []const u8, ref: []const u8, want: []const u8, what: []const u8) void {
    var out: [1024]u8 = undefined;
    const r = gem.geminiResolveUri(base, ref, out[0..]) orelse {
        ck(false, what);
        return;
    };
    ck(eqBytes(r, want), what);
}

fn expectResolveNull(base: []const u8, ref: []const u8, what: []const u8) void {
    var out: [1024]u8 = undefined;
    const r = gem.geminiResolveUri(base, ref, out[0..]);
    ck(r == null, what);
}

fn expectRedirect(status: u16, meta: []const u8, current: []const u8, want: []const u8, what: []const u8) void {
    var out: [1024]u8 = undefined;
    const r = gem.geminiRedirect(status, meta, current, out[0..]) orelse {
        ck(false, what);
        return;
    };
    ck(eqBytes(r, want), what);
}

fn expectRedirectNull(status: u16, meta: []const u8, current: []const u8, what: []const u8) void {
    var out: [1024]u8 = undefined;
    const r = gem.geminiRedirect(status, meta, current, out[0..]);
    ck(r == null, what);
}

fn mainHeader() void {
    expectHeader("10 input\r\n", 10, "input", "header 1x");
    expectHeader("20 text/gemini\r\n", 20, "text/gemini", "header 2x");
    expectHeader("30 gemini://x/\r\n", 30, "gemini://x/", "header 3x");
    expectHeader("40 temp\r\n", 40, "temp", "header 4x");
    expectHeader("50 perm\r\n", 50, "perm", "header 5x");
    expectHeader("60 auth\r\n", 60, "auth", "header 6x");
    expectHeader("29 \r\n", 29, "", "header empty meta");
    // Meta length is consumed - 5; the body begins at consumed.
    var meta: [1024]u8 = undefined;
    var used: usize = 0;
    const src = "20 text/gemini\r\nbody";
    const st = gem.geminiHeader(src, meta[0..], &used) orelse {
        ck(false, "header body offset");
        return;
    };
    ck(st == 20, "header body status");
    ck(used == 16, "header body consumed");
    ck(eqBytes(src[used..], "body"), "header body offset");

    // 1024-byte meta is accepted; 1025 is rejected.
    var big: [1024]u8 = undefined;
    var i: usize = 0;
    while (i < big.len) : (i += 1) big[i] = 'm';
    var hdr: [1031]u8 = undefined;
    hdr[0] = '2';
    hdr[1] = '0';
    hdr[2] = ' ';
    i = 0;
    while (i < big.len) : (i += 1) hdr[3 + i] = 'm';
    hdr[3 + big.len] = '\r';
    hdr[3 + big.len + 1] = '\n';
    expectHeader(hdr[0 .. 3 + big.len + 2], 20, big[0..], "header 1024 meta");

    var over: [1032]u8 = undefined;
    over[0] = '2';
    over[1] = '0';
    over[2] = ' ';
    i = 0;
    while (i < 1025) : (i += 1) over[3 + i] = 'n';
    over[3 + 1025] = '\r';
    over[3 + 1025 + 1] = '\n';
    expectHeaderNull(over[0 .. 3 + 1025 + 2], "header 1025 meta");

    expectHeaderNull("70 nope\r\n", "header 7x reject");
    expectHeaderNull("00 nope\r\n", "header 0x reject");
    expectHeaderNull("2x nope\r\n", "header non-digit reject");
    expectHeaderNull("20 nope\n", "header LF-only reject");
    expectHeaderNull("20", "header truncated reject");
}

fn mainRedirect() void {
    const base: []const u8 = "gemini://example.test/dir/page";
    expectRedirect(30, "next", base, "gemini://example.test/dir/next", "redirect relative");
    expectRedirect(31, "/root", base, "gemini://example.test/root", "redirect root");
    expectRedirect(32, "gemini://other.test/x", base, "gemini://other.test/x", "redirect absolute");
    expectRedirect(39, "?q=1", base, "gemini://example.test/dir/page?q=1", "redirect query");
    expectRedirect(30, "../up", base, "gemini://example.test/up", "redirect dotdot");
    expectRedirect(30, "//cdn.test/a", base, "gemini://cdn.test/a", "redirect protocol-relative");
    expectRedirectNull(20, "gemini://x/", base, "redirect non-3x");
    expectRedirectNull(30, "", base, "redirect empty meta");
    expectRedirectNull(30, "gemini://ex\xC3\xA4mple.test/", base, "redirect IDN reject");
    var small: [8]u8 = undefined;
    const r = gem.geminiRedirect(30, "longer-target", base, small[0..]);
    ck(r == null, "redirect output full");
}

fn mainResolve() void {
    const base: []const u8 = "gemini://example.test/a/b?x=1";
    expectResolve(base, "c", "gemini://example.test/a/c", "resolve relative");
    expectResolve(base, "./c", "gemini://example.test/a/c", "resolve dot");
    expectResolve(base, "../c", "gemini://example.test/c", "resolve dotdot");
    expectResolve(base, "/c", "gemini://example.test/c", "resolve root");
    expectResolve(base, "?y=2", "gemini://example.test/a/b?y=2", "resolve query replace");
    expectResolve(base, "", "gemini://example.test/a/b?x=1", "resolve empty ref");
    expectResolve(base, "#frag", "gemini://example.test/a/b?x=1", "resolve fragment ignored");
    expectResolve(base, "gemini://other.test/p", "gemini://other.test/p", "resolve absolute");
    expectResolve(base, "//other.test/p", "gemini://other.test/p", "resolve protocol-relative");
    expectResolve("gemini://example.test/dir/page", "../../../top", "gemini://example.test/top", "resolve above root");
    expectResolve("gemini://example.test", "x", "gemini://example.test/x", "resolve empty base path");
    expectResolve("gemini://example.test/a/b", "a b", "gemini://example.test/a/a%20b", "resolve space encode");
    expectResolve("gemini://example.test/a/b", "caf\xC3\xA9.gmi", "gemini://example.test/a/caf%C3%A9.gmi", "resolve utf8 encode");
    expectResolve("gemini://example.test/a/b", "a%20b", "gemini://example.test/a/a%20b", "resolve preserve escape");
    expectResolve("gemini://example.test/a/b", "q?x=1 2", "gemini://example.test/a/q?x=1%202", "resolve query encode");
    expectResolveNull("gemini://ex\xC3\xA4mple.test/", "x", "resolve IDN base reject");
    expectResolveNull("gemini://example.test/", "gemini://ex\xC3\xA4mple.test/x", "resolve IDN ref reject");
    expectResolveNull("", "x", "resolve empty base reject");
    var small: [8]u8 = undefined;
    const r = gem.geminiResolveUri(base, "longer-target", small[0..]);
    ck(r == null, "resolve output full");
}

fn mainLines() void {
    const body: []const u8 = "# Title\r\n## Sub\r\n* one\r\n* two\r\n> quote\r\nplain text\r\n=> gemini://example.test/ link label\r\n=> gemini://example.test/bare\r\n```alt text\r\n  pre line\r\n\r\n```\r\nafter\r\n\r\n";

    var lines: [32]gem.GeminiLine = undefined;
    const n = gem.geminiLines(body, lines[0..]) orelse {
        ck(false, "lines parse");
        return;
    };
    ck(n == 12, "lines count");

    ck(lines[0].kind == .heading and eqBytes(lines[0].text, "Title") and eqBytes(lines[0].link, ""), "line heading");
    ck(lines[1].kind == .heading and eqBytes(lines[1].text, "Sub"), "line heading2");
    ck(lines[2].kind == .list and eqBytes(lines[2].text, "one"), "line list1");
    ck(lines[3].kind == .list and eqBytes(lines[3].text, "two"), "line list2");
    ck(lines[4].kind == .quote and eqBytes(lines[4].text, "quote"), "line quote");
    ck(lines[5].kind == .text and eqBytes(lines[5].text, "plain text"), "line text");
    ck(lines[6].kind == .link and eqBytes(lines[6].link, "gemini://example.test/") and eqBytes(lines[6].text, "link label"), "line link label");
    ck(lines[7].kind == .link and eqBytes(lines[7].link, "gemini://example.test/bare") and eqBytes(lines[7].text, ""), "line link bare");
    ck(lines[8].kind == .preformat and eqBytes(lines[8].text, "  pre line"), "line preformat");
    ck(lines[9].kind == .preformat and eqBytes(lines[9].text, ""), "line preformat blank");
    ck(lines[10].kind == .text and eqBytes(lines[10].text, "after"), "line after preformat");
    ck(lines[11].kind == .text and eqBytes(lines[11].text, ""), "line trailing blank");


    // Cached render: the same caller line array is stable on a second call.
    var again: [32]gem.GeminiLine = undefined;
    const n2 = gem.geminiLines(body, again[0..]) orelse {
        ck(false, "lines cached parse");
        return;
    };
    ck(n2 == n, "lines cached count");
    var i: usize = 0;
    while (i < n) : (i += 1) {
        ck(again[i].kind == lines[i].kind, "lines cached kind");
        ck(eqBytes(again[i].text, lines[i].text), "lines cached text");
        ck(eqBytes(again[i].link, lines[i].link), "lines cached link");
    }

    // Unterminated final line is returned; a closing toggle at EOF does not
    // emit a line; an output array that is too small returns null.
    var small: [1]gem.GeminiLine = undefined;
    ck(gem.geminiLines("# a\n# b\n", small[0..]) == null, "lines output full");
    var one: [1]gem.GeminiLine = undefined;
    const n3 = gem.geminiLines("tail", one[0..]) orelse {
        ck(false, "lines tail parse");
        return;
    };
    ck(n3 == 1 and one[0].kind == .text and eqBytes(one[0].text, "tail"), "lines tail");
    var open: [4]gem.GeminiLine = undefined;
    const n4 = gem.geminiLines("```\nx\n", open[0..]) orelse {
        ck(false, "lines open preformat");
        return;
    };
    ck(n4 == 1 and open[0].kind == .preformat and eqBytes(open[0].text, "x"), "lines unclosed preformat");
}

pub fn main() void {
    mainHeader();
    mainRedirect();
    mainResolve();
    mainLines();
    if (g_fail == 0) {
        std.io.write("gemini codec ok\n");
    } else {
        std.io.write("gemini codec FAIL\n");
    }
}
