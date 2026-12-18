// main.zig — z98epub CLI (Task A5): --import <book.epub> into LIBRARY beside
// the executable (or current dir when modulePath is unavailable). Exit codes
// follow R17: 0 success, 1 local failure, 2 bad args/path, 3 auth/transport/
// HTTP (unused), 4 rejected/corrupt/capped input. Import uses std_epub only;
// the archive is bounded to 2 MiB before allocation; archive buffer + work
// arena are bounded so import peak stays below the <5 MiB budget.

const std = @import("std");
const arena_mod = @import("std_arena.zig");
const file_mod = @import("std_file.zig");
const std_epub = @import("std_epub.zig");
const common_boot = @import("../common/app_boot.zig");
const common_cli = @import("../common/cli.zig");
const library = @import("library.zig");

const PATH_BUF: usize = 1024;
const CRASH_BUF: usize = 4096;

const EXIT_OK: i32 = 0;
const EXIT_LOCAL: i32 = 1;
const EXIT_USAGE: i32 = 2;
const EXIT_PARTIAL: i32 = 4;

const USAGE: []const u8 = "usage: z98epub --import <book.epub>\n";

var g_base_buf: [PATH_BUF]u8 = undefined;
var g_base_len: usize = 0;
var g_crash_buf: [CRASH_BUF]u8 = undefined;
var g_crash_dmp: [PATH_BUF]u8 = undefined;
var g_crash_dmp_len: usize = 0;
var g_crash_log: [PATH_BUF]u8 = undefined;
var g_crash_log_len: usize = 0;
var g_gpa: std.gpa.Gpa = undefined;
var g_gpa_inited: bool = false;

fn nullVoid() *void {
    return @ptrCast(*void, @intToPtr(*void, 0));
}

fn prodOut(ctx: *void, data: []const u8) void {
    _ = ctx;
    if (data.len != 0) std.io.write(data);
}

fn prodErr(ctx: *void, data: []const u8) void {
    _ = ctx;
    if (data.len != 0) @stderrWrite(data.ptr, data.len);
}

fn setBase() void {
    var tmp: [PATH_BUF]u8 = undefined;
    g_base_len = common_boot.moduleBase(g_base_buf[0..], tmp[0..]).len;
}

fn ensureGpa() bool {
    if (g_gpa_inited) return true;
    var cfg = std.gpa.gpaConfigTarget64();
    g_gpa = std.gpa.gpaInit(cfg) catch return false;
    g_gpa_inited = true;
    return true;
}

fn crashHandler(ctx: *std.debug.TrapContext) void {
    common_boot.crashHandler(ctx, g_crash_buf[0..], g_crash_dmp[0..g_crash_dmp_len], g_crash_log[0..g_crash_log_len]);
}

fn usageExit() void {
    prodErr(nullVoid(), USAGE);
    std.os.exit(EXIT_USAGE);
}

fn failImport(e: library.LibraryError) i32 {
    if (e == error.BadEpub) {
        prodErr(nullVoid(), "z98epub: invalid or rejected EPUB\n");
        return EXIT_PARTIAL;
    }
    if (e == error.TooLarge) {
        prodErr(nullVoid(), "z98epub: record too large\n");
        return EXIT_PARTIAL;
    }
    if (e == error.TooManyBooks or e == error.TooManyBookmarks) {
        prodErr(nullVoid(), "z98epub: library limit reached\n");
        return EXIT_PARTIAL;
    }
    if (e == error.OutOfMemory) {
        prodErr(nullVoid(), "z98epub: out of memory\n");
        return EXIT_LOCAL;
    }
    prodErr(nullVoid(), "z98epub: library write failed\n");
    return EXIT_LOCAL;
}

