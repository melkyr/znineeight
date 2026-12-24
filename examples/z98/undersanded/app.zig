// app.zig — UNDERSANDED M1 shared skeleton (spec §26/§32/§33, G15 scaffold).
//
// One implementation, two thin entries:
//   main.zig          GUI   (WINDOWS_GUI, gfxOpen window titled UNDERSANDED)
//   main_console.zig  CUI   (WINDOWS_CUI, gfxOpenMemory + stdout, no window)
//
// The skeleton proves the platform plumbing before any game code exists:
//   * init args/env
//   * install the trap handler with a PRE-ALLOCATED backtrace buffer
//     (no allocation inside the handler, spec §33)
//   * resolve the exe dir and the writable data dir (paths.zig)
//   * read sample.txt from the exe dir (installed content, spec §32)
//   * write probe_out.txt into the writable dir
//   * draw one line of text on the given surface
//   * exit 0
//
// Direct imports only (no std barrel): the compile graph stays small.

const gfx = @import("std_gfx.zig");
const gfx_px = @import("std_gfx_px.zig");
const io = @import("std_io.zig");
const os = @import("std_os.zig");
const debug = @import("std_debug.zig");
const arena_mod = @import("std_arena.zig");
const buf_mod = @import("std_buf.zig");
const file_mod = @import("std_file.zig");
const paths = @import("paths.zig");
const def = @import("def.zig");
const data = @import("data.zig");
const content_boot = @import("content_boot.zig");
const game = @import("game.zig");
const nav = @import("nav.zig");
const loop_gfx = @import("loop_gfx.zig");
const assets = @import("assets.zig");
const audio = @import("audio.zig");
const persist = @import("persist.zig");
const frame = @import("frame_gfx.zig");
const render = @import("render_term.zig");
const perf = @import("perf.zig");
const time_mod = @import("std_time.zig");
const metrics = @import("../common/present_metrics.zig");
const bsupport = @import("bench_support.zig");
const under_diag = @import("under_diag.zig");

const PATH_MAX: usize = 512;
const ARENA_SIZE: usize = 256 * 1024;
const BT_CAP: usize = 4096;
const LINE: []const u8 = "UNDERSANDED M1: skeleton OK";
const CRASH_BUF_MAX: usize = 8192;
const MODULE_PATH_MAX: usize = 512;
const STACK_WORDS_MAX: usize = 8;
const BT_FRAMES_MAX: usize = 8;
const SEM_NOGPFAULTERRORBOX: u32 = 0x0002;
const MEM_COMMIT: u32 = 0x1000;
const PAGE_GUARD: u32 = 0x100;

// Win32 SEH/exception mirrors (i386 winnt.h layout). Pure kernel32 APIs:
// no CRT, heap, or extra DLL imports. EXCEPTION_RECORD is 80 bytes;
// Win32Context CONTEXT offsets: Eax=176, Ebp=180, Eip=184, EFlags=192,
// Esp=196; MEMORY_BASIC_INFORMATION is 28 bytes on i386.
const EXCEPTION_RECORD = struct {
    ExceptionCode: u32,
    ExceptionFlags: u32,
    ExceptionRecord: *void,
    ExceptionAddress: *void,
    NumberParameters: u32,
    ExceptionInformation: [15]u32,
};

const Win32Context = struct {
    ContextFlags: u32,
    Dr0: u32,
    Dr1: u32,
    Dr2: u32,
    Dr3: u32,
    Dr6: u32,
    Dr7: u32,
    FloatSave: [112]u8,
    SegGs: u32,
    SegFs: u32,
    SegEs: u32,
    SegDs: u32,
    Edi: u32,
    Esi: u32,
    Ebx: u32,
    Edx: u32,
    Ecx: u32,
    Eax: u32,
    Ebp: u32,
    Eip: u32,
    SegCs: u32,
    EFlags: u32,
    Esp: u32,
    SegSs: u32,
};

const EXCEPTION_POINTERS = struct {
    record: *EXCEPTION_RECORD,
    context: *Win32Context,
};

