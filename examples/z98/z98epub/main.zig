// main.zig — z98epub CLI (Task A5): --import <book.epub> into LIBRARY beside
// the executable (or current dir when modulePath is unavailable). Exit codes
// follow R17: 0 success, 1 local failure, 2 bad args/path, 3 auth/transport/
// HTTP (unused), 4 rejected/corrupt/capped input. Import uses std_epub only;
// the archive is bounded to 2 MiB before allocation; archive buffer + work
// arena are bounded so import peak stays below the <5 MiB budget.

const std = @import("std");
const arena_mod = @import("std_arena.zig");
const file_mod = @import("std_file.zig");
const time_mod = @import("std_time.zig");
const gfx = @import("std_gfx.zig");
const common_boot = @import("../common/app_boot.zig");
const common_cli = @import("../common/cli.zig");
const ui_gfx = @import("../common/ui_gfx.zig");
const ui_replay = @import("../common/ui_replay.zig");
const library = @import("library.zig");
const ui = @import("ui.zig");
const app = @import("app.zig");

const PATH_BUF: usize = 1024;
const CRASH_BUF: usize = 4096;
const IMPORT_CHUNK: usize = 65536;

const EXIT_OK: i32 = 0;
const EXIT_LOCAL: i32 = 1;
const EXIT_USAGE: i32 = 2;
const EXIT_PARTIAL: i32 = 4;

const USAGE: []const u8 = "usage: z98epub --import <book.epub>\n       z98epub ui\n";

var g_base_buf: [PATH_BUF]u8 = undefined;
var g_base_len: usize = 0;
var g_crash_buf: [CRASH_BUF]u8 = undefined;
var g_crash_dmp: [PATH_BUF]u8 = undefined;
var g_crash_dmp_len: usize = 0;
var g_crash_log: [PATH_BUF]u8 = undefined;
var g_crash_log_len: usize = 0;
var g_gpa: std.gpa.Gpa = undefined;
var g_gpa_inited: bool = false;
var g_reader_state: app.State = undefined;
var g_ui_adapter_ptr: *void = undefined;
var g_import_tiny_buf: [1]u8 = undefined;
var g_import_tiny_arena = arena_mod.init(g_import_tiny_buf[0..]);

const ProdImport = struct {
    opened: bool,
    archive_ptr: [*]u8,
    archive_len: usize,
    got: usize,
    total: u32,
    rate_bps: u32,
    err_code: u8,
    id_len: u8,
    id_buf: [32]u8,
    path_buf: [PATH_BUF]u8,
    path_len: usize,
    f: file_mod.File,
    state: u8,
    phase: u8,
    arena: *arena_mod.Arena,
};

var g_prodimp: ProdImport = undefined;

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
    const n = library.checkedArchiveLen(sz) catch |e| {
        file_mod.close(&f);
        if (e == error.TooLarge) {
            prodErr(nullVoid(), "z98epub: archive too large\n");
            return EXIT_PARTIAL;
        }
        prodErr(nullVoid(), "z98epub: cannot read archive\n");
        return EXIT_LOCAL;
    };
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

fn initProdImport(arena: *arena_mod.Arena) void {
    g_prodimp.opened = false;
    g_prodimp.archive_ptr = @ptrCast([*]u8, @intToPtr(*u8, 0));
    g_prodimp.archive_len = 0;
    g_prodimp.got = 0;
    g_prodimp.total = 0;
    g_prodimp.rate_bps = 0;
    g_prodimp.err_code = 0;
    g_prodimp.id_len = 0;
    g_prodimp.path_len = 0;
    g_prodimp.state = 0;
    g_prodimp.phase = 0;
    g_prodimp.arena = arena;
    var i: usize = 0;
    while (i < 32) : (i += 1) g_prodimp.id_buf[i] = 0;
}

fn prodImportCleanup(p: *ProdImport) void {
    if (p.opened) {
        file_mod.close(&p.f);
        p.opened = false;
    }
    if (p.archive_len > 0) {
        _ = std.gpa.gpaFree(&g_gpa, p.archive_ptr);
        p.archive_len = 0;
    }
}

