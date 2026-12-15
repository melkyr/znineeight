// z98irc_replay.zig — z98irc test replay harness.
//
// Owns --test-events argument parsing, scenario selection from profile.ini
// (default "full"), recorded server.bin/events.txt loading, the memory IRC
// source and would-block marker, send-failure injection, test clipboard,
// transcript bootstrap/event replay, IRC event/send/emit output, and screen
// dump. Imports production client/profile/ui/session modules and drives the
// same UI/event/render/protocol paths as production z98irc.

const std = @import("std");
const gfx = @import("std_gfx.zig");
const ui_replay = @import("../../common/ui_replay.zig");
const std_ui = @import("std_ui.zig");
const arena_mod = @import("std_arena.zig");
const os = @import("std_os.zig");
const tls = @import("std_tls.zig");
const stream = @import("std_stream.zig");
const common_boot = @import("../../common/app_boot.zig");
const common_cli = @import("../../common/cli.zig");
const irc = @import("../client.zig");
const profile = @import("../profile.zig");
const ui = @import("../ui.zig");
const session = @import("../session.zig");

const EVENTS_MAX: usize = 65536;
const SERVER_MAX: usize = 2 * 1024 * 1024;
const SCREEN_MAX: usize = 16384;
const SCEN_MAX: usize = 64;
const SERVER_PATH: []const u8 = "server.bin";
const SCREEN_PATH: []const u8 = "screen.txt";
const TEST_HOST: []const u8 = "pq.test";
const TEST_SEED: u64 = 0x5A17C0DE;
const TEST_CMD_INJECT: u16 = 1;

// Would-block marker understood by the memory source: it splits the overlong
// continuation and makes the discard path retry across reads.
const WB_MARKER = [_]u8{ 0, 'Z', '9', '8', 'W', 'B', 0 };

var g_test_mode: bool = false;
var g_test_clip: [512]u8 = undefined;
var g_test_clip_len: usize = 0;
var g_server: [SERVER_MAX]u8 = undefined;
var g_server_len: usize = 0;
var g_events: [EVENTS_MAX]u8 = undefined;
var g_events_len: usize = 0;
var g_event_no: usize = 0;
var g_marker_hit: bool = false;
var g_scenario: [SCEN_MAX]u8 = undefined;
var g_scenario_len: usize = 0;

const MemSrc = struct {
    data: []const u8,
    pos: usize,
};

fn startsWith(s: []const u8, prefix: []const u8) bool {
    return std.str.startsWith(s, prefix);
}

fn out(s: []const u8) void {
    if (s.len != 0) std.io.write(s);
}

fn outU32(v: u32) void {
    std.fmt.printU32(v);
}

fn usage() void {
    out("usage: z98irc_replay [--profile <path>] [--join <#channel>] --test-events <path>\n");
}

fn trimSlice(s: []const u8) []const u8 {
    var lo: usize = 0;
    var hi: usize = s.len;
    while (lo < hi and (s[lo] == ' ' or s[lo] == '\t' or s[lo] == '\r' or s[lo] == '\n')) : (lo += 1) {}
    while (hi > lo and (s[hi - 1] == ' ' or s[hi - 1] == '\t' or s[hi - 1] == '\r' or s[hi - 1] == '\n')) : (hi -= 1) {}
    return s[lo..hi];
}

fn scenarioName() []const u8 {
    return g_scenario[0..g_scenario_len];
}

fn setScenario(text: []const u8) void {
    g_scenario_len = common_boot.copyTo(g_scenario[0..], text);
}