const MEMORY_BASIC_INFORMATION = struct {
    BaseAddress: *void,
    AllocationBase: *void,
    AllocationProtect: u32,
    RegionSize: usize,
    State: u32,
    Protect: u32,
    Type: u32,
};

const CrashFilter = extern "stdcall" fn(ep: *EXCEPTION_POINTERS) u32;

extern "stdcall" fn SetErrorMode(mode: u32) u32;
extern "stdcall" fn SetUnhandledExceptionFilter(filter: CrashFilter) *void;
extern "stdcall" fn VirtualQuery(addr: *void, mbi: *MEMORY_BASIC_INFORMATION, size: usize) usize;
extern "stdcall" fn GetModuleFileNameA(hModule: *void, lpFilename: [*]u8, nSize: u32) u32;
extern "stdcall" fn GetCurrentProcess() *void;
extern "stdcall" fn TerminateProcess(hProcess: *void, code: u32) i32;
extern "stdcall" fn ExitProcess(code: u32) void;

var g_arena_buf: [ARENA_SIZE]u8 = undefined;
var g_arena: arena_mod.Arena = undefined;
var g_bt_buf: buf_mod.Buf = undefined;

var g_crash_dmp: [PATH_MAX]u8 = undefined;
var g_crash_dmp_len: usize = 0;
var g_crash_log: [PATH_MAX]u8 = undefined;
var g_crash_log_len: usize = 0;

fn underDiagEnabled() bool {
    return under_diag.enabled();
}

pub fn underDiagMarker(label: []const u8) void {
    under_diag.marker(label);
    if (underDiagEnabled()) installCrashDiag();
}

fn appendCrashChar(out: []u8, pos: *usize, c: u8) void {
    if (pos.* >= out.len) return;
    out[pos.*] = c;
    pos.* += 1;
}

fn appendCrashSlice(out: []u8, pos: *usize, s: []const u8) void {
    var i: usize = 0;
    while (i < s.len) : (i += 1) {
        appendCrashChar(out, pos, s[i]);
    }
}

fn crashHexChar(nib: u32) u8 {
    if (nib < 10) return @intCast(u8, @intCast(u32, '0') + nib);
    return @intCast(u8, @intCast(u32, 'a') + nib - 10);
}

fn appendCrashHex32(out: []u8, pos: *usize, v: u32) void {
    appendCrashSlice(out, pos, "0x");
    var shift: i32 = 28;
    while (shift >= 0) : (shift -= 4) {
        const nib: u32 = (v >> @intCast(u32, shift)) & 15;
        appendCrashChar(out, pos, crashHexChar(nib));
    }
}

fn appendCrashField(out: []u8, pos: *usize, name: []const u8, v: u32) void {
    appendCrashSlice(out, pos, name);
    appendCrashChar(out, pos, '=');
    appendCrashHex32(out, pos, v);
    appendCrashChar(out, pos, '\n');
}

fn crashProtectReadable(prot: u32) bool {
    if ((prot & PAGE_GUARD) != 0) return false;
    const low = prot & 255;
    return low == 2 or low == 4 or low == 8 or low == 0x20 or low == 0x40 or low == 0x80;
}

fn crashReadU32(addr: u32, value: *u32) bool {
    if (addr > 0xFFFFFFFB) return false;
    var mbi: MEMORY_BASIC_INFORMATION = undefined;
    if (VirtualQuery(@intToPtr(*void, @intCast(usize, addr)), &mbi, @sizeOf(MEMORY_BASIC_INFORMATION)) == 0) return false;
    if (mbi.State != MEM_COMMIT or !crashProtectReadable(mbi.Protect)) return false;
    const base: usize = @ptrToInt(mbi.BaseAddress);
    const end: usize = base +% mbi.RegionSize;
    const a: usize = @intCast(usize, addr);
    if (end <= base or a < base or a >= end or end - a < 4) return false;
    const p: [*]const u32 = @intToPtr([*]const u32, a);
    value.* = p[0];
    return true;
}

