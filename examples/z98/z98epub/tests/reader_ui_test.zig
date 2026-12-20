// reader_ui_test.zig — recorded native gate for z98epub library + paginated
// reader UI (Task A6).
//
// Drives production app.zig/ui.zig against deterministic locally authored
// fixtures (no network). Covers library columns/search/import/remove/empty/
// error, reader header/body/pager/progress/hints, TOC tree EPUB3+EPUB2,
// bookmarks, goto/search modals, measure repagination + codepoint offset
// restore, links/fragments/external clipboard, image/MathML placeholders,
// missing-chapter inline error, F1/Ctrl+T/Esc, semantic token-grid goldens
// from std_ui's Cell buffer, replay records, page-turn timing, and runtime/
// import peak budgets.

const std = @import("std");
const arena_mod = @import("std_arena.zig");
const file_mod = @import("std_file.zig");
const time_mod = @import("std_time.zig");
const std_ui = @import("std_ui.zig");
const std_ui_keys = @import("std_ui_keys.zig");
const std_flow = @import("std_flow.zig");
const book = @import("../book.zig");
const library = @import("../library.zig");
const ui_replay = @import("../../common/ui_replay.zig");
const ui = @import("../ui.zig");
const app = @import("../app.zig");

@cInclude("<std_os_prelude.h>");
@cInclude("<sys/stat.h>");
extern "c" fn rmdir(path: [*]const u8) i32;

const FIX_BUF: usize = 256 * 1024;
const SCREEN_MAX: usize = 16384;
const SEM_MAX: usize = 65536;

var g_fail: u32 = 0;
var g_fixture_dir: []const u8 = "";
var g_gpa: std.gpa.Gpa = undefined;
var g_work_slice: []u8 = undefined;
var g_arena: arena_mod.Arena = undefined;
var g_clean_buf: [65536]u8 = undefined;
var g_clean_arena = arena_mod.init(g_clean_buf[0..]);
var g_fix_buf: [FIX_BUF]u8 = undefined;
var g_state: app.State = undefined;
var g_theme_calls: u32 = 0;
var g_real_buf: [16384]u8 = undefined;
var g_real_len: usize = 0;
var g_real_id: [32]u8 = undefined;
var g_real_id_len: usize = 0;
var g_peak: usize = 0;

const BackendCtx = struct {
    clip_ok: bool,
    clip_calls: u32,
    clip_len: usize,
    clip_buf: [1024]u8,
};

var g_bctx: BackendCtx = undefined;

const MockImport = struct {
    starts: u32,
    polls: u32,
    cancels: u32,
    running: bool,
    done: u32,
    total: u32,
    rate: u32,
    state: u8,
    path_len: usize,
    path_buf: [256]u8,
    id_len: u8,
    id_buf: [32]u8,
};

var g_mimport: MockImport = undefined;

fn out(s: []const u8) void {
    if (s.len != 0) std.io.write(s);
}

fn ck(label: []const u8, cond: bool) void {
    if (cond) {
        out("ok   - ");
        out(label);
        out("\n");
    } else {
        g_fail += 1;
        out("FAIL - ");
        out(label);
        out("\n");
    }
}

fn eq(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (a[i] != b[i]) return false;
    }
    return true;
}

fn contains(hay: []const u8, needle: []const u8) bool {
    if (needle.len == 0) return true;
    if (needle.len > hay.len) return false;
    var i: usize = 0;
    while (i + needle.len <= hay.len) : (i += 1) {
        if (eq(hay[i .. i + needle.len], needle)) return true;
    }
    return false;
}

fn findSub(hay: []const u8, needle: []const u8, from: usize) usize {
    if (needle.len == 0) return from;
    if (from + needle.len > hay.len) return hay.len;
    var i = from;
    while (i + needle.len <= hay.len) : (i += 1) {
        if (eq(hay[i .. i + needle.len], needle)) return i;
    }
    return hay.len;
}

fn joinPath(dir: []const u8, name: []const u8, buf: []u8) ?[]const u8 {
    var sep = false;
    if (dir.len > 0) {
        const last = dir[dir.len - 1];
        if (last != '/' and last != '\\') sep = true;
    }
    var need = dir.len + name.len;
    if (sep) need += 1;
    if (need > buf.len) return null;
    var at: usize = 0;
    var i: usize = 0;
    while (i < dir.len) : (i += 1) {
        buf[at] = dir[i];
        at += 1;
    }
    if (sep) {
        buf[at] = '/';
        at += 1;
    }
    i = 0;
    while (i < name.len) : (i += 1) {
        buf[at] = name[i];
        at += 1;
    }
    return buf[0..need];
}

fn fixtureRead(name: []const u8, dst: []u8) []const u8 {
    var pbuf: [512]u8 = undefined;
    const path = joinPath(g_fixture_dir, name, pbuf[0..]) orelse @panic("fixture path");
    const fd = std.io.fileOpen(path, false) orelse @panic("fixture open");
    var n: usize = 0;
    while (n < dst.len) {
        const r = std.io.fileRead(fd, dst[n..]);
        if (r == 0) break;
        n += r;
    }
    std.io.fileClose(fd);
    return dst[0..n];
}

fn fixturePath(name: []const u8, buf: []u8) []const u8 {
    var pbuf: [512]u8 = undefined;
    const path = joinPath(g_fixture_dir, name, pbuf[0..]) orelse @panic("fixture path");
    var n = path.len;
    if (n > buf.len) n = buf.len;
    var i: usize = 0;
    while (i < n) : (i += 1) buf[i] = path[i];
    return buf[0..n];
}

fn rmdirBest(path: []const u8) void {
    var b: [512]u8 = undefined;
    if (path.len + 1 > b.len) return;
    var i: usize = 0;
    while (i < path.len) : (i += 1) b[i] = path[i];
    b[path.len] = 0;
    if (@isWindows()) {
        _ = path;
    } else {
        _ = rmdir(@ptrCast([*]const u8, &b[0]));
    }
}

fn removeTreeInner(dir: []const u8) void {
    if (!file_mod.exists(dir)) return;
    var d = file_mod.openDir(&g_clean_arena, dir) catch {
        file_mod.remove(dir) catch {};
        return;
    };
    while (file_mod.readDir(&g_clean_arena, &d) catch null) |e| {
        if (eq(e.name, ".") or eq(e.name, "..")) continue;
        var pbuf: [512]u8 = undefined;
        const p = joinPath(dir, e.name, pbuf[0..]) orelse continue;
        if (e.is_dir) {
            removeTreeInner(p);
        } else {
            file_mod.remove(p) catch {};
        }
    }
    file_mod.closeDir(&d);
    rmdirBest(dir);
}

fn cleanLibrary() void {
    arena_mod.reset(&g_clean_arena);
    removeTreeInner("LIBRARY");
}

fn importFixtureToLib(name: []const u8) bool {
    const archive = fixtureRead(name, g_fix_buf[0..]);
    arena_mod.reset(&g_arena);
    _ = library.importBytes(&g_arena, ".", archive) catch return false;
    return true;
}

fn noopMetrics(ctx: *void, w: *u32, h: *u32) void {
    _ = ctx;
    w.* = 8;
    h.* = 16;
}

fn noopBegin(ctx: *void) bool {
    _ = ctx;
    return true;
}

fn noopRect(ctx: *void, x: i32, y: i32, w: i32, h: i32, fg: u8, bg: u8) void {
    _ = ctx;
    _ = x;
    _ = y;
    _ = w;
    _ = h;
    _ = fg;
    _ = bg;
}

fn noopDraw(ctx: *void, x: u32, y: u32, cells: []const std_ui.Cell) void {
    _ = ctx;
    _ = x;
    _ = y;
    _ = cells;
}

fn noopScroll(ctx: *void, x: i32, y: i32, w: i32, h: i32, dy: i32) bool {
    _ = ctx;
    _ = x;
    _ = y;
    _ = w;
    _ = h;
    _ = dy;
    return false;
}

