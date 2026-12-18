// std_flow.zig — Z98 std lib L5: reader layout, pagination, and codepoint offsets.
//
// Owns the shared reader/link model types (Link, Doc, Style, Span, BlockKind,
// Block, Run, Line, PageRange) and consumes only std_arena. Layout is
// deterministic for the same Doc + measure; layout outputs and synthetic
// prefix/marker/placeholder texts are arena-owned until the arena reset.
//
// Offset domain (S3.2): rendered logical stream, per block rendered prefix +
// span texts with link markers + image placeholder + one trailing '\n' (pre
// keeps internal newlines). Blank synthetic separators are layout-only and own
// no offsets. Offsets are Unicode codepoint offsets (UTF-8 decoded), never
// byte offsets.

const std_arena = @import("std_arena.zig");

pub const FlowError = error{
    OutOfMemory,
    TooManyBlocks,
    TooManyLines,
    TextTooLong,
};

pub const MAX_BLOCKS: usize = 4096;
pub const MAX_LINES: usize = 16384;
pub const MAX_TEXT_BYTES: usize = 262144;

pub const NO_LINK: u16 = 0xFFFF;

pub const Link = struct {
    href: []const u8,
    ordinal: u16,
};

pub const Style = enum(u8) { normal, strong, emph, code, link };

pub const Span = struct {
    text: []const u8,
    style: Style,
    link_idx: u16,
};

pub const BlockKind = enum(u8) {
    para,
    h1,
    h2,
    h3,
    h4,
    h5,
    h6,
    li,
    quote,
    pre,
    rule,
    image,
    pagebreak,
};

pub const Block = struct {
    kind: BlockKind,
    spans: []const Span,
    indent: u8,
    ordinal: u16,
};

pub const Doc = struct {
    blocks: []const Block,
    links: []const Link,
};

pub const Run = struct {
    text: []const u8,
    style: Style,
    link_idx: u16,
};

pub const Line = struct {
    runs: []const Run,
    block: u32,
    flags: u8,
};

pub const PageRange = struct {
    start_line: u32,
    end_line: u32,
    start_offset: u32,
    end_offset: u32,
};

pub const FLAG_HEADING_MASK: u8 = 0x07;
pub const FLAG_FIRST: u8 = 0x08;
pub const FLAG_PRE: u8 = 0x10;
pub const FLAG_SYNTHETIC: u8 = 0x20;
pub const FLAG_PAGEBREAK: u8 = 0x40;

// Internal layout ownership bit: a collapsed soft-wrap separator (exactly one
// normalized whitespace codepoint) belongs to this line's logical offset span.
const FLAG_LOGICAL_WRAP_SPACE: u8 = 0x80;

const GROUP_COPY_BASE: u32 = 0x40000000;
const GROUP_MARKER_BASE: u32 = 0x80000000;

const Unit = struct {
    text: []const u8,
    style: Style,
    link_idx: u16,
    is_space: bool,
    group: u32,
    off: u32,
};

const Cursor = struct {
    spans: []const Span,
    links: []const Link,
    arena: *std_arena.Arena,
    fill: bool,
    span_i: u32,
    byte_i: u32,
    need_setup: bool,
    last_span_link: u16,
    in_marker: bool,
    marker_pos: u32,
    marker_len: u32,
    marker_style: Style,
    marker_link: u16,
    marker_group: u32,
    marker_buf: [16]u8,
    marker_arena: []const u8,
};

const Emitter = struct {
    fill: bool,
    lines: []Line,
    runs_out: []Run,
    line_count: u32,
    run_count: u32,
    copy_serial: u32,
    cur_line_start: u32,
    cur_block: u32,
    cur_flags: u8,
    has_last: bool,
    last_style: Style,
    last_link: u16,
    last_group: u32,
    last_end_off: u32,
    last_base: []const u8,
    last_len: u32,
};

fn alignArena(arena: *std_arena.Arena, align: usize) FlowError!void {
    const addr: usize = @ptrToInt(arena.data) + arena.used;
    const mod = addr % align;
    if (mod != 0) {
        const pad = align - mod;
        _ = std_arena.alloc(arena, pad) catch return error.OutOfMemory;
    }
}

fn cpLenAt(s: []const u8, i: usize) usize {
    if (i >= s.len) return 1;
    const b = s[i];
    if (b < 0x80) return 1;
    if (b >= 0xC2 and b <= 0xDF) {
        if (i + 1 < s.len) return 2;
        return 1;
    }
    if (b >= 0xE0 and b <= 0xEF) {
        if (i + 2 < s.len) return 3;
        return 1;
    }
    if (b >= 0xF0 and b <= 0xF4) {
        if (i + 3 < s.len) return 4;
        return 1;
    }
    return 1;
}

fn countCodepoints(s: []const u8) u32 {
    var n: u32 = 0;
    var i: usize = 0;
    while (i < s.len) {
        const step = cpLenAt(s, i);
        i += step;
        n += 1;
    }
    return n;
}

fn extSlice(base: []const u8, add: usize) []const u8 {
    const p: [*]const u8 = base.ptr;
    return p[0 .. base.len + add];
}