fn runImport(path: []const u8) i32 {
    var tiny: [1]u8 = undefined;
    var ta = arena_mod.init(tiny[0..]);
    var f = file_mod.open(&ta, path, file_mod.Mode.Read) catch {
        prodErr(nullVoid(), "z98epub: cannot read archive\n");
        return EXIT_LOCAL;
    };
    const sz = file_mod.size(&f) catch {
        file_mod.close(&f);
        prodErr(nullVoid(), "z98epub: cannot read archive\n");
        return EXIT_LOCAL;
    };
    if (sz < 0) {
        file_mod.close(&f);
        prodErr(nullVoid(), "z98epub: cannot read archive\n");
        return EXIT_LOCAL;
    }
    const n: usize = @intCast(usize, sz);
    if (n > std_epub.EPUB_ARCHIVE_MAX) {
        file_mod.close(&f);
        prodErr(nullVoid(), "z98epub: archive too large\n");
        return EXIT_PARTIAL;
    }
    if (!ensureGpa()) {
        file_mod.close(&f);
        prodErr(nullVoid(), "z98epub: out of memory\n");
        return EXIT_LOCAL;
    }
    const alloc_len: usize = if (n == 0) 1 else n;
    const arch_ptr = std.gpa.gpaAlloc(&g_gpa, alloc_len, 8) orelse {
        file_mod.close(&f);
        prodErr(nullVoid(), "z98epub: out of memory\n");
        return EXIT_LOCAL;
    };
    const arch = arch_ptr[0..n];
    var got: usize = 0;
    while (got < n) {
        const r = file_mod.read(&f, arch[got..n]) catch {
            file_mod.close(&f);
            _ = std.gpa.gpaFree(&g_gpa, arch_ptr);
            prodErr(nullVoid(), "z98epub: cannot read archive\n");
            return EXIT_LOCAL;
        };
        if (r == 0) break;
        got += r;
    }
    var extra: [1]u8 = undefined;
    const extra_n = file_mod.read(&f, extra[0..]) catch {
        file_mod.close(&f);
        _ = std.gpa.gpaFree(&g_gpa, arch_ptr);
        prodErr(nullVoid(), "z98epub: cannot read archive\n");
        return EXIT_LOCAL;
    };
    file_mod.close(&f);
    if (got != n) {
        _ = std.gpa.gpaFree(&g_gpa, arch_ptr);
        prodErr(nullVoid(), "z98epub: cannot read archive\n");
        return EXIT_LOCAL;
    }
    if (extra_n != 0) {
        _ = std.gpa.gpaFree(&g_gpa, arch_ptr);
        prodErr(nullVoid(), "z98epub: archive too large\n");
        return EXIT_PARTIAL;
    }

    const work_ptr = std.gpa.gpaAlloc(&g_gpa, library.WORK_ARENA_BYTES, 8) orelse {
        _ = std.gpa.gpaFree(&g_gpa, arch_ptr);
        prodErr(nullVoid(), "z98epub: out of memory\n");
        return EXIT_LOCAL;
    };
    const work_slice = work_ptr[0..library.WORK_ARENA_BYTES];
    var work_arena = arena_mod.init(work_slice);

    const res = library.importBytes(&work_arena, g_base_buf[0..g_base_len], arch) catch |e| {
        _ = std.gpa.gpaFree(&g_gpa, work_ptr);
        _ = std.gpa.gpaFree(&g_gpa, arch_ptr);
        return failImport(e);
    };
    prodOut(nullVoid(), "imported ");
    prodOut(nullVoid(), res.id);
    prodOut(nullVoid(), "\n");
    _ = std.gpa.gpaFree(&g_gpa, work_ptr);
    _ = std.gpa.gpaFree(&g_gpa, arch_ptr);
    return EXIT_OK;
}

pub fn main(argc: i32, argv: [*][*]u8) void {
    std.os.initArgs(argc, argv);
    setBase();
    common_boot.setCrashPaths(g_base_buf[0..g_base_len], g_crash_dmp[0..], &g_crash_dmp_len, g_crash_log[0..], &g_crash_log_len);
    std.debug.setTrapHandler(crashHandler);
    if (std.os.argc() != 3 or !common_cli.eq(std.os.argv(1), "--import") or std.os.argv(2).len == 0) {
        usageExit();
    }
    const rc = runImport(std.os.argv(2));
    std.os.exit(rc);
}
