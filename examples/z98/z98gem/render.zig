// render.zig — z98gem production Gemini response rendering module.
//
// Owns Line/Link types, the rendered document buffer, wrapped line table, link
// resolution, display folding, and theme token mapping. Shared by production
// main.zig and tests/gem_replay.zig. No test replay, flags, or I/O.

const std = @import("std");
const gemini = @import("std_gemini.zig");
const text_fold = @import("../common/text_fold.zig");
const parse = @import("std_parse.zig");
const std_ui = @import("std_ui.zig");

pub const URL_MAX: usize = 1024;
pub const RENDER_MAX: usize = 65536;
pub const LINES_MAX: usize = 2048;
pub const RAW_LINES_MAX: usize = 512;
pub const WRAP_COLS: usize = 80;
pub const LINKS_MAX: usize = 256;

pub const UrlSlot = struct {
    len: u16,
    buf: [URL_MAX]u8,
};

pub fn slotSlice(s: *const UrlSlot) []const u8 {
    return s.buf[0..s.len];
}

pub fn slotSet(s: *UrlSlot, text: []const u8) void {
    var n = text.len;
    if (n > URL_MAX) n = URL_MAX;
    var i: usize = 0;
    while (i < n) : (i += 1) s.buf[i] = text[i];
    s.len = @intCast(u16, n);
}

pub const Line = struct {
    off: u32,
    len: u32,
    kind: gemini.GeminiLineKind,
    link_idx: u16,
};

pub const Link = struct {
    slot: UrlSlot,
};

pub var g_render: [RENDER_MAX]u8 = undefined;
pub var g_render_len: usize = 0;
pub var g_lines: [LINES_MAX]Line = undefined;
pub var g_line_count: usize = 0;
pub var g_links: [LINKS_MAX]Link = undefined;
pub var g_link_count: usize = 0;
pub var g_page_title_buf: [128]u8 = undefined;
pub var g_page_title_len: usize = 0;
var g_fold: text_fold.Session = undefined;

fn eq(a: []const u8, b: []const u8) bool {
    return std.str.eql(a, b);
}

fn copyInto(dst: []u8, src: []const u8) usize {
    var n = src.len;
    if (n > dst.len) n = dst.len;
    var i: usize = 0;
    while (i < n) : (i += 1) dst[i] = src[i];
    return n;
}

pub fn init() void {
    g_fold = text_fold.initSession();
}

pub fn resetResult() void {
    g_render_len = 0;
    g_line_count = 0;
    g_link_count = 0;
}

pub fn resetDoc() void {
    g_render_len = 0;
    g_line_count = 0;
    g_link_count = 0;
    g_page_title_len = 0;
}

pub fn pageTitle() []const u8 {
    return g_page_title_buf[0..g_page_title_len];
}

fn renderAppendRaw(text: []const u8) bool {
    if (g_render_len + text.len > g_render.len) return false;
    var i: usize = 0;
    while (i < text.len) : (i += 1) g_render[g_render_len + i] = text[i];
    g_render_len += text.len;
    return true;
}

fn addLine(kind: gemini.GeminiLineKind, off: usize, len: usize, link_idx: u16) bool {
    if (g_line_count >= LINES_MAX) return false;
    g_lines[g_line_count] = Line{
        .off = @intCast(u32, off),
        .len = @intCast(u32, len),
        .kind = kind,
        .link_idx = link_idx,
    };
    g_line_count += 1;
    return true;
}

fn linesPrefixEnd(src: []const u8, max_lines: usize) usize {
    var seen: usize = 0;
    var i: usize = 0;
    while (i < src.len) : (i += 1) {
        if (src[i] == '\n') {
            seen += 1;
            if (seen >= max_lines) return i + 1;
        }
    }
    return src.len;
}