fn formatMarker(buf: *[16]u8, num: u32) u32 {
    var digits: [12]u8 = undefined;
    var n: u32 = 0;
    var v: u32 = num;
    if (v == 0) {
        digits[0] = '0';
        n = 1;
    } else {
        while (v > 0) {
            const di: usize = @intCast(usize, n);
            digits[di] = @intCast(u8, 48 + (v % 10));
            n += 1;
            v = v / 10;
        }
    }
    var out: u32 = 0;
    buf[0] = '[';
    out = 1;
    var k: u32 = 0;
    while (k < n) : (k += 1) {
        const di: usize = @intCast(usize, n - 1 - k);
        const oi: usize = @intCast(usize, out);
        buf[oi] = digits[di];
        out += 1;
    }
    const oi2: usize = @intCast(usize, out);
    buf[oi2] = ']';
    out += 1;
    const oi3: usize = @intCast(usize, out);
    buf[oi3] = ' ';
    out += 1;
    return out;
}

fn formatOrdinal(buf: *[16]u8, ord: u16) u32 {
    if (ord == 0) {
        buf[0] = '*';
        buf[1] = ' ';
        return 2;
    }
    var digits: [8]u8 = undefined;
    var n: u32 = 0;
    var v: u32 = @intCast(u32, ord);
    while (v > 0) {
        const di: usize = @intCast(usize, n);
        digits[di] = @intCast(u8, 48 + (v % 10));
        n += 1;
        v = v / 10;
    }
    var out: u32 = 0;
    var k: u32 = 0;
    while (k < n) : (k += 1) {
        const di: usize = @intCast(usize, n - 1 - k);
        const oi: usize = @intCast(usize, out);
        buf[oi] = digits[di];
        out += 1;
    }
    const oi2: usize = @intCast(usize, out);
    buf[oi2] = '.';
    out += 1;
    const oi3: usize = @intCast(usize, out);
    buf[oi3] = ' ';
    out += 1;
    return out;
}

fn headingLevelOf(kind: BlockKind) u8 {
    if (kind == .h1) return 1;
    if (kind == .h2) return 2;
    if (kind == .h3) return 3;
    if (kind == .h4) return 4;
    if (kind == .h5) return 5;
    if (kind == .h6) return 6;
    return 0;
}

fn isHeadingKind(kind: BlockKind) bool {
    return headingLevelOf(kind) != 0;
}

fn cursorInit(spans: []const Span, links: []const Link, arena: *std_arena.Arena, fill: bool) Cursor {
    var c = Cursor{
        .spans = spans,
        .links = links,
        .arena = arena,
        .fill = fill,
        .span_i = 0,
        .byte_i = 0,
        .need_setup = true,
        .last_span_link = NO_LINK,
        .in_marker = false,
        .marker_pos = 0,
        .marker_len = 0,
        .marker_style = Style.link,
        .marker_link = NO_LINK,
        .marker_group = 0,
        .marker_buf = undefined,
        .marker_arena = "",
    };
    return c;
}

fn cursorNext(c: *Cursor, allow_alloc: bool, out: *Unit) FlowError!bool {
    while (true) {
        if (c.in_marker) {
            if (c.marker_pos < c.marker_len) {
                const pos: usize = @intCast(usize, c.marker_pos);
                var txt: []const u8 = "";
                if (c.marker_len > 0 and c.marker_arena.len == @intCast(usize, c.marker_len)) {
                    txt = c.marker_arena[pos .. pos + 1];
                } else {
                    txt = c.marker_buf[pos .. pos + 1];
                }
                const b = txt[0];
                const is_sp = b == ' ';
                out.* = Unit{
                    .text = txt,
                    .style = c.marker_style,
                    .link_idx = c.marker_link,
                    .is_space = is_sp,
                    .group = c.marker_group,
                    .off = c.marker_pos,
                };
                c.marker_pos += 1;
                return true;
            }
            c.in_marker = false;
        }
        if (c.span_i >= @intCast(u32, c.spans.len)) {
            return false;
        }
        const si: usize = @intCast(usize, c.span_i);
        if (c.need_setup) {
            const link: u16 = c.spans[si].link_idx;
            var need_marker = false;
            if (link != NO_LINK and link != c.last_span_link) {
                need_marker = true;
            }
            c.last_span_link = link;
            c.need_setup = false;
            if (need_marker) {
                var num: u32 = @intCast(u32, link) + 1;
                const li: usize = @intCast(usize, link);
                if (li < c.links.len) {
                    const ord = c.links[li].ordinal;
                    if (ord != 0) num = @intCast(u32, ord);
                }
                c.marker_len = formatMarker(&c.marker_buf, num);
                c.marker_pos = 0;
                c.marker_style = Style.link;
                c.marker_link = link;
                c.marker_group = GROUP_MARKER_BASE + c.span_i;
                c.marker_arena = "";
                if (allow_alloc and c.fill) {
                    const mlen: usize = @intCast(usize, c.marker_len);
                    const raw = std_arena.alloc(c.arena, mlen) catch return error.OutOfMemory;
                    const dst = raw[0..mlen];
                    var mi: usize = 0;
                    while (mi < mlen) : (mi += 1) {
                        dst[mi] = c.marker_buf[mi];
                    }
                    var ms: []const u8 = dst;
                    c.marker_arena = ms;
                }
                c.in_marker = true;
                continue;
            }
        }
        const src = c.spans[si].text;
        const bi: usize = @intCast(usize, c.byte_i);
        if (bi < src.len) {
            const n = cpLenAt(src, bi);
            const txt = src[bi .. bi + n];
            const b = txt[0];
            const is_sp = b == ' ' or b == '\t' or b == '\n' or b == '\r';
            const off = c.byte_i;
            const st = c.spans[si].style;
            const lk = c.spans[si].link_idx;
            c.byte_i += @intCast(u32, n);
            out.* = Unit{
                .text = txt,
                .style = st,
                .link_idx = lk,
                .is_space = is_sp,
                .group = c.span_i,
                .off = off,
            };
            return true;
        }
        c.span_i += 1;
        c.byte_i = 0;
        c.need_setup = true;
    }
    return false;
}

