// main.zig — z9edit (Phase 2 P4-M3): single-file Z98 source editor.
//
// Usage:
//   z9edit <path>                 open (or create on save) one file
//
// Production bootstrap only: argument dispatch and fatal usage exit. Editor
// state, config/theme selection, event stepping, and the window/event loop live
// in app.zig; test modes live in tests/z9edit_harness.zig.

const io = @import("std_io.zig");
const os = @import("std_os.zig");
const common_cli = @import("../common/cli.zig");
const app = @import("app.zig");

pub fn main(argc: i32, argv: [*][*]u8) void {
    if (argc < 2) {
        io.write("usage: z9edit <path>\n");
        os.exit(2);
        return;
    }
    app.runInteractive(common_cli.argAt(argv, 1));
}