fn prodImportStart(ctx: *void, path: []const u8) bool {
    const p: *ProdImport = @ptrCast(*ProdImport, ctx);
    prodImportCleanup(p);
    if (path.len == 0 or path.len >= PATH_BUF) return false;
    if (!ensureGpa()) return false;
    var i: usize = 0;
    while (i < path.len) : (i += 1) p.path_buf[i] = path[i];
    p.path_len = path.len;
    var f = file_mod.open(&g_import_tiny_arena, p.path_buf[0..path.len], file_mod.Mode.Read) catch return false;
    const sz = file_mod.size(&f) catch {
        file_mod.close(&f);
        return false;
    };
    const n = library.checkedArchiveLen(sz) catch {
        file_mod.close(&f);
        return false;
    };
    const alloc_len: usize = if (n == 0) 1 else n;
    const ptr = std.gpa.gpaAlloc(&g_gpa, alloc_len, 8) orelse {
        file_mod.close(&f);
        return false;
    };
    p.archive_ptr = ptr;
    p.archive_len = alloc_len;
    p.got = 0;
    p.total = @intCast(u32, n);
    p.rate_bps = 0;
    p.err_code = 0;
    p.id_len = 0;
    p.f = f;
    p.opened = true;
    p.state = 1;
    p.phase = 0;
    return true;
}

fn mapImportErr(e: library.LibraryError) u8 {
    if (e == error.OutOfMemory) return 1;
    if (e == error.BadEpub) return 2;
    if (e == error.ReadFailed or e == error.WriteFailed or e == error.RenameFailed) return 3;
    if (e == error.TooLarge) return 4;
    if (e == error.TooManyBooks) return 5;
    if (e == error.TooManyBookmarks) return 6;
    return 7;
}

fn fillImportStatus(p: *const ProdImport, st: *app.ImportStatus) void {
    st.state = p.state;
    st.done = @intCast(u32, p.got);
    st.total = p.total;
    st.rate_bps = p.rate_bps;
    st.err_code = p.err_code;
    st.id_len = p.id_len;
    var i: usize = 0;
    while (i < 32) : (i += 1) st.id_buf[i] = p.id_buf[i];
}

fn prodImportPoll(ctx: *void, st: *app.ImportStatus) void {
    const p: *ProdImport = @ptrCast(*ProdImport, ctx);
    if (p.state == 1) {
        const total_usize: usize = @intCast(usize, p.total);
        if (p.phase == 0) {
            if (p.got < total_usize and p.opened) {
                var want = total_usize - p.got;
                if (want > IMPORT_CHUNK) want = IMPORT_CHUNK;
                const r = file_mod.read(&p.f, p.archive_ptr[p.got .. p.got + want]) catch {
                    p.state = 4;
                    p.err_code = 3;
                    p.rate_bps = 0;
                    prodImportCleanup(p);
                    fillImportStatus(p, st);
                    return;
                };
                p.rate_bps = @intCast(u32, r);
                p.got += r;
                if (r == 0 and p.got < total_usize) {
                    p.state = 4;
                    p.err_code = 3;
                    prodImportCleanup(p);
                    fillImportStatus(p, st);
                    return;
                }
                if (p.got < total_usize) {
                    fillImportStatus(p, st);
                    return;
                }
            }
            if (p.opened) {
                file_mod.close(&p.f);
                p.opened = false;
            }
            p.phase = 1;
            p.rate_bps = 0;
            fillImportStatus(p, st);
            return;
        }
        if (p.phase == 1) {
            arena_mod.reset(p.arena);
            const res = library.importBytes(p.arena, g_base_buf[0..g_base_len], p.archive_ptr[0..total_usize]) catch |e| {
                p.state = 4;
                p.err_code = mapImportErr(e);
                p.rate_bps = 0;
                prodImportCleanup(p);
                fillImportStatus(p, st);
                return;
            };
            p.id_len = @intCast(u8, res.id.len);
            if (p.id_len > 32) p.id_len = 32;
            var i: usize = 0;
            while (i < @intCast(usize, p.id_len)) : (i += 1) p.id_buf[i] = res.id[i];
            p.state = 2;
            p.phase = 2;
            p.rate_bps = 0;
            prodImportCleanup(p);
        }
    }
    fillImportStatus(p, st);
}

fn prodImportCancel(ctx: *void) void {
    const p: *ProdImport = @ptrCast(*ProdImport, ctx);
    prodImportCleanup(p);
    p.phase = 0;
    p.state = 3;
}

fn uiCycleTheme(ctx: *void) bool {
    if (@isWindows()) {
        const st: *app.State = @ptrCast(*app.State, ctx);
        const ad: *ui_gfx.Adapter = @ptrCast(*ui_gfx.Adapter, g_ui_adapter_ptr);
        const cur = ui_gfx.getTheme(ad);
        const next: gfx.Theme = if (cur == .white) .solarized else .white;
        if (!ui_gfx.setTheme(ad, &st.ui, next)) return false;
        return true;
    }
    return false;
}

