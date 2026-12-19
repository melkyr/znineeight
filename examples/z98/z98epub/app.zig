// app.zig — z98epub library + paginated reader state machine and event dispatch.
//
// App-only module over the A5 library/book store and frozen std_ui/std_flow/
// std_html (via std_epub.parseChapterDoc). Owns library list/search/import/
// remove, reader chapter loading (one chapter at a time, <=1MiB), the
// chapter-start mapping table (global offset = chapter_start + local), one
// layout and one pagination per chapter/measure, TOC tree (EPUB3 nav / EPUB2
// NCX persisted by A5), bookmarks, goto, in-book search, internal/external
// links, placeholders, and inline error notices.

const std_arena = @import("std_arena.zig");
const std_ui = @import("std_ui.zig");
const std_ui_keys = @import("std_ui_keys.zig");
const std_flow = @import("std_flow.zig");
const std_epub = @import("std_epub.zig");
const ui_app = @import("../common/ui_app.zig");
const ui_replay = @import("../common/ui_replay.zig");
const book = @import("book.zig");
const library = @import("library.zig");
const ui = @import("ui.zig");

pub const State = ui.State;
pub const ImportStatus = ui.ImportStatus;
pub const ImportOps = ui.ImportOps;
pub const PRODUCTION_WORK_ARENA_BYTES = ui.PRODUCTION_WORK_ARENA_BYTES;

const LINE_TEXT_CAP: usize = 768;
const FRAG_CAP: usize = 128;
const SNIP_CAP: usize = 64;
const PATH_TMP_CAP: usize = 1024;

var g_empty_blocks: [0]std_flow.Block = undefined;
var g_empty_links: [0]std_flow.Link = undefined;
var g_empty_lines: [0]std_flow.Line = undefined;
var g_empty_pages: [0]std_flow.PageRange = undefined;
var g_empty_u32: [0]u32 = undefined;
var g_empty_summaries: [0]book.BookSummary = undefined;
var g_empty_totals: [0]i64 = undefined;

const ChapterBuild = struct {
    ok: bool,
    doc: std_flow.Doc,
    lines: []const std_flow.Line,
    raw: []const u8,
    err_name: []const u8,
};

fn emptyDoc() std_flow.Doc {
    return std_flow.Doc{ .blocks = g_empty_blocks[0..], .links = g_empty_links[0..] };
}

fn bookBase(s: *State) []const u8 {
    return s.base_buf[0..@intCast(usize, s.base_len)];
}

fn copyBytes(dst: []u8, src: []const u8) usize {
    return ui.copyBytes(dst, src);
}

fn appendStr(buf: []u8, at: *usize, src: []const u8) void {
    ui.appendStrTo(buf, at, src);
}

fn appendU32(buf: []u8, at: *usize, v: u32) void {
    ui.appendU32To(buf, at, v);
}

fn libraryErrorName(e: library.LibraryError) []const u8 {
    if (e == error.OutOfMemory) return "OutOfMemory";
    if (e == error.BadEpub) return "BadEpub";
    if (e == error.ReadFailed) return "ReadFailed";
    if (e == error.WriteFailed) return "WriteFailed";
    if (e == error.CrcMismatch) return "CrcMismatch";
    if (e == error.RenameFailed) return "RenameFailed";
    if (e == error.TooLarge) return "TooLarge";
    if (e == error.TooManyBooks) return "TooManyBooks";
    if (e == error.TooManyBookmarks) return "TooManyBookmarks";
    if (e == error.BadIndex) return "BadIndex";
    if (e == error.NotFound) return "NotFound";
    if (e == error.Malformed) return "Malformed";
    if (e == error.BadUtf8) return "BadUtf8";
    return "BadValue";
}

fn htmlErrorName(e: std_epub.HtmlError) []const u8 {
    if (e == error.OutOfMemory) return "OutOfMemory";
    if (e == error.Malformed) return "Malformed";
    if (e == error.TooManyBlocks) return "TooManyBlocks";
    if (e == error.TooManyInlines) return "TooManyInlines";
    if (e == error.TooManyLinks) return "TooManyLinks";
    return "TextTooLong";
}

fn flowErrorName(e: std_flow.FlowError) []const u8 {
    if (e == error.OutOfMemory) return "OutOfMemory";
    if (e == error.TooManyBlocks) return "TooManyBlocks";
    if (e == error.TooManyLines) return "TooManyLines";
    return "TextTooLong";
}

fn importErrorName(code: u8) []const u8 {
    if (code == 1) return "OutOfMemory";
    if (code == 2) return "BadEpub";
    if (code == 3) return "ReadFailed";
    if (code == 4) return "TooLarge";
    if (code == 5) return "TooManyBooks";
    if (code == 6) return "TooManyBookmarks";
    if (code == 7) return "Rejected";
    return "Failed";
}

fn clearNotice(s: *State) void {
    s.notice_len = 0;
    s.notice_is_error = false;
    s.notice_buf[0] = 0;
}

fn setNoticeText(s: *State, text: []const u8, is_error: bool) void {
    const n = copyBytes(s.notice_buf[0..], text);
    s.notice_len = @intCast(u16, n);
    s.notice_is_error = is_error;
    if (n < s.notice_buf.len) s.notice_buf[n] = 0;
}

fn setNoticeParts(s: *State, prefix: []const u8, body: []const u8, is_error: bool) void {
    var at: usize = 0;
    appendStr(s.notice_buf[0..], &at, prefix);
    appendStr(s.notice_buf[0..], &at, body);
    s.notice_len = @intCast(u16, at);
    s.notice_is_error = is_error;
    if (at < s.notice_buf.len) s.notice_buf[at] = 0;
}

fn setModalError(s: *State, widget_id: u16, text: []const u8) void {
    const n = copyBytes(s.modal_line_buf[0..], text);
    if (n < s.modal_line_buf.len) s.modal_line_buf[n] = 0;
    ui.setWidgetText(s, widget_id, s.modal_line_buf[0..n]);
    std_ui.uiSetAttention(&s.ui, widget_id, true);
    setNoticeText(s, text, true);
}

fn setModalLine(s: *State, widget_id: u16, text: []const u8) void {
    const n = copyBytes(s.modal_line_buf[0..], text);
    if (n < s.modal_line_buf.len) s.modal_line_buf[n] = 0;
    ui.setWidgetText(s, widget_id, s.modal_line_buf[0..n]);
    std_ui.uiSetAttention(&s.ui, widget_id, false);
}

fn restoreFocus(s: *State) void {
    if (s.saved_focus != 0) {
        ui.setFocusId(s, s.saved_focus);
    } else {
        if (s.view == ui.VIEW_READER) ui.setFocusId(s, ui.W_RDR_PAGER) else ui.setFocusId(s, ui.W_LIB_TABLE);
    }
    s.saved_focus = 0;
}

fn modalPrefix(s: *State) void {
    if (s.modal == ui.MODAL_NONE) s.saved_focus = s.ui.focus;
}

fn modalCloseCommon(s: *State) void {
    if (s.ui.modal_count > 0) ui.modalPop(s);
    s.modal = ui.MODAL_NONE;
    s.confirm_kind = 0;
    s.prompt_kind = 0;
    if (s.notice_is_error) clearNotice(s);
    std_ui.uiSetAttention(&s.ui, 0, false);
    restoreFocus(s);
}

fn buildChapter(s: *State, idx: u32, measure: u16) ChapterBuild {
    const raw = library.readChapter(s.arena, bookBase(s), s.book_slot, idx) catch |e| {
        return ChapterBuild{ .ok = false, .doc = emptyDoc(), .lines = g_empty_lines[0..], .raw = "", .err_name = libraryErrorName(e) };
    };
    const doc = std_epub.parseChapterDoc(s.arena, raw) catch |e| {
        return ChapterBuild{ .ok = false, .doc = emptyDoc(), .lines = g_empty_lines[0..], .raw = raw, .err_name = htmlErrorName(e) };
    };
    const lines = std_flow.layout(doc, measure, s.arena) catch |e| {
        return ChapterBuild{ .ok = false, .doc = doc, .lines = g_empty_lines[0..], .raw = raw, .err_name = flowErrorName(e) };
    };
    return ChapterBuild{ .ok = true, .doc = doc, .lines = lines, .raw = raw, .err_name = "" };
}

fn clearChapterView(s: *State) void {
    s.chapter_doc = emptyDoc();
    s.chapter_bytes = "";
    s.lines = g_empty_lines[0..];
    s.canon_lines = g_empty_lines[0..];
    s.pages = g_empty_pages[0..];
    s.page_canonical = g_empty_u32[0..];
    s.pager.doc = &s.chapter_doc;
    s.pager.lines = s.lines;
    s.pager.pages = s.pages;
    s.pager.offset = 0;
    s.pager.top_line = 0;
    s.pager.page_index = 0;
    s.pager.selected_run = std_ui.PAGER_NO_RUN;
    s.canonical_local = 0;
}

fn updateChapterLabel(s: *State) void {
    s.chapter_label_len = 0;
    s.chapter_label_buf[0] = 0;
    if (!s.book_open) return;
    var i: usize = 0;
    while (i < s.book_rec.toc.len) : (i += 1) {
        const e = &s.book_rec.toc[i];
        if (e.chapter == s.chapter_idx and e.title.len > 0) {
            const n = copyBytes(s.chapter_label_buf[0..], e.title);
            s.chapter_label_len = @intCast(u16, n);
            if (n < s.chapter_label_buf.len) s.chapter_label_buf[n] = 0;
            return;
        }
    }
    var at: usize = 0;
    appendStr(s.chapter_label_buf[0..], &at, "Chapter ");
    appendU32(s.chapter_label_buf[0..], &at, s.chapter_idx + 1);
    s.chapter_label_len = @intCast(u16, at);
    if (at < s.chapter_label_buf.len) s.chapter_label_buf[at] = 0;
}

fn cpLenAt(text: []const u8, i: usize) usize {
    if (i >= text.len) return 1;
    const b = text[i];
    if (b < 0x80) return 1;
    if (b >= 0xC2 and b <= 0xDF) {
        if (i + 1 < text.len) return 2;
        return 1;
    }
    if (b >= 0xE0 and b <= 0xEF) {
        if (i + 2 < text.len) return 3;
        return 1;
    }
    if (b >= 0xF0 and b <= 0xF4) {
        if (i + 3 < text.len) return 4;
        return 1;
    }
    return 1;
}

fn countCps(text: []const u8) u32 {
    var n: u32 = 0;
    var i: usize = 0;
    while (i < text.len) {
        i += cpLenAt(text, i);
        n += 1;
    }
    return n;
}

fn linePrefixCps(doc: std_flow.Doc, line: std_flow.Line) u32 {
    if ((line.flags & (std_flow.FLAG_SYNTHETIC | std_flow.FLAG_PAGEBREAK)) != 0) return 0;
    if (line.block >= @intCast(u32, doc.blocks.len)) return 0;
    const b = &doc.blocks[@intCast(usize, line.block)];
    if (b.kind == .rule) return 0;
    if (b.kind == .image) return @intCast(u32, b.indent) * 2;
    if (b.kind == .pre) return @intCast(u32, b.indent) * 2;
    if (b.kind == .h1 or b.kind == .h2 or b.kind == .h3 or b.kind == .h4 or b.kind == .h5 or b.kind == .h6) return 0;
    var units: u32 = @intCast(u32, b.indent);
    if (b.kind == .quote) {
        units += 1;
    } else if (b.kind == .li) {
        if ((line.flags & std_flow.FLAG_FIRST) == 0) units += 1;
    }
    return units * 2;
}

fn lineContentCps(line: std_flow.Line) u32 {
    var n: u32 = 0;
    var ri: usize = 0;
    while (ri < line.runs.len) : (ri += 1) {
        n += countCps(line.runs[ri].text);
    }
    return n;
}

fn sameBlockContinuation(lines: []const std_flow.Line, idx: usize) bool {
    if (idx + 1 >= lines.len) return false;
    const cur = lines[idx];
    const nxt = lines[idx + 1];
    if ((nxt.flags & (std_flow.FLAG_SYNTHETIC | std_flow.FLAG_PAGEBREAK)) != 0) return false;
    if ((nxt.flags & std_flow.FLAG_FIRST) != 0) return false;
    if (nxt.block != cur.block) return false;
    return true;
}

fn lineExtraCps(line: std_flow.Line, lines: []const std_flow.Line, idx: usize) u32 {
    if ((line.flags & (std_flow.FLAG_SYNTHETIC | std_flow.FLAG_PAGEBREAK)) != 0) return 0;
    if (!sameBlockContinuation(lines, idx)) return 1;
    if ((line.flags & std_flow.FLAG_PRE) != 0) return 1;
    if ((line.flags & std_flow.FLAG_LOGICAL_WRAP_SPACE) != 0) return 1;
    return 0;
}

fn isRuleLine(doc: std_flow.Doc, line: std_flow.Line) bool {
    if (line.block >= @intCast(u32, doc.blocks.len)) return false;
    return doc.blocks[@intCast(usize, line.block)].kind == .rule;
}

fn lineStableLen(doc: std_flow.Doc, lines: []const std_flow.Line, idx: usize) u32 {
    const line = lines[idx];
    if ((line.flags & (std_flow.FLAG_SYNTHETIC | std_flow.FLAG_PAGEBREAK)) != 0) return 0;
    const extra = lineExtraCps(line, lines, idx);
    if (isRuleLine(doc, line)) return extra;
    const content = lineContentCps(line);
    const prefix = linePrefixCps(doc, line);
    const core = if (content >= prefix) content - prefix else 0;
    return core + extra;
}

