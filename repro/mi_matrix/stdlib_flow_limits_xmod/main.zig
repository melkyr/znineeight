// stdlib_flow_limits_xmod — STDLIB std_flow caps/error/limit fixture.
//
// Pins: FlowError exact members; blocks cap 4096 (4097 -> TooManyBlocks),
// total logical text cap 262144 bytes (262145 -> TextTooLong, 262144 fits),
// lines cap 16384 (TooManyLines for layout and paginate), cap checks before
// allocation (tiny arena still reports cap error), and OOM mapping.
//
// GREEN: deterministic stdout `flow limits ok\n` (RUNRC=0).
const std = @import("std");
const flow = @import("std_flow.zig");

var g_blocks: [4097]flow.Block = undefined;
var g_big: [262145]u8 = undefined;
var g_many_lines: [16385]flow.Line = undefined;
var g_empty_spans: [0]flow.Span = undefined;
var g_empty_runs: [0]flow.Run = undefined;
var g_empty_links: [0]flow.Link = undefined;
var g_arena_buf: [1024]u8 = undefined;
var g_fail: u32 = 0;

fn ck(cond: bool, what: []const u8) void {
    if (!cond) {
        g_fail += 1;
        @panic(what);
    }
}

fn layoutTag(doc: flow.Doc, width: u16, ar: *std.arena.Arena) []const u8 {
    const r = flow.layout(doc, width, ar) catch |e| {
        if (e == error.TooManyBlocks) return "TooManyBlocks";
        if (e == error.TooManyLines) return "TooManyLines";
        if (e == error.TextTooLong) return "TextTooLong";
        if (e == error.OutOfMemory) return "OutOfMemory";
        return "Other";
    };
    _ = r;
    return "OK";
}

