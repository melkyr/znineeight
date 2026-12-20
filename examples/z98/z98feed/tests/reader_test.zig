// reader_test.zig — recorded native gate for the z98feed 100x40 reader UI
// (Task A4).
//
// Drives production app.zig/ui.zig against locally authored store/cache files
// and fixtures (no socket/DNS/TLS). Emits semantic token-grid goldens from
// std_ui's Cell buffer, covers tabs/table/preview, HTML and XHTML description
// rendering via std_html/std_flow, unread n/p/mark/read-on-Enter, title search,
// add/remove modals, Ctrl+R background refresh progress/cancel, QR window
// (mock resident), Ctrl+C clipboard success/failure, F1/Ctrl+T/Esc hierarchy,
// empty/error states, pager boundaries/orphan rule, replay records, and
// preview/cache/peak budgets.

const std = @import("std");
const arena_mod = @import("std_arena.zig");
const file_mod = @import("std_file.zig");
const time_mod = @import("std_time.zig");
const rss = @import("std_rss.zig");
const gfx = @import("std_gfx.zig");
const std_ui = @import("std_ui.zig");
const std_ui_keys = @import("std_ui_keys.zig");
const ui_replay = @import("../../common/ui_replay.zig");
const store = @import("../store.zig");
const ui = @import("../ui.zig");
const app = @import("../app.zig");


const FIX_BUF: usize = 262144;
const SCREEN_MAX: usize = 16384;
const SEM_MAX: usize = 65536;
const URL_FEED: []const u8 = "http://example.test/feed.xml";
const URL_ATOM: []const u8 = "http://example.test/atom.xml";
const NOW_UNIX: i64 = 1760000120;

var g_fail: u32 = 0;
var g_fixture_dir: []const u8 = "";
var g_gpa: std.gpa.Gpa = undefined;
var g_work_slice: []u8 = undefined;
var g_arena: arena_mod.Arena = undefined;
var g_fix_buf: [FIX_BUF]u8 = undefined;
var g_fix_arena = arena_mod.init(g_fix_buf[0..]);
var g_state: app.State = undefined;
var g_backend_byte: u8 = 0;
var g_fake_unix: i64 = NOW_UNIX;
var g_xhtml_summary: [4096]u8 = undefined;
var g_xhtml_summary_len: usize = 0;

const BackendCtx = struct {
    clip_ok: bool,
    clip_calls: u32,
    clip_len: usize,
    clip_buf: [1024]u8,
};

var g_bctx: BackendCtx = undefined;

const MockRefresh = struct {
    starts: u32,
    polls: u32,
    cancels: u32,
    running: bool,
    done: u32,
    total: u32,
    state: u8,
};

var g_mrefresh: MockRefresh = undefined;

const MockQr = struct {
    shows: u32,
    polls: u32,
    url_len: usize,
    url_buf: [512]u8,
    cap_len: usize,
    cap_buf: [512]u8,
    closed: bool,
};

var g_mqr: MockQr = undefined;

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

fn fixture(name: []const u8) []const u8 {
    var pbuf: [512]u8 = undefined;
    const path = joinPath(g_fixture_dir, name, pbuf[0..]) orelse @panic("fixture path");
    const fd = std.io.fileOpen(path, false) orelse @panic("fixture open");
    var raw: [16384]u8 = undefined;
    var n: usize = 0;
    while (n < raw.len) {
        const r = std.io.fileRead(fd, raw[n..]);
        if (r == 0) break;
        n += r;
    }
    std.io.fileClose(fd);
    var cap = n;
    var i: usize = 0;
    while (i < n) : (i += 1) {
        if (raw[i] == '\n') cap += 1;
    }
    const p = arena_mod.alloc(&g_fix_arena, cap) catch @panic("fixture alloc");
    var o: usize = 0;
    i = 0;
    while (i < n) : (i += 1) {
        if (raw[i] == '\n') {
            p[o] = '\r';
            o += 1;
            p[o] = '\n';
            o += 1;
        } else {
            p[o] = raw[i];
            o += 1;
        }
    }
    return p[0..o];
}

fn resetFix() void {
    arena_mod.reset(&g_fix_arena);
}

fn workReset() void {
    arena_mod.reset(&g_arena);
}

fn rmBest(path: []const u8) void {
    file_mod.remove(path) catch {};
}

fn genCacheNames() void {
    var i: usize = 0;
    while (i < 20) : (i += 1) {
        var name: [16]u8 = undefined;
        name[0] = 'f';
        name[1] = 'e';
        name[2] = 'e';
        name[3] = 'd';
        name[4] = @intCast(u8, '0' + (i / 100) % 10);
        name[5] = @intCast(u8, '0' + ((i / 10) % 10));
        name[6] = @intCast(u8, '0' + i % 10);
        name[7] = '.';
        name[8] = 'd';
        name[9] = 'a';
        name[10] = 't';
        rmBest(name[0..11]);
        name[8] = 't';
        name[9] = 'p';
        rmBest(name[0..10]);
        name[8] = 'b';
        name[9] = 'k';
        rmBest(name[0..10]);
    }
}