fn stableAtOffset(lines: []const std_flow.Line, doc: std_flow.Doc, off: u32) u32 {
    var layout_start: u32 = 0;
    var stable_base: u32 = 0;
    var idx: usize = 0;
    while (idx < lines.len) : (idx += 1) {
        const line = lines[idx];
        if ((line.flags & (std_flow.FLAG_SYNTHETIC | std_flow.FLAG_PAGEBREAK)) != 0) continue;
        const content = lineContentCps(line);
        const extra = lineExtraCps(line, lines, idx);
        const layout_len = content + extra;
        if (layout_len == 0) continue;
        const stable_len = lineStableLen(doc, lines, idx);
        if (off < layout_start + layout_len) {
            const consumed = off - layout_start;
            if (isRuleLine(doc, line)) return stable_base;
            const prefix = linePrefixCps(doc, line);
            if (consumed <= prefix) return stable_base;
            var adv = consumed - prefix;
            if (adv > stable_len) adv = stable_len;
            return stable_base + adv;
        }
        layout_start += layout_len;
        stable_base += stable_len;
    }
    return stable_base;
}

fn offsetForStable(lines: []const std_flow.Line, doc: std_flow.Doc, target: u32) u32 {
    var layout_start: u32 = 0;
    var stable_base: u32 = 0;
    var idx: usize = 0;
    while (idx < lines.len) : (idx += 1) {
        const line = lines[idx];
        if ((line.flags & (std_flow.FLAG_SYNTHETIC | std_flow.FLAG_PAGEBREAK)) != 0) continue;
        const content = lineContentCps(line);
        const extra = lineExtraCps(line, lines, idx);
        const layout_len = content + extra;
        if (layout_len == 0) continue;
        const stable_len = lineStableLen(doc, lines, idx);
        if (target < stable_base + stable_len) {
            const adv = target - stable_base;
            if (isRuleLine(doc, line)) return layout_start;
            if (adv == 0) return layout_start;
            return layout_start + linePrefixCps(doc, line) + adv;
        }
        layout_start += layout_len;
        stable_base += stable_len;
    }
    return layout_start;
}

fn clampToLines(lines: []const std_flow.Line, off: u32) u32 {
    const total = std_flow.lineOffset(lines, @intCast(u32, lines.len));
    if (off > total) return total;
    return off;
}

fn canonicalLocalFromActive(s: *State, active: u32) u32 {
    if (s.measure == ui.MAP_MEASURE or s.canon_lines.len == 0) return active;
    const stable = stableAtOffset(s.lines, s.chapter_doc, active);
    return offsetForStable(s.canon_lines, s.chapter_doc, stable);
}

fn activeLocalFromCanonical(s: *State, canon: u32) u32 {
    if (s.measure == ui.MAP_MEASURE or s.canon_lines.len == 0) return canon;
    const c = clampToLines(s.canon_lines, canon);
    const stable = stableAtOffset(s.canon_lines, s.chapter_doc, c);
    return clampToLines(s.lines, offsetForStable(s.lines, s.chapter_doc, stable));
}

fn allocAlignedBytes(arena: *std_arena.Arena, size: usize, alignment: usize) ?[*]u8 {
    const extra = alignment - 1;
    const raw = std_arena.alloc(arena, size + extra) catch return null;
    const addr = @ptrToInt(raw);
    const rem = addr % alignment;
    if (rem == 0) return raw;
    return @intToPtr([*]u8, addr + (alignment - rem));
}

fn activeStartsToStable(s: *State, pages: []const std_flow.PageRange, out: []u32) void {
    var layout_start: u32 = 0;
    var stable_base: u32 = 0;
    var idx: usize = 0;
    var i: usize = 0;
    while (i < pages.len) : (i += 1) {
        const off = pages[i].start_offset;
        while (idx < s.lines.len) {
            const line = s.lines[idx];
            if ((line.flags & (std_flow.FLAG_SYNTHETIC | std_flow.FLAG_PAGEBREAK)) != 0) {
                idx += 1;
                continue;
            }
            const content = lineContentCps(line);
            const extra = lineExtraCps(line, s.lines, idx);
            const llen = content + extra;
            if (llen == 0) {
                idx += 1;
                continue;
            }
            if (off < layout_start + llen) break;
            layout_start += llen;
            stable_base += lineStableLen(s.chapter_doc, s.lines, idx);
            idx += 1;
        }
        if (idx >= s.lines.len) {
            out[i] = stable_base;
            continue;
        }
        const line = s.lines[idx];
        if (isRuleLine(s.chapter_doc, line)) {
            out[i] = stable_base;
            continue;
        }
        const prefix = linePrefixCps(s.chapter_doc, line);
        const stable_len = lineStableLen(s.chapter_doc, s.lines, idx);
        const consumed = off - layout_start;
        if (consumed <= prefix) {
            out[i] = stable_base;
        } else {
            var adv = consumed - prefix;
            if (adv > stable_len) adv = stable_len;
            out[i] = stable_base + adv;
        }
    }
}

fn stableStartsToCanonical(s: *State, targets: []const u32, out: []u32) void {
    var layout_start: u32 = 0;
    var stable_base: u32 = 0;
    var idx: usize = 0;
    var i: usize = 0;
    while (i < targets.len) : (i += 1) {
        const target = targets[i];
        while (idx < s.canon_lines.len) {
            const line = s.canon_lines[idx];
            if ((line.flags & (std_flow.FLAG_SYNTHETIC | std_flow.FLAG_PAGEBREAK)) != 0) {
                idx += 1;
                continue;
            }
            const content = lineContentCps(line);
            const extra = lineExtraCps(line, s.canon_lines, idx);
            const llen = content + extra;
            if (llen == 0) {
                idx += 1;
                continue;
            }
            const stable_len = lineStableLen(s.chapter_doc, s.canon_lines, idx);
            if (target < stable_base + stable_len) break;
            layout_start += llen;
            stable_base += stable_len;
            idx += 1;
        }
        if (idx >= s.canon_lines.len) {
            out[i] = layout_start;
            continue;
        }
        const line = s.canon_lines[idx];
        if (isRuleLine(s.chapter_doc, line)) {
            out[i] = layout_start;
            continue;
        }
        const adv = target - stable_base;
        if (adv == 0) {
            out[i] = layout_start;
        } else {
            out[i] = layout_start + linePrefixCps(s.chapter_doc, line) + adv;
        }
    }
}

fn buildPageCanonical(s: *State, pages: []const std_flow.PageRange) bool {
    if (pages.len == 0) {
        s.page_canonical = g_empty_u32[0..];
        return true;
    }
    if (s.measure == ui.MAP_MEASURE or s.canon_lines.len == 0) {
        const raw = allocAlignedBytes(s.arena, pages.len * @sizeOf(u32), 4) orelse return false;
        const pc = @ptrCast([*]u32, raw)[0..pages.len];
        var i: usize = 0;
        while (i < pages.len) : (i += 1) pc[i] = pages[i].start_offset;
        s.page_canonical = pc;
        return true;
    }
    const raw = allocAlignedBytes(s.arena, pages.len * 2 * @sizeOf(u32), 4) orelse return false;
    const all = @ptrCast([*]u32, raw)[0 .. pages.len * 2];
    const tmp = all[0..pages.len];
    const pc = all[pages.len .. pages.len * 2];
    activeStartsToStable(s, pages, tmp);
    stableStartsToCanonical(s, tmp, pc);
    s.page_canonical = pc;
    return true;
}

fn syncPagerCanonical(s: *State) void {
    if (!s.book_open) {
        s.canonical_local = 0;
        return;
    }
    s.canonical_local = canonicalLocalFromActive(s, s.pager.offset);
}

fn layoutCanonicalLines(s: *State, doc: std_flow.Doc, fallback: []const std_flow.Line) []const std_flow.Line {
    const cl = std_flow.layout(doc, ui.MAP_MEASURE, s.arena) catch return fallback;
    return cl;
}

fn setupDisplayFromBuild(s: *State, idx: u32, b: ChapterBuild, local: i64, count_build: bool, local_is_canonical: bool) void {
    s.chapter_idx = idx;
    s.chapter_bytes = b.raw;
    if (!b.ok) {
        clearChapterView(s);
        setNoticeParts(s, "Chapter error: ", b.err_name, true);
        updateChapterLabel(s);
        return;
    }
    s.chapter_doc = b.doc;
    s.lines = b.lines;
    if (s.measure == ui.MAP_MEASURE) {
        s.canon_lines = s.lines;
    } else {
        s.canon_lines = layoutCanonicalLines(s, b.doc, s.lines);
    }
    var want_local: i64 = local;
    if (local_is_canonical) {
        var c: u32 = 0;
        if (local > 0) {
            if (local > 0xFFFFFFFF) c = 0xFFFFFFFF else c = @intCast(u32, local);
        }
        const a = activeLocalFromCanonical(s, c);
        want_local = @intCast(i64, a);
    }
    const pages = std_flow.paginate(b.lines, s.pager_rows, s.arena) catch |e| {
        clearChapterView(s);
        setNoticeParts(s, "Chapter error: ", flowErrorName(e), true);
        updateChapterLabel(s);
        return;
    };
    s.pages = pages;
    if (!buildPageCanonical(s, s.pages)) {
        clearChapterView(s);
        setNoticeText(s, "Chapter error: OutOfMemory", true);
        updateChapterLabel(s);
        return;
    }
    if (count_build) {
        s.layout_builds += 1;
        s.paginate_builds += 1;
        s.chapter_builds += 1;
    }
    s.pager.doc = &s.chapter_doc;
    s.pager.lines = s.lines;
    s.pager.pages = s.pages;
    s.pager.mode = std_ui.PAGER_PAGE;
    s.pager.rows = s.pager_rows;
    s.pager.measure = s.measure;
    const total_off: i64 = @intCast(i64, std_flow.lineOffset(s.lines, @intCast(u32, s.lines.len)));
    var off = want_local;
    if (off < 0) off = 0;
    if (off > total_off) off = total_off;
    s.pager.offset = @intCast(u32, off);
    s.pager.page_index = 0;
    s.pager.top_line = 0;
    s.pager.selected_run = std_ui.PAGER_NO_RUN;
    std_ui.pagerRestore(&s.pager);
    syncPagerCanonical(s);
    updateChapterLabel(s);
}

fn openBook(s: *State, slot: u32) bool {
    ui.resetTransient(s);
    std_arena.reset(&s.meta);
    s.book_open = false;
    const rec = library.open(&s.meta, bookBase(s), slot) catch |e| {
        setNoticeParts(s, "Library error: ", libraryErrorName(e), true);
        return false;
    };
    s.book_rec = rec;
    s.book_slot = slot;
    s.chapter_count = rec.chapter_count;
    s.chapter_idx = 0;
    clearChapterView(s);
    updateChapterLabel(s);
    s.map_count = 0;
    s.map_total = 0;
    s.map_measure = ui.MAP_MEASURE;
    s.measure = ui.MEASURE_DEFAULT;
    s.pager.rows = s.pager_rows;
    s.pager.measure = s.measure;
    var mi: usize = 0;
    while (mi < ui.MAX_CHAPTERS) : (mi += 1) {
        s.chapter_starts[mi] = 0;
        s.chapter_lens[mi] = 0;
        s.chapter_valid[mi] = 0;
    }
    clearNotice(s);
    s.book_open = true;
    if (s.chapter_count == 0) {
        clearChapterView(s);
        setNoticeText(s, "Chapter error: NotFound", true);
        updateChapterLabel(s);
        return true;
    }
    const progress = rec.progress;
    if (progress <= 0) {
        ui.resetTransient(s);
        const b0 = buildChapter(s, 0, s.measure);
        var len0: i64 = 0;
        if (b0.ok) len0 = @intCast(i64, std_flow.lineOffset(b0.lines, @intCast(u32, b0.lines.len)));
        s.chapter_starts[0] = 0;
        s.chapter_lens[0] = @intCast(u32, len0);
        s.chapter_valid[0] = 1;
        s.map_count = 1;
        s.map_total = len0;
        setupDisplayFromBuild(s, 0, b0, 0, true, true);
    } else {
        var cur: i64 = 0;
        var ch: u32 = 0;
        var done = false;
        while (ch < s.chapter_count and ch < ui.MAX_CHAPTERS) : (ch += 1) {
            ui.resetTransient(s);
            const b = buildChapter(s, ch, ui.MAP_MEASURE);
            var len: i64 = 0;
            if (b.ok) len = @intCast(i64, std_flow.lineOffset(b.lines, @intCast(u32, b.lines.len)));
            if (progress < cur + len or ch + 1 >= s.chapter_count) {
                var local = progress - cur;
                if (local < 0) local = 0;
                if (len > 0 and local >= len) local = len - 1;
                s.chapter_starts[ch] = cur;
                s.chapter_lens[ch] = @intCast(u32, len);
                s.chapter_valid[ch] = 1;
                s.map_count = ch + 1;
                s.map_total = cur + len;
                setupDisplayFromBuild(s, ch, b, local, true, true);
                done = true;
                break;
            }
            s.chapter_starts[ch] = cur;
            s.chapter_lens[ch] = @intCast(u32, len);
            s.chapter_valid[ch] = 1;
            s.map_count = ch + 1;
            s.map_total = cur + len;
            cur += len;
        }
        if (!done) {
            ui.resetTransient(s);
            const b0 = buildChapter(s, 0, s.measure);
            var len0: i64 = 0;
            if (b0.ok) len0 = @intCast(i64, std_flow.lineOffset(b0.lines, @intCast(u32, b0.lines.len)));
            s.chapter_starts[0] = 0;
            s.chapter_lens[0] = @intCast(u32, len0);
            s.chapter_valid[0] = 1;
            s.map_count = 1;
            s.map_total = len0;
            setupDisplayFromBuild(s, 0, b0, 0, true, true);
        }
    }
    if (s.map_count < s.chapter_count) {
        const mark = s.arena.used;
        var ch2: u32 = s.map_count;
        while (ch2 < s.chapter_count and ch2 < ui.MAX_CHAPTERS) : (ch2 += 1) {
            s.arena.used = mark;
            const b = buildChapter(s, ch2, ui.MAP_MEASURE);
            var len: i64 = 0;
            if (b.ok) len = @intCast(i64, std_flow.lineOffset(b.lines, @intCast(u32, b.lines.len)));
            s.arena.used = mark;
            s.chapter_starts[ch2] = s.map_total;
            s.chapter_lens[ch2] = @intCast(u32, len);
            s.chapter_valid[ch2] = 1;
            s.map_total += len;
            s.map_count += 1;
        }
        s.arena.used = mark;
    }
    return true;
}

