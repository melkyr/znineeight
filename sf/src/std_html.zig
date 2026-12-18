// std_html.zig — Z98 std lib L5: tolerant HTML/XHTML subset parser into std_flow.Doc.
//
// Consumes std_flow model types and std_xml.decodeEntities/validateUtf8.
// Deterministic, arena-only output; two-pass parse counts/validates caps before
// allocating Doc blocks/spans/links/text. Caps are checked in document order.
// Errors: HtmlError; invalid UTF-8 maps to Malformed. All other malformed
// markup is handled tolerantly (unclosed/stray/malformed fragments).
//
// Element policy: p/div/br, h1-h6, ul/ol/li, blockquote, pre/code, b/strong,
// i/em, a href, img alt, table linearized rows, script/style/head dropped,
// display:none hidden, MathML/SVG/ruby placeholders. Links resolve against
// xml:base or document base; fragments are retained.

const std_arena = @import("std_arena.zig");
const std_xml = @import("std_xml.zig");
const std_flow = @import("std_flow.zig");

pub const HtmlError = error{
    OutOfMemory,
    Malformed,
    TooManyBlocks,
    TooManyInlines,
    TooManyLinks,
    TextTooLong,
};

pub const MAX_BLOCKS: usize = 4096;
pub const MAX_INLINES: usize = 256;
pub const MAX_LINKS: usize = 256;
pub const MAX_HREF: usize = 1024;
pub const MAX_SPAN_BYTES: usize = 8192;
pub const MAX_TEXT_BYTES: usize = 262144;

const MAX_TABLE_ROWS: usize = 256;
const MAX_TABLE_CELLS: usize = 64;
const MAX_DEPTH: usize = 128;
const BASE_CAP: usize = 4096;
const WORK_CAP: usize = 4096;
const DOC_BASE_CAP: usize = 2048;
const MAX_ENTITY_LEN: usize = 32;
const NO_OWNER: usize = 9999;

const Ent = struct {
    name: []const u8,
    val: []const u8,
};

const HTML_ENTITIES = [_]Ent{
    .{ .name = "nbsp", .val = "\xc2\xa0" },
    .{ .name = "copy", .val = "\xc2\xa9" },
    .{ .name = "reg", .val = "\xc2\xae" },
    .{ .name = "trade", .val = "\xe2\x84\xa2" },
    .{ .name = "hellip", .val = "\xe2\x80\xa6" },
    .{ .name = "mdash", .val = "\xe2\x80\x94" },
    .{ .name = "ndash", .val = "\xe2\x80\x93" },
    .{ .name = "lsquo", .val = "\xe2\x80\x98" },
    .{ .name = "rsquo", .val = "\xe2\x80\x99" },
    .{ .name = "ldquo", .val = "\xe2\x80\x9c" },
    .{ .name = "rdquo", .val = "\xe2\x80\x9d" },
    .{ .name = "bull", .val = "\xe2\x80\xa2" },
    .{ .name = "deg", .val = "\xc2\xb0" },
    .{ .name = "plusmn", .val = "\xc2\xb1" },
    .{ .name = "laquo", .val = "\xc2\xab" },
    .{ .name = "raquo", .val = "\xc2\xbb" },
    .{ .name = "times", .val = "\xc3\x97" },
    .{ .name = "divide", .val = "\xc3\xb7" },
    .{ .name = "euro", .val = "\xe2\x82\xac" },
    .{ .name = "pound", .val = "\xc2\xa3" },
    .{ .name = "yen", .val = "\xc2\xa5" },
    .{ .name = "cent", .val = "\xc2\xa2" },
    .{ .name = "sect", .val = "\xc2\xa7" },
    .{ .name = "para", .val = "\xc2\xb6" },
    .{ .name = "middot", .val = "\xc2\xb7" },
    .{ .name = "sup2", .val = "\xc2\xb2" },
    .{ .name = "sup3", .val = "\xc2\xb3" },
    .{ .name = "frac12", .val = "\xc2\xbd" },
    .{ .name = "frac14", .val = "\xc2\xbc" },
    .{ .name = "frac34", .val = "\xc2\xbe" },
};

const K_ROOT: u8 = 0;
const K_P: u8 = 1;
const K_DIV: u8 = 2;
const K_H1: u8 = 3;
const K_H2: u8 = 4;
const K_H3: u8 = 5;
const K_H4: u8 = 6;
const K_H5: u8 = 7;
const K_H6: u8 = 8;
const K_UL: u8 = 9;
const K_OL: u8 = 10;
const K_LI: u8 = 11;
const K_QUOTE: u8 = 12;
const K_PRE: u8 = 13;
const K_TABLE: u8 = 14;
const K_TR: u8 = 15;
const K_TD: u8 = 16;
const K_TH: u8 = 17;
const K_B: u8 = 18;
const K_I: u8 = 19;
const K_CODE: u8 = 20;
const K_A: u8 = 21;
const K_HEAD: u8 = 22;
const K_UNKNOWN: u8 = 23;

const Frame = struct {
    tag: []const u8,
    kind: u8,
    suppressed: bool,
    is_block: bool,
    block_kind: std_flow.BlockKind,
    block_indent: u8,
    block_ordinal: u16,
    trim_pre: bool,
    block_started: bool,
    is_li: bool,
    is_list: bool,
    list_ordered: bool,
    list_next: u16,
    is_tr: bool,
    tr_nested: bool,
    is_cell: bool,
    cell_count: u16,
    row_count: u16,
    table_nested: bool,
    is_strong: bool,
    is_emph: bool,
    is_code: bool,
    is_link: bool,
    prev_link: u16,
    has_base: bool,
    base: []const u8,
    base_mark: usize,
};

const Attrs = struct {
    href_present: bool,
    href: []const u8,
    alt_present: bool,
    alt: []const u8,
    style_present: bool,
    style: []const u8,
    start_present: bool,
    start: []const u8,
    xml_base_present: bool,
    xml_base: []const u8,
};

const ParseTag = struct {
    ok: bool,
    is_close: bool,
    self_close: bool,
    name: []const u8,
    attrs: Attrs,
    next_pos: usize,
};

const Builder = struct {
    arena: *std_arena.Arena,
    src: []const u8,
    i: usize,
    fill: bool,
    blocks_out: []std_flow.Block,
    spans_out: []std_flow.Span,
    links_out: []std_flow.Link,
    block_count: usize,
    span_count: usize,
    link_count: usize,
    total_text: usize,
    cur_text: [MAX_SPAN_BYTES]u8,
    cur_len: usize,
    cur_link: u16,
    strong_depth: u32,
    emph_depth: u32,
    code_depth: u32,
    list_depth: u32,
    sp_depth: usize,
    stack: [MAX_DEPTH]Frame,
    block_open: bool,
    cur_kind: std_flow.BlockKind,
    cur_indent: u8,
    cur_ordinal: u16,
    cur_trim_pre: bool,
    pre_lead_checked: bool,
    block_owner: usize,
    block_start_span: usize,
    block_span_count: usize,
    block_last_byte: u8,
    last_span_len: usize,
    base_buf: [BASE_CAP]u8,
    base_used: usize,
    work_buf: [WORK_CAP]u8,
    resolve_buf: [MAX_HREF]u8,
    doc_base_buf: [DOC_BASE_CAP]u8,
    doc_base_len: usize,
};

