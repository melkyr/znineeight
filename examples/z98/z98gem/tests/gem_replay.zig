// gem_replay.zig — z98gem test replay harness.
//
// Owns g_test_mode, --test-events argument parsing, event replay, test emit/
// final/dump helpers, the sibling response.gmi script selection, and
// server.bin replay. Imports production transport.zig/render.zig/ui.zig and
// injects the recorded-flight session hooks plus actions into production paths.

const std = @import("std");
const os = @import("std_os.zig");
const tls = @import("std_tls.zig");
const parse = @import("std_parse.zig");
const std_ui = @import("std_ui.zig");
const ui_replay = @import("../../common/ui_replay.zig");
const transport = @import("../transport.zig");
const render = @import("../render.zig");
const ui = @import("../ui.zig");

const EVENTS_MAX: usize = 65536;
const SERVER_MAX: usize = 262144;
const RESPONSE_MAX: usize = 131072;
const SCREEN_MAX: usize = 8192;
const TEST_HOST: []const u8 = "pq.test";
const TEST_SEED: u64 = 0x5A17C0DE;
const SERVER_PATH: []const u8 = "server.bin";
const RESPONSE_PATH: []const u8 = "response.gmi";
const SCREEN_PATH: []const u8 = "screen.txt";
const TEST_NOW_PATH: []const u8 = "test_now.ini";

var g_test_mode: bool = false;
var g_server: [SERVER_MAX]u8 = undefined;
var g_server_len: usize = 0;
var g_response: [RESPONSE_MAX]u8 = undefined;
var g_response_len: usize = 0;
var g_events: [EVENTS_MAX]u8 = undefined;
var g_events_len: usize = 0;
var g_event_no: usize = 0;
var g_open_count: u32 = 0;
var g_prefetch_count: u32 = 0;

fn eq(a: []const u8, b: []const u8) bool {
    return std.str.eql(a, b);
}

fn startsWith(s: []const u8, prefix: []const u8) bool {
    return std.str.startsWith(s, prefix);
}

fn out(s: []const u8) void {
    if (s.len != 0) std.io.write(s);
}

fn outChar(c: u8) void {
    var b: [1]u8 = undefined;
    b[0] = c;
    out(b[0..]);
}

