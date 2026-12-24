// main.zig — z9gb entry point (P1: deterministic headless framebuffer).
//
// Pure Z98 CLI:
//   --headless            select the headless platform
//   --windowed            select the Win32 DirectDraw/DInput/DSound backend
//   --scale <1..4>        windowed integer scale (default 1)
//   --frames <n>          stop after n frames (default 0 = unlimited)
//   --fb-out <path>       write 160*144 little-endian u32 pixels (finite runs only)
//   --rom <path>          size-checked copy into the fixed 8 MiB ROM buffer
//   --audio / --no-audio  enable/disable APU output (default on Win32)
//   --turbo               skip frame pacing (run as fast as possible)
//   --cgb                 run on CGB hardware (header still selects color/DMG compat)
//   --mapkeys             capture nine keys into z9gb.ini (Win32 only)
//   --printkeys           print the active key table and exit
//   --input-debug         log raw key changes (windowed)
//
// The single `Emu` lives at module scope: its fixed ROM buffer is 8 MiB, so it
// is never a stack local or a by-value copy (the 1 MiB stack is a hard limit).

const std = @import("std");
const filemod = @import("std_file");
const emu = @import("emu.zig");
const headless = @import("platform/headless.zig");
const backend = @import("platform/backend.zig");
const input_config = @import("input_config.zig");
const common_cli = @import("../common/cli.zig");
const metrics = @import("../common/present_metrics.zig");

// Conditional module identity: only the live arm is resolved, so the Linux
// dump never sees win32.zig (or its Win32 headers/DirectX imports).
const selected_impl = if (@isWindows()) @import("platform/win32.zig") else @import("platform/headless.zig");

const FRAME_W: u32 = 160;
const FRAME_H: u32 = 144;
const FB_PIXELS: usize = 160 * 144;
const FB_BYTES: usize = FB_PIXELS * 4;

// QPC deadline formula from the P3 plan: one 70,224 T-cycle GB frame at
// 4,194,304 Hz. The spin tail is bounded to the final <= 2 ms.
const GB_CLOCK_HZ: u64 = 4194304;
const SPIN_TAIL_MS: u64 = 2;
const MAX_SPIN_READS: u32 = 4000000;
const AUDIO_BUF_SAMPLES: usize = 4096;

const VERDICT_NONE: u8 = 0;
const VERDICT_PASS: u8 = 1;
const VERDICT_FAIL: u8 = 2;

var g_emu: emu.Emu = undefined;
var g_fb_bytes: [FB_BYTES]u8;
var g_line_buf: [96]u8;
var g_line_len: usize = 0;
var g_verdict: u8 = VERDICT_NONE;
var g_audio_buf: [AUDIO_BUF_SAMPLES]i16;
var g_capture: input_config.CaptureState = undefined;

fn parseU32(s: []const u8) ?u32 {
    if (s.len == 0) return null;
    var v: u64 = 0;
    var i: usize = 0;
    while (i < s.len) : (i += 1) {
        var c: u8 = s[i];
        if (c < '0' or c > '9') return null;
        v = v * 10 + @intCast(u64, c - '0');
        if (v > 1000000000) return null;
    }
    return @intCast(u32, v);
}

fn trimEq(buf: []const u8, len: usize, want: []const u8) bool {
    var s: usize = 0;
    var e: usize = len;
    while (s < e and (buf[s] == ' ' or buf[s] == '\t')) s += 1;
    while (e > s and (buf[e - 1] == ' ' or buf[e - 1] == '\t')) e -= 1;
    if (e - s != want.len) return false;
    var i: usize = 0;
    while (i < want.len) : (i += 1) {
        if (buf[s + i] != want[i]) return false;
    }
    return true;
}