fn frameClear() Frame {
    return Frame{
        .tag = "",
        .kind = K_ROOT,
        .suppressed = false,
        .is_block = false,
        .block_kind = .para,
        .block_indent = 0,
        .block_ordinal = 0,
        .trim_pre = false,
        .block_started = false,
        .is_li = false,
        .is_list = false,
        .list_ordered = false,
        .list_next = 0,
        .is_tr = false,
        .tr_nested = false,
        .is_cell = false,
        .cell_count = 0,
        .row_count = 0,
        .table_nested = false,
        .is_strong = false,
        .is_emph = false,
        .is_code = false,
        .is_link = false,
        .prev_link = std_flow.NO_LINK,
        .has_base = false,
        .base = "",
        .base_mark = 0,
    };
}

fn attrsEmpty() Attrs {
    return Attrs{
        .href_present = false,
        .href = "",
        .alt_present = false,
        .alt = "",
        .style_present = false,
        .style = "",
        .start_present = false,
        .start = "",
        .xml_base_present = false,
        .xml_base = "",
    };
}

fn builderInit(
    b: *Builder,
    arena: *std_arena.Arena,
    src: []const u8,
    fill: bool,
    blocks_out: []std_flow.Block,
    spans_out: []std_flow.Span,
    links_out: []std_flow.Link,
) void {
    b.arena = arena;
    b.src = src;
    b.i = 0;
    b.fill = fill;
    b.blocks_out = blocks_out;
    b.spans_out = spans_out;
    b.links_out = links_out;
    b.block_count = 0;
    b.span_count = 0;
    b.link_count = 0;
    b.total_text = 0;
    b.cur_len = 0;
    b.cur_link = std_flow.NO_LINK;
    b.strong_depth = 0;
    b.emph_depth = 0;
    b.code_depth = 0;
    b.list_depth = 0;
    b.sp_depth = 1;
    b.stack[0] = frameClear();
    b.block_open = false;
    b.cur_kind = .para;
    b.cur_indent = 0;
    b.cur_ordinal = 0;
    b.cur_trim_pre = false;
    b.pre_lead_checked = false;
    b.block_owner = NO_OWNER;
    b.block_start_span = 0;
    b.block_span_count = 0;
    b.block_last_byte = 0;
    b.last_span_len = 0;
    b.base_used = 0;
    b.doc_base_len = 0;
}

fn eqBytes(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (a[i] != b[i]) return false;
    }
    return true;
}

fn lowerByte(c: u8) u8 {
    if (c >= 'A' and c <= 'Z') return c + @intCast(u8, 32);
    return c;
}

fn eqIgnoreCase(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (lowerByte(a[i]) != lowerByte(b[i])) return false;
    }
    return true;
}

fn isSpace(c: u8) bool {
    return c == ' ' or c == '\t' or c == '\n' or c == '\r';
}

fn isAlpha(c: u8) bool {
    return (c >= 'A' and c <= 'Z') or (c >= 'a' and c <= 'z');
}

fn isDigit(c: u8) bool {
    return c >= '0' and c <= '9';
}

fn startsWithAt(src: []const u8, pos: usize, lit: []const u8) bool {
    if (pos + lit.len > src.len) return false;
    var i: usize = 0;
    while (i < lit.len) : (i += 1) {
        if (src[pos + i] != lit[i]) return false;
    }
    return true;
}

fn findSeqFrom(src: []const u8, from: usize, needle: []const u8) usize {
    if (needle.len == 0) return from;
    if (from >= src.len) return src.len;
    var i = from;
    while (i + needle.len <= src.len) : (i += 1) {
        if (startsWithAt(src, i, needle)) return i;
    }
    return src.len;
}

fn findCharFrom(s: []const u8, from: usize, ch: u8) usize {
    var i = from;
    while (i < s.len) : (i += 1) {
        if (s[i] == ch) return i;
    }
    return s.len;
}

fn alignArena(arena: *std_arena.Arena, align: usize) HtmlError!void {
    const addr: usize = @ptrToInt(arena.data) + arena.used;
    const mod = addr % align;
    if (mod != 0) {
        const pad = align - mod;
        _ = std_arena.alloc(arena, pad) catch return error.OutOfMemory;
    }
}

fn lookupHtmlEntity(name: []const u8) []const u8 {
    var i: usize = 0;
    while (i < HTML_ENTITIES.len) : (i += 1) {
        if (eqBytes(HTML_ENTITIES[i].name, name)) return HTML_ENTITIES[i].val;
    }
    return "";
}

fn tryXmlEntity(slice: []const u8, out_bytes: *[4]u8, out_len: *usize, ok: *bool) HtmlError!void {
    ok.* = false;
    var ebuf: [64]u8 = undefined;
    var ea = std_arena.init(ebuf[0..]);
    const r = std_xml.decodeEntities(&ea, slice) catch |e| {
        if (e == error.OutOfMemory) return error.OutOfMemory;
        if (e == error.TextTooLong) return error.TextTooLong;
        if (e == error.BadUtf8) return error.Malformed;
        return;
    };
    var n: usize = r.len;
    if (n > 4) n = 4;
    var k: usize = 0;
    while (k < n) : (k += 1) {
        out_bytes[k] = r[k];
    }
    out_len.* = n;
    ok.* = true;
}

fn decodeEntityAt(
    src: []const u8,
    amp: usize,
    out_bytes: *[4]u8,
    out_len: *usize,
    next_idx: *usize,
) HtmlError!bool {
    var j = amp + 1;
    if (j >= src.len) return false;
    if (src[j] == '#') {
        var k = j + 1;
        var limit = j + 1 + MAX_ENTITY_LEN;
        if (limit > src.len) limit = src.len;
        var found = false;
        while (k < limit) : (k += 1) {
            const c = src[k];
            if (c == ';') {
                found = true;
                break;
            }
            const isok = isDigit(c) or (c >= 'a' and c <= 'f') or (c >= 'A' and c <= 'F') or c == 'x' or c == 'X';
            if (!isok) break;
        }
        if (!found) return false;
        const slice = src[amp .. k + 1];
        var ok = false;
        try tryXmlEntity(slice, out_bytes, out_len, &ok);
        if (!ok) return false;
        next_idx.* = k + 1;
        return true;
    }
    var k = j;
    var limit = j + MAX_ENTITY_LEN;
    if (limit > src.len) limit = src.len;
    while (k < limit) : (k += 1) {
        const c = src[k];
        if (c == ';') break;
        const isname = isAlpha(c) or isDigit(c);
        if (!isname) return false;
    }
    if (k >= limit or k >= src.len or src[k] != ';') return false;
    if (k == j) return false;
    const name = src[j..k];
    const hv = lookupHtmlEntity(name);
    if (hv.len != 0) {
        var m: usize = 0;
        while (m < hv.len) : (m += 1) {
            out_bytes[m] = hv[m];
        }
        out_len.* = hv.len;
        next_idx.* = k + 1;
        return true;
    }
    if (eqBytes(name, "lt") or eqBytes(name, "gt") or eqBytes(name, "amp") or eqBytes(name, "quot") or eqBytes(name, "apos")) {
        const slice = src[amp .. k + 1];
        var ok = false;
        try tryXmlEntity(slice, out_bytes, out_len, &ok);
        if (ok) {
            next_idx.* = k + 1;
            return true;
        }
    }
    return false;
}

