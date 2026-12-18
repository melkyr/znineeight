// commander_test.zig — native recorded-transport gate for the z98dav
// dual-pane commander (Task A2).
//
// Drives production app.zig/ui.zig/queue.zig against examples/z98/common/
// mock_http.zig and locally authored fixtures (no socket/DNS/TLS). Emits
// token-grid goldens (std_ui Cell buffer semantic tokens) and checks layout,
// keys, modals, queue serialization/conflict/cancel/retry, traversal, empty
// and error states, plus listing memory/perf budgets.

const std = @import("std");
const arena_mod = @import("std_arena.zig");
const file_mod = @import("std_file.zig");
const http = @import("std_http.zig");
const time_mod = @import("std_time.zig");
const std_ui = @import("std_ui.zig");
const std_ui_keys = @import("std_ui_keys.zig");
const cred = @import("../../common/cred.zig");
const mock_http = @import("../../common/mock_http.zig");
const ui_replay = @import("../../common/ui_replay.zig");
const queue = @import("../queue.zig");
const ui = @import("../ui.zig");
const app = @import("../app.zig");

@cInclude("<std_os_prelude.h>");
@cInclude("<sys/stat.h>");
extern "stdcall" fn CreateDirectoryA(lpPathName: [*]const u8, lpSecurityAttributes: *void) i32;
extern "c" fn mkdir(path: [*]const u8, mode: u32) i32;

const FIX_BUF: usize = 1024 * 1024;
const ARENA_BUF: usize = 524288;
const SCREEN_MAX: usize = 16384;
const SEM_MAX: usize = 65536;
const URL_DAV: []const u8 = "http://example.test/dav/";
const USER: []const u8 = "alice";
const PASS: []const u8 = "s3cr3tPW";

var g_fail: u32 = 0;
var g_fixture_dir: []const u8 = "";
var g_fix_buf: [FIX_BUF]u8 = undefined;
var g_fix_arena = arena_mod.init(g_fix_buf[0..]);
var g_arena_buf: [ARENA_BUF]u8 = undefined;
var g_arena = arena_mod.init(g_arena_buf[0..]);
var g_mock_buf: [512 * 1024]u8 = undefined;
var g_mock_arena = arena_mod.init(g_mock_buf[0..]);
var g_mock: mock_http.MockHttp = undefined;
var g_factory: http.TransportFactory = undefined;
var g_ex: [16]mock_http.Exchange = undefined;
var g_state: app.State = undefined;
var g_backend_byte: u8 = 0;
var g_hook_calls: u32 = 0;
var g_fake_now: u32 = 1000;
var g_big_resp: [80000]u8 = undefined;
var g_big_resp_len: usize = 0;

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

fn startsWith(s: []const u8, p: []const u8) bool {
    if (p.len > s.len) return false;
    return eq(s[0..p.len], p);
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
    var p: [*]u8 = arena_mod.alloc(&g_fix_arena, cap) catch @panic("fixture alloc");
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

fn noopClipSet(ctx: *void, s: []const u8) bool {
    _ = ctx;
    _ = s;
    return false;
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
        .ctx = @ptrCast(*void, &g_backend_byte),
        .metrics = noopMetrics,
        .begin = noopBegin,
        .rect = noopRect,
        .draw = noopDraw,
        .scroll = noopScroll,
        .end = noopBegin,
        .clip_set = noopClipSet,
        .clip_get = noopClipGet,
        .title = noopTitle,
    };
}

fn mockSetup(count: usize) void {
    arena_mod.reset(&g_mock_arena);
    mock_http.init(&g_mock, &g_mock_arena, g_ex[0..count]) catch @panic("mock init");
    g_factory = mock_http.factory(&g_mock);
}

fn mkdirP(path: []const u8) void {
    if (path.len == 0 or path.len >= 512) return;
    var b: [512]u8 = undefined;
    var i: usize = 0;
    while (i < path.len) : (i += 1) b[i] = path[i];
    b[path.len] = 0;
    if (@isWindows()) {
        _ = CreateDirectoryA(@ptrCast([*]const u8, &b[0]), @ptrCast(*void, @intToPtr(*void, 0)));
    } else {
        _ = mkdir(@ptrCast([*]const u8, &b[0]), 493);
    }
}

fn writeFile(path: []const u8, data: []const u8) void {
    file_mod.writeAll(path, data) catch @panic("write test file");
}

fn removeFile(path: []const u8) void {
    file_mod.remove(path) catch {};
}