fn resetStoreFiles() void {
    rmBest("feeds.ini");
    rmBest("feeds.tp");
    rmBest("feeds.bk");
    rmBest("refresh.state");
    rmBest("refresh.tp");
    rmBest("refresh.bk");
    rmBest("z98feed-qr.bmp");
    genCacheNames();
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

fn fakeClock(ctx: *void) i64 {
    _ = ctx;
    return g_fake_unix;
}

fn mrefreshStart(ctx: *void) bool {
    const m: *MockRefresh = @ptrCast(*MockRefresh, ctx);
    m.starts += 1;
    m.running = true;
    m.done = 0;
    m.total = 2;
    m.state = 1;
    return true;
}

fn mrefreshPoll(ctx: *void, st: *app.RefreshStatus) void {
    const m: *MockRefresh = @ptrCast(*MockRefresh, ctx);
    m.polls += 1;
    if (m.running) {
        m.done += 1;
        if (m.done >= m.total) {
            m.done = m.total;
            m.running = false;
            m.state = 2;
        }
    }
    st.state = m.state;
    st.done = m.done;
    st.total = m.total;
    st.rate = 128;
}

fn mrefreshCancel(ctx: *void) void {
    const m: *MockRefresh = @ptrCast(*MockRefresh, ctx);
    m.cancels += 1;
    m.running = false;
    m.state = 3;
}

fn mqrShow(ctx: *void, url: []const u8, caption: []const u8) bool {
    const q: *MockQr = @ptrCast(*MockQr, ctx);
    q.shows += 1;
    var n = url.len;
    if (n > q.url_buf.len) n = q.url_buf.len;
    var i: usize = 0;
    while (i < n) : (i += 1) q.url_buf[i] = url[i];
    q.url_len = n;
    n = caption.len;
    if (n > q.cap_buf.len) n = q.cap_buf.len;
    i = 0;
    while (i < n) : (i += 1) q.cap_buf[i] = caption[i];
    q.cap_len = n;
    q.closed = false;
    return true;
}

fn mqrPoll(ctx: *void) bool {
    const q: *MockQr = @ptrCast(*MockQr, ctx);
    q.polls += 1;
    q.closed = true;
    return true;
}

fn resetMocks() void {
    g_bctx.clip_ok = true;
    g_bctx.clip_calls = 0;
    g_bctx.clip_len = 0;
    g_mrefresh.starts = 0;
    g_mrefresh.polls = 0;
    g_mrefresh.cancels = 0;
    g_mrefresh.running = false;
    g_mrefresh.done = 0;
    g_mrefresh.total = 0;
    g_mrefresh.state = 0;
    g_mqr.shows = 0;
    g_mqr.polls = 0;
    g_mqr.url_len = 0;
    g_mqr.cap_len = 0;
    g_mqr.closed = false;
}

fn applyOps(s: *app.State) void {
    var qops = app.QrOps{
        .ctx = @ptrCast(*void, &g_mqr),
        .show_fn = mqrShow,
        .poll_fn = mqrPoll,
    };
    app.setQrOps(s, qops);
    var rops = app.RefreshOps{
        .ctx = @ptrCast(*void, &g_mrefresh),
        .start_fn = mrefreshStart,
        .poll_fn = mrefreshPoll,
        .cancel_fn = mrefreshCancel,
    };
    app.setRefreshOps(s, rops);
    app.setClock(s, @ptrCast(*void, &g_fake_unix), fakeClock);
}

fn initApp() void {
    resetMocks();
    workReset();
    app.initState(&g_state, &g_arena, dummyBackend(), ".");
    applyOps(&g_state);
    app.draw(&g_state, 1000);
}

fn loadXhtmlSummary() void {
    resetFix();
    const raw = fixture("reader_atom_xhtml.http");
    const sep = findSub(raw, "\r\n\r\n", 0);
    var body = raw;
    if (sep < raw.len) body = raw[sep + 4 ..];
    workReset();
    const feed = rss.parse(&g_arena, body) catch @panic("parse xhtml fixture");
    ck("xhtml fixture: parsed one entry", feed.items.len == 1);
    const d = feed.items[0].description;
    ck("xhtml fixture: canonical markup retained", contains(d, "XHTML Heading") and contains(d, "strong"));
    var n = d.len;
    if (n > g_xhtml_summary.len) n = g_xhtml_summary.len;
    var i: usize = 0;
    while (i < n) : (i += 1) g_xhtml_summary[i] = d[i];
    g_xhtml_summary_len = n;
}

fn addFeedOnly(url: []const u8, title: []const u8) usize {
    workReset();
    return store.addFeed(&g_arena, ".", url, title) catch @panic("add feed");
}

fn saveItems(index: u32, items: []const store.Item) void {
    workReset();
    store.saveCache(&g_arena, ".", index, items) catch @panic("save cache");
    workReset();
}

fn saveStateTwo() void {
    workReset();
    var st: store.RefreshState = undefined;
    store.stateInit(&st, 2);
    st.last_attempt_unix = 1760000000;
    st.last_success_unix = 1760000000;
    store.setFeedStatus(&st, 0, "ok", 0) catch @panic("status0");
    store.setFeedStatus(&st, 1, "ok", 0) catch @panic("status1");
    store.saveRefreshState(&g_arena, ".", &st) catch @panic("save state");
}

fn setupStandardStore() void {
    resetStoreFiles();
    _ = addFeedOnly(URL_FEED, "Example RSS");
    _ = addFeedOnly(URL_ATOM, "Atom Feed");
    loadXhtmlSummary();
    var f0: [3]store.Item = undefined;
    f0[0] = store.Item{
        .id = "guid-alpha",
        .published_unix = 1704067200,
        .flags = 0,
        .title = "Alpha & One",
        .link = "http://example.test/a",
        .summary = "Hello <b>world</b>",
    };
    f0[1] = store.Item{
        .id = "http://example.test/b",
        .published_unix = 1704153600,
        .flags = 0,
        .title = "Beta",
        .link = "http://example.test/b",
        .summary = "<p>Beta body with list</p><ul><li>one</li><li>two</li></ul>",
    };
    f0[2] = store.Item{
        .id = "gamma",
        .published_unix = 1704240000,
        .flags = 1,
        .title = "Gamma Read",
        .link = "http://example.test/g",
        .summary = "Gamma summary",
    };
    saveItems(0, f0[0..3]);
    var f1: [2]store.Item = undefined;
    f1[0] = store.Item{
        .id = "atom-1",
        .published_unix = 1704254706,
        .flags = 0,
        .title = "Atom A",
        .link = "http://example.test/atom1",
        .summary = g_xhtml_summary[0..g_xhtml_summary_len],
    };
    f1[1] = store.Item{
        .id = "http://example.test/atom2",
        .published_unix = 1704341106,
        .flags = 0,
        .title = "Atom B",
        .link = "",
        .summary = "Content B <em>emphasis</em>",
    };
    saveItems(1, f1[0..2]);
    saveStateTwo();
    workReset();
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

fn send(s: *app.State, ev: *std_ui.UiEvent) void {
    _ = app.handleEvent(s, ev);
    app.draw(s, ev.now_ms);
}

fn keyEv(code: u16, mods: u8, now: u32) void {
    var ev = baseEvent(now);
    ev.kind = .key;
    ev.code = code;
    ev.mods = mods;
    send(&g_state, &ev);
}

fn charEv(ch: u8, now: u32) void {
    var ev = baseEvent(now);
    ev.kind = .char;
    ev.ch = ch;
    send(&g_state, &ev);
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
    send(&g_state, &ev);
}

fn screenText(buf: []u8) []const u8 {
    const n = app.dumpCells(&g_state, buf);
    return buf[0..n];
}

fn screenHas(needle: []const u8) bool {
    var buf: [SCREEN_MAX]u8 = undefined;
    return contains(screenText(buf[0..]), needle);
}

fn selectedRow() *ui.Row {
    const vi: usize = @intCast(usize, g_state.table.selected);
    const gi: usize = @intCast(usize, g_state.view[vi]);
    return &g_state.rows[gi];
}

fn selectedTitle(buf: []u8) []const u8 {
    const r = selectedRow();
    return ui.rowTitle(&g_state, r, buf);

}

fn previewTitleSpan() []const u8 {
    if (g_state.preview_doc.blocks.len == 0) return "";
    const b = &g_state.preview_doc.blocks[0];
    if (b.spans.len == 0) return "";
    return b.spans[0].text;
}

fn selectRowIndex(idx: u32, now: u32) void {
    g_state.table.selected = idx;
    ui.rebuildView(&g_state);
    app.syncPreview(&g_state);
    app.draw(&g_state, now);
}

fn testBaselineTabsTablePreview() void {
    setupStandardStore();
    initApp();
    ck("tabs row0 shows All + feeds", screenHas("[0 All*]") and screenHas("[1 Example RSS*]") and screenHas("[2 Atom Feed*]"));
    ck("table headers Date/Title/Feed", screenHas("Date") and screenHas("Title") and screenHas("Feed"));
    ck("table shows all items", screenHas("Alpha & One") and screenHas("Beta") and screenHas("Atom A"));
    if (ui.findWidgetIndex(&g_state, ui.W_TABLE)) |ti| {
        const m: *std_ui.TableModel = @ptrCast(*std_ui.TableModel, g_state.ui.widgets[ti].app);
        ck("table columns date(6) title(70) feed(12) flag(2)", m.col_count == 4 and m.widths[0] == 6 and m.widths[1] == 70 and m.widths[2] == 12 and m.widths[3] == 2);
        ck("table headers exact", eq(m.headers[0], "Date") and eq(m.headers[1], "Title") and eq(m.headers[2], "Feed") and eq(m.headers[3], "Flag"));
    } else {
        ck("table widget exists", false);
    }
    var sbuf: [SCREEN_MAX]u8 = undefined;
    const scr = screenText(sbuf[0..]);
    ck("unread bullet marker in flag column", contains(scr, "\xB7"));
    ck("status row feeds/unread/refreshed", contains(scr, "2 feeds \xB7 4 unread \xB7 refreshed 2 min ago"));
    ck("hint row39 exact", contains(scr, "[Enter] read [n/p] unread [r] mark [o] QR to phone [Ctrl+R] refresh [F1] keys"));
    var sem: [SEM_MAX]u8 = undefined;
    const sn = app.dumpSemantic(&g_state, sem[0..]);
    ck("selection inverted tokens", contains(sem[0..sn], "fg=surface bg=select"));
    ck("HTML description preview rendered", screenHas("Alpha & One") and screenHas("Example RSS") and screenHas("Hello world"));
    ck("HTML bold token attention", contains(sem[0..sn], "world | fg=attention"));
    // Down selects Beta and renders list HTML.
    keyEv(std_ui.KEY_DOWN, 0, 1100);
    ck("Down selects row1 Beta", selectedRow().line == 1 and selectedRow().feed == 0);
    ck("HTML list preview renders bullets", screenHas("Beta body with list") and screenHas("* one") and screenHas("* two"));
    // Ctrl+2 switches to Atom feed tab.
    keyEv(0x32, std_ui.MOD_CTRL, 1200);
    ck("Ctrl+2 selects Atom feed tab", g_state.cur_tab == 2 and screenHas("Atom A") and !screenHas("Alpha & One"));
    ck("XHTML description preview rendered", screenHas("XHTML Heading") and screenHas("XHTML bold text with [1] link"));
    const sem2n = app.dumpSemantic(&g_state, sem[0..]);
    ck("XHTML strong token attention", contains(sem[0..sem2n], "bold | fg=attention"));
    ck("XHTML link token", contains(sem[0..sem2n], "link | fg=link"));
    // Ctrl+1 Example feed only; Ctrl+0 All.
    keyEv(0x31, std_ui.MOD_CTRL, 1300);
    ck("Ctrl+1 selects Example feed tab", g_state.cur_tab == 1 and screenHas("Alpha & One") and !screenHas("Atom A"));
    keyEv(0x30, std_ui.MOD_CTRL, 1400);
    ck("Ctrl+0 selects All tab", g_state.cur_tab == 0 and screenHas("Atom A") and screenHas("Alpha & One"));
}

fn testUnreadNavAndRead() void {
    setupStandardStore();
    initApp();
    // View order: alpha(0,u), beta(1,u), gamma(2,r), atomA(3,u), atomB(4,u).
    ck("unread initial selection row0", g_state.table.selected == 0);
    charEv('n', 2100);
    ck("n moves to next unread row1", g_state.table.selected == 1);
    charEv('n', 2110);
    ck("n skips read row2 to unread row3", g_state.table.selected == 3);
    charEv('n', 2120);
    charEv('n', 2130);
    ck("n wraps to first unread row0", g_state.table.selected == 0);
    charEv('p', 2140);
    ck("p wraps backward to unread row4", g_state.table.selected == 4);
    charEv('p', 2150);
    ck("p moves backward unread row3", g_state.table.selected == 3);
    // r marks current item read and persists.
    const feed_idx = selectedRow().feed;
    const line_idx = selectedRow().line;
    charEv('r', 2200);
    var dbuf: [SCREEN_MAX]u8 = undefined;
    const t = selectedTitle(dbuf[0..]);
    ck("r marks selected item read", (selectedRow().flags & 1) != 0 and eq(t, "Atom A"));
    workReset();
    var items: []store.Item = undefined;
    store.loadCache(&g_arena, ".", feed_idx, &items) catch @panic("load cache mark");
    ck("r persists read flag", (items[line_idx].flags & 1) != 0);
    ck("status unread count decremented", screenHas("3 unread"));
    // Enter on unread row0 marks read and focuses pager.
    keyEv(std_ui.KEY_HOME, 0, 2300);
    ck("Home selects unread row0", g_state.table.selected == 0);
    keyEv(std_ui.KEY_ENTER, 0, 2310);
    ck("Enter marks item read", (selectedRow().flags & 1) != 0);
    ck("Enter focuses article pager", g_state.ui.focus == ui.W_PAGER);
    workReset();
    store.loadCache(&g_arena, ".", 0, &items) catch @panic("load cache enter");
    ck("Enter read persisted", (items[0].flags & 1) != 0);
    keyEv(std_ui.KEY_ESC, 0, 2320);
    ck("Esc returns focus to item list", g_state.ui.focus == ui.W_TABLE);
    // R opens destructive confirm with unread count and warning; Esc cancels.
    charEv('R', 2400);
    ck("R opens confirm modal", g_state.modal == ui.MODAL_CONFIRM);
    ck("R confirm count/warning", screenHas("Mark 2 item(s) read?") and screenHas("irreversible"));
    ck("R confirm attention token", g_state.ui.attention_on and g_state.ui.attention_id == ui.W_CONFIRM_MSG);
    keyEv(std_ui.KEY_ESC, 0, 2410);
    ck("Esc cancels R confirm no changes", g_state.modal == ui.MODAL_NONE and g_state.unread_total == 2);
    charEv('R', 2420);
    keyEv(std_ui.KEY_TAB, 0, 2430);
    keyEv(std_ui.KEY_ENTER, 0, 2440);
    ck("R confirm accept marks all visible read", g_state.unread_total == 0 and screenHas("0 unread"));
    workReset();
    store.loadCache(&g_arena, ".", 0, &items) catch @panic("load cache rall");
    ck("R mark all persisted", (items[0].flags & 1) != 0 and (items[1].flags & 1) != 0 and (items[2].flags & 1) != 0);
    workReset();
    store.loadCache(&g_arena, ".", 1, &items) catch @panic("load cache rall1");
    ck("R mark all persisted feed1", (items[0].flags & 1) != 0 and (items[1].flags & 1) != 0);
}

fn testSearchTabsOverNine() void {
    setupStandardStore();
    initApp();
    charEv('/', 3100);
    ck("/ enters live title search", g_state.search_mode and screenHas("Search:"));
    var now: u32 = 3110;
    now = textEv("alp", now);
    ck("live title search filters to Alpha", screenHas("Alpha & One") and !screenHas("Beta") and !screenHas("Atom A"));
    ck("search view resets selection", g_state.table.selected == 0);
    keyEv(std_ui.KEY_BACKSPACE, 0, now + 10);
    ck("search backspace updates live", g_state.search_len == 2 and screenHas("Alpha & One") and !screenHas("Atom A"));
    keyEv(std_ui.KEY_ESC, 0, now + 20);
    ck("Esc exits and clears search", !g_state.search_mode and screenHas("Atom A") and screenHas("Alpha & One"));
    var ev = baseEvent(now + 30);
    ev.kind = .char;
    ev.ch = '/';
    _ = app.handleEvent(&g_state, &ev);
    app.draw(&g_state, now + 30);
    now = textEv("ATOM", now + 40);
    ck("title search case-insensitive", screenHas("Atom A") and !screenHas("Alpha & One"));
    keyEv(std_ui.KEY_ENTER, 0, now + 10);
    ck("Enter closes search keeping filter", !g_state.search_mode and g_state.search_len == 4 and screenHas("Atom A"));
    keyEv(std_ui.KEY_ESC, 0, now + 20);
    ck("Esc after Enter clears filter", g_state.search_len == 0 and screenHas("Alpha & One") and screenHas("Atom A"));
    // Ctrl+F feed picker is rejected.
    keyEv(0x46, std_ui.MOD_CTRL, now + 30);
    ck("Ctrl+F rejected (no picker/modal)", g_state.modal == ui.MODAL_NONE and !g_state.search_mode and !screenHas("Picker"));

    resetStoreFiles();
    var i: usize = 0;
    while (i < 10) : (i += 1) {
        var ub: [64]u8 = undefined;
        var un: usize = 0;
        const pre: []const u8 = "http://example.test/f";
        var k: usize = 0;
        while (k < pre.len) : (k += 1) { ub[un] = pre[k]; un += 1; }
        var tmp: [12]u8 = undefined;
        var tn: usize = 0;
        var v: u32 = @intCast(u32, i);
        if (v == 0) { tmp[0] = '0'; tn = 1; } else {
            while (v > 0) : (v /= 10) { tmp[tn] = @intCast(u8, '0' + v % 10); tn += 1; }
        }
        k = 0;
        while (k < tn) : (k += 1) { ub[un] = tmp[tn - 1 - k]; un += 1; }
        const suf: []const u8 = ".xml";
        k = 0;
        while (k < suf.len) : (k += 1) { ub[un] = suf[k]; un += 1; }
        var tb: [32]u8 = undefined;
        var tlen: usize = 0;
        const fp: []const u8 = "Feed";
        k = 0;
        while (k < fp.len) : (k += 1) { tb[tlen] = fp[k]; tlen += 1; }
        var dv: u32 = @intCast(u32, i);
        tn = 0;
        if (dv == 0) { tmp[0] = '0'; tn = 1; } else {
            while (dv > 0) : (dv /= 10) { tmp[tn] = @intCast(u8, '0' + dv % 10); tn += 1; }
        }
        k = 0;
        while (k < tn) : (k += 1) { tb[tlen] = tmp[tn - 1 - k]; tlen += 1; }
        _ = addFeedOnly(ub[0..un], tb[0..tlen]);
        var one: [1]store.Item = undefined;
        var title_buf: [32]u8 = undefined;
        var itl: usize = 0;
        const itp: []const u8 = "Item feed ";
        k = 0;
        while (k < itp.len) : (k += 1) { title_buf[itl] = itp[k]; itl += 1; }
        k = 0;
        while (k < tlen) : (k += 1) { title_buf[itl] = tb[k]; itl += 1; }
        one[0] = store.Item{
            .id = "item",
            .published_unix = 1704067200,
            .flags = 0,
            .title = title_buf[0..itl],
            .link = "http://example.test/item",
            .summary = "s",
        };
        saveItems(@intCast(u32, i), one[0..1]);
    }
    initApp();
    ck("tabs only first nine feeds + All", screenHas("[0All*]") and screenHas("[9Feed8*]") and !screenHas("[10"));
    if (ui.findWidgetIndex(&g_state, ui.W_TABS)) |ti| {
        const tx = g_state.ui.widgets[ti].text;
        ck("tab text excludes 10th feed", contains(tx, "Feed8") and !contains(tx, "Feed9"));
    }
    ck(">9 feed visible via All/feed column", screenHas("Item feed Feed9") and screenHas("Feed9"));
    keyEv(0x39, std_ui.MOD_CTRL, 3200);
    ck("Ctrl+9 selects first-nine feed index 8", g_state.cur_tab == 9 and screenHas("Item feed Feed8") and !screenHas("Item feed Feed9"));
    keyEv(0x30, std_ui.MOD_CTRL, 3210);
    ck("All again shows 10th feed via All/feed column", screenHas("Item feed Feed9"));
    _ = i;
}

fn testAddRemoveEmptyError() void {
    setupStandardStore();
    initApp();
    charEv('a', 4100);
    ck("a opens Add Feed modal with literal prompt", g_state.modal == ui.MODAL_ADD and screenHas("Add Feed") and screenHas("URL") and screenHas("Title") and screenHas("Enter feed URL and title") and !screenHas("?nter"));
    var now: u32 = 4110;
    now = textEv("http://example.test/new.xml", now);
    keyEv(std_ui.KEY_TAB, 0, now + 5);
    now = textEv("New Feed", now + 10);
    keyEv(std_ui.KEY_ENTER, 0, now + 10);
    ck("add modal submits new feed", g_state.modal == ui.MODAL_NONE and g_state.feed_count == 3 and screenHas("[3 New Feed]"));
    workReset();
    var list: store.FeedList = undefined;
    store.loadFeeds(&g_arena, ".", &list) catch @panic("load feeds add");
    ck("add persisted feeds.ini", list.len == 3 and eq(list.feeds[2].title, "New Feed"));
    // Duplicate URL -> modal stays, inline attention error.
    charEv('a', 4200);
    now = textEv("http://example.test/new.xml", 4210);
    keyEv(std_ui.KEY_TAB, 0, now + 5);
    now = textEv("Dup", now + 10);
    keyEv(std_ui.KEY_ENTER, 0, now + 10);
    ck("duplicate add keeps modal + attention inline", g_state.modal == ui.MODAL_ADD and screenHas("DuplicateUrl") and g_state.ui.attention_on and g_state.ui.attention_id == ui.W_ADD_LINE);
    keyEv(std_ui.KEY_ESC, 0, now + 20);
    ck("Esc closes Add modal", g_state.modal == ui.MODAL_NONE);
    ck("preview title arena-owned after add error", eq(previewTitleSpan(), "Alpha & One"));
    // Remove feed 1 (Example RSS, 3 items) via tab 1 -> d confirm count.
    keyEv(0x31, std_ui.MOD_CTRL, 4300);
    charEv('d', 4310);
    ck("d opens remove confirm with count", g_state.modal == ui.MODAL_CONFIRM and screenHas("Remove feed Example RSS") and screenHas("3 item(s)") and screenHas("irreversible"));
    keyEv(std_ui.KEY_ESC, 0, 4320);
    ck("remove cancel retains feed", g_state.feed_count == 3);
    charEv('d', 4330);
    keyEv(std_ui.KEY_TAB, 0, 4340);
    keyEv(std_ui.KEY_ENTER, 0, 4350);
    ck("remove accept removes/renumbers", g_state.feed_count == 2 and !screenHas("[1 Example RSS]") and g_state.cur_tab == 0);
    workReset();
    store.loadFeeds(&g_arena, ".", &list) catch @panic("load feeds rm");
    ck("remove persisted feeds.ini", list.len == 2 and eq(list.feeds[0].title, "Atom Feed"));
    // Empty store exact state.
    resetStoreFiles();
    initApp();
    ck("empty store exact message", screenHas("No items. Ctrl+R to refresh."));
    ck("empty store widget visible", g_state.view_len == 0);
    // Corrupt store error inline attention.
    file_mod.writeAll("feeds.ini", "bad feeds") catch @panic("write corrupt");
    initApp();
    ck("corrupt store inline attention error", screenHas("Store error") and g_state.ui.attention_on and g_state.ui.attention_id == ui.W_NOTICE);
    resetStoreFiles();
}

fn testRefreshQrClipboard() void {
    setupStandardStore();
    initApp();
    keyEv(0x52, std_ui.MOD_CTRL, 5100);
    ck("Ctrl+R starts background refresh", g_mrefresh.starts == 1 and g_state.refreshing);
    ck("refresh progress shown in status row", screenHas("Refreshing") and screenHas("feed 0/2"));
    if (ui.findWidgetIndex(&g_state, ui.W_PROGRESS)) |pi| {
        const m: *std_ui.ProgressModel = @ptrCast(*std_ui.ProgressModel, g_state.ui.widgets[pi].app);
        ck("progress model wired", m.kind == @intCast(u8, @enumToInt(std_ui.WidgetKind.progress)) and m.total == 2 and m.value == 0);
    } else {
        ck("progress widget exists", false);
    }
    tickEv(5110);
    ck("Ctrl+R progress advances in status", g_state.refreshing and screenHas("50%") and g_mrefresh.polls == 1);
    tickEv(5120);
    ck("Ctrl+R finishes and restores status", !g_state.refreshing and screenHas("2 feeds") and !screenHas("Refreshing"));
    // Cancel with Esc.
    keyEv(0x52, std_ui.MOD_CTRL, 5200);
    keyEv(std_ui.KEY_ESC, 0, 5210);
    ck("Esc cancels background refresh", g_mrefresh.cancels == 1 and !g_state.refreshing and !screenHas("Refreshing"));
    // QR on article URL with mock resident.
    keyEv(std_ui.KEY_HOME, 0, 5300);
    const rbuf: [SCREEN_MAX]u8 = undefined;
    _ = rbuf;
    var item_link_buf: [512]u8 = undefined;
    const link = ui.rowLink(&g_state, selectedRow(), item_link_buf[0..]);
    charEv('o', 5310);
    ck("o shows QR window with article URL caption", g_mqr.shows == 1 and g_state.qr_open and eq(g_mqr.url_buf[0..g_mqr.url_len], link) and eq(g_mqr.cap_buf[0..g_mqr.cap_len], link));
    tickEv(5320);
    ck("timer polls QR window until closed", g_mqr.polls == 1 and !g_state.qr_open);
    // Clipboard success.
    keyEv(std_ui.KEY_HOME, 0, 5400);
    const link2 = ui.rowLink(&g_state, selectedRow(), item_link_buf[0..]);
    keyEv(0x43, std_ui.MOD_CTRL, 5410);
    ck("Ctrl+C copies article URL via clipboard", g_bctx.clip_calls == 1 and g_bctx.clip_ok and eq(g_bctx.clip_buf[0..g_bctx.clip_len], link2));
    // Clipboard failure -> inline attention error, Esc clears.
    g_bctx.clip_ok = false;
    keyEv(0x43, std_ui.MOD_CTRL, 5420);
    ck("Ctrl+C failure inline attention", g_bctx.clip_calls == 2 and screenHas("Clipboard") and g_state.ui.attention_on and g_state.ui.attention_id == ui.W_NOTICE);
    keyEv(std_ui.KEY_ESC, 0, 5430);
    ck("Esc clears inline error", !g_state.notice_is_error and !(g_state.ui.attention_on and g_state.ui.attention_id == ui.W_NOTICE));
    g_bctx.clip_ok = true;
    // QR with empty link -> inline attention, no window.
    selectRowIndex(4, 5500);
    charEv('o', 5510);
    ck("o with empty URL inline attention", screenHas("No article URL.") and g_state.ui.attention_on and g_mqr.shows == 1);
}

fn testHelpThemeEsc() void {
    setupStandardStore();
    initApp();
    charEv('a', 6000);
    keyEv(std_ui_keys.KEY_F1, 0, 6005);
    ck("F1 blocked inside Add modal", g_state.modal == ui.MODAL_ADD and !g_state.help.open);
    keyEv(std_ui.KEY_ESC, 0, 6010);
    ck("Esc closes Add after blocked F1", g_state.modal == ui.MODAL_NONE and !g_state.help.open);
    charEv('R', 6020);
    keyEv(std_ui_keys.KEY_F1, 0, 6025);
    ck("F1 blocked inside Confirm modal", g_state.modal == ui.MODAL_CONFIRM and !g_state.help.open);
    g_state.ui.dirty_all = false;
    var ctev = baseEvent(6030);
    ctev.kind = .key;
    ctev.code = 0x54;
    ctev.mods = std_ui.MOD_CTRL;
    _ = app.handleEvent(&g_state, &ctev);
    ck("Ctrl+T blocked inside Confirm modal", !g_state.ui.dirty_all and g_state.modal == ui.MODAL_CONFIRM);
    keyEv(std_ui.KEY_ESC, 0, 6035);
    ck("Esc closes Confirm after blocked keys", g_state.modal == ui.MODAL_NONE);
    keyEv(std_ui_keys.KEY_F1, 0, 6100);
    ck("F1 opens focus-trapped keymap", g_state.help.open and screenHas("z98feed help  F1/Esc/Enter close"));
    ck("F1 keymap verbs + legend", screenHas("[Enter] read") and screenHas("[n/p] unread") and screenHas("[o] QR") and screenHas("[Ctrl+R] refresh") and screenHas("Colour legend"));
    const focus_before = g_state.ui.focus;
    const sel_before = g_state.table.selected;
    keyEv(std_ui.KEY_TAB, 0, 6110);
    keyEv(std_ui.KEY_DOWN, 0, 6120);
    charEv('n', 6130);
    ck("F1 traps focus/keys", g_state.help.open and g_state.ui.focus == focus_before and g_state.table.selected == sel_before);
    keyEv(std_ui.KEY_ESC, 0, 6140);
    ck("Esc closes F1 help", !g_state.help.open);
    // Ctrl+T dirty-all before draw.
    g_state.ui.dirty_all = false;
    var tev = baseEvent(6150);
    tev.kind = .key;
    tev.code = 0x54;
    tev.mods = std_ui.MOD_CTRL;
    const before_dirty = g_state.ui.dirty_all;
    _ = app.handleEvent(&g_state, &tev);
    ck("Ctrl+T marks dirty_all", !before_dirty and g_state.ui.dirty_all);
    app.draw(&g_state, 6150);
    // Esc hierarchy pager -> list.
    keyEv(std_ui.KEY_ENTER, 0, 6160);
    ck("Enter focuses pager", g_state.ui.focus == ui.W_PAGER);
    keyEv(std_ui.KEY_ESC, 0, 6170);
    ck("Esc pager -> list", g_state.ui.focus == ui.W_TABLE);
}

fn testPagerBoundaryOrphanPerf() void {
    resetStoreFiles();
    _ = addFeedOnly(URL_FEED, "Long Feed");
    var summary_buf: [8000]u8 = undefined;
    var sn: usize = 0;
    var k: usize = 0;
    const intro: []const u8 = "<h2>Orphan Heading</h2>";
    while (k < intro.len) : (k += 1) { summary_buf[sn] = intro[k]; sn += 1; }
    k = 0;
    while (k < 18) : (k += 1) {
        const p: []const u8 = "<p>Paragraph body for pagination and orphan rule validation.</p>";
        var j: usize = 0;
        while (j < p.len and sn < summary_buf.len) : (j += 1) { summary_buf[sn] = p[j]; sn += 1; }
    }
    // Place a heading near a page boundary later in the document.
    k = 0;
    while (k < 20) : (k += 1) {
        const p: []const u8 = "<p>More body text so the page is nearly full before the heading boundary test.</p>";
        var j: usize = 0;
        while (j < p.len and sn < summary_buf.len) : (j += 1) { summary_buf[sn] = p[j]; sn += 1; }
    }
    const boundary: []const u8 = "<h2>Boundary Heading</h2><p>Following body line.</p>";
    k = 0;
    while (k < boundary.len and sn < summary_buf.len) : (k += 1) { summary_buf[sn] = boundary[k]; sn += 1; }
    var one: [2]store.Item = undefined;
    one[0] = store.Item{
        .id = "long",
        .published_unix = 1704067200,
        .flags = 0,
        .title = "Long Article",
        .link = "http://example.test/long",
        .summary = summary_buf[0..sn],
    };
    one[1] = store.Item{
        .id = "second",
        .published_unix = 1704153600,
        .flags = 0,
        .title = "Second Article",
        .link = "http://example.test/second",
        .summary = "<p>Second preview body.</p>",
    };
    saveItems(0, one[0..2]);
    workReset();
    var st: store.RefreshState = undefined;
    store.stateInit(&st, 1);
    st.last_success_unix = NOW_UNIX;
    store.setFeedStatus(&st, 0, "ok", 0) catch {};
    store.saveRefreshState(&g_arena, ".", &st) catch {};
    initApp();
    ck("long preview built", g_state.preview_valid and g_state.pager.lines.len > 23 and g_state.pager.pages.len >= 2);
    ck("pager scroll default", g_state.pager.mode == std_ui.PAGER_SCROLL and g_state.pager.rows == 23);
    // Boundaries: Home/PgDn/PgUp/Space/End clamp.
    keyEv(std_ui.KEY_ENTER, 0, 7100);
    keyEv(std_ui.KEY_HOME, 0, 7110);
    ck("pager Home top 0", g_state.pager.top_line == 0);
    keyEv(std_ui_keys.KEY_PGUP, 0, 7120);
    ck("pager PgUp clamps at 0", g_state.pager.top_line == 0);
    keyEv(std_ui_keys.KEY_PGDN, 0, 7130);
    const after_pgdn = g_state.pager.top_line;
    ck("pager PgDn advances by rows", after_pgdn == 23);
    charEv(32, 7140);
    ck("pager Space char advances", g_state.pager.top_line > after_pgdn);
    var raw_space = gfx.Event{
        .kind = .key_down,
        .ch = 32,
        .code = 32,
        .x = 0,
        .y = 0,
        .px = 0,
        .py = 0,
        .button = 0,
        .wheel = 0,
        .cols = 100,
        .rows = 40,
        .mods = 0,
    };
    var space_ev = ui_replay.mapGfxEvent(&raw_space, 7145);
    ck("replay maps Space key_down to char event", space_ev.kind == .char and space_ev.ch == 32);
    const before_replay_space = g_state.pager.top_line;
    _ = app.handleEvent(&g_state, &space_ev);
    app.draw(&g_state, 7145);
    ck("replayed Space char scrolls pager", g_state.pager.top_line > before_replay_space);
    keyEv(std_ui_keys.KEY_PGUP, 0, 7150);
    keyEv(std_ui_keys.KEY_PGUP, 0, 7155);
    ck("pager PgUp returns", g_state.pager.top_line == after_pgdn);
    keyEv(std_ui.KEY_END, 0, 7160);
    const end_top = g_state.pager.top_line;
    keyEv(std_ui_keys.KEY_PGDN, 0, 7170);
    ck("pager End/PgDn clamps at end", end_top > 0 and g_state.pager.top_line == end_top);
    keyEv(std_ui.KEY_HOME, 0, 7180);
    // Orphan rule: no heading is last line of a page unless last line of doc.
    var orphan_ok = true;
    var pi: usize = 0;
    while (pi + 1 < g_state.pager.pages.len) : (pi += 1) {
        const pg = g_state.pager.pages[pi];
        if (pg.end_line > pg.start_line) {
            const last_idx: usize = @intCast(usize, pg.end_line - 1);
            if (last_idx < g_state.pager.lines.len) {
                const fl = g_state.pager.lines[last_idx].flags;
                if ((fl & std_flow_heading_mask()) != 0) orphan_ok = false;
            }
        }
    }
    ck("pager orphan rule: no heading at page bottom", orphan_ok);
    // Preview timing metric (selection change to a different uncached item).
    keyEv(std_ui.KEY_ESC, 0, 7200);
    keyEv(std_ui.KEY_DOWN, 0, 7210);
    ck("preview timing selected second item", g_state.preview_valid and eq(previewTitleSpan(), "Second Article"));
    const builds_before_preview = g_state.preview_builds;
    const t0 = time_mod.highRes();
    keyEv(std_ui.KEY_UP, 0, 7220);
    const t1 = time_mod.highRes();
    const freq = time_mod.highResFreq();
    var ms: u64 = 999999;
    if (freq > 0 and t1 >= t0) ms = ((t1 - t0) * 1000) / freq;
    const ms_ok = ms <= 20;
    ck("preview timing rebuilt uncached item", g_state.preview_builds == builds_before_preview + 1 and eq(previewTitleSpan(), "Long Article"));
    ck("preview render <=20ms", ms_ok);
    out("METRIC z98feed_preview_ms value=");
    printU64(ms);
    out(" unit=ms threshold=20");
    if (ms_ok) out(" PASS\n") else out(" FAIL\n");
    // Preview cache: selecting same item again does not rebuild.
    const builds_before = g_state.preview_builds;
    app.syncPreview(&g_state);
    ck("preview cache reusable for same item", g_state.preview_builds == builds_before);
    // Memory metrics.
    const cache_bytes: usize = g_state.cache_arena.used;
    const stats = std.gpa.gpaStats(&g_gpa);
    const gpa_live: usize = stats.small_bytes + stats.medium_bytes + stats.large_bytes;
    const peak: usize = @sizeOf(ui.State) + gpa_live;
    ck("production work arena allocated in GPA high-water", gpa_live >= app.PRODUCTION_WORK_ARENA_BYTES);
    const c_ok = cache_bytes <= store.CACHE_BUDGET_BYTES;
    const p_ok = peak < 3145728;
    ck("cache resident <=512KB", c_ok);
    ck("app peak <3MB", p_ok);
    out("METRIC z98feed_cache_bytes value=");
    printU64(@intCast(u64, cache_bytes));
    out(" unit=bytes threshold=524288");
    if (c_ok) out(" PASS\n") else out(" FAIL\n");
    out("METRIC z98feed_peak value=");
    printU64(@intCast(u64, peak));
    out(" unit=bytes threshold=3145728");
    if (p_ok) out(" PASS\n") else out(" FAIL\n");
    _ = eq;
}

fn std_flow_heading_mask() u8 {
    return 0x07;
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

fn testPreviewFailureClearsState() void {
    resetStoreFiles();
    _ = addFeedOnly(URL_FEED, "Failure Feed");
    var title_buf: [180]u8 = undefined;
    var ti: usize = 0;
    while (ti < title_buf.len) : (ti += 1) title_buf[ti] = 'T';
    var bad_buf: [2500]u8 = undefined;
    var bn: usize = 0;
    const open_p: []const u8 = "<p>";
    var k: usize = 0;
    while (k < open_p.len) : (k += 1) { bad_buf[bn] = open_p[k]; bn += 1; }
    const btag: []const u8 = "<b>x</b>";
    var r: usize = 0;
    while (r < 300) : (r += 1) {
        k = 0;
        while (k < btag.len) : (k += 1) { bad_buf[bn] = btag[k]; bn += 1; }
    }
    const close_p: []const u8 = "</p>";
    k = 0;
    while (k < close_p.len) : (k += 1) { bad_buf[bn] = close_p[k]; bn += 1; }
    var items: [2]store.Item = undefined;
    items[0] = store.Item{
        .id = "good",
        .published_unix = 1704067200,
        .flags = 0,
        .title = title_buf[0..],
        .link = "http://example.test/good",
        .summary = "Good <b>body</b>",
    };
    items[1] = store.Item{
        .id = "bad",
        .published_unix = 1704153600,
        .flags = 0,
        .title = "Bad HTML",
        .link = "http://example.test/bad",
        .summary = bad_buf[0..bn],
    };
    saveItems(0, items[0..2]);
    workReset();
    var st: store.RefreshState = undefined;
    store.stateInit(&st, 1);
    st.last_success_unix = NOW_UNIX;
    store.setFeedStatus(&st, 0, "ok", 0) catch {};
    store.saveRefreshState(&g_arena, ".", &st) catch {};
    initApp();
    ck("preview failure fixture: good preview built", g_state.preview_valid and g_state.pager.lines.len > 0);
    ck("preview title full length arena-copied", eq(previewTitleSpan(), title_buf[0..]) and previewTitleSpan().len == title_buf.len);
    const builds0 = g_state.preview_builds;
    keyEv(std_ui.KEY_DOWN, 0, 7000);
    ck("preview failure clears cache and pager", !g_state.preview_valid and g_state.pager.lines.len == 0 and g_state.pager.pages.len == 0 and g_state.preview_builds == builds0 + 1);
    ck("preview failure shows inline attention", screenHas("Preview error:"));
    keyEv(std_ui.KEY_UP, 0, 7010);
    ck("preview recovers after failed item", g_state.preview_valid and g_state.pager.lines.len > 0 and g_state.preview_builds == builds0 + 2 and eq(previewTitleSpan(), title_buf[0..]));
}

fn testCacheCapAndMultiFeed() void {
    resetStoreFiles();
    var f: usize = 0;
    var big_sum: [1600]u8 = undefined;
    var bs: usize = 0;
    while (bs < big_sum.len) : (bs += 1) big_sum[bs] = 'S';
    while (f < 8) : (f += 1) {
        var ub: [64]u8 = undefined;
        var un: usize = 0;
        const pre: []const u8 = "http://example.test/cap";
        var k: usize = 0;
        while (k < pre.len) : (k += 1) { ub[un] = pre[k]; un += 1; }
        ub[un] = @intCast(u8, '0' + f % 10); un += 1;
        _ = addFeedOnly(ub[0..un], "Cap Feed");
        var items: [30]store.Item = undefined;
        var tid: [30][12]u8 = undefined;
        var i: usize = 0;
        while (i < 30) : (i += 1) {
            var idb: [12]u8 = undefined;
            idb[0] = 'i';
            idb[1] = @intCast(u8, '0' + i / 10);
            idb[2] = @intCast(u8, '0' + i % 10);
            tid[i][0] = idb[0];
            tid[i][1] = idb[1];
            tid[i][2] = idb[2];
            items[i] = store.Item{
                .id = tid[i][0..3],
                .published_unix = 1704067200,
                .flags = 0,
                .title = "Cap title",
                .link = "http://example.test/cap",
                .summary = big_sum[0..],
            };
        }
        saveItems(@intCast(u32, f), items[0..30]);
    }
    initApp();
    const cache_bytes: usize = g_state.cache_arena.used;
    ck("multi-feed reader loaded within cache cap", g_state.row_count > 0 and cache_bytes <= store.CACHE_BUDGET_BYTES);
    ck("multi-feed rows bounded", g_state.row_count <= ui.MAX_ROWS);
    out("METRIC z98feed_cache_cap_bytes value=");
    printU64(@intCast(u64, cache_bytes));
    out(" unit=bytes threshold=524288");
    if (cache_bytes <= store.CACHE_BUDGET_BYTES) out(" PASS\n") else out(" FAIL\n");
    resetStoreFiles();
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

fn testGoldenAndReplay() void {
    setupStandardStore();
    initApp();
    writeGolden("main");
    keyEv(std_ui_keys.KEY_F1, 0, 8100);
    writeGolden("help");
    keyEv(std_ui.KEY_ESC, 0, 8110);
    charEv('a', 8120);
    writeGolden("add");
    keyEv(std_ui.KEY_ESC, 0, 8130);
    charEv('R', 8140);
    writeGolden("confirm");
    keyEv(std_ui.KEY_ESC, 0, 8150);
    // Replay fixture: parse 14-field records and apply.
    resetFix();
    const raw = fixture("reader_events.txt");
    var pos: usize = 0;
    var count: u32 = 0;
    var first_ok = false;
    var evbuf: [4]std_ui.UiEvent = undefined;
    while (pos < raw.len) {
        var end = pos;
        while (end < raw.len and raw[end] != '\n' and raw[end] != '\r') : (end += 1) {}
        if (end > pos and count < 4) {
            if (ui_replay.parseEvent(raw[pos..end], &evbuf[count])) {
                count += 1;
                first_ok = true;
            }
        }
        pos = end + 1;
        if (end < raw.len and raw[end] == '\r' and pos < raw.len and raw[pos] == '\n') pos += 1;
    }
    ck("replay fixture parses 14-field records", first_ok and count >= 2);
    keyEv(std_ui.KEY_HOME, 0, 8200);
    if (count > 0) {
        _ = app.handleEvent(&g_state, &evbuf[0]);
        app.draw(&g_state, 8210);
    }
    ck("replay key event moves selection", g_state.table.selected == 1);
}

pub fn main(argc: i32, argv: [*][*]u8) void {
    std.os.initArgs(argc, argv);
    if (std.os.argc() < 2) {
        out("usage: reader_test <fixtures_dir>\n");
        std.os.exit(2);
    }
    g_fixture_dir = std.os.argv(1);
    var cfg = std.gpa.gpaConfigTarget64();
    g_gpa = std.gpa.gpaInit(cfg) catch @panic("reader_test: gpa init failed");
    const work_ptr = std.gpa.gpaAlloc(&g_gpa, app.PRODUCTION_WORK_ARENA_BYTES, 8) orelse @panic("reader_test: work arena alloc failed");
    g_work_slice = work_ptr[0..app.PRODUCTION_WORK_ARENA_BYTES];
    g_arena = arena_mod.init(g_work_slice);
    testBaselineTabsTablePreview();
    testUnreadNavAndRead();
    testSearchTabsOverNine();
    testAddRemoveEmptyError();
    testRefreshQrClipboard();
    testHelpThemeEsc();
    testPagerBoundaryOrphanPerf();
    testPreviewFailureClearsState();
    testCacheCapAndMultiFeed();
    testGoldenAndReplay();
    resetStoreFiles();
    _ = std.gpa.gpaFree(&g_gpa, work_ptr);
    if (g_fail != 0) {
        out("reader_test FAIL\n");
        std.os.exit(1);
    }
    out("reader_test ok\n");
}