// Blargg verdicts are whole serial lines. Track the current line and latch the
// terminal `Passed`/`Passed all tests`/`Failed` so main can exit before the
// frame cap. Both the period and no-period spellings are accepted.
fn finishSerialLine() void {
    if (trimEq(g_line_buf[0..], g_line_len, "Passed") or
        trimEq(g_line_buf[0..], g_line_len, "Passed all tests.") or
        trimEq(g_line_buf[0..], g_line_len, "Passed all tests"))
    {
        g_verdict = VERDICT_PASS;
    } else if (trimEq(g_line_buf[0..], g_line_len, "Failed")) {
        g_verdict = VERDICT_FAIL;
    }
    g_line_len = 0;
}

fn feedSerial(data: []const u8) void {
    var i: usize = 0;
    while (i < data.len) : (i += 1) {
        const c: u8 = data[i];
        if (c == '\n' or c == '\r') {
            finishSerialLine();
        } else if (g_line_len < g_line_buf.len) {
            g_line_buf[g_line_len] = c;
            g_line_len += 1;
        }
    }
}

fn drainSerial() void {
    var buf: [512]u8 = undefined;
    while (true) {
        const got: usize = emu.emuTakeSerial(&g_emu, buf[0..]);
        if (got == 0) break;
        std.io.write(buf[0..got]);
        feedSerial(buf[0..got]);
    }
}

fn reportMooneye() void {
    if (!emu.emuMooneyeStopped(&g_emu)) {
        var m: []const u8 = "mooneye: TIMEOUT (no breakpoint)\n";
        std.io.write(m);
        return;
    }
    var sig: [6]u8 = undefined;
    emu.emuMooneyeSignature(&g_emu, sig[0..]);
    std.io.write("mooneye: ");
    if (emu.emuMooneyePass(&g_emu)) {
        std.io.write("PASS");
    } else {
        std.io.write("FAIL");
    }
    std.io.write(" B=");
    std.io.printInt(@intCast(i32, sig[0]));
    std.io.write(" C=");
    std.io.printInt(@intCast(i32, sig[1]));
    std.io.write(" D=");
    std.io.printInt(@intCast(i32, sig[2]));
    std.io.write(" E=");
    std.io.printInt(@intCast(i32, sig[3]));
    std.io.write(" H=");
    std.io.printInt(@intCast(i32, sig[4]));
    std.io.write(" L=");
    std.io.printInt(@intCast(i32, sig[5]));
    std.io.write("\n");
}

fn coveragePermille(tin: u32, min: u32) u32 {
    const total: u32 = tin +% min;
    if (total == 0) return 0;
    return @intCast(u32, (@as(u64, tin) * 1000) / @as(u64, total));
}

fn reportDynarecStats() void {
    if (emu.emuDynarecEnabled(&g_emu)) {
        const st: emu.DynarecStats = emu.emuDynarecStats(&g_emu);
        std.io.write("dynarec=on blocks=");
        std.io.printInt(@intCast(i32, st.blocks));
        std.io.write(" executed=");
        std.io.printInt(@intCast(i32, st.executed));
        std.io.write(" fallback=");
        std.io.printInt(@intCast(i32, st.fallback));
        std.io.write(" tinstr=");
        std.io.printInt(@intCast(i32, st.tinstr));
        std.io.write(" minstr=");
        std.io.printInt(@intCast(i32, st.minstr));
        std.io.write(" rejected=");
        std.io.printInt(@intCast(i32, st.rejected));
        std.io.write(" coverage=");
        std.io.printInt(@intCast(i32, coveragePermille(st.tinstr, st.minstr)));
        std.io.write("\xe2\x80\xb0\n");
        return;
    }
    std.io.write("dynarec=disabled reason=");
    if (!g_emu.cfg.dynarec) {
        std.io.write("not-requested");
    } else if (@isWindows()) {
        std.io.write("cache-alloc-failed");
    } else {
        std.io.write("unsupported-host");
    }
    std.io.write("\n");
}