fn appendCrashBtFrame(out: []u8, pos: *usize, digit: u8, ret_addr: u32) void {
    var bt_module_buf: [MODULE_PATH_MAX]u8 = undefined;
    var bt_module_path: []const u8 = "?";
    var bt_base: u32 = 0;
    var bt_offset: u32 = 0;
    var bmbi: MEMORY_BASIC_INFORMATION = undefined;
    if (VirtualQuery(@intToPtr(*void, @intCast(usize, ret_addr)), &bmbi, @sizeOf(MEMORY_BASIC_INFORMATION)) != 0) {
        if (@ptrToInt(bmbi.AllocationBase) != 0) {
            const n = GetModuleFileNameA(bmbi.AllocationBase, &bt_module_buf[0], @intCast(u32, bt_module_buf.len));
            if (n != 0 and @intCast(usize, n) < bt_module_buf.len) {
                bt_module_path = bt_module_buf[0..@intCast(usize, n)];
                bt_base = @intCast(u32, @ptrToInt(bmbi.AllocationBase));
                bt_offset = ret_addr -% bt_base;
            }
        }
    }
    appendCrashSlice(out, pos, "bt");
    appendCrashChar(out, pos, digit);
    appendCrashChar(out, pos, '=');
    appendCrashHex32(out, pos, ret_addr);
    appendCrashSlice(out, pos, " base=");
    appendCrashHex32(out, pos, bt_base);
    appendCrashSlice(out, pos, " off=");
    appendCrashHex32(out, pos, bt_offset);
    appendCrashSlice(out, pos, " module=");
    appendCrashSlice(out, pos, bt_module_path);
    appendCrashChar(out, pos, '\n');
}

// Crash logger body. Everything is stack/bounded: no heap, CRT, threads, or
// extra DLLs. A secondary fault is avoided by confirming ESP and each EBP
// frame-chain read are committed and readable with VirtualQuery first.
fn writeCrashDiag(ep: *EXCEPTION_POINTERS) void {
    const rec = ep.record;
    const ctx = ep.context;
    const fault_u32: u32 = @intCast(u32, @ptrToInt(rec.ExceptionAddress));

    var module_buf: [MODULE_PATH_MAX]u8 = undefined;
    var module_path: []const u8 = "?";
    var module_base: u32 = 0;
    var module_offset: u32 = 0;
    var mbi: MEMORY_BASIC_INFORMATION = undefined;
    if (VirtualQuery(rec.ExceptionAddress, &mbi, @sizeOf(MEMORY_BASIC_INFORMATION)) != 0) {
        if (@ptrToInt(mbi.AllocationBase) != 0) {
            const n = GetModuleFileNameA(mbi.AllocationBase, &module_buf[0], @intCast(u32, module_buf.len));
            if (n != 0 and @intCast(usize, n) < module_buf.len) {
                module_path = module_buf[0..@intCast(usize, n)];
                module_base = @intCast(u32, @ptrToInt(mbi.AllocationBase));
                module_offset = fault_u32 -% module_base;
            }
        }
    }

    var stack_words: [STACK_WORDS_MAX]u32 = undefined;
    var stack_count: usize = 0;
    const sp: usize = @intCast(usize, ctx.Esp);
    var smbi: MEMORY_BASIC_INFORMATION = undefined;
    if (VirtualQuery(@intToPtr(*void, sp), &smbi, @sizeOf(MEMORY_BASIC_INFORMATION)) != 0) {
        if (smbi.State == MEM_COMMIT and crashProtectReadable(smbi.Protect)) {
            const base: usize = @ptrToInt(smbi.BaseAddress);
            const end: usize = base +% smbi.RegionSize;
            if (end > base and sp >= base and sp < end) {
                const avail: usize = end - sp;
                var cnt: usize = avail / 4;
                if (cnt > STACK_WORDS_MAX) cnt = STACK_WORDS_MAX;
                const p: [*]const u32 = @intToPtr([*]const u32, sp);
                while (stack_count < cnt) : (stack_count += 1) {
                    stack_words[stack_count] = p[stack_count];
                }
            }
        }
    }

    var out: [CRASH_BUF_MAX]u8 = undefined;
    var pos: usize = 0;
    appendCrashField(out[0..], &pos, "exception", rec.ExceptionCode);
    appendCrashField(out[0..], &pos, "address", fault_u32);
    appendCrashField(out[0..], &pos, "eip", ctx.Eip);
    appendCrashField(out[0..], &pos, "esp", ctx.Esp);
    appendCrashField(out[0..], &pos, "ebp", ctx.Ebp);
    appendCrashField(out[0..], &pos, "eflags", ctx.EFlags);
    appendCrashField(out[0..], &pos, "eax", ctx.Eax);
    appendCrashField(out[0..], &pos, "ebx", ctx.Ebx);
    appendCrashField(out[0..], &pos, "ecx", ctx.Ecx);
    appendCrashField(out[0..], &pos, "edx", ctx.Edx);
    appendCrashField(out[0..], &pos, "esi", ctx.Esi);
    appendCrashField(out[0..], &pos, "edi", ctx.Edi);
    appendCrashField(out[0..], &pos, "module_base", module_base);
    appendCrashField(out[0..], &pos, "module_offset", module_offset);
    appendCrashSlice(out[0..], &pos, "module=");
    appendCrashSlice(out[0..], &pos, module_path);
    appendCrashChar(out[0..], &pos, '\n');
    appendCrashSlice(out[0..], &pos, "stack=");
    if (stack_count == 0) {
        appendCrashChar(out[0..], &pos, '?');
    } else {
        var si: usize = 0;
        while (si < stack_count) : (si += 1) {
            if (si != 0) appendCrashChar(out[0..], &pos, ' ');
            appendCrashHex32(out[0..], &pos, stack_words[si]);
        }
    }
    appendCrashChar(out[0..], &pos, '\n');
    var walk_ebp: u32 = ctx.Ebp;
    var frame_i: usize = 0;
    while (frame_i < BT_FRAMES_MAX) : (frame_i += 1) {
        if (walk_ebp == 0 or walk_ebp > 0xFFFFFFFB) break;
        var next_ebp: u32 = 0;
        var ret_addr: u32 = 0;
        if (!crashReadU32(walk_ebp, &next_ebp)) break;
        if (!crashReadU32(walk_ebp + 4, &ret_addr)) break;
        if (ret_addr == 0) break;
        const digit: u8 = @intCast(u8, @intCast(u32, '0') + @intCast(u32, frame_i));
        appendCrashBtFrame(out[0..], &pos, digit, ret_addr);
        if (next_ebp == 0 or next_ebp <= walk_ebp) break;
        walk_ebp = next_ebp;
    }
    file_mod.writeAll("under_crash.txt", out[0..pos]) catch {};
}

