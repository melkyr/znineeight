// stdlib_flow_offset_xmod — STDLIB std_flow Unicode codepoint offset contract.
//
// Covers: UTF-8 multi-byte codepoint offsets (2/3/4-byte), lineOffset and
// offsetLine boundaries (block newline ownership, empty line owns its newline,
// pre internal newline, synthetic line offset/never returned, OOB/past-end
// clamping), offsets over rendered prefixes/ordinals/markers/placeholders, and
// offset restore on resize/measure/page.
//
// GREEN: deterministic stdout `flow offset ok\n` (RUNRC=0).
const std = @import("std");
const flow = @import("std_flow.zig");

var g_arena_buf: [262144]u8 = undefined;
var g_empty_spans: [0]flow.Span = undefined;
var g_empty_blocks: [0]flow.Block = undefined;
var g_empty_links: [0]flow.Link = undefined;
var g_linebuf: [2048]u8 = undefined;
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

fn lineCopy(l: flow.Line) []const u8 {
    var pos: usize = 0;
    var i: usize = 0;
    while (i < l.runs.len) : (i += 1) {
        const t = l.runs[i].text;
        var j: usize = 0;
        while (j < t.len) : (j += 1) {
            g_linebuf[pos] = t[j];
            pos += 1;
        }
    }
    return g_linebuf[0..pos];
}

fn contains(hay: []const u8, needle: []const u8) bool {
    if (needle.len == 0) return true;
    if (hay.len < needle.len) return false;
    var i: usize = 0;
    while (i + needle.len <= hay.len) : (i += 1) {
        var ok = true;
        var j: usize = 0;
        while (j < needle.len) : (j += 1) {
            if (hay[i + j] != needle[j]) {
                ok = false;
                break;
            }
        }
        if (ok) return true;
    }
    return false;
}