fn emInit(fill: bool, lines: []Line, runs_out: []Run) Emitter {
    var em = Emitter{
        .fill = fill,
        .lines = lines,
        .runs_out = runs_out,
        .line_count = 0,
        .run_count = 0,
        .copy_serial = 0,
        .cur_line_start = 0,
        .cur_block = 0,
        .cur_flags = 0,
        .has_last = false,
        .last_style = Style.normal,
        .last_link = NO_LINK,
        .last_group = 0,
        .last_end_off = 0,
        .last_base = "",
        .last_len = 0,
    };
    return em;
}

fn emStartLine(em: *Emitter, block: u32, flags: u8) void {
    em.cur_line_start = em.run_count;
    em.cur_block = block;
    em.cur_flags = flags;
    em.has_last = false;
    em.last_len = 0;
}

fn emSetFlag(em: *Emitter, flag: u8) void {
    em.cur_flags |= flag;
}

fn emFinishLine(em: *Emitter) FlowError!void {
    if (em.fill) {
        const lc: usize = @intCast(usize, em.line_count);
        const rs: usize = @intCast(usize, em.cur_line_start);
        const re: usize = @intCast(usize, em.run_count);
        em.lines[lc] = Line{
            .runs = em.runs_out[rs..re],
            .block = em.cur_block,
            .flags = em.cur_flags,
        };
    }
    em.line_count += 1;
    if (em.line_count > @intCast(u32, MAX_LINES)) return error.TooManyLines;
}

fn emEmitText(em: *Emitter, text: []const u8, style: Style, link: u16, group: u32, off: u32) void {
    const tlen: u32 = @intCast(u32, text.len);
    if (tlen == 0) return;
    var merge = false;
    if (em.has_last and em.last_style == style and em.last_link == link and em.last_group == group and em.last_end_off == off) {
        merge = true;
    }
    if (merge) {
        const newlen: u32 = em.last_len + tlen;
        if (em.fill) {
            const idx: usize = @intCast(usize, em.run_count - 1);
            const add: usize = @intCast(usize, newlen) - em.last_base.len;
            em.runs_out[idx].text = extSlice(em.last_base, add);
        }
        em.last_len = newlen;
        em.last_end_off = off + tlen;
    } else {
        if (em.fill) {
            const idx: usize = @intCast(usize, em.run_count);
            em.runs_out[idx] = Run{ .text = text, .style = style, .link_idx = link };
        }
        em.run_count += 1;
        em.has_last = true;
        em.last_style = style;
        em.last_link = link;
        em.last_group = group;
        em.last_end_off = off + tlen;
        em.last_base = text;
        em.last_len = tlen;
    }
}

fn emEmitMeta(em: *Emitter, tlen: u32, style: Style, link: u16, group: u32, off: u32) void {
    if (tlen == 0) return;
    var merge = false;
    if (em.has_last and em.last_style == style and em.last_link == link and em.last_group == group and em.last_end_off == off) {
        merge = true;
    }
    if (merge) {
        em.last_len = em.last_len + tlen;
        em.last_end_off = off + tlen;
    } else {
        em.run_count += 1;
        em.has_last = true;
        em.last_style = style;
        em.last_link = link;
        em.last_group = group;
        em.last_end_off = off + tlen;
        em.last_len = tlen;
    }
}

fn emNextCopyGroup(em: *Emitter) u32 {
    const g: u32 = GROUP_COPY_BASE + em.copy_serial;
    em.copy_serial += 1;
    return g;
}

fn emitCopyFill(em: *Emitter, text: []const u8, style: Style, link: u16) void {
    if (text.len == 0) return;
    const g = emNextCopyGroup(em);
    emEmitText(em, text, style, link, g, 0);
}

fn emitCopyCount(em: *Emitter, tlen: u32, style: Style, link: u16) void {
    if (tlen == 0) return;
    const g = emNextCopyGroup(em);
    emEmitMeta(em, tlen, style, link, g, 0);
}

fn emitIndent(em: *Emitter, arena: *std_arena.Arena, fill: bool, n: u32) FlowError!void {
    if (n == 0) return;
    const ni: usize = @intCast(usize, n);
    if (fill) {
        const raw = std_arena.alloc(arena, ni) catch return error.OutOfMemory;
        const s = raw[0..ni];
        var i: usize = 0;
        while (i < ni) : (i += 1) {
            s[i] = ' ';
        }
        var sl: []const u8 = s;
        emitCopyFill(em, sl, Style.normal, NO_LINK);
    } else {
        emitCopyCount(em, n, Style.normal, NO_LINK);
    }
}