fn appendDecodedAttr(src: []const u8, dst: []u8, olen: *usize, max: usize) HtmlError!void {
    var i: usize = 0;
    while (i < src.len) {
        const c = src[i];
        if (c == '&') {
            var ob: [4]u8 = undefined;
            var ol: usize = 0;
            var ni: usize = 0;
            const got = try decodeEntityAt(src, i, &ob, &ol, &ni);
            if (got) {
                var k: usize = 0;
                while (k < ol) : (k += 1) {
                    if (olen.* >= max) return error.TextTooLong;
                    dst[olen.*] = ob[k];
                    olen.* += 1;
                }
                i = ni;
                continue;
            }
            if (olen.* >= max) return error.TextTooLong;
            dst[olen.*] = '&';
            olen.* += 1;
            i += 1;
            continue;
        }
        if (c == '\r') {
            if (olen.* >= max) return error.TextTooLong;
            dst[olen.*] = '\n';
            olen.* += 1;
            if (i + 1 < src.len and src[i + 1] == '\n') { i += 2; } else { i += 1; }
            continue;
        }
        if (olen.* >= max) return error.TextTooLong;
        dst[olen.*] = c;
        olen.* += 1;
        i += 1;
    }
}

fn appendOutByte(b: *Builder, ch: u8) HtmlError!void {
    if (b.cur_trim_pre and !b.pre_lead_checked) {
        b.pre_lead_checked = true;
        if (ch == '\n') return;
    }
    if (b.total_text + b.cur_len >= MAX_TEXT_BYTES) return error.TextTooLong;
    if (b.cur_len >= MAX_SPAN_BYTES) return error.TextTooLong;
    b.cur_text[b.cur_len] = ch;
    b.cur_len += 1;
    b.block_last_byte = ch;
}

fn appendDecodedText(b: *Builder, src: []const u8) HtmlError!void {
    var i: usize = 0;
    while (i < src.len) {
        const c = src[i];
        if (c == '&') {
            var ob: [4]u8 = undefined;
            var ol: usize = 0;
            var ni: usize = 0;
            const got = try decodeEntityAt(src, i, &ob, &ol, &ni);
            if (got) {
                var k: usize = 0;
                while (k < ol) : (k += 1) {
                    try appendOutByte(b, ob[k]);
                }
                i = ni;
                continue;
            }
            try appendOutByte(b, '&');
            i += 1;
            continue;
        }
        if (c == '\r') {
            try appendOutByte(b, '\n');
            if (i + 1 < src.len and src[i + 1] == '\n') { i += 2; } else { i += 1; }
            continue;
        }
        try appendOutByte(b, c);
        i += 1;
    }
}

fn appendLiteralText(b: *Builder, s: []const u8) HtmlError!void {
    var i: usize = 0;
    while (i < s.len) : (i += 1) {
        try appendOutByte(b, s[i]);
    }
}

fn currentStyle(b: *Builder) std_flow.Style {
    if (b.cur_link != std_flow.NO_LINK) return .link;
    if (b.code_depth > 0) return .code;
    if (b.strong_depth > 0) return .strong;
    if (b.emph_depth > 0) return .emph;
    return .normal;
}

fn flushSpan(b: *Builder) HtmlError!void {
    if (b.cur_len == 0) return;
    if (b.block_span_count >= MAX_INLINES) return error.TooManyInlines;
    const style = currentStyle(b);
    const link = b.cur_link;
    if (b.fill) {
        if (b.span_count >= b.spans_out.len) return error.Malformed;
        const raw = std_arena.alloc(b.arena, b.cur_len) catch return error.OutOfMemory;
        var j: usize = 0;
        while (j < b.cur_len) : (j += 1) {
            raw[j] = b.cur_text[j];
        }
        const text: []const u8 = raw[0..b.cur_len];
        b.spans_out[b.span_count] = std_flow.Span{
            .text = text,
            .style = style,
            .link_idx = link,
        };
    }
    b.span_count += 1;
    b.block_span_count += 1;
    b.total_text += b.cur_len;
    b.last_span_len = b.cur_len;
    b.cur_len = 0;
}

fn startBlock(
    b: *Builder,
    kind: std_flow.BlockKind,
    indent: u8,
    ordinal: u16,
    trim_pre: bool,
    owner: usize,
) HtmlError!void {
    if (b.block_open) return;
    if (b.block_count >= MAX_BLOCKS) return error.TooManyBlocks;
    b.block_open = true;
    b.cur_kind = kind;
    b.cur_indent = indent;
    b.cur_ordinal = ordinal;
    b.cur_trim_pre = trim_pre;
    b.pre_lead_checked = false;
    b.block_owner = owner;
    b.block_start_span = b.span_count;
    b.block_span_count = 0;
    b.block_last_byte = 0;
    b.last_span_len = 0;
    b.cur_len = 0;
}

fn finalizeCurrentBlock(b: *Builder) HtmlError!void {
    if (!b.block_open) return;
    try flushSpan(b);
    if (b.cur_trim_pre and b.block_span_count > 0 and b.block_last_byte == '\n') {
        if (b.total_text > 0) b.total_text -= 1;
        if (b.last_span_len <= 1) {
            if (b.span_count > 0) b.span_count -= 1;
            if (b.block_span_count > 0) b.block_span_count -= 1;
            b.last_span_len = 0;
        } else {
            b.last_span_len -= 1;
            if (b.fill and b.span_count > 0) {
                const si = b.span_count - 1;
                const old = b.spans_out[si].text;
                if (old.len > 0) {
                    const cut = old.len - 1;
                    b.spans_out[si].text = old[0..cut];
                }
            }
        }
    }
    const empty_ok = (b.cur_kind == .image or b.cur_kind == .rule);
    if (b.block_span_count > 0 or empty_ok) {
        if (b.fill) {
            if (b.block_count >= b.blocks_out.len) return error.Malformed;
            const s0 = b.block_start_span;
            const s1 = s0 + b.block_span_count;
            b.blocks_out[b.block_count] = std_flow.Block{
                .kind = b.cur_kind,
                .spans = b.spans_out[s0..s1],
                .indent = b.cur_indent,
                .ordinal = b.cur_ordinal,
            };
        }
        b.block_count += 1;
    }
    b.block_open = false;
    b.cur_len = 0;
    b.block_span_count = 0;
    b.block_start_span = 0;
    b.block_owner = NO_OWNER;
    b.pre_lead_checked = false;
    b.block_last_byte = 0;
    b.last_span_len = 0;
}

fn isHeadingKind(kind: u8) bool {
    return kind >= K_H1 and kind <= K_H6;
}

fn headingBlockKind(kind: u8) std_flow.BlockKind {
    if (kind == K_H1) return .h1;
    if (kind == K_H2) return .h2;
    if (kind == K_H3) return .h3;
    if (kind == K_H4) return .h4;
    if (kind == K_H5) return .h5;
    return .h6;
}