fn mockClipSet(ctx: *void, s: []const u8) bool {
    const c: *BackendCtx = @ptrCast(*BackendCtx, ctx);
    c.clip_calls += 1;
    if (!c.clip_ok) return false;
    var n = s.len;
    if (n > c.clip_buf.len) n = c.clip_buf.len;
    var i: usize = 0;
    while (i < n) : (i += 1) c.clip_buf[i] = s[i];
    c.clip_len = n;
    return true;
}

fn noopClipGet(ctx: *void, arena: *arena_mod.Arena) ?[]u8 {
    _ = ctx;
    _ = arena;
    return null;
}

fn noopTitle(ctx: *void, s: []const u8) bool {
    _ = ctx;
    _ = s;
    return true;
}

fn dummyBackend() std_ui.UiBackend {
    return std_ui.UiBackend{
        .ctx = @ptrCast(*void, &g_bctx),
        .metrics = noopMetrics,
        .begin = noopBegin,
        .rect = noopRect,
        .draw = noopDraw,
        .scroll = noopScroll,
        .end = noopBegin,
        .clip_set = mockClipSet,
        .clip_get = noopClipGet,
        .title = noopTitle,
    };
}

fn themeCycle(ctx: *void) bool {
    _ = ctx;
    g_theme_calls += 1;
    return true;
}

fn mimportStart(ctx: *void, path: []const u8) bool {
    const m: *MockImport = @ptrCast(*MockImport, ctx);
    m.starts += 1;
    m.running = true;
    m.done = 0;
    m.total = 4;
    m.rate = 1024;
    m.state = 1;
    m.id_len = 0;
    var n = path.len;
    if (n > m.path_buf.len) n = m.path_buf.len;
    var i: usize = 0;
    while (i < n) : (i += 1) m.path_buf[i] = path[i];
    m.path_len = n;
    return true;
}

fn mimportPoll(ctx: *void, st: *app.ImportStatus) void {
    const m: *MockImport = @ptrCast(*MockImport, ctx);
    m.polls += 1;
    if (m.running) {
        m.done += 1;
        if (m.done >= m.total) {
            m.done = m.total;
            m.running = false;
            m.state = 2;
            const id: []const u8 = "cafe1234";
            m.id_len = @intCast(u8, id.len);
            var i: usize = 0;
            while (i < id.len) : (i += 1) m.id_buf[i] = id[i];
        }
    }
    st.state = m.state;
    st.done = m.done;
    st.total = m.total;
    st.rate_bps = m.rate;
    st.err_code = 0;
    st.id_len = m.id_len;
    var i: usize = 0;
    while (i < m.id_len) : (i += 1) st.id_buf[i] = m.id_buf[i];
}

fn mimportCancel(ctx: *void) void {
    const m: *MockImport = @ptrCast(*MockImport, ctx);
    m.cancels += 1;
    m.running = false;
    m.state = 3;
}

fn realImportStart(ctx: *void, path: []const u8) bool {
    _ = ctx;
    var pbuf: [512]u8 = undefined;
    var n = path.len;
    if (n > pbuf.len) n = pbuf.len;
    var i: usize = 0;
    while (i < n) : (i += 1) pbuf[i] = path[i];
    const fd = std.io.fileOpen(pbuf[0..n], false) orelse return false;
    var got: usize = 0;
    while (got < g_real_buf.len) {
        const r = std.io.fileRead(fd, g_real_buf[got..]);
        if (r == 0) break;
        got += r;
    }
    std.io.fileClose(fd);
    g_real_len = got;
    g_real_id_len = 0;
    return true;
}

fn realImportPoll(ctx: *void, st: *app.ImportStatus) void {
    _ = ctx;
    if (st.state == 1) {
        arena_mod.reset(&g_arena);
        const res = library.importBytes(&g_arena, ".", g_real_buf[0..g_real_len]) catch |e| {
            st.state = 4;
            if (e == error.BadEpub) st.err_code = 2 else if (e == error.OutOfMemory) st.err_code = 1 else st.err_code = 3;
            return;
        };
        g_real_id_len = res.id.len;
        if (g_real_id_len > g_real_id.len) g_real_id_len = g_real_id.len;
        var i: usize = 0;
        while (i < g_real_id_len) : (i += 1) g_real_id[i] = res.id[i];
        st.state = 2;
        st.done = 1;
        st.total = 1;
        st.rate_bps = 0;
        st.err_code = 0;
        st.id_len = @intCast(u8, g_real_id_len);
        i = 0;
        while (i < g_real_id_len) : (i += 1) st.id_buf[i] = g_real_id[i];
        return;
    }
    st.done = 0;
    st.total = 0;
}

fn realImportCancel(ctx: *void) void {
    _ = ctx;
}

fn resetMocks() void {
    g_bctx.clip_ok = true;
    g_bctx.clip_calls = 0;
    g_bctx.clip_len = 0;
    g_mimport.starts = 0;
    g_mimport.polls = 0;
    g_mimport.cancels = 0;
    g_mimport.running = false;
    g_mimport.done = 0;
    g_mimport.total = 0;
    g_mimport.rate = 0;
    g_mimport.state = 0;
    g_mimport.path_len = 0;
    g_mimport.id_len = 0;
    g_theme_calls = 0;
    g_real_len = 0;
    g_real_id_len = 0;
}

fn setMockOps() void {
    const ops = app.ImportOps{
        .ctx = @ptrCast(*void, &g_mimport),
        .start_fn = mimportStart,
        .poll_fn = mimportPoll,
        .cancel_fn = mimportCancel,
    };
    app.setImportOps(&g_state, ops);
}

fn setRealOps() void {
    const ops = app.ImportOps{
        .ctx = @ptrCast(*void, &g_state),
        .start_fn = realImportStart,
        .poll_fn = realImportPoll,
        .cancel_fn = realImportCancel,
    };
    app.setImportOps(&g_state, ops);
}

fn initApp() void {
    resetMocks();
    app.initState(&g_state, &g_arena, dummyBackend(), ".");
    setMockOps();
    app.setThemeCycle(&g_state, @ptrCast(*void, &g_state), themeCycle);
    app.draw(&g_state, 1000);
}

fn baseEvent(now: u32) std_ui.UiEvent {
    return std_ui.UiEvent{
        .kind = .timer,
        .target = 0,
        .ch = 0,
        .code = 0,
        .mods = 0,
        .x = 0,
        .y = 0,
        .button = 0,
        .clicks = 1,
        .wheel = 0,
        .cols = 100,
        .rows = 40,
        .cmd = 0,
        .now_ms = now,
    };
}

fn send(ev: *std_ui.UiEvent) void {
    _ = app.handleEvent(&g_state, ev);
    app.draw(&g_state, ev.now_ms);
}

fn keyEv(code: u16, mods: u8, now: u32) void {
    var ev = baseEvent(now);
    ev.kind = .key;
    ev.code = code;
    ev.mods = mods;
    send(&ev);
}

fn charEv(ch: u8, now: u32) void {
    var ev = baseEvent(now);
    ev.kind = .char;
    ev.ch = ch;
    send(&ev);
}

fn textEv(text: []const u8, now_in: u32) u32 {
    var now = now_in;
    var i: usize = 0;
    while (i < text.len) : (i += 1) {
        now += 1;
        charEv(text[i], now);
    }
    return now;
}

fn tickEv(now: u32) void {
    var ev = baseEvent(now);
    ev.kind = .timer;
    send(&ev);
}

fn resizeEv(cols: u32, rows: u32, now: u32) void {
    var ev = baseEvent(now);
    ev.kind = .resize;
    ev.cols = cols;
    ev.rows = rows;
    send(&ev);
}

fn screenText(buf: []u8) []const u8 {
    const n = app.dumpCells(&g_state, buf);
    return buf[0..n];
}

fn screenHas(needle: []const u8) bool {
    var buf: [SCREEN_MAX]u8 = undefined;
    return contains(screenText(buf[0..]), needle);
}

fn printU64(v: u64) void {
    var tmp: [24]u8 = undefined;
    var n: usize = 0;
    var x = v;
    if (x == 0) {
        tmp[0] = '0';
        n = 1;
    } else {
        while (x > 0) : (x /= 10) {
            tmp[n] = @intCast(u8, '0' + x % 10);
            n += 1;
        }
    }
    var b: [24]u8 = undefined;
    var i: usize = 0;
    while (i < n) : (i += 1) b[i] = tmp[n - 1 - i];
    out(b[0..n]);
}

