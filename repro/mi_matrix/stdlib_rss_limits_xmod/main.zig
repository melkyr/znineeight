// stdlib_rss_limits_xmod — STDLIB std_rss malformed/caps/sticky fixture.
//
// Locally authored. Covers unsupported/empty/truncated/malformed inputs,
// BadUtf8 and XML encoding/cap mapping, field caps and whole-feed errors,
// RSS/Atom item caps, sticky error and feed-after-finish rules, finish
// idempotence, parse inheritance, OOM mapping, and one-allocation init.
// Expected stdout `rss limits ok\n`, rc 0.
const std = @import("std");
const rss = @import("std_rss.zig");

var g_arena_buf: [262144]u8 = undefined;
var g_src: [262144]u8 = undefined;
var g_len: usize = 0;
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

fn alignedOffset(buf: []u8) usize {
    const base: usize = @ptrToInt(buf.ptr);
    const mod = base % 8;
    if (mod == 0) return 0;
    return 8 - mod;
}

fn sReset() void {
    g_len = 0;
}

fn sByte(b: u8) void {
    g_src[g_len] = b;
    g_len += 1;
}

fn sPut(s: []const u8) void {
    var i: usize = 0;
    while (i < s.len) : (i += 1) {
        g_src[g_len] = s[i];
        g_len += 1;
    }
}

fn sRep(ch: u8, n: usize) void {
    var i: usize = 0;
    while (i < n) : (i += 1) {
        g_src[g_len] = ch;
        g_len += 1;
    }
}

fn sDec2(v: usize) void {
    sByte('0' + @intCast(u8, v / 10));
    sByte('0' + @intCast(u8, v % 10));
}

fn tagErr(e: rss.RssError) []const u8 {
    if (e == error.OutOfMemory) return "OutOfMemory";
    if (e == error.Malformed) return "Malformed";
    if (e == error.BadUtf8) return "BadUtf8";
    if (e == error.TooManyItems) return "TooManyItems";
    if (e == error.FieldTooLong) return "FieldTooLong";
    if (e == error.UnsupportedRoot) return "UnsupportedRoot";
    return "Other";
}

fn parseTag(ar: *std.arena.Arena, src: []const u8) []const u8 {
    _ = ar;
    const off = alignedOffset(g_arena_buf[0..]);
    var local = std.arena.init(g_arena_buf[off..g_arena_buf.len]);
    const f = rss.parse(&local, src) catch |e| return tagErr(e);
    _ = f;
    return "OK";
}

fn feedTag(p: *rss.FeedParser, bytes: []const u8) []const u8 {
    rss.feed(p, bytes) catch |e| return tagErr(e);
    return "OK";
}

fn finishTag(p: *rss.FeedParser) []const u8 {
    const f = rss.finish(p) catch |e| return tagErr(e);
    _ = f;
    return "OK";
}

fn buildItems(kind_atom: bool, n: usize) []const u8 {
    sReset();
    if (kind_atom) {
        sPut("<feed xmlns=\"http://www.w3.org/2005/Atom\">");
        var i: usize = 0;
        while (i < n) : (i += 1) sPut("<entry/>");
        sPut("</feed>");
    } else {
        sPut("<rss version=\"2.0\"><channel>");
        var i: usize = 0;
        while (i < n) : (i += 1) sPut("<item/>");
        sPut("</channel></rss>");
    }
    return g_src[0..g_len];
}

fn buildRssField(name: []const u8, n: usize) []const u8 {
    sReset();
    sPut("<rss version=\"2.0\"><channel><item><");
    sPut(name);
    sPut(">");
    sRep('a', n);
    sPut("</");
    sPut(name);
    sPut("></item></channel></rss>");
    return g_src[0..g_len];
}

fn buildAtomSummary(n: usize, with_content: bool) []const u8 {
    sReset();
    sPut("<feed xmlns=\"http://www.w3.org/2005/Atom\"><entry>");
    if (with_content) sPut("<content type=\"html\">ok</content>");
    sPut("<summary>");
    sRep('a', n);
    sPut("</summary></entry></feed>");
    return g_src[0..g_len];
}