fn tagKind(tag: []const u8) u8 {
    if (eqIgnoreCase(tag, "p")) return K_P;
    if (eqIgnoreCase(tag, "div")) return K_DIV;
    if (eqIgnoreCase(tag, "h1")) return K_H1;
    if (eqIgnoreCase(tag, "h2")) return K_H2;
    if (eqIgnoreCase(tag, "h3")) return K_H3;
    if (eqIgnoreCase(tag, "h4")) return K_H4;
    if (eqIgnoreCase(tag, "h5")) return K_H5;
    if (eqIgnoreCase(tag, "h6")) return K_H6;
    if (eqIgnoreCase(tag, "ul")) return K_UL;
    if (eqIgnoreCase(tag, "ol")) return K_OL;
    if (eqIgnoreCase(tag, "li")) return K_LI;
    if (eqIgnoreCase(tag, "blockquote")) return K_QUOTE;
    if (eqIgnoreCase(tag, "pre")) return K_PRE;
    if (eqIgnoreCase(tag, "table")) return K_TABLE;
    if (eqIgnoreCase(tag, "tr")) return K_TR;
    if (eqIgnoreCase(tag, "td")) return K_TD;
    if (eqIgnoreCase(tag, "th")) return K_TH;
    if (eqIgnoreCase(tag, "b") or eqIgnoreCase(tag, "strong")) return K_B;
    if (eqIgnoreCase(tag, "i") or eqIgnoreCase(tag, "em")) return K_I;
    if (eqIgnoreCase(tag, "code")) return K_CODE;
    if (eqIgnoreCase(tag, "a")) return K_A;
    if (eqIgnoreCase(tag, "head")) return K_HEAD;
    return K_UNKNOWN;
}

fn isVoidTag(tag: []const u8) bool {
    return eqIgnoreCase(tag, "area") or eqIgnoreCase(tag, "base") or eqIgnoreCase(tag, "br")
        or eqIgnoreCase(tag, "col") or eqIgnoreCase(tag, "embed") or eqIgnoreCase(tag, "hr")
        or eqIgnoreCase(tag, "img") or eqIgnoreCase(tag, "input") or eqIgnoreCase(tag, "link")
        or eqIgnoreCase(tag, "meta") or eqIgnoreCase(tag, "param") or eqIgnoreCase(tag, "source")
        or eqIgnoreCase(tag, "track") or eqIgnoreCase(tag, "wbr");
}

fn isUnsupportedTag(tag: []const u8) bool {
    return eqIgnoreCase(tag, "math") or eqIgnoreCase(tag, "svg") or eqIgnoreCase(tag, "ruby");
}

fn currentSuppressed(b: *Builder) bool {
    if (b.sp_depth == 0) return false;
    return b.stack[b.sp_depth - 1].suppressed;
}

fn findBlockFrame(b: *Builder) usize {
    var idx = b.sp_depth;
    while (idx > 1) {
        idx -= 1;
        const k = b.stack[idx].kind;
        if (k == K_P or isHeadingKind(k) or k == K_LI or k == K_QUOTE or k == K_PRE or k == K_TR) {
            return idx;
        }
    }
    return NO_OWNER;
}

fn findListFrame(b: *Builder) usize {
    var idx = b.sp_depth;
    while (idx > 1) {
        idx -= 1;
        const k = b.stack[idx].kind;
        if (k == K_UL or k == K_OL) return idx;
    }
    return NO_OWNER;
}

fn findTableFrame(b: *Builder) usize {
    var idx = b.sp_depth;
    while (idx > 1) {
        idx -= 1;
        if (b.stack[idx].kind == K_TABLE) return idx;
    }
    return NO_OWNER;
}

fn findTrFrame(b: *Builder) usize {
    var idx = b.sp_depth;
    while (idx > 1) {
        idx -= 1;
        const k = b.stack[idx].kind;
        if (k == K_TR) return idx;
        if (k == K_TABLE) return NO_OWNER;
    }
    return NO_OWNER;
}

fn hasOpenTable(b: *Builder) bool {
    return findTableFrame(b) != NO_OWNER;
}

fn hasOpenPreFrame(b: *Builder) bool {
    var idx = b.sp_depth;
    while (idx > 1) {
        idx -= 1;
        if (b.stack[idx].kind == K_PRE) return true;
    }
    return false;
}

fn currentBase(b: *Builder) []const u8 {
    var idx = b.sp_depth;
    while (idx > 1) {
        idx -= 1;
        if (b.stack[idx].has_base) return b.stack[idx].base;
    }
    return b.doc_base_buf[0..b.doc_base_len];
}

fn ensureBlockForText(b: *Builder) HtmlError!void {
    if (b.block_open) return;
    const fi = findBlockFrame(b);
    if (fi == NO_OWNER) {
        try startBlock(b, .para, 0, 0, false, NO_OWNER);
        return;
    }
    const f = b.stack[fi];
    if (f.kind == K_LI) {
        if (f.block_started) {
            try startBlock(b, .para, f.block_indent, 0, false, fi);
        } else {
            try startBlock(b, .li, f.block_indent, f.block_ordinal, false, fi);
            b.stack[fi].block_started = true;
        }
        return;
    }
    if (f.kind == K_P) {
        try startBlock(b, .para, 0, 0, false, fi);
        b.stack[fi].block_started = true;
        return;
    }
    if (isHeadingKind(f.kind)) {
        try startBlock(b, headingBlockKind(f.kind), 0, 0, false, fi);
        b.stack[fi].block_started = true;
        return;
    }
    if (f.kind == K_QUOTE) {
        try startBlock(b, .quote, f.block_indent, 0, false, fi);
        b.stack[fi].block_started = true;
        return;
    }
    if (f.kind == K_PRE) {
        try startBlock(b, .pre, f.block_indent, 0, true, fi);
        b.stack[fi].block_started = true;
        return;
    }
    if (f.kind == K_TR) {
        try startBlock(b, .pre, f.block_indent, 0, false, fi);
        b.stack[fi].block_started = true;
        return;
    }
    try startBlock(b, .para, 0, 0, false, NO_OWNER);
}

fn pushFrame(b: *Builder, f: Frame) void {
    if (b.sp_depth >= MAX_DEPTH) return;
    b.stack[b.sp_depth] = f;
    b.sp_depth += 1;
}

fn popFrame(b: *Builder) HtmlError!void {
    if (b.sp_depth <= 1) return;
    const idx = b.sp_depth - 1;
    const f = b.stack[idx];
    if (!f.suppressed) {
        const style_aff = f.is_strong or f.is_emph or f.is_code or f.is_link;
        if (style_aff) try flushSpan(b);
        if (f.is_strong and b.strong_depth > 0) b.strong_depth -= 1;
        if (f.is_emph and b.emph_depth > 0) b.emph_depth -= 1;
        if (f.is_code and b.code_depth > 0) b.code_depth -= 1;
        if (f.is_link) b.cur_link = f.prev_link;
    }
    if (f.has_base) b.base_used = f.base_mark;
    if (f.is_list and b.list_depth > 0) b.list_depth -= 1;
    b.sp_depth -= 1;
    if (!f.suppressed and f.is_block and b.block_open and b.block_owner == idx) {
        const skip_nested = f.is_tr and f.tr_nested;
        if (!skip_nested) try finalizeCurrentBlock(b);
    }
}

fn popThroughTag(b: *Builder, tag: []const u8) HtmlError!bool {
    var idx = b.sp_depth;
    var found = false;
    var target: usize = 0;
    while (idx > 1) {
        idx -= 1;
        if (eqIgnoreCase(b.stack[idx].tag, tag)) {
            found = true;
            target = idx;
            break;
        }
    }
    if (!found) return false;
    while (b.sp_depth > target) {
        try popFrame(b);
    }
    return true;
}

fn autoClosePHeadings(b: *Builder) HtmlError!void {
    var idx = b.sp_depth;
    while (idx > 1) {
        idx -= 1;
        const k = b.stack[idx].kind;
        if (k == K_P or isHeadingKind(k)) {
            while (b.sp_depth > idx) {
                try popFrame(b);
            }
            return;
        }
    }
}

