// ui.zig — z98epub 100x40 library + paginated reader UI state, models, and
// rendering over the frozen std_ui/std_flow contract and A5 library/book store.
//
// Every visible cell is painted by std_ui widgets into the semantic Cell buffer
// (no gfxDumpGrid). Library: row0 header, row1 table columns title/author/size/
// progress, rows2..37 virtual book table, row38 status/notice, row39 hints.
// Reader: row0 "title · chapter", row1 inline notice/separator, rows2..37
// paginated std_ui pager (one page index change per turn; no re-layout), row38
// progress/percent/chapter/page, row39 hints. Modals: F1 key map, import path,
// import progress, TOC tree, bookmark add/list, goto/search prompt, search
// results, destructive remove confirm.

const std_ui = @import("std_ui.zig");
const std_ui_keys = @import("std_ui_keys.zig");
const std_arena = @import("std_arena.zig");
const std_flow = @import("std_flow.zig");
const book = @import("book.zig");
const library = @import("library.zig");
const ui_app = @import("../common/ui_app.zig");

pub const COLS: u32 = 100;
pub const ROWS: u32 = 40;
pub const VIEW_LIBRARY: u8 = 0;
pub const VIEW_READER: u8 = 1;

pub const MEASURE_DEFAULT: u16 = 76;
pub const MEASURE_MIN: u16 = 40;
pub const MEASURE_MAX: u16 = 96;
pub const MEASURE_STEP: u16 = 4;
pub const MAP_MEASURE: u16 = MEASURE_DEFAULT;

pub const MAX_BOOKS: usize = library.MAX_BOOKS;
pub const MAX_TOC: usize = book.MAX_TOC;
pub const MAX_CHAPTERS: usize = book.MAX_CHAPTERS;
pub const MAX_BOOKMARKS: usize = book.MAX_BOOKMARKS;
pub const MAX_SEARCH_RESULTS: usize = 64;
pub const SEARCH_SNIPPET_CAP: usize = 48;
pub const SEARCH_POOL_CAP: usize = MAX_SEARCH_RESULTS * SEARCH_SNIPPET_CAP;

pub const META_ARENA_BYTES: usize = 192 * 1024;
pub const IO_ARENA_BYTES: usize = 256 * 1024;
pub const PRODUCTION_WORK_ARENA_BYTES: usize = library.WORK_ARENA_BYTES;

pub const BASE_CAP: usize = 512;
pub const PATH_CAP: usize = 512;
pub const SEARCH_CAP: usize = 128;
pub const PROMPT_CAP: usize = 128;
pub const BM_LABEL_CAP: usize = 128;
pub const NOTICE_CAP: usize = 192;
pub const TITLE_CAP: usize = 256;
pub const CHAPTER_LABEL_CAP: usize = 192;
pub const STATUS_CAP: usize = 192;
pub const LIB_HINT_TEXT: []const u8 = "[Enter] open [Ctrl+I] import [Del] remove [/] search [F1] keys";
pub const RDR_HINT_TEXT: []const u8 = "[Space/PgDn] next [PgUp] prev [t] contents [b] bookmark [Ctrl+L] library";
pub const EMPTY_LIB_TEXT: []const u8 = "No books. Ctrl+I to import.";
pub const EMPTY_SEARCH_TEXT: []const u8 = "No matches. Esc clears search.";
pub const EMPTY_CHAPTER_TEXT: []const u8 = "Empty chapter. Ctrl+L library.";

pub const MODAL_NONE: u8 = 0;
pub const MODAL_HELP: u8 = 1;
pub const MODAL_CONFIRM: u8 = 2;
pub const MODAL_IMPORT: u8 = 3;
pub const MODAL_IMPPROG: u8 = 4;
pub const MODAL_TOC: u8 = 5;
pub const MODAL_BM_ADD: u8 = 6;
pub const MODAL_BM_LIST: u8 = 7;
pub const MODAL_PROMPT: u8 = 8;
pub const MODAL_SRESULTS: u8 = 9;

pub const PROMPT_GOTO: u8 = 1;
pub const PROMPT_SEARCH: u8 = 2;

pub const CONFIRM_REMOVE: u8 = 1;

// Widget ids (background).
pub const W_LIB_HEADER: u16 = 1;
pub const W_LIB_TABLE: u16 = 2;
pub const W_LIB_STATUS: u16 = 3;
pub const W_LIB_EMPTY: u16 = 4;
pub const W_LIB_HINT: u16 = 5;
pub const W_RDR_HEADER: u16 = 6;
pub const W_RDR_NOTICE: u16 = 7;
pub const W_RDR_PAGER: u16 = 8;
pub const W_RDR_EMPTY: u16 = 9;
pub const W_RDR_PROGRESS: u16 = 10;
pub const W_RDR_HINT: u16 = 11;

// Help group.
pub const W_HELP: u16 = 20;
pub const W_HELP_TITLE: u16 = 21;
pub const W_HELP_KEYS1: u16 = 22;
pub const W_HELP_KEYS2: u16 = 23;
pub const W_HELP_KEYS3: u16 = 24;
pub const W_HELP_KEYS4: u16 = 25;
pub const W_HELP_MODAL: u16 = 26;
pub const W_HELP_LEG1: u16 = 27;
pub const W_HELP_LEG2: u16 = 28;
pub const W_HELP_CLOSE: u16 = 29;

// Confirm group.
pub const W_CONFIRM: u16 = 31;
pub const W_CONFIRM_TITLE: u16 = 32;
pub const W_CONFIRM_MSG: u16 = 33;
pub const W_CONFIRM_OK: u16 = 34;
pub const W_CONFIRM_CANCEL: u16 = 35;

// Import path group.
pub const W_IMPORT: u16 = 40;
pub const W_IMPORT_TITLE: u16 = 41;
pub const W_IMPORT_PATH: u16 = 42;
pub const W_IMPORT_LINE: u16 = 43;
pub const W_IMPORT_OK: u16 = 44;
pub const W_IMPORT_CANCEL: u16 = 45;

// Import progress group.
pub const W_IMPPROG: u16 = 47;
pub const W_IMPPROG_TITLE: u16 = 48;
pub const W_IMPPROG_BAR: u16 = 49;
pub const W_IMPPROG_LINE: u16 = 50;
pub const W_IMPPROG_CANCEL: u16 = 51;

// TOC tree group.
pub const W_TOC: u16 = 53;
pub const W_TOC_TITLE: u16 = 54;
pub const W_TOC_TREE: u16 = 55;
pub const W_TOC_LINE: u16 = 56;
pub const W_TOC_CLOSE: u16 = 57;

// Bookmark add group.
pub const W_BMADD: u16 = 60;
pub const W_BMADD_TITLE: u16 = 61;
pub const W_BMADD_EDIT: u16 = 62;
pub const W_BMADD_LINE: u16 = 63;
pub const W_BMADD_OK: u16 = 64;
pub const W_BMADD_CANCEL: u16 = 65;

// Bookmark list group.
pub const W_BMLIST: u16 = 67;
pub const W_BMLIST_TITLE: u16 = 68;
pub const W_BMLIST_ITEMS: u16 = 69;
pub const W_BMLIST_LINE: u16 = 70;

// Prompt group (goto/search).
pub const W_PROMPT: u16 = 72;
pub const W_PROMPT_TITLE: u16 = 73;
pub const W_PROMPT_EDIT: u16 = 74;
pub const W_PROMPT_LINE: u16 = 75;
pub const W_PROMPT_OK: u16 = 76;
pub const W_PROMPT_CANCEL: u16 = 77;

// Search results group.
pub const W_SRESULTS: u16 = 79;
pub const W_SRESULTS_TITLE: u16 = 80;
pub const W_SRESULTS_ITEMS: u16 = 81;
pub const W_SRESULTS_LINE: u16 = 82;

pub const SearchResult = struct {
    chapter: u32,
    offset: u32,
    snippet_off: u16,
    snippet_len: u16,
};

pub const ImportStatus = struct {
    state: u8,
    done: u32,
    total: u32,
    rate_bps: u32,
    err_code: u8,
    id_len: u8,
    id_buf: [32]u8,
};

pub const ImportOps = struct {
    ctx: *void,
    start_fn: fn (*void, []const u8) bool,
    poll_fn: fn (*void, *ImportStatus) void,
    cancel_fn: fn (*void) void,
};

