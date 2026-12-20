// stdlib_html_flow_xmod — std_html -> std_flow integration fixture.
//
// Parses a mixed HTML fragment and lays it out/paginates with std_flow:
// heading flags, link marker numbering, list hanging prefix, pre no-wrap,
// table row pre block, image placeholder, pagination offsets.
//
// GREEN: deterministic stdout `html flow ok\n` (RUNRC=0).
const std = @import("std");
const flow = @import("std_flow.zig");
const html = @import("std_html.zig");

var g_arena_buf: [262144]u8 = undefined;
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

fn lineText(l: flow.Line, out: []u8) []const u8 {
    var n: usize = 0;
    var i: usize = 0;
    while (i < l.runs.len) : (i += 1) {
        const t = l.runs[i].text;
        var j: usize = 0;
        while (j < t.len) : (j += 1) {
            if (n < out.len) {
                out[n] = t[j];
                n += 1;
            }
        }
    }
    return out[0..n];
}

fn contains(hay: []const u8, needle: []const u8) bool {
    if (needle.len == 0) return true;
    if (needle.len > hay.len) return false;
    var i: usize = 0;
    while (i + needle.len <= hay.len) : (i += 1) {
        var j: usize = 0;
        while (j < needle.len) : (j += 1) {
            if (hay[i + j] != needle[j]) break;
        }
        if (j == needle.len) return true;
    }
    return false;
}

fn hasLine(lines: []const flow.Line, want: []const u8) bool {
    var tbuf: [256]u8 = undefined;
    var i: usize = 0;
    while (i < lines.len) : (i += 1) {
        if (eq(lineText(lines[i], tbuf[0..]), want)) return true;
    }
    return false;
}

fn hasLineContains(lines: []const flow.Line, want: []const u8) bool {
    var tbuf: [256]u8 = undefined;
    var i: usize = 0;
    while (i < lines.len) : (i += 1) {
        if (contains(lineText(lines[i], tbuf[0..]), want)) return true;
    }
    return false;
}

pub fn main() void {
    const src = "<h1>Title</h1><p>Read <a href=\"http://x/1\">this</a> and <em>that</em>.</p><ol start=\"2\"><li>first</li><li>second</li></ol><pre>line one\nline two</pre><table><tr><td>a</td><td>b</td></tr></table><img alt=\"pic\">";
    var ar = std.arena.init(g_arena_buf[0..]);
    const doc = html.parse(&ar, src) catch {
        @panic("html flow parse");
    };
    ck(doc.blocks.len == 7, "integration block count");
    ck(doc.links.len == 1 and doc.links[0].ordinal == 1, "integration link");

    const lines = flow.layout(doc, 30, &ar) catch {
        @panic("integration layout");
    };
    var tbuf: [256]u8 = undefined;
    ck((lines[0].flags & 0x07) == 1, "integration h1 flag");
    ck(hasLine(lines, "Title"), "integration h1 text");
    ck(hasLineContains(lines, "[1] this"), "integration link marker/styles");
    ck(hasLine(lines, "  2. first"), "integration ol start");
    ck(hasLine(lines, "  3. second"), "integration ol increment");
    ck(hasLine(lines, "line one"), "integration pre line1");
    ck(hasLine(lines, "line two"), "integration pre line2");
    ck(hasLine(lines, "a | b"), "integration table row");
    ck(hasLine(lines, "[image: pic]"), "integration image");

    const pages = flow.paginate(lines, 4, &ar) catch {
        @panic("integration paginate");
    };
    ck(pages.len >= 2, "integration paginate pages");
    ck(pages[0].start_line == 0 and pages[0].start_offset == 0, "integration page0");
    ck(pages[pages.len - 1].end_line == @intCast(u32, lines.len), "integration last page end");
    var pi: usize = 1;
    while (pi < pages.len) : (pi += 1) {
        ck(pages[pi].start_line >= pages[pi - 1].end_line, "integration page order");
        ck(pages[pi].start_offset >= pages[pi - 1].start_offset, "integration offset order");
    }
    var off: u32 = 0;
    while (off < 200) : (off += 20) {
        const l = flow.offsetLine(lines, off);
        _ = flow.lineOffset(lines, l);
    }

    if (g_fail == 0) {
        std.io.write("html flow ok\n");
    } else {
        std.io.write("html flow FAIL\n");
    }
}