fn outU32(v: u32) void {
    std.fmt.printU32(v);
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

fn screenHas(needle: []const u8) bool {
    var buf: [SCREEN_MAX]u8 = undefined;
    const n = ui.dumpCells(buf[0..]);
    return contains(buf[0..n], needle);
}

fn loadFile(path: []const u8, outbuf: []u8) usize {
    const fd = std.io.fileOpen(path, false) orelse return 0;
    var n: usize = 0;
    while (n < outbuf.len) {
        const r = std.io.fileRead(fd, outbuf[n..]);
        if (r == 0) break;
        n += r;
    }
    std.io.fileClose(fd);
    return n;
}

fn replayHandshake(raw: []const u8) bool {
    const sess = transport.tlsSession();
    var outbuf: [tls.TLS_MAX_WIRE_RECORD + 64]u8 = undefined;
    const first = tls.tlsStep(sess, "", outbuf[0..]) catch return false;
    switch (first) {
        .send => {},
        else => return false,
    }
    var pos: usize = 0;
    var established = false;
    var guard: usize = 0;
    var total: usize = 0;
    while ((pos < raw.len or !established) and guard < 100000) {
        guard += 1;
        var input: []const u8 = "";
        if (pos < raw.len) {
            var take = raw.len - pos;
            if (take > 4096) take = 4096;
            input = raw[pos .. pos + take];
            pos += take;
        }
        const act = tls.tlsStep(sess, input, outbuf[0..]) catch return false;
        switch (act) {
            .established => established = true,
            .closed => {
                if (!established) return false;
            },
            else => {},
        }
        while (total < g_response.len) {
            const n = tls.tlsRead(sess, g_response[total..]) catch 0;
            if (n == 0) break;
            total += n;
        }
        if (established and pos >= raw.len) break;
    }
    g_response_len = total;
    return established;
}

fn responseSection(url: []const u8) []const u8 {
    const data = g_response[0..g_response_len];
    var has_sections = false;
    var p: usize = 0;
    while (p < data.len) {
        const s = p;
        while (p < data.len and data[p] != '\n') : (p += 1) {}
        if (p < data.len) p += 1;
        if (startsWith(data[s..p], "== ")) {
            has_sections = true;
            break;
        }
    }
    if (!has_sections) return data;

    p = 0;
    while (p < data.len) {
        const line_start = p;
        while (p < data.len and data[p] != '\n') : (p += 1) {}
        var line = data[line_start..p];
        if (p < data.len) p += 1;
        if (line.len > 0 and line[line.len - 1] == '\r') line = line[0 .. line.len - 1];
        if (!startsWith(line, "== ")) continue;
        var name = line[3..];
        var a: usize = 0;
        while (a < name.len and (name[a] == ' ' or name[a] == '\t')) : (a += 1) {}
        name = name[a..];
        var b: usize = name.len;
        while (b > 0 and (name[b - 1] == ' ' or name[b - 1] == '\t')) : (b -= 1) {}
        name = name[0..b];
        const body_start = p;
        var q = p;
        while (q < data.len) {
            const l2 = q;
            while (q < data.len and data[q] != '\n') : (q += 1) {}
            if (q < data.len) q += 1;
            if (startsWith(data[l2..q], "== ")) break;
        }
        const body_end = q;
        if (eq(name, url) or eq(name, "*")) return data[body_start..body_end];
    }
    return data[0..0];
}

fn openReplay(host: []const u8, port: u16) bool {
    _ = host;
    _ = port;
    g_open_count += 1;
    if (g_test_mode) {
        out("GEM_OPEN n=");
        outU32(g_open_count);
        out(" prefetch=");
        outU32(g_prefetch_count);
        out("\n");
    }
    transport.initTls(TEST_HOST, TEST_SEED);
    if (g_server_len == 0) return false;
    if (!replayHandshake(g_server[0..g_server_len])) return false;
    transport.setConnected(true);
    return true;
}

fn closeReplay() void {}

fn requestFixtureError(data: []const u8) bool {
    if (data.len < 2) return false;
    const url = data[0 .. data.len - 2];
    const body = responseSection(url);
    const marker = "!request-error\n";
    return body.len >= marker.len and eq(body[0..marker.len], marker);
}

fn writeRequestReplay(data: []const u8) bool {
    if (g_test_mode) {
        out("GEM_REQ len=");
        outU32(@intCast(u32, data.len));
        out(" bytes=");
        var i: usize = 0;
        while (i < data.len) : (i += 1) {
            const c = data[i];
            if (c == '\r') {
                out("\\r");
            } else if (c == '\n') {
                out("\\n");
            } else if (c == '\\') {
                out("\\\\");
            } else {
                outChar(c);
            }
        }
        out("\n");
    }
    if (requestFixtureError(data)) return false;
    return true;
}

fn readResponseReplay(url: []const u8) bool {
    var data = responseSection(url);
    var force_error = false;
    const marker = "!source-error\n";
    if (data.len >= marker.len and eq(data[0..marker.len], marker)) {
        data = data[marker.len..];
        force_error = true;
    }
    return transport.readResponseFromMemory(data, force_error);
}

fn timeNowReplay() i64 {
    if (g_test_mode) {
        g_prefetch_count += 1;
        out("GEM_PREFETCH n=");
        outU32(g_prefetch_count);
        out(" paint=");
        outU32(@intCast(u32, ui.paintCount()));
        out(" notice=");
        out(ui.noticeText());
        out(" drawn=");
        if (screenHas("connecting")) out("1") else out("0");
        out(" help=");
        if (screenHas("F1 help")) out("1") else out("0");
        out("\n");
    }
    const base = transport.ensureLiveTime();
    var nbuf: [64]u8 = undefined;
    const n = loadFile(TEST_NOW_PATH, nbuf[0..]);
    var lo: usize = 0;
    var hi = n;
    while (lo < hi and (nbuf[lo] == ' ' or nbuf[lo] == '\t' or nbuf[lo] == '\r' or nbuf[lo] == '\n')) : (lo += 1) {}
    while (hi > lo and (nbuf[hi - 1] == ' ' or nbuf[hi - 1] == '\t' or nbuf[hi - 1] == '\r' or nbuf[hi - 1] == '\n')) : (hi -= 1) {}
    if (hi > lo) {
        if (parse.parseInt64(nbuf[lo..hi])) |v| return v;
    }
    return base;
}

fn emitHop() void {
    if (!g_test_mode) return;
    out("GEM_HOP code=");
    outU32(transport.g_code);
    out(" meta=");
    out(transport.g_http.mime[0..transport.g_http.mime_len]);
    out(" url=");
    out(ui.currentUrl());
    out("\n");
}

fn emitLines() void {
    if (!g_test_mode) return;
    var i: usize = 0;
    while (i < render.g_line_count) : (i += 1) {
        const ln = &render.g_lines[i];
        out("GEM_LINE ");
        outU32(@intCast(u32, i));
        out(" ");
        out(render.kindName(ln.kind));
        out(" ");
        const off: usize = @intCast(usize, ln.off);
        const len: usize = @intCast(usize, ln.len);
        out(render.g_render[off .. off + len]);
        out("\n");
    }
}

fn emitDocState() void {
    const dp = ui.docPos();
    out(" sel=");
    outU32(dp.sel);
    out(" top=");
    outU32(dp.top);
}

fn emitStep(n: usize) void {
    if (!g_test_mode) return;
    out("GEM_STEP n=");
    outU32(@intCast(u32, n));
    out(" code=");
    outU32(transport.g_code);
    out(" url=");
    out(ui.currentUrl());
    out(" pin=");
    out(transport.pinName());
    out(" links=");
    outU32(@intCast(u32, render.g_link_count));
    out(" hist=");
    outU32(@intCast(u32, ui.historyCount()));
    out("/");
    outU32(@intCast(u32, ui.historyIndex()));
    out(" bookmarks=");
    outU32(@intCast(u32, ui.bookmarkCount()));
    out(" saved=");
    outU32(@intCast(u32, transport.g_saved));
    out(" modal=");
    out(ui.modalName());
    out(" error=");
    out(transport.g_error);
    out(" hops=");
    outU32(transport.g_hops);
    out(" truncated=");
    if (transport.g_truncated) out("1") else out("0");
    out(" theme=");
    out(ui.currentThemeName());
    emitDocState();
    out(" notice=");
    out(ui.noticeText());
    out(" title=");
    out(ui.titleText());
    out("\n");
}

fn emitFinal() void {
    emitStep(g_event_no);
    out("GEM code=");
    outU32(transport.g_code);
    out("\nGEM mime=");
    out(transport.g_http.mime[0..transport.g_http.mime_len]);
    out("\nGEM bytes=");
    outU32(@intCast(u32, transport.g_body_len));
    out("\nGEM pin=");
    out(transport.pinName());
    out("\nGEM links=");
    outU32(@intCast(u32, render.g_link_count));
    out("\nGEM lines=");
    outU32(@intCast(u32, render.g_line_count));
    out("\nGEM modal=");
    out(ui.modalName());
    out("\nGEM url=");
    out(ui.currentUrl());
    out("\nGEM history=");
    outU32(@intCast(u32, ui.historyCount()));
    out("/");
    outU32(@intCast(u32, ui.historyIndex()));
    out("\nGEM bookmarks=");
    outU32(@intCast(u32, ui.bookmarkCount()));
    out("\nGEM saved=");
    outU32(@intCast(u32, transport.g_saved));
    out("\nGEM known=");
    outU32(@intCast(u32, transport.knownCount()));
    out("\nGEM hops=");
    outU32(transport.g_hops);
    out("\nGEM error=");
    out(transport.g_error);
    out("\nGEM truncated=");
    if (transport.g_truncated) out("1") else out("0");
    out("\nGEM expired=");
    if (transport.g_expired) out("continued") else out("none");
    out("\nGEM title=");
    out(ui.titleText());
    out("\nGEM notice=");
    out(ui.noticeText());
    out("\nGEM theme=");
    out(ui.currentThemeName());
    out("\nGEM fetch=");
    outU32(@intCast(u32, transport.g_fetch_count));
    out("\nGEM modal_host=");
    out(ui.modalHostText());
    out("\nGEM modal_fp=");
    out(ui.modalFpText());
    out("\nGEM modal_dates=");
    out(ui.modalDatesText());
    out("\nGEM status=");
    out(ui.statusText());
    out("\nGEM focus=");
    outU32(@intCast(u32, ui.focusId()));
    out("\nGEM opens=");
    outU32(g_open_count);
    out("\nGEM help=");
    if (ui.helpOpen()) out("open") else out("closed");
    out("\n");
}

fn dumpScreen() void {
    if (!g_test_mode) return;
    var buf: [SCREEN_MAX]u8 = undefined;
    const n = ui.dumpCells(buf[0..]);
    const fd = std.io.fileOpen(SCREEN_PATH, true) orelse return;
    std.io.fileWrite(fd, buf[0..n]);
    std.io.fileClose(fd);
}

fn replayEvents() void {
    var p: usize = 0;
    var n: usize = 0;
    while (p < g_events_len) {
        const s = p;
        while (p < g_events_len and g_events[p] != '\n') : (p += 1) {}
        var line = g_events[s..p];
        if (p < g_events_len) p += 1;
        if (line.len > 0 and line[line.len - 1] == '\r') line = line[0 .. line.len - 1];
        var q: usize = 0;
        while (q < line.len and (line[q] == ' ' or line[q] == '\t')) : (q += 1) {}
        if (q >= line.len) continue;
        if (line[q] == '#') continue;
        var ev: std_ui.UiEvent = undefined;
        if (!ui_replay.parseEvent(line, &ev)) continue;
        ui.normalizeEventCode(&ev);
        n += 1;
        g_event_no = n;
        var handled = false;
        if (ev.kind == .resize) {
            ui.fitEventGrid(&ev);
            _ = ui.handleOnly(&ev);
            ui.layoutAndDraw(ev.now_ms);
            emitStep(n);
            continue;
        }
        if (ui.globalShortcut(&ev)) {
            handled = true;
        } else {
            _ = ui.handleOnly(&ev);
        }
        if (ui.g_modal != .none and ui.modalWidgetCount() == 0) {
            ui.actions.cancel_pending();
        }
        ui.layoutAndDraw(ev.now_ms);
        emitStep(n);
        _ = handled;
    }
}

pub fn main(argc: i32, argv: [*][*]u8) void {
    g_test_mode = true;
    os.initArgs(argc, argv);
    ui.initState();
    transport.init();
    transport.hooks = .{
        .open = openReplay,
        .close = closeReplay,
        .read_response = readResponseReplay,
        .write_request = writeRequestReplay,
        .time_now = timeNowReplay,
        .on_hop = emitHop,
        .on_lines = emitLines,
    };
    ui.actions = .{
        .navigate = transport.navigate,
        .go_back = transport.goBack,
        .go_forward = transport.goForward,
        .open_link = transport.openLink,
        .save_body = transport.saveBody,
        .accept_pending = transport.acceptPending,
        .cancel_pending = transport.cancelPending,
    };

    var events_path: []const u8 = "";
    var initial_url: []const u8 = "";
    var i: usize = 1;
    while (i < os.argc()) : (i += 1) {
        const a = os.argv(i);
        if (eq(a, "--test-events")) {
            i += 1;
            if (i >= os.argc()) {
                out("z98gem: --test-events needs a path\n");
                os.exit(2);
            }
            events_path = os.argv(i);
            g_test_mode = true;
        } else if (startsWith(a, "-")) {
            out("z98gem: bad arg\n");
            os.exit(2);
        } else {
            initial_url = a;
        }
    }
    if (events_path.len == 0 and initial_url.len == 0) {
        out("usage: z98gem [--test-events <path>] <gemini-url>\n");
        os.exit(2);
    }

    g_server_len = loadFile(SERVER_PATH, g_server[0..]);
    g_response_len = loadFile(RESPONSE_PATH, g_response[0..]);
    g_events_len = loadFile(events_path, g_events[0..]);
    if (!ui.openMemory(100, 40)) {
        out("z98gem: gfx open failed\n");
        os.exit(3);
    }
    if (initial_url.len != 0) {
        transport.navigate(initial_url, true);
        ui.layoutAndDraw(0);
    }
    replayEvents();
    ui.layoutAndDraw(1000);
    emitFinal();
    dumpScreen();
    ui.closeDisplay();
    os.exit(0);
}