pub const State = struct {
    ui: std_ui.Ui,
    arena: *std_arena.Arena,
    meta: std_arena.Arena,
    io: std_arena.Arena,
    transient_base: usize,
    base_buf: [BASE_CAP]u8,
    base_len: u16,
    view: u8,
    modal: u8,
    prompt_kind: u8,
    confirm_kind: u8,
    saved_focus: u16,
    pending_slot: u32,
    help: ui_app.HelpState,
    confirm: ui_app.ConfirmState,

    lib_items: []book.BookSummary,
    lib_totals: []i64,
    lib_view: [MAX_BOOKS]u16,
    lib_view_len: u32,
    lib_search_mode: bool,
    lib_search_buf: [SEARCH_CAP]u8,
    lib_search_len: u16,
    table: std_ui.TableModel,

    book_open: bool,
    book_slot: u32,
    book_rec: book.BookRecord,
    chapter_idx: u32,
    chapter_count: u32,
    chapter_doc: std_flow.Doc,
    chapter_bytes: []const u8,
    lines: []const std_flow.Line,
    canon_lines: []const std_flow.Line,
    pages: []const std_flow.PageRange,
    page_canonical: []const u32,
    pager: std_ui.PagerModel,
    canonical_local: u32,
    measure: u16,
    pager_rows: u16,
    chapter_builds: u32,
    layout_builds: u32,
    paginate_builds: u32,
    chapter_starts: [MAX_CHAPTERS]i64,
    chapter_lens: [MAX_CHAPTERS]u32,
    chapter_valid: [MAX_CHAPTERS]u8,
    map_count: u32,
    map_total: i64,
    map_measure: u16,

    toc_tree: std_ui.TreeModel,
    toc_view: [MAX_TOC]u16,
    toc_view_len: u32,
    toc_collapsed: [MAX_TOC / 8]u8,

    search_results: [MAX_SEARCH_RESULTS]SearchResult,
    search_result_count: u32,
    search_pool: [SEARCH_POOL_CAP]u8,
    search_pool_len: u16,

    import_ops: ImportOps,
    import_status: ImportStatus,
    importing: bool,
    progress_model: std_ui.ProgressModel,

    import_path_buf: [PATH_CAP]u8,
    prompt_input_buf: [PROMPT_CAP]u8,
    bm_label_buf: [BM_LABEL_CAP]u8,

    notice_buf: [NOTICE_CAP]u8,
    notice_len: u16,
    notice_is_error: bool,
    modal_line_buf: [NOTICE_CAP]u8,
    confirm_msg_buf: [ui_app.CONFIRM_TEXT_MAX]u8,
    header_buf: [TITLE_CAP]u8,
    header_len: u16,
    chapter_label_buf: [CHAPTER_LABEL_CAP]u8,
    chapter_label_len: u16,
    status_buf: [STATUS_CAP]u8,
    status_len: u16,
    progress_label_buf: [NOTICE_CAP]u8,
    bmlist_hint_buf: [NOTICE_CAP]u8,
    bmlist_hint_len: u16,
    sr_hint_buf: [NOTICE_CAP]u8,
    sr_hint_len: u16,
    theme_ctx: *void,
    theme_cycle_fn: fn (*void) bool,
    now_ms: u32,
    quit_requested: bool,
    progress_dirty: bool,

    item_lib_header: std_ui.ItemSource,
    item_lib_status: std_ui.ItemSource,
    item_lib_hint: std_ui.ItemSource,
    item_rdr_header: std_ui.ItemSource,
    item_rdr_notice: std_ui.ItemSource,
    item_rdr_progress: std_ui.ItemSource,
    item_rdr_hint: std_ui.ItemSource,
    item_bmlist: std_ui.ItemSource,
    item_sresults: std_ui.ItemSource,
};

var g_empty_summaries: [0]book.BookSummary = undefined;
var g_empty_totals: [0]i64 = undefined;
var g_empty_lines: [0]std_flow.Line = undefined;
var g_empty_pages: [0]std_flow.PageRange = undefined;
var g_empty_u32: [0]u32 = undefined;
var g_empty_blocks: [0]std_flow.Block = undefined;
var g_empty_links: [0]std_flow.Link = undefined;
var g_empty_toc: [0]book.TocEntry = undefined;
var g_empty_bms: [0]book.Bookmark = undefined;

fn noopEvent(ctx: *void, id: u16, ev: *const std_ui.UiEvent) bool {
    _ = ctx;
    _ = id;
    _ = ev;
    return false;
}

fn noopProgressCancel(ctx: *void) void {
    _ = ctx;
}

fn noopThemeCycle(ctx: *void) bool {
    _ = ctx;
    return false;
}

pub fn copyBytes(dst: []u8, src: []const u8) usize {
    var n = src.len;
    if (n > dst.len) n = dst.len;
    var i: usize = 0;
    while (i < n) : (i += 1) dst[i] = src[i];
    return n;
}

pub fn eqBytes(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (a[i] != b[i]) return false;
    }
    return true;
}

pub fn appendStrTo(buf: []u8, at: *usize, s: []const u8) void {
    var i: usize = 0;
    while (i < s.len and at.* < buf.len) : (i += 1) {
        buf[at.*] = s[i];
        at.* += 1;
    }
}

pub fn appendU32To(buf: []u8, at: *usize, v0: u32) void {
    var tmp: [12]u8 = undefined;
    var n: usize = 0;
    var v = v0;
    if (v == 0) {
        tmp[0] = '0';
        n = 1;
    } else {
        while (v > 0) : (v /= 10) {
            tmp[n] = @intCast(u8, '0' + v % 10);
            n += 1;
        }
    }
    var i: usize = 0;
    while (i < n and at.* < buf.len) : (i += 1) {
        buf[at.*] = tmp[n - 1 - i];
        at.* += 1;
    }
}

fn appendI64To(buf: []u8, at: *usize, v0: i64) void {
    var v = v0;
    if (v < 0) {
        appendStrTo(buf, at, "-");
        v = -v;
    }
    appendU32To(buf, at, @intCast(u32, v));
}

pub fn appendDot(buf: []u8, at: *usize) void {
    if (at.* + 2 <= buf.len) {
        buf[at.*] = 0xC2;
        buf[at.* + 1] = 0xB7;
        at.* += 2;
    }
}

fn fillCells(cells: []std_ui.Cell, fg: u8, bg: u8) void {
    var i: usize = 0;
    while (i < cells.len) : (i += 1) {
        cells[i] = std_ui.Cell{ .ch = ' ', .fg = fg, .bg = bg, .attr = 0 };
    }
}

fn putTextCells(cells: []std_ui.Cell, start: usize, width: usize, text: []const u8, fg: u8, bg: u8) usize {
    var i: usize = 0;
    var col: usize = 0;
    while (i < text.len and col < width and start + col < cells.len) {
        const b = text[i];
        i += 1;
        var ch: u8 = '?';
        if (b < 0x80) {
            if (b >= 32 and b <= 126) {
                ch = b;
            } else if (b == '\t' or b == '\n' or b == '\r') {
                ch = ' ';
            } else {
                ch = ' ';
            }
        } else if (b == 0xC2 and i < text.len and text[i] == 0xB7) {
            i += 1;
            ch = 0xB7;
        } else if (b == 0xE2 and i + 1 < text.len and text[i] == 0x80 and text[i + 1] == 0x94) {
            i += 2;
            ch = 0x97;
        } else {
            while (i < text.len and (text[i] & 0xC0) == 0x80) : (i += 1) {}
            ch = '?';
        }
        cells[start + col] = std_ui.Cell{ .ch = ch, .fg = fg, .bg = bg, .attr = 0 };
        col += 1;
    }
    return col;
}

fn textWidth(text: []const u8) usize {
    var n: usize = 0;
    var i: usize = 0;
    while (i < text.len) {
        const b = text[i];
        i += 1;
        if (b == 0xC2 and i < text.len and text[i] == 0xB7) {
            i += 1;
            n += 1;
        } else if (b == 0xE2 and i + 1 < text.len and text[i] == 0x80 and text[i + 1] == 0x94) {
            i += 2;
            n += 1;
        } else if ((b & 0xC0) != 0x80) {
            n += 1;
        }
    }
    return n;
}

fn putField(cells: []std_ui.Cell, start: usize, width: usize, text: []const u8, fg: u8, bg: u8) void {
    if (width == 0 or start >= cells.len) return;
    if (textWidth(text) <= width) {
        _ = putTextCells(cells, start, width, text, fg, bg);
        return;
    }
    var keep = width;
    if (width >= 3) keep = width - 3;
    _ = putTextCells(cells, start, keep, text, fg, bg);
    if (width >= 3) {
        _ = putTextCells(cells, start + keep, 3, "...", fg, bg);
    }
}

fn emitRowText(cells: []std_ui.Cell, text: []const u8, fg: u8, bg: u8) u32 {
    fillCells(cells, fg, bg);
    _ = putTextCells(cells, 0, cells.len, text, fg, bg);
    return @intCast(u32, cells.len);
}

fn oneCountFn(ctx: *void) u32 {
    _ = ctx;
    return 1;
}

fn tokenText() u8 {
    return @enumToInt(std_ui.ThemeToken.text);
}
fn tokenMuted() u8 {
    return @enumToInt(std_ui.ThemeToken.muted);
}
fn tokenPanel() u8 {
    return @enumToInt(std_ui.ThemeToken.panel);
}
fn tokenSurface() u8 {
    return @enumToInt(std_ui.ThemeToken.surface);
}
fn tokenSelect() u8 {
    return @enumToInt(std_ui.ThemeToken.select);
}
fn tokenAccent3() u8 {
    return @enumToInt(std_ui.ThemeToken.accent3);
}
fn tokenAttention() u8 {
    return @enumToInt(std_ui.ThemeToken.attention);
}
fn tokenStatus() u8 {
    return @enumToInt(std_ui.ThemeToken.status);
}

fn formatSize(bytes: u64, out_buf: []u8) usize {
    var at: usize = 0;
    if (bytes >= 1024 * 1024) {
        const tenths: u64 = (bytes * 10 + 524288) / 1048576;
        appendU32To(out_buf, &at, @intCast(u32, tenths / 10));
        if (tenths % 10 != 0 and at < out_buf.len) {
            out_buf[at] = '.';
            at += 1;
            if (at < out_buf.len) {
                out_buf[at] = @intCast(u8, '0' + (tenths % 10));
                at += 1;
            }
        }
        appendStrTo(out_buf, &at, "M");
        return at;
    }
    if (bytes >= 1024) {
        const k: u64 = (bytes + 1023) / 1024;
        appendU32To(out_buf, &at, @intCast(u32, k));
        appendStrTo(out_buf, &at, "K");
        return at;
    }
    appendU32To(out_buf, &at, @intCast(u32, bytes));
    appendStrTo(out_buf, &at, "B");
    return at;
}

fn progressPercent(progress: i64, total: i64, percent_out: *u32) bool {
    if (total <= 0 or progress <= 0) {
        percent_out.* = 0;
        return false;
    }
    if (progress >= total) {
        percent_out.* = 100;
        return true;
    }
    const p: i64 = (progress * 100) / total;
    percent_out.* = @intCast(u32, p);
    return true;
}

fn putPercentText(cells: []std_ui.Cell, start: usize, pct: u32, fg: u8, bg: u8) void {
    var tmp: [8]u8 = undefined;
    var at: usize = 0;
    appendU32To(tmp[0..], &at, pct);
    if (at < tmp.len) {
        tmp[at] = '%';
        at += 1;
    }
    _ = putTextCells(cells, start, 5, tmp[0..at], fg, bg);
}