// Unix epochs can exceed parseU32's frame-count cap.
fn parseI64(s: []const u8) ?i64 {
    if (s.len == 0) return null;
    var neg: bool = false;
    var i: usize = 0;
    if (s[0] == '-') {
        neg = true;
        i = 1;
        if (s.len == 1) return null;
    }
    var v: i64 = 0;
    while (i < s.len) : (i += 1) {
        const c: u8 = s[i];
        if (c < '0' or c > '9') return null;
        const d: i64 = @intCast(i64, c - '0');
        if (v > 922337203685477580 or (v == 922337203685477580 and d > 7)) return null;
        v = v * 10 + d;
    }
    if (neg) return -v;
    return v;
}

fn hexDigit(v: u8) u8 {
    const n: u8 = v & 0x0F;
    if (n < 10) return '0' + n;
    return 'A' + (n - 10);
}

fn writeHexByte(v: u8) void {
    var buf: [2]u8 = undefined;
    buf[0] = hexDigit(v >> 4);
    buf[1] = hexDigit(v);
    std.io.write(buf[0..]);
}

fn unsupportedFeature(typ: u8) []const u8 {
    if (typ == 0x05 or typ == 0x06) return "MBC2";
    if (typ >= 0x0B and typ <= 0x0D) return "MMM01";
    if (typ == 0xFC) return "Pocket Camera";
    if (typ == 0xFD) return "TAMA5";
    if (typ == 0xFE) return "HuC3";
    if (typ == 0xFF) return "HuC1";
    return "";
}

// Little-endian writers: the goldens are canonical LE regardless of host.
fn putLe32(buf: []u8, off: usize, v: u32) void {
    buf[off] = @intCast(u8, v & 0xff);
    buf[off + 1] = @intCast(u8, (v >> 8) & 0xff);
    buf[off + 2] = @intCast(u8, (v >> 16) & 0xff);
    buf[off + 3] = @intCast(u8, (v >> 24) & 0xff);
}

fn writeFramebuffer(path: []const u8) bool {
    const fb: []const u32 = emu.emuFramebuffer(&g_emu);
    var i: usize = 0;
    while (i < fb.len) : (i += 1) {
        putLe32(g_fb_bytes[0..], i * 4, fb[i]);
    }
    filemod.writeAll(path, g_fb_bytes[0..FB_BYTES]) catch return false;
    return true;
}

// Sleep while more than the 2 ms spin tail remains, then burn a bounded QPC
// spin for the last <= 2 ms. When timeBeginPeriod(1) failed, skip sleepMs and
// let the bounded spin tail alone keep the deadline. Returns as soon as the
// deadline is reached (or after MAX_SPIN_READS, so a broken counter can never
// hang the loop).
fn waitForDeadline(deadline: u64, timer_ok: bool) void {
    const freq: u64 = std.time.highResFreq();
    const tail_ticks: u64 = freq * SPIN_TAIL_MS / 1000;
    while (true) {
        const now: u64 = std.time.highRes();
        if (now >= deadline) return;
        const remaining: u64 = deadline - now;
        if (!timer_ok) break;
        if (remaining <= tail_ticks) break;
        const sleep_ticks: u64 = remaining - tail_ticks;
        var ms: u64 = sleep_ticks * 1000 / freq;
        if (ms == 0) ms = 1;
        std.time.sleepMs(@intCast(u32, ms));
    }
    var spins: u32 = 0;
    while (spins < MAX_SPIN_READS) : (spins += 1) {
        if (std.time.highRes() >= deadline) return;
    }
}

// Advance the deadline by one GB frame. If the loop is already late, drop the
// deadline to now instead of trying to catch up (no late-frame accumulation).
fn nextDeadline(deadline: u64, period_ticks: u64) u64 {
    var next: u64 = deadline + period_ticks;
    const now: u64 = std.time.highRes();
    if (now > next) next = now;
    return next;
}

