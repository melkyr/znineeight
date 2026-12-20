// app.zig — z98feed reader state machine, store cache loader, preview
// builder, modals, refresh/QR/clipboard actions, and event dispatch.
//
// App-only module over frozen std_ui/std_html/std_flow/std_rss/std_resident,
// A3 store, common/ui_app conventions, common/qr_bmp, and common/ui_gfx
// clipboard (through the UiBackend in production). No network at startup.

const std = @import("std");
const arena_mod = @import("std_arena.zig");
const file_mod = @import("std_file.zig");
const time_mod = @import("std_time.zig");
const std_ui = @import("std_ui.zig");
const std_ui_keys = @import("std_ui_keys.zig");
const std_flow = @import("std_flow.zig");
const std_html = @import("std_html.zig");
const resident = @import("std_resident.zig");
const qr_bmp = @import("../common/qr_bmp.zig");
const ui_app = @import("../common/ui_app.zig");
const ui_replay = @import("../common/ui_replay.zig");
const store = @import("store.zig");
const refresh = @import("refresh.zig");
const ui = @import("ui.zig");

pub const State = ui.State;
pub const QrOps = ui.QrOps;
pub const RefreshOps = ui.RefreshOps;
pub const RefreshStatus = ui.RefreshStatus;
pub const PRODUCTION_WORK_ARENA_BYTES: usize = 2 * 1024 * 1024;

const PATH_BUF: usize = 512;
const QR_ROW_CAP: usize = 512;

var g_empty_rows: [0]ui.Row = undefined;
var g_empty_lines: [0]std_flow.Line = undefined;
var g_empty_pages: [0]std_flow.PageRange = undefined;
var g_empty_blocks: [0]std_flow.Block = undefined;
var g_empty_links: [0]std_flow.Link = undefined;
var g_empty_spans: [0]std_flow.Span = undefined;
var g_default_refresh_mtime: i64 = 0;
var g_default_refresh_active: bool = false;

fn copyBytes(dst: []u8, src: []const u8) usize {
    return ui.copyBytes(dst, src);
}

fn startsWith(s: []const u8, p: []const u8) bool {
    if (p.len > s.len) return false;
    var i: usize = 0;
    while (i < p.len) : (i += 1) {
        if (s[i] != p[i]) return false;
    }
    return true;
}

fn appendStr(buf: []u8, at: *usize, s: []const u8) void {
    var i: usize = 0;
    while (i < s.len and at.* < buf.len) : (i += 1) {
        buf[at.*] = s[i];
        at.* += 1;
    }
}