fn libTableCountFn(ctx: *void) u32 {
    const s: *State = @ptrCast(*State, ctx);
    return s.lib_view_len;
}

fn libTableRenderFn(ctx: *void, row: u32, cells: []std_ui.Cell) u32 {
    const s: *State = @ptrCast(*State, ctx);
    if (row >= s.lib_view_len) return 0;
    const vi: usize = @intCast(usize, row);
    const gi: usize = @intCast(usize, s.lib_view[vi]);
    if (gi >= s.lib_items.len) return 0;
    const item = &s.lib_items[gi];
    fillCells(cells, tokenText(), tokenPanel());
    putField(cells, 0, 30, item.title, tokenText(), tokenPanel());
    putField(cells, 30, 20, item.author, tokenAccent3(), tokenPanel());
    var sbuf: [16]u8 = undefined;
    const sn = formatSize(item.size, sbuf[0..]);
    putField(cells, 50, 8, sbuf[0..sn], tokenText(), tokenPanel());
    var total: i64 = 0;
    if (gi < s.lib_totals.len) total = s.lib_totals[gi];
    var pct: u32 = 0;
    _ = progressPercent(item.progress, total, &pct);
    var filled: usize = @intCast(usize, (pct * 8 + 50) / 100);
    if (filled > 8) filled = 8;
    var k: usize = 0;
    while (k < 8) : (k += 1) {
        if (58 + k < cells.len) {
            if (k < filled) {
                cells[58 + k] = std_ui.Cell{ .ch = 0xB2, .fg = tokenSelect(), .bg = tokenPanel(), .attr = 0 };
            } else {
                cells[58 + k] = std_ui.Cell{ .ch = 0xB0, .fg = tokenMuted(), .bg = tokenPanel(), .attr = 0 };
            }
        }
    }
    putPercentText(cells, 68, pct, tokenText(), tokenPanel());
    return @intCast(u32, cells.len);
}

fn libHeaderRenderFn(ctx: *void, row: u32, cells: []std_ui.Cell) u32 {
    _ = row;
    const s: *State = @ptrCast(*State, ctx);
    fillCells(cells, tokenText(), tokenPanel());
    var at: usize = 0;
    appendStrTo(s.header_buf[0..], &at, "Library - ");
    appendU32To(s.header_buf[0..], &at, @intCast(u32, s.lib_items.len));
    appendStrTo(s.header_buf[0..], &at, " books");
    s.header_len = @intCast(u16, at);
    _ = putTextCells(cells, 0, cells.len, s.header_buf[0..at], tokenText(), tokenPanel());
    const right: []const u8 = "[Ctrl+I] import";
    if (cells.len > right.len) {
        _ = putTextCells(cells, cells.len - right.len, cells.len, right, tokenStatus(), tokenPanel());
    }
    return @intCast(u32, cells.len);
}

fn libStatusRenderFn(ctx: *void, row: u32, cells: []std_ui.Cell) u32 {
    _ = row;
    const s: *State = @ptrCast(*State, ctx);
    if (s.notice_len > 0) {
        const fg: u8 = if (s.notice_is_error) tokenAttention() else tokenStatus();
        const bg: u8 = if (s.notice_is_error) tokenSurface() else tokenPanel();
        return emitRowText(cells, s.notice_buf[0..@intCast(usize, s.notice_len)], fg, bg);
    }
    if (s.lib_search_mode) {
        var at: usize = 0;
        appendStrTo(s.status_buf[0..], &at, "Search: ");
        appendStrTo(s.status_buf[0..], &at, s.lib_search_buf[0..@intCast(usize, s.lib_search_len)]);
        s.status_len = @intCast(u16, at);
        return emitRowText(cells, s.status_buf[0..at], tokenText(), tokenPanel());
    }
    var inprog: u32 = 0;
    var i: usize = 0;
    while (i < s.lib_items.len) : (i += 1) {
        if (s.lib_items[i].progress > 0) inprog += 1;
    }
    var at2: usize = 0;
    appendU32To(s.status_buf[0..], &at2, @intCast(u32, s.lib_items.len));
    appendStrTo(s.status_buf[0..], &at2, " books ");
    appendDot(s.status_buf[0..], &at2);
    appendStrTo(s.status_buf[0..], &at2, " ");
    appendU32To(s.status_buf[0..], &at2, inprog);
    appendStrTo(s.status_buf[0..], &at2, " in progress");
    s.status_len = @intCast(u16, at2);
    return emitRowText(cells, s.status_buf[0..at2], tokenText(), tokenPanel());
}

fn libHintRenderFn(ctx: *void, row: u32, cells: []std_ui.Cell) u32 {
    _ = row;
    _ = ctx;
    return emitRowText(cells, LIB_HINT_TEXT, tokenMuted(), tokenPanel());
}

fn rdrHeaderRenderFn(ctx: *void, row: u32, cells: []std_ui.Cell) u32 {
    _ = row;
    const s: *State = @ptrCast(*State, ctx);
    fillCells(cells, tokenText(), tokenPanel());
    var at: usize = 0;
    const title: []const u8 = if (s.book_open and s.book_rec.title.len > 0) s.book_rec.title else "(untitled)";
    appendStrTo(s.header_buf[0..], &at, title);
    appendStrTo(s.header_buf[0..], &at, " ");
    appendDot(s.header_buf[0..], &at);
    appendStrTo(s.header_buf[0..], &at, " ");
    appendStrTo(s.header_buf[0..], &at, s.chapter_label_buf[0..@intCast(usize, s.chapter_label_len)]);
    s.header_len = @intCast(u16, at);
    _ = putTextCells(cells, 0, cells.len, s.header_buf[0..at], tokenText(), tokenPanel());
    return @intCast(u32, cells.len);
}

fn rdrNoticeRenderFn(ctx: *void, row: u32, cells: []std_ui.Cell) u32 {
    _ = row;
    const s: *State = @ptrCast(*State, ctx);
    if (s.notice_len > 0) {
        if (s.notice_is_error) {
            return emitRowText(cells, s.notice_buf[0..@intCast(usize, s.notice_len)], tokenAttention(), tokenSurface());
        }
        return emitRowText(cells, s.notice_buf[0..@intCast(usize, s.notice_len)], tokenStatus(), tokenPanel());
    }
    fillCells(cells, tokenMuted(), tokenPanel());
    var i: usize = 0;
    while (i < cells.len) : (i += 1) cells[i].ch = '-';
    return @intCast(u32, cells.len);
}

fn rdrProgressRenderFn(ctx: *void, row: u32, cells: []std_ui.Cell) u32 {
    _ = row;
    const s: *State = @ptrCast(*State, ctx);
    fillCells(cells, tokenText(), tokenPanel());
    var global: i64 = 0;
    if (s.book_open and s.chapter_idx < s.map_count) {
        global = s.chapter_starts[s.chapter_idx] + @intCast(i64, s.canonical_local);
    }
    var pct: u32 = 0;
    _ = progressPercent(global, s.map_total, &pct);
    var filled: usize = @intCast(usize, (pct * 20 + 50) / 100);
    if (filled > 20) filled = 20;
    var k: usize = 0;
    while (k < 20 and k < cells.len) : (k += 1) {
        if (k < filled) {
            cells[k] = std_ui.Cell{ .ch = 0xB2, .fg = tokenSurface(), .bg = tokenSelect(), .attr = 0 };
        } else {
            cells[k] = std_ui.Cell{ .ch = 0xB0, .fg = tokenMuted(), .bg = tokenPanel(), .attr = 0 };
        }
    }
    var at: usize = 0;
    if (22 < cells.len) {
        appendU32To(s.status_buf[0..], &at, pct);
        appendStrTo(s.status_buf[0..], &at, "%   ch ");
        appendU32To(s.status_buf[0..], &at, s.chapter_idx + 1);
        appendStrTo(s.status_buf[0..], &at, "/");
        appendU32To(s.status_buf[0..], &at, s.chapter_count);
        appendStrTo(s.status_buf[0..], &at, "   page ");
        if (s.pages.len == 0) {
            appendStrTo(s.status_buf[0..], &at, "0/0");
        } else {
            appendU32To(s.status_buf[0..], &at, s.pager.page_index + 1);
            appendStrTo(s.status_buf[0..], &at, "/");
            appendU32To(s.status_buf[0..], &at, @intCast(u32, s.pages.len));
        }
        s.status_len = @intCast(u16, at);
        _ = putTextCells(cells, 22, cells.len - 22, s.status_buf[0..at], tokenText(), tokenPanel());
    }
    return @intCast(u32, cells.len);
}

fn rdrHintRenderFn(ctx: *void, row: u32, cells: []std_ui.Cell) u32 {
    _ = row;
    _ = ctx;
    return emitRowText(cells, RDR_HINT_TEXT, tokenMuted(), tokenPanel());
}

fn bmlistCountFn(ctx: *void) u32 {
    const s: *State = @ptrCast(*State, ctx);
    if (!s.book_open) return 0;
    return @intCast(u32, s.book_rec.bookmarks.len);
}

fn bmlistRenderFn(ctx: *void, row: u32, cells: []std_ui.Cell) u32 {
    const s: *State = @ptrCast(*State, ctx);
    if (!s.book_open) return 0;
    const bi: usize = @intCast(usize, row);
    if (bi >= s.book_rec.bookmarks.len) return 0;
    const bm = &s.book_rec.bookmarks[bi];
    fillCells(cells, tokenText(), tokenPanel());
    putField(cells, 0, cells.len, bm.label, tokenText(), tokenPanel());
    return @intCast(u32, cells.len);
}

fn sresultsCountFn(ctx: *void) u32 {
    const s: *State = @ptrCast(*State, ctx);
    return s.search_result_count;
}