fn loadChapterAt(s: *State, idx: u32, local: i64) void {
    if (!s.book_open or idx >= s.chapter_count) {
        setNoticeText(s, "Chapter error: NotFound", true);
        return;
    }
    clearNotice(s);
    ui.resetTransient(s);
    const b = buildChapter(s, idx, s.measure);
    setupDisplayFromBuild(s, idx, b, local, true, false);
}

fn loadChapterCanonical(s: *State, idx: u32, canonical_local: i64) void {
    if (!s.book_open or idx >= s.chapter_count) {
        setNoticeText(s, "Chapter error: NotFound", true);
        return;
    }
    clearNotice(s);
    ui.resetTransient(s);
    const b = buildChapter(s, idx, s.measure);
    setupDisplayFromBuild(s, idx, b, canonical_local, true, true);
}

fn locateGlobal(s: *State, global_in: i64, out_ch: *u32, out_local: *i64) void {
    out_ch.* = 0;
    out_local.* = 0;
    if (!s.book_open or s.map_count == 0) return;
    var global = global_in;
    if (global <= 0) {
        out_ch.* = 0;
        out_local.* = 0;
        return;
    }
    if (global >= s.map_total) {
        var last = s.map_count - 1;
        if (last >= s.chapter_count) last = s.chapter_count - 1;
        out_ch.* = last;
        out_local.* = @intCast(i64, s.chapter_lens[last]);
        return;
    }
    var ch: u32 = 0;
    while (ch < s.map_count) : (ch += 1) {
        const start = s.chapter_starts[ch];
        const len: i64 = @intCast(i64, s.chapter_lens[ch]);
        if (global < start + len or ch + 1 == s.map_count) {
            out_ch.* = ch;
            var local = global - start;
            if (local < 0) local = 0;
            out_local.* = local;
            return;
        }
    }
}

pub fn currentGlobalOffset(s: *State) i64 {
    if (!s.book_open) return 0;
    var start: i64 = 0;
    if (s.chapter_idx < s.map_count) start = s.chapter_starts[s.chapter_idx];
    return start + @intCast(i64, s.canonical_local);
}


fn flushProgress(s: *State) bool {
    if (!s.book_open) return true;
    const global = currentGlobalOffset(s);
    std_arena.reset(&s.io);
    library.updateProgress(&s.io, bookBase(s), s.book_slot, global) catch |e| {
        setNoticeParts(s, "Progress save failed: ", libraryErrorName(e), true);
        return false;
    };
    s.book_rec.progress = global;
    s.progress_dirty = false;
    return true;
}

fn bookTotalOffset(s: *State, slot: u32, chapter_count: u32) i64 {
    const mark = s.arena.used;
    var total: i64 = 0;
    var ch: u32 = 0;
    while (ch < chapter_count and ch < ui.MAX_CHAPTERS) : (ch += 1) {
        s.arena.used = mark;
        const raw = library.readChapter(s.arena, bookBase(s), slot, ch) catch {
            s.arena.used = mark;
            continue;
        };
        const doc = std_epub.parseChapterDoc(s.arena, raw) catch {
            s.arena.used = mark;
            continue;
        };
        const lines = std_flow.layout(doc, ui.MAP_MEASURE, s.arena) catch {
            s.arena.used = mark;
            continue;
        };
        total += @intCast(i64, std_flow.lineOffset(lines, @intCast(u32, lines.len)));
    }
    s.arena.used = mark;
    return total;
}

fn lowerByte(c: u8) u8 {
    if (c >= 'A' and c <= 'Z') return c + 32;
    return c;
}

fn containsCI(hay: []const u8, needle: []const u8) bool {
    if (needle.len == 0) return true;
    if (needle.len > hay.len) return false;
    var i: usize = 0;
    while (i + needle.len <= hay.len) : (i += 1) {
        var k: usize = 0;
        while (k < needle.len) : (k += 1) {
            if (lowerByte(hay[i + k]) != lowerByte(needle[k])) break;
        }
        if (k == needle.len) return true;
    }
    return false;
}

fn findSubCI(hay: []const u8, needle: []const u8, from: usize) ?usize {
    if (needle.len == 0) return from;
    if (from + needle.len > hay.len) return null;
    var i = from;
    while (i + needle.len <= hay.len) : (i += 1) {
        var k: usize = 0;
        while (k < needle.len) : (k += 1) {
            if (lowerByte(hay[i + k]) != lowerByte(needle[k])) break;
        }
        if (k == needle.len) return i;
    }
    return null;
}

fn rebuildLibView(s: *State) void {
    s.lib_view_len = 0;
    const query = s.lib_search_buf[0..@intCast(usize, s.lib_search_len)];
    var i: usize = 0;
    while (i < s.lib_items.len and s.lib_view_len < ui.MAX_BOOKS) : (i += 1) {
        const it = &s.lib_items[i];
        if (s.lib_search_len != 0 and !containsCI(it.title, query) and !containsCI(it.author, query)) continue;
        s.lib_view[@intCast(usize, s.lib_view_len)] = @intCast(u16, i);
        s.lib_view_len += 1;
    }
    if (s.table.selected >= s.lib_view_len) s.table.selected = if (s.lib_view_len > 0) s.lib_view_len - 1 else 0;
    if (s.lib_view_len == 0) s.table.top_row = 0;
}

fn loadLibrary(s: *State) void {
    ui.resetTransient(s);
    s.lib_items = g_empty_summaries[0..];
    s.lib_totals = g_empty_totals[0..];
    s.lib_view_len = 0;
    s.table.selected = 0;
    s.table.top_row = 0;
    const items = library.list(s.arena, bookBase(s)) catch |e| {
        setNoticeParts(s, "Library error: ", libraryErrorName(e), true);
        return;
    };
    s.lib_items = items;
    if (items.len > 0) {
        const t_raw = std_arena.alloc(s.arena, items.len * @sizeOf(i64)) catch {
            setNoticeText(s, "Library error: OutOfMemory", true);
            s.lib_items = g_empty_summaries[0..];
            return;
        };
        const totals = @ptrCast([*]i64, t_raw)[0..items.len];
        s.lib_totals = totals;
        var i: usize = 0;
        while (i < items.len) : (i += 1) {
            totals[i] = 0;
            if (items[i].progress > 0) totals[i] = bookTotalOffset(s, items[i].slot, items[i].chapter_count);
        }
    }
    rebuildLibView(s);
}

fn startLibSearch(s: *State) void {
    s.lib_search_mode = true;
    s.lib_search_len = 0;
    s.lib_search_buf[0] = 0;
    clearNotice(s);
    rebuildLibView(s);
    s.table.selected = 0;
    s.table.top_row = 0;
}

fn exitLibSearch(s: *State, clear_filter: bool) void {
    s.lib_search_mode = false;
    if (clear_filter) {
        s.lib_search_len = 0;
        s.lib_search_buf[0] = 0;
    }
    rebuildLibView(s);
}

fn searchAppend(s: *State, ch: u8) void {
    if (ch < 32 or ch > 126) return;
    if (s.lib_search_len >= ui.SEARCH_CAP - 1) return;
    s.lib_search_buf[@intCast(usize, s.lib_search_len)] = ch;
    s.lib_search_len += 1;
    s.lib_search_buf[@intCast(usize, s.lib_search_len)] = 0;
    rebuildLibView(s);
    s.table.selected = 0;
    s.table.top_row = 0;
}

fn searchBackspace(s: *State) void {
    if (s.lib_search_len == 0) return;
    s.lib_search_len -= 1;
    s.lib_search_buf[@intCast(usize, s.lib_search_len)] = 0;
    rebuildLibView(s);
    s.table.selected = 0;
    s.table.top_row = 0;
}

fn ensureSelectedVisible(s: *State) void {
    const vis: u32 = 36;
    if (s.lib_view_len == 0) {
        s.table.selected = 0;
        s.table.top_row = 0;
        return;
    }
    if (s.table.selected >= s.lib_view_len) s.table.selected = s.lib_view_len - 1;
    var max_top: u32 = 0;
    if (s.lib_view_len > vis) max_top = s.lib_view_len - vis;
    if (s.table.top_row > max_top) s.table.top_row = max_top;
    if (s.table.selected < s.table.top_row) s.table.top_row = s.table.selected;
    if (s.table.selected >= s.table.top_row + vis) s.table.top_row = s.table.selected - vis + 1;
    if (s.table.top_row > max_top) s.table.top_row = max_top;
}

fn libTableNav(s: *State, code: u16) bool {
    if (s.lib_view_len == 0) return true;
    const last: i32 = @intCast(i32, s.lib_view_len - 1);
    var sel: i32 = @intCast(i32, s.table.selected);
    if (code == std_ui.KEY_UP) {
        if (sel > 0) sel -= 1;
    } else if (code == std_ui.KEY_DOWN) {
        if (sel < last) sel += 1;
    } else if (code == std_ui.KEY_HOME) {
        sel = 0;
    } else if (code == std_ui.KEY_END) {
        sel = last;
    } else if (code == std_ui_keys.KEY_PGUP) {
        sel -= 36;
        if (sel < 0) sel = 0;
    } else if (code == std_ui_keys.KEY_PGDN) {
        sel += 36;
        if (sel > last) sel = last;
    } else {
        return false;
    }
    s.table.selected = @intCast(u32, sel);
    ensureSelectedVisible(s);
    return true;
}

// --- import ---------------------------------------------------------------

fn pathTail(path: []const u8) []const u8 {
    var i = path.len;
    while (i > 0) : (i -= 1) {
        const c = path[i - 1];
        if (c == '/' or c == '\\') return path[i..];
    }
    return path;
}

fn openImportDialog(s: *State) void {
    if (s.modal != ui.MODAL_NONE or s.importing) return;
    modalPrefix(s);
    s.modal = ui.MODAL_IMPORT;
    ui.setEditText(s, ui.W_IMPORT_PATH, "");
    setModalLine(s, ui.W_IMPORT_LINE, "Path to EPUB file");
    if (!ui.modalPush(s, ui.W_IMPORT)) {
        s.modal = ui.MODAL_NONE;
        return;
    }
    ui.setFocusId(s, ui.W_IMPORT_PATH);
}

fn closeImportDialog(s: *State) void {
    modalCloseCommon(s);
}

fn resetImportStatus(s: *State) void {
    s.import_status.state = 0;
    s.import_status.done = 0;
    s.import_status.total = 0;
    s.import_status.rate_bps = 0;
    s.import_status.err_code = 0;
    s.import_status.id_len = 0;
    var i: usize = 0;
    while (i < 32) : (i += 1) s.import_status.id_buf[i] = 0;
}

fn beginImportProgress(s: *State, path: []const u8) void {
    closeImportDialog(s);
    clearNotice(s);
    s.lib_items = g_empty_summaries[0..];
    s.lib_totals = g_empty_totals[0..];
    s.lib_view_len = 0;
    s.table.selected = 0;
    s.table.top_row = 0;
    s.importing = true;
    resetImportStatus(s);
    s.import_status.state = 1;
    var at: usize = 0;
    appendStr(s.progress_label_buf[0..], &at, "Importing ");
    appendStr(s.progress_label_buf[0..], &at, pathTail(path));
    if (at < s.progress_label_buf.len) s.progress_label_buf[at] = 0;
    s.progress_model.mode = std_ui.PROGRESS_INDETERMINATE;
    s.progress_model.label = s.progress_label_buf[0..at];
    s.progress_model.value = 0;
    s.progress_model.total = 0;
    s.progress_model.rate_bps = 0;
    setModalLine(s, ui.W_IMPPROG_LINE, "Reading archive...");
    s.modal = ui.MODAL_IMPPROG;
    if (!ui.modalPush(s, ui.W_IMPPROG)) {
        s.importing = false;
        s.modal = ui.MODAL_NONE;
        restoreFocus(s);
        return;
    }
    ui.setFocusId(s, ui.W_IMPPROG_CANCEL);
}

fn submitImport(s: *State) void {
    var pbuf: [ui.PATH_CAP]u8 = undefined;
    const n = ui.extractEditText(s, ui.W_IMPORT_PATH, pbuf[0..]);
    if (n == 0) {
        setModalError(s, ui.W_IMPORT_LINE, "Import failed: Empty path");
        return;
    }
    if (!s.import_ops.start_fn(s.import_ops.ctx, pbuf[0..n])) {
        setModalError(s, ui.W_IMPORT_LINE, "Import failed: cannot start");
        return;
    }
    beginImportProgress(s, pbuf[0..n]);
}

fn buildProgressLabel(s: *State) void {
    var at: usize = 0;
    appendStr(s.progress_label_buf[0..], &at, "Importing ");
    if (s.import_status.total > 0) {
        appendStr(s.progress_label_buf[0..], &at, "byte ");
        appendU32(s.progress_label_buf[0..], &at, s.import_status.done);
        appendStr(s.progress_label_buf[0..], &at, "/");
        appendU32(s.progress_label_buf[0..], &at, s.import_status.total);
    } else {
        appendStr(s.progress_label_buf[0..], &at, "archive");
    }
    if (at < s.progress_label_buf.len) s.progress_label_buf[at] = 0;
    s.progress_model.mode = if (s.import_status.total > 0) std_ui.PROGRESS_DETERMINATE else std_ui.PROGRESS_INDETERMINATE;
    s.progress_model.value = s.import_status.done;
    s.progress_model.total = s.import_status.total;
    s.progress_model.rate_bps = s.import_status.rate_bps;
    s.progress_model.label = s.progress_label_buf[0..at];
}