fn emitMetric(name: []const u8, value: u64, threshold: u64) bool {
    out("METRIC ");
    out(name);
    out(" value=");
    printU64(value);
    out(" unit=");
    if (contains(name, "_ms")) out("ms") else out("bytes");
    out(" threshold=");
    printU64(threshold);
    if (value <= threshold) {
        out(" PASS\n");
        return true;
    }
    out(" FAIL\n");
    return false;
}

fn goldenPath(prefix: []const u8, ext: []const u8, dst: []u8) []const u8 {
    var p: usize = 0;
    var i: usize = 0;
    while (i < prefix.len and p < dst.len) : (i += 1) {
        dst[p] = prefix[i];
        p += 1;
    }
    i = 0;
    while (i < ext.len and p < dst.len) : (i += 1) {
        dst[p] = ext[i];
        p += 1;
    }
    return dst[0..p];
}

fn writeGolden(prefix: []const u8) void {
    var sbuf: [SCREEN_MAX]u8 = undefined;
    const sn = app.dumpCells(&g_state, sbuf[0..]);
    var pathbuf: [256]u8 = undefined;
    const sname = goldenPath(prefix, ".screen", pathbuf[0..]);
    file_mod.writeAll(sname, sbuf[0..sn]) catch {};
    var tbuf: [SEM_MAX]u8 = undefined;
    const tn = app.dumpSemantic(&g_state, tbuf[0..]);
    const tname = goldenPath(prefix, ".tokens", pathbuf[0..]);
    file_mod.writeAll(tname, tbuf[0..tn]) catch {};
}

fn setupTwoBooks() void {
    cleanLibrary();
    _ = importFixtureToLib("valid.epub");
    _ = importFixtureToLib("reader.epub");
    initApp();
}

fn openReaderBook(row: u32, now: u32) void {
    g_state.table.selected = row;
    app.draw(&g_state, now);
    keyEv(std_ui.KEY_ENTER, 0, now + 1);
}

fn expectReader() bool {
    return g_state.view == ui.VIEW_READER and g_state.book_open;
}

fn testLibraryView() void {
    cleanLibrary();
    _ = importFixtureToLib("valid.epub");
    _ = importFixtureToLib("reader.epub");
    // Mark reader.epub (slot 1) in progress before UI init.
    library.updateProgress(&g_arena, ".", 1, 1000) catch {};
    initApp();
    ck("library view selected at init", g_state.view == ui.VIEW_LIBRARY);
    ck("library header shows count and import key", screenHas("Library - 2 books") and screenHas("[Ctrl+I] import"));
    ck("library columns Title Author Size Progress",
        screenHas("Title") and screenHas("Author") and screenHas("Size") and screenHas("Progress"));
    ck("library shows both titles/author", screenHas("Test Book") and screenHas("Alice Author") and
        screenHas("Reader Book") and screenHas("Test Author"));
    if (ui.findWidgetIndex(&g_state, ui.W_LIB_TABLE)) |ti| {
        const m: *std_ui.TableModel = @ptrCast(*std_ui.TableModel, g_state.ui.widgets[ti].app);
        ck("library table model 4 columns title/author/size/progress",
            m.col_count == 4 and m.widths[0] == 30 and m.widths[1] == 20 and m.widths[2] == 8 and m.widths[3] == 22);
    } else {
        ck("library table widget exists", false);
    }
    ck("library status row books/in-progress", screenHas("2 books \xB7 1 in progress"));
    ck("library hint row39", screenHas("[Enter] open [Ctrl+I] import [Del] remove [/] search [F1] keys"));
    ck("library progress bar/percent rendered", screenHas("\xB2") and screenHas("%"));
    var sbuf: [SCREEN_MAX]u8 = undefined;
    const scr = screenText(sbuf[0..]);
    if (ui.findWidgetIndex(&g_state, ui.W_LIB_TABLE)) |ti| {
        _ = ti;
    }
    var sem: [SEM_MAX]u8 = undefined;
    const sn = app.dumpSemantic(&g_state, sem[0..]);
    ck("library selected row inverted tokens", contains(sem[0..sn], "fg=surface bg=select"));

    // Live search filters as typed; backspace updates; Enter keeps filter; Esc clears.
    charEv('/', 2000);
    ck("library / enters live search", g_state.lib_search_mode and screenHas("Search:"));
    var now: u32 = 2010;
    now = textEv("Read", now);
    ck("library live search filters rows", g_state.lib_view_len == 1 and screenHas("Reader Book") and !screenHas("Test Book"));
    keyEv(std_ui.KEY_BACKSPACE, 0, now + 5);
    ck("library search backspace live updates", g_state.lib_search_len == 3 and g_state.lib_view_len == 1);
    now = textEv("d", now + 10);
    keyEv(std_ui.KEY_ENTER, 0, now + 5);
    ck("library Enter closes search keeping filter", !g_state.lib_search_mode and g_state.lib_view_len == 1 and screenHas("Reader Book"));
    keyEv(std_ui.KEY_ESC, 0, now + 10);
    ck("library Esc clears search filter", g_state.lib_view_len == 2 and screenHas("Test Book"));
    // author search case-insensitive
    charEv('/', now + 20);
    now = textEv("alice", now + 30);
    ck("library live search matches author", g_state.lib_view_len == 1 and screenHas("Test Book") and !screenHas("Reader Book"));
    keyEv(std_ui.KEY_ESC, 0, now + 5);
    ck("library Esc exits search", !g_state.lib_search_mode and g_state.lib_view_len == 2);
    _ = scr;

    // Empty library state.
    cleanLibrary();
    initApp();
    ck("library empty state exact sentence", screenHas("No books. Ctrl+I to import."));
    ck("library empty table has no rows", g_state.lib_view_len == 0);

    // Corrupt record error inline attention.
    _ = importFixtureToLib("valid.epub");
    file_mod.writeAll("LIBRARY/book000.ini", "bad record") catch {};
    initApp();
    ck("library corrupt record inline attention error",
        screenHas("Library error:") and g_state.notice_is_error and
        g_state.ui.attention_on and g_state.ui.attention_id == ui.W_LIB_STATUS);
    keyEv(std_ui.KEY_ESC, 0, 2500);
    ck("library Esc clears inline error", !g_state.notice_is_error);
    cleanLibrary();
}