fn sresultsRenderFn(ctx: *void, row: u32, cells: []std_ui.Cell) u32 {
    const s: *State = @ptrCast(*State, ctx);
    if (row >= s.search_result_count) return 0;
    const r = &s.search_results[@intCast(usize, row)];
    fillCells(cells, tokenText(), tokenPanel());
    var prefix: [32]u8 = undefined;
    var at: usize = 0;
    appendStrTo(prefix[0..], &at, "ch ");
    appendU32To(prefix[0..], &at, r.chapter + 1);
    appendStrTo(prefix[0..], &at, ": ");
    _ = putTextCells(cells, 0, cells.len, prefix[0..at], tokenAccent3(), tokenPanel());
    var snip: []const u8 = "";
    const off: usize = @intCast(usize, r.snippet_off);
    const len: usize = @intCast(usize, r.snippet_len);
    if (off + len <= s.search_pool.len) snip = s.search_pool[off .. off + len];
    _ = putTextCells(cells, at, cells.len, snip, tokenText(), tokenPanel());
    return @intCast(u32, cells.len);
}

// --- TOC tree source --------------------------------------------------------

fn bitMask(bit: usize) u8 {
    const masks = [_]u8{ 1, 2, 4, 8, 16, 32, 64, 128 };
    return masks[bit % 8];
}

fn tocCollapsed(s: *State, idx: u32) bool {
    const i: usize = @intCast(usize, idx);
    if (i >= MAX_TOC) return false;
    return (s.toc_collapsed[i / 8] & bitMask(i % 8)) != 0;
}

fn tocSetCollapsed(s: *State, idx: u32, col: bool) void {
    const i: usize = @intCast(usize, idx);
    if (i >= MAX_TOC) return;
    const mask = bitMask(i % 8);
    if (col) {
        s.toc_collapsed[i / 8] = s.toc_collapsed[i / 8] | mask;
    } else {
        s.toc_collapsed[i / 8] = s.toc_collapsed[i / 8] & (255 - mask);
    }
}

pub fn rebuildTocView(s: *State) void {
    s.toc_view_len = 0;
    if (!s.book_open) return;
    var stack: [64]u32 = undefined;
    var stack_depth: u16 = 0;
    var i: usize = 0;
    while (i < s.book_rec.toc.len and s.toc_view_len < MAX_TOC) : (i += 1) {
        const e = &s.book_rec.toc[i];
        var d: u16 = e.depth;
        if (d > 63) d = 63;
        while (stack_depth > d) stack_depth -= 1;
        var hidden = false;
        var k: u16 = 0;
        while (k < stack_depth) : (k += 1) {
            if (tocCollapsed(s, stack[@intCast(usize, k)])) hidden = true;
        }
        if (stack_depth < 64) {
            stack[@intCast(usize, stack_depth)] = @intCast(u32, i);
            stack_depth += 1;
        }
        if (!hidden) {
            s.toc_view[@intCast(usize, s.toc_view_len)] = @intCast(u16, i);
            s.toc_view_len += 1;
        }
    }
    if (s.toc_tree.selected >= s.toc_view_len) {
        s.toc_tree.selected = if (s.toc_view_len > 0) s.toc_view_len - 1 else 0;
    }
}

fn tocEntryAt(s: *State, row: u32) ?usize {
    if (row >= s.toc_view_len) return null;
    const idx: usize = @intCast(usize, s.toc_view[@intCast(usize, row)]);
    if (idx >= s.book_rec.toc.len) return null;
    return idx;
}

fn tocRowCountFn(ctx: *void) u32 {
    const s: *State = @ptrCast(*State, ctx);
    return s.toc_view_len;
}

fn tocRenderRowFn(ctx: *void, row: u32, out_buf: []u8) std_ui.TreeError!u32 {
    const s: *State = @ptrCast(*State, ctx);
    const idx = tocEntryAt(s, row) orelse return 0;
    const title = s.book_rec.toc[idx].title;
    var n = title.len;
    if (n > out_buf.len) n = out_buf.len;
    while (n > 0 and n < title.len and (title[n] & 0xC0) == 0x80) : (n -= 1) {}
    var i: usize = 0;
    while (i < n) : (i += 1) out_buf[i] = title[i];
    if (n == 0) {
        const fb: []const u8 = "(untitled)";
        var k: usize = 0;
        while (k < fb.len and k < out_buf.len) : (k += 1) out_buf[k] = fb[k];
        return @intCast(u32, k);
    }
    return @intCast(u32, n);
}

fn tocDepthFn(ctx: *void, row: u32) u32 {
    const s: *State = @ptrCast(*State, ctx);
    const idx = tocEntryAt(s, row) orelse return 0;
    return @intCast(u32, s.book_rec.toc[idx].depth);
}

fn tocHasChildrenFn(ctx: *void, row: u32) bool {
    const s: *State = @ptrCast(*State, ctx);
    const idx = tocEntryAt(s, row) orelse return false;
    if (idx + 1 >= s.book_rec.toc.len) return false;
    return s.book_rec.toc[idx + 1].depth > s.book_rec.toc[idx].depth;
}

fn tocExpandedFn(ctx: *void, row: u32) bool {
    const s: *State = @ptrCast(*State, ctx);
    const idx = tocEntryAt(s, row) orelse return false;
    return !tocCollapsed(s, @intCast(u32, idx));
}

fn tocToggleFn(ctx: *void, row: u32) void {
    const s: *State = @ptrCast(*State, ctx);
    const idx = tocEntryAt(s, row) orelse return;
    const cur = tocCollapsed(s, @intCast(u32, idx));
    tocSetCollapsed(s, @intCast(u32, idx), !cur);
    rebuildTocView(s);
}

fn makeTreeSource(s: *State) std_ui.TreeSource {
    return std_ui.TreeSource{
        .ctx = @ptrCast(*void, s),
        .row_count_fn = tocRowCountFn,
        .render_row_fn = tocRenderRowFn,
        .depth_fn = tocDepthFn,
        .has_children_fn = tocHasChildrenFn,
        .expanded_fn = tocExpandedFn,
        .toggle_fn = tocToggleFn,
    };
}

// --- widget construction ----------------------------------------------------

fn mkWidget(
    id: u16,
    parent: u16,
    kind: std_ui.WidgetKind,
    flags: u32,
    text: []const u8,
    edit_buf: []u8,
    items: *const std_ui.ItemSource,
    app_ptr: *void,
) std_ui.Widget {
    const cap = if (kind == .edit) edit_buf.len else 0;
    return std_ui.Widget{
        .id = id,
        .parent = parent,
        .kind = kind,
        .dock = .none,
        .want_w = 0,
        .want_h = 0,
        .x = 0,
        .y = 0,
        .w = 0,
        .h = 0,
        .flags = flags,
        .text = text,
        .edit_buf = if (kind == .edit) edit_buf else edit_buf[0..0],
        .edit_cap = cap,
        .items = items,
        .on_event = noopEvent,
        .app = app_ptr,
    };
}

