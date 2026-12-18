// stdlib_flow_wrap_xmod — STDLIB std_flow layout wrapping contract fixture.
//
// Covers: 60/76/100 wrapping, whitespace collapse/tab->space/trailing trim,
// hard-break long words, hanging ordered/unordered list indents, quote indent,
// pre no-wrap with internal newlines/tabs, h1-h6 flags mapping, rule/image
// placeholders, pagebreak lines/collapse/start-end ignore, synthetic paragraph
// separators (no offsets), link markers/numbering, ordinal prefixes, style
// preservation, and Run.text aliasing of Doc span text.
//
// GREEN: deterministic stdout `flow wrap ok\n` (RUNRC=0).
const std = @import("std");
const flow = @import("std_flow.zig");

var g_arena_buf: [262144]u8 = undefined;
var g_words: [256]u8 = undefined;
var g_empty_spans: [0]flow.Span = undefined;
var g_empty_links: [0]flow.Link = undefined;
var g_fail: u32 = 0;

fn ck(cond: bool, what: []const u8) void {
    if (!cond) {
        g_fail += 1;
        @panic(what);
    }
}

fn lineTotal(l: flow.Line) usize {
    var total: usize = 0;
    var i: usize = 0;
    while (i < l.runs.len) : (i += 1) {
        total += l.runs[i].text.len;
    }
    return total;
}

fn lineMatches(l: flow.Line, want: []const u8) bool {
    if (lineTotal(l) != want.len) return false;
    var pos: usize = 0;
    var i: usize = 0;
    while (i < l.runs.len) : (i += 1) {
        const t = l.runs[i].text;
        var j: usize = 0;
        while (j < t.len) : (j += 1) {
            if (t[j] != want[pos]) return false;
            pos += 1;
        }
    }
    return true;
}

fn hasStyle(l: flow.Line, st: flow.Style) bool {
    var i: usize = 0;
    while (i < l.runs.len) : (i += 1) {
        if (l.runs[i].style == st) return true;
    }
    return false;
}

fn hasLink(l: flow.Line, idx: u16) bool {
    var i: usize = 0;
    while (i < l.runs.len) : (i += 1) {
        if (l.runs[i].link_idx == idx) return true;
    }
    return false;
}

fn layoutOrPanic(doc: flow.Doc, width: u16, ar: *std.arena.Arena) []flow.Line {
    var out: []flow.Line = undefined;
    out = flow.layout(doc, width, ar) catch |e| {
        @panic("layout failed");
    };
    return out;
}

fn buildWords() []const u8 {
    var pos: usize = 0;
    var w: usize = 0;
    while (w < 20) : (w += 1) {
        if (w > 0) {
            g_words[pos] = ' ';
            pos += 1;
        }
        var j: usize = 0;
        while (j < 10) : (j += 1) {
            g_words[pos] = @intCast(u8, 97 + @intCast(u32, j));
            pos += 1;
        }
    }
    return g_words[0..pos];
}