fn emitOrdinalPrefix(em: *Emitter, arena: *std_arena.Arena, fill: bool, ord: u16) FlowError!u32 {
    var buf: [16]u8 = undefined;
    const len = formatOrdinal(&buf, ord);
    const li: usize = @intCast(usize, len);
    if (fill) {
        const raw = std_arena.alloc(arena, li) catch return error.OutOfMemory;
        const s = raw[0..li];
        var i: usize = 0;
        while (i < li) : (i += 1) {
            s[i] = buf[i];
        }
        var sl: []const u8 = s;
        emitCopyFill(em, sl, Style.normal, NO_LINK);
    } else {
        emitCopyCount(em, len, Style.normal, NO_LINK);
    }
    return len;
}

fn startNormalLine(
    em: *Emitter,
    block: Block,
    block_idx: u32,
    arena: *std_arena.Arena,
    fill: bool,
    is_first: bool,
    level: u8,
) FlowError!u32 {
    var flags: u8 = level;
    if (is_first) flags |= FLAG_FIRST;
    emStartLine(em, block_idx, flags);
    var units: u32 = 0;
    if (isHeadingKind(block.kind)) {
        units = 0;
    } else if (block.kind == .quote) {
        units = @intCast(u32, block.indent) + 1;
    } else if (block.kind == .li) {
        units = @intCast(u32, block.indent);
        if (!is_first) units += 1;
    } else {
        units = @intCast(u32, block.indent);
    }
    const indent_len: u32 = units * 2;
    try emitIndent(em, arena, fill, indent_len);
    var prefix_len: u32 = 0;
    if (block.kind == .li and is_first) {
        prefix_len = try emitOrdinalPrefix(em, arena, fill, block.ordinal);
    }
    return indent_len + prefix_len;
}

fn emitBlockNormal(
    em: *Emitter,
    block: Block,
    block_idx: u32,
    links: []const Link,
    width: u16,
    arena: *std_arena.Arena,
    fill: bool,
    space_text: []const u8,
) FlowError!void {
    const level = headingLevelOf(block.kind);
    var width_eff: i32 = @intCast(i32, width);
    if (width_eff <= 0) width_eff = 1;

    var c = cursorInit(block.spans, links, arena, fill);
    var first_line = true;
    var fixed_cols: u32 = try startNormalLine(em, block, block_idx, arena, fill, true, level);
    var content_cols: u32 = 0;

    var have_pending = false;
    var p_copy = false;
    var p_text: []const u8 = "";
    var p_style: Style = Style.normal;
    var p_link: u16 = NO_LINK;
    var p_group: u32 = 0;
    var p_off: u32 = 0;

    while (true) {
        var ws_any = false;
        var ws_count: u32 = 0;
        var fw_text: []const u8 = "";
        var fw_style: Style = Style.normal;
        var fw_link: u16 = NO_LINK;
        var fw_group: u32 = 0;
        var fw_off: u32 = 0;
        while (true) {
            var tmp = c;
            var u: Unit = undefined;
            const got = try cursorNext(&tmp, false, &u);
            if (!got) {
                try emFinishLine(em);
                return;
            }
            if (u.is_space) {
                if (!ws_any) {
                    ws_any = true;
                    ws_count = 1;
                    fw_text = u.text;
                    fw_style = u.style;
                    fw_link = u.link_idx;
                    fw_group = u.group;
                    fw_off = u.off;
                } else {
                    ws_count += 1;
                }
                c = tmp;
                continue;
            }
            break;
        }
        if (ws_any) {
            p_style = fw_style;
            p_link = fw_link;
            const is_marker_ws = (fw_group & GROUP_MARKER_BASE) != 0;
            if (ws_count == 1 and !is_marker_ws and fw_group < GROUP_COPY_BASE and fw_text.len == 1 and fw_text[0] == ' ') {
                p_copy = false;
                p_text = fw_text;
                p_group = fw_group;
                p_off = fw_off;
            } else {
                p_copy = true;
                p_text = space_text;
                p_group = 0;
                p_off = 0;
            }
            have_pending = true;
        }
        if (have_pending and content_cols == 0) {
            have_pending = false;
        }

        var remaining: i32 = width_eff - @intCast(i32, fixed_cols) - @intCast(i32, content_cols);
        var sp_cols: i32 = 0;
        if (have_pending) sp_cols = 1;
        var limit: i32 = remaining - sp_cols;

        if (limit <= 0) {
            if (content_cols > 0) {
                if (have_pending) emSetFlag(em, FLAG_LOGICAL_WRAP_SPACE);
                try emFinishLine(em);
                first_line = false;
                fixed_cols = try startNormalLine(em, block, block_idx, arena, fill, false, level);
                content_cols = 0;
                have_pending = false;
                continue;
            }
            var take: u32 = 1;
            var k0: u32 = 0;
            var emitted0: u32 = 0;
            while (k0 < take) : (k0 += 1) {
                var cu0: Unit = undefined;
                const got0 = try cursorNext(&c, fill, &cu0);
                if (!got0) break;
                emEmitText(em, cu0.text, cu0.style, cu0.link_idx, cu0.group, cu0.off);
                emitted0 += 1;
            }
            content_cols += emitted0;
            try emFinishLine(em);
            first_line = false;
            fixed_cols = try startNormalLine(em, block, block_idx, arena, fill, false, level);
            content_cols = 0;
            have_pending = false;
            continue;
        }

        var wc = c;
        var wlen: u32 = 0;
        var too_long = false;
        while (true) {
            var wu: Unit = undefined;
            const gotw = try cursorNext(&wc, false, &wu);
            if (!gotw) break;
            if (wu.is_space) break;
            wlen += 1;
            if (@intCast(i32, wlen) > limit) {
                too_long = true;
                break;
            }
        }

        if (!too_long) {
            if (have_pending) {
                if (p_copy) {
                    if (fill) {
                        emitCopyFill(em, space_text, p_style, p_link);
                    } else {
                        emitCopyCount(em, 1, p_style, p_link);
                    }
                } else {
                    emEmitText(em, p_text, p_style, p_link, p_group, p_off);
                }
                content_cols += 1;
                have_pending = false;
            }
            var k1: u32 = 0;
            while (k1 < wlen) : (k1 += 1) {
                var cu: Unit = undefined;
                const got2 = try cursorNext(&c, fill, &cu);
                if (!got2) break;
                emEmitText(em, cu.text, cu.style, cu.link_idx, cu.group, cu.off);
            }
            content_cols += wlen;
            continue;
        }

        if (content_cols > 0) {
            if (have_pending) emSetFlag(em, FLAG_LOGICAL_WRAP_SPACE);
            try emFinishLine(em);
            first_line = false;
            fixed_cols = try startNormalLine(em, block, block_idx, arena, fill, false, level);
            content_cols = 0;
            have_pending = false;
            continue;
        }

        var take2: u32 = 0;
        if (remaining > 0) {
            take2 = @intCast(u32, remaining);
        } else {
            take2 = 1;
        }
        var k2: u32 = 0;
        var emitted2: u32 = 0;
        while (k2 < take2) : (k2 += 1) {
            var cu2: Unit = undefined;
            const got3 = try cursorNext(&c, fill, &cu2);
            if (!got3) break;
            emEmitText(em, cu2.text, cu2.style, cu2.link_idx, cu2.group, cu2.off);
            emitted2 += 1;
        }
        content_cols += emitted2;
        try emFinishLine(em);
        first_line = false;
        fixed_cols = try startNormalLine(em, block, block_idx, arena, fill, false, level);
        content_cols = 0;
        have_pending = false;
        _ = first_line;
    }
}