pub fn installCrashDiag() void {
    if (!underDiagEnabled()) return;
    _ = SetErrorMode(SEM_NOGPFAULTERRORBOX);
    _ = SetUnhandledExceptionFilter(crashFilter);
}

extern "stdcall" fn crashFilter(ep: *EXCEPTION_POINTERS) u32 {
    writeCrashDiag(ep);
    _ = TerminateProcess(GetCurrentProcess(), 1);
    ExitProcess(1);
    while (true) {}
    return 0;
}

// Fatal trap handler. Everything it touches is pre-allocated at startup:
// the arena/Buf for crash.log and the crash.* path strings. No allocation and
// no path resolution happen here (spec §33).
fn onTrap(ctx: *debug.TrapContext) void {
    debug.writeCoreDump(ctx, g_crash_dmp[0..g_crash_dmp_len]) catch {};
    buf_mod.clear(&g_bt_buf);
    debug.backtraceLimited(ctx, &g_bt_buf, 1024) catch {};
    file_mod.writeAll(g_crash_log[0..g_crash_log_len], buf_mod.slice(&g_bt_buf)) catch {};

    var msg: []const u8 = "UNDERSANDED: fatal trap; crash files written\n";
    @stderrWrite(msg.ptr, msg.len);
}

fn installTrap(writable_dir: []const u8) void {
    g_arena = arena_mod.init(g_arena_buf[0..]);
    g_bt_buf = buf_mod.initCapacity(&g_arena, BT_CAP) catch buf_mod.init(&g_arena);

    if (paths.join(writable_dir, "crash.dmp", g_crash_dmp[0..])) |p| {
        g_crash_dmp_len = p.len;
    }
    if (paths.join(writable_dir, "crash.log", g_crash_log[0..])) |p| {
        g_crash_log_len = p.len;
    }
    debug.setTrapHandler(onTrap);
}