pub fn main() void {
    // 1. Empty document: layout empty, offset helpers safe, paginate one empty page.
    var empty_doc = flow.Doc{ .blocks = g_empty_blocks[0..], .links = g_empty_links[0..] };
    var ar = std.arena.init(g_arena_buf[0..]);
    const le = layoutOrPanic(empty_doc, 40, &ar);
    ck(le.len == 0, "empty doc layout");
    ck(flow.lineOffset(le, 0) == 0, "empty lineOffset");
    ck(flow.offsetLine(le, 0) == 0 and flow.offsetLine(le, 50) == 0, "empty offsetLine");
    const pe = paginateOrPanic(le, 10, &ar);
    ck(pe.len == 1, "empty doc one page");
    ck(pe[0].start_line == 0 and pe[0].end_line == 0, "empty page lines");
    ck(pe[0].start_offset == 0 and pe[0].end_offset == 0, "empty page offsets");

    // 2. Multi-byte UTF-8 codepoints across two blocks.
    var u_spans = [_]flow.Span{
        flow.Span{ .text = "a\xC3\xA9\xE2\x82\xAC\xF0\x9F\x98\x80", .style = .normal, .link_idx = flow.NO_LINK },
        flow.Span{ .text = "xyz", .style = .normal, .link_idx = flow.NO_LINK },
    };
    var u_blocks = [_]flow.Block{
        flow.Block{ .kind = .para, .spans = u_spans[0..1], .indent = 0, .ordinal = 0 },
        flow.Block{ .kind = .para, .spans = u_spans[1..2], .indent = 0, .ordinal = 0 },
    };
    var udoc = flow.Doc{ .blocks = u_blocks[0..], .links = g_empty_links[0..] };
    ar = std.arena.init(g_arena_buf[0..]);
    const lu = layoutOrPanic(udoc, 40, &ar);
    ck(lu.len == 3, "utf8 layout lines");
    ck((lu[1].flags & 0x20) != 0, "utf8 synthetic middle");
    ck(flow.lineOffset(lu, 0) == 0, "utf8 line0 start");
    ck(flow.lineOffset(lu, 1) == 5, "utf8 synthetic offset = next line start");
    ck(flow.lineOffset(lu, 2) == 5, "utf8 block1 start codepoint");
    ck(flow.lineOffset(lu, 3) == 9, "utf8 OOB clamps total");
    ck(flow.offsetLine(lu, 0) == 0, "utf8 offset0");
    ck(flow.offsetLine(lu, 1) == 0, "utf8 offset1 two-byte");
    ck(flow.offsetLine(lu, 2) == 0, "utf8 offset2 three-byte");
    ck(flow.offsetLine(lu, 3) == 0, "utf8 offset3 four-byte");
    ck(flow.offsetLine(lu, 4) == 0, "utf8 block0 newline owned by preceding");
    ck(flow.offsetLine(lu, 5) == 2, "utf8 block1 first char");
    ck(flow.offsetLine(lu, 8) == 2, "utf8 block1 newline");
    ck(flow.offsetLine(lu, 9) == 2, "utf8 offset past end -> last line");
    ck(flow.offsetLine(lu, 100) == 2, "utf8 far past end -> last line");
    var oi: u32 = 0;
    while (oi <= 12) : (oi += 1) {
        ck(flow.offsetLine(lu, oi) != 1, "offsetLine never returns synthetic");
    }

    // 3. Wrapped UTF-8 paragraph: offsets count codepoints, not bytes; soft
    // wrap separator remains in logical offset stream.
    var w_spans = [_]flow.Span{flow.Span{ .text = "\xC3\xA9\xC3\xA9\xC3\xA9\xC3\xA9 \xC3\xA9\xC3\xA9", .style = .normal, .link_idx = flow.NO_LINK }};
    var w_blocks = [_]flow.Block{flow.Block{ .kind = .para, .spans = w_spans[0..], .indent = 0, .ordinal = 0 }};
    var wdoc = flow.Doc{ .blocks = w_blocks[0..], .links = g_empty_links[0..] };
    ar = std.arena.init(g_arena_buf[0..]);
    const lw = layoutOrPanic(wdoc, 4, &ar);
    ck(lw.len == 2, "utf8 wrapped two lines");
    ck(flow.lineOffset(lw, 0) == 0, "utf8 wrapped line0 start");
    ck(flow.lineOffset(lw, 1) == 5, "utf8 wrapped line1 start includes space");
    ck(flow.lineOffset(lw, 2) == 8, "utf8 wrapped total codepoints");
    ck(flow.offsetLine(lw, 4) == 0, "utf8 wrapped dropped space owned by line0");
    ck(flow.offsetLine(lw, 5) == 1, "utf8 wrapped line1 start");
    ck(flow.offsetLine(lw, 7) == 1, "utf8 wrapped final newline");
    ck(flow.offsetLine(lw, 8) == 1, "utf8 wrapped past end");

    // 4. Empty paragraph owns its terminating newline; block boundary newline
    // belongs to preceding block.
    var e_spans = [_]flow.Span{
        flow.Span{ .text = "", .style = .normal, .link_idx = flow.NO_LINK },
        flow.Span{ .text = "x", .style = .normal, .link_idx = flow.NO_LINK },
    };
    var e_blocks = [_]flow.Block{
        flow.Block{ .kind = .para, .spans = e_spans[0..1], .indent = 0, .ordinal = 0 },
        flow.Block{ .kind = .para, .spans = e_spans[1..2], .indent = 0, .ordinal = 0 },
    };
    var edoc = flow.Doc{ .blocks = e_blocks[0..], .links = g_empty_links[0..] };
    ar = std.arena.init(g_arena_buf[0..]);
    const le2 = layoutOrPanic(edoc, 40, &ar);
    ck(le2.len == 3, "empty para layout");
    ck(flow.offsetLine(le2, 0) == 0, "empty line owns newline");
    ck(flow.offsetLine(le2, 1) == 2, "block after empty starts at 1");
    ck(flow.offsetLine(le2, 2) == 2, "last block newline");
    ck(flow.lineOffset(le2, 0) == 0 and flow.lineOffset(le2, 1) == 1 and flow.lineOffset(le2, 2) == 1, "empty para offsets");
    ck(flow.lineOffset(le2, 3) == 3, "empty para OOB total");

    var b_spans = [_]flow.Span{
        flow.Span{ .text = "abc", .style = .normal, .link_idx = flow.NO_LINK },
        flow.Span{ .text = "def", .style = .normal, .link_idx = flow.NO_LINK },
    };
    var b_blocks = [_]flow.Block{
        flow.Block{ .kind = .para, .spans = b_spans[0..1], .indent = 0, .ordinal = 0 },
        flow.Block{ .kind = .para, .spans = b_spans[1..2], .indent = 0, .ordinal = 0 },
    };
    var bdoc = flow.Doc{ .blocks = b_blocks[0..], .links = g_empty_links[0..] };
    ar = std.arena.init(g_arena_buf[0..]);
    const lb = layoutOrPanic(bdoc, 40, &ar);
    ck(flow.offsetLine(lb, 3) == 0, "block boundary newline belongs preceding block");
    ck(flow.offsetLine(lb, 4) == 2, "next block starts after newline");
    ck(flow.lineOffset(lb, 1) == 4 and flow.lineOffset(lb, 2) == 4, "synthetic start = next block");
    ck(flow.lineOffset(lb, 3) == 8, "block doc total");

    // 5. Pre internal newline offsets.
    var p_spans = [_]flow.Span{flow.Span{ .text = "a\nb", .style = .code, .link_idx = flow.NO_LINK }};
    var p_blocks = [_]flow.Block{flow.Block{ .kind = .pre, .spans = p_spans[0..], .indent = 0, .ordinal = 0 }};
    var pdoc = flow.Doc{ .blocks = p_blocks[0..], .links = g_empty_links[0..] };
    ar = std.arena.init(g_arena_buf[0..]);
    const lp = layoutOrPanic(pdoc, 40, &ar);
    ck(lp.len == 2, "pre offset lines");
    ck(flow.lineOffset(lp, 0) == 0 and flow.lineOffset(lp, 1) == 2 and flow.lineOffset(lp, 2) == 4, "pre offsets");
    ck(flow.offsetLine(lp, 0) == 0 and flow.offsetLine(lp, 1) == 0, "pre internal newline line0");
    ck(flow.offsetLine(lp, 2) == 1 and flow.offsetLine(lp, 3) == 1, "pre line1");
    ck(flow.offsetLine(lp, 4) == 1 and flow.offsetLine(lp, 200) == 1, "pre past end");

    // 6. Rendered prefixes/markers/placeholders participate in offset domain.
    var li_spans = [_]flow.Span{flow.Span{ .text = "ab", .style = .normal, .link_idx = flow.NO_LINK }};
    var li_blocks = [_]flow.Block{flow.Block{ .kind = .li, .spans = li_spans[0..], .indent = 0, .ordinal = 2 }};
    var ldoc = flow.Doc{ .blocks = li_blocks[0..], .links = g_empty_links[0..] };
    ar = std.arena.init(g_arena_buf[0..]);
    const lli = layoutOrPanic(ldoc, 40, &ar);
    ck(lineCopy(lli[0]).len == 5, "ordinal prefix in run");
    ck(flow.lineOffset(lli, 1) == 6, "ordinal prefix counts in offsets");
    ck(flow.offsetLine(lli, 5) == 0 and flow.offsetLine(lli, 6) == 0, "ordinal newline/past");

    var img_spans = [_]flow.Span{flow.Span{ .text = "cat", .style = .normal, .link_idx = flow.NO_LINK }};
    var img_blocks = [_]flow.Block{flow.Block{ .kind = .image, .spans = img_spans[0..], .indent = 0, .ordinal = 0 }};
    var idoc = flow.Doc{ .blocks = img_blocks[0..], .links = g_empty_links[0..] };
    ar = std.arena.init(g_arena_buf[0..]);
    const limg = layoutOrPanic(idoc, 40, &ar);
    ck(flow.lineOffset(limg, 1) == 13, "image placeholder counts in offsets");
    ck(flow.offsetLine(limg, 12) == 0 and flow.offsetLine(limg, 13) == 0, "image newline/past");

    var rule_blocks = [_]flow.Block{flow.Block{ .kind = .rule, .spans = g_empty_spans[0..], .indent = 0, .ordinal = 0 }};
    var rdoc = flow.Doc{ .blocks = rule_blocks[0..], .links = g_empty_links[0..] };
    ar = std.arena.init(g_arena_buf[0..]);
    const lrule = layoutOrPanic(rdoc, 5, &ar);
    ck(flow.lineOffset(lrule, 1) == 6, "rule dashes count in offsets");

    var links = [_]flow.Link{flow.Link{ .href = "u", .ordinal = 1 }};
    var lk_spans = [_]flow.Span{flow.Span{ .text = "x", .style = .link, .link_idx = 0 }};
    var lk_blocks = [_]flow.Block{flow.Block{ .kind = .para, .spans = lk_spans[0..], .indent = 0, .ordinal = 0 }};
    var lkdoc = flow.Doc{ .blocks = lk_blocks[0..], .links = links[0..] };
    ar = std.arena.init(g_arena_buf[0..]);
    const llk = layoutOrPanic(lkdoc, 40, &ar);
    ck(flow.lineOffset(llk, 1) == 6, "link marker counts in offsets");

    // 7. Soft-wrap collapsed whitespace ownership: multi-space gap >8 bytes,
    // tabs, and whitespace spanning multiple spans all contribute one logical
    // space to the offset stream.
    var gap_spans = [_]flow.Span{flow.Span{ .text = "alpha          beta", .style = .normal, .link_idx = flow.NO_LINK }};
    var gap_blocks = [_]flow.Block{flow.Block{ .kind = .para, .spans = gap_spans[0..], .indent = 0, .ordinal = 0 }};
    var gapdoc = flow.Doc{ .blocks = gap_blocks[0..], .links = g_empty_links[0..] };
    ar = std.arena.init(g_arena_buf[0..]);
    const lgap = layoutOrPanic(gapdoc, 5, &ar);
    ck(lgap.len == 2, "multi-space gap wraps two lines");
    ck(lineCopy(lgap[0]).len == 5 and contains(lineCopy(lgap[0]), "alpha"), "multi-space line0");
    ck(lineCopy(lgap[1]).len == 4 and contains(lineCopy(lgap[1]), "beta"), "multi-space line1");
    ck(flow.lineOffset(lgap, 1) == 6, "multi-space gap offsets line1");
    ck(flow.lineOffset(lgap, 2) == 11, "multi-space gap total");
    ck(flow.offsetLine(lgap, 5) == 0, "multi-space gap owned by line0");
    ck(flow.offsetLine(lgap, 6) == 1, "multi-space line1 start");

    var tab_spans = [_]flow.Span{flow.Span{ .text = "alpha\t\t\tbeta", .style = .normal, .link_idx = flow.NO_LINK }};
    var tab_blocks = [_]flow.Block{flow.Block{ .kind = .para, .spans = tab_spans[0..], .indent = 0, .ordinal = 0 }};
    var tabdoc = flow.Doc{ .blocks = tab_blocks[0..], .links = g_empty_links[0..] };
    ar = std.arena.init(g_arena_buf[0..]);
    const ltab = layoutOrPanic(tabdoc, 5, &ar);
    ck(ltab.len == 2, "tab gap wraps two lines");
    ck(flow.lineOffset(ltab, 1) == 6 and flow.lineOffset(ltab, 2) == 11, "tab gap offsets");
    ck(flow.offsetLine(ltab, 5) == 0 and flow.offsetLine(ltab, 6) == 1, "tab gap ownership");

    var msp_spans = [_]flow.Span{
        flow.Span{ .text = "alpha ", .style = .normal, .link_idx = flow.NO_LINK },
        flow.Span{ .text = "   ", .style = .normal, .link_idx = flow.NO_LINK },
        flow.Span{ .text = "beta", .style = .normal, .link_idx = flow.NO_LINK },
    };
    var msp_blocks = [_]flow.Block{flow.Block{ .kind = .para, .spans = msp_spans[0..], .indent = 0, .ordinal = 0 }};
    var mspdoc = flow.Doc{ .blocks = msp_blocks[0..], .links = g_empty_links[0..] };
    ar = std.arena.init(g_arena_buf[0..]);
    const lmsp = layoutOrPanic(mspdoc, 5, &ar);
    ck(lmsp.len == 2, "cross-span whitespace wraps two lines");
    ck(lineCopy(lmsp[0]).len == 5 and lineCopy(lmsp[1]).len == 4, "cross-span line text");
    ck(flow.lineOffset(lmsp, 1) == 6 and flow.lineOffset(lmsp, 2) == 11, "cross-span whitespace offsets");
    ck(flow.offsetLine(lmsp, 5) == 0 and flow.offsetLine(lmsp, 6) == 1, "cross-span whitespace ownership");

    // 8. Offset restore on resize/measure/page.
    var r_spans = [_]flow.Span{
        flow.Span{ .text = "alpha beta gamma delta epsilon zeta eta theta iota kappa lambda mu", .style = .normal, .link_idx = flow.NO_LINK },
        flow.Span{ .text = "TARGETWORD", .style = .normal, .link_idx = flow.NO_LINK },
    };
    var r_blocks = [_]flow.Block{
        flow.Block{ .kind = .para, .spans = r_spans[0..1], .indent = 0, .ordinal = 0 },
        flow.Block{ .kind = .para, .spans = r_spans[1..2], .indent = 0, .ordinal = 0 },
    };
    var rdoc2 = flow.Doc{ .blocks = r_blocks[0..], .links = g_empty_links[0..] };
    ar = std.arena.init(g_arena_buf[0..]);
    const l40 = layoutOrPanic(rdoc2, 40, &ar);
    const saved: u32 = 23; // start of "epsilon"
    const li40 = flow.offsetLine(l40, saved);
    ck(contains(lineCopy(l40[li40]), "epsilon"), "offset40 maps epsilon");
    var target_line: u32 = 0;
    var found_target = false;
    var ti: usize = 0;
    while (ti < l40.len) : (ti += 1) {
        if (l40[ti].block == 1 and (l40[ti].flags & 0x20) == 0) {
            target_line = @intCast(u32, ti);
            found_target = true;
            break;
        }
    }
    ck(found_target, "target line present");
    const target_off = flow.lineOffset(l40, target_line);
    const pages = paginateOrPanic(l40, 3, &ar);
    var found_page = false;
    var pi: usize = 0;
    while (pi < pages.len) : (pi += 1) {
        if (saved >= pages[pi].start_offset and saved < pages[pi].end_offset) {
            found_page = true;
            ck(flow.offsetLine(l40, saved) >= pages[pi].start_line and flow.offsetLine(l40, saved) < pages[pi].end_line, "page contains offset line");
        }
        // Page offsets match first/last non-synthetic lines.
        var first_l: u32 = pages[pi].start_line;
        var last_l: u32 = pages[pi].end_line;
        var has_content = false;
        var fl: u32 = pages[pi].start_line;
        while (fl < pages[pi].end_line) : (fl += 1) {
            const fx = l40[@intCast(usize, fl)].flags;
            if ((fx & 0x60) == 0) {
                if (!has_content) {
                    first_l = fl;
                    has_content = true;
                }
                last_l = fl;
            }
        }
        if (has_content) {
            ck(pages[pi].start_offset == flow.lineOffset(l40, first_l), "page start offset matches line");
            const after: u32 = last_l + 1;
            ck(pages[pi].end_offset == flow.lineOffset(l40, after), "page end offset matches line end");
        }
    }
    ck(found_page, "saved offset falls in a page");

    ar = std.arena.init(g_arena_buf[0..]);
    const l20 = layoutOrPanic(rdoc2, 20, &ar);
    ck(contains(lineCopy(l20[flow.offsetLine(l20, saved)]), "epsilon"), "offset restore width20");
    const t20 = flow.offsetLine(l20, target_off);
    ck(l20[t20].block == 1 and contains(lineCopy(l20[t20]), "TARGETWORD"), "block offset restore width20");

    ar = std.arena.init(g_arena_buf[0..]);
    const l60 = layoutOrPanic(rdoc2, 60, &ar);
    ck(contains(lineCopy(l60[flow.offsetLine(l60, saved)]), "epsilon"), "offset restore width60");
    const t60 = flow.offsetLine(l60, target_off);
    ck(l60[t60].block == 1 and contains(lineCopy(l60[t60]), "TARGETWORD"), "block offset restore width60");

    if (g_fail == 0) {
        std.io.write("flow offset ok\n");
    } else {
        std.io.write("flow offset FAIL\n");
    }
}