fn emitBlockPre(
    em: *Emitter,
    block: Block,
    block_idx: u32,
    links: []const Link,
    arena: *std_arena.Arena,
    fill: bool,
) FlowError!void {
    var c = cursorInit(block.spans, links, arena, fill);
    var first_of_block = true;
    var flags: u8 = FLAG_PRE;
    if (first_of_block) flags |= FLAG_FIRST;
    emStartLine(em, block_idx, flags);
    const indent_len: u32 = @intCast(u32, block.indent) * 2;
    try emitIndent(em, arena, fill, indent_len);
    while (true) {
        var u: Unit = undefined;
        const got = try cursorNext(&c, fill, &u);
        if (!got) break;
        if (u.text.len == 1 and u.text[0] == '\n') {
            try emFinishLine(em);
            first_of_block = false;
            var nflags: u8 = FLAG_PRE;
            emStartLine(em, block_idx, nflags);
            try emitIndent(em, arena, fill, indent_len);
            continue;
        }
        emEmitText(em, u.text, u.style, u.link_idx, u.group, u.off);
    }
    try emFinishLine(em);
}

fn emitBlockRule(
    em: *Emitter,
    block_idx: u32,
    width: u16,
    arena: *std_arena.Arena,
    fill: bool,
) FlowError!void {
    emStartLine(em, block_idx, FLAG_FIRST);
    if (width > 0) {
        const w: u32 = @intCast(u32, width);
        const wi: usize = @intCast(usize, width);
        if (fill) {
            const raw = std_arena.alloc(arena, wi) catch return error.OutOfMemory;
            const s = raw[0..wi];
            var i: usize = 0;
            while (i < wi) : (i += 1) {
                s[i] = '-';
            }
            var sl: []const u8 = s;
            emitCopyFill(em, sl, Style.normal, NO_LINK);
        } else {
            emitCopyCount(em, w, Style.normal, NO_LINK);
        }
    }
    try emFinishLine(em);
}