fn buildAtomHref(n: usize) []const u8 {
    sReset();
    sPut("<feed xmlns=\"http://www.w3.org/2005/Atom\"><link rel=\"alternate\" type=\"text/html\" href=\"");
    sRep('a', n);
    sPut("\"/></feed>");
    return g_src[0..g_len];
}

fn buildLongName(n: usize) []const u8 {
    sReset();
    sPut("<");
    sRep('a', n);
    sPut("/>");
    return g_src[0..g_len];
}

fn buildLongAttr(n: usize) []const u8 {
    sReset();
    sPut("<rss x=\"");
    sRep('a', n);
    sPut("\"/>");
    return g_src[0..g_len];
}

fn buildManyAttrs(n: usize) []const u8 {
    sReset();
    sPut("<rss");
    var i: usize = 0;
    while (i < n) : (i += 1) {
        sPut(" a");
        sDec2(i);
        sPut("=\"v\"");
    }
    sPut("/>");
    return g_src[0..g_len];
}

fn buildBadUtf8() []const u8 {
    sReset();
    sPut("<rss version=\"2.0\"><channel><item><title>");
    sByte(0xFF);
    sPut("</title></item></channel></rss>");
    return g_src[0..g_len];
}

fn parseUsed(src: []const u8) usize {
    const off = alignedOffset(g_arena_buf[0..]);
    var ar = std.arena.init(g_arena_buf[off..g_arena_buf.len]);
    const f = rss.parse(&ar, src) catch @panic("used parse");
    _ = f;
    return ar.used;
}

fn buildRepeatedFields(reps: usize) []const u8 {
    sReset();
    sPut("<rss version=\"2.0\"><channel>");
    var i: usize = 0;
    while (i < reps) : (i += 1) {
        sPut("<title>Feed</title><description>Desc</description>");
    }
    sPut("<item>");
    i = 0;
    while (i < reps) : (i += 1) {
        sPut("<title>Item</title><link>https://e/x</link><guid>G</guid><description>D</description><pubDate>Sun, 06 Nov 1994 08:49:37 GMT</pubDate>");
    }
    sPut("</item></channel></rss>");
    return g_src[0..g_len];
}