pub fn renderBody(url: []const u8, body: []const u8, mime: []const u8) bool {
    g_render_len = 0;
    g_line_count = 0;
    g_link_count = 0;
    g_page_title_len = 0;
    var raw_lines: [RAW_LINES_MAX]gemini.GeminiLine = undefined;
    var n: usize = 0;
    var line_limit = false;
    if (mime.len >= 11 and eq(mime[0..11], "text/gemini")) {
        if (gemini.geminiLines(body, raw_lines[0..])) |count| {
            n = count;
        } else {
            const end = linesPrefixEnd(body, RAW_LINES_MAX);
            n = gemini.geminiLines(body[0..end], raw_lines[0..]) orelse 0;
            line_limit = true;
        }
    }
    var overflow = false;
    var i: usize = 0;
    while (i < n) : (i += 1) {
        const gl = raw_lines[i];
        const off = g_render_len;
        var link_idx: u16 = 0xFFFF;
        var prefix: [16]u8 = undefined;
        var plen: usize = 0;
        if (gl.kind == .link) {
            link_idx = @intCast(u16, g_link_count);
            if (g_link_count < LINKS_MAX) {
                var resolved: [URL_MAX]u8 = undefined;
                var target: []const u8 = gl.link;
                if (gemini.geminiResolveUri(url, gl.link, resolved[0..])) |r| {
                    target = r;
                }
                slotSet(&g_links[g_link_count].slot, target);
                g_link_count += 1;
            }
            var numbuf: [8]u8 = undefined;
            const ns = parse.utoa(numbuf[0..], @intCast(u32, g_link_count));
            plen += copyInto(prefix[plen..], "[");
            plen += copyInto(prefix[plen..], ns);
            plen += copyInto(prefix[plen..], "] ");
        } else if (gl.kind == .heading) {
            plen += copyInto(prefix[plen..], "# ");
        } else if (gl.kind == .list) {
            plen += copyInto(prefix[plen..], "* ");
        } else if (gl.kind == .quote) {
            plen += copyInto(prefix[plen..], "> ");
        } else if (gl.kind == .preformat) {
            plen += copyInto(prefix[plen..], "| ");
        }
        if (!renderAppendRaw(prefix[0..plen])) {
            overflow = true;
            break;
        }
        const folded = text_fold.displayFold(gl.text, g_render[g_render_len..], &g_fold);
        if (folded) |f| {
            g_render_len += f.len;
            if (gl.kind == .heading and g_page_title_len == 0 and f.len > 0) {
                g_page_title_len = copyInto(g_page_title_buf[0..], f);
            }
        } else {
            overflow = true;
            break;
        }
        var seg = off;
        var remaining = g_render_len - off;
        if (remaining == 0) {
            if (!addLine(gl.kind, off, 0, link_idx)) {
                overflow = true;
                break;
            }
        } else {
            while (remaining > 0) {
                const take = if (remaining > WRAP_COLS) WRAP_COLS else remaining;
                if (!addLine(gl.kind, seg, take, link_idx)) {
                    overflow = true;
                    break;
                }
                seg += take;
                remaining -= take;
            }
            if (overflow) break;
        }
    }
    return overflow or line_limit;
}

pub fn kindName(k: gemini.GeminiLineKind) []const u8 {
    if (k == .link) return "link";
    if (k == .preformat) return "preformat";
    if (k == .heading) return "heading";
    if (k == .list) return "list";
    if (k == .quote) return "quote";
    return "text";
}

pub fn itemCount(ctx: *void) u32 {
    _ = ctx;
    return @intCast(u32, g_line_count);
}

pub fn tokenFor(k: gemini.GeminiLineKind) u8 {
    if (k == .heading) return @intCast(u8, @enumToInt(std_ui.ThemeToken.accent2));
    if (k == .link) return @intCast(u8, @enumToInt(std_ui.ThemeToken.link));
    if (k == .quote) return @intCast(u8, @enumToInt(std_ui.ThemeToken.muted));
    if (k == .preformat) return @intCast(u8, @enumToInt(std_ui.ThemeToken.alt));
    if (k == .list) return @intCast(u8, @enumToInt(std_ui.ThemeToken.accent3));
    return @intCast(u8, @enumToInt(std_ui.ThemeToken.text));
}

pub fn itemRender(ctx: *void, index: u32, cells: []std_ui.Cell) u32 {
    _ = ctx;
    var j: usize = 0;
    while (j < cells.len) : (j += 1) {
        cells[j] = std_ui.Cell{
            .ch = ' ',
            .fg = @intCast(u8, @enumToInt(std_ui.ThemeToken.text)),
            .bg = @intCast(u8, @enumToInt(std_ui.ThemeToken.panel)),
            .attr = 0,
        };
    }
    if (index >= g_line_count) return @intCast(u32, cells.len);
    const ln = &g_lines[index];
    const fg = tokenFor(ln.kind);
    const bg: u8 = @intCast(u8, @enumToInt(std_ui.ThemeToken.panel));
    var i: usize = 0;
    const base: usize = @intCast(usize, ln.off);
    const limit: usize = @intCast(usize, ln.len);
    while (i < limit and i < cells.len) : (i += 1) {
        cells[i].ch = g_render[base + i];
        cells[i].fg = fg;
        cells[i].bg = bg;
    }
    return @intCast(u32, cells.len);
}