fn emitBlockImage(
    em: *Emitter,
    block: Block,
    block_idx: u32,
    arena: *std_arena.Arena,
    fill: bool,
) FlowError!void {
    emStartLine(em, block_idx, FLAG_FIRST);
    const indent_len: u32 = @intCast(u32, block.indent) * 2;
    try emitIndent(em, arena, fill, indent_len);
    var alt_len: usize = 0;
    var si: usize = 0;
    while (si < block.spans.len) : (si += 1) {
        alt_len += block.spans[si].text.len;
    }
    if (alt_len == 0) {
        if (fill) {
            const raw = std_arena.alloc(arena, 7) catch return error.OutOfMemory;
            const s = raw[0..7];
            const p0: []const u8 = "[image]";
            var i: usize = 0;
            while (i < 7) : (i += 1) {
                s[i] = p0[i];
            }
            var sl: []const u8 = s;
            emitCopyFill(em, sl, Style.normal, NO_LINK);
        } else {
            emitCopyCount(em, 7, Style.normal, NO_LINK);
        }
    } else {
        const total_len: usize = alt_len + 9;
        if (fill) {
            const raw = std_arena.alloc(arena, total_len) catch return error.OutOfMemory;
            const s = raw[0..total_len];
            const pre: []const u8 = "[image: ";
            var i: usize = 0;
            while (i < 8) : (i += 1) {
                s[i] = pre[i];
            }
            var pos: usize = 8;
            si = 0;
            while (si < block.spans.len) : (si += 1) {
                const t = block.spans[si].text;
                var j: usize = 0;
                while (j < t.len) : (j += 1) {
                    s[pos] = t[j];
                    pos += 1;
                }
            }
            s[pos] = ']';
            var sl: []const u8 = s;
            emitCopyFill(em, sl, Style.normal, NO_LINK);
        } else {
            emitCopyCount(em, @intCast(u32, total_len), Style.normal, NO_LINK);
        }
    }
    try emFinishLine(em);
}

fn emitLayout(
    doc: Doc,
    width: u16,
    arena: *std_arena.Arena,
    fill: bool,
    lines_buf: []Line,
    runs_buf: []Run,
    line_count_out: *u32,
    run_count_out: *u32,
) FlowError!void {
    var em = emInit(fill, lines_buf, runs_buf);
    var space_text: []const u8 = " ";
    if (fill) {
        const raw = std_arena.alloc(arena, 1) catch return error.OutOfMemory;
        raw[0] = ' ';
        var sl: []const u8 = raw[0..1];
        space_text = sl;
    }

    var total_text: u64 = 0;
    var i: usize = 0;
    var have_prev = false;
    var prev_idx: u32 = 0;
    var need_sep = false;
    var pending_pb = false;
    var pending_pb_idx: u32 = 0;
    while (i < doc.blocks.len) {
        if (i >= MAX_BLOCKS) return error.TooManyBlocks;
        const spans = doc.blocks[i].spans;
        var si: usize = 0;
        while (si < spans.len) : (si += 1) {
            total_text += @intCast(u64, spans[si].text.len);
            if (total_text > @intCast(u64, MAX_TEXT_BYTES)) return error.TextTooLong;
        }
        const kind = doc.blocks[i].kind;
        if (kind == .pagebreak) {
            if (have_prev and !pending_pb) {
                pending_pb = true;
                pending_pb_idx = @intCast(u32, i);
            }
            i += 1;
            continue;
        }
        if (pending_pb) {
            emStartLine(&em, pending_pb_idx, FLAG_FIRST | FLAG_PAGEBREAK);
            try emFinishLine(&em);
            pending_pb = false;
            need_sep = false;
        }
        if (need_sep) {
            emStartLine(&em, prev_idx, FLAG_SYNTHETIC);
            try emFinishLine(&em);
        }
        const b = doc.blocks[i];
        const bidx: u32 = @intCast(u32, i);
        if (kind == .pre) {
            try emitBlockPre(&em, b, bidx, doc.links, arena, fill);
        } else if (kind == .rule) {
            try emitBlockRule(&em, bidx, width, arena, fill);
        } else if (kind == .image) {
            try emitBlockImage(&em, b, bidx, arena, fill);
        } else if (kind == .pagebreak) {
            // handled above
        } else {
            try emitBlockNormal(&em, b, bidx, doc.links, width, arena, fill, space_text);
        }
        prev_idx = bidx;
        have_prev = true;
        need_sep = true;
        i += 1;
    }
    line_count_out.* = em.line_count;
    run_count_out.* = em.run_count;
}

pub fn layout(doc: Doc, width: u16, arena: *std_arena.Arena) FlowError![]Line {

    var empty_lines: [0]Line = undefined;
    var empty_runs: [0]Run = undefined;
    var lc: u32 = 0;
    var rc: u32 = 0;
    try emitLayout(doc, width, arena, false, empty_lines[0..], empty_runs[0..], &lc, &rc);


    try alignArena(arena, 4);
    const lraw = std_arena.alloc(arena, @intCast(usize, lc) * @sizeOf(Line)) catch return error.OutOfMemory;
    var lines: []Line = @ptrCast([*]Line, lraw)[0..@intCast(usize, lc)];

    try alignArena(arena, 4);
    const rraw = std_arena.alloc(arena, @intCast(usize, rc) * @sizeOf(Run)) catch return error.OutOfMemory;
    var runs: []Run = @ptrCast([*]Run, rraw)[0..@intCast(usize, rc)];

    var lc2: u32 = 0;
    var rc2: u32 = 0;
    try emitLayout(doc, width, arena, true, lines, runs, &lc2, &rc2);
    if (lc2 != lc or rc2 != rc) {
        @panic("std_flow: layout count mismatch");
    }
    return lines;
}

fn lineCodepointLen(line: Line) u32 {
    var total: u32 = 0;
    var i: usize = 0;
    while (i < line.runs.len) : (i += 1) {
        total += countCodepoints(line.runs[i].text);
    }
    return total;
}