fn buildWidgets(s: *State, out_w: []std_ui.Widget) usize {
    var n: usize = 0;
    const sp: *void = @ptrCast(*void, s);
    const hidden: u32 = 4;
    const empty_buf: []u8 = s.import_path_buf[0..0];
    out_w[n] = mkWidget(W_LIB_HEADER, 0, .list, 0, "", empty_buf, &s.item_lib_header, sp); n += 1;
    out_w[n] = mkWidget(W_LIB_TABLE, 0, .table, 1, "", empty_buf, &s.item_lib_header, @ptrCast(*void, &s.table)); n += 1;
    out_w[n] = mkWidget(W_LIB_STATUS, 0, .list, 0, "", empty_buf, &s.item_lib_status, sp); n += 1;
    out_w[n] = mkWidget(W_LIB_EMPTY, 0, .label, hidden, EMPTY_LIB_TEXT, empty_buf, &s.item_lib_status, sp); n += 1;
    out_w[n] = mkWidget(W_LIB_HINT, 0, .list, 0, "", empty_buf, &s.item_lib_hint, sp); n += 1;
    out_w[n] = mkWidget(W_RDR_HEADER, 0, .list, 0, "", empty_buf, &s.item_rdr_header, sp); n += 1;
    out_w[n] = mkWidget(W_RDR_NOTICE, 0, .list, 0, "", empty_buf, &s.item_rdr_notice, sp); n += 1;
    out_w[n] = mkWidget(W_RDR_PAGER, 0, .pager, 1, "", empty_buf, &s.item_rdr_header, @ptrCast(*void, &s.pager)); n += 1;
    out_w[n] = mkWidget(W_RDR_EMPTY, 0, .label, hidden, EMPTY_CHAPTER_TEXT, empty_buf, &s.item_rdr_header, sp); n += 1;
    out_w[n] = mkWidget(W_RDR_PROGRESS, 0, .list, 0, "", empty_buf, &s.item_rdr_progress, sp); n += 1;
    out_w[n] = mkWidget(W_RDR_HINT, 0, .list, 0, "", empty_buf, &s.item_rdr_hint, sp); n += 1;

    out_w[n] = mkWidget(W_HELP, 0, .panel, hidden, "", empty_buf, &s.item_lib_status, sp); n += 1;
    out_w[n] = mkWidget(W_HELP_TITLE, W_HELP, .label, hidden, "z98epub help  F1/Esc/Enter close", empty_buf, &s.item_lib_status, sp); n += 1;
    out_w[n] = mkWidget(W_HELP_KEYS1, W_HELP, .label, hidden, "Library: Enter open  Ctrl+I import  Del remove  / live search", empty_buf, &s.item_lib_status, sp); n += 1;
    out_w[n] = mkWidget(W_HELP_KEYS2, W_HELP, .label, hidden, "Reader: Space/PgDn/Right next  PgUp/Left prev  Home/End start/end", empty_buf, &s.item_lib_status, sp); n += 1;
    out_w[n] = mkWidget(W_HELP_KEYS3, W_HELP, .label, hidden, "        t contents  b bookmark  B bookmarks  g goto  / search  [ ] measure  Ctrl+L", empty_buf, &s.item_lib_status, sp); n += 1;
    out_w[n] = mkWidget(W_HELP_KEYS4, W_HELP, .label, hidden, "        1..9 follow link (internal jump / external copy URL)  Esc up/clear", empty_buf, &s.item_lib_status, sp); n += 1;
    out_w[n] = mkWidget(W_HELP_MODAL, W_HELP, .label, hidden, "Modals: TOC tree EPUB3/EPUB2, bookmark label, goto %, search results, import Cancel", empty_buf, &s.item_lib_status, sp); n += 1;
    out_w[n] = mkWidget(W_HELP_LEG1, W_HELP, .label, hidden, "Colour legend: surface panel text muted field ok warn status", empty_buf, &s.item_lib_status, sp); n += 1;
    out_w[n] = mkWidget(W_HELP_LEG2, W_HELP, .label, hidden, "alt link accent2 accent3 accent4 select attention bright", empty_buf, &s.item_lib_status, sp); n += 1;
    out_w[n] = mkWidget(W_HELP_CLOSE, W_HELP, .button, 1 | 8 | hidden, "Close (F1/Esc/Enter)", empty_buf, &s.item_lib_status, sp); n += 1;

    out_w[n] = mkWidget(W_CONFIRM, 0, .panel, hidden, "", empty_buf, &s.item_lib_status, sp); n += 1;
    out_w[n] = mkWidget(W_CONFIRM_TITLE, W_CONFIRM, .label, hidden, "Confirm", empty_buf, &s.item_lib_status, sp); n += 1;
    out_w[n] = mkWidget(W_CONFIRM_MSG, W_CONFIRM, .label, hidden, "", empty_buf, &s.item_lib_status, sp); n += 1;
    out_w[n] = mkWidget(W_CONFIRM_OK, W_CONFIRM, .button, 1 | hidden, "Remove", empty_buf, &s.item_lib_status, sp); n += 1;
    out_w[n] = mkWidget(W_CONFIRM_CANCEL, W_CONFIRM, .button, 1 | 8 | hidden, "Cancel", empty_buf, &s.item_lib_status, sp); n += 1;

    out_w[n] = mkWidget(W_IMPORT, 0, .panel, hidden, "", empty_buf, &s.item_lib_status, sp); n += 1;
    out_w[n] = mkWidget(W_IMPORT_TITLE, W_IMPORT, .label, hidden, "Import EPUB", empty_buf, &s.item_lib_status, sp); n += 1;
    out_w[n] = mkWidget(W_IMPORT_PATH, W_IMPORT, .edit, 1 | hidden, "", s.import_path_buf[0..], &s.item_lib_status, sp); n += 1;
    out_w[n] = mkWidget(W_IMPORT_LINE, W_IMPORT, .label, hidden, "Path to EPUB file", empty_buf, &s.item_lib_status, sp); n += 1;
    out_w[n] = mkWidget(W_IMPORT_OK, W_IMPORT, .button, 1 | 8 | hidden, "Import", empty_buf, &s.item_lib_status, sp); n += 1;
    out_w[n] = mkWidget(W_IMPORT_CANCEL, W_IMPORT, .button, 1 | hidden, "Cancel", empty_buf, &s.item_lib_status, sp); n += 1;

    out_w[n] = mkWidget(W_IMPPROG, 0, .panel, hidden, "", empty_buf, &s.item_lib_status, sp); n += 1;
    out_w[n] = mkWidget(W_IMPPROG_TITLE, W_IMPPROG, .label, hidden, "Importing", empty_buf, &s.item_lib_status, sp); n += 1;
    out_w[n] = mkWidget(W_IMPPROG_BAR, W_IMPPROG, .progress, hidden, "", empty_buf, &s.item_lib_status, @ptrCast(*void, &s.progress_model)); n += 1;
    out_w[n] = mkWidget(W_IMPPROG_LINE, W_IMPPROG, .label, hidden, "Reading archive...", empty_buf, &s.item_lib_status, sp); n += 1;
    out_w[n] = mkWidget(W_IMPPROG_CANCEL, W_IMPPROG, .button, 1 | 8 | hidden, "Cancel (Esc)", empty_buf, &s.item_lib_status, sp); n += 1;

    out_w[n] = mkWidget(W_TOC, 0, .panel, hidden, "", empty_buf, &s.item_lib_status, sp); n += 1;
    out_w[n] = mkWidget(W_TOC_TITLE, W_TOC, .label, hidden, "Contents", empty_buf, &s.item_lib_status, sp); n += 1;
    out_w[n] = mkWidget(W_TOC_TREE, W_TOC, .tree, 1 | hidden, "", empty_buf, &s.item_lib_status, @ptrCast(*void, &s.toc_tree)); n += 1;
    out_w[n] = mkWidget(W_TOC_LINE, W_TOC, .label, hidden, "Enter jump  Left/Right expand/collapse  Esc close", empty_buf, &s.item_lib_status, sp); n += 1;
    out_w[n] = mkWidget(W_TOC_CLOSE, W_TOC, .button, 1 | hidden, "Close", empty_buf, &s.item_lib_status, sp); n += 1;

    out_w[n] = mkWidget(W_BMADD, 0, .panel, hidden, "", empty_buf, &s.item_lib_status, sp); n += 1;
    out_w[n] = mkWidget(W_BMADD_TITLE, W_BMADD, .label, hidden, "Add Bookmark", empty_buf, &s.item_lib_status, sp); n += 1;
    out_w[n] = mkWidget(W_BMADD_EDIT, W_BMADD, .edit, 1 | hidden, "", s.bm_label_buf[0..], &s.item_lib_status, sp); n += 1;
    out_w[n] = mkWidget(W_BMADD_LINE, W_BMADD, .label, hidden, "Label", empty_buf, &s.item_lib_status, sp); n += 1;
    out_w[n] = mkWidget(W_BMADD_OK, W_BMADD, .button, 1 | 8 | hidden, "Add", empty_buf, &s.item_lib_status, sp); n += 1;
    out_w[n] = mkWidget(W_BMADD_CANCEL, W_BMADD, .button, 1 | hidden, "Cancel", empty_buf, &s.item_lib_status, sp); n += 1;

    out_w[n] = mkWidget(W_BMLIST, 0, .panel, hidden, "", empty_buf, &s.item_bmlist, sp); n += 1;
    out_w[n] = mkWidget(W_BMLIST_TITLE, W_BMLIST, .label, hidden, "Bookmarks", empty_buf, &s.item_bmlist, sp); n += 1;
    out_w[n] = mkWidget(W_BMLIST_ITEMS, W_BMLIST, .list, 1 | hidden, "", empty_buf, &s.item_bmlist, sp); n += 1;
    out_w[n] = mkWidget(W_BMLIST_LINE, W_BMLIST, .label, hidden, "", empty_buf, &s.item_bmlist, sp); n += 1;

    out_w[n] = mkWidget(W_PROMPT, 0, .panel, hidden, "", empty_buf, &s.item_lib_status, sp); n += 1;
    out_w[n] = mkWidget(W_PROMPT_TITLE, W_PROMPT, .label, hidden, "Go to percentage", empty_buf, &s.item_lib_status, sp); n += 1;
    out_w[n] = mkWidget(W_PROMPT_EDIT, W_PROMPT, .edit, 1 | hidden, "", s.prompt_input_buf[0..], &s.item_lib_status, sp); n += 1;
    out_w[n] = mkWidget(W_PROMPT_LINE, W_PROMPT, .label, hidden, "Percent 0-100", empty_buf, &s.item_lib_status, sp); n += 1;
    out_w[n] = mkWidget(W_PROMPT_OK, W_PROMPT, .button, 1 | 8 | hidden, "OK", empty_buf, &s.item_lib_status, sp); n += 1;
    out_w[n] = mkWidget(W_PROMPT_CANCEL, W_PROMPT, .button, 1 | hidden, "Cancel", empty_buf, &s.item_lib_status, sp); n += 1;

    out_w[n] = mkWidget(W_SRESULTS, 0, .panel, hidden, "", empty_buf, &s.item_sresults, sp); n += 1;
    out_w[n] = mkWidget(W_SRESULTS_TITLE, W_SRESULTS, .label, hidden, "Search results", empty_buf, &s.item_sresults, sp); n += 1;
    out_w[n] = mkWidget(W_SRESULTS_ITEMS, W_SRESULTS, .list, 1 | hidden, "", empty_buf, &s.item_sresults, sp); n += 1;
    out_w[n] = mkWidget(W_SRESULTS_LINE, W_SRESULTS, .label, hidden, "Enter jump  Esc close", empty_buf, &s.item_sresults, sp); n += 1;
    return n;
}

fn configureListItemStates(s: *State) void {
    var ids = [_]u16{ W_LIB_HEADER, W_LIB_STATUS, W_LIB_HINT, W_RDR_HEADER, W_RDR_NOTICE, W_RDR_PROGRESS, W_RDR_HINT };
    var k: usize = 0;
    while (k < ids.len) : (k += 1) {
        if (findWidgetIndex(s, ids[k])) |i| {
            s.ui.states[i].sel_index = -1;
            s.ui.states[i].top_index = 0;
        }
    }
}

pub fn setupWork(s: *State) void {
    s.arena.used = 0;
    const meta_raw = std_arena.alloc(s.arena, META_ARENA_BYTES) catch @panic("z98epub: work arena too small");
    s.meta = std_arena.init(meta_raw[0..META_ARENA_BYTES]);
    const io_raw = std_arena.alloc(s.arena, IO_ARENA_BYTES) catch @panic("z98epub: work arena too small");
    s.io = std_arena.init(io_raw[0..IO_ARENA_BYTES]);
    s.transient_base = s.arena.used;
}

pub fn resetTransient(s: *State) void {
    s.arena.used = s.transient_base;
}