fn autoCloseLi(b: *Builder) HtmlError!void {
    var idx = b.sp_depth;
    while (idx > 1) {
        idx -= 1;
        const k = b.stack[idx].kind;
        if (k == K_UL or k == K_OL) return;
        if (k == K_LI) {
            while (b.sp_depth > idx) {
                try popFrame(b);
            }
            return;
        }
    }
}

fn autoCloseTr(b: *Builder) HtmlError!void {
    var idx = b.sp_depth;
    while (idx > 1) {
        idx -= 1;
        const k = b.stack[idx].kind;
        if (k == K_TABLE) return;
        if (k == K_TR) {
            while (b.sp_depth > idx) {
                try popFrame(b);
            }
            return;
        }
    }
}

fn autoCloseCell(b: *Builder) HtmlError!void {
    var idx = b.sp_depth;
    while (idx > 1) {
        idx -= 1;
        const k = b.stack[idx].kind;
        if (k == K_TR or k == K_TABLE) return;
        if (k == K_TD or k == K_TH) {
            while (b.sp_depth > idx) {
                try popFrame(b);
            }
            return;
        }
    }
}

fn autoCloseHeadForBody(b: *Builder) HtmlError!void {
    var idx = b.sp_depth;
    while (idx > 1) {
        idx -= 1;
        if (b.stack[idx].kind == K_HEAD) {
            while (b.sp_depth > idx) {
                try popFrame(b);
            }
            return;
        }
    }
}

fn appendBuf(out_buf: []u8, olen: *usize, data: []const u8) HtmlError!void {
    if (data.len > out_buf.len - olen.*) return error.TextTooLong;
    var i: usize = 0;
    while (i < data.len) : (i += 1) {
        out_buf[olen.* + i] = data[i];
    }
    olen.* += data.len;
}

fn appendByteBuf(out_buf: []u8, olen: *usize, ch: u8) HtmlError!void {
    if (olen.* >= out_buf.len) return error.TextTooLong;
    out_buf[olen.*] = ch;
    olen.* += 1;
}

fn schemePrefixLen(s: []const u8) usize {
    if (s.len == 0) return 0;
    if (!isAlpha(s[0])) return 0;
    var i: usize = 1;
    while (i < s.len) : (i += 1) {
        const c = s[i];
        if (c == ':') return i + 1;
        const ok = isAlpha(c) or isDigit(c) or c == '+' or c == '-' or c == '.';
        if (!ok) return 0;
    }
    return 0;
}

fn removeLastSegOut(out_buf: []u8, path_start: usize, olen: *usize) void {
    if (olen.* <= path_start) return;
    var q = olen.*;
    while (q > path_start) {
        q -= 1;
        if (out_buf[q] == '/') {
            olen.* = q;
            return;
        }
    }
    olen.* = path_start;
}

fn pathEndsWithSeg(path: []const u8, seg: []const u8) bool {
    if (path.len < seg.len) return false;
    var i: usize = 0;
    while (i < seg.len) : (i += 1) {
        if (path[path.len - seg.len + i] != seg[i]) return false;
    }
    return true;
}

fn normalizePathAppend(src: []const u8, out_buf: []u8, olen: *usize) HtmlError!void {
    if (src.len == 0) return;
    const leading_slash = src[0] == '/';
    var trailing_slash = false;
    if (src.len > 0 and src[src.len - 1] == '/') trailing_slash = true;
    if (pathEndsWithSeg(src, "/.") or pathEndsWithSeg(src, "/..")) trailing_slash = true;
    if (eqBytes(src, ".") or eqBytes(src, "..")) trailing_slash = true;
    const path_start = olen.*;
    var pos: usize = 0;
    while (pos < src.len) {
        while (pos < src.len and src[pos] == '/') : (pos += 1) {}
        if (pos >= src.len) break;
        const sstart = pos;
        while (pos < src.len and src[pos] != '/') : (pos += 1) {}
        const seg = src[sstart..pos];
        if (eqBytes(seg, ".")) continue;
        if (eqBytes(seg, "..")) {
            removeLastSegOut(out_buf, path_start, olen);
            continue;
        }
        if (olen.* > path_start) {
            try appendByteBuf(out_buf, olen, '/');
        } else if (leading_slash) {
            try appendByteBuf(out_buf, olen, '/');
        }
        try appendBuf(out_buf, olen, seg);
    }
    if (trailing_slash) {
        if (olen.* == path_start) {
            if (leading_slash) try appendByteBuf(out_buf, olen, '/');
        } else if (out_buf[olen.* - 1] != '/') {
            try appendByteBuf(out_buf, olen, '/');
        }
    }
}

fn resolveUrl(base: []const u8, href: []const u8, out_buf: []u8, out_len: *usize) HtmlError!void {
    out_len.* = 0;
    if (href.len == 0) {
        try appendBuf(out_buf, out_len, base);
        return;
    }
    if (schemePrefixLen(href) > 0) {
        try appendBuf(out_buf, out_len, href);
        return;
    }
    if (href[0] == '#') {
        const b_end = findCharFrom(base, 0, '#');
        try appendBuf(out_buf, out_len, base[0..b_end]);
        try appendBuf(out_buf, out_len, href);
        return;
    }
    const bs = schemePrefixLen(base);
    var origin_end: usize = 0;
    if (bs > 0 and bs + 1 < base.len and base[bs] == '/' and base[bs + 1] == '/') {
        origin_end = bs + 2;
        while (origin_end < base.len and base[origin_end] != '/' and base[origin_end] != '?' and base[origin_end] != '#') : (origin_end += 1) {}
    }
    const origin = base[0..origin_end];
    if (href.len >= 2 and href[0] == '/' and href[1] == '/') {
        if (bs > 0) try appendBuf(out_buf, out_len, base[0..bs]);
        try appendBuf(out_buf, out_len, href);
        return;
    }
    if (href[0] == '/') {
        try appendBuf(out_buf, out_len, origin);
        try normalizePathAppend(href, out_buf, out_len);
        return;
    }
    if (href[0] == '?') {
        var b_end = base.len;
        var k: usize = 0;
        while (k < base.len) : (k += 1) {
            if (base[k] == '?' or base[k] == '#') {
                b_end = k;
                break;
            }
        }
        try appendBuf(out_buf, out_len, base[0..b_end]);
        try appendBuf(out_buf, out_len, href);
        return;
    }
    var join_buf: [WORK_CAP]u8 = undefined;
    var jlen: usize = 0;
    try appendBuf(join_buf[0..], &jlen, origin);
    const bp_start = origin_end;
    var bp_end = base.len;
    var k2 = bp_start;
    while (k2 < base.len) : (k2 += 1) {
        if (base[k2] == '?' or base[k2] == '#') {
            bp_end = k2;
            break;
        }
    }
    const base_path = base[bp_start..bp_end];
    if (origin_end > 0) {
        if (base_path.len == 0) {
            try appendBuf(join_buf[0..], &jlen, "/");
        } else {
            var last_slash: usize = 0;
            var found = false;
            var q = base_path.len;
            while (q > 0) {
                q -= 1;
                if (base_path[q] == '/') {
                    last_slash = q + 1;
                    found = true;
                    break;
                }
            }
            if (found) { try appendBuf(join_buf[0..], &jlen, base_path[0..last_slash]); } else { try appendBuf(join_buf[0..], &jlen, "/"); }
        }
    } else {
        var last_slash: usize = 0;
        var found = false;
        var q = base_path.len;
        while (q > 0) {
            q -= 1;
            if (base_path[q] == '/') {
                last_slash = q + 1;
                found = true;
                break;
            }
        }
        if (found) try appendBuf(join_buf[0..], &jlen, base_path[0..last_slash]);
    }
    try appendBuf(join_buf[0..], &jlen, href);
    try appendBuf(out_buf, out_len, join_buf[0..origin.len]);
    var path_end = jlen;
    var k3 = origin.len;
    while (k3 < jlen) : (k3 += 1) {
        if (join_buf[k3] == '?' or join_buf[k3] == '#') {
            path_end = k3;
            break;
        }
    }
    try normalizePathAppend(join_buf[origin.len..path_end], out_buf, out_len);
    try appendBuf(out_buf, out_len, join_buf[path_end..jlen]);
}

