// stdlib_rss_dates_xmod — STDLIB std_rss published date fixture.
//
// Locally authored. Covers RSS pubDate RFC 1123 and Atom updated RFC 3339
// parsing, raw date preservation, defaults, malformed/out-of-range dates ->
// published_unix -1 (feed still valid). Expected stdout `rss dates ok\n`,
// rc 0.
const std = @import("std");
const rss = @import("std_rss.zig");

var g_arena_buf: [131072]u8 = undefined;
var g_doc: [4096]u8 = undefined;
var g_len: usize = 0;
var g_fail: u32 = 0;

fn resetDoc() void {
    g_len = 0;
}

fn put(s: []const u8) void {
    var i: usize = 0;
    while (i < s.len) : (i += 1) {
        g_doc[g_len] = s[i];
        g_len += 1;
    }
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

pub fn main() void {
    resetDoc();
    put("<rss version=\"2.0\"><channel><title>D</title>");
    put("<item><title>a</title><pubDate>Mon, 02 Jan 2006 15:04:05 GMT</pubDate></item>");
    put("<item><title>b</title><pubDate>Thu, 01 Jan 1970 00:00:00 GMT</pubDate></item>");
    put("<item><title>c</title><pubDate>Tue, 19 Jan 2038 03:14:07 GMT</pubDate></item>");
    put("<item><title>d</title><pubDate>Thu, 29 Feb 2024 12:34:56 GMT</pubDate></item>");
    put("<item><title>e</title><pubDate>not a date</pubDate></item>");
    put("<item><title>f</title><pubDate>Sat, 01 Jan 2100 00:00:00 GMT</pubDate></item>");
    put("<item><title>g</title></item><item><title>h</title><pubDate/></item>");
    put("</channel></rss>");
    var ar = std.arena.init(g_arena_buf[0..]);
    const rf = rss.parse(&ar, g_doc[0..g_len]) catch @panic("rss dates parse");
    ck(rf.items.len == 8, "rss date item count");
    ck(eq(rf.items[0].published_raw, "Mon, 02 Jan 2006 15:04:05 GMT") and rf.items[0].published_unix == 1136214245, "rss date modern");
    ck(eq(rf.items[1].published_raw, "Thu, 01 Jan 1970 00:00:00 GMT") and rf.items[1].published_unix == 0, "rss date epoch");
    ck(eq(rf.items[2].published_raw, "Tue, 19 Jan 2038 03:14:07 GMT") and rf.items[2].published_unix == 2147483647, "rss date max");
    ck(eq(rf.items[3].published_raw, "Thu, 29 Feb 2024 12:34:56 GMT") and rf.items[3].published_unix == 1709210096, "rss date leap");
    ck(eq(rf.items[4].published_raw, "not a date") and rf.items[4].published_unix == -1, "rss malformed date");
    ck(eq(rf.items[5].published_raw, "Sat, 01 Jan 2100 00:00:00 GMT") and rf.items[5].published_unix == -1, "rss out-of-range date");
    ck(eq(rf.items[6].published_raw, "") and rf.items[6].published_unix == -1, "rss missing date");
    ck(eq(rf.items[7].published_raw, "") and rf.items[7].published_unix == -1, "rss empty date");

    resetDoc();
    put("<feed xmlns=\"http://www.w3.org/2005/Atom\"><title>A</title>");
    put("<entry><title>a</title><updated>1970-01-01T00:00:00Z</updated></entry>");
    put("<entry><title>b</title><updated>2006-01-02T15:04:05.123456Z</updated></entry>");
    put("<entry><title>c</title><updated>2006-01-02T15:04:05+02:00</updated></entry>");
    put("<entry><title>d</title><updated>2006-01-02T15:04:05-05:00</updated></entry>");
    put("<entry><title>e</title><updated>2006-01-02t15:04:05z</updated></entry>");
    put("<entry><title>f</title><updated>2038-01-19T03:14:07Z</updated></entry>");
    put("<entry><title>g</title><updated>2006-01-02 15:04:05Z</updated></entry>");
    put("<entry><title>h</title><updated>1969-12-31T23:59:59Z</updated></entry>");
    put("<entry><title>i</title></entry></feed>");
    ar = std.arena.init(g_arena_buf[0..]);
    const af = rss.parse(&ar, g_doc[0..g_len]) catch @panic("atom dates parse");
    ck(af.items.len == 9, "atom date entry count");
    ck(eq(af.items[0].published_raw, "1970-01-01T00:00:00Z") and af.items[0].published_unix == 0, "atom date epoch");
    ck(eq(af.items[1].published_raw, "2006-01-02T15:04:05.123456Z") and af.items[1].published_unix == 1136214245, "atom date fraction");
    ck(eq(af.items[2].published_raw, "2006-01-02T15:04:05+02:00") and af.items[2].published_unix == 1136207045, "atom date plus offset");
    ck(eq(af.items[3].published_raw, "2006-01-02T15:04:05-05:00") and af.items[3].published_unix == 1136232245, "atom date minus offset");
    ck(eq(af.items[4].published_raw, "2006-01-02t15:04:05z") and af.items[4].published_unix == 1136214245, "atom date lower tz");
    ck(eq(af.items[5].published_raw, "2038-01-19T03:14:07Z") and af.items[5].published_unix == 2147483647, "atom date max");
    ck(eq(af.items[6].published_raw, "2006-01-02 15:04:05Z") and af.items[6].published_unix == -1, "atom malformed date");
    ck(eq(af.items[7].published_raw, "1969-12-31T23:59:59Z") and af.items[7].published_unix == -1, "atom before epoch");
    ck(eq(af.items[8].published_raw, "") and af.items[8].published_unix == -1, "atom missing date");

    if (g_fail == 0) {
        std.io.write("rss dates ok\n");
    } else {
        std.io.write("rss dates FAIL\n");
    }
}