// Drain the APU ring into the backend in bounded batches. A short write is
// dropped by the backend (audio never blocks the emulator); a full batch loops
// so a long host stall does not leave stale samples queued.
fn drainAudio(plat: *backend.Platform) void {
    var rounds: u32 = 0;
    while (rounds < 16) : (rounds += 1) {
        const got: usize = emu.emuAudioSamples(&g_emu, g_audio_buf[0..]);
        if (got == 0) return;
        plat.audio_fn(plat.state, g_audio_buf[0..got]);
        if (got < g_audio_buf.len) return;
    }
}

// Debug-only runtime defaults for the VK-indexed GetAsyncKeyState fallback.
// configDefaults stays the brief-pinned DIK table; this translation is used
// only when --input-debug runs on the fallback backend with no valid ini, so
// the debug table and raw logging match the actual VK image.
fn applyFallbackVkDefaults(cfg: *input_config.InputConfig) void {
    input_config.setBindingRaw(cfg, 0, 0x27);
    input_config.setBindingRaw(cfg, 1, 0x25);
    input_config.setBindingRaw(cfg, 2, 0x26);
    input_config.setBindingRaw(cfg, 3, 0x28);
    input_config.setBindingRaw(cfg, 4, 0x5A);
    input_config.setBindingRaw(cfg, 5, 0x58);
    input_config.setBindingRaw(cfg, 6, 0x08);
    input_config.setBindingRaw(cfg, 7, 0x0D);
    input_config.setBindingRaw(cfg, 8, 0x1B);
}

fn pollRawKeys(plat: *backend.Platform, out: []u8) bool {
    if (@isWindows()) {
        return selected_impl.platformPollRawKeys(plat.state, out);
    }
    _ = plat;
    _ = out;
    return false;
}

fn runMapkeys(plat: *backend.Platform, cfg: *input_config.InputConfig) bool {
    input_config.configPrintTable(cfg);
    var wi: u8 = 0;
    while (wi < 9) : (wi += 1) {
        var attempts: u8 = 0;
        var bound: bool = false;
        while (attempts < input_config.MAX_CAPTURE_RETRIES) : (attempts += 1) {
            std.io.write("Map \"");
            std.io.write(input_config.inputLabel(wi));
            std.io.write("\" button to.. ");

            var snapshot: [256]u8 = undefined;
            if (!pollRawKeys(plat, snapshot[0..])) {
                std.io.write("z9gb: raw keyboard state unavailable\n");
                return false;
            }
            input_config.captureBegin(&g_capture, snapshot[0..]);

            var captured: i32 = -1;
            var spins: u32 = 0;
            while (spins < 18000) : (spins += 1) {
                if (pollRawKeys(plat, snapshot[0..])) {
                    captured = input_config.captureStep(&g_capture, snapshot[0..]);
                    if (captured >= 0) break;
                }
                std.time.sleepMs(10);
            }
            if (captured < 0) {
                std.io.write("z9gb: no key captured for ");
                std.io.write(input_config.inputLabel(wi));
                std.io.write("\n");
                return false;
            }

            const raw: u8 = @intCast(u8, captured);
            if (input_config.isDuplicate(cfg, wi, raw)) {
                std.io.write("z9gb: key 0x");
                writeHexByte(raw);
                std.io.write(" already mapped; try again\n");
                continue;
            }
            var b = input_config.bindingAt(cfg, wi);
            b.raw = raw;
            input_config.setBinding(cfg, wi, b);
            std.io.write("0x");
            writeHexByte(raw);
            std.io.write("\n");
            bound = true;
            break;
        }
        if (!bound) {
            const d = input_config.bindingAt(cfg, wi);
            std.io.write("z9gb: keeping current binding for ");
            std.io.write(input_config.inputLabel(wi));
            std.io.write(" raw=0x");
            writeHexByte(d.raw);
            std.io.write("\n");
        }
    }
    if (!input_config.configSave(input_config.CONFIG_PATH, cfg)) {
        std.io.write("z9gb: cannot write z9gb.ini\n");
        return false;
    }
    std.io.write("z9gb: wrote z9gb.ini\n");
    return true;
}