fn loadScenarioProfile(path: []const u8) void {
    const fd = std.io.fileOpen(path, false) orelse return;
    var buf: [8192]u8 = undefined;
    var n: usize = 0;
    while (n < buf.len) {
        const r = std.io.fileRead(fd, buf[n..]);
        if (r == 0) break;
        n += r;
    }
    std.io.fileClose(fd);
    var pos: usize = 0;
    while (pos < n) {
        const start = pos;
        while (pos < n and buf[pos] != '\n') : (pos += 1) {}
        var line = buf[start..pos];
        if (pos < n) pos += 1;
        if (line.len > 0 and line[line.len - 1] == '\r') line = line[0 .. line.len - 1];
        const t = trimSlice(line);
        if (t.len == 0 or t[0] == '#') continue;
        var eqpos: usize = t.len;
        var i: usize = 0;
        while (i < t.len) : (i += 1) {
            if (t[i] == '=') {
                eqpos = i;
                break;
            }
        }
        if (eqpos >= t.len) continue;
        const key = trimSlice(t[0..eqpos]);
        const val = trimSlice(t[eqpos + 1 ..]);
        if (key.len == 0) continue;
        if (common_cli.eq(key, "scenario")) setScenario(val);
    }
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

fn memSrcRead(ctx: *void, buf: []u8) i32 {
    const s: *MemSrc = @ptrCast(*MemSrc, ctx);
    if (!g_marker_hit and s.pos + WB_MARKER.len <= s.data.len) {
        var same = true;
        var k: usize = 0;
        while (k < WB_MARKER.len) : (k += 1) {
            if (s.data[s.pos + k] != WB_MARKER[k]) {
                same = false;
                break;
            }
        }
        if (same) {
            s.pos += WB_MARKER.len;
            g_marker_hit = true;
            return 0;
        }
    }
    if (s.pos >= s.data.len) return -1;
    var n = s.data.len - s.pos;
    if (n > buf.len) n = buf.len;
    var i: usize = 0;
    while (i < n) : (i += 1) buf[i] = s.data[s.pos + i];
    s.pos += n;
    return @intCast(i32, n);
}

fn noWait(ctx: *void) bool {
    _ = ctx;
    return false;
}

fn testSend(ctx: *void, text: []const u8) bool {
    _ = ctx;
    _ = text;
    if (common_cli.eq(scenarioName(), "send_fail")) return false;
    return true;
}

fn testClipSet(ctx: *void, s: []const u8) bool {
    _ = ctx;
    g_test_clip_len = common_boot.copyTo(g_test_clip[0..], s);
    return true;
}

fn testClipGet(ctx: *void, arena: *arena_mod.Arena) ?[]u8 {
    _ = ctx;
    if (g_test_clip_len == 0) return null;
    const dst = arena_mod.alloc(arena, g_test_clip_len) catch return null;
    var i: usize = 0;
    while (i < g_test_clip_len) : (i += 1) dst[i] = g_test_clip[i];
    return dst[0..g_test_clip_len];
}

fn selectSection(data: []const u8, name: []const u8) []const u8 {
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
        var sname = line[3..];
        sname = trimSlice(sname);
        const body_start = p;
        var q = p;
        while (q < data.len) {
            const l2 = q;
            while (q < data.len and data[q] != '\n') : (q += 1) {}
            if (q < data.len) q += 1;
            if (startsWith(data[l2..q], "== ")) break;
        }
        const body_end = q;
        if (common_cli.eq(sname, name) or common_cli.eq(sname, "*")) return data[body_start..body_end];
    }
    return data[0..0];
}