fn appendU32(buf: []u8, at: *usize, v0: u32) void {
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

fn appendI32Padded(buf: []u8, at: *usize, v_in: i32, width: usize) void {
    var tmp: [16]u8 = undefined;
    var n: usize = 0;
    var v = v_in;
    if (v == 0) {
        tmp[0] = '0';
        n = 1;
    } else {
        while (v > 0 and n < tmp.len) : (v /= 10) {
            tmp[n] = @intCast(u8, '0' + v % 10);
            n += 1;
        }
    }
    var pad = width;
    if (n >= pad) {
        pad = 0;
    } else {
        pad = width - n;
    }
    var k: usize = 0;
    while (k < pad and at.* < buf.len) : (k += 1) {
        buf[at.*] = '0';
        at.* += 1;
    }
    k = 0;
    while (k < n and at.* < buf.len) : (k += 1) {
        buf[at.*] = tmp[n - 1 - k];
        at.* += 1;
    }
}

fn appendField(buf: []u8, at: *usize, s: []const u8) void {
    appendStr(buf, at, s);
}

fn feedErrorName(e: store.FeedError) []const u8 {
    if (e == error.OutOfMemory) return "OutOfMemory";
    if (e == error.TooLarge) return "TooLarge";
    if (e == error.ReadFailed) return "ReadFailed";
    if (e == error.WriteFailed) return "WriteFailed";
    if (e == error.CrcMismatch) return "CrcMismatch";
    if (e == error.RenameFailed) return "RenameFailed";
    if (e == error.Malformed) return "Malformed";
    if (e == error.BadUtf8) return "BadUtf8";
    if (e == error.BadValue) return "BadValue";
    if (e == error.DuplicateUrl) return "DuplicateUrl";
    if (e == error.TooManyFeeds) return "TooManyFeeds";
    if (e == error.BadIndex) return "BadIndex";
    return "NotFound";
}

fn htmlErrorName(e: std_html.HtmlError) []const u8 {
    if (e == error.OutOfMemory) return "OutOfMemory";
    if (e == error.Malformed) return "Malformed";
    if (e == error.TooManyBlocks) return "TooManyBlocks";
    if (e == error.TooManyInlines) return "TooManyInlines";
    if (e == error.TooManyLinks) return "TooManyLinks";
    return "TextTooLong";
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

fn setNoticeErrName(s: *State, prefix: []const u8, name: []const u8) void {
    var at: usize = 0;
    appendStr(s.notice_buf[0..], &at, prefix);
    appendStr(s.notice_buf[0..], &at, name);
    s.notice_len = @intCast(u16, at);
    s.notice_is_error = true;
    if (at < s.notice_buf.len) s.notice_buf[at] = 0;
}

fn allocAligned(arena: *arena_mod.Arena, size: usize, alignment: usize) ?[*]u8 {
    const extra = alignment - 1;
    const raw = arena_mod.alloc(arena, size + extra) catch return null;
    const addr = @ptrToInt(raw);
    const rem = addr % alignment;
    if (rem == 0) return raw;
    return @intToPtr([*]u8, addr + (alignment - rem));
}

fn copyCacheField(s: *State, src: []const u8, off: *u32, len: *u16) bool {
    if (src.len == 0) {
        off.* = 0;
        len.* = 0;
        return true;
    }
    if (src.len > 65535) return false;
    if (s.cache_arena.used + src.len > ui.CACHE_CAP) return false;
    const raw = arena_mod.alloc(&s.cache_arena, src.len) catch return false;
    var i: usize = 0;
    while (i < src.len) : (i += 1) raw[i] = src[i];
    const base_ptr: [*]const u8 = @ptrCast([*]const u8, &s.cache_buf[0]);
    const base_addr: usize = @ptrToInt(base_ptr);
    const addr: usize = @ptrToInt(raw);
    const diff = addr - base_addr;
    if (diff + src.len > ui.CACHE_CAP) return false;
    off.* = @intCast(u32, diff);
    len.* = @intCast(u16, src.len);
    return true;
}

fn clearPreview(s: *State) void {
    s.preview_valid = false;
    arena_mod.reset(&s.preview_arena);
    s.preview_doc = std_flow.Doc{ .blocks = g_empty_blocks[0..], .links = g_empty_links[0..] };
    s.pager.doc = &s.preview_doc;
    s.pager.lines = g_empty_lines[0..];
    s.pager.pages = g_empty_pages[0..];
    s.pager.offset = 0;
    s.pager.top_line = 0;
    s.pager.page_index = 0;
    s.pager.selected_run = std_ui.PAGER_NO_RUN;
}

fn loadStore(s: *State) void {
    arena_mod.reset(&s.cache_arena);
    s.rows = g_empty_rows[0..];
    s.row_count = 0;
    s.view_len = 0;
    s.table.selected = 0;
    s.table.top_row = 0;
    s.feed_count = 0;
    s.unread_total = 0;
    s.store_error = false;
    clearNotice(s);
    clearPreview(s);
    var fi: usize = 0;
    while (fi < ui.MAX_FEEDS) : (fi += 1) {
        s.feeds[fi].title_len = 0;
        s.feed_unread[fi] = 0;
        s.feed_items[fi] = 0;
    }
    store.stateInit(&s.refresh, 0);
    const base = s.base_buf[0..@intCast(usize, s.base_len)];
    arena_mod.reset(s.arena);
    var list: store.FeedList = undefined;
    store.loadFeeds(s.arena, base, &list) catch |e| {
        s.store_error = true;
        setNoticeErrName(s, "Store error: ", feedErrorName(e));
        return;
    };
    s.feed_count = @intCast(u8, list.len);
    var i: usize = 0;
    while (i < list.len) : (i += 1) {
        const f = &list.feeds[i];
        const n = copyBytes(s.feeds[i].title[0..], f.title);
        s.feeds[i].title_len = @intCast(u16, n);
    }
    store.loadRefreshState(s.arena, base, &s.refresh) catch |e| {
        s.store_error = true;
        setNoticeErrName(s, "Store error: ", feedErrorName(e));
        store.stateInit(&s.refresh, list.len);
    };
    store.stateEnsureCount(&s.refresh, list.len);

    // Pass 1: count items and field bytes within the 512 KiB reader cache.
    var total_items: usize = 0;
    var total_field: usize = 0;
    i = 0;
    while (i < @intCast(usize, s.feed_count)) : (i += 1) {
        arena_mod.reset(s.arena);
        var items: []store.Item = undefined;
        store.loadCache(s.arena, base, @intCast(u32, i), &items) catch |e| {
            if (!s.store_error) {
                s.store_error = true;
                setNoticeErrName(s, "Store error: ", feedErrorName(e));
            }
            continue;
        };
        total_items += items.len;
        var j: usize = 0;
        while (j < items.len) : (j += 1) {
            total_field += items[j].title.len + items[j].link.len + items[j].summary.len;
        }
    }
    if (total_items == 0) {
        s.rows = g_empty_rows[0..];
        s.row_count = 0;
    } else {
        var per: usize = @sizeOf(ui.Row) + 1;
        per += total_field / total_items;
        var want_rows: usize = ui.CACHE_CAP / per;
        if (want_rows > total_items) want_rows = total_items;
        if (want_rows > ui.MAX_ROWS) want_rows = ui.MAX_ROWS;
        if (want_rows == 0) want_rows = 1;
        const raw = allocAligned(&s.cache_arena, want_rows * @sizeOf(ui.Row), 8) orelse {
            s.store_error = true;
            setNoticeText(s, "Store error: OutOfMemory", true);
            return;
        };
        const row_mem = @ptrCast([*]ui.Row, raw)[0..want_rows];
        var rcount: usize = 0;
        var stop = false;
        i = 0;
        while (i < @intCast(usize, s.feed_count) and !stop) : (i += 1) {
            arena_mod.reset(s.arena);
            var items: []store.Item = undefined;
            store.loadCache(s.arena, base, @intCast(u32, i), &items) catch {
                continue;
            };
            var j: usize = 0;
            while (j < items.len and rcount < want_rows and !stop) : (j += 1) {
                const it = &items[j];
                var rr: ui.Row = undefined;
                rr.feed = @intCast(u8, i);
                rr.line = @intCast(u16, j);
                rr.flags = @intCast(u8, it.flags & 1);
                rr.date_code = ui.dateCodeFromUnix(it.published_unix);
                rr.published_unix = it.published_unix;
                if (!copyCacheField(s, it.title, &rr.title_off, &rr.title_len)) {
                    stop = true;
                    break;
                }
                if (!copyCacheField(s, it.link, &rr.link_off, &rr.link_len)) {
                    stop = true;
                    break;
                }
                if (!copyCacheField(s, it.summary, &rr.summary_off, &rr.summary_len)) {
                    stop = true;
                    break;
                }
                row_mem[rcount] = rr;
                rcount += 1;
                s.feed_items[i] += 1;
                if ((rr.flags & 1) == 0) {
                    s.feed_unread[i] += 1;
                    s.unread_total += 1;
                }
            }
        }
        s.row_count = @intCast(u32, rcount);
        s.rows = row_mem[0..want_rows];
        if (stop and !s.store_error) {
            setNoticeText(s, "Reader cache limited to 512 KiB.", false);
        }
    }
    arena_mod.reset(s.arena);
    if (s.cur_tab != 0) {
        if (s.cur_tab > 9 or @intCast(usize, s.cur_tab) > @intCast(usize, s.feed_count)) s.cur_tab = 0;
    }
    ui.rebuildView(s);
}

fn formatMeta(s: *State, r: *const ui.Row, out: []u8) usize {
    var at: usize = 0;
    appendStr(out, &at, ui.feedTitle(s, @intCast(usize, r.feed)));
    appendStr(out, &at, " - ");
    if (r.published_unix <= 0) {
        appendStr(out, &at, "---------- --:--");
        return at;
    }
    const st = time_mod.unixToSystemTime(r.published_unix) catch {
        appendStr(out, &at, "---------- --:--");
        return at;
    };
    appendI32Padded(out, &at, st.year, 4);
    appendStr(out, &at, "-");
    appendI32Padded(out, &at, st.month, 2);
    appendStr(out, &at, "-");
    appendI32Padded(out, &at, st.day, 2);
    appendStr(out, &at, " ");
    appendI32Padded(out, &at, st.hour, 2);
    appendStr(out, &at, ":");
    appendI32Padded(out, &at, st.minute, 2);
    return at;
}

pub fn syncPreview(s: *State) void {
    if (s.view_len == 0) {
        clearPreview(s);
        return;
    }
    if (s.table.selected >= s.view_len) s.table.selected = s.view_len - 1;
    const vi: usize = @intCast(usize, s.table.selected);
    const gi: usize = @intCast(usize, s.view[vi]);
    if (gi >= @intCast(usize, s.row_count)) {
        clearPreview(s);
        return;
    }
    const r = &s.rows[gi];
    if (s.preview_valid and s.preview_feed == r.feed and s.preview_line == r.line) return;
    clearPreview(s);
    s.preview_builds += 1;
    const summary = ui.rowSummary(s, r);
    var desc = std_html.parse(&s.preview_arena, summary) catch |e| {
        if (!s.store_error) setNoticeErrName(s, "Preview error: ", htmlErrorName(e));
        clearPreview(s);
        return;
    };
    const block_count = desc.blocks.len + 2;
    const raw = allocAligned(&s.preview_arena, block_count * @sizeOf(std_flow.Block), 8) orelse {
        if (!s.store_error) setNoticeText(s, "Preview error: OutOfMemory", true);
        clearPreview(s);
        return;
    };
    const blocks = @ptrCast([*]std_flow.Block, raw)[0..block_count];
    const tspan_raw = arena_mod.alloc(&s.preview_arena, @sizeOf(std_flow.Span)) catch {
        if (!s.store_error) setNoticeText(s, "Preview error: OutOfMemory", true);
        clearPreview(s);
        return;
    };
    var tspan: []std_flow.Span = @ptrCast([*]std_flow.Span, tspan_raw)[0..1];
    const title_src = ui.rowTitleSlice(s, r);
    const fallback_title: []const u8 = "(untitled)";
    const title_len: usize = if (title_src.len > 0) title_src.len else fallback_title.len;
    const title_raw = arena_mod.alloc(&s.preview_arena, title_len) catch {
        if (!s.store_error) setNoticeText(s, "Preview error: OutOfMemory", true);
        clearPreview(s);
        return;
    };
    var ti: usize = 0;
    while (ti < title_len) : (ti += 1) {
        if (title_src.len > 0) {
            title_raw[ti] = title_src[ti];
        } else {
            title_raw[ti] = fallback_title[ti];
        }
    }
    tspan[0] = std_flow.Span{ .text = title_raw[0..title_len], .style = .normal, .link_idx = std_flow.NO_LINK };
    blocks[0] = std_flow.Block{ .kind = .h1, .spans = tspan, .indent = 0, .ordinal = 0 };
    var mbuf: [192]u8 = undefined;
    const mn = formatMeta(s, r, mbuf[0..]);
    const meta_raw = arena_mod.alloc(&s.preview_arena, mn) catch {
        if (!s.store_error) setNoticeText(s, "Preview error: OutOfMemory", true);
        clearPreview(s);
        return;
    };
    var mi: usize = 0;
    while (mi < mn) : (mi += 1) meta_raw[mi] = mbuf[mi];
    const mspan_raw = arena_mod.alloc(&s.preview_arena, @sizeOf(std_flow.Span)) catch {
        if (!s.store_error) setNoticeText(s, "Preview error: OutOfMemory", true);
        clearPreview(s);
        return;
    };
    var mspan: []std_flow.Span = @ptrCast([*]std_flow.Span, mspan_raw)[0..1];
    mspan[0] = std_flow.Span{ .text = meta_raw[0..mn], .style = .normal, .link_idx = std_flow.NO_LINK };
    blocks[1] = std_flow.Block{ .kind = .para, .spans = mspan, .indent = 0, .ordinal = 0 };
    var bi: usize = 0;
    while (bi < desc.blocks.len) : (bi += 1) blocks[2 + bi] = desc.blocks[bi];
    s.preview_doc = std_flow.Doc{ .blocks = blocks, .links = desc.links };
    const lines = std_flow.layout(s.preview_doc, ui.PREVIEW_MEASURE, &s.preview_arena) catch {
        if (!s.store_error) setNoticeText(s, "Preview error: layout failed", true);
        clearPreview(s);
        return;
    };
    const pages = std_flow.paginate(lines, ui.PREVIEW_ROWS, &s.preview_arena) catch {
        if (!s.store_error) setNoticeText(s, "Preview error: paginate failed", true);
        clearPreview(s);
        return;
    };
    s.pager.doc = &s.preview_doc;
    s.pager.lines = lines;
    s.pager.pages = pages;
    s.pager.mode = std_ui.PAGER_SCROLL;
    s.pager.rows = ui.PREVIEW_ROWS;
    s.pager.measure = ui.PREVIEW_MEASURE;
    s.pager.offset = 0;
    s.pager.top_line = 0;
    s.pager.page_index = 0;
    s.pager.selected_run = std_ui.PAGER_NO_RUN;
    std_ui.pagerRestore(&s.pager);
    s.preview_valid = true;
    s.preview_feed = r.feed;
    s.preview_line = r.line;
}
fn ensureSelectedVisible(s: *State) void {
    const vis: u32 = 12;
    if (s.view_len == 0) {
        s.table.selected = 0;
        s.table.top_row = 0;
        return;
    }
    if (s.table.selected >= s.view_len) s.table.selected = s.view_len - 1;
    var max_top: u32 = 0;
    if (s.view_len > vis) max_top = s.view_len - vis;
    if (s.table.top_row > max_top) s.table.top_row = max_top;
    if (s.table.selected < s.table.top_row) s.table.top_row = s.table.selected;
    if (s.table.selected >= s.table.top_row + vis) s.table.top_row = s.table.selected - vis + 1;
    if (s.table.top_row > max_top) s.table.top_row = max_top;
}

fn tableNav(s: *State, code: u16) bool {
    if (s.view_len == 0) return true;
    const last: i32 = @intCast(i32, s.view_len - 1);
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
        sel -= 12;
        if (sel < 0) sel = 0;
    } else if (code == std_ui_keys.KEY_PGDN) {
        sel += 12;
        if (sel > last) sel = last;
    } else {
        return false;
    }
    if (sel < 0) sel = 0;
    if (sel > last) sel = last;
    s.table.selected = @intCast(u32, sel);
    ensureSelectedVisible(s);
    syncPreview(s);
    return true;
}

fn pagerNav(s: *State, code: u16) bool {
    if (s.pager.lines.len == 0) return true;
    var rows: i32 = @intCast(i32, s.pager.rows);
    if (rows < 1) rows = @intCast(i32, ui.PREVIEW_ROWS);
    if (s.pager.mode == std_ui.PAGER_PAGE) {
        if (s.pager.pages.len == 0) return true;
        var pi: i32 = @intCast(i32, s.pager.page_index);
        if (code == 32 or code == std_ui_keys.KEY_PGDN or code == std_ui.KEY_DOWN or code == std_ui.KEY_RIGHT) {
            if (pi + 1 < @intCast(i32, s.pager.pages.len)) pi += 1;
        } else if (code == std_ui_keys.KEY_PGUP or code == std_ui.KEY_UP or code == std_ui.KEY_LEFT) {
            if (pi > 0) pi -= 1;
        } else if (code == std_ui.KEY_HOME) {
            pi = 0;
        } else if (code == std_ui.KEY_END) {
            pi = @intCast(i32, s.pager.pages.len - 1);
        } else {
            return false;
        }
        s.pager.page_index = @intCast(u32, pi);
        s.pager.top_line = s.pager.pages[@intCast(usize, s.pager.page_index)].start_line;
        s.pager.offset = s.pager.pages[@intCast(usize, s.pager.page_index)].start_offset;
        return true;
    }
    var top: i32 = @intCast(i32, s.pager.top_line);
    const last: i32 = @intCast(i32, s.pager.lines.len - 1);
    if (top > last) top = last;
    if (code == 32 or code == std_ui_keys.KEY_PGDN) {
        top += rows;
    } else if (code == std_ui_keys.KEY_PGUP) {
        top -= rows;
    } else if (code == std_ui.KEY_HOME) {
        top = 0;
    } else if (code == std_ui.KEY_END) {
        top = last;
    } else {
        return false;
    }
    if (top < 0) top = 0;
    if (top > last) top = last;
    s.pager.top_line = @intCast(u32, top);
    s.pager.offset = std_flow.lineOffset(s.pager.lines, @intCast(u32, top));
    return true;
}

fn markRowRead(s: *State, gi: usize, persist: bool) bool {
    if (gi >= @intCast(usize, s.row_count)) return false;
    const r = &s.rows[gi];
    if ((r.flags & 1) != 0) return true;
    if (persist) {
        arena_mod.reset(s.arena);
        const base = s.base_buf[0..@intCast(usize, s.base_len)];
        store.markRead(s.arena, base, @intCast(u32, r.feed), @intCast(u32, r.line), true) catch |e| {
            setNoticeErrName(s, "Mark read failed: ", feedErrorName(e));
            return false;
        };
    }
    r.flags = r.flags | 1;
    if (s.feed_unread[@intCast(usize, r.feed)] > 0) s.feed_unread[@intCast(usize, r.feed)] -= 1;
    if (s.unread_total > 0) s.unread_total -= 1;
    return true;
}

fn markCurrentRead(s: *State) void {
    if (s.view_len == 0) return;
    const vi: usize = @intCast(usize, s.table.selected);
    const gi: usize = @intCast(usize, s.view[vi]);
    _ = markRowRead(s, gi, true);
}

fn rowUnread(s: *State, view_idx: u32) bool {
    if (view_idx >= s.view_len) return false;
    const gi: usize = @intCast(usize, s.view[@intCast(usize, view_idx)]);
    return (s.rows[gi].flags & 1) == 0;
}

fn navUnread(s: *State, dir: i32) void {
    if (s.view_len == 0) return;
    const n: i32 = @intCast(i32, s.view_len);
    const start: i32 = @intCast(i32, s.table.selected);
    var found = false;
    var k: i32 = 1;
    while (k <= n and !found) : (k += 1) {
        var idx: i32 = start + (if (dir > 0) k else -k);
        while (idx < 0) idx += n;
        while (idx >= n) idx -= n;
        if (rowUnread(s, @intCast(u32, idx))) {
            s.table.selected = @intCast(u32, idx);
            found = true;
        }
    }
    if (found) {
        ensureSelectedVisible(s);
        syncPreview(s);
    }
}

fn enterRead(s: *State) void {
    if (s.view_len == 0) return;
    markCurrentRead(s);
    ui.setFocusId(s, ui.W_PAGER);
}

fn copyUrlAction(s: *State) void {
    if (s.view_len == 0) {
        setNoticeText(s, "No article URL.", true);
        return;
    }
    const vi: usize = @intCast(usize, s.table.selected);
    const gi: usize = @intCast(usize, s.view[vi]);
    const r = &s.rows[gi];
    var lbuf: [1024]u8 = undefined;
    const link = ui.rowLink(s, r, lbuf[0..]);
    if (link.len == 0) {
        setNoticeText(s, "No article URL.", true);
        return;
    }
    const ok = s.ui.backend.clip_set(s.ui.backend.ctx, link);
    if (!ok) {
        setNoticeText(s, "Clipboard unavailable: cannot copy URL.", true);
    } else {
        clearNotice(s);
    }
}

fn qrFallbackBmp(s: *State, url: []const u8) bool {
    var pbuf: [PATH_BUF]u8 = undefined;
    var at: usize = 0;
    appendStr(pbuf[0..], &at, s.base_buf[0..@intCast(usize, s.base_len)]);
    if (at > 0 and pbuf[at - 1] != '/' and pbuf[at - 1] != '\\') {
        if (at < pbuf.len) {
            pbuf[at] = '/';
            if (@isWindows()) pbuf[at] = '\\';
            at += 1;
        }
    }
    appendStr(pbuf[0..], &at, "z98feed-qr.bmp");
    return qr_bmp.writeQrOrUrl(s.arena, pbuf[0..at], url, QR_ROW_CAP);
}

fn defaultQrShow(ctx: *void, url: []const u8, caption: []const u8) bool {
    const s: *State = @ptrCast(*State, ctx);
    if (s.resident_ptr) |p| {
        const r: *resident.Resident = @ptrCast(*resident.Resident, p);
        resident.showQrWindow(r, url, caption) catch {
            _ = qrFallbackBmp(s, url);
            return false;
        };
        return true;
    }
    return qrFallbackBmp(s, url);
}

fn defaultQrPoll(ctx: *void) bool {
    const s: *State = @ptrCast(*State, ctx);
    if (s.resident_ptr) |p| {
        const r: *resident.Resident = @ptrCast(*resident.Resident, p);
        return resident.pollQrWindow(r);
    }
    return false;
}

fn refreshStatePath(s: *State, out: []u8) usize {
    var at: usize = 0;
    appendStr(out, &at, s.base_buf[0..@intCast(usize, s.base_len)]);
    if (at > 0 and out[at - 1] != '/' and out[at - 1] != '\\') {
        if (at < out.len) {
            out[at] = '/';
            if (@isWindows()) out[at] = '\\';
            at += 1;
        }
    }
    appendStr(out, &at, "refresh.state");
    return at;
}

fn defaultRefreshStart(ctx: *void) bool {
    const s: *State = @ptrCast(*State, ctx);

    var r: *resident.Resident = undefined;
    if (s.resident_ptr) |p| {
        r = @ptrCast(*resident.Resident, p);
    } else {
        return false;
    }
    const base = s.base_buf[0..@intCast(usize, s.base_len)];
    refresh.serviceConfigure(base, refresh.serviceDefaultLaunchIo());
    var item: resident.MenuItem = undefined;
    var z: usize = 0;
    while (z < item.label.len) : (z += 1) item.label[z] = 0;
    z = 0;
    while (z < item.exe.len) : (z += 1) item.exe[z] = 0;
    z = 0;
    while (z < item.args.len) : (z += 1) item.args[z] = 0;
    const lbl: []const u8 = "z98feed refresh";
    var k: usize = 0;
    while (k < lbl.len and k + 1 < item.label.len) : (k += 1) item.label[k] = lbl[k];
    const exe: []const u8 = "z98feed.exe";
    k = 0;
    while (k < exe.len and k + 1 < item.exe.len) : (k += 1) item.exe[k] = exe[k];
    const args: []const u8 = "--refresh --quiet";
    k = 0;
    while (k < args.len and k + 1 < item.args.len) : (k += 1) item.args[k] = args[k];
    item.command_id = 0;
    item.mode = resident.LaunchMode.spawn_detached;
    item.timeout_ms = 0;
    item.singleton = true;
    _ = resident.residentLaunch(r, &item, refresh.serviceDefaultLaunchIo()) catch return false;
    var pbuf: [PATH_BUF]u8 = undefined;
    const pn = refreshStatePath(s, pbuf[0..]);
    g_default_refresh_mtime = file_mod.mtime(pbuf[0..pn]) catch 0;
    g_default_refresh_active = true;
    return true;
}

fn defaultRefreshPoll(ctx: *void, st: *RefreshStatus) void {
    const s: *State = @ptrCast(*State, ctx);
    if (!g_default_refresh_active) {
        st.state = 0;
        st.done = 0;
        st.total = 0;
        st.rate = 0;
        return;
    }
    var pbuf: [PATH_BUF]u8 = undefined;
    const pn = refreshStatePath(s, pbuf[0..]);
    const mt = file_mod.mtime(pbuf[0..pn]) catch 0;
    if (mt != g_default_refresh_mtime) {
        g_default_refresh_active = false;
        st.state = 2;
        st.done = 1;
        st.total = 1;
        st.rate = 0;
    } else {
        st.state = 1;
        st.done = 0;
        st.total = 0;
        st.rate = 0;
    }
}

fn defaultRefreshCancel(ctx: *void) void {
    _ = ctx;
    g_default_refresh_active = false;
}

fn pushModal(s: *State, root: u16) bool {
    if (s.ui.modal_count >= 2) return false;
    s.ui.modals[@intCast(usize, s.ui.modal_count)] = root;
    s.ui.modal_count += 1;
    return true;
}

fn popModal(s: *State) void {
    if (s.ui.modal_count == 0) return;
    s.ui.modal_count -= 1;
    s.ui.modals[@intCast(usize, s.ui.modal_count)] = 0;
}

fn restoreFocus(s: *State) void {
    if (s.saved_focus != 0) {
        ui.setFocusId(s, s.saved_focus);
    } else {
        ui.setFocusId(s, ui.W_TABLE);
    }
    s.saved_focus = 0;
}

pub fn openHelp(s: *State, now: u32) void {
    if (s.help.open) return;
    if (ui_app.helpOpen(&s.ui, &s.help, now)) {
        s.modal = ui.MODAL_HELP;
        ui.setGroupVisible(s, ui.W_HELP, ui.W_HELP_CLOSE, true);
    }
}

pub fn closeHelp(s: *State, now: u32) void {
    if (ui_app.helpClose(&s.ui, &s.help, now)) {
        ui.setGroupVisible(s, ui.W_HELP, ui.W_HELP_CLOSE, false);
        s.modal = ui.MODAL_NONE;
    }
}

fn openAdd(s: *State) void {
    if (s.modal != ui.MODAL_NONE) return;
    s.saved_focus = s.ui.focus;
    s.modal = ui.MODAL_ADD;
    ui.setEditText(s, ui.W_ADD_URL, "");
    ui.setEditText(s, ui.W_ADD_TITLE_INPUT, "");
    const add_help: []const u8 = "Enter feed URL and title";
    const alen = copyBytes(s.modal_line_buf[0..], add_help);
    ui.setWidgetText(s, ui.W_ADD_LINE, s.modal_line_buf[0..alen]);
    clearNotice(s);
    std_ui.uiSetAttention(&s.ui, ui.W_ADD_LINE, false);
    ui.setGroupVisible(s, ui.W_ADD, ui.W_ADD_CANCEL, true);
    if (!pushModal(s, ui.W_ADD)) {
        ui.setGroupVisible(s, ui.W_ADD, ui.W_ADD_CANCEL, false);
        s.modal = ui.MODAL_NONE;
        return;
    }
    ui.setFocusId(s, ui.W_ADD_URL);
}

fn closeAdd(s: *State) void {
    ui.setGroupVisible(s, ui.W_ADD, ui.W_ADD_CANCEL, false);
    popModal(s);
    s.modal = ui.MODAL_NONE;
    restoreFocus(s);
}

fn setAddError(s: *State, prefix: []const u8, name: []const u8) void {
    var at: usize = 0;
    appendStr(s.modal_line_buf[0..], &at, prefix);
    appendStr(s.modal_line_buf[0..], &at, name);
    ui.setWidgetText(s, ui.W_ADD_LINE, s.modal_line_buf[0..at]);
    std_ui.uiSetAttention(&s.ui, ui.W_ADD_LINE, true);
}

fn submitAdd(s: *State) void {
    var url_buf: [ui.EDIT_URL_CAP]u8 = undefined;
    const ul = ui.extractEditText(s, ui.W_ADD_URL, url_buf[0..]);
    const url = url_buf[0..ul];
    if (url.len == 0) {
        setAddError(s, "Add failed: ", "Empty URL");
        return;
    }
    var title_buf: [ui.EDIT_TITLE_CAP]u8 = undefined;
    const tl = ui.extractEditText(s, ui.W_ADD_TITLE_INPUT, title_buf[0..]);
    const title = title_buf[0..tl];
    arena_mod.reset(s.arena);
    const base = s.base_buf[0..@intCast(usize, s.base_len)];
    _ = store.addFeed(s.arena, base, url, title) catch |e| {
        setAddError(s, "Add failed: ", feedErrorName(e));
        return;
    };
    closeAdd(s);
    clearNotice(s);
    s.cur_tab = 0;
    loadStore(s);
    syncPreview(s);
}

fn countUnreadView(s: *State) u32 {
    var c: u32 = 0;
    var i: usize = 0;
    while (i < @intCast(usize, s.view_len)) : (i += 1) {
        if (rowUnread(s, @intCast(u32, i))) c += 1;
    }
    return c;
}

fn openConfirmCommon(s: *State, kind: u8, title: []const u8, ok_text: []const u8, count: u32, msg: []const u8, now: u32) void {
    s.saved_focus = s.ui.focus;
    s.confirm_kind = kind;
    ui.setWidgetText(s, ui.W_CONFIRM_TITLE, title);
    ui.setWidgetText(s, ui.W_CONFIRM_OK, ok_text);
    ui.setWidgetText(s, ui.W_CONFIRM_CANCEL, "Cancel");
    ui.setGroupVisible(s, ui.W_CONFIRM, ui.W_CONFIRM_CANCEL, true);
    s.modal = ui.MODAL_CONFIRM;
    if (!ui_app.confirmOpen(&s.ui, &s.confirm, ui.W_CONFIRM_MSG, ui.W_CONFIRM_OK, ui.W_CONFIRM_CANCEL, count, now)) {
        ui.setGroupVisible(s, ui.W_CONFIRM, ui.W_CONFIRM_CANCEL, false);
        s.modal = ui.MODAL_NONE;
        s.confirm_kind = ui.CONFIRM_NONE;
        return;
    }
    const n = copyBytes(s.confirm_msg_buf[0..], msg);
    if (n < s.confirm_msg_buf.len) s.confirm_msg_buf[n] = 0;
    ui.setWidgetText(s, ui.W_CONFIRM_MSG, s.confirm_msg_buf[0..n]);
    var i: usize = 0;
    while (i < n and i < s.confirm.text.len) : (i += 1) s.confirm.text[i] = s.confirm_msg_buf[i];
    s.confirm.text_len = n;
    std_ui.uiSetAttention(&s.ui, ui.W_CONFIRM_MSG, true);
}

fn openRemoveConfirm(s: *State, now: u32) void {
    if (s.modal != ui.MODAL_NONE) return;
    var target: i32 = -1;
    if (s.cur_tab != 0) {
        target = @intCast(i32, s.cur_tab - 1);
    } else if (s.view_len > 0) {
        const vi: usize = @intCast(usize, s.table.selected);
        const gi: usize = @intCast(usize, s.view[vi]);
        target = @intCast(i32, s.rows[gi].feed);
    } else if (s.feed_count > 0) {
        target = 0;
    }
    if (target < 0 or target >= @intCast(i32, s.feed_count)) {
        setNoticeText(s, "No feed selected to remove.", true);
        return;
    }
    const ti: usize = @intCast(usize, target);
    s.pending_remove_feed = target;
    const count = s.feed_items[ti];
    var mbuf: [ui_app.CONFIRM_TEXT_MAX]u8 = undefined;
    var at: usize = 0;
    appendStr(mbuf[0..], &at, "Remove feed ");
    appendStr(mbuf[0..], &at, ui.feedTitle(s, ti));
    appendStr(mbuf[0..], &at, " (");
    appendU32(mbuf[0..], &at, count);
    appendStr(mbuf[0..], &at, " item(s))? This action is irreversible.");
    openConfirmCommon(s, ui.CONFIRM_REMOVE_FEED, "Remove feed", "Remove", count, mbuf[0..at], now);
}

fn openMarkAllConfirm(s: *State, now: u32) void {
    if (s.modal != ui.MODAL_NONE) return;
    const count = countUnreadView(s);
    if (count == 0) {
        setNoticeText(s, "No unread items.", false);
        return;
    }
    var mbuf: [ui_app.CONFIRM_TEXT_MAX]u8 = undefined;
    var at: usize = 0;
    appendStr(mbuf[0..], &at, "Mark ");
    appendU32(mbuf[0..], &at, count);
    appendStr(mbuf[0..], &at, " item(s) read? This action is irreversible.");
    openConfirmCommon(s, ui.CONFIRM_MARK_ALL, "Mark all read", "Mark all", count, mbuf[0..at], now);
}

fn closeConfirmCancel(s: *State) void {
    if (ui_app.confirmCancel(&s.ui, &s.confirm, s.now_ms)) {
        ui.setGroupVisible(s, ui.W_CONFIRM, ui.W_CONFIRM_CANCEL, false);
        s.modal = ui.MODAL_NONE;
        s.confirm_kind = ui.CONFIRM_NONE;
        s.pending_remove_feed = -1;
        restoreFocus(s);
    }
}

fn performMarkAllVisible(s: *State) void {
    var i: usize = 0;
    while (i < @intCast(usize, s.view_len)) : (i += 1) {
        const gi: usize = @intCast(usize, s.view[i]);
        if ((s.rows[gi].flags & 1) == 0) {
            _ = markRowRead(s, gi, true);
        }
    }
}

fn confirmAction(ctx: *void) void {
    const s: *State = @ptrCast(*State, ctx);
    const kind = s.confirm_kind;
    ui.setGroupVisible(s, ui.W_CONFIRM, ui.W_CONFIRM_CANCEL, false);
    s.modal = ui.MODAL_NONE;
    s.confirm_kind = ui.CONFIRM_NONE;
    if (kind == ui.CONFIRM_REMOVE_FEED) {
        const target = s.pending_remove_feed;
        s.pending_remove_feed = -1;
        if (target >= 0 and target < @intCast(i32, s.feed_count)) {
            arena_mod.reset(s.arena);
            const base = s.base_buf[0..@intCast(usize, s.base_len)];
            store.removeFeed(s.arena, base, @intCast(usize, target)) catch |e| {
                setNoticeErrName(s, "Remove failed: ", feedErrorName(e));
                return;
            };
            clearNotice(s);
            s.cur_tab = 0;
            loadStore(s);
            syncPreview(s);
        }
    } else if (kind == ui.CONFIRM_MARK_ALL) {
        performMarkAllVisible(s);
    }
}

fn startRefresh(s: *State) void {
    if (s.refreshing) return;
    if (!s.refresh_ops.start_fn(s.refresh_ops.ctx)) {
        setNoticeText(s, "Refresh failed to start.", true);
        return;
    }
    s.refreshing = true;
    s.refresh_status.state = 1;
    s.refresh_status.done = 0;
    s.refresh_status.total = @intCast(u32, s.feed_count);
    s.refresh_status.rate = 0;
    clearNotice(s);
}

fn cancelRefresh(s: *State) void {
    if (!s.refreshing) return;
    s.refresh_ops.cancel_fn(s.refresh_ops.ctx);
    s.refreshing = false;
    s.refresh_status.state = 3;
    setNoticeText(s, "Refresh cancelled.", false);
}

fn pollRefresh(s: *State) void {
    if (!s.refreshing) return;
    var st = RefreshStatus{ .state = 0, .done = 0, .total = 0, .rate = 0 };
    s.refresh_ops.poll_fn(s.refresh_ops.ctx, &st);
    s.refresh_status = st;
    if (st.state == 2) {
        s.refreshing = false;
        clearNotice(s);
        loadStore(s);
        syncPreview(s);
    } else if (st.state == 3) {
        s.refreshing = false;
        setNoticeText(s, "Refresh cancelled.", false);
    }
}

fn showQr(s: *State) void {
    if (s.view_len == 0) {
        setNoticeText(s, "No article URL.", true);
        return;
    }
    const vi: usize = @intCast(usize, s.table.selected);
    const gi: usize = @intCast(usize, s.view[vi]);
    const r = &s.rows[gi];
    var lbuf: [1024]u8 = undefined;
    const link = ui.rowLink(s, r, lbuf[0..]);
    if (link.len == 0) {
        setNoticeText(s, "No article URL.", true);
        return;
    }
    if (!s.qr_ops.show_fn(s.qr_ops.ctx, link, link)) {
        setNoticeText(s, "QR window failed.", true);
        return;
    }
    s.qr_open = true;
    clearNotice(s);
}

fn startSearch(s: *State) void {
    s.search_mode = true;
    s.search_len = 0;
    s.search_buf[0] = 0;
    clearNotice(s);
    ui.rebuildView(s);
    s.table.selected = 0;
    s.table.top_row = 0;
    syncPreview(s);
}

fn exitSearchClear(s: *State) void {
    s.search_mode = false;
    s.search_len = 0;
    s.search_buf[0] = 0;
    ui.rebuildView(s);
    ensureSelectedVisible(s);
    syncPreview(s);
}

fn searchAppend(s: *State, ch: u8) void {
    if (ch < 32 or ch > 126) return;
    if (s.search_len >= ui.SEARCH_CAP - 1) return;
    s.search_buf[@intCast(usize, s.search_len)] = ch;
    s.search_len += 1;
    s.search_buf[@intCast(usize, s.search_len)] = 0;
    ui.rebuildView(s);
    s.table.selected = 0;
    s.table.top_row = 0;
    syncPreview(s);
}

fn searchBackspace(s: *State) void {
    if (s.search_len == 0) return;
    s.search_len -= 1;
    s.search_buf[@intCast(usize, s.search_len)] = 0;
    ui.rebuildView(s);
    s.table.selected = 0;
    s.table.top_row = 0;
    syncPreview(s);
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
        if (ev.code >= 'a' and ev.code <= 'z') return @intCast(u8, ev.code);
        if (ev.code >= 'A' and ev.code <= 'Z') return @intCast(u8, ev.code + 32);
        if (ev.code >= 32 and ev.code <= 126) return @intCast(u8, ev.code);
    }
    return 0;
}