fn finishImportSuccess(s: *State) void {
    var idbuf: [40]u8 = undefined;
    var at: usize = 0;
    var i: usize = 0;
    while (i < @intCast(usize, s.import_status.id_len) and i < s.import_status.id_buf.len) : (i += 1) {
        if (at < idbuf.len) {
            idbuf[at] = s.import_status.id_buf[i];
            at += 1;
        }
    }
    if (s.ui.modal_count > 0) ui.modalPop(s);
    s.importing = false;
    s.modal = ui.MODAL_NONE;
    ui.setupWork(s);
    clearNotice(s);
    loadLibrary(s);
    if (at > 0) setNoticeParts(s, "Imported ", idbuf[0..at], false) else setNoticeText(s, "Import complete.", false);
    s.saved_focus = 0;
    ui.setFocusId(s, ui.W_LIB_TABLE);
}

fn finishImportCancel(s: *State) void {
    if (s.ui.modal_count > 0) ui.modalPop(s);
    s.importing = false;
    s.modal = ui.MODAL_NONE;
    ui.setupWork(s);
    clearNotice(s);
    loadLibrary(s);
    setNoticeText(s, "Import cancelled.", false);
    s.saved_focus = 0;
    ui.setFocusId(s, ui.W_LIB_TABLE);
}

fn finishImportError(s: *State) void {
    const code = s.import_status.err_code;
    if (s.ui.modal_count > 0) ui.modalPop(s);
    s.importing = false;
    s.modal = ui.MODAL_NONE;
    ui.setupWork(s);
    clearNotice(s);
    loadLibrary(s);
    setNoticeParts(s, "Import failed: ", importErrorName(code), true);
    s.saved_focus = 0;
    ui.setFocusId(s, ui.W_LIB_TABLE);
}

fn pollImport(s: *State) void {
    if (!s.importing) return;
    var st: ImportStatus = s.import_status;
    st.state = 1;
    st.err_code = 0;
    st.id_len = 0;
    s.import_ops.poll_fn(s.import_ops.ctx, &st);
    s.import_status = st;
    if (st.state == 2) {
        finishImportSuccess(s);
        return;
    }
    if (st.state == 3) {
        finishImportCancel(s);
        return;
    }
    if (st.state == 4) {
        finishImportError(s);
        return;
    }
    buildProgressLabel(s);
    if (st.total == 0) {
        setModalLine(s, ui.W_IMPPROG_LINE, "Reading archive...");
    } else if (st.done < st.total) {
        setModalLine(s, ui.W_IMPPROG_LINE, "Importing archive...");
    } else {
        setModalLine(s, ui.W_IMPPROG_LINE, "Writing library...");
    }
}

fn cancelImport(s: *State) void {
    if (!s.importing) return;
    s.import_ops.cancel_fn(s.import_ops.ctx);
    finishImportCancel(s);
}

fn cancelImportCb(ctx: *void) void {
    const s: *State = @ptrCast(*State, ctx);
    cancelImport(s);
}

// --- remove ---------------------------------------------------------------

fn confirmAction(ctx: *void) void {
    const s: *State = @ptrCast(*State, ctx);
    const kind = s.confirm_kind;
    s.modal = ui.MODAL_NONE;
    s.confirm_kind = 0;
    if (kind == ui.CONFIRM_REMOVE) {
        const slot = s.pending_slot;
        s.pending_slot = 0;
        std_arena.reset(&s.io);
        library.remove(&s.io, bookBase(s), slot) catch |e| {
            setNoticeParts(s, "Remove failed: ", libraryErrorName(e), true);
            restoreFocus(s);
            return;
        };
        clearNotice(s);
        loadLibrary(s);
    }
    restoreFocus(s);
}

fn openRemoveConfirm(s: *State, now: u32) void {
    if (s.modal != ui.MODAL_NONE) return;
    if (s.lib_view_len == 0) {
        setNoticeText(s, "No book selected to remove.", true);
        return;
    }
    const vi: usize = @intCast(usize, s.table.selected);
    if (vi >= s.lib_view_len) return;
    const gi: usize = @intCast(usize, s.lib_view[vi]);
    if (gi >= s.lib_items.len) return;
    const item = &s.lib_items[gi];
    s.pending_slot = item.slot;
    modalPrefix(s);
    s.confirm_kind = ui.CONFIRM_REMOVE;
    ui.setWidgetText(s, ui.W_CONFIRM_TITLE, "Remove book");
    ui.setWidgetText(s, ui.W_CONFIRM_OK, "Remove");
    ui.setWidgetText(s, ui.W_CONFIRM_CANCEL, "Cancel");
    s.modal = ui.MODAL_CONFIRM;
    if (!ui_app.confirmOpen(&s.ui, &s.confirm, ui.W_CONFIRM_MSG, ui.W_CONFIRM_OK, ui.W_CONFIRM_CANCEL, 1, now)) {
        s.modal = ui.MODAL_NONE;
        s.confirm_kind = 0;
        return;
    }
    var mbuf: [ui_app.CONFIRM_TEXT_MAX]u8 = undefined;
    var at: usize = 0;
    appendStr(mbuf[0..], &at, "Remove 1 book \"");
    appendStr(mbuf[0..], &at, item.title);
    appendStr(mbuf[0..], &at, "\"? This action is irreversible.");
    const n = copyBytes(s.confirm_msg_buf[0..], mbuf[0..at]);
    if (n < s.confirm_msg_buf.len) s.confirm_msg_buf[n] = 0;
    var k: usize = 0;
    while (k < n and k < s.confirm.text.len) : (k += 1) s.confirm.text[k] = s.confirm_msg_buf[k];
    s.confirm.text_len = n;
    ui.setWidgetText(s, ui.W_CONFIRM_MSG, s.confirm_msg_buf[0..n]);
    std_ui.uiSetAttention(&s.ui, ui.W_CONFIRM_MSG, true);
}

fn closeConfirmCancel(s: *State) void {
    if (ui_app.confirmCancel(&s.ui, &s.confirm, s.now_ms)) {
        s.modal = ui.MODAL_NONE;
        s.confirm_kind = 0;
        s.pending_slot = 0;
        restoreFocus(s);
    }
}

// APP_PART2
// --- toc ------------------------------------------------------------------

fn openToc(s: *State) void {
    if (!s.book_open or s.modal != ui.MODAL_NONE) return;
    var i: usize = 0;
    while (i < ui.MAX_TOC / 8) : (i += 1) s.toc_collapsed[i] = 0;
    ui.rebuildTocView(s);
    s.toc_tree.selected = 0;
    s.toc_tree.top_row = 0;
    i = 0;
    while (i < @intCast(usize, s.toc_view_len)) : (i += 1) {
        const entry_idx: usize = @intCast(usize, s.toc_view[i]);
        if (entry_idx < s.book_rec.toc.len and s.book_rec.toc[entry_idx].chapter == s.chapter_idx) {
            s.toc_tree.selected = @intCast(u32, i);
            break;
        }
    }
    modalPrefix(s);
    s.modal = ui.MODAL_TOC;
    if (!ui.modalPush(s, ui.W_TOC)) {
        s.modal = ui.MODAL_NONE;
        return;
    }
    if (s.toc_view_len == 0) setModalLine(s, ui.W_TOC_LINE, "No contents.") else setModalLine(s, ui.W_TOC_LINE, "Enter jump  Left/Right expand/collapse  Esc close");
    ui.setFocusId(s, ui.W_TOC_TREE);
}

fn closeToc(s: *State) void {
    modalCloseCommon(s);
}

// --- fragment and link resolution -----------------------------------------

fn hexVal(c: u8) ?u8 {
    if (c >= '0' and c <= '9') return c - '0';
    if (c >= 'a' and c <= 'f') return c - 'a' + 10;
    if (c >= 'A' and c <= 'F') return c - 'A' + 10;
    return null;
}

fn percentDecode(src: []const u8, out_buf: []u8) []const u8 {
    var i: usize = 0;
    var p: usize = 0;
    while (i < src.len and p < out_buf.len) {
        if (src[i] == '%' and i + 2 < src.len) {
            const hi = hexVal(src[i + 1]);
            const lo = hexVal(src[i + 2]);
            if (hi) |hv| {
                if (lo) |lv| {
                    out_buf[p] = (hv << 4) | lv;
                    p += 1;
                    i += 3;
                    continue;
                }
            }
        }
        out_buf[p] = src[i];
        p += 1;
        i += 1;
    }
    return out_buf[0..p];
}

fn eqCI(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (lowerByte(a[i]) != lowerByte(b[i])) return false;
    }
    return true;
}

fn isSpaceByte(c: u8) bool {
    return c == ' ' or c == '\t' or c == '\n' or c == '\r';
}

fn matchWordAt(raw: []const u8, pos: usize, word: []const u8) bool {
    if (pos + word.len > raw.len) return false;
    if (!eqCI(raw[pos .. pos + word.len], word)) return false;
    if (pos + word.len < raw.len) {
        const c = raw[pos + word.len];
        if (c != '=' and !isSpaceByte(c)) return false;
    }
    return true;
}

fn collectNextText(raw: []const u8, start: usize, out_buf: []u8) bool {
    var j = start;
    var guard: usize = 0;
    while (j < raw.len and guard < 4096) : (guard += 1) {
        while (j < raw.len and isSpaceByte(raw[j])) : (j += 1) {}
        if (j >= raw.len) return false;
        if (raw[j] == '<') {
            if (j + 3 < raw.len and raw[j + 1] == '!' and raw[j + 2] == '-' and raw[j + 3] == '-') {
                j += 4;
                while (j + 2 < raw.len and !(raw[j] == '-' and raw[j + 1] == '-' and raw[j + 2] == '>')) : (j += 1) {}
                if (j + 2 < raw.len) j += 3 else return false;
                continue;
            }
            while (j < raw.len and raw[j] != '>') : (j += 1) {}
            if (j < raw.len) j += 1;
            continue;
        }
        var p: usize = 0;
        var space = false;
        while (j < raw.len and raw[j] != '<') : (j += 1) {
            const c = raw[j];
            if (isSpaceByte(c)) {
                space = true;
                continue;
            }
            if (space and p > 0 and p < out_buf.len) {
                out_buf[p] = ' ';
                p += 1;
            }
            space = false;
            if (p < out_buf.len) {
                out_buf[p] = c;
                p += 1;
            }
        }
        if (p > 0) return true;
    }
    return false;
}

fn findFragmentText(raw: []const u8, frag: []const u8, out_buf: []u8, out_attr_pos: *usize) bool {
    var i: usize = 0;
    while (i < raw.len) : (i += 1) {
        const boundary = i == 0 or isSpaceByte(raw[i - 1]) or raw[i - 1] == '<';
        if (!boundary) continue;
        var is_id = false;
        var is_name = false;
        if (matchWordAt(raw, i, "id")) is_id = true;
        if (!is_id and matchWordAt(raw, i, "name")) is_name = true;
        if (!is_id and !is_name) continue;
        var p = i + (if (is_id) @as(usize, 2) else @as(usize, 4));
        while (p < raw.len and isSpaceByte(raw[p])) : (p += 1) {}
        if (p >= raw.len or raw[p] != '=') continue;
        p += 1;
        while (p < raw.len and isSpaceByte(raw[p])) : (p += 1) {}
        if (p >= raw.len) continue;
        if (raw[p] != '"' and raw[p] != '\'') continue;
        const quote = raw[p];
        p += 1;
        const vstart = p;
        while (p < raw.len and raw[p] != quote) : (p += 1) {}
        if (p >= raw.len) continue;
        const val = raw[vstart..p];
        if (!eqCI(val, frag)) continue;
        p += 1;
        while (p < raw.len and raw[p] != '>') : (p += 1) {}
        if (p >= raw.len) return false;
        p += 1;
        out_attr_pos.* = i;
        var z: usize = 0;
        while (z < out_buf.len) : (z += 1) out_buf[z] = 0;
        if (!collectNextText(raw, p, out_buf)) out_buf[0] = 0;
        return true;
    }
    return false;
}

fn utf8EncodeCp(cp: u32, out_buf: []u8) usize {
    if (cp < 0x80) {
        if (out_buf.len < 1) return 0;
        out_buf[0] = @intCast(u8, cp);
        return 1;
    }
    if (cp < 0x800) {
        if (out_buf.len < 2) return 0;
        out_buf[0] = @intCast(u8, 0xC0 | (cp >> 6));
        out_buf[1] = @intCast(u8, 0x80 | (cp & 0x3F));
        return 2;
    }
    if (cp < 0x10000) {
        if (out_buf.len < 3) return 0;
        out_buf[0] = @intCast(u8, 0xE0 | (cp >> 12));
        out_buf[1] = @intCast(u8, 0x80 | ((cp >> 6) & 0x3F));
        out_buf[2] = @intCast(u8, 0x80 | (cp & 0x3F));
        return 3;
    }
    if (out_buf.len < 4) return 0;
    out_buf[0] = @intCast(u8, 0xF0 | (cp >> 18));
    out_buf[1] = @intCast(u8, 0x80 | ((cp >> 12) & 0x3F));
    out_buf[2] = @intCast(u8, 0x80 | ((cp >> 6) & 0x3F));
    out_buf[3] = @intCast(u8, 0x80 | (cp & 0x3F));
    return 4;
}

fn appendNormByte(out_buf: []u8, p: *usize, pending_space: *bool, c: u8) void {
    if (isSpaceByte(c)) {
        if (p.* > 0) pending_space.* = true;
        return;
    }
    if (pending_space.* and p.* < out_buf.len) {
        out_buf[p.*] = ' ';
        p.* += 1;
    }
    pending_space.* = false;
    if (p.* < out_buf.len) {
        out_buf[p.*] = c;
        p.* += 1;
    }
}