fn processText(b: *Builder, start: usize, end: usize) HtmlError!void {
    if (start >= end) return;
    if (currentSuppressed(b)) return;
    var nonws = false;
    var i = start;
    while (i < end) : (i += 1) {
        if (!isSpace(b.src[i])) {
            nonws = true;
            break;
        }
    }
    if (!b.block_open) {
        const fi = findBlockFrame(b);
        if (fi != NO_OWNER and b.stack[fi].kind == K_PRE) {
            try ensureBlockForText(b);
        } else if (nonws) {
            try ensureBlockForText(b);
        } else {
            return;
        }
    }
    try appendDecodedText(b, b.src[start..end]);
}

fn handleBr(b: *Builder) HtmlError!void {
    const in_pre = hasOpenPreFrame(b) or (b.block_open and b.cur_kind == .pre);
    if (in_pre) {
        if (!b.block_open) try ensureBlockForText(b);
        try appendOutByte(b, '\n');
        return;
    }
    try finalizeCurrentBlock(b);
}

fn handleHr(b: *Builder) HtmlError!void {
    try autoClosePHeadings(b);
    try finalizeCurrentBlock(b);
    try startBlock(b, .rule, 0, 0, false, NO_OWNER);
    try finalizeCurrentBlock(b);
}

fn handleImg(b: *Builder, attrs: Attrs) HtmlError!void {
    try autoClosePHeadings(b);
    try finalizeCurrentBlock(b);
    try startBlock(b, .image, 0, 0, false, NO_OWNER);
    if (attrs.alt_present and attrs.alt.len > 0) {
        try appendDecodedText(b, attrs.alt);
    }
    try finalizeCurrentBlock(b);
}

fn matchDisplayDecl(decl: []const u8) bool {
    var a: usize = 0;
    var e: usize = decl.len;
    while (a < e and isSpace(decl[a])) : (a += 1) {}
    while (e > a and isSpace(decl[e - 1])) : (e -= 1) {}
    if (e - a < 7) return false;
    if (!eqIgnoreCase(decl[a .. a + 7], "display")) return false;
    var p = a + 7;
    while (p < e and isSpace(decl[p])) : (p += 1) {}
    if (p >= e or decl[p] != ':') return false;
    p += 1;
    while (p < e and isSpace(decl[p])) : (p += 1) {}
    if (e - p < 4) return false;
    if (!eqIgnoreCase(decl[p .. p + 4], "none")) return false;
    p += 4;
    while (p < e and isSpace(decl[p])) : (p += 1) {}
    return p == e;
}

fn styleIsDisplayNone(style: []const u8) bool {
    var pos: usize = 0;
    while (pos <= style.len) {
        var end = pos;
        while (end < style.len and style[end] != ';') : (end += 1) {}
        if (matchDisplayDecl(style[pos..end])) return true;
        if (end >= style.len) break;
        pos = end + 1;
    }
    return false;
}

fn parseOlStart(raw: []const u8) u16 {
    var i: usize = 0;
    while (i < raw.len and isSpace(raw[i])) : (i += 1) {}
    if (i < raw.len and raw[i] == '+') i += 1;
    if (i < raw.len and raw[i] == '-') return 1;
    var val: u32 = 0;
    var digits: usize = 0;
    while (i < raw.len and isDigit(raw[i])) : (i += 1) {
        const d: u32 = @intCast(u32, raw[i] - '0');
        if (val > 65535) {
            val = 65535;
        } else {
            val = val * 10 + d;
            if (val > 65535) val = 65535;
        }
        digits += 1;
    }
    if (digits == 0) return 1;
    if (val < 1) return 1;
    return @intCast(u16, val);
}

fn skipRawText(b: *Builder, tag: []const u8) void {
    const src = b.src;
    var pos = b.i;
    while (pos < src.len) {
        if (src[pos] == '<' and pos + 1 < src.len and src[pos + 1] == '/') {
            const ns = pos + 2;
            if (ns + tag.len <= src.len and eqIgnoreCase(src[ns .. ns + tag.len], tag)) {
                const after = ns + tag.len;
                if (after >= src.len or isSpace(src[after]) or src[after] == '>' or src[after] == '/') {
                    var q = after;
                    while (q < src.len and src[q] != '>') : (q += 1) {}
                    if (q < src.len) q += 1;
                    b.i = q;
                    return;
                }
            }
        }
        pos += 1;
    }
    b.i = src.len;
}

fn scanTag(b: *Builder) ParseTag {
    const src = b.src;
    const start = b.i;
    var p = start + 1;
    var out = ParseTag{
        .ok = false,
        .is_close = false,
        .self_close = false,
        .name = "",
        .attrs = attrsEmpty(),
        .next_pos = start + 1,
    };
    if (p >= src.len) return out;
    var is_close = false;
    if (src[p] == '/') {
        is_close = true;
        p += 1;
        if (p >= src.len) return out;
    }
    if (!isAlpha(src[p])) return out;
    const nstart = p;
    while (p < src.len and !isSpace(src[p]) and src[p] != '>' and src[p] != '/') : (p += 1) {}
    const name = src[nstart..p];
    if (name.len == 0) return out;
    var attrs = attrsEmpty();
    var self_close = false;
    var closed = false;
    while (p < src.len) {
        while (p < src.len and isSpace(src[p])) : (p += 1) {}
        if (p >= src.len) break;
        if (src[p] == '>') {
            p += 1;
            closed = true;
            break;
        }
        if (src[p] == '/') {
            if (p + 1 < src.len and src[p + 1] == '>') {
                p += 2;
                self_close = true;
                closed = true;
                break;
            }
            p += 1;
            continue;
        }
        const an_start = p;
        while (p < src.len and !isSpace(src[p]) and src[p] != '=' and src[p] != '>' and src[p] != '/') : (p += 1) {}
        if (p == an_start) {
            p += 1;
            continue;
        }
        const an = src[an_start..p];
        while (p < src.len and isSpace(src[p])) : (p += 1) {}
        var val: []const u8 = "";
        if (p < src.len and src[p] == '=') {
            p += 1;
            while (p < src.len and isSpace(src[p])) : (p += 1) {}
            if (p < src.len and (src[p] == '"' or src[p] == '\'')) {
                const qch = src[p];
                p += 1;
                const vs = p;
                while (p < src.len and src[p] != qch) : (p += 1) {}
                val = src[vs..p];
                if (p < src.len and src[p] == qch) p += 1;
            } else {
                const vs = p;
                while (p < src.len and !isSpace(src[p]) and src[p] != '>') : (p += 1) {}
                val = src[vs..p];
            }
        }
        if (is_close) continue;
        if (eqIgnoreCase(an, "href")) {
            if (!attrs.href_present) {
                attrs.href_present = true;
                attrs.href = val;
            }
        } else if (eqIgnoreCase(an, "alt")) {
            if (!attrs.alt_present) {
                attrs.alt_present = true;
                attrs.alt = val;
            }
        } else if (eqIgnoreCase(an, "style")) {
            if (!attrs.style_present) {
                attrs.style_present = true;
                attrs.style = val;
            }
        } else if (eqIgnoreCase(an, "start")) {
            if (!attrs.start_present) {
                attrs.start_present = true;
                attrs.start = val;
            }
        } else if (eqIgnoreCase(an, "xml:base")) {
            if (!attrs.xml_base_present) {
                attrs.xml_base_present = true;
                attrs.xml_base = val;
            }
        }
    }
    if (!closed) return out;
    out.ok = true;
    out.is_close = is_close;
    out.self_close = self_close;
    out.name = name;
    out.attrs = attrs;
    out.next_pos = p;
    return out;
}