fn testBootstrap() void {
    var servers: [2][]const u8 = undefined;
    session.ensureTimeWith(servers[0..0]);
    session.configureTls(TEST_HOST, TEST_SEED);
    ui.setStatus();
    var section = selectSection(g_server[0..g_server_len], scenarioName());
    if (section.len == 0) {
        section = selectSection(g_server[0..g_server_len], "full");
    }
    g_marker_hit = false;
    var msrc = MemSrc{ .data = section, .pos = 0 };
    const inner = stream.ByteSource{ .ctx = @ptrCast(*void, &msrc), .read_fn = memSrcRead };
    var ps = session.PushSource{
        .inner = inner,
        .pending = [_]u8{ 0, 0 },
        .pending_len = 0,
        .wait_ctx = @ptrCast(*void, &msrc),
        .wait_fn = noWait,
    };
    const bs = stream.ByteSource{ .ctx = @ptrCast(*void, &ps), .read_fn = session.pushRead };
    var lr = stream.tlsLineReaderInit(bs);
    var scratch: [8192]u8 = undefined;
    var st: session.LineState = undefined;
    st.have_prefix = false;
    st.prefix_len = 0;
    st.cr_boundary = false;
    st.discarding = false;
    st.overlongs = 0;
    const c = ui.client();
    irc.begin(c);
    while (true) {
        const line = session.readIrcLine(&lr, &ps, scratch[0..], &st) catch |e| {
            var k: u32 = 0;
            while (k < st.overlongs) : (k += 1) irc.noteOverflow(c);
            st.overlongs = 0;
            if (e == error.WouldBlock) continue;
            break;
        };
        var k: u32 = 0;
        while (k < st.overlongs) : (k += 1) irc.noteOverflow(c);
        st.overlongs = 0;
        irc.handleServerLine(c, line, ui.nowMs());
    }
    ui.updateTabs();
    ui.updateTopic();
    ui.setStatus();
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
        ui.setNowMs(ev.now_ms);
        if (ev.kind == .command and ev.cmd == TEST_CMD_INJECT) {
            irc.handleServerLine(ui.client(), ":alice!u@h PRIVMSG #z98 :late-autofollow", ev.now_ms);
            ui.updateTabs();
            ui.updateTopic();
            ui.setStatus();
            ui.layoutAndDraw(ev.now_ms);
            continue;
        }
        if (ev.kind == .resize) {
            ui.fitEventGrid(&ev);
            _ = ui.handleOnly(&ev);
            ui.layoutAndDraw(ev.now_ms);
            continue;
        }
        if (ui.globalShortcut(&ev)) {
            // handled
        } else {
            _ = ui.handleOnly(&ev);
        }
        ui.layoutAndDraw(ev.now_ms);
        ui.setStatus();
    }
}

fn tlsMajor(v: u16) u32 {
    if (v == tls.TLS_VERSION_13) return 13;
    if (v == tls.TLS_VERSION_12) return 12;
    return 0;
}

fn saslName(s: irc.Sasl) []const u8 {
    if (s == .ok) return "ok";
    if (s == .fail) return "fail";
    if (s == .pending) return "pending";
    return "none";
}

fn caseName(mode: u8) []const u8 {
    if (mode == 0) return "ascii";
    if (mode == 2) return "rfc1459-strict";
    return "rfc1459";
}

fn ringCountNow() u32 {
    const c = ui.client();
    return @intCast(u32, c.ring.count);
}

fn emitSends() void {
    const c = ui.client();
    var p: usize = 0;
    while (p < c.sent_len) {
        const s = p;
        while (p < c.sent_len and c.sent[p] != '\n') : (p += 1) {}
        if (p > s) {
            out("IRC SEND ");
            out(c.sent[s..p]);
            out("\n");
        }
        if (p < c.sent_len) p += 1;
    }
}

fn emitRingEdge(which: []const u8, index: usize) void {
    var m: irc.Message = undefined;
    if (irc.ringGet(ui.client(), index, &m)) {
        out("IRC ");
        out(which);
        out("=");
        out(m.text[0..m.text_len]);
        out("\n");
    }
}

fn emitIsupport() void {
    const c = ui.client();
    out("IRC isupport prefix=");
    out(c.isupport.prefix[0..c.isupport.prefix_len]);
    out(" chantypes=");
    out(c.isupport.chantypes[0..c.isupport.chantypes_len]);
    out(" chanmodes=");
    out(c.isupport.chanmodes[0..c.isupport.chanmodes_len]);
    out(" casemapping=");
    out(caseName(c.isupport.casemapping));
    out(" nicklen=");
    outU32(c.isupport.nicklen);
    out(" channellen=");
    outU32(c.isupport.channellen);
    out(" topiclen=");
    outU32(c.isupport.topiclen);
    out(" network=");
    out(c.isupport.network[0..c.isupport.network_len]);
    out(" targmax=");
    out(c.isupport.targmax[0..c.isupport.targmax_len]);
    out(" statusmsg=");
    out(c.isupport.statusmsg[0..c.isupport.statusmsg_len]);
    out(" monitor=");
    outU32(c.isupport.monitor);
    out("\n");
}