fn decodeEntityAtRaw(raw: []const u8, amp: usize, limit: usize, out_buf: []u8, p: *usize, pending_space: *bool) usize {
    if (amp + 2 >= limit) return 0;
    var semi = amp + 1;
    const max_end = if (amp + 12 < limit) amp + 12 else limit;
    while (semi < max_end and raw[semi] != ';') : (semi += 1) {}
    if (semi >= max_end or raw[semi] != ';') return 0;
    const name = raw[amp + 1 .. semi];
    var cp: u32 = 0;
    var ok = false;
    if (name.len >= 2 and name[0] == '#') {
        var v: u32 = 0;
        var idx: usize = 1;
        if (name.len > 2 and (name[1] == 'x' or name[1] == 'X')) {
            idx = 2;
            var k: usize = idx;
            while (k < name.len) : (k += 1) {
                const hv = hexVal(name[k]) orelse return 0;
                v = v * 16 + hv;
                if (v > 0x10FFFF) return 0;
            }
        } else {
            var k: usize = idx;
            while (k < name.len) : (k += 1) {
                const c = name[k];
                if (c < '0' or c > '9') return 0;
                v = v * 10 + @intCast(u32, c - '0');
                if (v > 0x10FFFF) return 0;
            }
        }
        cp = v;
        ok = true;
    } else if (eqCI(name, "amp")) {
        cp = '&';
        ok = true;
    } else if (eqCI(name, "lt")) {
        cp = '<';
        ok = true;
    } else if (eqCI(name, "gt")) {
        cp = '>';
        ok = true;
    } else if (eqCI(name, "quot")) {
        cp = '"';
        ok = true;
    } else if (eqCI(name, "apos")) {
        cp = '\'';
        ok = true;
    } else if (eqCI(name, "nbsp")) {
        appendNormByte(out_buf, p, pending_space, ' ');
        return semi - amp + 1;
    }
    if (!ok or cp == 0) return 0;
    var ebuf: [4]u8 = undefined;
    const en = utf8EncodeCp(cp, ebuf[0..]);
    var k: usize = 0;
    while (k < en) : (k += 1) appendNormByte(out_buf, p, pending_space, ebuf[k]);
    return semi - amp + 1;
}

fn decodeNormalizedSnippet(src: []const u8, out_buf: []u8) []const u8 {
    var p: usize = 0;
    var pending_space = false;
    var i: usize = 0;
    while (i < src.len) {
        if (src[i] == '&') {
            const used = decodeEntityAtRaw(src, i, src.len, out_buf, &p, &pending_space);
            if (used > 0) {
                i += used;
                continue;
            }
        }
        appendNormByte(out_buf, &p, &pending_space, src[i]);
        i += 1;
    }
    return out_buf[0..p];
}

fn collectVisibleNormalized(raw: []const u8, limit_in: usize, out_buf: []u8) []const u8 {
    const limit = if (limit_in > raw.len) raw.len else limit_in;
    var p: usize = 0;
    var pending_space = false;
    var i: usize = 0;
    while (i < limit) {
        if (raw[i] == '<') {
            if (i + 3 < limit and raw[i + 1] == '!' and raw[i + 2] == '-' and raw[i + 3] == '-') {
                i += 4;
                while (i + 2 < limit and !(raw[i] == '-' and raw[i + 1] == '-' and raw[i + 2] == '>')) : (i += 1) {}
                if (i + 2 < limit) i += 3 else i = limit;
                continue;
            }
            while (i < limit and raw[i] != '>') : (i += 1) {}
            if (i < limit) i += 1;
            continue;
        }
        if (raw[i] == '&') {
            const used = decodeEntityAtRaw(raw, i, limit, out_buf, &p, &pending_space);
            if (used > 0) {
                i += used;
                continue;
            }
        }
        appendNormByte(out_buf, &p, &pending_space, raw[i]);
        i += 1;
    }
    return out_buf[0..p];
}

fn countOccurrencesBefore(vis: []const u8, needle: []const u8) u32 {
    if (needle.len == 0) return 0;
    var count: u32 = 0;
    var from: usize = 0;
    while (findSubCI(vis, needle, from)) |pos| {
        count += 1;
        from = pos + needle.len;
    }
    return count;
}

fn lineText(line: std_flow.Line, out_buf: []u8) []const u8 {
    var p: usize = 0;
    var ri: usize = 0;
    while (ri < line.runs.len and p < out_buf.len) : (ri += 1) {
        const txt = line.runs[ri].text;
        var j: usize = 0;
        while (j < txt.len and p < out_buf.len) : (j += 1) {
            out_buf[p] = txt[j];
            p += 1;
        }
    }
    return out_buf[0..p];
}

fn countCpPrefix(bytes: []const u8) u32 {
    var n: u32 = 0;
    var i: usize = 0;
    while (i < bytes.len) : (i += 1) {
        if ((bytes[i] & 0xC0) != 0x80) n += 1;
    }
    return n;
}

fn resolveFragmentOffset(s: *State, frag_in: []const u8, out_off: *u32) bool {
    if (frag_in.len == 0) {
        out_off.* = 0;
        return true;
    }
    if (s.chapter_bytes.len == 0 or s.lines.len == 0) return false;
    var dbuf: [FRAG_CAP]u8 = undefined;
    const frag = percentDecode(frag_in, dbuf[0..]);
    var sbuf: [SNIP_CAP]u8 = undefined;
    var attr_pos: usize = 0;
    var found_attr = false;
    if (findFragmentText(s.chapter_bytes, frag, sbuf[0..], &attr_pos)) {
        found_attr = true;
    } else if (findFragmentText(s.chapter_bytes, frag_in, sbuf[0..], &attr_pos)) {
        found_attr = true;
    }
    if (!found_attr) return false;
    var slen: usize = 0;
    while (slen < SNIP_CAP and sbuf[slen] != 0) : (slen += 1) {}
    var nbuf: [SNIP_CAP]u8 = undefined;
    var snip = decodeNormalizedSnippet(sbuf[0..slen], nbuf[0..]);
    if (snip.len > 24) {
        var cut: usize = 24;
        while (cut > 0 and cut < snip.len and (snip[cut] & 0xC0) == 0x80) : (cut -= 1) {}
        snip = snip[0..cut];
    }
    if (snip.len == 0) {
        out_off.* = 0;
        return true;
    }
    var visbuf: [16384]u8 = undefined;
    const vis = collectVisibleNormalized(s.chapter_bytes, attr_pos, visbuf[0..]);
    const occ = countOccurrencesBefore(vis, snip);
    var lbuf: [LINE_TEXT_CAP]u8 = undefined;
    var li: usize = 0;
    var seen: u32 = 0;
    while (li < s.lines.len) : (li += 1) {
        const lt = lineText(s.lines[li], lbuf[0..]);
        var from: usize = 0;
        while (findSubCI(lt, snip, from)) |pos| {
            if (seen == occ) {
                const base = std_flow.lineOffset(s.lines, @intCast(u32, li));
                out_off.* = base + countCpPrefix(lt[0..pos]);
                return true;
            }
            seen += 1;
            from = pos + snip.len;
        }
    }
    return false;
}

fn jumpToChapterHref(s: *State, ch: u32, href: []const u8) bool {
    if (!s.book_open or ch >= s.chapter_count) {
        setNoticeText(s, "Link target not found", true);
        return false;
    }
    var frag_raw: []const u8 = "";
    var i: usize = 0;
    while (i < href.len) : (i += 1) {
        if (href[i] == '#') {
            frag_raw = href[i + 1 ..];
            break;
        }
    }
    if (frag_raw.len > 0 and ch == s.chapter_idx and s.lines.len > 0) {
        var off: u32 = 0;
        if (resolveFragmentOffset(s, frag_raw, &off)) {
            s.pager.offset = off;
            s.pager.selected_run = std_ui.PAGER_NO_RUN;
            std_ui.pagerRestore(&s.pager);
            syncPagerCanonical(s);
            s.progress_dirty = true;
            clearNotice(s);
            return true;
        }
        setNoticeText(s, "Link target not found", true);
        return false;
    }
    loadChapterAt(s, ch, 0);
    if (s.notice_is_error) return false;
    if (frag_raw.len > 0) {
        var off: u32 = 0;
        if (!resolveFragmentOffset(s, frag_raw, &off)) {
            setNoticeText(s, "Link target not found", true);
            return false;
        }
        s.pager.offset = off;
        s.pager.selected_run = std_ui.PAGER_NO_RUN;
        std_ui.pagerRestore(&s.pager);
        syncPagerCanonical(s);
    }
    s.progress_dirty = true;
    return true;
}

fn tocActivate(s: *State) void {
    if (s.toc_tree.selected >= s.toc_view_len) return;
    const idx: usize = @intCast(usize, s.toc_view[@intCast(usize, s.toc_tree.selected)]);
    if (idx >= s.book_rec.toc.len) return;
    const e = &s.book_rec.toc[idx];
    if (e.chapter == book.NO_CHAPTER or e.chapter >= s.chapter_count) {
        setNoticeText(s, "Link target not found", true);
        closeToc(s);
        return;
    }
    const ch = e.chapter;
    const href = e.href;
    closeToc(s);
    clearNotice(s);
    _ = jumpToChapterHref(s, ch, href);
}

fn chapterBaseHref(s: *State, ch: u32) []const u8 {
    var i: usize = 0;
    while (i < s.book_rec.toc.len) : (i += 1) {
        const e = &s.book_rec.toc[i];
        if (e.chapter != ch or e.href.len == 0) continue;
        var end = e.href.len;
        var k: usize = 0;
        while (k < e.href.len) : (k += 1) {
            if (e.href[k] == '#') {
                end = k;
                break;
            }
        }
        return e.href[0..end];
    }
    return "";
}

fn normalizeRelPath(base_file: []const u8, rel_raw: []const u8, out_buf: []u8) ?[]const u8 {
    if (rel_raw.len == 0) return "";
    if (rel_raw[0] == '/' or rel_raw[0] == '\\') return null;
    var dbuf: [PATH_TMP_CAP]u8 = undefined;
    const rel = percentDecode(rel_raw, dbuf[0..]);
    var dir_len: usize = 0;
    var i: usize = 0;
    while (i < base_file.len) : (i += 1) {
        if (base_file[i] == '/') dir_len = i + 1;
    }
    var combined_buf: [PATH_TMP_CAP * 2]u8 = undefined;
    var clen: usize = 0;
    if (dir_len > 0) {
        if (dir_len > combined_buf.len) return null;
        var k: usize = 0;
        while (k < dir_len) : (k += 1) {
            combined_buf[clen] = base_file[k];
            clen += 1;
        }
    }
    if (clen + rel.len > combined_buf.len) return null;
    i = 0;
    while (i < rel.len) : (i += 1) {
        combined_buf[clen] = rel[i];
        clen += 1;
    }
    const combined = combined_buf[0..clen];
    var segs: [64]usize = undefined;
    var depth: usize = 0;
    var out_len: usize = 0;
    var pos: usize = 0;
    while (pos <= combined.len) {
        var end = pos;
        while (end < combined.len and combined[end] != '/') : (end += 1) {}
        const seg = combined[pos..end];
        if (seg.len > 0 and !(seg.len == 1 and seg[0] == '.')) {
            if (seg.len == 2 and seg[0] == '.' and seg[1] == '.') {
                if (depth == 0) return null;
                depth -= 1;
                out_len = segs[depth];
            } else {
                if (depth >= 64) return null;
                segs[depth] = out_len;
                depth += 1;
                if (out_len > 0) {
                    if (out_len >= out_buf.len) return null;
                    out_buf[out_len] = '/';
                    out_len += 1;
                }
                if (out_len + seg.len > out_buf.len) return null;
                var k: usize = 0;
                while (k < seg.len) : (k += 1) {
                    out_buf[out_len] = seg[k];
                    out_len += 1;
                }
            }
        }
        if (end >= combined.len) break;
        pos = end + 1;
    }
    return out_buf[0..out_len];
}

fn copyChapterBaseHref(s: *State, ch: u32, out_buf: []u8) usize {
    const mark = s.arena.used;
    const map_href = library.readChapterHref(s.arena, bookBase(s), s.book_slot, ch) catch "";
    var n: usize = 0;
    if (map_href.len > 0) {
        var end = map_href.len;
        var k: usize = 0;
        while (k < map_href.len) : (k += 1) {
            if (map_href[k] == '#') {
                end = k;
                break;
            }
        }
        n = copyBytes(out_buf, map_href[0..end]);
    } else {
        n = copyBytes(out_buf, chapterBaseHref(s, ch));
    }
    s.arena.used = mark;
    return n;
}

fn resolveInternalTarget(s: *State, href: []const u8, out_ch: *u32) bool {
    if (href.len == 0) {
        out_ch.* = s.chapter_idx;
        return true;
    }
    var base_buf: [PATH_TMP_CAP]u8 = undefined;
    const base_len = copyChapterBaseHref(s, s.chapter_idx, base_buf[0..]);
    var nbuf: [PATH_TMP_CAP]u8 = undefined;
    const norm = normalizeRelPath(base_buf[0..base_len], href, nbuf[0..]) orelse return false;
    const mapped = library.findChapterByHref(s.arena, bookBase(s), s.book_slot, norm) catch book.NO_CHAPTER;
    if (mapped != book.NO_CHAPTER and mapped < s.chapter_count) {
        out_ch.* = mapped;
        return true;
    }
    var i: usize = 0;
    while (i < s.book_rec.toc.len) : (i += 1) {
        const e = &s.book_rec.toc[i];
        if (e.chapter == book.NO_CHAPTER or e.chapter >= s.chapter_count or e.href.len == 0) continue;
        var end = e.href.len;
        var k: usize = 0;
        while (k < e.href.len) : (k += 1) {
            if (e.href[k] == '#') {
                end = k;
                break;
            }
        }
        var ebuf: [PATH_TMP_CAP]u8 = undefined;
        const epath = percentDecode(e.href[0..end], ebuf[0..]);
        if (eqCI(epath, norm)) {
            out_ch.* = e.chapter;
            return true;
        }
    }
    return false;
}