fn sameBlockContinuation(lines: []const Line, idx: usize) bool {
    if (idx + 1 >= lines.len) return false;
    const cur = lines[idx];
    const nxt = lines[idx + 1];
    if ((nxt.flags & (FLAG_SYNTHETIC | FLAG_PAGEBREAK)) != 0) return false;
    if ((nxt.flags & FLAG_FIRST) != 0) return false;
    if (nxt.block != cur.block) return false;
    return true;
}

fn lineOwnedLen(lines: []const Line, idx: usize) u32 {
    const line = lines[idx];
    if ((line.flags & (FLAG_SYNTHETIC | FLAG_PAGEBREAK)) != 0) return 0;
    const len = lineCodepointLen(line);
    if (!sameBlockContinuation(lines, idx)) {
        return len + 1;
    }
    if ((line.flags & FLAG_PRE) != 0) {
        return len + 1;
    }
    if ((line.flags & FLAG_LOGICAL_WRAP_SPACE) != 0) {
        return len + 1;
    }
    return len;
}

fn addSatU32(a: u32, b: u32) u32 {
    const maxu: u32 = 0xFFFFFFFF;
    if (a > maxu - b) return maxu;
    return a + b;
}

pub fn lineOffset(lines: []const Line, line_index: u32) u32 {
    var total: u32 = 0;
    var i: usize = 0;
    var limit: usize = @intCast(usize, line_index);
    if (limit > lines.len) limit = lines.len;
    while (i < limit) : (i += 1) {
        total = addSatU32(total, lineOwnedLen(lines, i));
    }
    return total;
}

pub fn offsetLine(lines: []const Line, char_offset: u32) u32 {
    if (lines.len == 0) return 0;
    var total64: u64 = 0;
    var i: usize = 0;
    while (i < lines.len) : (i += 1) {
        total64 += @intCast(u64, lineOwnedLen(lines, i));
    }
    var last_content: u32 = 0;
    var found_last = false;
    var j: usize = lines.len;
    while (j > 0) {
        j -= 1;
        const f = lines[j].flags;
        if ((f & (FLAG_SYNTHETIC | FLAG_PAGEBREAK)) == 0) {
            last_content = @intCast(u32, j);
            found_last = true;
            break;
        }
    }
    if (!found_last) last_content = 0;
    const cu: u64 = @intCast(u64, char_offset);
    if (cu >= total64) return last_content;
    var off: u64 = 0;
    i = 0;
    while (i < lines.len) : (i += 1) {
        const f = lines[i].flags;
        if ((f & (FLAG_SYNTHETIC | FLAG_PAGEBREAK)) != 0) continue;
        const l: u64 = @intCast(u64, lineOwnedLen(lines, i));
        if (l > 0 and cu >= off and cu < off + l) {
            return @intCast(u32, i);
        }
        off += l;
    }
    return last_content;
}