pub fn findWidgetIndex(s: *State, id: u16) ?usize {
    var i: usize = 0;
    while (i < @intCast(usize, s.ui.widget_count)) : (i += 1) {
        if (s.ui.widgets[i].id == id) return i;
    }
    return null;
}

pub fn setWidgetText(s: *State, id: u16, text: []const u8) void {
    if (findWidgetIndex(s, id)) |i| {
        s.ui.widgets[i].text = text;
    }
}

pub fn setWidgetVisible(s: *State, id: u16, visible: bool) void {
    if (findWidgetIndex(s, id)) |i| {
        const fl = s.ui.widgets[i].flags;
        if (visible) {
            if ((fl & 4) != 0) s.ui.widgets[i].flags = fl - 4;
        } else {
            if ((fl & 4) == 0) s.ui.widgets[i].flags = fl | 4;
        }
    }
}

pub fn setGroupVisible(s: *State, lo: u16, hi: u16, visible: bool) void {
    var i: usize = 0;
    while (i < @intCast(usize, s.ui.widget_count)) : (i += 1) {
        const id = s.ui.widgets[i].id;
        if (id < lo or id > hi) continue;
        const fl = s.ui.widgets[i].flags;
        if (visible) {
            if ((fl & 4) != 0) s.ui.widgets[i].flags = fl - 4;
        } else {
            if ((fl & 4) == 0) s.ui.widgets[i].flags = fl | 4;
        }
    }
}

pub fn setFocusId(s: *State, id: u16) void {
    s.ui.focus = id;
    var i: usize = 0;
    while (i < std_ui.MAX_WIDGETS) : (i += 1) s.ui.states[i].focused = false;
    i = 0;
    while (i < @intCast(usize, s.ui.widget_count)) : (i += 1) {
        if (s.ui.widgets[i].id == id and (s.ui.widgets[i].flags & 1) != 0 and (s.ui.widgets[i].flags & 4) == 0) {
            s.ui.states[i].focused = true;
        }
    }
}

pub fn setEditText(s: *State, id: u16, text: []const u8) void {
    const idx = findWidgetIndex(s, id) orelse return;
    const w = &s.ui.widgets[idx];
    const st = &s.ui.states[idx];
    var n = text.len;
    if (n > w.edit_buf.len) n = w.edit_buf.len;
    var i: usize = 0;
    while (i < n) : (i += 1) w.edit_buf[i] = text[i];
    if (n < w.edit_buf.len) w.edit_buf[n] = 0;
    st.text_len = @intCast(i32, n);
    st.cursor = @intCast(i32, n);
    st.sel_anchor = @intCast(i32, n);
    st.gap_start = @intCast(i32, n);
    st.gap_end = @intCast(i32, n);
    st.scroll_x = 0;
}

pub fn extractEditText(s: *State, id: u16, out_buf: []u8) usize {
    const idx = findWidgetIndex(s, id) orelse return 0;
    const w = &s.ui.widgets[idx];
    const st = &s.ui.states[idx];
    var p: usize = 0;
    var i: i32 = 0;
    while (i < st.gap_start) : (i += 1) {
        if (p < out_buf.len) {
            out_buf[p] = w.edit_buf[@intCast(usize, i)];
            p += 1;
        }
    }
    i = st.gap_start;
    while (i < st.text_len) : (i += 1) {
        const off = st.gap_end + (i - st.gap_start);
        if (p < out_buf.len) {
            out_buf[p] = w.edit_buf[@intCast(usize, off)];
            p += 1;
        }
    }
    return p;
}

pub fn modalPush(s: *State, root: u16) bool {
    if (s.ui.modal_count >= 2) return false;
    s.ui.modals[@intCast(usize, s.ui.modal_count)] = root;
    s.ui.modal_count += 1;
    return true;
}

pub fn modalPop(s: *State) void {
    if (s.ui.modal_count == 0) return;
    s.ui.modal_count -= 1;
    s.ui.modals[@intCast(usize, s.ui.modal_count)] = 0;
}

pub fn modalIsOpen(s: *State) bool {
    return s.ui.modal_count > 0;
}

pub fn initState(s: *State, arena: *std_arena.Arena, backend: std_ui.UiBackend, base: []const u8) void {
    s.arena = arena;
    s.lib_items = g_empty_summaries[0..];
    s.lib_totals = g_empty_totals[0..];
    s.lib_view_len = 0;
    s.lib_search_mode = false;
    s.lib_search_len = 0;
    s.book_open = false;
    s.book_slot = 0;
    s.book_rec = book.BookRecord{
        .id = "",
        .hash = "",
        .title = "",
        .author = "",
        .size = 0,
        .chapter_count = 0,
        .progress = 0,
        .toc = g_empty_toc[0..],
        .bookmarks = g_empty_bms[0..],
    };
    s.chapter_idx = 0;
    s.chapter_count = 0;
    s.chapter_doc = std_flow.Doc{ .blocks = g_empty_blocks[0..], .links = g_empty_links[0..] };
    s.chapter_bytes = "";
    s.lines = g_empty_lines[0..];
    s.canon_lines = g_empty_lines[0..];
    s.pages = g_empty_pages[0..];
    s.page_canonical = g_empty_u32[0..];
    s.canonical_local = 0;
    s.measure = MEASURE_DEFAULT;
    s.pager_rows = 36;
    s.chapter_builds = 0;
    s.layout_builds = 0;
    s.paginate_builds = 0;
    s.map_count = 0;
    s.map_total = 0;
    s.map_measure = MAP_MEASURE;
    var mi: usize = 0;
    while (mi < MAX_CHAPTERS) : (mi += 1) {
        s.chapter_starts[mi] = 0;
        s.chapter_lens[mi] = 0;
        s.chapter_valid[mi] = 0;
    }
    s.toc_view_len = 0;
    var ti: usize = 0;
    while (ti < MAX_TOC / 8) : (ti += 1) s.toc_collapsed[ti] = 0;
    s.search_result_count = 0;
    s.search_pool_len = 0;
    s.importing = false;
    s.import_status.state = 0;
    s.import_status.done = 0;
    s.import_status.total = 0;
    s.import_status.rate_bps = 0;
    s.import_status.err_code = 0;
    s.import_status.id_len = 0;
    var ib: usize = 0;
    while (ib < 32) : (ib += 1) s.import_status.id_buf[ib] = 0;
    s.import_ops = ImportOps{
        .ctx = @ptrCast(*void, s),
        .start_fn = defaultImportStart,
        .poll_fn = defaultImportPoll,
        .cancel_fn = defaultImportCancel,
    };
    s.view = VIEW_LIBRARY;
    s.modal = MODAL_NONE;
    s.prompt_kind = 0;
    s.confirm_kind = 0;
    s.saved_focus = 0;
    s.pending_slot = 0;
    s.base_len = @intCast(u16, copyBytes(s.base_buf[0..], base));
    s.notice_len = 0;
    s.notice_is_error = false;
    s.notice_buf[0] = 0;
    s.modal_line_buf[0] = 0;
    s.confirm_msg_buf[0] = 0;
    s.header_len = 0;
    s.chapter_label_len = 0;
    s.chapter_label_buf[0] = 0;
    s.status_len = 0;
    s.progress_label_buf[0] = 0;
    s.bmlist_hint_buf[0] = 0;
    s.bmlist_hint_len = 0;
    s.sr_hint_buf[0] = 0;
    s.sr_hint_len = 0;
    s.theme_ctx = @ptrCast(*void, s);
    s.theme_cycle_fn = noopThemeCycle;
    s.now_ms = 0;
    s.quit_requested = false;
    s.progress_dirty = false;
    var z: usize = 0;
    while (z < PATH_CAP) : (z += 1) s.import_path_buf[z] = 0;
    z = 0;
    while (z < PROMPT_CAP) : (z += 1) s.prompt_input_buf[z] = 0;
    z = 0;
    while (z < BM_LABEL_CAP) : (z += 1) s.bm_label_buf[z] = 0;
    z = 0;
    while (z < SEARCH_CAP) : (z += 1) s.lib_search_buf[z] = 0;

    s.item_lib_header = std_ui.ItemSource{ .ctx = @ptrCast(*void, s), .count = oneCountFn, .render = libHeaderRenderFn };
    s.item_lib_status = std_ui.ItemSource{ .ctx = @ptrCast(*void, s), .count = oneCountFn, .render = libStatusRenderFn };
    s.item_lib_hint = std_ui.ItemSource{ .ctx = @ptrCast(*void, s), .count = oneCountFn, .render = libHintRenderFn };
    s.item_rdr_header = std_ui.ItemSource{ .ctx = @ptrCast(*void, s), .count = oneCountFn, .render = rdrHeaderRenderFn };
    s.item_rdr_notice = std_ui.ItemSource{ .ctx = @ptrCast(*void, s), .count = oneCountFn, .render = rdrNoticeRenderFn };
    s.item_rdr_progress = std_ui.ItemSource{ .ctx = @ptrCast(*void, s), .count = oneCountFn, .render = rdrProgressRenderFn };
    s.item_rdr_hint = std_ui.ItemSource{ .ctx = @ptrCast(*void, s), .count = oneCountFn, .render = rdrHintRenderFn };
    s.item_bmlist = std_ui.ItemSource{ .ctx = @ptrCast(*void, s), .count = bmlistCountFn, .render = bmlistRenderFn };
    s.item_sresults = std_ui.ItemSource{ .ctx = @ptrCast(*void, s), .count = sresultsCountFn, .render = sresultsRenderFn };

    s.table = std_ui.TableModel{
        .kind = @intCast(u8, @enumToInt(std_ui.WidgetKind.table)),
        .sort_dir = std_ui.TABLE_SORT_NONE,
        .col_count = 4,
        .source = std_ui.ItemSource{ .ctx = @ptrCast(*void, s), .count = libTableCountFn, .render = libTableRenderFn },
        .widths = undefined,
        .aligns = undefined,
        .sort_col = -1,
        .selected = 0,
        .top_row = 0,
        .headers = undefined,
    };
    var k: usize = 0;
    while (k < 8) : (k += 1) {
        s.table.widths[k] = 0;
        s.table.aligns[k] = 0;
        s.table.headers[k] = "";
    }
    s.table.widths[0] = 30;
    s.table.widths[1] = 20;
    s.table.widths[2] = 8;
    s.table.widths[3] = 22;
    s.table.headers[0] = "Title";
    s.table.headers[1] = "Author";
    s.table.headers[2] = "Size";
    s.table.headers[3] = "Progress";
    s.pager = std_ui.PagerModel{
        .kind = @intCast(u8, @enumToInt(std_ui.WidgetKind.pager)),
        .mode = std_ui.PAGER_PAGE,
        .rows = 36,
        .measure = MEASURE_DEFAULT,
        .doc = &s.chapter_doc,
        .lines = g_empty_lines[0..],
        .pages = g_empty_pages[0..],
        .offset = 0,
        .top_line = 0,
        .page_index = 0,
        .selected_run = std_ui.PAGER_NO_RUN,
    };
    s.progress_model = std_ui.ProgressModel{
        .kind = @intCast(u8, @enumToInt(std_ui.WidgetKind.progress)),
        .mode = std_ui.PROGRESS_INDETERMINATE,
        .label = "",
        .value = 0,
        .total = 0,
        .rate_bps = 0,
        .cancel_fn = noopProgressCancel,
        .ctx = @ptrCast(*void, s),
    };
    s.toc_tree.kind = @intCast(u8, @enumToInt(std_ui.WidgetKind.tree));
    s.toc_tree.err = false;
    s.toc_tree.source = makeTreeSource(s);
    s.toc_tree.selected = 0;
    s.toc_tree.top_row = 0;
    ui_app.helpConfigure(&s.help, W_HELP, W_HELP_CLOSE);
    ui_app.confirmConfigure(&s.confirm, W_CONFIRM, @ptrCast(*void, s), noopConfirmAction);

    setupWork(s);
    var widgets: [64]std_ui.Widget = undefined;
    const wn = buildWidgets(s, widgets[0..]);
    std_ui.uiInit(&s.ui, backend, arena, widgets[0..wn]);
    configureListItemStates(s);
    std_ui.uiResize(&s.ui, COLS, ROWS);
    setFocusId(s, W_LIB_TABLE);
}

