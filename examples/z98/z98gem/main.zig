// main.zig — z98gem production bootstrap: CLI URL dispatch and window loop.
//
// Production modules: transport.zig (TLS/fetch/redirect/TOFU), render.zig
// (text/gemini rendering), ui.zig (widgets/modal/history/bookmarks/events/
// theme). Test-only replay lives in tests/gem_replay.zig.

const std = @import("std");
const os = @import("std_os.zig");
const transport = @import("transport.zig");
const ui = @import("ui.zig");

fn startsWith(s: []const u8, prefix: []const u8) bool {
    return std.str.startsWith(s, prefix);
}

fn out(s: []const u8) void {
    if (s.len != 0) std.io.write(s);
}

pub fn main(argc: i32, argv: [*][*]u8) void {
    os.initArgs(argc, argv);
    ui.initState();
    transport.init();

    var initial_url: []const u8 = "";
    var i: usize = 1;
    while (i < os.argc()) : (i += 1) {
        const a = os.argv(i);
        if (startsWith(a, "-")) {
            out("z98gem: bad arg\n");
            os.exit(2);
        } else {
            initial_url = a;
        }
    }
    if (initial_url.len == 0) {
        out("usage: z98gem <gemini-url>\n");
        os.exit(2);
    }

    ui.actions = .{
        .navigate = transport.navigate,
        .go_back = transport.goBack,
        .go_forward = transport.goForward,
        .open_link = transport.openLink,
        .save_body = transport.saveBody,
        .accept_pending = transport.acceptPending,
        .cancel_pending = transport.cancelPending,
    };
    if (!ui.openWindow()) {
        out("z98gem: gfx open failed\n");
        os.exit(3);
    }
    if (initial_url.len != 0) {
        transport.navigate(initial_url, true);
        ui.layoutAndDraw(0);
    }
    ui.runInteractive();
    ui.closeDisplay();
    os.exit(0);
}