fn paginateTag(lines: []const flow.Line, rows: u16, ar: *std.arena.Arena) []const u8 {
    const r = flow.paginate(lines, rows, ar) catch |e| {
        if (e == error.TooManyBlocks) return "TooManyBlocks";
        if (e == error.TooManyLines) return "TooManyLines";
        if (e == error.TextTooLong) return "TextTooLong";
        if (e == error.OutOfMemory) return "OutOfMemory";
        return "Other";
    };
    _ = r;
    return "OK";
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
    // Fill 262145-byte big span buffer and 4097 empty blocks.
    var i: usize = 0;
    while (i < g_big.len) : (i += 1) {
        g_big[i] = 'a';
    }
    i = 0;
    while (i < g_blocks.len) : (i += 1) {
        g_blocks[i] = flow.Block{ .kind = .para, .spans = g_empty_spans[0..], .indent = 0, .ordinal = 0 };
    }

    // 1. Blocks cap: 4097 blocks -> TooManyBlocks before allocation.
    var bdoc = flow.Doc{ .blocks = g_blocks[0..4097], .links = g_empty_links[0..] };
    var tiny: [0]u8 = undefined;
    var tar = std.arena.init(tiny[0..]);
    ck(eq(layoutTag(bdoc, 60, &tar), "TooManyBlocks"), "4097 blocks cap");

    // 2. Total logical text cap: 262145 bytes -> TextTooLong before allocation.
    var big_sp = [_]flow.Span{flow.Span{ .text = g_big[0..262145], .style = .normal, .link_idx = flow.NO_LINK }};
    var big_blk = [_]flow.Block{flow.Block{ .kind = .para, .spans = big_sp[0..], .indent = 0, .ordinal = 0 }};
    var bigdoc = flow.Doc{ .blocks = big_blk[0..], .links = g_empty_links[0..] };
    tar = std.arena.init(tiny[0..]);
    ck(eq(layoutTag(bigdoc, 60, &tar), "TextTooLong"), "262145 text cap");

    // Document-order cap precedence (GC5): first block exceeds text cap while
    // block count also exceeds 4096 -> TextTooLong wins.
    g_blocks[0] = flow.Block{ .kind = .para, .spans = big_sp[0..], .indent = 0, .ordinal = 0 };
    var prec_textdoc = flow.Doc{ .blocks = g_blocks[0..4097], .links = g_empty_links[0..] };
    tar = std.arena.init(tiny[0..]);
    ck(eq(layoutTag(prec_textdoc, 60, &tar), "TextTooLong"), "text cap before block cap");

    // Early block emits > lines cap before a later block exceeds text cap ->
    // TooManyLines wins in document order.
    var prec_spans = [_]flow.Span{
        flow.Span{ .text = g_big[0..20000], .style = .normal, .link_idx = flow.NO_LINK },
        flow.Span{ .text = g_big[0..262145], .style = .normal, .link_idx = flow.NO_LINK },
    };
    var prec_blocks = [_]flow.Block{
        flow.Block{ .kind = .para, .spans = prec_spans[0..1], .indent = 0, .ordinal = 0 },
        flow.Block{ .kind = .para, .spans = prec_spans[1..2], .indent = 0, .ordinal = 0 },
    };
    var prec_linedoc = flow.Doc{ .blocks = prec_blocks[0..], .links = g_empty_links[0..] };
    tar = std.arena.init(tiny[0..]);
    ck(eq(layoutTag(prec_linedoc, 1, &tar), "TooManyLines"), "line cap before later text cap");

    // 262144 bytes fits (exact cap) when lines/block caps are respected.
    var fit_sp = [_]flow.Span{flow.Span{ .text = g_big[0..262144], .style = .normal, .link_idx = flow.NO_LINK }};
    var fit_blk = [_]flow.Block{flow.Block{ .kind = .para, .spans = fit_sp[0..], .indent = 0, .ordinal = 0 }};
    var fitdoc = flow.Doc{ .blocks = fit_blk[0..], .links = g_empty_links[0..] };
    var ar = std.arena.init(g_arena_buf[0..]);
    const fit_lines = flow.layout(fitdoc, 60000, &ar) catch |e| {
        @panic("262144 text should fit");
    };
    ck(fit_lines.len == 5, "262144 text wraps to 5 lines");

    // 3. Lines cap: 4096 blocks x 10 one-char lines + separators > 16384.
    var ten_span = [_]flow.Span{flow.Span{ .text = "abcdefghij", .style = .normal, .link_idx = flow.NO_LINK }};
    i = 0;
    while (i < 4096) : (i += 1) {
        g_blocks[i] = flow.Block{ .kind = .para, .spans = ten_span[0..], .indent = 0, .ordinal = 0 };
    }
    var ldoc = flow.Doc{ .blocks = g_blocks[0..4096], .links = g_empty_links[0..] };
    tar = std.arena.init(tiny[0..]);
    ck(eq(layoutTag(ldoc, 1, &tar), "TooManyLines"), "layout lines cap");

    // 4. Paginate lines cap 16385 -> TooManyLines before allocation.
    i = 0;
    while (i < g_many_lines.len) : (i += 1) {
        g_many_lines[i] = flow.Line{ .runs = g_empty_runs[0..], .block = 0, .flags = 0 };
    }
    tar = std.arena.init(tiny[0..]);
    ck(eq(paginateTag(g_many_lines[0..16385], 20, &tar), "TooManyLines"), "paginate lines cap");

    // 5. OOM mapping: valid doc with zero-capacity arena.
    var ok_sp = [_]flow.Span{flow.Span{ .text = "hello", .style = .normal, .link_idx = flow.NO_LINK }};
    var ok_blk = [_]flow.Block{flow.Block{ .kind = .para, .spans = ok_sp[0..], .indent = 0, .ordinal = 0 }};
    var okdoc = flow.Doc{ .blocks = ok_blk[0..], .links = g_empty_links[0..] };
    tar = std.arena.init(tiny[0..]);
    ck(eq(layoutTag(okdoc, 60, &tar), "OutOfMemory"), "layout OOM");
    var empty_lines: [0]flow.Line = undefined;
    tar = std.arena.init(tiny[0..]);
    ck(eq(paginateTag(empty_lines[0..], 10, &tar), "OutOfMemory"), "paginate OOM");

    if (g_fail == 0) {
        std.io.write("flow limits ok\n");
    } else {
        std.io.write("flow limits FAIL\n");
    }
}