fn hasArg(name: []const u8) bool {
    const nargs = os.argc();
    var i: usize = 1;
    while (i < nargs) : (i += 1) {
        const a = os.argv(i);
        if (a.len != name.len) continue;
        var same = true;
        var k: usize = 0;
        while (k < a.len) : (k += 1) {
            if (a[k] != name[k]) {
                same = false;
                break;
            }
        }
        if (same) return true;
    }
    return false;
}

fn fail(console_mode: bool, msg: []const u8) void {
    @stderrWrite(msg.ptr, msg.len);
    @stderrWrite("\n", 1);
    if (console_mode) {
        io.write(msg);
        io.write("\n");
    }
    os.exit(1);
}


pub fn runPresentBench(g: *gfx.Gfx, argc: i32, argv: [*][*]u8) void {
    underDiagMarker("bench_entry");
    os.initArgs(argc, argv);
    const opt = bsupport.benchParse(argc, argv);
    underDiagMarker("bench_after_parse");
    if (!bsupport.eqSlice(opt.mode, "legacy")
        and !bsupport.eqSlice(opt.mode, "shared")) {
        bsupport.benchDie("undersanded: --mode must be legacy or shared");
    }
    if (!bsupport.benchPresenterValid(opt.presenter)) {
        bsupport.benchDie("undersanded: --presenter must be auto|gdi|glyph|memory|d3d7");
    }
    var scenarios: [2]metrics.Scenario = undefined;
    var n: usize = 0;
    if (bsupport.eqSlice(opt.scenario, "all")) {
        scenarios[0] = .cell_typing;
        scenarios[1] = .cell_full;
        n = 2;
    } else if (bsupport.eqSlice(opt.scenario, "cell_typing")) {
        scenarios[0] = .cell_typing;
        n = 1;
    } else if (bsupport.eqSlice(opt.scenario, "cell_full")) {
        scenarios[0] = .cell_full;
        n = 1;
    } else {
        bsupport.benchDie("undersanded: unsupported --scenario (use cell_typing, cell_full, all)");
    }

    var exe_buf: [PATH_MAX]u8 = undefined;
    const exe_dir = paths.resolveDataDir(exe_buf[0..]);
    _ = paths.probeWritable(exe_dir);
    var writable_buf: [PATH_MAX]u8 = undefined;
    const writable_dir = paths.dataDirOrFallback(writable_buf[0..]);
    installTrap(writable_dir);
    underDiagMarker("bench_after_installTrap");

    const boot = content_boot.loadFromDir(&g_arena, &data.g_tables, exe_dir);
    switch (boot.result) {
        content_boot.BootResult.Loaded => {},
        content_boot.BootResult.Missing => {
            content_boot.writeFailure(false, def.MSG_MISSING);
            os.exit(1);
            return;
        },
        content_boot.BootResult.Damaged => {
            var msg_buf: [80]u8 = undefined;
            content_boot.writeFailure(false, content_boot.damagedText(boot.line, msg_buf[0..]));
            os.exit(1);
            return;
        },
        else => {},
    }
    underDiagMarker("bench_after_content_boot");
    _ = assets.loadFromExeDir(exe_dir);
    _ = gfx.gfxSetTheme(g, gfx.Theme.dark);
    underDiagMarker("bench_after_assets_theme");
    const mem_bytes: u64 = @intCast(u64, g_arena.used);
    var p_attach: ?*gfx_px.Gfx = gfx_px.gfxPxAttach(g);
    underDiagMarker("bench_after_gfxPxAttach");

    underDiagMarker("bench_before_scenario_loop");
    var idx: usize = 0;
    while (idx < n) : (idx += 1) {
        const sc = scenarios[idx];
        var gs: def.GameState = undefined;
        var st = nav.initState();
        var pp: perf.Perf = undefined;
        perf.reset(&pp);
        var p_opt: ?*gfx_px.Gfx = p_attach;
        frame.resetFrameState();
        var lcells: u32 = 0;
        var lruns: u32 = 0;
        var lfills: u32 = 0;
        var prev_notice_buf: [24]u8 = undefined;
        var prev_notice_len: usize = 0;

        if (sc == .cell_full) {
            underDiagMarker("bench_scenario_cell_full_enter");
            game.newGame(&gs);
            game.startFight(&gs, 0);
        } else {
            underDiagMarker("bench_scenario_cell_typing_enter");
            game.newGame(&gs);
            gs.screen = def.NAV_DOCK;
            nav.refreshMenuOptions(&st, writable_dir);
            var nb0: [24]u8 = undefined;
            const notice0 = bsupport.benchNotice(nb0[0..], 0);
            prev_notice_len = notice0.len;
            var cp: usize = 0;
            while (cp < notice0.len) : (cp += 1) prev_notice_buf[cp] = notice0[cp];
            underDiagMarker("bench_cell_typing_pre_first_sceneDraw");
            p_opt = frame.sceneDraw(&pp, g, &gs, p_opt, &st, notice0, false);
            underDiagMarker("bench_cell_typing_post_first_sceneDraw");
        }

        frame.benchBegin();
        const freq = time_mod.highResFreq();
        const total_start = time_mod.highRes();
        var scene_us: u64 = 0;
        var f: u32 = 0;
        while (f < opt.frames) : (f += 1) {
            if (sc == .cell_full) {
                frame.resetFrameState();
                const t0 = time_mod.highRes();
                if (f == 0) underDiagMarker("bench_cell_full_pre_first_sceneDraw");
                p_opt = frame.sceneDraw(&pp, g, &gs, p_opt, &st, "", false);
                if (f == 0) underDiagMarker("bench_cell_full_post_first_sceneDraw");
                const t1 = time_mod.highRes();
                scene_us += metrics.ticksToUs(t1 - t0, freq);
                lcells += @intCast(u32, render.COLS * render.ROWS);
                lruns += @intCast(u32, render.ROWS);
                lfills += 1;
            } else {
                var nb: [24]u8 = undefined;
                const notice = bsupport.benchNotice(nb[0..], f + 1);
                const t0 = time_mod.highRes();
                p_opt = frame.sceneDraw(&pp, g, &gs, p_opt, &st, notice, false);
                const t1 = time_mod.highRes();
                scene_us += metrics.ticksToUs(t1 - t0, freq);
                var dc: u32 = 0;
                var dr: u32 = 0;
                bsupport.benchNoticeDiff(prev_notice_buf[0..prev_notice_len], notice, &dc, &dr);
                lcells += dc;
                lruns += dr;
                if (dc > 0) lfills += 1;
                var cp: usize = 0;
                while (cp < notice.len) : (cp += 1) prev_notice_buf[cp] = notice[cp];
                prev_notice_len = notice.len;
            }
        }
        const total_end = time_mod.highRes();
        var bench_presents: u32 = 0;
        var bench_present_us: u64 = 0;
        frame.benchEnd(&bench_presents, &bench_present_us);
        const presenter = frame.presenterName(g, p_opt);
        var fallback = frame.presenterFallback(g, p_opt);
        if (p_opt == null and p_attach != null) fallback = true;
        var sample = metrics.Sample{
            .mode = opt.mode,
            .scenario = metrics.scenarioName(sc),
            .app = "undersanded",
            .hardware = opt.hardware,
            .presenter = presenter,
            .fallback = fallback,
            .cells = lcells,
            .runs = lruns,
            .presents = bench_presents,
            .skips = 0,
            .glyph_blits = 0,
            .glyph_hits = 0,
            .glyph_misses = 0,
            .fills = lfills,
            .scroll_us = 0,
            .paint_us = 0,
            .present_us = bench_present_us,
            .total_us = metrics.ticksToUs(total_end - total_start, freq),
            .mem_bytes = mem_bytes,
        };
        if (scene_us > bench_present_us) {
            sample.paint_us = scene_us - bench_present_us;
        }

        if (opt.verify) {
            if (sample.presents == 0) {
                io.write("undersanded: VERIFY FAIL active zero presents\n");
                os.exit(1);
                return;
            }
            var pst: gfx_px.PresenterStats = undefined;
            frame.presenterStats(g, p_opt, &pst);
            if (pst.presents == 0) {
                io.write("undersanded: VERIFY FAIL presenter stats zero presents\n");
                os.exit(1);
                return;
            }
            const pixel_presented = p_opt != null and !frame.lastPresentIsCell();
            if (pixel_presented) {
                if (p_opt) |pxp| {
                    if (pxp.opaque.damage_count != 0) {
                        io.write("undersanded: VERIFY FAIL pending pixel damage\n");
                        os.exit(1);
                        return;
                    }
                    if (gfx_px.gfxPxNeedsFullRepaint(pxp)) {
                        io.write("undersanded: VERIFY FAIL pixel full repaint uncleared\n");
                        os.exit(1);
                        return;
                    }
                }
            }
            if (sc == .cell_typing and opt.frames == 30) {
                var h: u32 = 0;
                var want: u32 = 0;
                if (pixel_presented) {
                    if (p_opt) |pxp| h = bsupport.benchSurfaceHash(pxp);
                    want = bsupport.UNDER_BENCH_HASH_TYPING;
                } else {
                    h = metrics.hashBytes(gfx.gfxDumpGrid(g));
                    want = bsupport.UNDER_BENCH_HASH_CELL_TYPING;
                }
                if (h != want) {
                    io.write("undersanded: VERIFY FAIL scenario=cell_typing hash=");
                    bsupport.benchWriteHash(h);
                    io.write("\n");
                    os.exit(1);
                    return;
                }
            }
            if (sc == .cell_full and opt.frames == 30) {
                var h: u32 = 0;
                var want: u32 = 0;
                if (pixel_presented) {
                    if (p_opt) |pxp| h = bsupport.benchSurfaceHash(pxp);
                    want = bsupport.UNDER_BENCH_HASH_FULL;
                } else {
                    h = metrics.hashBytes(gfx.gfxDumpGrid(g));
                    want = bsupport.UNDER_BENCH_HASH_CELL_FULL;
                }
                if (h != want) {
                    io.write("undersanded: VERIFY FAIL scenario=cell_full hash=");
                    bsupport.benchWriteHash(h);
                    io.write("\n");
                    os.exit(1);
                    return;
                }
            }
        }
        var lbuf: [1024]u8 = undefined;
        var line: []const u8 = "";
        underDiagMarker("bench_before_formatLine");
        if (metrics.formatLine(&sample, lbuf[0..])) |l| {
            line = l;
        } else {
            bsupport.benchDie("undersanded: formatLine failed");
            return;
        }
        underDiagMarker("bench_after_formatLine");
        io.write(line);
        io.write("\n");
        underDiagMarker("bench_after_write");
    }
    if (p_attach) |ppx| gfx_px.gfxPxClose(ppx);
}

