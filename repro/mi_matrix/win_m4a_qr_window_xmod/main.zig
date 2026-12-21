// win_m4a_qr_window_xmod — Windows/Wine evidence for the Task 4 resident QR
// window. `showQrWindow` opens a non-blocking std_gfx_px window, draws the QR
// modules plus a caption row, and returns. The fixture then drives the window
// through `pollQrWindow` only (no nested GetMessage pump): drain the initial
// resize/focus events, post a real WM_KEYDOWN/VK_ESCAPE and a real
// WM_LBUTTONDOWN with fixture-local FindWindowA/PostMessageA test declarations
// (not new stdlib binding owners), and confirm each one closes the window.
// `closeQrWindow` is exercised directly and must be idempotent.
//
// M6: the QR popup uses the shared pixel presenter. Each open asserts the
// shared presenter info/stats numerically (kind gdi, presents=1,
// pixel_rects=1, forced=0, damage cleared) before polling/closing.
//
// Not pinned in scripts/stdlib/expected_dirs.txt: Windows-only fixture.
const std = @import("std");
const resident = @import("std_resident.zig");
const resident_pal = @import("std_resident_pal.zig");
const io = @import("std_io.zig");
const os = @import("std_os.zig");

const WM_KEYDOWN: u32 = 0x0100;
const WM_LBUTTONDOWN: u32 = 0x0201;
const VK_ESCAPE: u32 = 0x1B;
const URL: []const u8 = "https://z98.example/abc";
const CAPTION: []const u8 = "Z98 QR PROBE";

// Fixture-local test-only declarations: find the live px window by caption and
// inject input. The stdlib binds no new symbol for these.
pub extern "stdcall" fn FindWindowA(cls: [*]const u8, title: [*]const u8) *void;
pub extern "stdcall" fn PostMessageA(hwnd: *void, msg: u32, wparam: u32, lparam: i32) i32;

fn nullBytes() [*]const u8 {
    return @intToPtr([*]const u8, 0);
}

fn ck(cond: bool, what: []const u8) void {
    if (!cond) {
        io.write(what);
        io.write("\n");
        os.exit(1);
    }
}

fn noopInit(c: *resident.Ctx) resident.ResError!void {
    _ = c;
}

fn noopTick(c: *resident.Ctx) void {
    _ = c;
}

fn noopCommand(c: *resident.Ctx, id: u32) void {
    _ = c;
    _ = id;
}

fn noopMessage(c: *resident.Ctx, msg: u32, wparam: u32, lparam: i32) void {
    _ = c;
    _ = msg;
    _ = wparam;
    _ = lparam;
}

fn noopShutdown(c: *resident.Ctx) void {
    _ = c;
}

// Drain queued events without blocking; a bounded loop keeps a stuck window
// from hanging the fixture.
fn drain(r: *resident.Resident) void {
    var i: u32 = 0;
    while (i < 64 and resident.pollQrWindow(r)) : (i += 1) {}
}

fn findWindow() *void {
    var title: [32]u8 = undefined;
    var i: usize = 0;
    while (i < CAPTION.len) : (i += 1) title[i] = CAPTION[i];
    title[CAPTION.len] = 0;
    return FindWindowA(nullBytes(), @ptrCast([*]const u8, &title[0]));
}

fn checkQrStats() void {
    var snap: resident_pal.QrPresenterSnapshot = undefined;
    ck(resident_pal.qrPresenterSnapshot(&snap), "qr presenter snapshot");
    ck(snap.kind == 2, "qr presenter kind gdi");
    ck(snap.presents == 1 and snap.pixel_rects == 1, "qr presenter presents/rects");
    ck(snap.forced_presents == 0 and snap.damage_count == 0, "qr presenter forced/damage");
    io.write("qr presenter=gdi presents=");
    io.printInt(@intCast(i32, snap.presents));
    io.write(" rects=");
    io.printInt(@intCast(i32, snap.pixel_rects));
    io.write("\n");
}

pub fn main() void {
    var tasks: [1]resident.Task = [1]resident.Task{
        resident.Task{
            .name = "noop",
            .init = noopInit,
            .tick = noopTick,
            .command = noopCommand,
            .message = noopMessage,
            .shutdown = noopShutdown,
        },
    };
    var ctxs: [1]resident.Ctx = undefined;
    const r = resident.openTest(tasks[0..], ctxs[0..]);

    // --- Esc closes ---
    resident.showQrWindow(r, URL, CAPTION) catch {
        io.write("qr open failed\n");
        os.exit(1);
    };
    io.write("qr open\n");
    drain(r);
    checkQrStats();
    const esc_hwnd = findWindow();
    ck(@ptrToInt(esc_hwnd) != 0, "no esc hwnd");
    ck(PostMessageA(esc_hwnd, WM_KEYDOWN, VK_ESCAPE, 0) != 0, "post esc failed");
    ck(resident.pollQrWindow(r), "esc not polled");
    ck(!resident.pollQrWindow(r), "esc did not close");
    io.write("esc close\n");

    // --- left click closes ---
    resident.showQrWindow(r, URL, CAPTION) catch {
        io.write("qr reopen failed\n");
        os.exit(1);
    };
    drain(r);
    checkQrStats();
    const click_hwnd = findWindow();
    ck(@ptrToInt(click_hwnd) != 0, "no click hwnd");
    ck(PostMessageA(click_hwnd, WM_LBUTTONDOWN, 0, 0) != 0, "post click failed");
    ck(resident.pollQrWindow(r), "click not polled");
    ck(!resident.pollQrWindow(r), "click did not close");
    io.write("click close\n");

    // --- direct close is idempotent ---
    resident.showQrWindow(r, URL, CAPTION) catch {
        io.write("qr third open failed\n");
        os.exit(1);
    };
    drain(r);
    checkQrStats();
    ck(!resident.pollQrWindow(r), "drained window not idle");
    resident.closeQrWindow(r);
    resident.closeQrWindow(r);
    ck(!resident.pollQrWindow(r), "direct close did not close");
    io.write("close ok\n");

    io.write("qr window ok\n");
    os.exit(0);
}