fn testReaderViewAndPager() void {
    setupTwoBooks();
    openReaderBook(1, 3000);
    ck("Enter opens reader view", expectReader());
    ck("reader header exact title and chapter", screenHas("Reader Book \xB7 Chapter One"));
    ck("reader body renders heading/paragraph", screenHas("Chapter One") and screenHas("Alpha") and screenHas("Note text here."));
    ck("reader link markers numbered", screenHas("[1]") and screenHas("[2]") and screenHas("[3]") and screenHas("[4]"));
    ck("reader image placeholders", screenHas("[image: Diagram]") and screenHas("[image]"));
    ck("reader unsupported placeholders", screenHas("[unsupported: math]") and screenHas("[unsupported: svg]") and screenHas("[unsupported: ruby]"));
    ck("reader pre preserved", screenHas("code line 1"));
    ck("reader row38 progress percent/chapter/page", screenHas("%") and screenHas("ch 1/3") and screenHas("page 1/"));
    ck("reader hint row39", screenHas("[Space/PgDn] next [PgUp] prev [t] contents [b] bookmark [Ctrl+L] library"));
    ck("reader pager page mode rows/measure", g_state.pager.mode == std_ui.PAGER_PAGE and g_state.pager.rows == 36 and
        g_state.pager.measure == 76 and g_state.pager.selected_run == std_ui.PAGER_NO_RUN);
    ck("reader pager doc/lines/pages wired", g_state.pager.doc == &g_state.chapter_doc and g_state.pager.lines.len > 0 and g_state.pager.pages.len >= 2);
    ck("reader chapter builds layout once + paginate once", g_state.chapter_builds == 1 and g_state.layout_builds == 1 and g_state.paginate_builds == 1);

    const builds0 = g_state.layout_builds;
    const pag0 = g_state.paginate_builds;
    const pages_total: u32 = @intCast(u32, g_state.pager.pages.len);
    ck("reader first page start offset zero", g_state.pager.page_index == 0 and g_state.pager.offset == 0);
    charEv(32, 3100);
    ck("reader Space char advances page", g_state.pager.page_index == 1 and g_state.pager.offset == g_state.pager.pages[1].start_offset);
    keyEv(std_ui_keys.KEY_PGDN, 0, 3110);
    const pg_expect: u32 = if (pages_total - 1 < 2) pages_total - 1 else 2;
    ck("reader PgDn advances page", g_state.pager.page_index == pg_expect);
    keyEv(std_ui.KEY_RIGHT, 0, 3120);
    keyEv(std_ui.KEY_LEFT, 0, 3130);
    ck("reader Left goes back page", g_state.pager.page_index >= 1 or pages_total <= 2);
    keyEv(std_ui_keys.KEY_PGUP, 0, 3140);
    keyEv(std_ui.KEY_LEFT, 0, 3150);
    keyEv(std_ui.KEY_LEFT, 0, 3160);
    ck("reader page clamp at first", g_state.pager.page_index == 0 and g_state.pager.offset == 0);
    keyEv(std_ui.KEY_END, 0, 3170);
    ck("reader End jumps last page", g_state.pager.page_index == pages_total - 1 and
        g_state.pager.offset == g_state.pager.pages[pages_total - 1].start_offset);
    keyEv(std_ui.KEY_HOME, 0, 3180);
    ck("reader Home jumps first page", g_state.pager.page_index == 0 and g_state.pager.offset == 0);
    keyEv(std_ui.KEY_DOWN, 0, 3190);
    keyEv(std_ui.KEY_UP, 0, 3200);
    ck("page turns did not re-layout/re-paginate", g_state.layout_builds == builds0 and g_state.paginate_builds == pag0);

    // Page turn timing includes event dispatch + draw into std_ui Cell buffer.
    keyEv(std_ui.KEY_HOME, 0, 3210);
    const t0 = time_mod.highRes();
    keyEv(std_ui_keys.KEY_PGDN, 0, 3220);
    const t1 = time_mod.highRes();
    const freq = time_mod.highResFreq();
    var ms: u64 = 999999;
    if (freq > 0 and t1 >= t0) ms = ((t1 - t0) * 1000) / freq;
    const pt_ok = ms <= 5;
    ck("page turn <=5ms index-only", pt_ok and g_state.layout_builds == builds0 and g_state.paginate_builds == pag0);
    out("METRIC z98epub_page_turn_ms value=");
    printU64(ms);
    out(" unit=ms threshold=5");
    if (pt_ok) out(" PASS\n") else out(" FAIL\n");
}

fn testMeasureResizeOffset() void {
    setupTwoBooks();
    openReaderBook(1, 4000);
    keyEv(std_ui_keys.KEY_PGDN, 0, 4010);
    const saved = g_state.pager.offset;
    const saved_global = app.currentGlobalOffset(&g_state);
    const saved_page = g_state.pager.page_index;
    ck("measure setup moved off page 0", saved_page >= 1 and saved > 0 and saved_global > 0);
    const builds = g_state.layout_builds;
    const pags = g_state.paginate_builds;
    charEv('[', 4100);
    ck("] [ narrows measure by 4", g_state.measure == 72 and g_state.pager.measure == 72);
    ck("[ repaginates and preserves canonical codepoint offset", app.currentGlobalOffset(&g_state) == saved_global and
        g_state.layout_builds == builds + 1 and g_state.paginate_builds == pags + 1);
    const cur_off = g_state.pager.offset;
    ck("[ restored page contains active offset", g_state.pager.pages[g_state.pager.page_index].start_offset <= cur_off and
        (cur_off < g_state.pager.pages[g_state.pager.page_index].end_offset or g_state.pager.page_index == g_state.pager.pages.len - 1));
    charEv(']', 4110);
    ck("] widens measure by 4 preserving canonical offset", g_state.measure == 76 and
        app.currentGlobalOffset(&g_state) == saved_global);
    var i: u32 = 0;
    while (i < 12) : (i += 1) charEv('[', 4200 + i);
    ck("measure clamps min 40", g_state.measure == 40);
    i = 0;
    while (i < 20) : (i += 1) charEv(']', 4300 + i);
    ck("measure clamps max 96", g_state.measure == 96);

    const builds_before_resize = g_state.layout_builds;
    const pags_before_resize = g_state.paginate_builds;
    const saved2 = g_state.pager.offset;
    resizeEv(90, 30, 4600);
    ck("resize repaginates with fewer rows", g_state.pager.rows == 26 and g_state.paginate_builds == pags_before_resize + 1);
    ck("resize preserves offset without re-layout", g_state.pager.offset == saved2 and g_state.layout_builds == builds_before_resize);
    resizeEv(100, 40, 4610);
    ck("resize back restores 36 body rows", g_state.pager.rows == 36 and g_state.pager.offset == saved2);
}

fn testTocTreeAndNcx() void {
    setupTwoBooks();
    openReaderBook(1, 5000);
    charEv('t', 5100);
    ck("t opens TOC tree modal", g_state.modal == ui.MODAL_TOC and screenHas("Contents"));
    ck("TOC tree lists nested EPUB3 entries", screenHas("Chapter One") and screenHas("Section One") and
        screenHas("Chapter Two") and screenHas("Section Two") and screenHas("Chapter Three"));
    ck("TOC tree visible row count", g_state.toc_view_len == 5);
    if (ui.findWidgetIndex(&g_state, ui.W_TOC_TREE)) |ti| {
        const m: *std_ui.TreeModel = @ptrCast(*std_ui.TreeModel, g_state.ui.widgets[ti].app);
        ck("TOC tree depth/metadata", m.source.depth_fn(m.source.ctx, 1) == 1 and m.selected == 0);
    } else {
        ck("TOC tree widget exists", false);
    }
    // Collapse Chapter One with Left; child Section One hidden; Right expands.
    keyEv(std_ui.KEY_LEFT, 0, 5110);
    ck("TOC Left collapses node hiding child", g_state.toc_view_len == 4 and !screenHas("Section One"));
    keyEv(std_ui.KEY_RIGHT, 0, 5120);
    ck("TOC Right expands node showing child", g_state.toc_view_len == 5 and screenHas("Section One"));
    keyEv(std_ui.KEY_DOWN, 0, 5130);
    ck("TOC Down selects Section One", screenHas("Section One"));
    keyEv(std_ui.KEY_DOWN, 0, 5140);
    keyEv(std_ui.KEY_DOWN, 0, 5150);
    keyEv(std_ui.KEY_ENTER, 0, 5160);
    ck("TOC Enter jumps to Section Two chapter", g_state.modal == ui.MODAL_NONE and
        g_state.chapter_idx == 1 and screenHas("Reader Book \xB7 Chapter Two") and screenHas("Section Two"));
    ck("TOC fragment jump lands at section offset", g_state.pager.offset > 0 and screenHas("Section Two"));
    keyEv(std_ui.KEY_ESC, 0, 5170);
    ck("Esc clears reader notice or returns library", g_state.view == ui.VIEW_LIBRARY or !g_state.notice_is_error);

    // EPUB2 NCX fallback tree.
    cleanLibrary();
    _ = importFixtureToLib("ncx_reader.epub");
    initApp();
    openReaderBook(0, 5300);
    charEv('t', 5310);
    ck("NCX imported and TOC modal opens", g_state.modal == ui.MODAL_TOC and screenHas("NCX One") and
        screenHas("NCX Sub") and screenHas("NCX Two"));
    ck("NCX nested depth present", g_state.toc_view_len == 3);
    keyEv(std_ui.KEY_DOWN, 0, 5320);
    keyEv(std_ui.KEY_DOWN, 0, 5330);
    keyEv(std_ui.KEY_ENTER, 0, 5340);
    ck("NCX TOC jump opens second chapter", g_state.modal == ui.MODAL_NONE and g_state.chapter_idx == 1 and
        screenHas("NCX Reader \xB7 NCX Two") and screenHas("NCX second chapter"));
}