fn noopConfirmAction(ctx: *void) void {
    _ = ctx;
}

pub fn defaultImportStart(ctx: *void, path: []const u8) bool {
    _ = ctx;
    _ = path;
    return false;
}

pub fn defaultImportPoll(ctx: *void, st: *ImportStatus) void {
    _ = ctx;
    st.state = 4;
    st.err_code = 7;
}

pub fn defaultImportCancel(ctx: *void) void {
    _ = ctx;
}

fn setRect(s: *State, id: u16, x: i32, y: i32, w: i32, h: i32) void {
    const idx = findWidgetIndex(s, id) orelse return;
    s.ui.widgets[idx].x = x;
    s.ui.widgets[idx].y = y;
    s.ui.widgets[idx].w = w;
    s.ui.widgets[idx].h = h;
}

fn placeHelp(s: *State) void {
    const x: i32 = 6;
    const y: i32 = 12;
    const w: i32 = 88;
    const h: i32 = 15;
    setRect(s, W_HELP, x, y, w, h);
    setRect(s, W_HELP_TITLE, x + 2, y + 1, w - 4, 1);
    setRect(s, W_HELP_KEYS1, x + 2, y + 2, w - 4, 1);
    setRect(s, W_HELP_KEYS2, x + 2, y + 3, w - 4, 1);
    setRect(s, W_HELP_KEYS3, x + 2, y + 4, w - 4, 1);
    setRect(s, W_HELP_KEYS4, x + 2, y + 5, w - 4, 1);
    setRect(s, W_HELP_MODAL, x + 2, y + 6, w - 4, 1);
    setRect(s, W_HELP_LEG1, x + 2, y + 8, w - 4, 1);
    setRect(s, W_HELP_LEG2, x + 2, y + 9, w - 4, 1);
    setRect(s, W_HELP_CLOSE, x + 2, y + 11, 24, 1);
}

fn placeConfirm(s: *State) void {
    const x: i32 = 10;
    const y: i32 = 15;
    const w: i32 = 80;
    const h: i32 = 9;
    setRect(s, W_CONFIRM, x, y, w, h);
    setRect(s, W_CONFIRM_TITLE, x + 2, y + 1, w - 4, 1);
    setRect(s, W_CONFIRM_MSG, x + 2, y + 3, w - 4, 1);
    setRect(s, W_CONFIRM_OK, x + 2, y + 6, 16, 1);
    setRect(s, W_CONFIRM_CANCEL, x + 20, y + 6, 12, 1);
}

fn placeImport(s: *State) void {
    const x: i32 = 14;
    const y: i32 = 13;
    const w: i32 = 72;
    const h: i32 = 10;
    setRect(s, W_IMPORT, x, y, w, h);
    setRect(s, W_IMPORT_TITLE, x + 2, y + 1, w - 4, 1);
    setRect(s, W_IMPORT_PATH, x + 2, y + 3, w - 4, 1);
    setRect(s, W_IMPORT_LINE, x + 2, y + 5, w - 4, 1);
    setRect(s, W_IMPORT_OK, x + 2, y + 7, 12, 1);
    setRect(s, W_IMPORT_CANCEL, x + 16, y + 7, 12, 1);
}

fn placeImpProg(s: *State) void {
    const x: i32 = 14;
    const y: i32 = 14;
    const w: i32 = 72;
    const h: i32 = 10;
    setRect(s, W_IMPPROG, x, y, w, h);
    setRect(s, W_IMPPROG_TITLE, x + 2, y + 1, w - 4, 1);
    setRect(s, W_IMPPROG_BAR, x + 2, y + 3, w - 4, 3);
    setRect(s, W_IMPPROG_LINE, x + 2, y + 5, w - 4, 1);
    setRect(s, W_IMPPROG_CANCEL, x + 2, y + 7, 16, 1);
}

fn placeToc(s: *State) void {
    const x: i32 = 12;
    const y: i32 = 6;
    const w: i32 = 76;
    const h: i32 = 26;
    setRect(s, W_TOC, x, y, w, h);
    setRect(s, W_TOC_TITLE, x + 2, y + 1, w - 4, 1);
    setRect(s, W_TOC_TREE, x + 2, y + 3, w - 4, h - 7);
    setRect(s, W_TOC_LINE, x + 2, y + h - 3, w - 4, 1);
    setRect(s, W_TOC_CLOSE, x + 2, y + h - 2, 12, 1);
}

fn placeBmAdd(s: *State) void {
    const x: i32 = 18;
    const y: i32 = 14;
    const w: i32 = 64;
    const h: i32 = 10;
    setRect(s, W_BMADD, x, y, w, h);
    setRect(s, W_BMADD_TITLE, x + 2, y + 1, w - 4, 1);
    setRect(s, W_BMADD_EDIT, x + 2, y + 3, w - 4, 1);
    setRect(s, W_BMADD_LINE, x + 2, y + 5, w - 4, 1);
    setRect(s, W_BMADD_OK, x + 2, y + 7, 12, 1);
    setRect(s, W_BMADD_CANCEL, x + 16, y + 7, 12, 1);
}

fn placeBmList(s: *State) void {
    const x: i32 = 14;
    const y: i32 = 8;
    const w: i32 = 72;
    const h: i32 = 22;
    setRect(s, W_BMLIST, x, y, w, h);
    setRect(s, W_BMLIST_TITLE, x + 2, y + 1, w - 4, 1);
    setRect(s, W_BMLIST_ITEMS, x + 2, y + 3, w - 4, h - 6);
    setRect(s, W_BMLIST_LINE, x + 2, y + h - 2, w - 4, 1);
}

fn placePrompt(s: *State) void {
    const x: i32 = 20;
    const y: i32 = 14;
    const w: i32 = 60;
    const h: i32 = 10;
    setRect(s, W_PROMPT, x, y, w, h);
    setRect(s, W_PROMPT_TITLE, x + 2, y + 1, w - 4, 1);
    setRect(s, W_PROMPT_EDIT, x + 2, y + 3, w - 4, 1);
    setRect(s, W_PROMPT_LINE, x + 2, y + 5, w - 4, 1);
    setRect(s, W_PROMPT_OK, x + 2, y + 7, 12, 1);
    setRect(s, W_PROMPT_CANCEL, x + 16, y + 7, 12, 1);
}

fn placeSResults(s: *State) void {
    const x: i32 = 12;
    const y: i32 = 8;
    const w: i32 = 76;
    const h: i32 = 22;
    setRect(s, W_SRESULTS, x, y, w, h);
    setRect(s, W_SRESULTS_TITLE, x + 2, y + 1, w - 4, 1);
    setRect(s, W_SRESULTS_ITEMS, x + 2, y + 3, w - 4, h - 6);
    setRect(s, W_SRESULTS_LINE, x + 2, y + h - 2, w - 4, 1);
}

fn hideModalGroups(s: *State) void {
    setGroupVisible(s, W_HELP, W_HELP_CLOSE, false);
    setGroupVisible(s, W_CONFIRM, W_CONFIRM_CANCEL, false);
    setGroupVisible(s, W_IMPORT, W_IMPORT_CANCEL, false);
    setGroupVisible(s, W_IMPPROG, W_IMPPROG_CANCEL, false);
    setGroupVisible(s, W_TOC, W_TOC_CLOSE, false);
    setGroupVisible(s, W_BMADD, W_BMADD_CANCEL, false);
    setGroupVisible(s, W_BMLIST, W_BMLIST_LINE, false);
    setGroupVisible(s, W_PROMPT, W_PROMPT_CANCEL, false);
    setGroupVisible(s, W_SRESULTS, W_SRESULTS_LINE, false);
}