fn runUi() i32 {
    if (!@isWindows()) return EXIT_USAGE;
    if (!ensureGpa()) return EXIT_LOCAL;
    const work_ptr = std.gpa.gpaAlloc(&g_gpa, app.PRODUCTION_WORK_ARENA_BYTES, 8) orelse return EXIT_LOCAL;
    const work_slice = work_ptr[0..app.PRODUCTION_WORK_ARENA_BYTES];
    var work_arena = arena_mod.init(work_slice);
    var gptr = gfx.gfxOpen("z98epub", 100, 40) catch {
        _ = std.gpa.gpaFree(&g_gpa, work_ptr);
        return 3;
    };
    var adapter: ui_gfx.Adapter = undefined;
    ui_gfx.init(&adapter, gptr);
    g_ui_adapter_ptr = @ptrCast(*void, &adapter);
    var settings = ui_gfx.defaultSettings();
    _ = ui_gfx.loadSettings(ui_gfx.SETTINGS_PATH, &settings);
    initProdImport(&work_arena);
    app.initState(&g_reader_state, &work_arena, ui_gfx.backend(&adapter), g_base_buf[0..g_base_len]);
    const ops = app.ImportOps{
        .ctx = @ptrCast(*void, &g_prodimp),
        .start_fn = prodImportStart,
        .poll_fn = prodImportPoll,
        .cancel_fn = prodImportCancel,
    };
    app.setImportOps(&g_reader_state, ops);
    app.setThemeCycle(&g_reader_state, @ptrCast(*void, &g_reader_state), uiCycleTheme);
    _ = ui_gfx.setTheme(&adapter, &g_reader_state.ui, settings.theme);
    ui.prepareLayout(&g_reader_state);
    _ = ui_gfx.drawFrame(&adapter, &g_reader_state.ui, time_mod.ticksMs());
    while (!g_reader_state.quit_requested) {
        var raw: gfx.Event = undefined;
        if (!gfx.gfxPollEvent(gptr, &raw)) {
            if (!gfx.gfxWaitEvent(gptr, 100)) {
                const now = time_mod.ticksMs();
                var tev = ui_replay.baseEvent(now);
                tev.kind = .timer;
                _ = app.handleEvent(&g_reader_state, &tev);
                ui.prepareLayout(&g_reader_state);
                _ = ui_gfx.drawFrame(&adapter, &g_reader_state.ui, time_mod.ticksMs());
                continue;
            }
            if (!gfx.gfxPollEvent(gptr, &raw)) continue;
        }
        if (raw.kind == .close) {
            app.shutdown(&g_reader_state);
            break;
        }
        const now = time_mod.ticksMs();
        var ev = ui_replay.mapGfxEvent(&raw, now);
        if (raw.kind == .resize) {
            const geom = ui_gfx.fitGrid(gptr, ev.cols, ev.rows);
            ev.cols = geom.cols;
            ev.rows = geom.rows;
        }
        _ = app.handleEvent(&g_reader_state, &ev);
        ui.prepareLayout(&g_reader_state);
        _ = ui_gfx.drawFrame(&adapter, &g_reader_state.ui, time_mod.ticksMs());
    }
    prodImportCleanup(&g_prodimp);
    ui_gfx.close(&adapter);
    gfx.gfxClose(gptr);
    _ = std.gpa.gpaFree(&g_gpa, work_ptr);
    return EXIT_OK;
}

pub fn main(argc: i32, argv: [*][*]u8) void {
    std.os.initArgs(argc, argv);
    setBase();
    common_boot.setCrashPaths(g_base_buf[0..g_base_len], g_crash_dmp[0..], &g_crash_dmp_len, g_crash_log[0..], &g_crash_log_len);
    std.debug.setTrapHandler(crashHandler);
    const ac = std.os.argc();
    if (ac == 2 and common_cli.eq(std.os.argv(1), "ui")) {
        if (@isWindows()) {
            const rc_ui = runUi();
            std.os.exit(rc_ui);
        }
        prodErr(nullVoid(), "z98epub: ui requires Windows\n");
        std.os.exit(EXIT_USAGE);
    }
    if (ac != 3 or !common_cli.eq(std.os.argv(1), "--import") or std.os.argv(2).len == 0) {
        usageExit();
    }
    const rc = runImport(std.os.argv(2));
    std.os.exit(rc);
}