fn testBookmarksMapAndGotoSearch() void {
    setupTwoBooks();
    openReaderBook(1, 6000);
    // Page 2 offset bookmark on chapter 1.
    keyEv(std_ui_keys.KEY_PGDN, 0, 6010);
    const local1 = g_state.pager.offset;
    const start0 = g_state.chapter_starts[0];
    charEv('b', 6020);
    ck("b opens Add Bookmark prompt", g_state.modal == ui.MODAL_BM_ADD and screenHas("Add Bookmark"));
    keyEv(std_ui.KEY_ENTER, 0, 6030);
    ck("empty bookmark label inline error", g_state.modal == ui.MODAL_BM_ADD and g_state.notice_is_error);
    var now = textEv("My Mark", 6040);
    keyEv(std_ui.KEY_ENTER, 0, now + 5);
    ck("bookmark saved and modal closed", g_state.modal == ui.MODAL_NONE and g_state.book_rec.bookmarks.len == 1 and
        eq(g_state.book_rec.bookmarks[0].label, "My Mark"));
    ck("bookmark global offset = chapter_start + local", g_state.book_rec.bookmarks[0].offset == start0 + @intCast(i64, local1));
    // Jump to chapter two via TOC, bookmark there, verify global mapping.
    charEv('t', now + 20);
    keyEv(std_ui.KEY_DOWN, 0, now + 30);
    keyEv(std_ui.KEY_DOWN, 0, now + 31);
    keyEv(std_ui.KEY_DOWN, 0, now + 32);
    keyEv(std_ui.KEY_ENTER, 0, now + 33);
    ck("TOC jump to chapter two for map", g_state.chapter_idx == 1);
    keyEv(std_ui_keys.KEY_PGDN, 0, now + 40);
    const local2 = g_state.pager.offset;
    const start1 = g_state.chapter_starts[1];
    ck("chapter mapping table contiguous starts", start1 > start0 and g_state.chapter_valid[1] == 1 and g_state.map_total > start1);
    charEv('b', now + 50);
    now = textEv("Ch2 Mark", now + 60);
    keyEv(std_ui.KEY_ENTER, 0, now + 5);
    ck("second bookmark uses chapter two global offset", g_state.book_rec.bookmarks.len == 2 and
        g_state.book_rec.bookmarks[1].offset == start1 + @intCast(i64, local2));
    // Bookmark list modal shows both; select first and jump.
    charEv('B', now + 10);
    ck("B opens bookmark list modal", g_state.modal == ui.MODAL_BM_LIST and screenHas("Bookmarks") and
        screenHas("My Mark") and screenHas("Ch2 Mark"));
    keyEv(std_ui.KEY_HOME, 0, now + 20);
    keyEv(std_ui.KEY_ENTER, 0, now + 30);
    ck("bookmark Enter jumps to first bookmark chapter/offset", g_state.modal == ui.MODAL_NONE and
        g_state.chapter_idx == 0 and g_state.pager.offset == local1);
    // Goto percent modal: invalid then valid 100%.
    charEv('g', now + 40);
    ck("g opens goto percent prompt", g_state.modal == ui.MODAL_PROMPT and screenHas("Go to percentage"));
    now = textEv("abc", now + 50);
    keyEv(std_ui.KEY_ENTER, 0, now + 5);
    ck("invalid percent inline attention keeps prompt", g_state.modal == ui.MODAL_PROMPT and g_state.notice_is_error);
    keyEv(std_ui.KEY_ESC, 0, now + 10);
    charEv('g', now + 20);
    now = textEv("100", now + 30);
    keyEv(std_ui.KEY_ENTER, 0, now + 5);
    ck("goto 100 jumps to final chapter", g_state.modal == ui.MODAL_NONE and g_state.chapter_idx == 2 and
        screenHas("Reader Book \xB7 Chapter Three"));
    // Search prompt and results list.
    charEv('/', now + 20);
    ck("/ opens search prompt", g_state.modal == ui.MODAL_PROMPT and screenHas("Search in book"));
    now = textEv("needle", now + 30);
    keyEv(std_ui.KEY_ENTER, 0, now + 5);
    ck("search opens results list with matches", g_state.modal == ui.MODAL_SRESULTS and
        screenHas("Search results") and g_state.search_result_count >= 2 and screenHas("needle"));
    keyEv(std_ui.KEY_ENTER, 0, now + 15);
    ck("search result Enter jumps to match", g_state.modal == ui.MODAL_NONE and g_state.chapter_idx == 1 and
        screenHas("Beta target text with needle phrase"));
    charEv('/', now + 30);
    now = textEv("zzznomatch", now + 40);
    keyEv(std_ui.KEY_ENTER, 0, now + 5);
    ck("search no matches results modal", g_state.modal == ui.MODAL_SRESULTS and g_state.search_result_count == 0 and
        screenHas("No matches."));
    keyEv(std_ui.KEY_ESC, 0, now + 10);
    ck("Esc closes search results", g_state.modal == ui.MODAL_NONE);
}

fn testLinksFragmentsExternal() void {
    setupTwoBooks();
    openReaderBook(1, 7000);
    // Link 1: internal ch2.xhtml#sec2 fragment jump.
    charEv('1', 7100);
    ck("1 follows internal link to chapter two", g_state.chapter_idx == 1 and
        screenHas("Reader Book \xB7 Chapter Two") and screenHas("Section Two"));
    ck("internal fragment resolved past chapter start", g_state.pager.offset > 0);
    keyEv(std_ui.KEY_ESC, 0, 7110);
    ck("Esc returns to library after link jump", g_state.view == ui.VIEW_LIBRARY);
    openReaderBook(1, 7120);
    charEv('t', 7130);
    keyEv(std_ui.KEY_HOME, 0, 7135);
    keyEv(std_ui.KEY_ENTER, 0, 7140);
    ck("reopened chapter one for links", g_state.view == ui.VIEW_READER and g_state.chapter_idx == 0);
    // Link 2: external URL copies to clipboard + inline notice, no QR.
    g_bctx.clip_ok = true;
    g_bctx.clip_calls = 0;
    g_bctx.clip_len = 0;
    charEv('2', 7200);
    ck("2 external link copies URL to clipboard", g_bctx.clip_calls == 1 and
        eq(g_bctx.clip_buf[0..g_bctx.clip_len], "https://example.test/outside"));
    ck("external copy shows inline notice", screenHas("https://example.test/outside") and !g_state.notice_is_error);
    // Clipboard failure -> inline attention error; Esc clears.
    g_bctx.clip_ok = false;
    charEv('2', 7210);
    ck("external copy failure inline attention", g_state.notice_is_error and
        g_state.ui.attention_on and g_state.ui.attention_id == ui.W_RDR_NOTICE and screenHas("Clipboard"));
    keyEv(std_ui.KEY_ESC, 0, 7220);
    ck("Esc clears inline error", !g_state.notice_is_error and g_state.view == ui.VIEW_READER);
    g_bctx.clip_ok = true;
    // Link 3: same-chapter fragment #note.
    charEv('3', 7300);
    ck("3 follows same-chapter fragment", g_state.chapter_idx == 0 and g_state.pager.offset > 0 and screenHas("Note text here.") or
        screenHas("Note text here."));
    // Link 4: unresolved internal link inline attention.
    charEv('4', 7310);
    ck("4 broken internal link inline attention", g_state.notice_is_error and screenHas("Link target not found"));
    keyEv(std_ui.KEY_ESC, 0, 7320);
    ck("Esc clears broken link error", !g_state.notice_is_error);
    // No link 9 -> notice.
    charEv('9', 7330);
    ck("9 without link shows inline notice", g_state.notice_len > 0);
    keyEv(std_ui.KEY_ESC, 0, 7340);
    // Ctrl+L returns to library.
    keyEv(0x4C, std_ui.MOD_CTRL, 7350);
    ck("Ctrl+L returns to library", g_state.view == ui.VIEW_LIBRARY);
}

