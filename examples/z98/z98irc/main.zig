// main.zig — z98irc production entry point.
//
// Cell-native IRC client over std_ui + ui_gfx with TLS 1.3-only transport,
// public CA store, timeEnsure before connect, std_stream.TlsLineReader /
// std_irc parsing, and the shared common/cred.zig credential store. Crash
// redaction is installed before credentials load.
//
// Production modules: client.zig (protocol/state core), profile.zig (profile
// parser), ui.zig (UI/state/events), session.zig (transport/session/credentials).
// Test-only replay lives separately in tests/z98irc_replay.zig.
//
// Z98 subset only; direct imports (no std barrel except std).

const std = @import("std");
const gfx = @import("std_gfx.zig");
const ui_gfx = @import("../common/ui_gfx.zig");
const os = @import("std_os.zig");
const common_cli = @import("../common/cli.zig");
const profile = @import("profile.zig");
const ui = @import("ui.zig");
const session = @import("session.zig");

fn out(s: []const u8) void {
    if (s.len != 0) std.io.write(s);
}

fn usage() void {
    out("usage: z98irc [--profile <path>] [--join <#channel>]\n");
    out("       z98irc --set-password <user:password>\n");
    out("       z98irc --forget\n");
}

pub fn main(argc: i32, argv: [*][*]u8) void {
    session.init();
    os.initArgs(argc, argv);
    session.installCrashRedaction();
    ui.initState();
    session.initProfile();
    session.loadProfile("profile.ini");

    var action: u8 = 0;
    var action_arg: []const u8 = "";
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
        } else if (common_cli.eq(a, "--join")) {
            i += 1;
            if (i >= os.argc()) {
                usage();
                os.exit(2);
            }
            join_arg = os.argv(i);
            have_join = true;
        } else if (common_cli.eq(a, "--set-password")) {
            i += 1;
            if (i >= os.argc()) {
                usage();
                os.exit(2);
            }
            action = 1;
            action_arg = os.argv(i);
        } else if (common_cli.eq(a, "--forget")) {
            action = 2;
        } else {
            usage();
            os.exit(2);
        }
    }

    if (action == 1) os.exit(session.savePassword(action_arg));
    if (action == 2) os.exit(session.forgetPassword());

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
    session.setLiveSend();
    session.loadCredential();
    ui.updateTabs();
    ui.updateTopic();
    ui.setStatus();

    session.loadTrustStore();
    _ = ui_gfx.loadSettings(ui_gfx.SETTINGS_PATH, ui.settingsPtr());
    const geom = ui_gfx.startupGrid(ui.settingsPtr().cols, ui.settingsPtr().rows);
    ui.settingsPtr().cols = @intCast(u16, geom.cols);
    ui.settingsPtr().rows = @intCast(u16, geom.rows);
    var g_gfx: *gfx.Gfx = undefined;
    g_gfx = gfx.gfxOpen("z98irc", geom.cols, geom.rows) catch {
        out("z98irc: gfx open failed\n");
        os.exit(3);
    };
    ui.initGfx(g_gfx);
    const fit = ui_gfx.startupGeom(g_gfx, ui.settingsPtr().cols, ui.settingsPtr().rows);
    ui.settingsPtr().cols = @intCast(u16, fit.cols);
    ui.settingsPtr().rows = @intCast(u16, fit.rows);
    _ = gfx.gfxSetClientSize(g_gfx, fit.cols * fit.cw, fit.rows * fit.ch);
    ui.buildWidgets(ui.defaultBackend());
    ui.applySettings();
    ui.setStatus();
    ui.layoutAndDraw(0);
    session.runLive();
    ui.closeWindow();
    os.exit(0);
}