fn handleCommandChar(s: *State, ch: u8, now: u32) bool {
    if (ch == 'j') return tableNav(s, std_ui.KEY_DOWN);
    if (ch == 'k') return tableNav(s, std_ui.KEY_UP);
    if (ch == 'n') {
        navUnread(s, 1);
        return true;
    }
    if (ch == 'p') {
        navUnread(s, -1);
        return true;
    }
    if (ch == 'r') {
        markCurrentRead(s);
        return true;
    }
    if (ch == 'R') {
        openMarkAllConfirm(s, now);
        return true;
    }
    if (ch == 'o') {
        showQr(s);
        return true;
    }
    if (ch == 'a') {
        openAdd(s);
        return true;
    }
    if (ch == 'd') {
        openRemoveConfirm(s, now);
        return true;
    }
    if (ch == '/') {
        startSearch(s);
        return true;
    }
    return false;
}

fn handleModalEvent(s: *State, ev: *const std_ui.UiEvent) void {
    if (s.modal == ui.MODAL_ADD) {
        if (ev.kind == .key) {
            if (ev.code == std_ui.KEY_ESC) {
                closeAdd(s);
                return;
            }
            if (ev.code == std_ui.KEY_TAB) {
                _ = std_ui.uiHandle(&s.ui, ev);
                return;
            }
            if (ev.code == std_ui.KEY_ENTER) {
                if (s.ui.focus == ui.W_ADD_CANCEL) {
                    closeAdd(s);
                } else {
                    submitAdd(s);
                }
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
            return;
        }
        return;
    }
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
}

fn escHierarchy(s: *State, now: u32) void {
    if (s.help.open) {
        closeHelp(s, now);
        return;
    }
    if (s.modal != ui.MODAL_NONE) {
        if (s.modal == ui.MODAL_ADD) {
            closeAdd(s);
        } else if (s.modal == ui.MODAL_CONFIRM) {
            closeConfirmCancel(s);
        }
        return;
    }
    if (s.search_mode or s.search_len > 0) {
        exitSearchClear(s);
        return;
    }
    if (s.refreshing) {
        cancelRefresh(s);
        return;
    }
    if (s.notice_is_error) {
        clearNotice(s);
        return;
    }
    if (s.ui.focus == ui.W_PAGER) {
        ui.setFocusId(s, ui.W_TABLE);
        return;
    }
}

fn switchTab(s: *State, tab: u8) void {
    if (tab == 0) {
        s.cur_tab = 0;
    } else if (tab <= 9 and @intCast(usize, tab) <= @intCast(usize, s.feed_count)) {
        s.cur_tab = tab;
    } else {
        return;
    }
    ui.rebuildView(s);
    s.table.selected = 0;
    s.table.top_row = 0;
    syncPreview(s);
}

pub fn setQrOps(s: *State, ops: QrOps) void {
    s.qr_ops = ops;
}

pub fn setRefreshOps(s: *State, ops: RefreshOps) void {
    s.refresh_ops = ops;
}

pub fn setClock(s: *State, ctx: *void, clock_fn: fn (*void) i64) void {
    s.clock_ctx = ctx;
    s.clock_fn = clock_fn;
}

pub fn setResident(s: *State, r: *void) void {
    s.resident_ptr = r;
}

pub fn setThemeCycle(s: *State, ctx: *void, cycle_fn: fn (*void) bool) void {
    s.theme_ctx = ctx;
    s.theme_cycle_fn = cycle_fn;
}

fn onWidgetEvent(ctx: *void, id: u16, ev: *const std_ui.UiEvent) bool {
    const s: *State = @ptrCast(*State, ctx);
    if (ev.kind != .mouse_up and !(ev.kind == .key and ev.code == std_ui.KEY_ENTER)) return false;
    if (id == ui.W_HELP_CLOSE) {
        closeHelp(s, ev.now_ms);
        return true;
    }
    if (id == ui.W_ADD_OK) {
        submitAdd(s);
        return true;
    }
    if (id == ui.W_ADD_CANCEL) {
        closeAdd(s);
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

pub fn initState(s: *State, arena: *arena_mod.Arena, backend: std_ui.UiBackend, base: []const u8) void {
    ui.initState(s, arena, backend, base);
    setEventHook(s);

    ui_app.confirmConfigure(&s.confirm, ui.W_CONFIRM, @ptrCast(*void, s), confirmAction);
    s.qr_ops = QrOps{ .ctx = @ptrCast(*void, s), .show_fn = defaultQrShow, .poll_fn = defaultQrPoll };
    s.refresh_ops = RefreshOps{ .ctx = @ptrCast(*void, s), .start_fn = defaultRefreshStart, .poll_fn = defaultRefreshPoll, .cancel_fn = defaultRefreshCancel };
    loadStore(s);
    ui.rebuildView(s);
    syncPreview(s);
    ui.setFocusId(s, ui.W_TABLE);
}

pub fn draw(s: *State, now_ms: u32) void {
    ui.drawState(s, now_ms);
}

pub fn dumpCells(s: *State, out: []u8) usize {
    return ui.dumpCells(s, out);
}

pub fn dumpSemantic(s: *State, out: []u8) usize {
    return ui.dumpSemantic(s, out);
}

pub fn statusText(s: *State) []const u8 {
    return ui.statusText(s);
}

pub fn handleEvent(s: *State, ev: *std_ui.UiEvent) bool {
    ui_replay.normalizeEventCode(ev);
    s.now_ms = ev.now_ms;
    if (s.quit_requested) return true;
    if (s.refreshing) pollRefresh(s);
    if (s.qr_open and ev.kind == .timer) {
        if (s.qr_ops.poll_fn(s.qr_ops.ctx)) s.qr_open = false;
    }
    if (ev.kind == .timer) return true;
    if (s.help.open) {
        if (ev.kind == .key) {
            if (ev.code == std_ui_keys.KEY_F1 or ev.code == std_ui.KEY_ESC or ev.code == std_ui.KEY_ENTER) {
                closeHelp(s, ev.now_ms);
                return true;
            }
        }
        if (ev.kind == .mouse_down or ev.kind == .mouse_up or ev.kind == .mouse_move) {
            _ = std_ui.uiHandle(&s.ui, ev);
        }
        return true;
    }
    if (ev.kind == .key) {
        if (s.modal != ui.MODAL_NONE) {
            handleModalEvent(s, ev);
            return true;
        }
        if (ev.code == std_ui_keys.KEY_F1) {
            openHelp(s, ev.now_ms);
            return true;
        }
        if (ctrlDown(ev) and isLetter(ev.code, 116)) {
            _ = ui_app.handleCtrlT(&s.ui, ev, s.theme_ctx, s.theme_cycle_fn);
            return true;
        }
        if (ctrlDown(ev) and ev.code >= 48 and ev.code <= 57) {
            switchTab(s, @intCast(u8, ev.code - 48));
            return true;
        }
        if (ctrlDown(ev) and isLetter(ev.code, 114)) {
            startRefresh(s);
            return true;
        }
        if (ctrlDown(ev) and isLetter(ev.code, 99)) {
            copyUrlAction(s);
            return true;
        }
        if (ctrlDown(ev) and isLetter(ev.code, 102)) {
            return true;
        }
        if (ev.code == std_ui.KEY_ESC) {
            escHierarchy(s, ev.now_ms);
            return true;
        }
        if (s.search_mode) {
            if (ev.code == std_ui.KEY_BACKSPACE) {
                searchBackspace(s);
                return true;
            }
            if (ev.code == std_ui.KEY_DELETE) {
                s.search_len = 0;
                s.search_buf[0] = 0;
                ui.rebuildView(s);
                syncPreview(s);
                return true;
            }
            if (ev.code == std_ui.KEY_ENTER) {
                s.search_mode = false;
                return true;
            }
            const ch = eventChar(ev);
            if (ch != 0) {
                searchAppend(s, ch);
                return true;
            }
            return true;
        }
        if (ev.code == std_ui.KEY_ENTER) {
            if (s.ui.focus == ui.W_PAGER) return true;
            enterRead(s);
            return true;
        }
        if (s.ui.focus == ui.W_PAGER) {
            if (pagerNav(s, ev.code)) return true;
        }
        if (s.ui.focus == ui.W_TABLE or s.ui.focus == 0) {
            if (tableNav(s, ev.code)) return true;
        }
        const ch = eventChar(ev);
        if (ch != 0 and handleCommandChar(s, ch, ev.now_ms)) return true;
        return false;
    }
    if (ev.kind == .char) {
        if (s.modal != ui.MODAL_NONE) {
            handleModalEvent(s, ev);
            return true;
        }
        if (s.search_mode) {
            if (ev.ch == 8 or ev.ch == 127) {
                searchBackspace(s);
            } else {
                searchAppend(s, ev.ch);
            }
            return true;
        }
        if (s.ui.focus == ui.W_PAGER and ev.ch == 32) {
            if (pagerNav(s, 32)) return true;
        }
        if (handleCommandChar(s, ev.ch, ev.now_ms)) return true;
        return false;
    }
    if (ev.kind == .mouse_down or ev.kind == .mouse_up or ev.kind == .mouse_move or ev.kind == .wheel) {
        if (s.modal != ui.MODAL_NONE) {
            handleModalEvent(s, ev);
            return true;
        }
        _ = std_ui.uiHandle(&s.ui, ev);
        if (ui.findWidgetIndex(s, ui.W_TABS)) |ti| {
            const sel = s.ui.states[ti].sel_index;
            if (sel >= 0 and sel != @intCast(i32, s.cur_tab)) {
                switchTab(s, @intCast(u8, sel));
            }
        }
        syncPreview(s);
        return true;
    }
    if (ev.kind == .resize) {
        _ = std_ui.uiHandle(&s.ui, ev);
        return true;
    }
    if (ev.kind == .focus_in or ev.kind == .focus_out or ev.kind == .command) {
        return std_ui.uiHandle(&s.ui, ev);
    }
    return false;
}