const Z9GB_BENCH_HASH_PIXEL_SCALE: u32 = 498703813;

fn benchPresenterValid(s: []const u8) bool {
    return common_cli.eq(s, "auto") or common_cli.eq(s, "gdi") or
        common_cli.eq(s, "glyph") or common_cli.eq(s, "memory") or
        common_cli.eq(s, "d3d7");
}

fn framebufferHash() u32 {
    const fb: []const u32 = emu.emuFramebuffer(&g_emu);
    const raw: [*]const u8 = @ptrCast([*]const u8, fb.ptr);
    return metrics.hashBytes(raw[0..FB_BYTES]);
}

pub fn main(argc: i32, argv: [*][*]u8) void {
    const n: usize = @intCast(usize, argc);
    var frames: u32 = 0;
    var fb_out: []const u8 = "";
    var rom_path: []const u8 = "";
    var serial: bool = false;
    var turbo: bool = false;
    var mooneye: bool = false;
    var save: bool = false;
    var windowed: bool = false;
    var scale: u32 = 1;
    var audio: bool = true;
    var cgb: bool = false;
    var mapkeys: bool = false;
    var printkeys: bool = false;
    var input_debug: bool = false;
    var dynarec: bool = false;
    var dynarec_stats: bool = false;
    var rtc_fixed: i64 = 0;
    var have_rtc_fixed: bool = false;
    var present_bench: bool = false;
    var bench_mode: []const u8 = "legacy";
    var bench_scenario: []const u8 = "all";
    var bench_verify: bool = false;
    var bench_presenter: []const u8 = "auto";
    var i: usize = 1;
    while (i < n) : (i += 1) {
        var tok: []const u8 = common_cli.argAt(argv, i);
        if (common_cli.eq(tok, "--headless")) {
            windowed = false;
        } else if (common_cli.eq(tok, "--windowed")) {
            windowed = true;
        } else if (common_cli.eq(tok, "--scale")) {
            i += 1;
            if (i >= n) std.os.exit(1);
            if (parseU32(common_cli.argAt(argv, i))) |v| {
                scale = v;
            } else {
                std.os.exit(1);
            }
        } else if (common_cli.eq(tok, "--audio")) {
            audio = true;
        } else if (common_cli.eq(tok, "--no-audio")) {
            audio = false;
        } else if (common_cli.eq(tok, "--frames")) {
            i += 1;
            if (i >= n) std.os.exit(1);
            if (parseU32(common_cli.argAt(argv, i))) |v| {
                frames = v;
            } else {
                std.os.exit(1);
            }
        } else if (common_cli.eq(tok, "--fb-out")) {
            i += 1;
            if (i >= n) std.os.exit(1);
            fb_out = common_cli.argAt(argv, i);
        } else if (common_cli.eq(tok, "--rom")) {
            i += 1;
            if (i >= n) std.os.exit(1);
            rom_path = common_cli.argAt(argv, i);
        } else if (common_cli.eq(tok, "--cgb")) {
            cgb = true;
        } else if (common_cli.eq(tok, "--serial")) {
            serial = true;
        } else if (common_cli.eq(tok, "--turbo")) {
            turbo = true;
        } else if (common_cli.eq(tok, "--mooneye")) {
            mooneye = true;
        } else if (common_cli.eq(tok, "--dynarec")) {
            dynarec = true;
        } else if (common_cli.eq(tok, "--no-dynarec")) {
            dynarec = false;
        } else if (common_cli.eq(tok, "--dynarec-stats")) {
            dynarec_stats = true;
        } else if (common_cli.eq(tok, "--save")) {
            save = true;
        } else if (common_cli.eq(tok, "--mapkeys")) {
            mapkeys = true;
        } else if (common_cli.eq(tok, "--printkeys")) {
            printkeys = true;
        } else if (common_cli.eq(tok, "--input-debug")) {
            input_debug = true;
        } else if (common_cli.eq(tok, "--rtc-fixed")) {
            i += 1;
            if (i >= n) std.os.exit(1);
            if (parseI64(common_cli.argAt(argv, i))) |v| {
                rtc_fixed = v;
                have_rtc_fixed = true;
            } else {
                std.os.exit(1);
            }
        } else if (common_cli.eq(tok, "--present-bench")) {
            present_bench = true;
        } else if (common_cli.eq(tok, "--mode")) {
            i += 1;
            if (i >= n) std.os.exit(1);
            bench_mode = common_cli.argAt(argv, i);
        } else if (common_cli.eq(tok, "--scenario")) {
            i += 1;
            if (i >= n) std.os.exit(1);
            bench_scenario = common_cli.argAt(argv, i);
        } else if (common_cli.eq(tok, "--verify")) {
            bench_verify = true;
        } else if (common_cli.eq(tok, "--presenter")) {
            i += 1;
            if (i >= n) std.os.exit(1);
            bench_presenter = common_cli.argAt(argv, i);
        } else {
            std.os.exit(1);
        }
    }
    if (mapkeys) {
        windowed = true;
        scale = 1;
        audio = false;
    }
    if (scale < 1 or scale > 4) {
        var m: []const u8 = "z9gb: --scale must be 1..4\n";
        std.io.write(m);
        std.os.exit(1);
    }
    if (mapkeys and !@isWindows()) {
        var m: []const u8 = "z9gb: --mapkeys requires the Win32 target\n";
        std.io.write(m);
        std.os.exit(2);
    }
    if (present_bench) {
        if (!common_cli.eq(bench_mode, "legacy") and
            !common_cli.eq(bench_mode, "shared")) {
            var m: []const u8 = "z9gb: --mode must be legacy|shared\n";
            std.io.write(m);
            std.os.exit(2);
        }
        if (!common_cli.eq(bench_scenario, "pixel_scale") and
            !common_cli.eq(bench_scenario, "all")) {
            var m: []const u8 = "z9gb: unsupported --scenario (use pixel_scale or all)\n";
            std.io.write(m);
            std.os.exit(2);
        }
        if (!benchPresenterValid(bench_presenter)) {
            var m: []const u8 = "z9gb: --presenter must be auto|gdi|glyph|memory|d3d7\n";
            std.io.write(m);
            std.os.exit(2);
        }
        if (frames == 0) frames = 30;
    }

    emu.emuInit(&g_emu, emu.EmuConfig{ .cgb = cgb, .serial_log = serial, .turbo = turbo, .dynarec = dynarec });
    if (have_rtc_fixed) emu.emuSetRtcFixed(&g_emu, rtc_fixed);

    if (rom_path.len != 0) {
        emu.emuLoadRom(&g_emu, rom_path) catch |e| {
            if (e == error.RomTooLarge) {
                var m: []const u8 = "z9gb: ROM too large (max 8 MiB)\n";
                std.io.write(m);
            } else if (e == error.CgbRequired) {
                var m: []const u8 = "z9gb: CgbRequired\n";
                std.io.write(m);
            } else if (e == error.UnsupportedMbc) {
                var m: []const u8 = "z9gb: unsupported cartridge type 0x";
                std.io.write(m);
                var typ: u8 = 0;
                if (g_emu.rom_len > 0x0147) typ = g_emu.rom[0x0147];
                writeHexByte(typ);
                const name: []const u8 = unsupportedFeature(typ);
                if (name.len != 0) {
                    std.io.write(" (");
                    std.io.write(name);
                    std.io.write(")");
                }
                std.io.write("\n");
            } else {
                var m: []const u8 = "z9gb: cannot read ROM\n";
                std.io.write(m);
            }
            std.os.exit(2);
        };
        emu.emuReset(&g_emu);
    }
    emu.emuSetMooneye(&g_emu, mooneye);

    var plat: *backend.Platform = undefined;
    if (windowed) {
        if (@isWindows()) {
            plat = selected_impl.platformWin32();
        } else {
            var m: []const u8 = "z9gb: --windowed requires the Win32 target\n";
            std.io.write(m);
            std.os.exit(2);
        }
    } else {
        plat = headless.platformHeadless();
    }
    if (windowed) {
        selected_impl.platformSetAudioEnabled(audio);
    } else {
        headless.platformSetAudioEnabled(audio);
    }
    if (!plat.open_fn(plat.state, FRAME_W, FRAME_H, scale)) {
        var m: []const u8 = "z9gb: cannot open platform\n";
        std.io.write(m);
        std.os.exit(2);
    }

    var runtime_kind: u8 = input_config.KIND_FALLBACK;
    if (@isWindows()) {
        if (windowed) runtime_kind = selected_impl.platformInputBackendKind();
    }
    var key_cfg = input_config.configDefaults(runtime_kind);
    const key_status = input_config.configLoad(input_config.CONFIG_PATH, runtime_kind, &key_cfg);
    const key_warn = input_config.loadWarning(key_status);
    if (key_warn.len != 0) std.io.write(key_warn);
    if (input_debug and runtime_kind == input_config.KIND_FALLBACK and key_status != input_config.LoadStatus.loaded) {
        applyFallbackVkDefaults(&key_cfg);
    }
    if (key_status == input_config.LoadStatus.loaded or input_debug or mapkeys) {
        if (@isWindows()) {
            if (windowed) selected_impl.platformSetInputConfig(&key_cfg);
        }
    }

    if (printkeys) {
        input_config.configPrintTable(&key_cfg);
        plat.close_fn(plat.state);
        std.os.exit(0);
    }
    if (input_debug) {
        input_config.configPrintTable(&key_cfg);
        if (@isWindows()) {
            if (windowed) selected_impl.platformSetInputDebug(true);
        }
    }
    if (mapkeys) {
        if (@isWindows()) {
            const ok = runMapkeys(plat, &key_cfg);
            plat.close_fn(plat.state);
            if (ok) std.os.exit(0);
            std.os.exit(2);
        }
        plat.close_fn(plat.state);
        std.os.exit(2);
    }

    var timer_ok: bool = true;
    if (windowed) {
        timer_ok = selected_impl.platformTimerOk();
    } else {
        timer_ok = headless.platformTimerOk();
    }

    const paced: bool = windowed and !turbo;
    var period_ticks: u64 = 0;
    var deadline: u64 = 0;
    if (paced) {
        period_ticks = std.time.highResFreq() * @intCast(u64, emu.FRAME_CYCLES) / GB_CLOCK_HZ;
        deadline = std.time.highRes() + period_ticks;
    }

    var bench_freq: u64 = 0;
    var bench_start: u64 = 0;
    var bench_paint_us: u64 = 0;
    var bench_present_us: u64 = 0;
    var bench_presents: u32 = 0;
    if (present_bench) {
        bench_freq = std.time.highResFreq();
        bench_start = std.time.highRes();
    }

    var f: u32 = 0;
    var completed: bool = true;
    while (frames == 0 or f < frames) : (f += 1) {
        var bp0: u64 = 0;
        if (present_bench) bp0 = std.time.highRes();
        _ = emu.emuRunFrame(&g_emu);
        if (present_bench) {
            const bp1 = std.time.highRes();
            bench_paint_us += metrics.ticksToUs(bp1 - bp0, bench_freq);
        }
        if (serial) drainSerial();
        if (mooneye and emu.emuMooneyeStopped(&g_emu)) {
            completed = false;
            break;
        }
        if (serial and g_verdict != VERDICT_NONE) {
            completed = false;
            break;
        }

        if (windowed) {
            var input: backend.InputState = backend.InputState{ .buttons = 0, .quit = false };
            _ = plat.poll_fn(plat.state, &input);
            emu.emuSetButtons(&g_emu, input.buttons);
            if (input.quit) {
                completed = false;
                break;
            }
            var pr0: u64 = 0;
            if (present_bench) pr0 = std.time.highRes();
            plat.present_fn(plat.state, emu.emuFramebuffer(&g_emu));
            if (present_bench) {
                const pr1 = std.time.highRes();
                bench_present_us += metrics.ticksToUs(pr1 - pr0, bench_freq);
                bench_presents += 1;
            }
            if (audio) drainAudio(plat);
            if (paced) {
                waitForDeadline(deadline, timer_ok);
                deadline = nextDeadline(deadline, period_ticks);
            }
        } else if (present_bench) {
            const pr0 = std.time.highRes();
            plat.present_fn(plat.state, emu.emuFramebuffer(&g_emu));
            const pr1 = std.time.highRes();
            bench_present_us += metrics.ticksToUs(pr1 - pr0, bench_freq);
            bench_presents += 1;
        }
    }
    const bench_end = std.time.highRes();
    if (serial) {
        drainSerial();
        finishSerialLine();
    }
    if (dynarec or dynarec_stats) reportDynarecStats();
    if (!present_bench) plat.present_fn(plat.state, emu.emuFramebuffer(&g_emu));
    if (present_bench) {
        var hw: []const u8 = "unspecified";
        if (std.os.env("PRESENT_HARDWARE")) |v| {
            if (v.len != 0) hw = v;
        }
        var presenter: []const u8 = "memory";
        var fallback = false;
        if (windowed) {
            presenter = "gdi";
            if (@isWindows()) {
                presenter = selected_impl.platformPresenterKind();
                fallback = selected_impl.platformFallbackActive();
            }
        }
        var sample = metrics.Sample{
            .mode = bench_mode,
            .scenario = "pixel_scale",
            .app = "z9gb",
            .hardware = hw,
            .presenter = presenter,
            .fallback = fallback,
            .cells = 0,
            .runs = 0,
            .presents = bench_presents,
            .skips = 0,
            .glyph_blits = 0,
            .glyph_hits = 0,
            .glyph_misses = 0,
            .fills = 0,
            .scroll_us = 0,
            .paint_us = bench_paint_us,
            .present_us = bench_present_us,
            .total_us = metrics.ticksToUs(bench_end - bench_start, bench_freq),
            .mem_bytes = 0,
        };
        if (bench_verify) {
            const h = framebufferHash();
            if (frames == 60) {
                if (h != Z9GB_BENCH_HASH_PIXEL_SCALE) {
                    std.io.write("z9gb: VERIFY FAIL scenario=pixel_scale hash=");
                    std.io.printInt(@intCast(i32, h));
                    std.io.write("\n");
                    plat.close_fn(plat.state);
                    std.os.exit(1);
                }
            } else if (h == 0) {
                std.io.write("z9gb: VERIFY FAIL scenario=pixel_scale empty hash\n");
                plat.close_fn(plat.state);
                std.os.exit(1);
            }
        }
        var lbuf: [1024]u8 = undefined;
        const line = metrics.formatLine(&sample, lbuf[0..]) orelse {
            var m: []const u8 = "z9gb: formatLine failed\n";
            std.io.write(m);
            plat.close_fn(plat.state);
            std.os.exit(1);
            return;
        };
        std.io.write(line);
        std.io.write("\n");
    }

    if (mooneye) reportMooneye();

    if (fb_out.len != 0 and frames != 0 and completed) {
        if (!writeFramebuffer(fb_out)) {
            var m: []const u8 = "z9gb: cannot write framebuffer\n";
            std.io.write(m);
            plat.close_fn(plat.state);
            std.os.exit(2);
        }
    }

    if (save) {
        emu.emuSaveBattery(&g_emu) catch {
            var m: []const u8 = "z9gb: cannot write save\n";
            std.io.write(m);
            plat.close_fn(plat.state);
            std.os.exit(2);
        };
    }

    plat.close_fn(plat.state);
    std.os.exit(0);
}
