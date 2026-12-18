// gem_live.zig — z98gem live Gemini navigation harness (Task A0b).
//
// Production-faithful live probe: imports production transport.zig/render.zig/
// ui.zig, leaves real network/TLS/TOFU/request/response/read hooks in place,
// and runs from a caller-provided fresh temp dir with no known_hosts.ini.
// Drives real TOFU new-cert acceptance through the production modal Enter path,
// verifies the real target response, then follows one discovered gemini:// link
// through production openLink/navigate. Emits deterministic report fields and
// exits nonzero on any error, truncation, missing body, or missing render.

const std = @import("std");
const os = @import("std_os.zig");
const std_ui = @import("std_ui.zig");
const transport = @import("../transport.zig");
const render = @import("../render.zig");
const ui = @import("../ui.zig");

const URL_MAX = render.URL_MAX;
const KNOWN_PATH: []const u8 = "known_hosts.ini";
const KEY_ENTER_CODE: u16 = 13;

var g_default_write: fn ([]const u8) bool = undefined;
var g_write_count: u32 = 0;
var g_write_ok: bool = true;

fn eq(a: []const u8, b: []const u8) bool {
    return std.str.eql(a, b);
}

fn startsWith(s: []const u8, prefix: []const u8) bool {
    return std.str.startsWith(s, prefix);
}

fn out(s: []const u8) void {
    if (s.len != 0) std.io.write(s);
}

fn outU32(v: u32) void {
    std.fmt.printU32(v);
}

fn copyInto(dst: []u8, src: []const u8) usize {
    var n = src.len;
    if (n > dst.len) n = dst.len;
    var i: usize = 0;
    while (i < n) : (i += 1) dst[i] = src[i];
    return n;
}

fn fail(reason: []const u8) void {
    out("LIVE_FAIL reason=");
    out(reason);
    out("\n");
    os.exit(1);
}

fn failStage(stage: []const u8, reason: []const u8) void {
    out("LIVE_FAIL stage=");
    out(stage);
    out(" reason=");
    out(reason);
    out("\n");
    os.exit(1);
}

fn logWrite(data: []const u8) bool {
    g_write_count += 1;
    out("LIVE_REQ len=");
    outU32(@intCast(u32, data.len));
    out(" url=");
    if (data.len >= 2 and data[data.len - 2] == '\r' and data[data.len - 1] == '\n') {
        out(data[0 .. data.len - 2]);
        out(" crlf=1\n");
    } else {
        out(data);
        out(" crlf=0\n");
        g_write_ok = false;
    }
    const ok = g_default_write(data);
    if (!ok) g_write_ok = false;
    return ok;
}

fn fileBytes(path: []const u8) usize {
    const fd = std.io.fileOpen(path, false) orelse return 0;
    var buf: [512]u8 = undefined;
    var total: usize = 0;
    while (true) {
        const r = std.io.fileRead(fd, buf[0..]);
        if (r == 0) break;
        total += r;
    }
    std.io.fileClose(fd);
    return total;
}

fn emitReport(tag: []const u8) void {
    out(tag);
    out(" url=");
    out(ui.currentUrl());
    out(" code=");
    outU32(@intCast(u32, transport.g_code));
    out(" meta=");
    out(transport.g_http.mime[0..transport.g_http.mime_len]);
    out(" bytes=");
    outU32(@intCast(u32, transport.g_body_len));
    out(" lines=");
    outU32(@intCast(u32, render.g_line_count));
    out(" links=");
    outU32(@intCast(u32, render.g_link_count));
    out(" error=");
    out(transport.g_error);
    out(" pin=");
    out(transport.pinName());
    out(" truncated=");
    if (transport.g_truncated) out("1") else out("0");
    out("\n");
}

fn emitTofu(stage: []const u8) void {
    out("LIVE_TOFU stage=");
    out(stage);
    out(" modal=");
    out(ui.modalName());
    out(" pin=");
    out(transport.pinName());
    out(" ");
    out(ui.modalHostText());
    out(" ");
    out(ui.modalFpText());
    out(" ");
    out(ui.modalDatesText());
    out("\n");
}

fn acceptTofu(stage: []const u8, known_before: usize) bool {
    if (!eq(ui.modalName(), "new")) return false;
    if (!eq(transport.pinName(), "new")) return false;
    emitTofu(stage);
    var ev = std_ui.UiEvent{
        .kind = .key,
        .target = 0,
        .ch = 0,
        .code = KEY_ENTER_CODE,
        .mods = 0,
        .x = 0,
        .y = 0,
        .button = 0,
        .clicks = 1,
        .wheel = 0,
        .cols = 100,
        .rows = 40,
        .cmd = 0,
        .now_ms = 100,
    };
    _ = ui.handleOnly(&ev);
    ui.layoutAndDraw(200);
    if (!eq(ui.modalName(), "none")) return false;
    if (!eq(transport.pinName(), "pinned")) return false;
    if (transport.knownCount() <= known_before) return false;
    return true;
}