fn handleEndTag(b: *Builder, tag: []const u8) HtmlError!void {
    if (eqIgnoreCase(tag, "script") or eqIgnoreCase(tag, "style")) return;
    if (eqIgnoreCase(tag, "div")) {
        const found = try popThroughTag(b, tag);
        if (found) try finalizeCurrentBlock(b);
        return;
    }
    if (eqIgnoreCase(tag, "table")) {
        var nested = false;
        var idx = b.sp_depth;
        while (idx > 1) {
            idx -= 1;
            if (b.stack[idx].kind == K_TABLE) {
                nested = b.stack[idx].table_nested;
                break;
            }
        }
        const found = try popThroughTag(b, tag);
        if (found and !nested) try finalizeCurrentBlock(b);
        return;
    }
    if (eqIgnoreCase(tag, "ul") or eqIgnoreCase(tag, "ol")) {
        const found = try popThroughTag(b, tag);
        if (found) try finalizeCurrentBlock(b);
        return;
    }
    const found2 = try popThroughTag(b, tag);
    _ = found2;
}

fn handleStartTag(b: *Builder, tag: []const u8, attrs: Attrs, self_close: bool) HtmlError!void {
    if (eqIgnoreCase(tag, "script") or eqIgnoreCase(tag, "style")) {
        if (!self_close) skipRawText(b, tag);
        return;
    }
    if (eqIgnoreCase(tag, "base")) {
        if (attrs.href_present and b.doc_base_len == 0) {
            var blen: usize = 0;
            try appendDecodedAttr(attrs.href, b.work_buf[0..], &blen, DOC_BASE_CAP);
            if (blen > 0) {
                var z: usize = 0;
                while (z < blen) : (z += 1) {
                    b.doc_base_buf[z] = b.work_buf[z];
                }
                b.doc_base_len = blen;
            }
        }
        return;
    }
    if (eqIgnoreCase(tag, "body")) {
        try autoCloseHeadForBody(b);
    }
    if (isUnsupportedTag(tag)) {
        if (!currentSuppressed(b)) {
            try ensureBlockForText(b);
            try appendLiteralText(b, "[unsupported: ");
            var ui: usize = 0;
            while (ui < tag.len) : (ui += 1) {
                try appendOutByte(b, lowerByte(tag[ui]));
            }
            try appendLiteralText(b, "]");
        }
        if (!self_close and b.sp_depth < MAX_DEPTH) {
            var f = frameClear();
            f.tag = tag;
            f.kind = K_UNKNOWN;
            f.suppressed = true;
            pushFrame(b, f);
        }
        return;
    }
    if (isVoidTag(tag)) {
        const hidden_void = attrs.style_present and styleIsDisplayNone(attrs.style);
        if (!currentSuppressed(b) and !hidden_void) {
            if (eqIgnoreCase(tag, "br")) {
                try handleBr(b);
            } else if (eqIgnoreCase(tag, "hr")) {
                try handleHr(b);
            } else if (eqIgnoreCase(tag, "img")) {
                try handleImg(b, attrs);
            }
        }
        return;
    }
    const hidden_attr = attrs.style_present and styleIsDisplayNone(attrs.style);
    const is_head = eqIgnoreCase(tag, "head");
    if (currentSuppressed(b) or hidden_attr or is_head) {
        if (!self_close and b.sp_depth < MAX_DEPTH) {
            var f = frameClear();
            f.tag = tag;
            if (is_head) { f.kind = K_HEAD; } else { f.kind = tagKind(tag); }
            f.suppressed = true;
            pushFrame(b, f);
        }
        return;
    }
    if (b.sp_depth >= MAX_DEPTH) return;
    const kind = tagKind(tag);
    var nested_table = false;
    if (kind == K_TABLE) {
        nested_table = hasOpenTable(b);
        if (!nested_table) {
            try autoClosePHeadings(b);
            try finalizeCurrentBlock(b);
        }
    }
    if (kind == K_P or kind == K_DIV or isHeadingKind(kind) or kind == K_UL or kind == K_OL or kind == K_LI or kind == K_QUOTE or kind == K_PRE) {
        try autoClosePHeadings(b);
        if (kind == K_LI) try autoCloseLi(b);
        try finalizeCurrentBlock(b);
    }
    if (kind == K_TR) {
        const ti = findTableFrame(b);
        if (ti == NO_OWNER) return;
        nested_table = b.stack[ti].table_nested;
        try autoCloseTr(b);
        if (b.stack[ti].row_count >= MAX_TABLE_ROWS) return error.TextTooLong;
        b.stack[ti].row_count += 1;
        if (!nested_table) {
            try finalizeCurrentBlock(b);
        } else {
            if (!b.block_open) try ensureBlockForText(b);
            try appendOutByte(b, '\n');
        }
    }
    if (kind == K_TD or kind == K_TH) {
        try autoCloseCell(b);
        const tri = findTrFrame(b);
        if (tri == NO_OWNER) return;
        if (b.stack[tri].cell_count >= MAX_TABLE_CELLS) return error.TextTooLong;
        const prev_cells = b.stack[tri].cell_count;
        if (prev_cells > 0) {
            if (!b.block_open) try ensureBlockForText(b);
            try appendLiteralText(b, " | ");
        }
        b.stack[tri].cell_count = prev_cells + 1;
    }
    if (self_close) return;
    var f = frameClear();
    f.tag = tag;
    f.kind = kind;
    if (kind == K_P) {
        f.is_block = true;
        f.block_kind = .para;
    } else if (isHeadingKind(kind)) {
        f.is_block = true;
        f.block_kind = headingBlockKind(kind);
    } else if (kind == K_UL or kind == K_OL) {
        f.is_list = true;
        f.list_ordered = (kind == K_OL);
        if (kind == K_OL) {
            if (attrs.start_present) { f.list_next = parseOlStart(attrs.start); } else { f.list_next = 1; }
        } else {
            f.list_next = 0;
        }
        b.list_depth += 1;
    } else if (kind == K_LI) {
        const lf = findListFrame(b);
        var ind: u8 = 0;
        if (b.list_depth > 0) {
            var d = b.list_depth;
            if (d > 255) d = 255;
            ind = @intCast(u8, d);
        }
        var ord: u16 = 0;
        if (lf != NO_OWNER) {
            if (b.stack[lf].list_ordered) {
                ord = b.stack[lf].list_next;
                if (b.stack[lf].list_next < 65535) b.stack[lf].list_next += 1;
            }
        }
        f.is_block = true;
        f.block_kind = .li;
        f.block_indent = ind;
        f.block_ordinal = ord;
        f.is_li = true;
    } else if (kind == K_QUOTE) {
        var qc: u32 = 0;
        var qi = b.sp_depth;
        while (qi > 1) {
            qi -= 1;
            if (b.stack[qi].kind == K_QUOTE) qc += 1;
        }
        var qi8: u8 = 0;
        if (qc > 255) { qi8 = 255; } else { qi8 = @intCast(u8, qc); }
        f.is_block = true;
        f.block_kind = .quote;
        f.block_indent = qi8;
    } else if (kind == K_PRE) {
        f.is_block = true;
        f.block_kind = .pre;
        f.trim_pre = true;
    } else if (kind == K_TABLE) {
        f.table_nested = nested_table;
        f.row_count = 0;
    } else if (kind == K_TR) {
        f.is_block = true;
        f.block_kind = .pre;
        f.is_tr = true;
        f.tr_nested = nested_table;
        f.cell_count = 0;
    } else if (kind == K_TD or kind == K_TH) {
        f.is_cell = true;
    }
    var has_base = false;
    var base_slice: []const u8 = "";
    if (attrs.xml_base_present) {
        var blen: usize = 0;
        try appendDecodedAttr(attrs.xml_base, b.work_buf[0..], &blen, WORK_CAP);
        const parent_base = currentBase(b);
        var nlen: usize = 0;
        try resolveUrl(parent_base, b.work_buf[0..blen], b.base_buf[b.base_used..BASE_CAP], &nlen);
        const mark = b.base_used;
        base_slice = b.base_buf[mark .. mark + nlen];
        b.base_used = mark + nlen;
        has_base = true;
        f.has_base = true;
        f.base = base_slice;
        f.base_mark = mark;
    }
    var new_link: u16 = std_flow.NO_LINK;
    if (kind == K_A and attrs.href_present) {
        var hlen: usize = 0;
        try appendDecodedAttr(attrs.href, b.work_buf[0..], &hlen, WORK_CAP);
        if (hlen > 0) {
            var eff: []const u8 = currentBase(b);
            if (has_base) eff = base_slice;
            var rlen: usize = 0;
            try resolveUrl(eff, b.work_buf[0..hlen], b.resolve_buf[0..], &rlen);
            if (b.link_count >= MAX_LINKS) return error.TooManyLinks;
            if (b.fill) {
                const raw = std_arena.alloc(b.arena, rlen) catch return error.OutOfMemory;
                var z: usize = 0;
                while (z < rlen) : (z += 1) {
                    raw[z] = b.resolve_buf[z];
                }
                var hs: []const u8 = raw[0..rlen];
                b.links_out[b.link_count] = std_flow.Link{
                    .href = hs,
                    .ordinal = @intCast(u16, b.link_count + 1),
                };
            }
            new_link = @intCast(u16, b.link_count);
            b.link_count += 1;
        }
    }
    const affects_style = (kind == K_B or kind == K_I or kind == K_CODE or new_link != std_flow.NO_LINK);
    if (affects_style) try flushSpan(b);
    if (kind == K_B) {
        f.is_strong = true;
        b.strong_depth += 1;
    } else if (kind == K_I) {
        f.is_emph = true;
        b.emph_depth += 1;
    } else if (kind == K_CODE) {
        f.is_code = true;
        b.code_depth += 1;
    }
    if (new_link != std_flow.NO_LINK) {
        f.is_link = true;
        f.prev_link = b.cur_link;
        b.cur_link = new_link;
    }
    pushFrame(b, f);
}

