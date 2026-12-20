// ui_settings_test.zig — native gate for theme/grid persistence.
//
// Covers the Task 6 contract: missing/corrupt/out-of-format files leave the
// defaults (solarized, 100x40); a solarized or white body round-trips through
// std_state; the stored body is exactly `theme=...\ncols=...\nrows=...\n`; the
// 512-byte cap is enforced; and `dark` is not a persistence value. The build
// adds tests/stubs to the include path so `gfx.Theme` resolves without the
// Windows PAL layer.

const std = @import("std");
const arena_mod = @import("std_arena.zig");
const file_mod = @import("std_file.zig");
const state_mod = @import("std_state.zig");
const gfx = @import("std_gfx.zig");
const ui_settings = @import("../ui_settings.zig");

@cInclude("<sys/stat.h>");
@cInclude("<unistd.h>");
extern "c" fn mkdir(path: [*]const u8, mode: i32) i32;
extern "c" fn rmdir(path: [*]const u8) i32;

const DIR: []const u8 = "t_uisset";
const PATH: []const u8 = "t_uisset/ui_settings.ini";
const BK: []const u8 = "t_uisset/ui_settings.bk";
const TP: []const u8 = "t_uisset/ui_settings.tp";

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

fn eql(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (a[i] != b[i]) return false;
    }
    return true;
}

fn startsWith(s: []const u8, prefix: []const u8) bool {
    if (prefix.len > s.len) return false;
    var i: usize = 0;
    while (i < prefix.len) : (i += 1) {
        if (s[i] != prefix[i]) return false;
    }
    return true;
}

fn isDefault(s: *const ui_settings.Settings) bool {
    return s.theme == .solarized and s.cols == 100 and s.rows == 40;
}

fn cstr(path: []const u8, out: []u8) bool {
    if (path.len >= out.len) return false;
    var i: usize = 0;
    while (i < path.len) : (i += 1) out[i] = path[i];
    out[path.len] = 0;
    return true;
}

fn mkdirP() void {
    var b: [256]u8 = undefined;
    if (!cstr(DIR, b[0..])) {
        ck("mkdir_path", false);
        return;
    }
    if (mkdir(@ptrCast([*]const u8, &b[0]), 511) != 0) {
        ck("mkdir", false);
    }
}

fn cleanup() void {
    file_mod.remove(PATH) catch {};
    file_mod.remove(BK) catch {};
    file_mod.remove(TP) catch {};
    var b: [256]u8 = undefined;
    if (cstr(DIR, b[0..])) _ = rmdir(@ptrCast([*]const u8, &b[0]));
}

fn readRaw(out: []u8) ?[]const u8 {
    var store: [4096]u8 = undefined;
    var ar = arena_mod.init(store[0..]);
    const bytes = file_mod.readAll(&ar, PATH) catch return null;
    if (bytes.len > out.len) return null;
    var i: usize = 0;
    while (i < bytes.len) : (i += 1) out[i] = bytes[i];
    return out[0..bytes.len];
}

fn putRaw(text: []const u8) void {
    file_mod.writeAll(PATH, text) catch {
        ck("put_raw", false);
    };
}

fn oversizeBody(buf: []u8) usize {
    var p: usize = 0;
    while (p < 600) : (p += 1) buf[p] = 'x';
    buf[600] = '\n';
    return 601;
}

fn run() void {
    mkdirP();

    var s: ui_settings.Settings = undefined;
    ck("load_missing_default", !ui_settings.load(PATH, &s) and isDefault(&s));

    var solar = ui_settings.Settings{ .theme = .solarized, .cols = 120, .rows = 50 };
    ck("save_solarized", ui_settings.save(PATH, &solar));

    var raw_buf: [1024]u8 = undefined;
    if (readRaw(raw_buf[0..])) |raw| {
        ck("body_format", startsWith(raw, "theme=solarized\ncols=120\nrows=50\n"));
    } else {
        ck("body_format", false);
    }

    s = ui_settings.Settings{ .theme = .white, .cols = 0, .rows = 0 };
    ck("load_solarized", ui_settings.load(PATH, &s));
    ck("roundtrip_solarized", s.theme == .solarized and s.cols == 120 and s.rows == 50);

    var white = ui_settings.Settings{ .theme = .white, .cols = 80, .rows = 25 };
    ck("save_white", ui_settings.save(PATH, &white));
    s = ui_settings.Settings{ .theme = .solarized, .cols = 0, .rows = 0 };
    ck("load_white", ui_settings.load(PATH, &s));
    ck("roundtrip_white", s.theme == .white and s.cols == 80 and s.rows == 25);

    putRaw("theme=dark\ncols=80\nrows=25\n[crc32]\nhash=0x00000000\n");
    s = ui_settings.Settings{ .theme = .white, .cols = 1, .rows = 1 };
    ck("reject_dark_theme", !ui_settings.load(PATH, &s) and isDefault(&s));

    state_mod.writeTextState(PATH, "theme=white\ncols=80\n") catch ck("write_missing_rows", false);
    s = ui_settings.Settings{ .theme = .white, .cols = 1, .rows = 1 };
    ck("reject_missing_rows", !ui_settings.load(PATH, &s) and isDefault(&s));

    state_mod.writeTextState(PATH, "theme=white\ncols=abc\nrows=25\n") catch ck("write_bad_cols", false);
    s = ui_settings.Settings{ .theme = .white, .cols = 1, .rows = 1 };
    ck("reject_bad_cols", !ui_settings.load(PATH, &s) and isDefault(&s));

    var big: [1024]u8 = undefined;
    const big_n = oversizeBody(big[0..]);
    state_mod.writeTextState(PATH, big[0..big_n]) catch ck("write_oversize", false);
    s = ui_settings.Settings{ .theme = .white, .cols = 1, .rows = 1 };
    ck("reject_oversize", !ui_settings.load(PATH, &s) and isDefault(&s));

    var dark = ui_settings.Settings{ .theme = .dark, .cols = 80, .rows = 25 };
    ck("save_rejects_dark", !ui_settings.save(PATH, &dark));

    putRaw("theme=white\ncols=80\nrows=25\n[crc32]\nhash=0x00000000\n");
    s = ui_settings.Settings{ .theme = .white, .cols = 1, .rows = 1 };
    ck("reject_crc", !ui_settings.load(PATH, &s) and isDefault(&s));

    cleanup();
    if (g_fail != 0) {
        std.io.write("ui_settings_test FAIL\n");
        std.os.exit(1);
    }
    std.io.write("ui_settings_test ok\n");
}

pub fn main() void {
    run();
}