fn hasScheme(raw: []const u8) bool {
    if (raw.len >= 2 and raw[0] == '/' and raw[1] == '/') return true;
    var i: usize = 0;
    while (i < raw.len) : (i += 1) {
        const c = raw[i];
        if (c == '/' or c == '?' or c == '#') return false;
        if (c == ':') {
            if (i == 0) return false;
            const c0 = raw[0];
            if (!((c0 >= 'A' and c0 <= 'Z') or (c0 >= 'a' and c0 <= 'z'))) return false;
            var k: usize = 1;
            while (k < i) : (k += 1) {
                const x = raw[k];
                if (!((x >= 'A' and x <= 'Z') or (x >= 'a' and x <= 'z') or (x >= '0' and x <= '9') or x == '+' or x == '-' or x == '.')) return false;
            }
            return true;
        }
    }
    return false;
}

fn followLink(s: *State, digit: u8) void {
    if (!s.book_open) return;
    if (digit < '1' or digit > '9') return;
    const num: usize = @intCast(usize, digit - '0');
    if (num == 0 or num > s.chapter_doc.links.len) {
        var mbuf: [64]u8 = undefined;
        var at: usize = 0;
        appendStr(mbuf[0..], &at, "No link ");
        appendU32(mbuf[0..], &at, @intCast(u32, num));
        appendStr(mbuf[0..], &at, ".");
        setNoticeText(s, mbuf[0..at], true);
        return;
    }
    const href = s.chapter_doc.links[num - 1].href;
    if (href.len == 0) {
        setNoticeText(s, "No link target.", true);
        return;
    }
    if (hasScheme(href)) {
        const ok = s.ui.backend.clip_set(s.ui.backend.ctx, href);
        if (!ok) {
            setNoticeText(s, "Clipboard unavailable: cannot copy URL.", true);
            return;
        }
        var mbuf: [ui.NOTICE_CAP]u8 = undefined;
        var at: usize = 0;
        appendStr(mbuf[0..], &at, "Copied URL: ");
        appendStr(mbuf[0..], &at, href);
        setNoticeText(s, mbuf[0..at], false);
        return;
    }
    var pbuf: [PATH_TMP_CAP]u8 = undefined;
    const href_dec = percentDecode(href, pbuf[0..]);
    var path_end = href_dec.len;
    var frag: []const u8 = "";
    var i: usize = 0;
    while (i < href_dec.len) : (i += 1) {
        if (href_dec[i] == '#') {
            path_end = i;
            frag = href_dec[i + 1 ..];
            break;
        }
    }
    const path = href_dec[0..path_end];
    var target_ch: u32 = s.chapter_idx;
    if (path.len != 0) {
        if (!resolveInternalTarget(s, path, &target_ch)) {
            setNoticeText(s, "Link target not found", true);
            return;
        }
    }
    if (frag.len == 0 and target_ch == s.chapter_idx) {
        s.pager.offset = 0;
        s.pager.selected_run = std_ui.PAGER_NO_RUN;
        std_ui.pagerRestore(&s.pager);
        syncPagerCanonical(s);
        s.progress_dirty = true;
        clearNotice(s);
        return;
    }
    if (target_ch == s.chapter_idx and frag.len > 0) {
        var off: u32 = 0;
        if (!resolveFragmentOffset(s, frag, &off)) {
            setNoticeText(s, "Link target not found", true);
            return;
        }
        s.pager.offset = off;
        s.pager.selected_run = std_ui.PAGER_NO_RUN;
        std_ui.pagerRestore(&s.pager);
        syncPagerCanonical(s);
        s.progress_dirty = true;
        clearNotice(s);
        return;
    }
    loadChapterAt(s, target_ch, 0);
    if (s.notice_is_error) return;
    if (frag.len > 0) {
        var off: u32 = 0;
        if (!resolveFragmentOffset(s, frag, &off)) {
            setNoticeText(s, "Link target not found", true);
            return;
        }
        s.pager.offset = off;
        s.pager.selected_run = std_ui.PAGER_NO_RUN;
        std_ui.pagerRestore(&s.pager);
        syncPagerCanonical(s);
    }
    s.progress_dirty = true;
}

// --- bookmarks / goto / search --------------------------------------------

fn reloadBookRecord(s: *State) bool {
    std_arena.reset(&s.meta);
    const rec = library.open(&s.meta, bookBase(s), s.book_slot) catch |e| {
        setNoticeParts(s, "Bookmark failed: ", libraryErrorName(e), true);
        return false;
    };
    s.book_rec = rec;
    s.chapter_count = rec.chapter_count;
    updateChapterLabel(s);
    return true;
}

fn openBmAdd(s: *State) void {
    if (!s.book_open or s.modal != ui.MODAL_NONE) return;
    modalPrefix(s);
    s.modal = ui.MODAL_BM_ADD;
    ui.setEditText(s, ui.W_BMADD_EDIT, "");
    setModalLine(s, ui.W_BMADD_LINE, "Label");
    if (!ui.modalPush(s, ui.W_BMADD)) {
        s.modal = ui.MODAL_NONE;
        return;
    }
    ui.setFocusId(s, ui.W_BMADD_EDIT);
}

fn closeBmAdd(s: *State) void {
    modalCloseCommon(s);
}

fn submitBmAdd(s: *State) void {
    var lbuf: [ui.BM_LABEL_CAP]u8 = undefined;
    const n = ui.extractEditText(s, ui.W_BMADD_EDIT, lbuf[0..]);
    if (n == 0) {
        setModalError(s, ui.W_BMADD_LINE, "Label required.");
        return;
    }
    const global = currentGlobalOffset(s);
    s.book_rec.progress = global;
    s.progress_dirty = false;
    std_arena.reset(&s.io);
    library.addBookmark(&s.io, bookBase(s), s.book_slot, global, lbuf[0..n]) catch |e| {
        setModalError(s, ui.W_BMADD_LINE, libraryErrorName(e));
        return;
    };
    std_arena.reset(&s.io);
    library.updateProgress(&s.io, bookBase(s), s.book_slot, global) catch {};
    if (!reloadBookRecord(s)) {
        setModalError(s, ui.W_BMADD_LINE, "Bookmark reload failed.");
        return;
    }
    modalCloseCommon(s);
    clearNotice(s);
    setNoticeText(s, "Bookmark added.", false);
}

fn buildBmHint(s: *State) void {
    var at: usize = 0;
    if (s.book_rec.bookmarks.len == 0) {
        appendStr(s.bmlist_hint_buf[0..], &at, "No bookmarks. Esc close.");
    } else {
        appendStr(s.bmlist_hint_buf[0..], &at, "Enter jump  Esc close");
    }
    s.bmlist_hint_len = @intCast(u16, at);
    if (at < s.bmlist_hint_buf.len) s.bmlist_hint_buf[at] = 0;
}

fn openBmList(s: *State) void {
    if (!s.book_open or s.modal != ui.MODAL_NONE) return;
    modalPrefix(s);
    buildBmHint(s);
    s.modal = ui.MODAL_BM_LIST;
    if (!ui.modalPush(s, ui.W_BMLIST)) {
        s.modal = ui.MODAL_NONE;
        return;
    }
    if (ui.findWidgetIndex(s, ui.W_BMLIST_ITEMS)) |wi| {
        s.ui.states[wi].sel_index = 0;
        s.ui.states[wi].top_index = 0;
        s.ui.states[wi].scroll_y = 0;
    }
    ui.setFocusId(s, ui.W_BMLIST_ITEMS);
}

fn closeBmList(s: *State) void {
    modalCloseCommon(s);
}

fn bmListActivate(s: *State) void {
    if (!s.book_open or s.book_rec.bookmarks.len == 0) return;
    var sel: i32 = 0;
    if (ui.findWidgetIndex(s, ui.W_BMLIST_ITEMS)) |wi| sel = s.ui.states[wi].sel_index;
    if (sel < 0) sel = 0;
    if (sel >= @intCast(i32, s.book_rec.bookmarks.len)) sel = @intCast(i32, s.book_rec.bookmarks.len - 1);
    const off = s.book_rec.bookmarks[@intCast(usize, sel)].offset;
    closeBmList(s);
    clearNotice(s);
    var ch: u32 = 0;
    var local: i64 = 0;
    locateGlobal(s, off, &ch, &local);
    loadChapterCanonical(s, ch, local);
    s.progress_dirty = true;
}

fn openPrompt(s: *State, kind: u8) void {
    if (!s.book_open or s.modal != ui.MODAL_NONE) return;
    modalPrefix(s);
    s.prompt_kind = kind;
    s.modal = ui.MODAL_PROMPT;
    ui.setEditText(s, ui.W_PROMPT_EDIT, "");
    if (kind == ui.PROMPT_GOTO) {
        ui.setWidgetText(s, ui.W_PROMPT_TITLE, "Go to percentage");
        ui.setWidgetText(s, ui.W_PROMPT_OK, "Go");
        setModalLine(s, ui.W_PROMPT_LINE, "Percent 0-100");
    } else {
        ui.setWidgetText(s, ui.W_PROMPT_TITLE, "Search in book");
        ui.setWidgetText(s, ui.W_PROMPT_OK, "Search");
        setModalLine(s, ui.W_PROMPT_LINE, "Enter text");
    }
    if (!ui.modalPush(s, ui.W_PROMPT)) {
        s.modal = ui.MODAL_NONE;
        s.prompt_kind = 0;
        return;
    }
    ui.setFocusId(s, ui.W_PROMPT_EDIT);
}

fn closePrompt(s: *State) void {
    modalCloseCommon(s);
}

fn parsePercent(input: []const u8, out_pct: *u32) bool {
    var i: usize = 0;
    while (i < input.len and isSpaceByte(input[i])) : (i += 1) {}
    var end = input.len;
    while (end > i and isSpaceByte(input[end - 1])) : (end -= 1) {}
    if (end <= i) return false;
    var v: u32 = 0;
    while (i < end) : (i += 1) {
        const c = input[i];
        if (c < '0' or c > '9') return false;
        v = v * 10 + @intCast(u32, c - '0');
        if (v > 100) return false;
    }
    out_pct.* = v;
    return true;
}

fn searchLine(s: *State, ch: u32, lines: []const std_flow.Line, query: []const u8) void {
    var lbuf: [LINE_TEXT_CAP]u8 = undefined;
    var li: usize = 0;
    while (li < lines.len and s.search_result_count < ui.MAX_SEARCH_RESULTS) : (li += 1) {
        const lt = lineText(lines[li], lbuf[0..]);
        var from: usize = 0;
        while (s.search_result_count < ui.MAX_SEARCH_RESULTS) {
            const pos = findSubCI(lt, query, from) orelse break;
            const base = std_flow.lineOffset(lines, @intCast(u32, li));
            const off = base + countCpPrefix(lt[0..pos]);
            var sn: usize = 0;
            if (pos < lt.len) {
                const avail = lt.len - pos;
                sn = if (avail < ui.SEARCH_SNIPPET_CAP - 1) avail else ui.SEARCH_SNIPPET_CAP - 1;
            }
            const pool_off: usize = @intCast(usize, s.search_pool_len);
            if (pool_off + sn <= ui.SEARCH_POOL_CAP) {
                const ri: usize = @intCast(usize, s.search_result_count);
                s.search_results[ri] = ui.SearchResult{
                    .chapter = ch,
                    .offset = off,
                    .snippet_off = s.search_pool_len,
                    .snippet_len = @intCast(u16, sn),
                };
                var k: usize = 0;
                while (k < sn) : (k += 1) {
                    s.search_pool[pool_off + k] = lt[pos + k];
                    s.search_pool_len += 1;
                }
                s.search_result_count += 1;
            }
            from = pos + query.len;
            if (query.len == 0) break;
        }
    }
}

fn runSearch(s: *State, query: []const u8) void {
    s.search_result_count = 0;
    s.search_pool_len = 0;
    if (!s.book_open or query.len == 0) {
        var at: usize = 0;
        appendStr(s.sr_hint_buf[0..], &at, "No matches. Esc close.");
        s.sr_hint_len = @intCast(u16, at);
        if (at < s.sr_hint_buf.len) s.sr_hint_buf[at] = 0;
        return;
    }
    const mark = s.arena.used;
    var ch: u32 = 0;
    while (ch < s.chapter_count and ch < ui.MAX_CHAPTERS and s.search_result_count < ui.MAX_SEARCH_RESULTS) : (ch += 1) {
        s.arena.used = mark;
        const b = buildChapter(s, ch, s.measure);
        if (b.ok) searchLine(s, ch, b.lines, query);
        s.arena.used = mark;
    }
    s.arena.used = mark;
    var at: usize = 0;
    if (s.search_result_count == 0) appendStr(s.sr_hint_buf[0..], &at, "No matches. Esc close.") else appendStr(s.sr_hint_buf[0..], &at, "Enter jump  Esc close");
    s.sr_hint_len = @intCast(u16, at);
    if (at < s.sr_hint_buf.len) s.sr_hint_buf[at] = 0;
}

fn openSearchResults(s: *State) void {
    modalPrefix(s);
    s.modal = ui.MODAL_SRESULTS;
    if (!ui.modalPush(s, ui.W_SRESULTS)) {
        s.modal = ui.MODAL_NONE;
        return;
    }
    if (ui.findWidgetIndex(s, ui.W_SRESULTS_ITEMS)) |wi| {
        s.ui.states[wi].sel_index = 0;
        s.ui.states[wi].top_index = 0;
        s.ui.states[wi].scroll_y = 0;
    }
    ui.setFocusId(s, ui.W_SRESULTS_ITEMS);
}