fn parsePass(b: *Builder) HtmlError!void {
    while (b.i < b.src.len) {
        if (b.src[b.i] != '<') {
            const start = b.i;
            while (b.i < b.src.len and b.src[b.i] != '<') : (b.i += 1) {}
            try processText(b, start, b.i);
            continue;
        }
        const src = b.src;
        const pos = b.i;
        if (startsWithAt(src, pos, "<!--")) {
            const end = findSeqFrom(src, pos + 4, "-->");
            if (end < src.len) { b.i = end + 3; } else { b.i = src.len; }
            continue;
        }
        if (startsWithAt(src, pos, "<![CDATA[")) {
            const cstart = pos + 9;
            const ce = findSeqFrom(src, cstart, "]]>");
            if (ce < src.len) {
                try processText(b, cstart, ce);
                b.i = ce + 3;
            } else {
                try processText(b, cstart, src.len);
                b.i = src.len;
            }
            continue;
        }
        if (pos + 1 < src.len and src[pos + 1] == '!') {
            const end = findCharFrom(src, pos + 2, '>');
            if (end < src.len) { b.i = end + 1; } else { b.i = src.len; }
            continue;
        }
        if (pos + 1 < src.len and src[pos + 1] == '?') {
            const end = findSeqFrom(src, pos + 2, "?>");
            if (end < src.len) {
                b.i = end + 2;
            } else {
                const end2 = findCharFrom(src, pos + 2, '>');
                if (end2 < src.len) { b.i = end2 + 1; } else { b.i = src.len; }
            }
            continue;
        }
        const pt = scanTag(b);
        if (!pt.ok) {
            try processText(b, pos, pos + 1);
            b.i = pos + 1;
            continue;
        }
        b.i = pt.next_pos;
        if (pt.is_close) {
            try handleEndTag(b, pt.name);
        } else {
            try handleStartTag(b, pt.name, pt.attrs, pt.self_close);
        }
    }
    while (b.sp_depth > 1) {
        try popFrame(b);
    }
    try finalizeCurrentBlock(b);
}

pub fn parse(arena: *std_arena.Arena, src: []const u8) HtmlError!std_flow.Doc {
    if (!std_xml.validateUtf8(src)) return error.Malformed;
    var eb: [0]std_flow.Block = undefined;
    var es: [0]std_flow.Span = undefined;
    var el: [0]std_flow.Link = undefined;
    var b: Builder = undefined;
    builderInit(&b, arena, src, false, eb[0..], es[0..], el[0..]);
    try parsePass(&b);
    const nb = b.block_count;
    const ns = b.span_count;
    const nl = b.link_count;
    var blocks: []std_flow.Block = eb[0..];
    var spans: []std_flow.Span = es[0..];
    var links: []std_flow.Link = el[0..];
    if (nb > 0) {
        try alignArena(arena, 4);
        const raw = std_arena.alloc(arena, nb * @sizeOf(std_flow.Block)) catch return error.OutOfMemory;
        blocks = @ptrCast([*]std_flow.Block, raw)[0..nb];
    }
    if (ns > 0) {
        try alignArena(arena, 4);
        const raw = std_arena.alloc(arena, ns * @sizeOf(std_flow.Span)) catch return error.OutOfMemory;
        spans = @ptrCast([*]std_flow.Span, raw)[0..ns];
    }
    if (nl > 0) {
        try alignArena(arena, 4);
        const raw = std_arena.alloc(arena, nl * @sizeOf(std_flow.Link)) catch return error.OutOfMemory;
        links = @ptrCast([*]std_flow.Link, raw)[0..nl];
    }
    builderInit(&b, arena, src, true, blocks, spans, links);
    try parsePass(&b);
    if (b.block_count != nb or b.span_count != ns or b.link_count != nl) return error.Malformed;
    const doc = std_flow.Doc{ .blocks = blocks[0..nb], .links = links[0..nl] };
    return doc;
}