fn initApp(local_root: []const u8, cred_path: []const u8) void {
    arena_mod.reset(&g_arena);
    app.initState(&g_state, &g_arena, dummyBackend(), &g_factory, cred_path, local_root);
    ui.drawState(&g_state, 0);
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

fn keyEv(code: u16, mods: u8, now: u32) void {
    var ev = baseEvent(now);
    ev.kind = .key;
    ev.code = code;
    ev.mods = mods;
    _ = app.handleEvent(&g_state, &ev);
    ui.drawState(&g_state, now);
}

fn charEv(ch: u8, now: u32) void {
    var ev = baseEvent(now);
    ev.kind = .char;
    ev.ch = ch;
    _ = app.handleEvent(&g_state, &ev);
    ui.drawState(&g_state, now);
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
    _ = app.handleEvent(&g_state, &ev);
    ui.drawState(&g_state, now);
}

fn screenText(buf: []u8) []const u8 {
    const n = app.dumpCells(&g_state, buf);
    return buf[0..n];
}

fn screenHas(needle: []const u8) bool {
    var buf: [SCREEN_MAX]u8 = undefined;
    return contains(screenText(buf[0..]), needle);
}

fn connect(url: []const u8, user: []const u8, pass: []const u8, remember: bool, now_in: u32) u32 {
    var now = now_in;
    keyEv(std_ui_keys.KEY_F9, 0, now);
    now += 10;
    now = textEv(url, now);
    now += 10;
    keyEv(std_ui.KEY_TAB, 0, now);
    now += 10;
    now = textEv(user, now);
    now += 10;
    keyEv(std_ui.KEY_TAB, 0, now);
    now += 10;
    now = textEv(pass, now);
    now += 10;
    keyEv(std_ui.KEY_TAB, 0, now);
    now += 10;
    if (remember) {
        keyEv(std_ui.KEY_ENTER, 0, now);
        now += 10;
    }
    keyEv(std_ui.KEY_TAB, 0, now);
    now += 10;
    keyEv(std_ui.KEY_ENTER, 0, now);
    now += 10;
    return now;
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

fn testBaseline() void {
    resetFix();
    _ = fixture("cmd_list_root.http"); // allocate first
    const root_list = fixture("cmd_list_root.http");
    // Re-read correctly: reset and load once.
    resetFix();
    const root_resp = fixture("cmd_list_root.http");
    mkdirP("loc_main");
    writeFile("loc_main/alpha.txt", "alpha");
    writeFile("loc_main/beta.bin", "bin");
    g_ex[0] = mock_http.Exchange{ .request = "", .response = root_resp };
    mockSetup(1);
    initApp("loc_main", "cmd_main.cred");
    _ = root_list;
    ck("empty state: disconnected placeholder", screenHas("Not connected. F9 to connect."));
    const st0 = app.statusText(&g_state);
    ck("status row38 exact disconnected", eq(st0, "0 active \xC2\xB7 0 done \xC2\xB7 0 queued   0 B/s   - \xC2\xB7 disconnected"));
    ck("hint row39 exact", screenHas("[Tab] pane [F5] copy [F6] move [F7] mkdir [F8] del [F9] connect [F10] quit"));
    ck("local listing sorted", screenHas("alpha.txt") and screenHas("beta.bin"));
    ck("requests none before connect", mock_http.openCount(&g_mock) == 0);
    var now: u32 = 1000;
    now = connect(URL_DAV, USER, PASS, false, now);

    ck("connect PROPFIND", mock_http.openCount(&g_mock) == 1 and contains(mock_http.requestAt(&g_mock, 0), "PROPFIND /dav/ HTTP/1.1\r\n"));
    ck("connect modal closed", g_state.modal == ui.MODAL_NONE and !screenHas("Connect to WebDAV"));
    ck("remote listing names", screenHas("notes.txt") and screenHas("docs") and screenHas("photos"));
    ck("remote self entry filtered", !screenHas("Root"));
    ck("headers present", screenHas("Name") and screenHas("Size") and screenHas("Date"));
    ck("status row38 exact connected", eq(app.statusText(&g_state), "0 active \xC2\xB7 0 done \xC2\xB7 0 queued   0 B/s   example.test \xC2\xB7 connected"));
    ck("password not on screen", !screenHas(PASS));
    ck("active pane remote after connect", g_state.active_pane == 1);
    // Tab back to local; check active switch.
    keyEv(std_ui.KEY_TAB, 0, now + 100);
    ck("Tab switches to local", g_state.active_pane == 0);
    // Pane navigation on local: 2 files + parent.
    keyEv(std_ui.KEY_DOWN, 0, now + 110);
    ck("Down selects row1", g_state.left.table.selected == 1);
    charEv('j', now + 111);
    ck("j moves down", g_state.left.table.selected == 2);
    charEv('k', now + 112);
    ck("k moves up", g_state.left.table.selected == 1);
    keyEv(std_ui_keys.KEY_PGDN, 0, now + 113);
    ck("PgDn moves selection", g_state.left.table.selected == 2);
    keyEv(std_ui_keys.KEY_PGUP, 0, now + 114);
    ck("PgUp moves selection", g_state.left.table.selected == 0);
    keyEv(std_ui.KEY_END, 0, now + 120);
    ck("End selects last", g_state.left.table.selected == 2);
    keyEv(std_ui.KEY_HOME, 0, now + 130);
    keyEv(std_ui.KEY_DOWN, 0, now + 135);
    ck("Home/Down selects alpha", g_state.left.table.selected == 1);
    // Ins mark + advance.
    keyEv(std_ui_keys.KEY_INSERT, 0, now + 140);
    ck("Ins marks current and advances", (g_state.left.flags[1] & ui.PF_MARKED) != 0 and g_state.left.table.selected == 2);
    keyEv(0x41, std_ui.MOD_CTRL, now + 150);
    ck("Ctrl+A marks all visible", (g_state.left.flags[1] & ui.PF_MARKED) != 0 and (g_state.left.flags[2] & ui.PF_MARKED) != 0);
    // F1 help focus trap.
    keyEv(std_ui_keys.KEY_F1, 0, now + 160);
    ck("F1 opens help", g_state.help.open and screenHas("z98dav help"));
    ck("F1 keymap lists verbs", screenHas("F5 copy") and screenHas("F9 connect") and screenHas("Ctrl+Q queue"));
    const focus_before = g_state.ui.focus;
    keyEv(std_ui.KEY_TAB, 0, now + 170);
    keyEv(std_ui_keys.KEY_F5, 0, now + 180);
    ck("help traps focus/keys", g_state.help.open and g_state.ui.focus == focus_before and g_state.queue.count == 0);
    keyEv(std_ui.KEY_ESC, 0, now + 190);
    ck("Esc closes help", !g_state.help.open);
    // Ctrl+T dirty-all (inspect before the next draw clears it).
    g_state.ui.dirty_all = false;
    var tev = baseEvent(now + 200);
    tev.kind = .key;
    tev.code = 0x54;
    tev.mods = std_ui.MOD_CTRL;
    _ = app.handleEvent(&g_state, &tev);
    ck("Ctrl+T marks dirty_all", g_state.ui.dirty_all);
    ui.drawState(&g_state, now + 200);
    // Ctrl+Q toggle expand/collapse and Esc hierarchy collapse.
    if (ui.findWidgetIndex(&g_state, ui.W_QUEUE)) |qi| {
        ck("queue widget 5 visible rows collapsed", g_state.ui.widgets[qi].h == 5);
    }
    keyEv(0x51, std_ui.MOD_CTRL, now + 210);
    ck("Ctrl+Q expands queue", g_state.queue_expanded);
    if (ui.findWidgetIndex(&g_state, ui.W_QUEUE)) |qi| {
        ck("queue widget expands full pane", g_state.ui.widgets[qi].h == 37);
    }
    keyEv(std_ui.KEY_ESC, 0, now + 215);
    ck("Esc collapses expanded queue", !g_state.queue_expanded);
    keyEv(0x51, std_ui.MOD_CTRL, now + 220);
    keyEv(0x51, std_ui.MOD_CTRL, now + 225);
    ck("Ctrl+Q collapses queue (no quit)", !g_state.queue_expanded and !g_state.quit_requested);
    // Row38 middle dot in cell grid encoded CP1252 0xB7.
    var cbuf: [SCREEN_MAX]u8 = undefined;
    const scr = screenText(cbuf[0..]);
    ck("row38 token text exact", contains(scr, "0 active \xB7 0 done \xB7 0 queued   0 B/s   example.test \xB7 connected"));

    removeFile("cmd_main.cred");
    removeFile("cmd_main.bk");
    removeFile("cmd_main.tp");
}

fn testEnterDirDownload() void {
    resetFix();
    const root_resp = fixture("cmd_list_root.http");
    const sub_resp = fixture("cmd_list_sub.http");
    const get_resp = fixture("get_hello_world.http");
    mkdirP("loc_enter");
    writeFile("loc_enter/alpha.txt", "alpha");
    removeFile("loc_enter/NOTES.TXT");
    g_ex[0] = mock_http.Exchange{ .request = "", .response = root_resp };
    g_ex[1] = mock_http.Exchange{ .request = "", .response = sub_resp };
    g_ex[2] = mock_http.Exchange{ .request = "", .response = root_resp };
    g_ex[3] = mock_http.Exchange{ .request = "", .response = get_resp };
    mockSetup(4);
    initApp("loc_enter", "cmd_enter.cred");
    var now: u32 = 2000;
    now = connect(URL_DAV, USER, PASS, false, now) + 100;
    // Remote rows: .., notes.txt, docs, photos.
    keyEv(std_ui.KEY_HOME, 0, now);
    keyEv(std_ui.KEY_DOWN, 0, now + 10);
    keyEv(std_ui.KEY_DOWN, 0, now + 20);
    ck("selected remote docs", eq(ui.paneName(&g_state.right, @intCast(usize, g_state.right.table.selected)), "docs"));
    keyEv(std_ui.KEY_ENTER, 0, now + 30);
    ck("Enter dir PROPFIND docs/", mock_http.openCount(&g_mock) == 2 and contains(mock_http.requestAt(&g_mock, 1), "PROPFIND /dav/docs/ HTTP/1.1\r\n"));
    ck("Entered docs shows readme", screenHas("readme.txt"));
    // Go back up via Enter on parent row 0.
    keyEv(std_ui.KEY_HOME, 0, now + 40);
    keyEv(std_ui.KEY_ENTER, 0, now + 50);
    ck("parent PROPFIND root", mock_http.openCount(&g_mock) == 3 and contains(mock_http.requestAt(&g_mock, 2), "PROPFIND /dav/ HTTP/1.1\r\n"));
    // Enter notes.txt (row 1) -> download to local and select.
    keyEv(std_ui.KEY_HOME, 0, now + 60);
    keyEv(std_ui.KEY_DOWN, 0, now + 70);
    keyEv(std_ui.KEY_ENTER, 0, now + 80);
    ck("Enter file enqueued download", g_state.queue.count == 1);
    tickEv(now + 90);
    ck("GET request for notes", mock_http.openCount(&g_mock) == 4 and contains(mock_http.requestAt(&g_mock, 3), "GET /dav/notes.txt HTTP/1.1\r\n"));
    ck("download done", queue.countState(&g_state.queue, queue.STATE_DONE) == 1 and queue.countState(&g_state.queue, queue.STATE_FAILED) == 0);
    ck("local 8.3 file written", file_mod.exists("loc_enter/NOTES.TXT"));
    ck("local pane selected downloaded", eq(ui.paneName(&g_state.left, @intCast(usize, g_state.left.table.selected)), "NOTES.TXT"));
    ck("active pane switched to local select", g_state.active_pane == 0);
}

fn testConflictAndQueue() void {
    resetFix();
    const conflict_resp = fixture("cmd_list_conflict.http");
    const root_resp = fixture("cmd_list_root.http");
    const put_resp = fixture("put_created.http");
    const get_resp = fixture("get_hello_world.http");
    mkdirP("loc_cf");
    writeFile("loc_cf/notes.txt", "local");
    writeFile("loc_cf/a.txt", "A");
    writeFile("loc_cf/b.txt", "B");
    removeFile("loc_cf/NOTES~1.TXT");
    // Download conflict: local NOTES.TXT exists, remote notes.txt exists.
    mkdirP("loc_dl");
    writeFile("loc_dl/NOTES.TXT", "old");
    removeFile("loc_dl/NOTES~1.TXT");
    g_ex[0] = mock_http.Exchange{ .request = "", .response = conflict_resp };
    g_ex[1] = mock_http.Exchange{ .request = "", .response = get_resp };
    g_ex[2] = mock_http.Exchange{ .request = "", .response = put_resp };
    g_ex[3] = mock_http.Exchange{ .request = "", .response = put_resp };
    mockSetup(4);
    initApp("loc_dl", "cmd_cf.cred");
    var now: u32 = 3000;
    now = connect(URL_DAV, USER, PASS, false, now) + 100;
    // Remote rows: .., notes.txt, a.txt, b.txt.
    keyEv(std_ui.KEY_HOME, 0, now);
    keyEv(std_ui.KEY_DOWN, 0, now + 10);
    // F5 copy download conflict.
    keyEv(std_ui_keys.KEY_F5, 0, now + 20);
    tickEv(now + 30);
    ck("download conflict modal open", g_state.modal == ui.MODAL_CONFLICT);
    ck("conflict modal verbs/sizes", screenHas("Overwrite") and screenHas("Skip") and screenHas("Rename") and screenHas("Cancel") and screenHas("Apply to all") and screenHas("size=99") and screenHas("size=3"));
    // Rename once.
    charEv('r', now + 40);
    ck("conflict resolved closes modal", g_state.modal == ui.MODAL_NONE);
    tickEv(now + 50);
    ck("rename download wrote NOTES~1.TXT", file_mod.exists("loc_dl/NOTES~1.TXT"));
    ck("original local preserved", file_mod.exists("loc_dl/NOTES.TXT"));
    ck("download rename reason done", queue.countState(&g_state.queue, queue.STATE_DONE) == 1 and queue.countState(&g_state.queue, queue.STATE_FAILED) == 0);
    // Upload conflict + apply-all rename for a.txt and b.txt.
    g_ex[0] = mock_http.Exchange{ .request = "", .response = conflict_resp };
    g_ex[1] = mock_http.Exchange{ .request = "", .response = put_resp };
    g_ex[2] = mock_http.Exchange{ .request = "", .response = put_resp };
    g_ex[3] = mock_http.Exchange{ .request = "", .response = put_resp };
    mockSetup(4);
    initApp("loc_cf", "cmd_cf2.cred");
    now = connect(URL_DAV, USER, PASS, false, 4000) + 100;
    keyEv(std_ui.KEY_TAB, 0, now);
    // local rows: .., a.txt, b.txt, notes.txt. Mark a and b only.
    keyEv(std_ui.KEY_HOME, 0, now + 5);
    keyEv(std_ui.KEY_DOWN, 0, now + 10);
    keyEv(std_ui_keys.KEY_INSERT, 0, now + 15);
    keyEv(std_ui_keys.KEY_INSERT, 0, now + 20);
    ck("local marked two files", ui.paneCountMarked(&g_state.left) == 2);
    keyEv(std_ui_keys.KEY_F5, 0, now + 30);
    ck("batch enqueued 2", g_state.queue.count == 2 and queue.countState(&g_state.queue, queue.STATE_QUEUED) == 2);
    tickEv(now + 40);
    ck("first upload conflict modal", g_state.modal == ui.MODAL_CONFLICT);
    charEv('a', now + 50);
    charEv('r', now + 60);
    tickEv(now + 70);
    ck("first upload renamed a~1", mock_http.openCount(&g_mock) >= 2 and contains(mock_http.requestAt(&g_mock, 1), "PUT /dav/a~1.txt HTTP/1.1\r\n"));
    tickEv(now + 80);
    ck("apply-all second upload b~1", mock_http.openCount(&g_mock) >= 3 and contains(mock_http.requestAt(&g_mock, 2), "PUT /dav/b~1.txt HTTP/1.1\r\n"));
    ck("apply-all batch both done", queue.countState(&g_state.queue, queue.STATE_DONE) == 2 and g_state.modal == ui.MODAL_NONE);
    // Single overwrite conflict for notes.txt (selected row advanced to row3).
    keyEv(std_ui_keys.KEY_F5, 0, now + 90);
    tickEv(now + 100);
    ck("notes upload conflict modal", g_state.modal == ui.MODAL_CONFLICT);
    charEv('o', now + 110);
    tickEv(now + 120);
    ck("overwrite upload notes.txt", mock_http.openCount(&g_mock) >= 4 and contains(mock_http.requestAt(&g_mock, 3), "PUT /dav/notes.txt HTTP/1.1\r\n"));
    ck("all 3 uploads done", queue.countState(&g_state.queue, queue.STATE_DONE) == 3);
}


fn testErrorsRetryCancelQuit() void {
    resetFix();
    const root_resp = fixture("cmd_list_root.http");
    const unauth = fixture("unauthorized_401.http");
    const hello = fixture("get_hello_world.http");
    const put_resp = fixture("put_created.http");
    mkdirP("loc_err");
    removeFile("loc_err/NOTES.TXT");
    g_ex[0] = mock_http.Exchange{ .request = "", .response = root_resp };
    g_ex[1] = mock_http.Exchange{ .request = "", .response = unauth };
    g_ex[2] = mock_http.Exchange{ .request = "", .response = hello };
    mockSetup(3);
    initApp("loc_err", "cmd_err.cred");
    var now: u32 = 5000;
    now = connect(URL_DAV, USER, PASS, false, now) + 100;
    keyEv(std_ui.KEY_HOME, 0, now);
    keyEv(std_ui.KEY_DOWN, 0, now + 10);
    keyEv(std_ui_keys.KEY_F5, 0, now + 20);
    tickEv(now + 30);
    ck("failed auth transfer retained", g_state.queue.count == 1 and queue.countState(&g_state.queue, queue.STATE_FAILED) == 1);
    const tf = &g_state.queue.items[0];
    ck("failed reason DavError name AuthRequired", eq(queue.reasonText(tf), "AuthRequired"));
    ck("inline attention error", screenHas("AuthRequired"));
    // Retry succeeded.
    charEv('r', now + 40);
    ck("retry requeues failed", queue.countState(&g_state.queue, queue.STATE_QUEUED) == 1);
    tickEv(now + 50);
    ck("retry succeeded", queue.countState(&g_state.queue, queue.STATE_DONE) == 1 and file_mod.exists("loc_err/NOTES.TXT"));
    ck("failed retry reason cleared", queue.reasonText(&g_state.queue.items[0]).len == 0);
    // Queue cancel queued: local file upload queued and cancelled.
    writeFile("loc_err/cancelme.txt", "x");
    g_ex[0] = mock_http.Exchange{ .request = "", .response = root_resp };
    mockSetup(1);
    initApp("loc_err", "cmd_err2.cred");
    now = connect(URL_DAV, USER, PASS, false, 6000) + 100;
    keyEv(std_ui.KEY_TAB, 0, now);
    keyEv(std_ui.KEY_HOME, 0, now + 10);
    keyEv(std_ui.KEY_DOWN, 0, now + 20);
    keyEv(std_ui_keys.KEY_F5, 0, now + 30);
    ck("queued before tick", queue.countState(&g_state.queue, queue.STATE_QUEUED) == 1);
    charEv('c', now + 40);
    ck("cancel queued marks done cancelled", queue.countState(&g_state.queue, queue.STATE_QUEUED) == 0 and queue.countState(&g_state.queue, queue.STATE_DONE) == 1);
    // Active transfer quit confirm: enqueue another file then F10 (queued counts as active/queued).
    keyEv(std_ui_keys.KEY_F5, 0, now + 80);
    ck("queued second for quit", queue.countState(&g_state.queue, queue.STATE_QUEUED) == 1);
    keyEv(std_ui_keys.KEY_F10, 0, now + 90);
    ck("F10 confirm modal with active/queued", g_state.modal == ui.MODAL_CONFIRM and screenHas("Abort and quit") and screenHas("Cancel") and screenHas("irreversible") and g_state.ui.attention_on and g_state.ui.attention_id == ui.W_CONFIRM_MSG);
    keyEv(std_ui.KEY_TAB, 0, now + 100);
    keyEv(std_ui.KEY_ENTER, 0, now + 110);
    ck("abort and quit clears transfers", g_state.quit_requested and queue.unfinished(&g_state.queue) == 0);
}

fn printU64(v: u64) void {
    var tmp: [20]u8 = undefined;
    var n: usize = 0;
    var x = v;
    if (x == 0) {
        tmp[0] = '0';
        n = 1;
    } else {
        while (x > 0) : (x /= 10) {
            tmp[n] = @intCast(u8, 48 + (x % 10));
            n += 1;
        }
    }
    var b: [20]u8 = undefined;
    var i: usize = 0;
    while (i < n) : (i += 1) b[i] = tmp[n - 1 - i];
    out(b[0..n]);
}

fn testMemoryPerf() void {
    resetFix();
    var n: usize = 0;
    const buf = arena_mod.alloc(&g_fix_arena, 300000) catch @panic("perf alloc");
    var p: usize = 0;
    const hdr: []const u8 = "HTTP/1.1 207 Multi-Status\r\n\r\n<D:multistatus xmlns:D=\"DAV:\">";
    var i: usize = 0;
    while (i < hdr.len) : (i += 1) { buf[p] = hdr[i]; p += 1; }
    i = 0;
    while (i < 1000) : (i += 1) {
        const ent: []const u8 = "<D:response><D:href>/dav/f.txt</D:href><D:propstat><D:prop><D:getcontentlength>1</D:getcontentlength></D:prop><D:status>HTTP/1.1 200 OK</D:status></D:propstat></D:response>";
        var k: usize = 0;
        while (k < ent.len) : (k += 1) { buf[p] = ent[k]; p += 1; }
    }
    const tail: []const u8 = "</D:multistatus>";
    i = 0;
    while (i < tail.len) : (i += 1) { buf[p] = tail[i]; p += 1; }
    g_ex[0] = mock_http.Exchange{ .request = "", .response = buf[0..p] };
    mockSetup(1);
    mkdirP("loc_perf");
    initApp("loc_perf", "cmd_perf.cred");
    var now: u32 = 7000;
    const t0 = time_mod.highRes();
    now = connect(URL_DAV, USER, PASS, false, now);
    const t1 = time_mod.highRes();
    const freq = time_mod.highResFreq();
    var ms: u64 = 999999;
    if (freq > 0 and t1 >= t0) ms = ((t1 - t0) * 1000) / freq;
    const list_bytes: usize = @sizeOf(ui.PaneList);
    const queue_bytes: usize = @sizeOf(queue.Queue);
    const state_bytes: usize = @sizeOf(ui.State);
    const peak: usize = state_bytes + g_arena.used;
    const lb_ok = list_bytes <= 65536;
    const qb_ok = queue_bytes <= 65536;
    const pk_ok = peak < 3145728;
    const ms_ok = ms <= 300;
    ck("perf: 1000-entry listing loaded", g_state.right.count >= 1000);
    out("METRIC z98dav_commander_listing_bytes value=");
    printU64(@intCast(u64, list_bytes));
    out(" unit=bytes threshold=65536");
    if (lb_ok) out(" PASS\n") else out(" FAIL\n");
    out("METRIC z98dav_commander_queue_bytes value=");
    printU64(@intCast(u64, queue_bytes));
    out(" unit=bytes threshold=65536");
    if (qb_ok) out(" PASS\n") else out(" FAIL\n");
    out("METRIC z98dav_commander_peak value=");
    printU64(@intCast(u64, peak));
    out(" unit=bytes threshold=3145728");
    if (pk_ok) out(" PASS\n") else out(" FAIL\n");
    out("METRIC z98dav_commander_listing_ms value=");
    printU64(ms);
    out(" unit=ms threshold=300");
    if (ms_ok) out(" PASS\n") else out(" FAIL\n");
    ck("remote listing <=64KB", lb_ok);
    ck("queue <=64KB", qb_ok);
    ck("app peak <3MB", pk_ok);
    ck("1000-entry listing <=300ms", ms_ok);
    _ = now;
}

fn testDisconnectRootsEmpty() void {
    resetFix();
    const empty_resp = fixture("cmd_list_empty.http");
    const sub_resp = fixture("cmd_list_sub.http");
    mkdirP("loc_empty");
    mkdirP("loc_other");
    g_ex[0] = mock_http.Exchange{ .request = "", .response = empty_resp };
    mockSetup(1);
    initApp("loc_empty", "cmd_empty.cred");
    ck("empty local message", screenHas("Empty local directory. F5 copy."));
    var now: u32 = 8000;
    now = connect(URL_DAV, USER, PASS, false, now) + 100;
    ck("empty remote message", screenHas("Empty remote directory. F5 copy."));
    // Ctrl+L local root modal.
    keyEv(0x4C, std_ui.MOD_CTRL, now + 10);
    ck("Ctrl+L opens local root modal", g_state.modal == ui.MODAL_PROMPT and screenHas("Local root"));
    keyEv(std_ui.KEY_ESC, 0, now + 20);
    ck("Esc closes prompt", g_state.modal == ui.MODAL_NONE);
    // Ctrl+R remote root traversal rejected.
    keyEv(0x52, std_ui.MOD_CTRL, now + 30);
    ck("Ctrl+R opens remote root modal", g_state.modal == ui.MODAL_PROMPT and screenHas("Remote root"));
    ui.setEditText(&g_state, ui.W_PROMPT_INPUT, "../evil");
    keyEv(std_ui.KEY_ENTER, 0, now + 40);
    ck("remote root traversal rejected", g_state.modal == ui.MODAL_NONE and screenHas("InvalidPath"));
    // Disconnect via F9 modal.
    keyEv(std_ui_keys.KEY_F9, 0, now + 50);
    // focus starts URL; tab through user, pass, remember, connect, disconnect
    keyEv(std_ui.KEY_TAB, 0, now + 60);
    keyEv(std_ui.KEY_TAB, 0, now + 70);
    keyEv(std_ui.KEY_TAB, 0, now + 80);
    keyEv(std_ui.KEY_TAB, 0, now + 90);
    keyEv(std_ui.KEY_TAB, 0, now + 100);
    keyEv(std_ui.KEY_ENTER, 0, now + 110);
    ck("disconnect clears remote pane", !g_state.connected and g_state.right.count == 1 and screenHas("Not connected. F9 to connect."));
    ck("status returns disconnected", eq(app.statusText(&g_state), "0 active \xC2\xB7 0 done \xC2\xB7 0 queued   0 B/s   - \xC2\xB7 disconnected"));
    _ = sub_resp;
}

fn testTraversalAndRemember() void {
    resetFix();
    const trav_resp = fixture("propfind_list.http");
    const hello = fixture("get_hello_world.http");
    mkdirP("loc_trav");
    removeFile("loc_trav/AUTOEXEC.BAT");
    g_ex[0] = mock_http.Exchange{ .request = "", .response = trav_resp };
    g_ex[1] = mock_http.Exchange{ .request = "", .response = hello };
    mockSetup(2);
    initApp("loc_trav", "cmd_remember.cred");
    var now: u32 = 9000;
    keyEv(std_ui_keys.KEY_F9, 0, now);
    now += 10;
    now = textEv(URL_DAV, now);
    now += 10;
    keyEv(std_ui.KEY_TAB, 0, now);
    now += 10;
    now = textEv(USER, now);
    now += 10;
    keyEv(std_ui.KEY_TAB, 0, now);
    now += 10;
    now = textEv(PASS, now);
    now += 10;
    ck("remember password masked on screen", !screenHas(PASS) and screenHas("********"));
    keyEv(std_ui.KEY_TAB, 0, now);
    now += 10;
    keyEv(std_ui.KEY_ENTER, 0, now);
    now += 10;
    keyEv(std_ui.KEY_TAB, 0, now);
    now += 10;
    keyEv(std_ui.KEY_ENTER, 0, now);
    now += 110;
    var slot: cred.CredentialSlot = undefined;
    var loaded_ok = true;
    cred.load(&slot, "cmd_remember.cred") catch { loaded_ok = false; };
    ck("remember writes cred", loaded_ok and contains(slot.bytes[0..slot.len], "[dav]") and contains(slot.bytes[0..slot.len], USER));
    // Remote listing from propfind_list: parent, My File.txt, caf?, AUTOEXEC.BAT
    ck("traversal display name shown sanitized", screenHas("AUTOEXEC.BAT"));
    // Select AUTOEXEC.BAT by End and Enter (download -> local 8.3 sanitized).
    keyEv(std_ui.KEY_END, 0, now + 10);
    keyEv(std_ui.KEY_ENTER, 0, now + 20);
    tickEv(now + 30);
    ck("traversal download contained under local root", file_mod.exists("loc_trav/AUTOEXEC.BAT"));
    ck("traversal no write in cwd", !file_mod.exists("AUTOEXEC.BAT"));
    removeFile("loc_trav/AUTOEXEC.BAT");
    removeFile("cmd_remember.cred");
    removeFile("cmd_remember.bk");
    removeFile("cmd_remember.tp");
}

fn testGoldenLayout() void {
    resetFix();
    const root_resp = fixture("cmd_list_root.http");
    mkdirP("loc_gold");
    g_ex[0] = mock_http.Exchange{ .request = "", .response = root_resp };
    mockSetup(1);
    initApp("loc_gold", "cmd_gold.cred");
    var now: u32 = 10000;
    now = connect(URL_DAV, USER, PASS, false, now) + 100;
    var pev: std_ui.UiEvent = undefined;
    ck("replay 14-field event parses", ui_replay.parseEvent("key 0 0 259 0 0 0 0 0 0 0 10110 100 40", &pev));
    _ = app.handleEvent(&g_state, &pev);
    ui.drawState(&g_state, now + 20);
    writeGolden("main");
    keyEv(std_ui_keys.KEY_F1, 0, now + 30);
    writeGolden("help");
    keyEv(std_ui.KEY_ESC, 0, now + 40);
    ck("golden: help closed after capture", !g_state.help.open);
    keyEv(std_ui_keys.KEY_F10, 0, now + 50);
    ck("F10 with no active transfer quits immediately", g_state.quit_requested);
}

fn testFileOpsLocal() void {
    resetFix();
    const root_resp = fixture("cmd_list_root.http");
    const put_resp = fixture("put_created.http");
    mkdirP("loc_ops");
    writeFile("loc_ops/copy.txt", "copy");
    writeFile("loc_ops/move.txt", "move");
    writeFile("loc_ops/ren.txt", "ren");
    g_ex[0] = mock_http.Exchange{ .request = "", .response = root_resp };
    g_ex[1] = mock_http.Exchange{ .request = "", .response = put_resp };
    g_ex[2] = mock_http.Exchange{ .request = "", .response = put_resp };
    mockSetup(3);
    initApp("loc_ops", "cmd_ops.cred");
    var now: u32 = 11000;
    now = connect(URL_DAV, USER, PASS, false, now) + 100;
    keyEv(std_ui.KEY_TAB, 0, now);
    keyEv(std_ui.KEY_HOME, 0, now + 10);
    keyEv(std_ui.KEY_DOWN, 0, now + 20);
    // F5 copy local -> remote.
    keyEv(std_ui_keys.KEY_F5, 0, now + 30);
    tickEv(now + 40);
    ck("F5 copy PUT request", mock_http.openCount(&g_mock) >= 2 and contains(mock_http.requestAt(&g_mock, 1), "PUT /dav/copy.txt HTTP/1.1\r\n"));
    ck("F5 copy keeps local and adds remote", file_mod.exists("loc_ops/copy.txt") and ui.paneFind(&g_state.right, "copy.txt") != null);
    // F6 move local -> remote removes local file.
    keyEv(std_ui.KEY_DOWN, 0, now + 50);
    keyEv(std_ui_keys.KEY_F6, 0, now + 60);
    tickEv(now + 70);
    ck("F6 move PUT request", mock_http.openCount(&g_mock) >= 3 and contains(mock_http.requestAt(&g_mock, 2), "PUT /dav/move.txt HTTP/1.1\r\n"));
    ck("F6 move deletes local and adds remote", !file_mod.exists("loc_ops/move.txt") and ui.paneFind(&g_state.right, "move.txt") != null);
    // F7 mkdir local.
    keyEv(std_ui_keys.KEY_F7, 0, now + 80);
    ck("F7 opens Mkdir prompt", g_state.modal == ui.MODAL_PROMPT and screenHas("Create folder name") and screenHas("Create"));
    now = textEv("newdir", now + 90);
    keyEv(std_ui.KEY_ENTER, 0, now + 10);
    ck("F7 local mkdir creates dir", file_mod.exists("loc_ops/newdir") and g_state.modal == ui.MODAL_NONE);
    // F2 rename local (ren.txt is row 3: .., copy, newdir, ren).
    keyEv(std_ui.KEY_HOME, 0, now + 20);
    keyEv(std_ui.KEY_DOWN, 0, now + 30);
    keyEv(std_ui.KEY_DOWN, 0, now + 40);
    keyEv(std_ui.KEY_DOWN, 0, now + 50);
    keyEv(std_ui_keys.KEY_F2, 0, now + 60);
    ck("F2 opens Rename modal", g_state.modal == ui.MODAL_PROMPT and screenHas("Rename (MOVE)"));
    ui.setEditText(&g_state, ui.W_PROMPT_INPUT, "renamed.txt");
    keyEv(std_ui.KEY_ENTER, 0, now + 70);
    ck("F2 local rename", file_mod.exists("loc_ops/renamed.txt") and !file_mod.exists("loc_ops/ren.txt"));
    // F8 delete destructive modal count/warning/attention.
    keyEv(std_ui.KEY_HOME, 0, now + 80);
    keyEv(std_ui.KEY_DOWN, 0, now + 90);
    keyEv(std_ui_keys.KEY_INSERT, 0, now + 100);
    keyEv(std_ui.KEY_DOWN, 0, now + 110);
    keyEv(std_ui_keys.KEY_INSERT, 0, now + 120);
    keyEv(std_ui_keys.KEY_F8, 0, now + 130);
    ck("F8 destructive modal count/names/warning", g_state.modal == ui.MODAL_CONFIRM and screenHas("Delete 2 item(s)") and screenHas("copy.txt") and screenHas("renamed.txt") and screenHas("irreversible"));
    ck("F8 warning uses attention token", g_state.ui.attention_on and g_state.ui.attention_id == ui.W_CONFIRM_MSG);
    keyEv(std_ui.KEY_TAB, 0, now + 140);
    keyEv(std_ui.KEY_ENTER, 0, now + 150);
    ck("F8 local delete removes marked", !file_mod.exists("loc_ops/copy.txt") and !file_mod.exists("loc_ops/renamed.txt") and file_mod.exists("loc_ops/newdir"));
    // F9 invalid URL validation keeps modal and shows inline attention.
    keyEv(std_ui_keys.KEY_F9, 0, now + 160);
    ui.setEditText(&g_state, ui.W_CONN_URL, "ftp://bad");
    keyEv(std_ui.KEY_ENTER, 0, now + 170);
    ck("F9 validates http/https", g_state.modal == ui.MODAL_CONNECT and screenHas("URL must start http:// or https://"));
    keyEv(std_ui.KEY_ESC, 0, now + 180);
    ck("F9 invalid Esc closes", g_state.modal == ui.MODAL_NONE);
    // Enter on a local directory enters it.
    keyEv(std_ui.KEY_HOME, 0, now + 190);
    keyEv(std_ui.KEY_DOWN, 0, now + 200);
    keyEv(std_ui.KEY_ENTER, 0, now + 210);
    ck("Enter local dir changes local root", contains(g_state.local_root[0..@intCast(usize, g_state.local_root_len)], "newdir") and screenHas("Empty local directory. F5 copy."));
}

fn testRemoteOps() void {
    resetFix();
    const root_resp = fixture("cmd_list_root.http");
    const hello = fixture("get_hello_world.http");
    const del_resp = fixture("delete_nocontent.http");
    const sub_resp = fixture("cmd_list_sub.http");
    const mk_resp = fixture("mkcol_created.http");
    const mv_resp = fixture("move_created.http");
    mkdirP("loc_ro");
    removeFile("loc_ro/NOTES.TXT");
    mkdirP("loc_other");
    writeFile("loc_other/other.txt", "other");
    g_ex[0] = mock_http.Exchange{ .request = "", .response = root_resp };
    g_ex[1] = mock_http.Exchange{ .request = "", .response = hello };
    g_ex[2] = mock_http.Exchange{ .request = "", .response = hello };
    g_ex[3] = mock_http.Exchange{ .request = "", .response = del_resp };
    g_ex[4] = mock_http.Exchange{ .request = "", .response = sub_resp };
    g_ex[5] = mock_http.Exchange{ .request = "", .response = mk_resp };
    g_ex[6] = mock_http.Exchange{ .request = "", .response = mv_resp };
    g_ex[7] = mock_http.Exchange{ .request = "", .response = del_resp };
    mockSetup(8);
    initApp("loc_ro", "cmd_ro.cred");
    var now: u32 = 12000;
    now = connect(URL_DAV, USER, PASS, false, now) + 100;
    keyEv(std_ui.KEY_HOME, 0, now);
    keyEv(std_ui.KEY_DOWN, 0, now + 10);
    // F5 copy remote -> local.
    keyEv(std_ui_keys.KEY_F5, 0, now + 20);
    tickEv(now + 30);
    ck("F5 remote copy GET", mock_http.openCount(&g_mock) >= 2 and contains(mock_http.requestAt(&g_mock, 1), "GET /dav/notes.txt HTTP/1.1\r\n"));
    ck("F5 remote copy writes local", file_mod.exists("loc_ro/NOTES.TXT") and ui.paneFind(&g_state.right, "notes.txt") != null);
    // F6 move remote -> local hits local conflict; overwrite then DELETE remote source.
    keyEv(std_ui_keys.KEY_F6, 0, now + 40);
    tickEv(now + 50);
    ck("F6 move remote conflict modal", g_state.modal == ui.MODAL_CONFLICT);
    charEv('o', now + 60);
    tickEv(now + 70);
    ck("F6 move remote GET+DELETE", mock_http.openCount(&g_mock) >= 4 and contains(mock_http.requestAt(&g_mock, 2), "GET /dav/notes.txt HTTP/1.1\r\n") and contains(mock_http.requestAt(&g_mock, 3), "DELETE /dav/notes.txt HTTP/1.1\r\n"));
    ck("F6 remote move removes remote pane entry", ui.paneFind(&g_state.right, "notes.txt") == null);
    // Ctrl+R remote root -> docs/.
    keyEv(0x52, std_ui.MOD_CTRL, now + 80);
    ck("Ctrl+R remote root prompt", g_state.modal == ui.MODAL_PROMPT and screenHas("Remote root path"));
    ui.setEditText(&g_state, ui.W_PROMPT_INPUT, "docs");
    keyEv(std_ui.KEY_ENTER, 0, now + 90);
    ck("Ctrl+R lists docs", mock_http.openCount(&g_mock) >= 5 and contains(mock_http.requestAt(&g_mock, 4), "PROPFIND /dav/docs/ HTTP/1.1\r\n") and screenHas("readme.txt"));
    // F7 mkdir remote.
    keyEv(std_ui_keys.KEY_F7, 0, now + 100);
    now = textEv("newfold", now + 110);
    keyEv(std_ui.KEY_ENTER, 0, now + 10);
    ck("F7 remote MKCOL", mock_http.openCount(&g_mock) >= 6 and contains(mock_http.requestAt(&g_mock, 5), "MKCOL /dav/docs/newfold HTTP/1.1\r\n") and screenHas("newfold"));
    // F2 rename remote readme.txt -> renamed.txt.
    keyEv(std_ui.KEY_HOME, 0, now + 20);
    keyEv(std_ui.KEY_DOWN, 0, now + 30);
    keyEv(std_ui_keys.KEY_F2, 0, now + 40);
    ui.setEditText(&g_state, ui.W_PROMPT_INPUT, "renamed.txt");
    keyEv(std_ui.KEY_ENTER, 0, now + 50);
    ck("F2 remote MOVE", mock_http.openCount(&g_mock) >= 7 and contains(mock_http.requestAt(&g_mock, 6), "MOVE /dav/docs/readme.txt HTTP/1.1\r\n") and ui.paneFind(&g_state.right, "renamed.txt") != null);
    // F8 delete remote renamed.
    if (ui.paneFind(&g_state.right, "renamed.txt")) |ridx| {
        g_state.right.table.selected = ridx;
    }
    keyEv(std_ui_keys.KEY_F8, 0, now + 60);
    ck("F8 remote destructive modal", g_state.modal == ui.MODAL_CONFIRM and screenHas("Delete 1 item(s)"));
    charEv('y', now + 70);
    ck("F8 remote DELETE", mock_http.openCount(&g_mock) >= 8 and contains(mock_http.requestAt(&g_mock, 7), "DELETE /dav/docs/renamed.txt HTTP/1.1\r\n") and ui.paneFind(&g_state.right, "renamed.txt") == null);
    // Ctrl+L change local root.
    keyEv(0x4C, std_ui.MOD_CTRL, now + 80);
    ui.setEditText(&g_state, ui.W_PROMPT_INPUT, "loc_other");
    keyEv(std_ui.KEY_ENTER, 0, now + 90);
    ck("Ctrl+L changes local root", screenHas("other.txt") and g_state.modal == ui.MODAL_NONE);
}

fn testConflictSkip() void {
    resetFix();
    const root_resp = fixture("cmd_list_root.http");
    mkdirP("loc_skip");
    writeFile("loc_skip/notes.txt", "skipme");
    g_ex[0] = mock_http.Exchange{ .request = "", .response = root_resp };
    mockSetup(1);
    initApp("loc_skip", "cmd_skip.cred");
    var now: u32 = 13000;
    now = connect(URL_DAV, USER, PASS, false, now) + 100;
    keyEv(std_ui.KEY_TAB, 0, now);
    keyEv(std_ui.KEY_HOME, 0, now + 10);
    keyEv(std_ui.KEY_DOWN, 0, now + 20);
    keyEv(std_ui_keys.KEY_F5, 0, now + 30);
    tickEv(now + 40);
    ck("skip conflict modal open", g_state.modal == ui.MODAL_CONFLICT);
    charEv('s', now + 50);
    ck("skip conflict closes without PUT", g_state.modal == ui.MODAL_NONE and mock_http.openCount(&g_mock) == 1);
    ck("skip transfer done detail skipped", queue.countState(&g_state.queue, queue.STATE_DONE) == 1 and eq(queue.detailText(&g_state.queue.items[0]), "skipped"));
    ck("skip keeps local source", file_mod.exists("loc_skip/notes.txt"));
}

fn buildBigResponse() void {
    const hdr: []const u8 = "HTTP/1.1 200 OK\r\nContent-Length: 70000\r\n\r\n";
    var p: usize = 0;
    var i: usize = 0;
    while (i < hdr.len) : (i += 1) {
        g_big_resp[p] = hdr[i];
        p += 1;
    }
    i = 0;
    while (i < 70000) : (i += 1) {
        g_big_resp[p] = 'A';
        p += 1;
    }
    g_big_resp_len = p;
}

fn fakeClockFn(ctx: *void) u32 {
    _ = ctx;
    return g_fake_now;
}

fn cancelHookFn(ctx: *void) void {
    _ = ctx;
    g_hook_calls += 1;
    if (g_hook_calls == 1) {
        _ = queue.cancelActive(&g_state.queue, g_fake_now);
    }
}

fn timeoutHookFn(ctx: *void) void {
    _ = ctx;
    g_hook_calls += 1;
    if (g_hook_calls == 1) {
        g_fake_now += 130000;
    }
}

fn testActiveCancelTimeoutRate() void {
    buildBigResponse();
    resetFix();
    const root_resp = fixture("cmd_list_root.http");
    mkdirP("loc_cancel");
    removeFile("loc_cancel/NOTES.TXT");
    g_ex[0] = mock_http.Exchange{ .request = "", .response = root_resp };
    g_ex[1] = mock_http.Exchange{ .request = "", .response = g_big_resp[0..g_big_resp_len] };
    mockSetup(2);
    initApp("loc_cancel", "cmd_cancel.cred");
    var now: u32 = 14000;
    now = connect(URL_DAV, USER, PASS, false, now) + 100;
    keyEv(std_ui.KEY_HOME, 0, now);
    keyEv(std_ui.KEY_DOWN, 0, now + 10);
    keyEv(std_ui_keys.KEY_F5, 0, now + 20);
    g_hook_calls = 0;
    g_fake_now = 1000;
    g_state.clock_ctx = @ptrCast(*void, &g_fake_now);
    g_state.clock_fn = fakeClockFn;
    g_state.progress_ctx = @ptrCast(*void, &g_backend_byte);
    g_state.progress_hook = cancelHookFn;
    tickEv(now + 30);
    ck("active cancel invoked through ResponseSink callback", g_hook_calls >= 1);
    ck("active cancel marks done cancelled", queue.countState(&g_state.queue, queue.STATE_DONE) == 1 and eq(queue.detailText(&g_state.queue.items[0]), "cancelled") and queue.countState(&g_state.queue, queue.STATE_ACTIVE) == 0);
    ck("active cancel removes partial local file", !file_mod.exists("loc_cancel/NOTES.TXT"));
    ck("active cancel progress advanced before cancel", g_state.queue.items[0].done > 0);
    // Idle timeout 120 s (clock advanced after first 32 KB sink flush).
    mkdirP("loc_timeout");
    removeFile("loc_timeout/NOTES.TXT");
    resetFix();
    const root2 = fixture("cmd_list_root.http");
    g_ex[0] = mock_http.Exchange{ .request = "", .response = root2 };
    g_ex[1] = mock_http.Exchange{ .request = "", .response = g_big_resp[0..g_big_resp_len] };
    mockSetup(2);
    initApp("loc_timeout", "cmd_timeout.cred");
    now = connect(URL_DAV, USER, PASS, false, 15000) + 100;
    keyEv(std_ui.KEY_HOME, 0, now);
    keyEv(std_ui.KEY_DOWN, 0, now + 10);
    keyEv(std_ui_keys.KEY_F5, 0, now + 20);
    g_hook_calls = 0;
    g_fake_now = 1000;
    g_state.clock_ctx = @ptrCast(*void, &g_fake_now);
    g_state.clock_fn = fakeClockFn;
    g_state.progress_ctx = @ptrCast(*void, &g_backend_byte);
    g_state.progress_hook = timeoutHookFn;
    tickEv(now + 30);
    ck("idle timeout fails HttpFailed", queue.countState(&g_state.queue, queue.STATE_FAILED) == 1 and eq(queue.reasonText(&g_state.queue.items[0]), "HttpFailed") and eq(queue.detailText(&g_state.queue.items[0]), "timeout"));
    ck("idle timeout removes partial local file", !file_mod.exists("loc_timeout/NOTES.TXT"));
    // Rolling 5 s throughput window.
    var q: queue.Queue = undefined;
    queue.init(&q);
    queue.recordBytes(&q, 1000, 0);
    queue.recordBytes(&q, 3000, 2048);
    queue.recordBytes(&q, 5000, 2048);
    ck("throughput 5s window", queue.rateBps(&q, 5000) == 1024);
    ck("throughput rolling window", queue.rateBps(&q, 6500) == 1024);
    ck("throughput window expires", queue.rateBps(&q, 12000) == 0);
    ck("idle timeout constant 120s", queue.IDLE_TIMEOUT_MS == 120000);
    // Queue display ordering: active, queued, failed, done.
    var qo: queue.Queue = undefined;
    queue.init(&qo);
    _ = queue.add(&qo, queue.DIR_UP, queue.OP_COPY, 1, "s", "d", "a", "a", 1, 0);
    _ = queue.add(&qo, queue.DIR_UP, queue.OP_COPY, 1, "s", "d", "b", "b", 1, 0);
    _ = queue.add(&qo, queue.DIR_UP, queue.OP_COPY, 1, "s", "d", "c", "c", 1, 0);
    _ = queue.add(&qo, queue.DIR_UP, queue.OP_COPY, 1, "s", "d", "d", "d", 1, 0);
    qo.items[0].state = queue.STATE_DONE;
    qo.items[1].state = queue.STATE_FAILED;
    qo.items[2].state = queue.STATE_QUEUED;
    qo.items[3].state = queue.STATE_ACTIVE;
    const o0 = queue.displaySlot(&qo, 0);
    const o1 = queue.displaySlot(&qo, 1);
    const o2 = queue.displaySlot(&qo, 2);
    const o3 = queue.displaySlot(&qo, 3);
    ck("queue order active/queued/failed/done", o0 == 3 and o1 == 2 and o2 == 1 and o3 == 0);
    ck("queue visible rows constant 5", queue.QUEUE_VISIBLE_ROWS == 5);
    ck("queue memory <=64KB", @sizeOf(queue.Queue) <= 65536);
}

fn makeNumberedFiles(dir: []const u8, count: usize) void {
    mkdirP(dir);
    var i: usize = 0;
    while (i < count) : (i += 1) {
        var name: [16]u8 = undefined;
        name[0] = 'f';
        name[1] = @intCast(u8, 48 + ((i / 1000) % 10));
        name[2] = @intCast(u8, 48 + ((i / 100) % 10));
        name[3] = @intCast(u8, 48 + ((i / 10) % 10));
        name[4] = @intCast(u8, 48 + (i % 10));
        name[5] = '.';
        name[6] = 't';
        name[7] = 'x';
        name[8] = 't';
        var pbuf: [512]u8 = undefined;
        const p = joinPath(dir, name[0..9], pbuf[0..]) orelse continue;
        writeFile(p, "x");
    }
}

fn testHrefAliasAndLongNames() void {
    resetFix();
    const alias = fixture("cmd_list_alias.http");
    const sub = fixture("cmd_list_alias_sub.http");
    const hello = fixture("get_hello_world.http");
    const put_resp = fixture("put_created.http");
    mkdirP("loc_alias");
    writeFile("loc_alias/real file.txt", "newdata");
    removeFile("loc_alias/FRIENDLY.TXT");
    removeFile("loc_alias/A-VERY-L.TXT");
    g_ex[0] = mock_http.Exchange{ .request = "", .response = alias };
    g_ex[1] = mock_http.Exchange{ .request = "", .response = sub };
    g_ex[2] = mock_http.Exchange{ .request = "", .response = alias };
    g_ex[3] = mock_http.Exchange{ .request = "", .response = hello };
    g_ex[4] = mock_http.Exchange{ .request = "", .response = put_resp };
    mockSetup(5);
    initApp("loc_alias", "cmd_alias.cred");
    var now: u32 = 16000;
    now = connect(URL_DAV, USER, PASS, false, now) + 100;
    ck("href alias: self filtered by href even with alias displayname", ui.paneFind(&g_state.right, "Not The Root") == null and g_state.right.count == 4);
    const fidx: usize = @intCast(usize, ui.paneFind(&g_state.right, "Friendly.txt") orelse 999);
    ck("href alias: display name separate, href stored decoded", fidx < 4 and eq(ui.paneHref(&g_state.right, fidx), "real file.txt") and eq(ui.paneLocalName(&g_state.right, fidx), "FRIENDLY.TXT"));
    const didx: usize = @intCast(usize, ui.paneFind(&g_state.right, "Documents") orelse 999);
    ck("href alias: dir href differs from display", didx < 4 and eq(ui.paneHref(&g_state.right, didx), "dir one"));
    const lidx: usize = @intCast(usize, ui.paneFindHref(&g_state.right, "longreal.txt") orelse 999);
    ck("href alias: long display stored beyond 40 bytes", lidx < 4 and ui.paneName(&g_state.right, lidx).len > 40);
    ck("href alias: long local 8.3 name separate", lidx < 4 and eq(ui.paneHref(&g_state.right, lidx), "longreal.txt") and eq(ui.paneLocalName(&g_state.right, lidx), "A-VERY-L.TXT"));
    keyEv(std_ui.KEY_HOME, 0, now);
    keyEv(std_ui.KEY_DOWN, 0, now + 10);
    keyEv(std_ui.KEY_DOWN, 0, now + 20);
    keyEv(std_ui.KEY_ENTER, 0, now + 30);
    ck("href alias: Enter dir requests encoded href path", mock_http.openCount(&g_mock) == 2 and contains(mock_http.requestAt(&g_mock, 1), "PROPFIND /dav/dir%20one/ HTTP/1.1\r\n"));
    ck("href alias: sub self filtered by href", ui.paneFind(&g_state.right, "Alias Self") == null);
    const ridx: usize = @intCast(usize, ui.paneFind(&g_state.right, "Readme Alias") orelse 999);
    ck("href alias: nested href stored relative to base", ridx < 4 and eq(ui.paneHref(&g_state.right, ridx), "dir one/read me.txt"));
    keyEv(std_ui.KEY_HOME, 0, now + 40);
    keyEv(std_ui.KEY_ENTER, 0, now + 50);
    ck("href alias: parent lists root again", mock_http.openCount(&g_mock) == 3);
    keyEv(std_ui.KEY_HOME, 0, now + 60);
    keyEv(std_ui.KEY_DOWN, 0, now + 70);
    keyEv(std_ui.KEY_ENTER, 0, now + 80);
    tickEv(now + 90);
    ck("href alias: GET uses href path", mock_http.openCount(&g_mock) == 4 and contains(mock_http.requestAt(&g_mock, 3), "GET /dav/real%20file.txt HTTP/1.1\r\n"));
    ck("href alias: local name used from display", file_mod.exists("loc_alias/FRIENDLY.TXT"));
    keyEv(std_ui.KEY_END, 0, now + 100);
    keyEv(std_ui_keys.KEY_F5, 0, now + 110);
    tickEv(now + 120);
    ck("href alias: upload conflict matches href basename", g_state.modal == ui.MODAL_CONFLICT);
    charEv('o', now + 130);
    tickEv(now + 140);
    ck("href alias: overwrite PUT uses encoded href", mock_http.openCount(&g_mock) == 5 and contains(mock_http.requestAt(&g_mock, 4), "PUT /dav/real%20file.txt HTTP/1.1\r\n"));
}

fn testRemoteMultiDelete() void {
    resetFix();
    const multi = fixture("cmd_list_multi.http");
    const del = fixture("delete_nocontent.http");
    mkdirP("loc_md");
    g_ex[0] = mock_http.Exchange{ .request = "", .response = multi };
    g_ex[1] = mock_http.Exchange{ .request = "", .response = del };
    g_ex[2] = mock_http.Exchange{ .request = "", .response = del };
    g_ex[3] = mock_http.Exchange{ .request = "", .response = del };
    mockSetup(4);
    initApp("loc_md", "cmd_md.cred");
    var now: u32 = 17000;
    now = connect(URL_DAV, USER, PASS, false, now) + 100;
    keyEv(0x41, std_ui.MOD_CTRL, now);
    ck("multi delete: 3 marked remote entries", ui.paneCountMarked(&g_state.right) == 3);
    keyEv(std_ui_keys.KEY_F8, 0, now + 10);
    ck("multi delete: confirm count 3", g_state.modal == ui.MODAL_CONFIRM and screenHas("Delete 3 item(s)"));
    charEv('y', now + 20);
    ck("multi delete: requests all 3 targets", mock_http.openCount(&g_mock) == 4 and contains(mock_http.requestAt(&g_mock, 1), "DELETE /dav/one.txt HTTP/1.1\r\n") and contains(mock_http.requestAt(&g_mock, 2), "DELETE /dav/two.txt HTTP/1.1\r\n") and contains(mock_http.requestAt(&g_mock, 3), "DELETE /dav/three.txt HTTP/1.1\r\n"));
    ck("multi delete: all removed from remote pane", ui.paneFind(&g_state.right, "one.txt") == null and ui.paneFind(&g_state.right, "two.txt") == null and ui.paneFind(&g_state.right, "three.txt") == null and g_state.right.count == 1);
}

fn testLocalRename83() void {
    resetFix();
    const doc = fixture("cmd_list_document.http");
    const hello = fixture("get_hello_world.http");
    mkdirP("loc_rn");
    writeFile("loc_rn/DOCUMENT.TXT", "old");
    removeFile("loc_rn/DOCUME~1.TXT");
    g_ex[0] = mock_http.Exchange{ .request = "", .response = doc };
    g_ex[1] = mock_http.Exchange{ .request = "", .response = hello };
    mockSetup(2);
    initApp("loc_rn", "cmd_rn.cred");
    var now: u32 = 18000;
    now = connect(URL_DAV, USER, PASS, false, now) + 100;
    keyEv(std_ui.KEY_HOME, 0, now);
    keyEv(std_ui.KEY_DOWN, 0, now + 10);
    keyEv(std_ui_keys.KEY_F5, 0, now + 20);
    tickEv(now + 30);
    ck("local rename 83: conflict modal", g_state.modal == ui.MODAL_CONFLICT);
    charEv('r', now + 40);
    tickEv(now + 50);
    ck("local rename 83: truncated ~1 candidate <=12", file_mod.exists("loc_rn/DOCUME~1.TXT") and g_state.queue.items[0].dst_name_len <= 12);
    var ebuf: [1]u8 = undefined;
    const got = file_mod.readAll(&g_arena, "loc_rn/DOCUMENT.TXT") catch ebuf[0..0];
    ck("local rename 83: original preserved", eq(got, "old"));
}

fn testVisibleRows30() void {
    makeNumberedFiles("loc_many", 35);
    mockSetup(0);
    initApp("loc_many", "cmd_many.cred");
    ck("visible rows derived 30", ui.paneVisibleRows(&g_state) == 30);
    keyEv(std_ui.KEY_HOME, 0, 100);
    keyEv(std_ui.KEY_DOWN, 0, 110);
    keyEv(std_ui_keys.KEY_PGDN, 0, 120);
    ck("visible rows: PgDn moves 30 rows", g_state.left.table.selected == 31 and g_state.left.table.top_row == 2);
    keyEv(std_ui_keys.KEY_PGUP, 0, 130);
    ck("visible rows: PgUp moves 30 rows", g_state.left.table.selected == 1 and g_state.left.table.top_row == 1);
    keyEv(std_ui.KEY_HOME, 0, 140);
    keyEv(std_ui.KEY_END, 0, 150);
    keyEv(0x41, std_ui.MOD_CTRL, 160);
    ck("visible rows: Ctrl+A marks 30 visible rows", ui.paneCountMarked(&g_state.left) == 30);
}

fn testLocalCapTruncation() void {
    makeNumberedFiles("loc_cap", 1010);
    mockSetup(0);
    initApp("loc_cap", "cmd_cap.cred");
    ck("local cap: count capped at 1008", g_state.left.count == 1008);
    ck("local cap: truncation notice set", screenHas("Listing truncated at 1008 entries."));
    ck("local cap: arena growth contained", g_arena.used <= 4096);
}

fn testEnterCurrentWithMarks() void {
    resetFix();
    const multi = fixture("cmd_list_multi.http");
    const hello = fixture("get_hello_world.http");
    mkdirP("loc_single");
    removeFile("loc_single/ONE.TXT");
    removeFile("loc_single/TWO.TXT");
    removeFile("loc_single/THREE.TXT");
    g_ex[0] = mock_http.Exchange{ .request = "", .response = multi };
    g_ex[1] = mock_http.Exchange{ .request = "", .response = hello };
    mockSetup(2);
    initApp("loc_single", "cmd_single.cred");
    var now: u32 = 19000;
    now = connect(URL_DAV, USER, PASS, false, now) + 100;
    keyEv(std_ui.KEY_HOME, 0, now);
    keyEv(std_ui.KEY_DOWN, 0, now + 10);
    keyEv(std_ui_keys.KEY_INSERT, 0, now + 20);
    keyEv(std_ui.KEY_DOWN, 0, now + 30);
    keyEv(std_ui_keys.KEY_INSERT, 0, now + 40);
    ck("Enter single: marks present", ui.paneCountMarked(&g_state.right) == 2);
    keyEv(std_ui.KEY_HOME, 0, now + 50);
    keyEv(std_ui.KEY_DOWN, 0, now + 60);
    keyEv(std_ui.KEY_DOWN, 0, now + 70);
    keyEv(std_ui.KEY_ENTER, 0, now + 80);
    ck("Enter single: only current file queued despite marks", g_state.queue.count == 1);
    tickEv(now + 90);
    ck("Enter single: GET current row only", mock_http.openCount(&g_mock) == 2 and contains(mock_http.requestAt(&g_mock, 1), "GET /dav/two.txt HTTP/1.1\r\n"));
    ck("Enter single: current downloaded not marked", file_mod.exists("loc_single/TWO.TXT") and !file_mod.exists("loc_single/ONE.TXT") and !file_mod.exists("loc_single/THREE.TXT"));
    ck("Enter single: marks retained", ui.paneCountMarked(&g_state.right) == 2);
}

pub fn main(argc: i32, argv: [*][*]u8) void {
    std.os.initArgs(argc, argv);
    if (std.os.argc() < 2) {
        out("usage: commander_test <fixtures_dir>\n");
        std.os.exit(2);
    }
    g_fixture_dir = std.os.argv(1);
    testBaseline();
    testEnterDirDownload();
    testConflictAndQueue();
    testErrorsRetryCancelQuit();
    testDisconnectRootsEmpty();
    testTraversalAndRemember();
    testMemoryPerf();
    testGoldenLayout();
    testFileOpsLocal();
    testRemoteOps();
    testConflictSkip();
    testActiveCancelTimeoutRate();
    testHrefAliasAndLongNames();
    testRemoteMultiDelete();
    testLocalRename83();
    testVisibleRows30();
    testLocalCapTruncation();
    testEnterCurrentWithMarks();
    if (g_fail != 0) {
        out("commander_test FAIL\n");
        std.os.exit(1);
    }
    out("commander_test ok\n");
}