fn closeSearchResults(s: *State) void {
    modalCloseCommon(s);
}

fn searchResultActivate(s: *State) void {
    if (s.search_result_count == 0) return;
    var sel: i32 = 0;
    if (ui.findWidgetIndex(s, ui.W_SRESULTS_ITEMS)) |wi| sel = s.ui.states[wi].sel_index;
    if (sel < 0) sel = 0;
    if (sel >= @intCast(i32, s.search_result_count)) sel = @intCast(i32, s.search_result_count - 1);
    const r = s.search_results[@intCast(usize, sel)];
    closeSearchResults(s);
    clearNotice(s);
    loadChapterAt(s, r.chapter, @intCast(i64, r.offset));
    s.progress_dirty = true;
}

fn submitPrompt(s: *State) void {
    var pbuf: [ui.PROMPT_CAP]u8 = undefined;
    const n = ui.extractEditText(s, ui.W_PROMPT_EDIT, pbuf[0..]);
    if (s.prompt_kind == ui.PROMPT_GOTO) {
        var pct: u32 = 0;
        if (!parsePercent(pbuf[0..n], &pct)) {
            setModalError(s, ui.W_PROMPT_LINE, "Invalid percentage.");
            return;
        }
        var global: i64 = 0;
        if (s.map_total > 0) global = (s.map_total * @intCast(i64, pct)) / 100;
        var ch: u32 = 0;
        var local: i64 = 0;
        locateGlobal(s, global, &ch, &local);
        closePrompt(s);
        clearNotice(s);
        loadChapterCanonical(s, ch, local);
        s.progress_dirty = true;
        return;
    }
    if (n == 0) {
        setModalError(s, ui.W_PROMPT_LINE, "Empty query.");
        return;
    }
    var qbuf: [ui.PROMPT_CAP]u8 = undefined;
    var qn = 0;
    while (qn < n and qn < qbuf.len) : (qn += 1) qbuf[qn] = pbuf[qn];
    closePrompt(s);
    runSearch(s, qbuf[0..qn]);
    openSearchResults(s);
}

// --- reader navigation -----------------------------------------------------

fn setPagerPage(s: *State, pi: i32) void {
    if (s.pages.len == 0) return;
    var p = pi;
    const last: i32 = @intCast(i32, s.pages.len - 1);
    if (p < 0) p = 0;
    if (p > last) p = last;
    const pi_u: usize = @intCast(usize, p);
    s.pager.page_index = @intCast(u32, p);
    s.pager.top_line = s.pages[pi_u].start_line;
    const start = s.pages[pi_u].start_offset;
    s.pager.offset = start;
    s.pager.selected_run = std_ui.PAGER_NO_RUN;
    if (pi_u < s.page_canonical.len) {
        s.canonical_local = s.page_canonical[pi_u];
    } else {
        s.canonical_local = start;
    }
    s.progress_dirty = true;
}

fn pagerNext(s: *State) bool {
    if (s.pages.len == 0) return true;
    const pi: i32 = @intCast(i32, s.pager.page_index);
    if (pi + 1 >= @intCast(i32, s.pages.len)) return true;
    setPagerPage(s, pi + 1);
    return true;
}

fn pagerPrev(s: *State) bool {
    if (s.pages.len == 0) return true;
    const pi: i32 = @intCast(i32, s.pager.page_index);
    if (pi <= 0) return true;
    setPagerPage(s, pi - 1);
    return true;
}

fn pagerHome(s: *State) void {
    if (s.pages.len == 0) {
        s.pager.offset = 0;
        syncPagerCanonical(s);
        return;
    }
    setPagerPage(s, 0);
}

fn pagerEnd(s: *State) void {
    if (s.pages.len == 0) return;
    setPagerPage(s, @intCast(i32, s.pages.len - 1));
}

fn changeMeasure(s: *State, dir: i8) void {
    if (!s.book_open) return;
    var next = s.measure;
    if (dir < 0) {
        if (next <= ui.MEASURE_MIN) return;
        if (next - ui.MEASURE_STEP < ui.MEASURE_MIN) next = ui.MEASURE_MIN else next -= ui.MEASURE_STEP;
    } else {
        if (next >= ui.MEASURE_MAX) return;
        if (next + ui.MEASURE_STEP > ui.MEASURE_MAX) next = ui.MEASURE_MAX else next += ui.MEASURE_STEP;
    }
    if (next == s.measure) return;
    const saved_canonical = s.canonical_local;
    const cur_ch = s.chapter_idx;
    s.measure = next;
    s.pager.measure = next;
    loadChapterCanonical(s, cur_ch, @intCast(i64, saved_canonical));
    s.progress_dirty = true;
}

fn resizeReader(s: *State) void {
    const rows_i: i32 = @intCast(i32, s.ui.rows);
    const body_i: i32 = if (rows_i > 4) rows_i - 4 else 1;
    const new_rows: u16 = @intCast(u16, body_i);
    if (new_rows == s.pager_rows) return;
    s.pager_rows = new_rows;
    s.pager.rows = new_rows;
    if (!s.book_open or s.lines.len == 0) return;
    const saved = s.pager.offset;
    const pages = std_flow.paginate(s.lines, new_rows, s.arena) catch |e| {
        setNoticeParts(s, "Chapter error: ", flowErrorName(e), true);
        return;
    };
    if (!buildPageCanonical(s, pages)) {
        setNoticeText(s, "Chapter error: OutOfMemory", true);
        return;
    }
    s.pages = pages;
    s.paginate_builds += 1;
    s.pager.pages = pages;
    s.pager.offset = saved;
    std_ui.pagerRestore(&s.pager);
}

fn backToLibrary(s: *State) void {
    clearNotice(s);
    if (s.book_open) _ = flushProgress(s);
    s.book_open = false;
    s.modal = ui.MODAL_NONE;
    s.prompt_kind = 0;
    s.confirm_kind = 0;
    s.pending_slot = 0;
    s.view = ui.VIEW_LIBRARY;
    s.lib_search_mode = false;
    s.lib_search_len = 0;
    s.lib_search_buf[0] = 0;
    s.search_result_count = 0;
    s.saved_focus = 0;
    ui.resetTransient(s);
    s.lib_items = g_empty_summaries[0..];
    s.lib_totals = g_empty_totals[0..];
    s.lib_view_len = 0;
    loadLibrary(s);
    ui.setFocusId(s, ui.W_LIB_TABLE);
}

fn openSelectedBook(s: *State) void {
    if (s.lib_view_len == 0) return;
    const vi: usize = @intCast(usize, s.table.selected);
    if (vi >= s.lib_view_len) return;
    const gi: usize = @intCast(usize, s.lib_view[vi]);
    if (gi >= s.lib_items.len) return;
    const slot = s.lib_items[gi].slot;
    s.chapter_builds = 0;
    s.layout_builds = 0;
    s.paginate_builds = 0;
    if (!openBook(s, slot)) return;
    s.view = ui.VIEW_READER;
    s.modal = ui.MODAL_NONE;
    s.saved_focus = 0;
    ui.setFocusId(s, ui.W_RDR_PAGER);
}

// --- list nav in modals ----------------------------------------------------

fn modalListNav(s: *State, id: u16, code: u16) bool {
    const wi = ui.findWidgetIndex(s, id) orelse return false;
    const w = &s.ui.widgets[wi];
    const st = &s.ui.states[wi];
    const count: i32 = @intCast(i32, w.items.count(w.items.ctx));
    if (count <= 0) return true;
    var sel = st.sel_index;
    if (sel < 0) sel = 0;
    if (sel >= count) sel = count - 1;
    var moved = true;
    if (code == std_ui.KEY_UP) {
        if (sel > 0) sel -= 1;
    } else if (code == std_ui.KEY_DOWN) {
        if (sel + 1 < count) sel += 1;
    } else if (code == std_ui.KEY_HOME) {
        sel = 0;
    } else if (code == std_ui.KEY_END) {
        sel = count - 1;
    } else if (code == std_ui_keys.KEY_PGUP) {
        sel -= w.h;
        if (sel < 0) sel = 0;
    } else if (code == std_ui_keys.KEY_PGDN) {
        sel += w.h;
        if (sel >= count) sel = count - 1;
    } else {
        moved = false;
    }
    if (!moved) return false;
    st.sel_index = sel;
    const view = if (w.h > 0) w.h else 1;
    var top = st.top_index;
    const max_top = if (count > view) count - view else 0;
    if (top > max_top) top = max_top;
    if (sel < top) top = sel;
    if (sel >= top + view) top = sel - view + 1;
    if (top < 0) top = 0;
    if (top > max_top) top = max_top;
    st.top_index = top;
    st.scroll_y = top;
    return true;
}

// --- help / theme / esc ----------------------------------------------------

fn openHelp(s: *State, now: u32) void {
    if (s.help.open) return;
    modalPrefix(s);
    if (ui_app.helpOpen(&s.ui, &s.help, now)) {
        s.modal = ui.MODAL_HELP;
    } else {
        s.saved_focus = 0;
    }
}

fn closeHelp(s: *State, now: u32) void {
    if (ui_app.helpClose(&s.ui, &s.help, now)) {
        s.modal = ui.MODAL_NONE;
        std_ui.uiSetAttention(&s.ui, 0, false);
        s.saved_focus = 0;
    }
}

fn ctrlDown(ev: *const std_ui.UiEvent) bool {
    return (ev.mods & std_ui.MOD_CTRL) != 0;
}

fn isLetter(code: u16, lower: u16) bool {
    return code == lower or code == lower - 32;
}

fn eventChar(ev: *const std_ui.UiEvent) u8 {
    if (ev.kind == .char) return ev.ch;
    if (ev.kind == .key) {
        if ((ev.mods & std_ui.MOD_CTRL) != 0) return 0;
        if (ev.code >= 32 and ev.code <= 126) return @intCast(u8, ev.code);
    }
    return 0;
}

fn handleReaderChar(s: *State, ch: u8) bool {
    if (ch == ' ') return pagerNext(s);
    if (ch == 't') {
        openToc(s);
        return true;
    }
    if (ch == 'b') {
        openBmAdd(s);
        return true;
    }
    if (ch == 'B') {
        openBmList(s);
        return true;
    }
    if (ch == 'g') {
        openPrompt(s, ui.PROMPT_GOTO);
        return true;
    }
    if (ch == '/') {
        openPrompt(s, ui.PROMPT_SEARCH);
        return true;
    }
    if (ch == '[') {
        changeMeasure(s, -1);
        return true;
    }
    if (ch == ']') {
        changeMeasure(s, 1);
        return true;
    }
    if (ch >= '1' and ch <= '9') {
        followLink(s, ch);
        return true;
    }
    return false;
}

fn handleLibraryChar(s: *State, ch: u8) bool {
    if (ch == '/') {
        startLibSearch(s);
        return true;
    }
    if (ch == 'j') return libTableNav(s, std_ui.KEY_DOWN);
    if (ch == 'k') return libTableNav(s, std_ui.KEY_UP);
    return false;
}

fn escHierarchy(s: *State, now: u32) void {
    if (s.help.open) {
        closeHelp(s, now);
        return;
    }
    if (s.view == ui.VIEW_LIBRARY) {
        if (s.lib_search_mode or s.lib_search_len > 0) {
            exitLibSearch(s, true);
            return;
        }
        if (s.notice_len > 0) {
            clearNotice(s);
            return;
        }
        return;
    }
    if (s.notice_len > 0) {
        clearNotice(s);
        return;
    }
    backToLibrary(s);
}