fn paginationPass(
    lines: []const Line,
    rows_in: u16,
    pages: []PageRange,
    fill: bool,
) FlowError!u32 {
    const n: usize = lines.len;
    if (n == 0) {
        if (fill) {
            pages[0] = PageRange{ .start_line = 0, .end_line = 0, .start_offset = 0, .end_offset = 0 };
        }
        return 1;
    }
    var rows: u32 = @intCast(u32, rows_in);
    if (rows == 0) rows = 1;
    var page_count: u32 = 0;
    var i: usize = 0;
    var page_start: usize = 0;
    var page_rows: u32 = 0;

    while (i < n) {
        if ((lines[i].flags & FLAG_PAGEBREAK) != 0) {
            if (page_rows == 0) {
                i += 1;
                continue;
            }
            if (fill) {
                pages[@intCast(usize, page_count)] = PageRange{
                    .start_line = @intCast(u32, page_start),
                    .end_line = @intCast(u32, i),
                    .start_offset = 0,
                    .end_offset = 0,
                };
            }
            page_count += 1;
            i += 1;
            while (i < n and (lines[i].flags & FLAG_PAGEBREAK) != 0) : (i += 1) {}
            page_start = i;
            page_rows = 0;
            continue;
        }

        const level = lines[i].flags & FLAG_HEADING_MASK;
        if (level != 0) {
            var g_end = i + 1;
            while (g_end < n) {
                if ((lines[g_end].flags & (FLAG_SYNTHETIC | FLAG_PAGEBREAK)) != 0) break;
                if ((lines[g_end].flags & FLAG_HEADING_MASK) == 0) break;
                if (lines[g_end].block != lines[i].block) break;
                g_end += 1;
            }
            const group_rows: u32 = @intCast(u32, g_end - i);
            var next_idx = g_end;
            while (next_idx < n) {
                if ((lines[next_idx].flags & FLAG_PAGEBREAK) != 0) {
                    next_idx = n;
                    break;
                }
                if ((lines[next_idx].flags & FLAG_SYNTHETIC) != 0) {
                    next_idx += 1;
                    continue;
                }
                break;
            }
            var body_idx = n;
            var scan = g_end;
            while (scan < n) {
                if ((lines[scan].flags & FLAG_PAGEBREAK) != 0) {
                    body_idx = n;
                    break;
                }
                if ((lines[scan].flags & FLAG_SYNTHETIC) != 0) {
                    scan += 1;
                    continue;
                }
                if ((lines[scan].flags & FLAG_HEADING_MASK) != 0) {
                    scan += 1;
                    continue;
                }
                body_idx = scan;
                break;
            }
            var required_rows: u32 = 0;
            if (body_idx < n) {
                required_rows = @intCast(u32, body_idx - i + 1);
            } else if (next_idx < n) {
                required_rows = @intCast(u32, next_idx - i + 1);
            }
            if (page_rows > 0 and page_rows + group_rows > rows) {
                if (fill) {
                    pages[@intCast(usize, page_count)] = PageRange{
                        .start_line = @intCast(u32, page_start),
                        .end_line = @intCast(u32, i),
                        .start_offset = 0,
                        .end_offset = 0,
                    };
                }
                page_count += 1;
                page_start = i;
                page_rows = 0;
                continue;
            }
            if (required_rows > 0) {
                if (page_rows + required_rows > rows) {
                    if (page_rows > 0) {
                        if (fill) {
                            pages[@intCast(usize, page_count)] = PageRange{
                                .start_line = @intCast(u32, page_start),
                                .end_line = @intCast(u32, i),
                                .start_offset = 0,
                                .end_offset = 0,
                            };
                        }
                        page_count += 1;
                        page_start = i;
                        page_rows = 0;
                        continue;
                    }
                }
            }
            if (group_rows > rows) {
                if (page_rows >= rows) {
                    if (fill) {
                        pages[@intCast(usize, page_count)] = PageRange{
                            .start_line = @intCast(u32, page_start),
                            .end_line = @intCast(u32, i),
                            .start_offset = 0,
                            .end_offset = 0,
                        };
                    }
                    page_count += 1;
                    page_start = i;
                    page_rows = 0;
                    continue;
                }
                page_rows += 1;
                i += 1;
                continue;
            }
            if (page_rows + group_rows > rows and page_rows > 0) {
                if (fill) {
                    pages[@intCast(usize, page_count)] = PageRange{
                        .start_line = @intCast(u32, page_start),
                        .end_line = @intCast(u32, i),
                        .start_offset = 0,
                        .end_offset = 0,
                    };
                }
                page_count += 1;
                page_start = i;
                page_rows = 0;
                continue;
            }
            page_rows += group_rows;
            i = g_end;
            continue;
        }

        if (page_rows >= rows) {
            if (fill) {
                pages[@intCast(usize, page_count)] = PageRange{
                    .start_line = @intCast(u32, page_start),
                    .end_line = @intCast(u32, i),
                    .start_offset = 0,
                    .end_offset = 0,
                };
            }
            page_count += 1;
            page_start = i;
            page_rows = 0;
            continue;
        }
        page_rows += 1;
        i += 1;
    }

    if (page_start < n and page_rows > 0) {
        if (fill) {
            pages[@intCast(usize, page_count)] = PageRange{
                .start_line = @intCast(u32, page_start),
                .end_line = @intCast(u32, n),
                .start_offset = 0,
                .end_offset = 0,
            };
        }
        page_count += 1;
    }
    if (page_count == 0) {
        if (fill) {
            pages[0] = PageRange{ .start_line = 0, .end_line = 0, .start_offset = 0, .end_offset = 0 };
        }
        return 1;
    }
    return page_count;
}

fn fillPageOffsets(lines: []const Line, pages: []PageRange) void {
    var line_i: usize = 0;
    var off: u32 = 0;
    var p: usize = 0;
    while (p < pages.len) : (p += 1) {
        const start_l: usize = @intCast(usize, pages[p].start_line);
        const end_l: usize = @intCast(usize, pages[p].end_line);
        while (line_i < start_l and line_i < lines.len) : (line_i += 1) {
            off = addSatU32(off, lineOwnedLen(lines, line_i));
        }
        var have_first = false;
        var start_off = off;
        var end_off = off;
        while (line_i < end_l and line_i < lines.len) {
            const f = lines[line_i].flags;
            if ((f & (FLAG_SYNTHETIC | FLAG_PAGEBREAK)) == 0) {
                if (!have_first) {
                    start_off = off;
                    have_first = true;
                }
                off = addSatU32(off, lineOwnedLen(lines, line_i));
                end_off = off;
            } else {
                off = addSatU32(off, lineOwnedLen(lines, line_i));
            }
            line_i += 1;
        }
        pages[p].start_offset = start_off;
        pages[p].end_offset = end_off;
    }
}

pub fn paginate(lines: []const Line, rows: u16, arena: *std_arena.Arena) FlowError![]PageRange {
    if (lines.len > MAX_LINES) return error.TooManyLines;
    var empty_pages: [0]PageRange = undefined;
    const count = try paginationPass(lines, rows, empty_pages[0..], false);
    try alignArena(arena, 4);
    const praw = std_arena.alloc(arena, @intCast(usize, count) * @sizeOf(PageRange)) catch return error.OutOfMemory;
    var pages: []PageRange = @ptrCast([*]PageRange, praw)[0..@intCast(usize, count)];
    const count2 = try paginationPass(lines, rows, pages, true);
    if (count2 != count) {
        @panic("std_flow: pagination count mismatch");
    }
    fillPageOffsets(lines, pages);
    return pages;
}
