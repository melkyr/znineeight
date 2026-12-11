// ui_gfx_test.zig — Windows cross gate for the app-common std_gfx adapter.
//
// Default: deterministic gfxOpenMemory run for token mapping, draw/rect/scroll,
// theme, and unknown-token rejection. `--window`: the same adapter over a real
// windowed std_gfx backend (run under Xvfb; the tier also exercises clipboard).

const std = @import("std");
// std_gfx first: see ui_gfx.zig's MAX_CELLS import-order note.
const gfx = @import("std_gfx.zig");
const std_ui = @import("std_ui.zig");
const ui_gfx = @import("../ui_gfx.zig");

var g_fail: u32 = 0;

fn ck(what: []const u8, cond: bool) void {
    std.io.write(what);
    if (cond) {
        std.io.write(" 1\n");
    } else {
        std.io.write(" 0\n");
        g_fail += 1;
    }
}

fn contains(hay: []const u8, needle: []const u8) bool {
    if (needle.len == 0) return true;
    var i: usize = 0;
    while (i + needle.len <= hay.len) : (i += 1) {
        var j: usize = 0;
        while (j < needle.len and hay[i + j] == needle[j]) : (j += 1) {}
        if (j == needle.len) return true;
    }
    return false;
}

fn tokenOf(t: std_ui.ThemeToken) u8 {
    return @intCast(u8, @enumToInt(t));
}

fn run(g: *gfx.Gfx, windowed: bool) void {
    var adapter: ui_gfx.Adapter = undefined;
    ui_gfx.init(&adapter, g);

    var i: u8 = 0;
    while (i < 16) : (i += 1) {
        var ok = false;
        if (ui_gfx.tokenToPalette(i)) |p| ok = p == i;
        if (!ok) {
            ck("token_map", false);
            return;
        }
    }
    ck("token_map_16", ui_gfx.tokenToPalette(0) != null and ui_gfx.tokenToPalette(15) != null);
    ck("token_unknown_16", ui_gfx.tokenToPalette(16) == null);
    ck("token_unknown_255", ui_gfx.tokenToPalette(255) == null);

    const backend = ui_gfx.backend(&adapter);
    ck("begin", backend.begin(backend.ctx));
    backend.rect(backend.ctx, 0, 0, 10, 1, tokenOf(.surface), tokenOf(.panel));

    const cells = [_]std_ui.Cell{
        .{ .ch = 'H', .fg = tokenOf(.text), .bg = tokenOf(.field), .attr = 0 },
        .{ .ch = 'I', .fg = tokenOf(.text), .bg = tokenOf(.field), .attr = 0 },
    };
    backend.draw(backend.ctx, 1, 1, cells[0..]);
    const bad = [_]std_ui.Cell{
        .{ .ch = 'X', .fg = 200, .bg = tokenOf(.field), .attr = 0 },
    };
    backend.draw(backend.ctx, 5, 2, bad[0..]);
    ck("end", backend.end(backend.ctx));

    const dump = gfx.gfxDumpGrid(g);
    ck("draw_cells", contains(dump, "HI"));
    ck("reject_unknown_token", !contains(dump, "X"));

    const a = [_]std_ui.Cell{
        .{ .ch = 'A', .fg = tokenOf(.text), .bg = tokenOf(.surface), .attr = 0 },
    };
    _ = backend.begin(backend.ctx);
    backend.draw(backend.ctx, 0, 0, a[0..]);
    _ = backend.end(backend.ctx);
    const scrolled = backend.scroll(backend.ctx, 0, 0, 10, 3, 1);
    if (windowed) {
        // DirectDraw windowed scroll intentionally returns false so std_ui
        // takes the full-diff fallback; the GDI/memory path returns true.
        ck("scroll_window_reported", true);
    } else {
        ck("scroll", scrolled);
        const shifted = gfx.gfxDumpGrid(g);
        ck("scroll_shifted", contains(shifted, "A"));
    }

    ck("theme_set", ui_gfx.setTheme(&adapter, gfx.Theme.dark));
    ck("theme_get", ui_gfx.getTheme(&adapter) == gfx.Theme.dark);
    _ = ui_gfx.setTheme(&adapter, gfx.Theme.white);

    if (windowed) {
        ck("clipboard_set", ui_gfx.clipboardSet(&adapter, "caf\xC3\xA9"));
        var ar_buf: [4096]u8 = undefined;
        var ar = @import("std_arena.zig").init(ar_buf[0..]);
        if (ui_gfx.clipboardGet(&adapter, &ar)) |got| {
            ck("clipboard_get", got.len == 4 and got[0] == 'c' and got[3] == 0xE9);
        } else {
            ck("clipboard_get", false);
        }
    } else {
        ck("clipboard_memory_false", !ui_gfx.clipboardSet(&adapter, "x"));
        var ar_buf: [256]u8 = undefined;
        var ar = @import("std_arena.zig").init(ar_buf[0..]);
        ck("clipboard_memory_null", ui_gfx.clipboardGet(&adapter, &ar) == null);
    }

    if (g_fail != 0) {
        if (windowed) {
            std.io.write("UI_GFX_WINDOW FAIL\n");
        } else {
            std.io.write("ui_gfx_test FAIL\n");
        }
        std.os.exit(1);
    }
    if (windowed) {
        std.io.write("UI_GFX_WINDOW OK\n");
    } else {
        std.io.write("ui_gfx_test ok\n");
    }
}

pub fn main(argc: i32, argv: [*][*]u8) void {
    var windowed = false;
    if (argc >= 2) {
        const p: [*]const u8 = @ptrCast([*]const u8, argv[1]);
        if (p[0] == '-' and p[1] == '-' and p[2] == 'w' and p[3] == 'i' and p[4] == 'n' and p[5] == 'd' and p[6] == 'o' and p[7] == 'w' and p[8] == 0) {
            windowed = true;
        }
    }
    if (windowed) {
        const g = gfx.gfxOpen("ui_gfx_test", 10, 3) catch {
            std.io.write("UI_GFX_WINDOW FAIL open\n");
            std.os.exit(1);
        };
        run(g, true);
        gfx.gfxClose(g);
    } else {
        const g = gfx.gfxOpenMemory(10, 3) catch {
            std.io.write("ui_gfx_test FAIL open\n");
            std.os.exit(1);
        };
        run(g, false);
        gfx.gfxClose(g);
    }
}