fn handleModalEvent(s: *State, ev: *const std_ui.UiEvent) void {
    if (s.modal == ui.MODAL_CONFIRM) {
        if (ev.kind == .key) {
            if (ev.code == std_ui.KEY_ESC) {
                closeConfirmCancel(s);
                return;
            }
            if (ev.code == std_ui.KEY_TAB) {
                _ = std_ui.uiHandle(&s.ui, ev);
                return;
            }
            if (ev.code == std_ui.KEY_ENTER) {
                if (s.ui.focus == ui.W_CONFIRM_CANCEL) {
                    closeConfirmCancel(s);
                } else if (s.ui.focus == ui.W_CONFIRM_OK) {
                    _ = ui_app.confirmAccept(&s.ui, &s.confirm, ev.now_ms);
                } else {
                    closeConfirmCancel(s);
                }
                return;
            }
            return;
        }
        if (ev.kind == .char) {
            if (ev.ch == 'y') {
                _ = ui_app.confirmAccept(&s.ui, &s.confirm, ev.now_ms);
            } else if (ev.ch == 'n') {
                closeConfirmCancel(s);
            }
            return;
        }
        if (ev.kind == .mouse_down or ev.kind == .mouse_up or ev.kind == .mouse_move or ev.kind == .wheel) {
            _ = std_ui.uiHandle(&s.ui, ev);
        }
        return;
    }
    if (s.modal == ui.MODAL_IMPORT) {
        if (ev.kind == .key) {
            if (ev.code == std_ui.KEY_ESC) {
                closeImportDialog(s);
                return;
            }
            if (ev.code == std_ui.KEY_TAB) {
                _ = std_ui.uiHandle(&s.ui, ev);
                return;
            }
            if (ev.code == std_ui.KEY_ENTER) {
                if (s.ui.focus == ui.W_IMPORT_CANCEL) closeImportDialog(s) else submitImport(s);
                return;
            }
            _ = std_ui.uiHandle(&s.ui, ev);
            return;
        }
        if (ev.kind == .char) {
            _ = std_ui.uiHandle(&s.ui, ev);
            return;
        }
        if (ev.kind == .mouse_down or ev.kind == .mouse_up or ev.kind == .mouse_move or ev.kind == .wheel) {
            _ = std_ui.uiHandle(&s.ui, ev);
        }
        return;
    }
    if (s.modal == ui.MODAL_IMPPROG) {
        if (ev.kind == .key) {
            if (ev.code == std_ui.KEY_ESC or ev.code == std_ui.KEY_DELETE) {
                cancelImport(s);
                return;
            }
            if (ev.code == std_ui.KEY_TAB) {
                _ = std_ui.uiHandle(&s.ui, ev);
                return;
            }
            if (ev.code == std_ui.KEY_ENTER) {
                cancelImport(s);
                return;
            }
            return;
        }
        if (ev.kind == .mouse_down or ev.kind == .mouse_up or ev.kind == .mouse_move or ev.kind == .wheel) {
            _ = std_ui.uiHandle(&s.ui, ev);
        }
        return;
    }
    if (s.modal == ui.MODAL_TOC) {
        if (ev.kind == .key) {
            if (ev.code == std_ui.KEY_ESC) {
                closeToc(s);
                return;
            }
            if (ev.code == std_ui.KEY_TAB) {
                _ = std_ui.uiHandle(&s.ui, ev);
                return;
            }
            if (ev.code == std_ui.KEY_ENTER) {
                if (s.ui.focus == ui.W_TOC_CLOSE) {
                    closeToc(s);
                } else if (s.ui.focus == ui.W_TOC_TREE) {
                    tocActivate(s);
                }
                return;
            }
            if (s.ui.focus == ui.W_TOC_TREE) {
                _ = std_ui.uiHandle(&s.ui, ev);
            }
            return;
        }
        if (ev.kind == .mouse_down or ev.kind == .mouse_up or ev.kind == .mouse_move or ev.kind == .wheel) {
            _ = std_ui.uiHandle(&s.ui, ev);
        }
        return;
    }
    if (s.modal == ui.MODAL_BM_ADD) {
        if (ev.kind == .key) {
            if (ev.code == std_ui.KEY_ESC) {
                closeBmAdd(s);
                return;
            }
            if (ev.code == std_ui.KEY_TAB) {
                _ = std_ui.uiHandle(&s.ui, ev);
                return;
            }
            if (ev.code == std_ui.KEY_ENTER) {
                if (s.ui.focus == ui.W_BMADD_CANCEL) closeBmAdd(s) else submitBmAdd(s);
                return;
            }
            _ = std_ui.uiHandle(&s.ui, ev);
            return;
        }
        if (ev.kind == .char) {
            _ = std_ui.uiHandle(&s.ui, ev);
            return;
        }
        if (ev.kind == .mouse_down or ev.kind == .mouse_up or ev.kind == .mouse_move or ev.kind == .wheel) {
            _ = std_ui.uiHandle(&s.ui, ev);
        }
        return;
    }
    if (s.modal == ui.MODAL_BM_LIST) {
        if (ev.kind == .key) {
            if (ev.code == std_ui.KEY_ESC) {
                closeBmList(s);
                return;
            }
            if (ev.code == std_ui.KEY_TAB) {
                _ = std_ui.uiHandle(&s.ui, ev);
                return;
            }
            if (ev.code == std_ui.KEY_ENTER) {
                bmListActivate(s);
                return;
            }
            if (modalListNav(s, ui.W_BMLIST_ITEMS, ev.code)) return;
            return;
        }
        if (ev.kind == .mouse_down or ev.kind == .mouse_up or ev.kind == .mouse_move or ev.kind == .wheel) {
            _ = std_ui.uiHandle(&s.ui, ev);
        }
        return;
    }
    if (s.modal == ui.MODAL_PROMPT) {
        if (ev.kind == .key) {
            if (ev.code == std_ui.KEY_ESC) {
                closePrompt(s);
                return;
            }
            if (ev.code == std_ui.KEY_TAB) {
                _ = std_ui.uiHandle(&s.ui, ev);
                return;
            }
            if (ev.code == std_ui.KEY_ENTER) {
                if (s.ui.focus == ui.W_PROMPT_CANCEL) closePrompt(s) else submitPrompt(s);
                return;
            }
            _ = std_ui.uiHandle(&s.ui, ev);
            return;
        }
        if (ev.kind == .char) {
            _ = std_ui.uiHandle(&s.ui, ev);
            return;
        }
        if (ev.kind == .mouse_down or ev.kind == .mouse_up or ev.kind == .mouse_move or ev.kind == .wheel) {
            _ = std_ui.uiHandle(&s.ui, ev);
        }
        return;
    }
    if (s.modal == ui.MODAL_SRESULTS) {
        if (ev.kind == .key) {
            if (ev.code == std_ui.KEY_ESC) {
                closeSearchResults(s);
                return;
            }
            if (ev.code == std_ui.KEY_TAB) {
                _ = std_ui.uiHandle(&s.ui, ev);
                return;
            }
            if (ev.code == std_ui.KEY_ENTER) {
                searchResultActivate(s);
                return;
            }
            if (modalListNav(s, ui.W_SRESULTS_ITEMS, ev.code)) return;
            return;
        }
        if (ev.kind == .mouse_down or ev.kind == .mouse_up or ev.kind == .mouse_move or ev.kind == .wheel) {
            _ = std_ui.uiHandle(&s.ui, ev);
        }
        return;
    }
}

fn onWidgetEvent(ctx: *void, id: u16, ev: *const std_ui.UiEvent) bool {
    const s: *State = @ptrCast(*State, ctx);
    if (ev.kind != .mouse_up and !(ev.kind == .key and ev.code == std_ui.KEY_ENTER)) return false;
    if (id == ui.W_HELP_CLOSE) {
        closeHelp(s, ev.now_ms);
        return true;
    }
    if (id == ui.W_CONFIRM_OK) {
        _ = ui_app.confirmAccept(&s.ui, &s.confirm, ev.now_ms);
        return true;
    }
    if (id == ui.W_CONFIRM_CANCEL) {
        closeConfirmCancel(s);
        return true;
    }
    if (id == ui.W_IMPORT_OK) {
        submitImport(s);
        return true;
    }
    if (id == ui.W_IMPORT_CANCEL) {
        closeImportDialog(s);
        return true;
    }
    if (id == ui.W_IMPPROG_CANCEL) {
        cancelImport(s);
        return true;
    }
    if (id == ui.W_TOC_CLOSE) {
        closeToc(s);
        return true;
    }
    if (id == ui.W_BMADD_OK) {
        submitBmAdd(s);
        return true;
    }
    if (id == ui.W_BMADD_CANCEL) {
        closeBmAdd(s);
        return true;
    }
    if (id == ui.W_PROMPT_OK) {
        submitPrompt(s);
        return true;
    }
    if (id == ui.W_PROMPT_CANCEL) {
        closePrompt(s);
        return true;
    }
    return false;
}

fn setEventHook(s: *State) void {
    var i: usize = 0;
    while (i < @intCast(usize, s.ui.widget_count)) : (i += 1) {
        if (s.ui.widgets[i].kind == .button) {
            s.ui.widgets[i].on_event = onWidgetEvent;
            s.ui.widgets[i].app = @ptrCast(*void, s);
        }
    }
}

pub fn setImportOps(s: *State, ops: ImportOps) void {
    s.import_ops = ops;
    s.progress_model.cancel_fn = cancelImportCb;
    s.progress_model.ctx = @ptrCast(*void, s);
}

pub fn setThemeCycle(s: *State, ctx: *void, cycle_fn: fn (*void) bool) void {
    s.theme_ctx = ctx;
    s.theme_cycle_fn = cycle_fn;
}

pub fn initState(s: *State, arena: *std_arena.Arena, backend: std_ui.UiBackend, base: []const u8) void {
    ui.initState(s, arena, backend, base);
    setEventHook(s);
    ui_app.confirmConfigure(&s.confirm, ui.W_CONFIRM, @ptrCast(*void, s), confirmAction);
    s.progress_model.cancel_fn = cancelImportCb;
    s.progress_model.ctx = @ptrCast(*void, s);
    clearNotice(s);
    loadLibrary(s);
    s.view = ui.VIEW_LIBRARY;
    ui.setFocusId(s, ui.W_LIB_TABLE);
}

pub fn draw(s: *State, now_ms: u32) void {
    ui.drawState(s, now_ms);
}

pub fn dumpCells(s: *State, out_buf: []u8) usize {
    return ui.dumpCells(s, out_buf);
}

pub fn dumpSemantic(s: *State, out_buf: []u8) usize {
    return ui.dumpSemantic(s, out_buf);
}

pub fn shutdown(s: *State) void {
    if (s.book_open) _ = flushProgress(s);
}

pub fn handleEvent(s: *State, ev_in: *std_ui.UiEvent) bool {
    ui_replay.normalizeEventCode(ev_in);
    const ev = ev_in.*;
    s.now_ms = ev.now_ms;
    if (s.quit_requested) return true;
    if (ev.kind == .timer) {
        if (s.importing) pollImport(s);
        if (s.progress_dirty and !s.importing and s.modal == ui.MODAL_NONE) {
            _ = flushProgress(s);
        }
        return true;
    }
    if (s.importing) pollImport(s);
    if (ev.kind == .close) {
        if (s.book_open) _ = flushProgress(s);
        s.quit_requested = true;
        return true;
    }
    if (s.help.open) {
        if (ev.kind == .key) {
            if (ev.code == std_ui_keys.KEY_F1 or ev.code == std_ui.KEY_ESC or ev.code == std_ui.KEY_ENTER) {
                closeHelp(s, ev.now_ms);
                return true;
            }
        }
        if (ev.kind == .mouse_down or ev.kind == .mouse_up or ev.kind == .mouse_move) {
            _ = std_ui.uiHandle(&s.ui, &ev);
        }
        return true;
    }
    if (s.modal != ui.MODAL_NONE) {
        handleModalEvent(s, &ev);
        return true;
    }
    if (ev.kind == .key) {
        if (ev.code == std_ui_keys.KEY_F1) {
            openHelp(s, ev.now_ms);
            return true;
        }
        if (ctrlDown(&ev) and isLetter(ev.code, 116)) {
            _ = ui_app.handleCtrlT(&s.ui, &ev, s.theme_ctx, s.theme_cycle_fn);
            return true;
        }
        if (ev.code == std_ui.KEY_ESC) {
            escHierarchy(s, ev.now_ms);
            return true;
        }
        if (s.view == ui.VIEW_LIBRARY) {
            if (ctrlDown(&ev) and isLetter(ev.code, 105)) {
                openImportDialog(s);
                return true;
            }
            if (s.lib_search_mode and !ctrlDown(&ev)) {
                if (ev.code == std_ui.KEY_BACKSPACE) {
                    searchBackspace(s);
                    return true;
                }
                if (ev.code == std_ui.KEY_DELETE) {
                    s.lib_search_len = 0;
                    s.lib_search_buf[0] = 0;
                    rebuildLibView(s);
                    return true;
                }
                if (ev.code == std_ui.KEY_ENTER) {
                    s.lib_search_mode = false;
                    return true;
                }
                const chs = eventChar(&ev);
                if (chs != 0) {
                    searchAppend(s, chs);
                    return true;
                }
                return true;
            }
            if (ctrlDown(&ev)) return false;
            if (ev.code == std_ui.KEY_DELETE) {
                openRemoveConfirm(s, ev.now_ms);
                return true;
            }
            if (ev.code == std_ui.KEY_ENTER) {
                openSelectedBook(s);
                return true;
            }
            if (libTableNav(s, ev.code)) return true;
            const ch = eventChar(&ev);
            if (ch != 0 and handleLibraryChar(s, ch)) return true;
            return false;
        }
        if (s.view == ui.VIEW_READER) {
            if (ctrlDown(&ev) and isLetter(ev.code, 108)) {
                backToLibrary(s);
                return true;
            }
            if (ctrlDown(&ev)) return false;
            if (ev.code == 32 or ev.code == std_ui_keys.KEY_PGDN or ev.code == std_ui.KEY_RIGHT or ev.code == std_ui.KEY_DOWN) {
                return pagerNext(s);
            }
            if (ev.code == std_ui_keys.KEY_PGUP or ev.code == std_ui.KEY_LEFT or ev.code == std_ui.KEY_UP) {
                return pagerPrev(s);
            }
            if (ev.code == std_ui.KEY_HOME) {
                pagerHome(s);
                return true;
            }
            if (ev.code == std_ui.KEY_END) {
                pagerEnd(s);
                return true;
            }
            if (ev.code == std_ui.KEY_ENTER) return true;
            const ch = eventChar(&ev);
            if (ch != 0 and handleReaderChar(s, ch)) return true;
            return false;
        }
        return false;
    }
    if (ev.kind == .char) {
        if (s.view == ui.VIEW_LIBRARY) {
            if (s.lib_search_mode) {
                if (ev.ch == 8 or ev.ch == 127) {
                    searchBackspace(s);
                } else if (ev.ch == 13) {
                    s.lib_search_mode = false;
                } else {
                    searchAppend(s, ev.ch);
                }
                return true;
            }
            if (ev.ch == 127) {
                openRemoveConfirm(s, ev.now_ms);
                return true;
            }
            if (handleLibraryChar(s, ev.ch)) return true;
            return false;
        }
        if (s.view == ui.VIEW_READER) {
            if (ev.ch == 12 or ev.ch == 27) return false;
            if (handleReaderChar(s, ev.ch)) return true;
            return false;
        }
        return false;
    }
    if (ev.kind == .mouse_down or ev.kind == .mouse_up or ev.kind == .mouse_move or ev.kind == .wheel) {
        if (s.modal != ui.MODAL_NONE) {
            handleModalEvent(s, &ev);
            return true;
        }
        _ = std_ui.uiHandle(&s.ui, &ev);
        return true;
    }
    if (ev.kind == .resize) {
        _ = std_ui.uiHandle(&s.ui, &ev);
        if (s.view == ui.VIEW_READER) resizeReader(s);
        return true;
    }
    if (ev.kind == .focus_in or ev.kind == .focus_out or ev.kind == .command) {
        return std_ui.uiHandle(&s.ui, &ev);
    }
    return false;
}