pub fn run(g: *gfx.Gfx, argc: i32, argv: [*][*]u8, console_mode: bool) void {
    runMode(g, argc, argv, console_mode, false);
}

// Console entry: same init/probe path as `run`, then the playable text fight
// instead of the M1 skeleton surface. The GUI entry stays on `run`.
pub fn runConsoleFight(g: *gfx.Gfx, argc: i32, argv: [*][*]u8) void {
    runMode(g, argc, argv, true, true);
}

fn runMode(g: *gfx.Gfx, argc: i32, argv: [*][*]u8, console_mode: bool, fight_mode: bool) void {
    os.initArgs(argc, argv);

    // Exe dir = installed content (sample.txt). Writability is probed on the
    // exe dir; the writable dir is the exe dir when writable, else the temp
    // fallback (paths.dataDirOrFallback).
    var exe_buf: [PATH_MAX]u8 = undefined;
    const exe_dir = paths.resolveDataDir(exe_buf[0..]);
    const exe_writable = paths.probeWritable(exe_dir);

    var writable_buf: [PATH_MAX]u8 = undefined;
    const writable_dir = paths.dataDirOrFallback(writable_buf[0..]);

    installTrap(writable_dir);

    const boot = content_boot.loadFromDir(&g_arena, &data.g_tables, exe_dir);
    switch (boot.result) {
        content_boot.BootResult.Loaded => {},
        content_boot.BootResult.Missing => {
            content_boot.writeFailure(console_mode, def.MSG_MISSING);
            os.exit(1);
            return;
        },
        content_boot.BootResult.Damaged => {
            var msg_buf: [80]u8 = undefined;
            content_boot.writeFailure(console_mode, content_boot.damagedText(boot.line, msg_buf[0..]));
            os.exit(1);
            return;
        },
        else => {},
    }

    var sample_buf: [PATH_MAX]u8 = undefined;
    const sample_path = paths.join(exe_dir, "sample.txt", sample_buf[0..]) orelse {
        fail(console_mode, "UNDERSANDED: sample path too long");
        return;
    };
    const sample = file_mod.readAll(&g_arena, sample_path) catch {
        fail(console_mode, "UNDERSANDED: sample.txt missing beside the exe");
        return;
    };

    var out_buf: [PATH_MAX]u8 = undefined;
    const out_path = paths.join(writable_dir, "probe_out.txt", out_buf[0..]) orelse {
        fail(console_mode, "UNDERSANDED: probe_out path too long");
        return;
    };
    file_mod.writeAll(out_path, sample) catch {
        fail(console_mode, "UNDERSANDED: probe_out.txt write failed");
        return;
    };

    frame.drawSkeletonLine(g, LINE);

    if (console_mode) {
        io.write("UNDERSANDED console mode (gfxOpenMemory, no window)\n");
        io.write("exe_dir=");
        io.write(exe_dir);
        if (exe_writable) {
            io.write(" (writable)\n");
        } else {
            io.write(" (read-only)\n");
        }
        io.write("writable_dir=");
        io.write(writable_dir);
        io.write("\nprobe_out=");
        io.write(out_path);
        io.write("\nsurface: ");
        io.write(LINE);
        io.write("\nsample: ");
        io.write(sample);
    }

    if (fight_mode) {
        var s: def.GameState = undefined;
        game.newGame(&s);
        nav.navRun(&s);
        return;
    }

    if (!console_mode) {
        // GUI: one window for the session. px attach is attempted once; null
        // (or a <16bpp refusal inside attach) means every screen stays cell.
        const perf_on = hasArg("--perf");
        if (perf_on) loop_gfx.perfReset();

        // M16/P45: dark game window before the first boot draw. Cell mode stays
        // as the <16bpp/px-failure fallback, now on the dark palette too.
        _ = gfx.gfxSetTheme(g, gfx.Theme.dark);

        if (!assets.loadFromExeDir(exe_dir)) {
            persist.logError(writable_dir, "assets: unavailable; art placeholder fallback");
        }

        audio.start(exe_dir, writable_dir, gfx.gfxNativeState(g).hwnd);

        var s: def.GameState = undefined;
        var p: ?*gfx_px.Gfx = gfx_px.gfxPxAttach(g);
        if (p == null) {
            persist.logError(writable_dir, "px: attach unavailable; cell fallback");
        }
        var p_boot: ?*gfx_px.Gfx = p;
        const reached = loop_gfx.bootGfx(g, &s, writable_dir, perf_on, p_boot, &p_boot);
        if (reached) loop_gfx.navRunGfx(&s, p_boot, perf_on);
        audio.stop();

        if (perf_on) {
            const line = loop_gfx.perfLine();
            if (line.len > 0) persist.logError(writable_dir, line);
            const idle = loop_gfx.perfIdleLine();
            if (idle.len > 0) persist.logError(writable_dir, idle);
            const split = loop_gfx.perfSplitLine();
            if (split.len > 0) persist.logError(writable_dir, split);
        }
        if (p) |pp| gfx_px.gfxPxClose(pp);
        return;
    }

    var s: def.GameState = undefined;
    if (nav.boot(&s, writable_dir)) nav.navRun(&s);
}
