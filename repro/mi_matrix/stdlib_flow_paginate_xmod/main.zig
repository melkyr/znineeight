// stdlib_flow_paginate_xmod — STDLIB std_flow pagination/orphan contract.
//
// Covers: row boundaries, synthetic separator row consumption, pagebreak page
// split (exclude pagebreak line), consecutive pagebreak collapse, heading
// orphan movement (single-line heading moved to next page), multi-line heading
// kept together with a following body line, heading last doc allowed, and
// PageRange offsets (first/last non-synthetic line, end exclusive).
//
// GREEN: deterministic stdout `flow paginate ok\n` (RUNRC=0).
const std = @import("std");
const flow = @import("std_flow.zig");

var g_arena_buf: [262144]u8 = undefined;
var g_empty_spans: [0]flow.Span = undefined;
var g_empty_links: [0]flow.Link = undefined;
var g_fail: u32 = 0;

fn ck(cond: bool, what: []const u8) void {
    if (!cond) {
        g_fail += 1;
        @panic(what);
    }
}

fn layoutOrPanic(doc: flow.Doc, width: u16, ar: *std.arena.Arena) []flow.Line {
    var out: []flow.Line = undefined;
    out = flow.layout(doc, width, ar) catch |e| {
        @panic("layout failed");
    };
    return out;
}

fn paginateOrPanic(lines: []const flow.Line, rows: u16, ar: *std.arena.Arena) []flow.PageRange {
    var out: []flow.PageRange = undefined;
    out = flow.paginate(lines, rows, ar) catch |e| {
        @panic("paginate failed");
    };
    return out;
}