pub fn main() void {
    const off = alignedOffset(g_arena_buf[0..]);
    var ar = std.arena.init(g_arena_buf[off..g_arena_buf.len]);

    // Unsupported roots / valid empty roots.
    ck(eq(parseTag(&ar, "<html/>"), "UnsupportedRoot"), "html unsupported");
    ck(eq(parseTag(&ar, "<feed/>"), "UnsupportedRoot"), "feed without ns unsupported");
    ck(eq(parseTag(&ar, "<feed xmlns=\"urn:x\"/>"), "UnsupportedRoot"), "feed wrong ns unsupported");
    ck(eq(parseTag(&ar, "<rss/>"), "OK"), "empty rss root ok");
    ck(eq(parseTag(&ar, "<feed xmlns=\"http://www.w3.org/2005/Atom\"/>"), "OK"), "empty atom root ok");

    // Empty / whitespace / truncated / malformed.
    ck(eq(parseTag(&ar, ""), "UnsupportedRoot"), "empty input");
    ck(eq(parseTag(&ar, " \n\t "), "UnsupportedRoot"), "whitespace input");
    ck(eq(parseTag(&ar, "<"), "Malformed"), "bare lt truncated");
    ck(eq(parseTag(&ar, "<rss"), "Malformed"), "root truncated");
    ck(eq(parseTag(&ar, "<rss><channel><item><title>x"), "Malformed"), "unclosed truncated");
    ck(eq(parseTag(&ar, "<rss></channel></rss>"), "Malformed"), "mismatched end");
    ck(eq(parseTag(&ar, "not xml"), "Malformed"), "garbage text");
    ck(eq(parseTag(&ar, buildBadUtf8()), "BadUtf8"), "bad utf8");
    ck(eq(parseTag(&ar, "<?xml version=\"1.0\" encoding=\"UTF-16\"?><rss/>"), "Malformed"), "unsupported encoding decl maps malformed");
    sReset();
    sByte(0xFF);
    sByte(0xFE);
    sByte(0x00);
    sByte(0x00);
    ck(eq(parseTag(&ar, g_src[0..g_len]), "Malformed"), "utf16 bom maps malformed");

    // XML caps map to feed cap names.
    ck(eq(parseTag(&ar, buildLongName(257)), "FieldTooLong"), "xml name too long maps field");
    ck(eq(parseTag(&ar, buildLongAttr(8193)), "FieldTooLong"), "xml attr text too long maps field");
    ck(eq(parseTag(&ar, buildManyAttrs(65)), "TooManyItems"), "xml too many attrs maps items");

    // Field caps RSS title/link/description/guid.
    ck(eq(parseTag(&ar, buildRssField("title", 1024)), "OK"), "title 1024 fits");
    ck(eq(parseTag(&ar, buildRssField("title", 1025)), "FieldTooLong"), "title 1025 fails");
    ck(eq(parseTag(&ar, buildRssField("link", 1024)), "OK"), "rss link 1024 fits");
    ck(eq(parseTag(&ar, buildRssField("link", 1025)), "FieldTooLong"), "rss link 1025 fails");
    ck(eq(parseTag(&ar, buildRssField("description", 8192)), "OK"), "description 8192 fits");
    ck(eq(parseTag(&ar, buildRssField("description", 8193)), "FieldTooLong"), "description 8193 fails");
    ck(eq(parseTag(&ar, buildRssField("guid", 8192)), "OK"), "guid 8192 fits");
    ck(eq(parseTag(&ar, buildRssField("guid", 8193)), "FieldTooLong"), "guid 8193 fails");

    // Atom link href cap and summary/content cap precedence (summary still cap-checked).
    ck(eq(parseTag(&ar, buildAtomHref(1024)), "OK"), "atom href 1024 fits");
    ck(eq(parseTag(&ar, buildAtomHref(1025)), "FieldTooLong"), "atom href 1025 fails");
    ck(eq(parseTag(&ar, buildAtomSummary(8192, false)), "OK"), "atom summary 8192 fits");
    ck(eq(parseTag(&ar, buildAtomSummary(8193, false)), "FieldTooLong"), "atom summary 8193 fails");
    ck(eq(parseTag(&ar, buildAtomSummary(8193, true)), "FieldTooLong"), "atom late summary still cap-checked");

    // Repeated same-level fields reuse their arena copy (no per-tag growth),
    // keep last-title/first-link semantics, and discarded summary copies no bytes.
    const used_one = parseUsed(buildRepeatedFields(1));
    const used_many = parseUsed(buildRepeatedFields(40));
    ck(used_one == used_many, "repeated fields reuse arena copy");
    sReset();
    sPut("<rss version=\"2.0\"><channel><item><title>first</title><title>last!</title><link>one</link><link>two</link></item></channel></rss>");
    var rar = std.arena.init(g_arena_buf[off..g_arena_buf.len]);
    const fr = rss.parse(&rar, g_src[0..g_len]) catch @panic("repeat semantics");
    ck(fr.items.len == 1 and eq(fr.items[0].title, "last!") and eq(fr.items[0].link, "one"), "repeated field semantics");
    const used_content = parseUsed("<feed xmlns=\"http://www.w3.org/2005/Atom\"><entry><title>T</title><content>ok</content></entry></feed>");
    sReset();
    sPut("<feed xmlns=\"http://www.w3.org/2005/Atom\"><entry><title>T</title><content>ok</content><summary>");
    sRep('s', 4096);
    sPut("</summary></entry></feed>");
    const used_discard = parseUsed(g_src[0..g_len]);
    ck(used_content == used_discard, "discarded summary no allocation");

    // Oversized field errors whole feed rather than skipping the item.
    sReset();
    sPut("<rss version=\"2.0\"><channel><item><title>ok</title></item><item><title>");
    sRep('a', 1025);
    sPut("</title></item><item><title>later</title></item></channel></rss>");
    ck(eq(parseTag(&ar, g_src[0..g_len]), "FieldTooLong"), "oversized field whole feed error");

    // Item caps RSS/Atom 512 accepted, 513 rejected.
    const r512 = buildItems(false, 512);
    ar = std.arena.init(g_arena_buf[off..g_arena_buf.len]);
    const f512 = rss.parse(&ar, r512) catch @panic("rss 512 items");
    ck(f512.items.len == 512, "rss 512 items len");
    ck(eq(parseTag(&ar, buildItems(false, 513)), "TooManyItems"), "rss 513 items fails");
    ar = std.arena.init(g_arena_buf[off..g_arena_buf.len]);
    const a512 = rss.parse(&ar, buildItems(true, 512)) catch @panic("atom 512 entries");
    ck(a512.items.len == 512, "atom 512 entries len");
    ck(eq(parseTag(&ar, buildItems(true, 513)), "TooManyItems"), "atom 513 entries fails");

    // Init one allocation and item slice shape; sticky/terminal/feed-after-finish/finish idempotence.
    ar = std.arena.init(g_arena_buf[off..g_arena_buf.len]);
    var p = rss.init(&ar) catch @panic("init");
    ck(p.items.len == 512, "items slice len 512");
    ck(ar.used == 24576, "init one 24576B allocation");
    ck(p.count == 0 and p.kind == 0 and !p.finished, "init fields");
    ck(p.err == null, "init err null");
    ck(eq(feedTag(&p, "<rss version=\"2.0\"><channel><title>T</title><item><title>I</title></item></channel></rss>"), "OK"), "feed ok");
    ck(p.count == 1 and p.kind == 1, "feed materialized item/kind");
    const used_before = ar.used;
    const ffirst = rss.finish(&p) catch @panic("finish first");
    ck(ffirst.format == .rss2 and ffirst.items.len == 1 and eq(ffirst.title, "T") and eq(ffirst.items[0].title, "I"), "finish sealed feed");
    ck(ar.used == used_before, "finish no allocation");
    const fsecond = rss.finish(&p) catch @panic("finish second");
    ck(fsecond.format == .rss2 and fsecond.items.len == 1, "finish idempotent");
    ck(ar.used == used_before, "finish idempotent no allocation");
    ck(eq(feedTag(&p, "<rss/>"), "Malformed"), "feed after finish malformed");
    ck(eq(feedTag(&p, "<rss/>"), "Malformed"), "feed after finish sticky malformed");
    ck(eq(finishTag(&p), "Malformed"), "finish after invalid feed malformed");

    // Sticky error: first failure retained; later feed/finish unchanged; consumes nothing.
    ar = std.arena.init(g_arena_buf[off..g_arena_buf.len]);
    var p2 = rss.init(&ar) catch @panic("init2");
    ck(eq(feedTag(&p2, "<bad/>"), "UnsupportedRoot"), "first error unsupported root");
    const used_err = ar.used;
    ck(eq(feedTag(&p2, "<rss><channel><item><title>x</title></item></channel></rss>"), "UnsupportedRoot"), "sticky unsupported root");
    ck(eq(finishTag(&p2), "UnsupportedRoot"), "finish after error sticky");
    ck(ar.used == used_err and p2.count == 0, "error feed consumes nothing");

    // Parse wrapper inherits finish/empty behavior.
    ar = std.arena.init(g_arena_buf[off..g_arena_buf.len]);
    ck(eq(parseTag(&ar, ""), "UnsupportedRoot"), "parse empty inherits unsupported");

    // OOM on init with too-small arena, and field cap checked before arena allocation.
    var tiny: [0]u8 = undefined;
    var tar = std.arena.init(tiny[0..]);
    var init_oom = false;
    rss.init(&tar) catch |e| {
        if (e == error.OutOfMemory) init_oom = true;
    };
    ck(init_oom, "init tiny arena OOM");
    var parse_oom = false;
    rss.parse(&tar, "<rss/>") catch |e| {
        if (e == error.OutOfMemory) parse_oom = true;
    };
    ck(parse_oom, "parse tiny arena OOM");
    var exact = std.arena.init(g_arena_buf[off..off + 24576]);
    var p3 = rss.init(&exact) catch @panic("exact init");
    ck(exact.used == 24576, "exact init used");
    const big_title = buildRssField("title", 1025);
    ck(eq(feedTag(&p3, big_title), "FieldTooLong"), "field cap before arena alloc");

    if (g_fail == 0) {
        std.io.write("rss limits ok\n");
    } else {
        std.io.write("rss limits FAIL\n");
    }
}