fn syncModalGroups(s: *State) void {
    hideModalGroups(s);
    if (s.modal == MODAL_HELP) setGroupVisible(s, W_HELP, W_HELP_CLOSE, true);
    if (s.modal == MODAL_CONFIRM) setGroupVisible(s, W_CONFIRM, W_CONFIRM_CANCEL, true);
    if (s.modal == MODAL_IMPORT) setGroupVisible(s, W_IMPORT, W_IMPORT_CANCEL, true);
    if (s.modal == MODAL_IMPPROG) setGroupVisible(s, W_IMPPROG, W_IMPPROG_CANCEL, true);
    if (s.modal == MODAL_TOC) setGroupVisible(s, W_TOC, W_TOC_CLOSE, true);
    if (s.modal == MODAL_BM_ADD) setGroupVisible(s, W_BMADD, W_BMADD_CANCEL, true);
    if (s.modal == MODAL_BM_LIST) setGroupVisible(s, W_BMLIST, W_BMLIST_LINE, true);
    if (s.modal == MODAL_PROMPT) setGroupVisible(s, W_PROMPT, W_PROMPT_CANCEL, true);
    if (s.modal == MODAL_SRESULTS) setGroupVisible(s, W_SRESULTS, W_SRESULTS_LINE, true);
}

fn syncFocusState(s: *State) void {
    var i: usize = 0;
    while (i < std_ui.MAX_WIDGETS) : (i += 1) s.ui.states[i].focused = false;
    i = 0;
    while (i < @intCast(usize, s.ui.widget_count)) : (i += 1) {
        const w = &s.ui.widgets[i];
        if (w.id == s.ui.focus and (w.flags & 1) != 0 and (w.flags & 4) == 0) {
            s.ui.states[i].focused = true;
        }
    }
}
pub fn prepareLayout(s: *State) void {
    std_ui.uiLayout(&s.ui);
    const rows_i: i32 = @intCast(i32, s.ui.rows);
    const body_rows_i: i32 = if (rows_i > 4) rows_i - 4 else 1;
    s.pager_rows = @intCast(u16, body_rows_i);
    s.pager.rows = s.pager_rows;
    s.pager.measure = s.measure;
    s.pager.doc = &s.chapter_doc;
    if (s.view == VIEW_LIBRARY) {
        setRect(s, W_LIB_HEADER, 0, 0, 100, 1);
        setRect(s, W_LIB_TABLE, 0, 1, 100, if (rows_i > 3) rows_i - 3 else 1);
        setRect(s, W_LIB_STATUS, 0, rows_i - 2, 100, 1);
        setRect(s, W_LIB_HINT, 0, rows_i - 1, 100, 1);
        setRect(s, W_LIB_EMPTY, 1, 2, 98, 1);
        setGroupVisible(s, W_LIB_HEADER, W_LIB_HINT, true);
        setGroupVisible(s, W_RDR_HEADER, W_RDR_HINT, false);
        const show_empty = s.lib_view_len == 0 and !s.notice_is_error;
        setWidgetVisible(s, W_LIB_EMPTY, show_empty);
        if (show_empty) {
            if (s.lib_items.len == 0) setWidgetText(s, W_LIB_EMPTY, EMPTY_LIB_TEXT) else setWidgetText(s, W_LIB_EMPTY, EMPTY_SEARCH_TEXT);
        }
        if (s.notice_len > 0 and s.notice_is_error) {
            std_ui.uiSetAttention(&s.ui, W_LIB_STATUS, true);
        } else {
            std_ui.uiSetAttention(&s.ui, W_LIB_STATUS, false);
        }
    } else {
        setRect(s, W_RDR_HEADER, 0, 0, 100, 1);
        setRect(s, W_RDR_NOTICE, 0, 1, 100, 1);
        setRect(s, W_RDR_PAGER, 0, 2, 100, body_rows_i);
        setRect(s, W_RDR_EMPTY, 1, 4, 98, 1);
        setRect(s, W_RDR_PROGRESS, 0, rows_i - 2, 100, 1);
        setRect(s, W_RDR_HINT, 0, rows_i - 1, 100, 1);
        setGroupVisible(s, W_LIB_HEADER, W_LIB_HINT, false);
        setGroupVisible(s, W_RDR_HEADER, W_RDR_HINT, true);
        const show_empty = s.lines.len == 0 and !s.notice_is_error;
        setWidgetVisible(s, W_RDR_EMPTY, show_empty);
        if (show_empty) setWidgetText(s, W_RDR_EMPTY, EMPTY_CHAPTER_TEXT);
        if (s.notice_len > 0 and s.notice_is_error) {
            std_ui.uiSetAttention(&s.ui, W_RDR_NOTICE, true);
        } else {
            std_ui.uiSetAttention(&s.ui, W_RDR_NOTICE, false);
        }
    }
    placeHelp(s);
    placeConfirm(s);
    placeImport(s);
    placeImpProg(s);
    placeToc(s);
    placeBmAdd(s);
    placeBmList(s);
    placePrompt(s);
    placeSResults(s);
    if (s.modal == MODAL_BM_LIST) setWidgetText(s, W_BMLIST_LINE, s.bmlist_hint_buf[0..@intCast(usize, s.bmlist_hint_len)]);
    if (s.modal == MODAL_SRESULTS) setWidgetText(s, W_SRESULTS_LINE, s.sr_hint_buf[0..@intCast(usize, s.sr_hint_len)]);
    syncModalGroups(s);
    syncFocusState(s);
}

pub fn drawState(s: *State, now_ms: u32) void {
    prepareLayout(s);
    _ = std_ui.uiDraw(&s.ui, now_ms);
}

pub fn dumpCells(s: *State, out_buf: []u8) usize {
    return std_ui.uiDumpCells(&s.ui, out_buf);
}

fn tokenName(tok: u8) []const u8 {
    if (tok == 0) return "surface";
    if (tok == 1) return "panel";
    if (tok == 2) return "text";
    if (tok == 3) return "muted";
    if (tok == 4) return "field";
    if (tok == 5) return "ok";
    if (tok == 6) return "warn";
    if (tok == 7) return "status";
    if (tok == 8) return "alt";
    if (tok == 9) return "link";
    if (tok == 10) return "accent2";
    if (tok == 11) return "accent3";
    if (tok == 12) return "accent4";
    if (tok == 13) return "select";
    if (tok == 14) return "attention";
    return "bright";
}

fn putOut(out_buf: []u8, pos: *usize, s: []const u8) void {
    var i: usize = 0;
    while (i < s.len and pos.* < out_buf.len) : (i += 1) {
        out_buf[pos.*] = s[i];
        pos.* += 1;
    }
}

fn putOutByte(out_buf: []u8, pos: *usize, b: u8) void {
    if (pos.* < out_buf.len) {
        out_buf[pos.*] = b;
        pos.* += 1;
    }
}

fn putOutU32(out_buf: []u8, pos: *usize, v_in: u32) void {
    var tmp: [12]u8 = undefined;
    var n: usize = 0;
    var v = v_in;
    if (v == 0) {
        tmp[0] = '0';
        n = 1;
    } else {
        while (v > 0) : (v /= 10) {
            tmp[n] = @intCast(u8, 48 + (v % 10));
            n += 1;
        }
    }
    var i: usize = 0;
    while (i < n and pos.* < out_buf.len) : (i += 1) {
        out_buf[pos.*] = tmp[n - 1 - i];
        pos.* += 1;
    }
}

pub fn dumpSemantic(s: *State, out_buf: []u8) usize {
    var p: usize = 0;
    const cols: usize = @intCast(usize, s.ui.cols);
    const rows: usize = @intCast(usize, s.ui.rows);
    var y: usize = 0;
    while (y < rows) : (y += 1) {
        const base = y * cols;
        var end = cols;
        while (end > 0) {
            const c = s.ui.front[base + end - 1];
            if (c.ch == ' ' or c.ch == 0) {
                end -= 1;
            } else break;
        }
        if (end == 0) {
            putOut(out_buf, &p, "row ");
            if (y < 10) putOutByte(out_buf, &p, '0');
            putOutU32(out_buf, &p, @intCast(u32, y));
            putOut(out_buf, &p, " |  | fg=text bg=surface\n");
            continue;
        }
        var x: usize = 0;
        while (x < end) {
            const c0 = s.ui.front[base + x];
            const fg = c0.fg;
            const bg = c0.bg;
            var run_end = x;
            while (run_end < end) : (run_end += 1) {
                const c = s.ui.front[base + run_end];
                if (c.fg != fg or c.bg != bg) break;
            }
            putOut(out_buf, &p, "row ");
            if (y < 10) putOutByte(out_buf, &p, '0');
            putOutU32(out_buf, &p, @intCast(u32, y));
            putOut(out_buf, &p, " | ");
            var k = x;
            while (k < run_end) : (k += 1) {
                const ch = s.ui.front[base + k].ch;
                if (ch == 0xB7) {
                    putOutByte(out_buf, &p, 0xC2);
                    putOutByte(out_buf, &p, 0xB7);
                } else if (ch == 0x97) {
                    putOutByte(out_buf, &p, 0x97);
                } else if (ch >= 32 and ch <= 126) {
                    if (ch == '|') {
                        putOutByte(out_buf, &p, '/');
                    } else {
                        putOutByte(out_buf, &p, ch);
                    }
                } else if (ch == 0xB2) {
                    putOutByte(out_buf, &p, 'B');
                } else if (ch == 0xB0) {
                    putOutByte(out_buf, &p, 's');
                } else if (ch == 0) {
                    putOutByte(out_buf, &p, ' ');
                } else {
                    putOutByte(out_buf, &p, '?');
                }
            }
            putOut(out_buf, &p, " | fg=");
            putOut(out_buf, &p, tokenName(fg));
            putOut(out_buf, &p, " bg=");
            putOut(out_buf, &p, tokenName(bg));
            putOutByte(out_buf, &p, '\n');
            x = run_end;
        }
    }
    return p;
}