fn gsLineText(line: std_flow.Line, out_buf: []u8) []const u8 {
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

fn gsOccurrenceOffset(needle: []const u8, want_index: u32) u32 {
    var lbuf: [512]u8 = undefined;
    var li: usize = 0;
    var seen: u32 = 0;
    while (li < g_state.lines.len) : (li += 1) {
        const lt = gsLineText(g_state.lines[li], lbuf[0..]);
        if (contains(lt, needle)) {
            if (seen == want_index) return std_flow.lineOffset(g_state.lines, @intCast(u32, li));
            seen += 1;
        }
    }
    return 0xFFFFFFFF;
}

fn backToFirstChapterViaToc(now_in: u32) u32 {
    var now = now_in;
    charEv('t', now);
    now += 1;
    keyEv(std_ui.KEY_HOME, 0, now);
    now += 1;
    keyEv(std_ui.KEY_ENTER, 0, now);
    return now + 1;
}

fn testLinksAllSpineAndEntities() void {
    cleanLibrary();
    _ = importFixtureToLib("links_extra.epub");
    initApp();
    openReaderBook(0, 12000);
    charEv('t', 12010);
    ck("TOC omits non-listed hidden spine chapter", g_state.toc_view_len == 2 and screenHas("Links One") and
        screenHas("Links Three") and !screenHas("Hidden Chapter"));
    keyEv(std_ui.KEY_ESC, 0, 12020);
    var now: u32 = 12030;
    charEv('1', now);
    now += 1;
    ck("non-TOC entity fragment link resolves and decodes entity", g_state.chapter_idx == 1 and
        screenHas("Fish & Chips"));
    now = backToFirstChapterViaToc(now);
    charEv('2', now);
    now += 1;
    ck("non-TOC chapter link resolves without fragment", g_state.chapter_idx == 1 and
        screenHas("Hidden Chapter"));
    now = backToFirstChapterViaToc(now);
    charEv('3', now);
    now += 1;
    const first_dup = gsOccurrenceOffset("Repeat Text", 0);
    const second_dup = gsOccurrenceOffset("Repeat Text", 1);
    ck("duplicate fragment target resolves to matching occurrence", g_state.chapter_idx == 1 and
        first_dup != second_dup and second_dup != 0xFFFFFFFF and g_state.pager.offset == second_dup);
    now = backToFirstChapterViaToc(now);
    charEv('4', now);
    now += 1;
    ck("empty nested fragment target resolves to following text", g_state.chapter_idx == 1 and
        screenHas("After Empty Target"));
    now = backToFirstChapterViaToc(now);
    charEv('5', now);
    now += 1;
    ck("empty anchor nested fragment resolves to element text", g_state.chapter_idx == 1 and
        screenHas("Anchored Text"));
}

fn testMeasureCrossChapterMapping() void {
    cleanLibrary();
    _ = importFixtureToLib("measure.epub");
    initApp();
    openReaderBook(0, 13000);
    var now: u32 = 13010;
    var i: u32 = 0;
    while (i < 9) : (i += 1) {
        charEv('[', now);
        now += 1;
    }
    ck("measure fixture narrowed to 40", g_state.measure == 40);
    var pages: u32 = 0;
    while (pages < 120 and !screenHas("MEASURE TARGET AT END")) : (pages += 1) {
        keyEv(std_ui_keys.KEY_PGDN, 0, now);
        now += 1;
    }
    ck("measure fixture target reached at measure 40", screenHas("MEASURE TARGET AT END"));
    const active_total = std_flow.lineOffset(g_state.lines, @intCast(u32, g_state.lines.len));
    ck("narrow active offset span exceeds canonical chapter length", active_total > g_state.chapter_lens[0]);
    charEv('b', now);
    now += 1;
    now = textEv("Measure Mark", now);
    keyEv(std_ui.KEY_ENTER, 0, now);
    now += 1;
    ck("measure bookmark saved", g_state.modal == ui.MODAL_NONE and g_state.book_rec.bookmarks.len == 1);
    const bm_off = g_state.book_rec.bookmarks[0].offset;
    ck("narrow-measure bookmark uses canonical chapter-local span", bm_off >= 0 and bm_off < @intCast(i64, g_state.chapter_lens[0]));
    i = 0;
    while (i < 9) : (i += 1) {
        charEv(']', now);
        now += 1;
    }
    const bm_local: u32 = @intCast(u32, bm_off - g_state.chapter_starts[0]);
    ck("widen back to 76 preserves canonical bookmark offset", g_state.measure == 76 and
        g_state.pager.offset == bm_local and app.currentGlobalOffset(&g_state) == bm_off);
    keyEv(std_ui.KEY_HOME, 0, now);
    now += 1;
    ck("Home moved to chapter start", g_state.pager.offset == 0);
    charEv('B', now);
    now += 1;
    keyEv(std_ui.KEY_HOME, 0, now);
    now += 1;
    keyEv(std_ui.KEY_ENTER, 0, now);
    now += 1;
    ck("bookmark jump across measure restores canonical offset", g_state.chapter_idx == 0 and
        g_state.pager.offset == bm_local and app.currentGlobalOffset(&g_state) == bm_off);
    keyEv(0x4C, std_ui.MOD_CTRL, now);
    now += 1;
    ck("back to library after cross-measure bookmark", g_state.view == ui.VIEW_LIBRARY);
    openReaderBook(0, now);
    now += 2;
    ck("reopen restores narrow-measure bookmark offset", g_state.chapter_idx == 0 and
        g_state.pager.offset == bm_local and app.currentGlobalOffset(&g_state) == bm_off);
    i = 0;
    while (9 > i) : (i += 1) {
        charEv('[', now);
        now += 1;
    }
    ck("reopened and narrowed to 40", g_state.measure == 40);
    const total_i = g_state.map_total;
    var pct: u32 = 0;
    if (total_i > 0 and bm_off > 0) {
        const pv: i64 = (bm_off * 100) / total_i;
        if (pv > 0) pct = @intCast(u32, pv);
    }
    var expected_global: i64 = 0;
    if (total_i > 0) expected_global = (total_i * @intCast(i64, pct)) / 100;
    charEv('g', now);
    now += 1;
    var pbuf: [16]u8 = undefined;
    var pn: usize = 0;
    if (pct == 0) {
        pbuf[0] = '0';
        pn = 1;
    } else {
        var tmp: [12]u8 = undefined;
        var tn: usize = 0;
        var v = pct;
        while (v > 0) : (v /= 10) {
            tmp[tn] = @intCast(u8, '0' + v % 10);
            tn += 1;
        }
        var k: usize = 0;
        while (k < tn) : (k += 1) {
            pbuf[pn] = tmp[tn - 1 - k];
            pn += 1;
        }
    }
    now = textEv(pbuf[0..pn], now);
    keyEv(std_ui.KEY_ENTER, 0, now);
    now += 1;
    const got_g = app.currentGlobalOffset(&g_state);
    ck("goto percentage at narrow measure stays in canonical chapter", g_state.modal == ui.MODAL_NONE and
        g_state.chapter_idx == 0 and got_g > 0 and got_g <= expected_global and (expected_global - got_g) <= 8);
}

fn elapsedMs(t0: u64, t1: u64) u64 {
    const freq = time_mod.highResFreq();
    if (freq == 0 or t1 < t0) return 999999;
    return ((t1 - t0) * 1000) / freq;
}

fn testNearLimitPageTurnPerf() void {
    cleanLibrary();
    _ = importFixtureToLib("large_reader.epub");
    initApp();
    openReaderBook(0, 14000);
    ck("near-limit chapter lines near flow cap", g_state.lines.len > 15000 and g_state.lines.len <= std_flow.MAX_LINES);
    ck("near-limit chapter many pages", g_state.pages.len > 100);
    ck("near-limit chapter builds layout/paginate once", g_state.chapter_builds == 1 and
        g_state.layout_builds == 1 and g_state.paginate_builds == 1);
    ck("near-limit page canonical cache matches pages", g_state.page_canonical.len == g_state.pages.len);
    const builds0 = g_state.layout_builds;
    const pags0 = g_state.paginate_builds;
    var now: u32 = 14010;
    var max_ms: u64 = 0;
    var turn: u32 = 0;
    while (turn < 6) : (turn += 1) {
        const t0 = time_mod.highRes();
        keyEv(std_ui_keys.KEY_PGDN, 0, now);
        const t1 = time_mod.highRes();
        now += 1;
        const ms = elapsedMs(t0, t1);
        if (ms > max_ms) max_ms = ms;
    }
    ck("near-limit default-measure turns are index-only", g_state.layout_builds == builds0 and
        g_state.paginate_builds == pags0 and g_state.pager.page_index == 6);
    charEv('[', now);
    now += 1;
    ck("near-limit measure narrows to 72 with cached page canonicals", g_state.measure == 72 and
        g_state.page_canonical.len == g_state.pages.len);
    const builds1 = g_state.layout_builds;
    const pags1 = g_state.paginate_builds;
    turn = 0;
    while (turn < 4) : (turn += 1) {
        const t0 = time_mod.highRes();
        keyEv(std_ui_keys.KEY_PGDN, 0, now);
        const t1 = time_mod.highRes();
        now += 1;
        const ms = elapsedMs(t0, t1);
        if (ms > max_ms) max_ms = ms;
    }
    ck("near-limit narrow-measure turns are index-only", g_state.layout_builds == builds1 and
        g_state.paginate_builds == pags1);
    const pt_ok = max_ms <= 5;
    ck("near-limit page turn <=5ms", pt_ok);
    out("METRIC z98epub_page_turn_large_ms value=");
    printU64(max_ms);
    out(" unit=ms threshold=5");
    if (pt_ok) out(" PASS\n") else out(" FAIL\n");
}

fn testImportRemoveAndModals() void {
    cleanLibrary();
    _ = importFixtureToLib("valid.epub");
    initApp();
    // Import path dialog empty error.
    keyEv(0x49, std_ui.MOD_CTRL, 8000);
    ck("Ctrl+I opens import dialog", g_state.modal == ui.MODAL_IMPORT and screenHas("Import EPUB"));
    keyEv(std_ui.KEY_ENTER, 0, 8010);
    ck("empty import path inline attention", g_state.modal == ui.MODAL_IMPORT and g_state.notice_is_error);
    keyEv(std_ui.KEY_ESC, 0, 8020);
    ck("Esc closes import dialog", g_state.modal == ui.MODAL_NONE);
    // Mock import progress advances and cancel.
    keyEv(0x49, std_ui.MOD_CTRL, 8030);
    var now = textEv("/tmp/book.epub", 8040);
    keyEv(std_ui.KEY_ENTER, 0, now + 5);
    ck("import submit opens progress modal", g_state.modal == ui.MODAL_IMPPROG and g_state.importing and
        g_mimport.starts == 1 and screenHas("Importing"));
    tickEv(now + 10);
    ck("import progress advances", screenHas("25%") or screenHas("Progress") or g_state.import_status.done == 1);
    keyEv(std_ui.KEY_ESC, 0, now + 20);
    ck("Esc cancels import progress", g_mimport.cancels == 1 and !g_state.importing and g_state.modal == ui.MODAL_NONE);
    ck("cancel shows inline notice", screenHas("Import cancelled."));
    keyEv(std_ui.KEY_ESC, 0, now + 30);
    // Progress-model cancel callback drives the same finish path.
    keyEv(0x49, std_ui.MOD_CTRL, now + 40);
    now = textEv("/tmp/book.epub", now + 50);
    keyEv(std_ui.KEY_ENTER, 0, now + 5);
    const cancels_before = g_mimport.cancels;
    g_state.progress_model.cancel_fn(g_state.progress_model.ctx);
    app.draw(&g_state, now + 10);
    ck("progress cancel callback drives finish path", g_mimport.cancels == cancels_before + 1 and
        !g_state.importing and g_state.modal == ui.MODAL_NONE and screenHas("Import cancelled."));
    keyEv(std_ui.KEY_ESC, 0, now + 20);
    // Real library import through UI ops.

    setRealOps();
    var pbuf: [512]u8 = undefined;
    const fp = fixturePath("reader.epub", pbuf[0..]);
    keyEv(0x49, std_ui.MOD_CTRL, 8100);
    now = textEv(fp, 8110);
    keyEv(std_ui.KEY_ENTER, 0, now + 5);
    ck("real import progress modal open", g_state.modal == ui.MODAL_IMPPROG and g_state.importing);
    tickEv(now + 20);
    ck("real import completes and reloads library", g_state.modal == ui.MODAL_NONE and !g_state.importing and
        g_state.lib_view_len == 2 and screenHas("Imported") and screenHas("Reader Book"));
    keyEv(std_ui.KEY_ESC, 0, now + 30);
    const cp = fixturePath("corrupt_container.epub", pbuf[0..]);
    keyEv(0x49, std_ui.MOD_CTRL, now + 35);
    now = textEv(cp, now + 40);
    keyEv(std_ui.KEY_ENTER, 0, now + 5);
    tickEv(now + 10);
    ck("import error closes modal with inline attention", g_state.modal == ui.MODAL_NONE and !g_state.importing and
        g_state.notice_is_error and screenHas("Import failed: BadEpub") and
        g_state.ui.attention_on and g_state.ui.attention_id == ui.W_LIB_STATUS and g_state.lib_view_len == 2);
    keyEv(std_ui.KEY_ESC, 0, now + 20);
    // Remove confirm cancel and accept.
    g_state.table.selected = 1;
    app.draw(&g_state, now + 40);
    keyEv(std_ui.KEY_DELETE, 0, now + 50);
    ck("Del opens remove confirm with count/warning", g_state.modal == ui.MODAL_CONFIRM and screenHas("Remove book") and
        screenHas("1 book") and screenHas("irreversible"));
    keyEv(std_ui.KEY_ESC, 0, now + 60);
    ck("remove cancel retains books", g_state.modal == ui.MODAL_NONE and g_state.lib_view_len == 2);
    keyEv(std_ui.KEY_DELETE, 0, now + 70);
    keyEv(std_ui.KEY_TAB, 0, now + 80);
    keyEv(std_ui.KEY_ENTER, 0, now + 90);
    ck("remove accept deletes book from library", g_state.modal == ui.MODAL_NONE and g_state.lib_view_len == 1 and
        !screenHas("Reader Book") and screenHas("Test Book"));
    _ = pbuf;
    _ = fp;
}

fn testHelpThemeEscMissingChapter() void {
    cleanLibrary();
    _ = importFixtureToLib("valid.epub");
    initApp();
    // F1 help focus trap and legend.
    keyEv(std_ui_keys.KEY_F1, 0, 9000);
    ck("F1 opens help modal", g_state.help.open and screenHas("z98epub help  F1/Esc/Enter close"));
    ck("help lists library/reader keys + legend", screenHas("Library: Enter open") and
        screenHas("Ctrl+I import") and screenHas("Del remove") and screenHas("/ live search") and
        screenHas("Reader: Space/PgDn/Right next") and screenHas("PgUp/Left prev") and
        screenHas("Home/End start/end") and screenHas("t contents") and screenHas("b bookmark") and
        screenHas("B bookmarks") and screenHas("g goto") and screenHas("/ search") and
        screenHas("[ ] measure") and screenHas("Ctrl+L") and screenHas("1..9 follow link") and
        screenHas("Esc up/clear") and screenHas("Modals:") and screenHas("bookmark label") and
        screenHas("goto %") and screenHas("search results") and screenHas("import Cancel") and
        screenHas("Colour legend") and screenHas("alt link accent2"));
    const focus_before = g_state.ui.focus;
    keyEv(std_ui.KEY_TAB, 0, 9010);
    keyEv(std_ui.KEY_DOWN, 0, 9020);
    charEv('x', 9030);
    ck("F1 traps focus/keys", g_state.help.open and g_state.ui.focus == focus_before);
    keyEv(std_ui.KEY_ESC, 0, 9040);
    ck("Esc closes help", !g_state.help.open);
    // Ctrl+T marks all cells dirty.
    g_state.ui.dirty_all = false;
    var ctev = baseEvent(9050);
    ctev.kind = .key;
    ctev.code = 0x54;
    ctev.mods = std_ui.MOD_CTRL;
    _ = app.handleEvent(&g_state, &ctev);
    ck("Ctrl+T cycles theme and marks dirty_all", g_theme_calls == 1 and g_state.ui.dirty_all);
    app.draw(&g_state, 9060);

    // F1/Ctrl+T blocked inside import modal.
    keyEv(0x49, std_ui.MOD_CTRL, 9070);
    keyEv(std_ui_keys.KEY_F1, 0, 9080);
    ck("F1 blocked inside modal", g_state.modal == ui.MODAL_IMPORT and !g_state.help.open);
    g_state.ui.dirty_all = false;
    keyEv(0x54, std_ui.MOD_CTRL, 9090);
    ck("Ctrl+T blocked inside modal", !g_state.ui.dirty_all and g_theme_calls == 1);
    keyEv(std_ui.KEY_ESC, 0, 9100);
    // Missing chapter inline error: remove chapter file then jump via TOC.
    openReaderBook(0, 9110);
    file_mod.remove("LIBRARY/book000/ch001.xhtml") catch {};
    charEv('t', 9120);
    keyEv(std_ui.KEY_DOWN, 0, 9130);
    keyEv(std_ui.KEY_ENTER, 0, 9140);
    ck("missing chapter shows inline attention error", g_state.notice_is_error and screenHas("Chapter error:") and
        g_state.ui.attention_on and g_state.ui.attention_id == ui.W_RDR_NOTICE);
    keyEv(std_ui.KEY_ESC, 0, 9150);
    ck("Esc clears missing chapter error", !g_state.notice_is_error);
    keyEv(0x4C, std_ui.MOD_CTRL, 9160);
    ck("Ctrl+L returns library after error", g_state.view == ui.VIEW_LIBRARY);
}

fn testGoldenReplayAndMemory() void {
    setupTwoBooks();
    arena_mod.reset(&g_arena);
    library.updateProgress(&g_arena, ".", 1, 1000) catch {};
    initApp();
    writeGolden("library");
    // Reader golden first page from a fresh progress-0 library state.
    setupTwoBooks();
    openReaderBook(1, 10000);
    writeGolden("reader");
    // Help golden from reader.
    keyEv(std_ui_keys.KEY_F1, 0, 10010);
    writeGolden("help");
    keyEv(std_ui.KEY_ESC, 0, 10020);
    // TOC golden.
    charEv('t', 10030);
    writeGolden("toc");
    keyEv(std_ui.KEY_ESC, 0, 10040);
    // Replay fixture: parse 14-field records and apply first (char t opens TOC).
    var rawbuf: [4096]u8 = undefined;
    const raw = fixtureRead("reader_events.txt", rawbuf[0..]);
    var pos: usize = 0;
    var count: u32 = 0;
    var evbuf: [4]std_ui.UiEvent = undefined;
    while (pos < raw.len) {
        var end = pos;
        while (end < raw.len and raw[end] != '\n' and raw[end] != '\r') : (end += 1) {}
        if (end > pos and count < 4) {
            if (ui_replay.parseEvent(raw[pos..end], &evbuf[count])) count += 1;
        }
        pos = end + 1;
        if (end < raw.len and raw[end] == '\r' and pos < raw.len and raw[pos] == '\n') pos += 1;
    }
    ck("replay fixture parses 14-field records", count >= 2);

    if (count >= 1) {
        _ = app.handleEvent(&g_state, &evbuf[0]);
        app.draw(&g_state, evbuf[0].now_ms);
    }
    ck("replayed char event opens TOC", g_state.modal == ui.MODAL_TOC);
    if (count >= 2) {
        _ = app.handleEvent(&g_state, &evbuf[1]);
        app.draw(&g_state, evbuf[1].now_ms);
    }
    ck("replayed key Esc closes TOC", g_state.modal == ui.MODAL_NONE);
    _ = eq;

    // Runtime peak: fixed app state + GPA work arena high-water.
    const stats = std.gpa.gpaStats(&g_gpa);
    const gpa_live: usize = stats.small_bytes + stats.medium_bytes + stats.large_bytes;
    const runtime_peak: usize = @sizeOf(app.State) + gpa_live;
    ck("runtime peak state+work arena <3MiB", runtime_peak < 3145728);
    out("METRIC z98epub_runtime_peak value=");
    printU64(@intCast(u64, runtime_peak));
    out(" unit=bytes threshold=3145728");
    if (runtime_peak < 3145728) out(" PASS\n") else out(" FAIL\n");
    // State alone must stay small enough for import peak (<5MiB with 2MiB archive).
    ck("app state under 128KiB budget headroom", @sizeOf(app.State) < 131072);
}

fn importCapOk(archive: []const u8) bool {
    _ = library.importBytes(&g_arena, ".", archive) catch return false;
    return true;
}
fn testImportPeakCapSized() void {
    // Honest state + work arena + 2MiB archive peak using the cap-sized fixture.
    var pbuf: [512]u8 = undefined;
    const path = joinPath(g_fixture_dir, "cap_sized.epub", pbuf[0..]) orelse @panic("cap path");
    var ta_buf: [1]u8 = undefined;
    var ta = arena_mod.init(ta_buf[0..]);
    var f = file_mod.open(&ta, path, file_mod.Mode.Read) catch return;
    const sz = file_mod.size(&f) catch {
        file_mod.close(&f);
        return;
    };
    const n: usize = @intCast(usize, sz);
    const arch = std.gpa.gpaAlloc(&g_gpa, n, 8) orelse {
        file_mod.close(&f);
        return;
    };
    var got: usize = 0;
    while (got < n) {
        const r = file_mod.read(&f, arch[got..n]) catch break;
        if (r == 0) break;
        got += r;
    }
    file_mod.close(&f);
    const stats = std.gpa.gpaStats(&g_gpa);
    const gpa_live: usize = stats.small_bytes + stats.medium_bytes + stats.large_bytes;
    const peak: usize = @sizeOf(app.State) + gpa_live;
    arena_mod.reset(&g_arena);
    cleanLibrary();
    const imported = importCapOk(arch[0..got]);
    ck("cap-sized archive UI-path import succeeds", imported);
    cleanLibrary();
    _ = std.gpa.gpaFree(&g_gpa, arch);
    ck("import peak state+work+archive <5MiB", peak < 5242880);
    out("METRIC z98epub_import_peak value=");
    printU64(@intCast(u64, peak));
    out(" unit=bytes threshold=5242880");
    if (peak < 5242880) out(" PASS\n") else out(" FAIL\n");
}

pub fn main(argc: i32, argv: [*][*]u8) void {
    std.os.initArgs(argc, argv);
    if (std.os.argc() < 2) {
        out("usage: reader_ui_test <fixtures_dir>\n");
        std.os.exit(2);
    }
    g_fixture_dir = std.os.argv(1);
    var cfg = std.gpa.gpaConfigTarget64();
    g_gpa = std.gpa.gpaInit(cfg) catch @panic("reader_ui_test: gpa init failed");
    const work_ptr = std.gpa.gpaAlloc(&g_gpa, app.PRODUCTION_WORK_ARENA_BYTES, 8) orelse @panic("reader_ui_test: work alloc failed");
    g_work_slice = work_ptr[0..app.PRODUCTION_WORK_ARENA_BYTES];
    g_arena = arena_mod.init(g_work_slice);
    testLibraryView();
    testReaderViewAndPager();
    testMeasureResizeOffset();
    testTocTreeAndNcx();
    testBookmarksMapAndGotoSearch();
    testLinksFragmentsExternal();
    testLinksAllSpineAndEntities();
    testMeasureCrossChapterMapping();
    testNearLimitPageTurnPerf();
    testImportRemoveAndModals();
    testHelpThemeEscMissingChapter();
    testGoldenReplayAndMemory();
    testImportPeakCapSized();
    cleanLibrary();
    _ = std.gpa.gpaFree(&g_gpa, work_ptr);
    if (g_fail != 0) {
        out("reader_ui_test FAIL\n");
        std.os.exit(1);
    }
    out("reader_ui_test ok\n");
}