pub fn main() void {
    // 1. Width wrapping goldens at 60/76/100 columns (20 x 10-char words).
    const text = buildWords();
    var sp = [_]flow.Span{flow.Span{ .text = text, .style = .normal, .link_idx = flow.NO_LINK }};
    var blk = [_]flow.Block{flow.Block{ .kind = .para, .spans = sp[0..], .indent = 0, .ordinal = 0 }};
    var doc = flow.Doc{ .blocks = blk[0..], .links = g_empty_links[0..] };

    var ar = std.arena.init(g_arena_buf[0..]);
    const l60 = layoutOrPanic(doc, 60, &ar);
    ck(l60.len == 4, "width60 line count");
    ck(lineTotal(l60[0]) == 54 and lineTotal(l60[1]) == 54, "width60 line lengths");
    ck(lineTotal(l60[2]) == 54 and lineTotal(l60[3]) == 54, "width60 tail lengths");
    ck(lineMatches(l60[0], "abcdefghij abcdefghij abcdefghij abcdefghij abcdefghij"), "width60 first line");
    ck((l60[0].flags & 0x08) != 0 and (l60[1].flags & 0x08) == 0, "width60 first_of_block");
    ck((l60[0].flags & 0x07) == 0, "normal heading level zero");
    ck(flow.FLAG_LOGICAL_WRAP_SPACE == 0x80, "public logical wrap-space flag value");
    ck((l60[0].flags & flow.FLAG_LOGICAL_WRAP_SPACE) != 0, "wrapped line carries bit7");
    ck((l60[3].flags & flow.FLAG_LOGICAL_WRAP_SPACE) == 0, "unwrapped last line lacks bit7");
    ck(l60[0].block == 0 and l60[3].block == 0, "block metadata");
    var baseptr: usize = @ptrToInt(text.ptr);
    var endptr: usize = baseptr + text.len;
    var rp0: usize = @ptrToInt(l60[0].runs[0].text.ptr);
    ck(rp0 >= baseptr and rp0 + l60[0].runs[0].text.len <= endptr, "run aliases span text");

    ar = std.arena.init(g_arena_buf[0..]);
    const l76 = layoutOrPanic(doc, 76, &ar);
    ck(l76.len == 3, "width76 line count");
    ck(lineTotal(l76[0]) == 76 and lineTotal(l76[1]) == 76 and lineTotal(l76[2]) == 65, "width76 line lengths");
    ck(lineMatches(l76[0], "abcdefghij abcdefghij abcdefghij abcdefghij abcdefghij abcdefghij abcdefghij"), "width76 first line");

    ar = std.arena.init(g_arena_buf[0..]);
    const l100 = layoutOrPanic(doc, 100, &ar);
    ck(l100.len == 3, "width100 line count");
    ck(lineTotal(l100[0]) == 98 and lineTotal(l100[1]) == 98 and lineTotal(l100[2]) == 21, "width100 line lengths");

    // 2. Hanging ordered list: first line at indent, continuation indent+1.
    var lsp = [_]flow.Span{flow.Span{ .text = "alpha beta gamma delta", .style = .normal, .link_idx = flow.NO_LINK }};
    var lblk = [_]flow.Block{flow.Block{ .kind = .li, .spans = lsp[0..], .indent = 1, .ordinal = 3 }};
    var ldoc = flow.Doc{ .blocks = lblk[0..], .links = g_empty_links[0..] };
    ar = std.arena.init(g_arena_buf[0..]);
    const lli = layoutOrPanic(ldoc, 12, &ar);
    ck(lli.len == 4, "ordered hanging line count");
    ck(lineMatches(lli[0], "  3. alpha"), "ordered first line");
    ck(lineMatches(lli[1], "    beta") and lineMatches(lli[2], "    gamma") and lineMatches(lli[3], "    delta"), "ordered continuation indent");

    // Unordered list ordinal==0 -> "* " prefix.
    var usp = [_]flow.Span{flow.Span{ .text = "one two three", .style = .normal, .link_idx = flow.NO_LINK }};
    var ublk = [_]flow.Block{flow.Block{ .kind = .li, .spans = usp[0..], .indent = 0, .ordinal = 0 }};
    var udoc = flow.Doc{ .blocks = ublk[0..], .links = g_empty_links[0..] };
    ar = std.arena.init(g_arena_buf[0..]);
    const lul = layoutOrPanic(udoc, 10, &ar);
    ck(lul.len == 2, "unordered hanging line count");
    ck(lineMatches(lul[0], "* one two"), "unordered first line");
    ck(lineMatches(lul[1], "  three"), "unordered continuation indent");

    // 3. Quote indent +1 unit (2 spaces).
    var qsp = [_]flow.Span{flow.Span{ .text = "abc def ghi", .style = .normal, .link_idx = flow.NO_LINK }};
    var qblk = [_]flow.Block{flow.Block{ .kind = .quote, .spans = qsp[0..], .indent = 0, .ordinal = 0 }};
    var qdoc = flow.Doc{ .blocks = qblk[0..], .links = g_empty_links[0..] };
    ar = std.arena.init(g_arena_buf[0..]);
    const lq = layoutOrPanic(qdoc, 8, &ar);
    ck(lq.len == 3, "quote line count");
    ck(lineMatches(lq[0], "  abc") and lineMatches(lq[1], "  def") and lineMatches(lq[2], "  ghi"), "quote indent");

    // 4. Pre: no collapse, no wrap, internal newlines and tabs preserved.
    var psp = [_]flow.Span{flow.Span{ .text = "line one is much longer than width\nsecond\tline", .style = .code, .link_idx = flow.NO_LINK }};
    var pblk = [_]flow.Block{flow.Block{ .kind = .pre, .spans = psp[0..], .indent = 0, .ordinal = 0 }};
    var pdoc = flow.Doc{ .blocks = pblk[0..], .links = g_empty_links[0..] };
    ar = std.arena.init(g_arena_buf[0..]);
    const lp = layoutOrPanic(pdoc, 5, &ar);
    ck(lp.len == 2, "pre line count");
    ck(lineMatches(lp[0], "line one is much longer than width"), "pre no wrap line0");
    ck(lineMatches(lp[1], "second\tline"), "pre preserves tab line1");
    ck((lp[0].flags & 0x10) != 0 and (lp[1].flags & 0x10) != 0, "pre flag both lines");
    ck((lp[0].flags & 0x08) != 0 and (lp[1].flags & 0x08) == 0, "pre first_of_block only first");
    ck(hasStyle(lp[0], .code), "pre style preserved");

    // 5. h1-h6 mapping to Line.flags heading level bits 0..2.
    var hspans: [6]flow.Span = undefined;
    var hblocks: [6]flow.Block = undefined;
    var hb: usize = 0;
    while (hb < 6) : (hb += 1) {
        hspans[hb] = flow.Span{ .text = "head", .style = .normal, .link_idx = flow.NO_LINK };
        if (hb == 0) hblocks[hb] = flow.Block{ .kind = .h1, .spans = hspans[hb..hb + 1], .indent = 0, .ordinal = 0 };
        if (hb == 1) hblocks[hb] = flow.Block{ .kind = .h2, .spans = hspans[hb..hb + 1], .indent = 0, .ordinal = 0 };
        if (hb == 2) hblocks[hb] = flow.Block{ .kind = .h3, .spans = hspans[hb..hb + 1], .indent = 0, .ordinal = 0 };
        if (hb == 3) hblocks[hb] = flow.Block{ .kind = .h4, .spans = hspans[hb..hb + 1], .indent = 0, .ordinal = 0 };
        if (hb == 4) hblocks[hb] = flow.Block{ .kind = .h5, .spans = hspans[hb..hb + 1], .indent = 0, .ordinal = 0 };
        if (hb == 5) hblocks[hb] = flow.Block{ .kind = .h6, .spans = hspans[hb..hb + 1], .indent = 0, .ordinal = 0 };
    }
    var hdoc = flow.Doc{ .blocks = hblocks[0..], .links = g_empty_links[0..] };
    ar = std.arena.init(g_arena_buf[0..]);
    const lh = layoutOrPanic(hdoc, 20, &ar);
    ck(lh.len == 11, "heading+separator line count");
    var hk: usize = 0;
    while (hk < 6) : (hk += 1) {
        const li = hk * 2;
        ck((lh[li].flags & 0x07) == @intCast(u8, hk + 1), "heading level bits");
        ck((lh[li].flags & 0x08) != 0, "heading first_of_block");
        ck(lh[li].block == @intCast(u32, hk), "heading block index");
        ck(lineMatches(lh[li], "head"), "heading text");
        if (hk < 5) {
            ck((lh[li + 1].flags & 0x20) != 0, "synthetic separator flag");
            ck(lh[li + 1].runs.len == 0, "synthetic separator no runs");
        }
    }

    // 6. Rule (one line of '-' to measure), image placeholder, alt/no-alt.
    var isp = [_]flow.Span{flow.Span{ .text = "cat", .style = .normal, .link_idx = flow.NO_LINK }};
    var rblk = [_]flow.Block{
        flow.Block{ .kind = .rule, .spans = g_empty_spans[0..], .indent = 0, .ordinal = 0 },
        flow.Block{ .kind = .image, .spans = isp[0..], .indent = 0, .ordinal = 0 },
        flow.Block{ .kind = .image, .spans = g_empty_spans[0..], .indent = 0, .ordinal = 0 },
    };
    var rdoc = flow.Doc{ .blocks = rblk[0..], .links = g_empty_links[0..] };
    ar = std.arena.init(g_arena_buf[0..]);
    const lr = layoutOrPanic(rdoc, 10, &ar);
    ck(lr.len == 5, "rule/image line count");
    ck(lineMatches(lr[0], "----------"), "rule measure dashes");
    ck(lineMatches(lr[2], "[image: cat]"), "image alt placeholder");
    ck(lineMatches(lr[4], "[image]"), "image empty placeholder");
    ck(lr[0].block == 0 and lr[2].block == 1 and lr[4].block == 2, "rule/image block ids");
    ck((lr[1].flags & 0x20) != 0 and (lr[3].flags & 0x20) != 0, "rule/image synthetic separators");

    // 7. Pagebreak line bit6, collapse consecutive, ignore doc start/end.
    var ablk = [_]flow.Block{
        flow.Block{ .kind = .para, .spans = g_empty_spans[0..], .indent = 0, .ordinal = 0 },
    };
    _ = ablk;
    var asp_a = [_]flow.Span{flow.Span{ .text = "A", .style = .normal, .link_idx = flow.NO_LINK }};
    var asp_b = [_]flow.Span{flow.Span{ .text = "B", .style = .normal, .link_idx = flow.NO_LINK }};
    var pblocks = [_]flow.Block{
        flow.Block{ .kind = .para, .spans = asp_a[0..], .indent = 0, .ordinal = 0 },
        flow.Block{ .kind = .pagebreak, .spans = g_empty_spans[0..], .indent = 0, .ordinal = 0 },
        flow.Block{ .kind = .para, .spans = asp_b[0..], .indent = 0, .ordinal = 0 },
    };
    var pdoc2 = flow.Doc{ .blocks = pblocks[0..], .links = g_empty_links[0..] };
    ar = std.arena.init(g_arena_buf[0..]);
    const lpb = layoutOrPanic(pdoc2, 20, &ar);
    ck(lpb.len == 3, "pagebreak line count");
    ck(lineMatches(lpb[0], "A") and lineMatches(lpb[2], "B"), "pagebreak neighbors");
    ck((lpb[1].flags & 0x40) != 0, "pagebreak flag");
    ck(lpb[1].runs.len == 0 and lpb[1].block == 1, "pagebreak empty line block");

    var pblocks2 = [_]flow.Block{
        flow.Block{ .kind = .para, .spans = asp_a[0..], .indent = 0, .ordinal = 0 },
        flow.Block{ .kind = .pagebreak, .spans = g_empty_spans[0..], .indent = 0, .ordinal = 0 },
        flow.Block{ .kind = .pagebreak, .spans = g_empty_spans[0..], .indent = 0, .ordinal = 0 },
        flow.Block{ .kind = .para, .spans = asp_b[0..], .indent = 0, .ordinal = 0 },
    };
    var pdoc3 = flow.Doc{ .blocks = pblocks2[0..], .links = g_empty_links[0..] };
    ar = std.arena.init(g_arena_buf[0..]);
    const lpb2 = layoutOrPanic(pdoc3, 20, &ar);
    ck(lpb2.len == 3, "consecutive pagebreak collapse");

    var pblocks3 = [_]flow.Block{
        flow.Block{ .kind = .pagebreak, .spans = g_empty_spans[0..], .indent = 0, .ordinal = 0 },
        flow.Block{ .kind = .para, .spans = asp_a[0..], .indent = 0, .ordinal = 0 },
    };
    var pdoc4 = flow.Doc{ .blocks = pblocks3[0..], .links = g_empty_links[0..] };
    ar = std.arena.init(g_arena_buf[0..]);
    const lpb3 = layoutOrPanic(pdoc4, 20, &ar);
    ck(lpb3.len == 1 and lineMatches(lpb3[0], "A"), "leading pagebreak ignored");

    var pblocks4 = [_]flow.Block{
        flow.Block{ .kind = .para, .spans = asp_a[0..], .indent = 0, .ordinal = 0 },
        flow.Block{ .kind = .pagebreak, .spans = g_empty_spans[0..], .indent = 0, .ordinal = 0 },
    };
    var pdoc5 = flow.Doc{ .blocks = pblocks4[0..], .links = g_empty_links[0..] };
    ar = std.arena.init(g_arena_buf[0..]);
    const lpb4 = layoutOrPanic(pdoc5, 20, &ar);
    ck(lpb4.len == 1 and lineMatches(lpb4[0], "A"), "trailing pagebreak ignored");

    // 8. Link markers [n] at span start, document-order numbering, sentinel.
    var links = [_]flow.Link{
        flow.Link{ .href = "u0", .ordinal = 1 },
        flow.Link{ .href = "u1", .ordinal = 2 },
    };
    var lnsp = [_]flow.Span{
        flow.Span{ .text = "see ", .style = .normal, .link_idx = flow.NO_LINK },
        flow.Span{ .text = "here", .style = .link, .link_idx = 0 },
        flow.Span{ .text = " and ", .style = .normal, .link_idx = flow.NO_LINK },
        flow.Span{ .text = "there", .style = .link, .link_idx = 1 },
    };
    var lnblk = [_]flow.Block{flow.Block{ .kind = .para, .spans = lnsp[0..], .indent = 0, .ordinal = 0 }};
    var lndoc = flow.Doc{ .blocks = lnblk[0..], .links = links[0..] };
    ar = std.arena.init(g_arena_buf[0..]);
    const lln = layoutOrPanic(lndoc, 80, &ar);
    ck(lln.len == 1, "link paragraph one line");
    ck(lineMatches(lln[0], "see [1] here and [2] there"), "link marker numbering");
    ck(hasLink(lln[0], 0) and hasLink(lln[0], 1), "link_idx preserved");
    ck(hasStyle(lln[0], .link), "link style preserved");

    var links_custom = [_]flow.Link{flow.Link{ .href = "x", .ordinal = 5 }};
    var csp = [_]flow.Span{flow.Span{ .text = "x", .style = .link, .link_idx = 0 }};
    var cblk = [_]flow.Block{flow.Block{ .kind = .para, .spans = csp[0..], .indent = 0, .ordinal = 0 }};
    var cdoc = flow.Doc{ .blocks = cblk[0..], .links = links_custom[0..] };
    ar = std.arena.init(g_arena_buf[0..]);
    const lc = layoutOrPanic(cdoc, 40, &ar);
    ck(lineMatches(lc[0], "[5] x"), "link ordinal used");

    var links_zero = [_]flow.Link{flow.Link{ .href = "x", .ordinal = 0 }};
    var cdoc2 = flow.Doc{ .blocks = cblk[0..], .links = links_zero[0..] };
    ar = std.arena.init(g_arena_buf[0..]);
    const lc2 = layoutOrPanic(cdoc2, 40, &ar);
    ck(lineMatches(lc2[0], "[1] x"), "link ordinal zero fallback base1");

    // 9. Whitespace collapse, tab->space, trailing trim, hard-break long word.
    var wsp = [_]flow.Span{flow.Span{ .text = "a\t\t  b   c   ", .style = .normal, .link_idx = flow.NO_LINK }};
    var wblk = [_]flow.Block{flow.Block{ .kind = .para, .spans = wsp[0..], .indent = 0, .ordinal = 0 }};
    var wdoc = flow.Doc{ .blocks = wblk[0..], .links = g_empty_links[0..] };
    ar = std.arena.init(g_arena_buf[0..]);
    const lw = layoutOrPanic(wdoc, 20, &ar);
    ck(lw.len == 1 and lineMatches(lw[0], "a b c"), "whitespace collapse and trim");

    var hsp = [_]flow.Span{flow.Span{ .text = "abcdefghij", .style = .normal, .link_idx = flow.NO_LINK }};
    var hblk = [_]flow.Block{flow.Block{ .kind = .para, .spans = hsp[0..], .indent = 0, .ordinal = 0 }};
    var hdoc2 = flow.Doc{ .blocks = hblk[0..], .links = g_empty_links[0..] };
    ar = std.arena.init(g_arena_buf[0..]);
    const lhard = layoutOrPanic(hdoc2, 4, &ar);
    ck(lhard.len == 3, "hard-break line count");
    ck(lineMatches(lhard[0], "abcd") and lineMatches(lhard[1], "efgh") and lineMatches(lhard[2], "ij"), "hard-break chunks");
    ck((lhard[0].flags & 0x08) != 0 and (lhard[1].flags & 0x08) == 0, "hard-break first flag");

    // 10. Inline style preservation across spans.
    var ssp = [_]flow.Span{
        flow.Span{ .text = "bold", .style = .strong, .link_idx = flow.NO_LINK },
        flow.Span{ .text = " ", .style = .normal, .link_idx = flow.NO_LINK },
        flow.Span{ .text = "em", .style = .emph, .link_idx = flow.NO_LINK },
    };
    var sblk = [_]flow.Block{flow.Block{ .kind = .para, .spans = ssp[0..], .indent = 0, .ordinal = 0 }};
    var sdoc = flow.Doc{ .blocks = sblk[0..], .links = g_empty_links[0..] };
    ar = std.arena.init(g_arena_buf[0..]);
    const ls = layoutOrPanic(sdoc, 40, &ar);
    ck(ls.len == 1 and lineMatches(ls[0], "bold em"), "inline style text");
    ck(hasStyle(ls[0], .strong) and hasStyle(ls[0], .emph), "inline styles preserved");

    // 11. Empty paragraph -> one empty line; blank separator between paragraphs.
    var eblocks = [_]flow.Block{
        flow.Block{ .kind = .para, .spans = g_empty_spans[0..], .indent = 0, .ordinal = 0 },
        flow.Block{ .kind = .para, .spans = asp_a[0..], .indent = 0, .ordinal = 0 },
    };
    var edoc = flow.Doc{ .blocks = eblocks[0..], .links = g_empty_links[0..] };
    ar = std.arena.init(g_arena_buf[0..]);
    const le = layoutOrPanic(edoc, 20, &ar);
    ck(le.len == 3, "empty paragraph lines");
    ck(le[0].runs.len == 0 and (le[1].flags & 0x20) != 0 and lineMatches(le[2], "A"), "empty paragraph + synthetic");

    if (g_fail == 0) {
        std.io.write("flow wrap ok\n");
    } else {
        std.io.write("flow wrap FAIL\n");
    }
}
