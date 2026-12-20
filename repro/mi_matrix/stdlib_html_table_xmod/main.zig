// stdlib_html_table_xmod — std_html table linearization fixture.
//
// Covers unordered row/cell linearization, ` | ` separators, th/td inline
// content, omitted td/tr closes, nested table flattening, and pre-block row
// rendering through std_flow.
//
// GREEN: deterministic stdout `html table ok\n` (RUNRC=0).
const std = @import("std");
const flow = @import("std_flow.zig");
const html = @import("std_html.zig");

var g_arena_buf: [131072]u8 = undefined;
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

fn parseOrPanic(ar: *std.arena.Arena, src: []const u8) flow.Doc {
    const d = html.parse(ar, src) catch {
        @panic("html parse failed");
    };
    return d;
}

fn blockText(b: flow.Block, out: []u8) []const u8 {
    var n: usize = 0;
    var i: usize = 0;
    while (i < b.spans.len) : (i += 1) {
        const t = b.spans[i].text;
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

pub fn main() void {
    var ar = std.arena.init(g_arena_buf[0..]);
    var tb: [256]u8 = undefined;

    // 1. Basic row/table linearization.
    var d = parseOrPanic(&ar, "<table><tr><td>a</td><td>b</td></tr><tr><th>c</th><td><b>d</b></td></tr></table>");
    ck(d.blocks.len == 2, "table row count");
    ck(d.blocks[0].kind == .pre and eq(blockText(d.blocks[0], tb[0..]), "a | b"), "table row0");
    ck(d.blocks[1].kind == .pre and eq(blockText(d.blocks[1], tb[0..]), "c | d"), "table row1 inline style");

    // 2. Omitted td/tr closes and empty cells.
    ar = std.arena.init(g_arena_buf[0..]);
    d = parseOrPanic(&ar, "<table><tr><td>x<td><tr><td>z</table>");
    ck(d.blocks.len == 2, "omitted close row count");
    ck(eq(blockText(d.blocks[0], tb[0..]), "x | "), "omitted td empty cell");
    ck(eq(blockText(d.blocks[1], tb[0..]), "z"), "omitted tr row");

    // 3. Table row renders as pre block without wrapping.
    ar = std.arena.init(g_arena_buf[0..]);
    d = parseOrPanic(&ar, "<table><tr><td>a very long cell value</td><td>tail</td></tr></table>");
    const lines = flow.layout(d, 10, &ar) catch {
        @panic("layout table");
    };
    ck(lines.len == 1, "table pre row one line");
    ck(eq(blockText(d.blocks[0], tb[0..]), "a very long cell value | tail"), "table row text");

    // 4. Nested tables flattened recursively into the enclosing row block.
    ar = std.arena.init(g_arena_buf[0..]);
    d = parseOrPanic(&ar, "<table><tr><td>a<table><tr><td>b</td><td>c</td></tr></table></td><td>d</td></tr></table>");
    ck(d.blocks.len == 1, "nested table flat block count");
    const nt = blockText(d.blocks[0], tb[0..]);
    ck(contains(nt, "a") and contains(nt, "b | c") and contains(nt, "d"), "nested table linearized");

    if (g_fail == 0) {
        std.io.write("html table ok\n");
    } else {
        std.io.write("html table FAIL\n");
    }
}