pub fn main() void {
    // 1. Row boundaries: 10 pre lines, rows=3 -> [0,3) [3,6) [6,9) [9,10).
    var pre_spans = [_]flow.Span{flow.Span{ .text = "l0\nl1\nl2\nl3\nl4\nl5\nl6\nl7\nl8\nl9", .style = .code, .link_idx = flow.NO_LINK }};
    var pre_blocks = [_]flow.Block{flow.Block{ .kind = .pre, .spans = pre_spans[0..], .indent = 0, .ordinal = 0 }};
    var pdoc = flow.Doc{ .blocks = pre_blocks[0..], .links = g_empty_links[0..] };
    var ar = std.arena.init(g_arena_buf[0..]);
    const lp = layoutOrPanic(pdoc, 40, &ar);
    ck(lp.len == 10, "pre 10 lines");
    const pages = paginateOrPanic(lp, 3, &ar);
    ck(pages.len == 4, "row boundary page count");
    ck(pages[0].start_line == 0 and pages[0].end_line == 3, "page0 lines");
    ck(pages[1].start_line == 3 and pages[1].end_line == 6, "page1 lines");
    ck(pages[2].start_line == 6 and pages[2].end_line == 9, "page2 lines");
    ck(pages[3].start_line == 9 and pages[3].end_line == 10, "page3 lines");
    ck(pages[0].start_offset == 0 and pages[0].end_offset == 9, "page0 offsets");
    ck(pages[1].start_offset == 9 and pages[1].end_offset == 18, "page1 offsets");
    ck(pages[2].start_offset == 18 and pages[2].end_offset == 27, "page2 offsets");
    ck(pages[3].start_offset == 27 and pages[3].end_offset == 30, "page3 offsets");

    // 2. Synthetic separator consumes one pager row and no offsets.
    var s1 = [_]flow.Span{flow.Span{ .text = "a", .style = .normal, .link_idx = flow.NO_LINK }};
    var s2 = [_]flow.Span{flow.Span{ .text = "b", .style = .normal, .link_idx = flow.NO_LINK }};
    var two_blocks = [_]flow.Block{
        flow.Block{ .kind = .para, .spans = s1[0..], .indent = 0, .ordinal = 0 },
        flow.Block{ .kind = .para, .spans = s2[0..], .indent = 0, .ordinal = 0 },
    };
    var twodoc = flow.Doc{ .blocks = two_blocks[0..], .links = g_empty_links[0..] };
    ar = std.arena.init(g_arena_buf[0..]);
    const lt = layoutOrPanic(twodoc, 20, &ar);
    ck(lt.len == 3 and (lt[1].flags & 0x20) != 0, "synthetic layout line");
    const pt = paginateOrPanic(lt, 2, &ar);
    ck(pt.len == 2, "synthetic consumes row page count");
    ck(pt[0].start_line == 0 and pt[0].end_line == 2, "synthetic page0 lines");
    ck(pt[1].start_line == 2 and pt[1].end_line == 3, "synthetic page1 lines");
    ck(pt[0].start_offset == 0 and pt[0].end_offset == 2, "synthetic page0 offsets");
    ck(pt[1].start_offset == 2 and pt[1].end_offset == 4, "synthetic page1 offsets");

    // 3. Pagebreak splits pages before its line (line excluded); consecutive
    // pagebreaks collapse; offsets stay continuous.
    var pb_blocks = [_]flow.Block{
        flow.Block{ .kind = .para, .spans = s1[0..], .indent = 0, .ordinal = 0 },
        flow.Block{ .kind = .pagebreak, .spans = g_empty_spans[0..], .indent = 0, .ordinal = 0 },
        flow.Block{ .kind = .para, .spans = s2[0..], .indent = 0, .ordinal = 0 },
    };
    var pbdoc = flow.Doc{ .blocks = pb_blocks[0..], .links = g_empty_links[0..] };
    ar = std.arena.init(g_arena_buf[0..]);
    const lpb = layoutOrPanic(pbdoc, 20, &ar);
    ck(lpb.len == 3 and (lpb[1].flags & 0x40) != 0, "pagebreak layout");
    const ppb = paginateOrPanic(lpb, 5, &ar);
    ck(ppb.len == 2, "pagebreak page count");
    ck(ppb[0].start_line == 0 and ppb[0].end_line == 1, "pagebreak page0 lines");
    ck(ppb[1].start_line == 2 and ppb[1].end_line == 3, "pagebreak page1 starts index+1");
    ck(ppb[0].start_offset == 0 and ppb[0].end_offset == 2, "pagebreak page0 offsets");
    ck(ppb[1].start_offset == 2 and ppb[1].end_offset == 4, "pagebreak page1 offsets");

    var pbc_blocks = [_]flow.Block{
        flow.Block{ .kind = .para, .spans = s1[0..], .indent = 0, .ordinal = 0 },
        flow.Block{ .kind = .pagebreak, .spans = g_empty_spans[0..], .indent = 0, .ordinal = 0 },
        flow.Block{ .kind = .pagebreak, .spans = g_empty_spans[0..], .indent = 0, .ordinal = 0 },
        flow.Block{ .kind = .para, .spans = s2[0..], .indent = 0, .ordinal = 0 },
    };
    var pbcdoc = flow.Doc{ .blocks = pbc_blocks[0..], .links = g_empty_links[0..] };
    ar = std.arena.init(g_arena_buf[0..]);
    const lpbc = layoutOrPanic(pbcdoc, 20, &ar);
    const ppbc = paginateOrPanic(lpbc, 5, &ar);
    ck(ppbc.len == 2, "consecutive pagebreak pagination");
    ck(ppbc[1].start_line == 2 and ppbc[1].end_line == 3, "consecutive pagebreak page1");

    // 4. Orphan single-line heading at page bottom moves to next page with body.
    var hp_spans = [_]flow.Span{
        flow.Span{ .text = "x", .style = .normal, .link_idx = flow.NO_LINK },
        flow.Span{ .text = "Title", .style = .strong, .link_idx = flow.NO_LINK },
        flow.Span{ .text = "body", .style = .normal, .link_idx = flow.NO_LINK },
    };
    var hp_blocks = [_]flow.Block{
        flow.Block{ .kind = .para, .spans = hp_spans[0..1], .indent = 0, .ordinal = 0 },
        flow.Block{ .kind = .h1, .spans = hp_spans[1..2], .indent = 0, .ordinal = 0 },
        flow.Block{ .kind = .para, .spans = hp_spans[2..3], .indent = 0, .ordinal = 0 },
    };
    var hpdoc = flow.Doc{ .blocks = hp_blocks[0..], .links = g_empty_links[0..] };
    ar = std.arena.init(g_arena_buf[0..]);
    const lhp = layoutOrPanic(hpdoc, 20, &ar);
    ck(lhp.len == 5, "heading doc layout lines");
    ck((lhp[2].flags & 0x07) == 1, "heading line level1");
    const php = paginateOrPanic(lhp, 3, &ar);
    ck(php.len == 2, "orphan heading page count");
    ck(php[0].start_line == 0 and php[0].end_line == 2, "orphan prev page excludes heading");
    ck(php[1].start_line == 2 and php[1].end_line == 5, "orphan heading moved next page");
    ck(php[0].start_offset == 0 and php[0].end_offset == 2, "orphan page0 offsets");
    ck(php[1].start_offset == 2 and php[1].end_offset == 13, "orphan page1 offsets");
    ck(php[1].end_line - 1 == 4, "heading not bottom line of its page");

    // 4b. Consecutive heading blocks: next heading is not body, so the earlier
    // heading must move to a page that also contains a non-heading body line.
    var ch_spans = [_]flow.Span{
        flow.Span{ .text = "intro", .style = .normal, .link_idx = flow.NO_LINK },
        flow.Span{ .text = "One", .style = .strong, .link_idx = flow.NO_LINK },
        flow.Span{ .text = "Two", .style = .strong, .link_idx = flow.NO_LINK },
        flow.Span{ .text = "body", .style = .normal, .link_idx = flow.NO_LINK },
    };
    var ch_blocks = [_]flow.Block{
        flow.Block{ .kind = .para, .spans = ch_spans[0..1], .indent = 0, .ordinal = 0 },
        flow.Block{ .kind = .h1, .spans = ch_spans[1..2], .indent = 0, .ordinal = 0 },
        flow.Block{ .kind = .h2, .spans = ch_spans[2..3], .indent = 0, .ordinal = 0 },
        flow.Block{ .kind = .para, .spans = ch_spans[3..4], .indent = 0, .ordinal = 0 },
    };
    var chdoc = flow.Doc{ .blocks = ch_blocks[0..], .links = g_empty_links[0..] };
    ar = std.arena.init(g_arena_buf[0..]);
    const lch = layoutOrPanic(chdoc, 20, &ar);
    ck(lch.len == 7, "consecutive heading layout lines");
    ck((lch[2].flags & 0x07) == 1 and (lch[4].flags & 0x07) == 2, "consecutive heading levels");
    const pch = paginateOrPanic(lch, 5, &ar);
    ck(pch.len == 2, "consecutive heading page count");
    ck(pch[0].start_line == 0 and pch[0].end_line == 2, "consecutive heading prior page");
    ck(pch[1].start_line == 2 and pch[1].end_line == 7, "consecutive headings with body page");
    ck((lch[6].flags & 0x07) == 0, "body line follows headings on page");
    ck(pch[0].start_offset == 0 and pch[0].end_offset == 6, "consecutive heading page0 offsets");
    ck(pch[1].start_offset == 6 and pch[1].end_offset == 19, "consecutive heading page1 offsets");

    // 5. Multi-line heading kept together + requires following body same page.
    var mh_spans = [_]flow.Span{
        flow.Span{ .text = "p", .style = .normal, .link_idx = flow.NO_LINK },
        flow.Span{ .text = "aaaaaa bbbbbb", .style = .normal, .link_idx = flow.NO_LINK },
        flow.Span{ .text = "body", .style = .normal, .link_idx = flow.NO_LINK },
    };
    var mh_blocks = [_]flow.Block{
        flow.Block{ .kind = .para, .spans = mh_spans[0..1], .indent = 0, .ordinal = 0 },
        flow.Block{ .kind = .h2, .spans = mh_spans[1..2], .indent = 0, .ordinal = 0 },
        flow.Block{ .kind = .para, .spans = mh_spans[2..3], .indent = 0, .ordinal = 0 },
    };
    var mhdoc = flow.Doc{ .blocks = mh_blocks[0..], .links = g_empty_links[0..] };
    ar = std.arena.init(g_arena_buf[0..]);
    const lmh = layoutOrPanic(mhdoc, 6, &ar);
    ck(lmh.len == 6, "multiline heading layout lines");
    ck((lmh[2].flags & 0x07) == 2 and (lmh[3].flags & 0x07) == 2, "both heading lines level2");
    const pmh = paginateOrPanic(lmh, 4, &ar);
    ck(pmh.len == 2, "multiline heading page count");
    ck(pmh[0].start_line == 0 and pmh[0].end_line == 2, "multiline heading moved whole");
    ck(pmh[1].start_line == 2 and pmh[1].end_line == 6, "multiline heading + body same page");

    // 6. Heading as last line of document allowed at page bottom.
    var last_spans = [_]flow.Span{
        flow.Span{ .text = "x", .style = .normal, .link_idx = flow.NO_LINK },
        flow.Span{ .text = "Last", .style = .normal, .link_idx = flow.NO_LINK },
    };
    var last_blocks = [_]flow.Block{
        flow.Block{ .kind = .para, .spans = last_spans[0..1], .indent = 0, .ordinal = 0 },
        flow.Block{ .kind = .h3, .spans = last_spans[1..2], .indent = 0, .ordinal = 0 },
    };
    var lastdoc = flow.Doc{ .blocks = last_blocks[0..], .links = g_empty_links[0..] };
    ar = std.arena.init(g_arena_buf[0..]);
    const llast = layoutOrPanic(lastdoc, 20, &ar);
    const plast = paginateOrPanic(llast, 3, &ar);
    ck(plast.len == 1, "last heading doc single page");
    ck(plast[0].start_line == 0 and plast[0].end_line == 3, "last heading stays at bottom");
    var only_h = [_]flow.Block{flow.Block{ .kind = .h4, .spans = last_spans[1..2], .indent = 0, .ordinal = 0 }};
    var ohdoc = flow.Doc{ .blocks = only_h[0..], .links = g_empty_links[0..] };
    ar = std.arena.init(g_arena_buf[0..]);
    const loh = layoutOrPanic(ohdoc, 20, &ar);
    const poh = paginateOrPanic(loh, 1, &ar);
    ck(poh.len == 1 and poh[0].start_line == 0 and poh[0].end_line == 1, "single heading doc rows1");

    if (g_fail == 0) {
        std.io.write("flow paginate ok\n");
    } else {
        std.io.write("flow paginate FAIL\n");
    }
}