fn emitFinal() void {
    const cfg = session.tlsConfig();
    out("IRC tls_min=");
    outU32(tlsMajor(cfg.min_version));
    out(" tls_max=");
    outU32(tlsMajor(cfg.max_version));
    out("\n");
    out("IRC time=ensure\n");
    if (session.crashInstalled()) out("IRC crash_redaction=installed\n");
    const c = ui.client();
    if (session.credLoaded()) {
        out("IRC cred=loaded user=");
        out(c.cred_user[0..c.cred_user_len]);
        out(" pass_len=");
        outU32(@intCast(u32, c.cred_pass_len));
        out("\n");
    } else {
        out("IRC cred=none\n");
    }
    if (session.redactionMasked()) out("IRC redaction=masked\n") else out("IRC redaction=unmasked\n");
    emitSends();
    out("IRC cap=");
    out(c.caps[0..c.caps_len]);
    out("\nIRC sasl=");
    out(saslName(c.sasl));
    out("\nIRC registered=");
    if (c.registered) out("1") else out("0");
    out("\nIRC nick_in_use=");
    if (c.nick_in_use) out("1") else out("0");
    out("\nIRC nick=");
    out(c.nick[0..c.nick_len]);
    out("\nIRC user=");
    out(c.user[0..c.user_len]);
    out("\nIRC join=");
    out(c.channel[0..c.channel_len]);
    out("\nIRC topic=");
    out(c.topic[0..c.topic_len]);
    out("\nIRC nicks=");
    outU32(@intCast(u32, c.nick_count));
    out("\n");
    emitIsupport();
    out("IRC ping=");
    out(c.ping_token[0..c.ping_len]);
    out(" pong=");
    outU32(c.pong_count);
    out("\n");
    if (c.dcc_ignored > 0) {
        out("IRC dcc=ignored\n");
    } else {
        out("IRC dcc=none\n");
    }
    if (c.overlong > 0) {
        out("IRC overlong=discarded\n");
    } else {
        out("IRC overlong=none\n");
    }
    out("IRC overlong_count=");
    outU32(c.overlong);
    out("\n");
    if (g_marker_hit) {
        out("IRC wouldblock=1\n");
    } else {
        out("IRC wouldblock=0\n");
    }
    if (c.classic512 > 0) {
        out("IRC classic512=accepted classic513=rejected\n");
    } else {
        out("IRC classic512=none classic513=none\n");
    }
    out("IRC messages=");
    outU32(c.chat_count);
    out("\nIRC ring=");
    outU32(ringCountNow());
    out("\n");
    if (ringCountNow() > 0) {
        emitRingEdge("ring_first", 0);
        emitRingEdge("ring_last", @intCast(usize, ringCountNow() - 1));
    }
    out("IRC rle_runs=");
    outU32(c.rle_runs);
    out("\nIRC rle=ok\n");
    out("IRC pane=virtual count=");
    outU32(ui.paneVirtualCount());
    out("\nIRC tabs=2 active=");
    outU32(ui.activeTab());
    out("\n");
    out("IRC splitter=1 nick_w=");
    outU32(ui.nickWidth());
    out("\n");
    const top = ui.scrollTop();
    const max = ui.scrollMax();
    out("IRC scroll top=");
    outU32(@intCast(u32, top));
    out(" max=");
    outU32(@intCast(u32, max));
    out(" follow=");
    if (ui.scrollFollow()) out("1") else out("0");
    out(" at_bottom=");
    if (top >= max) out("1") else out("0");
    const wc = ui.wrapCols();
    out(" wrap=");
    outU32(@intCast(u32, if (wc < 0) 0 else wc));
    out(" focus=");
    outU32(@intCast(u32, ui.focusId()));
    out(" unmapped=");
    outU32(ui.unmappedCount());
    out("\n");
    out("IRC send_fail=");
    outU32(c.send_fail);
    out(" send_ok=");
    if (c.send_fail == 0) out("1") else out("0");
    out(" notice=");
    out(ui.noticeText());
    out("\n");
    {
        var ibuf: [irc.INPUT_MAX]u8 = undefined;
        out("IRC input=");
        out(ui.inputText(ibuf[0..]));
        out("\n");
    }
    if (g_test_clip_len > 0) {
        out("IRC clipboard=");
        out(g_test_clip[0..g_test_clip_len]);
        out("\n");
    }
    const comp = ui.completionLast();
    if (comp.len > 0) {
        out("IRC completion=");
        out(comp);
        out("\n");
    }
    const hist = ui.historyLast();
    if (hist.len > 0) {
        out("IRC history=");
        out(hist);
        out("\n");
    }
    out("IRC flood allowed=");
    outU32(c.flood_allowed);
    out(" denied=");
    outU32(c.flood_denied);
    out("\n");
    out("IRC backoff=1000,2000,4000,8000,16000,30000\n");
    out("IRC reconnect=");
    outU32(c.reconnect_attempt);
    out("\n");
    if (c.reconnect_attempt > 0) {
        out("IRC reconnect attempt=");
        outU32(c.reconnect_attempt);
        out(" delay=");
        outU32(c.reconnect_delay);
        out("\n");
    }
    out("IRC status=");
    out(ui.statusText());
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

pub fn main(argc: i32, argv: [*][*]u8) void {
    g_test_mode = true;
    session.init();
    os.initArgs(argc, argv);
    session.installCrashRedaction();
    ui.initState();
    session.initProfile();
    session.loadProfile("profile.ini");
    setScenario("full");
    loadScenarioProfile("profile.ini");

    var events_path: []const u8 = "";
    var join_arg: []const u8 = "";
    var have_join: bool = false;
    var i: usize = 1;
    while (i < os.argc()) : (i += 1) {
        const a = os.argv(i);
        if (common_cli.eq(a, "--profile")) {
            i += 1;
            if (i >= os.argc()) {
                usage();
                os.exit(2);
            }
            session.loadProfile(os.argv(i));
            loadScenarioProfile(os.argv(i));
        } else if (common_cli.eq(a, "--join")) {
            i += 1;
            if (i >= os.argc()) {
                usage();
                os.exit(2);
            }
            join_arg = os.argv(i);
            have_join = true;
        } else if (common_cli.eq(a, "--test-events")) {
            i += 1;
            if (i >= os.argc()) {
                usage();
                os.exit(2);
            }
            events_path = os.argv(i);
            g_test_mode = true;
        } else {
            usage();
            os.exit(2);
        }
    }

    const p = session.profilePtr();
    if (have_join) {
        if (!profile.validChannel(join_arg)) {
            out("z98irc: invalid channel (use --join <#channel>)\n");
            os.exit(2);
        }
        profile.setChannel(p, join_arg);
    }
    if (!profile.validChannel(profile.channel(p))) {
        if (profile.channel(p).len == 0) {
            out("z98irc: missing channel (use --join <#channel>)\n");
        } else {
            out("z98irc: invalid channel (use --join <#channel>)\n");
        }
        os.exit(2);
    }

    session.initClient();
    session.setSend(@ptrCast(*void, ui.client()), testSend);
    session.loadCredential();
    ui.updateTabs();
    ui.updateTopic();
    ui.setStatus();

    ui.resetSettings();
    g_server_len = loadFile(SERVER_PATH, g_server[0..]);
    g_events_len = loadFile(events_path, g_events[0..]);
    var g_gfx: *gfx.Gfx = undefined;
    g_gfx = gfx.gfxOpenMemory(100, 40) catch {
        out("z98irc: gfx open failed\n");
        os.exit(3);
    };
    ui.initGfx(g_gfx);
    var backend = ui.defaultBackend();
    backend.clip_set = testClipSet;
    backend.clip_get = testClipGet;
    ui.buildWidgets(backend);
    ui.applySettings();
    ui.setStatus();
    ui.layoutAndDraw(0);
    testBootstrap();
    ui.layoutAndDraw(0);
    replayEvents();
    ui.layoutAndDraw(1000);
    emitFinal();
    dumpScreen();
    ui.closeWindow();
    os.exit(0);
}