fn responseGood(require_links: bool) bool {
    if (transport.g_code < 20 or transport.g_code > 29) return false;
    if (!eq(transport.g_error, "none")) return false;
    if (eq(transport.g_error, "header-truncated")) return false;
    if (transport.g_body_len == 0) return false;
    if (render.g_line_count == 0) return false;
    if (require_links and render.g_link_count == 0) return false;
    if (transport.g_truncated) return false;
    return true;
}

pub fn main(argc: i32, argv: [*][*]u8) void {
    os.initArgs(argc, argv);
    if (os.argc() != 2) {
        out("usage: gem_live <gemini-url>\n");
        os.exit(2);
    }
    const initial_url = os.argv(1);
    if (!startsWith(initial_url, "gemini://")) {
        out("gem_live: bad-url\n");
        os.exit(2);
    }

    ui.initState();
    transport.init();
    ui.actions = .{
        .navigate = transport.navigate,
        .go_back = transport.goBack,
        .go_forward = transport.goForward,
        .open_link = transport.openLink,
        .save_body = transport.saveBody,
        .accept_pending = transport.acceptPending,
        .cancel_pending = transport.cancelPending,
    };

    g_default_write = transport.hooks.write_request;
    transport.hooks.write_request = logWrite;

    if (!ui.openMemory(100, 40)) {
        out("z98gem: gfx open failed\n");
        os.exit(3);
    }

    out("LIVE_START url=");
    out(initial_url);
    out("\n");
    transport.navigate(initial_url, true);
    ui.layoutAndDraw(0);

    if (!acceptTofu("target", 0)) {
        emitReport("LIVE_TARGET");
        failStage("target", "tofu-accept");
    }
    emitReport("LIVE_TARGET");
    if (!responseGood(true)) failStage("target", "response");
    if (!eq(transport.pinName(), "pinned")) failStage("target", "pin");
    if (transport.knownCount() == 0) failStage("target", "pin-known");
    if (fileBytes(KNOWN_PATH) == 0) failStage("target", "pin-persist");
    if (g_write_count == 0 or !g_write_ok) failStage("target", "request-path");

    var target_url: [URL_MAX]u8 = undefined;
    const target_len = copyInto(target_url[0..], ui.currentUrl());
    const target_slice = target_url[0..target_len];

    var link_idx: usize = 0;
    var link_found = false;
    var fallback_idx: usize = 0;
    var fallback_found = false;
    var i: usize = 0;
    while (i < render.g_link_count) : (i += 1) {
        const cand = render.slotSlice(&render.g_links[i].slot);
        if (startsWith(cand, "gemini://")) {
            if (!fallback_found) {
                fallback_idx = i;
                fallback_found = true;
            }
            if (cand.len > 0 and cand[cand.len - 1] == '/') {
                link_idx = i;
                link_found = true;
                break;
            }
        }
    }
    if (!link_found) {
        link_idx = fallback_idx;
        link_found = fallback_found;
    }
    if (!link_found) failStage("link", "no-gemini-link");
    var link_url: [URL_MAX]u8 = undefined;
    const link_len = copyInto(link_url[0..], render.slotSlice(&render.g_links[link_idx].slot));
    const link_slice = link_url[0..link_len];
    if (eq(link_slice, target_slice)) failStage("link", "self-link");
    out("LIVE_DISCOVERED index=");
    outU32(@intCast(u32, link_idx));
    out(" url=");
    out(link_slice);
    out("\n");

    const writes_before = g_write_count;
    const known_before = transport.knownCount();
    transport.openLink(link_idx);
    ui.layoutAndDraw(300);
    if (!eq(ui.modalName(), "none")) {
        if (!acceptTofu("link", known_before)) {
            emitReport("LIVE_LINK");
            failStage("link", "tofu-accept");
        }
    }
    emitReport("LIVE_LINK");
    if (!responseGood(false)) failStage("link", "response");
    if (!eq(transport.pinName(), "pinned")) failStage("link", "pin");
    if (g_write_count <= writes_before or !g_write_ok) failStage("link", "request-path");
    if (eq(ui.currentUrl(), target_slice)) failStage("link", "no-navigation");

    out("LIVE_PASS url=");
    out(initial_url);
    out("\n");
    ui.closeDisplay();
    os.exit(0);
}
