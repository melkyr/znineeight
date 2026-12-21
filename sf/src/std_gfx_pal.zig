// std_gfx_pal.zig — Z98 std_gfx std-side PAL facade: Win9x window + DirectDraw7
// windowed present path, hand-written COM vtables, px/text helpers, and
// clipboard.
//
// The implementation is split into leaf PAL groups so neutral modules never
// carry Windows headers:
//   * std_gfx_core_pal.zig — shared State/RawEvent/Work, COM vtables, window,
//     message pump, DirectDraw/GDI frame lifecycle, and Win32 declarations;
//   * std_gfx_px_pal.zig — 16bpp 565 surface lock/restore and banded present;
//   * std_gfx_text_pal.zig — palette, glyph atlas, themes, and text drawing;
//   * std_gfx_clip_pal.zig — CF_TEXT clipboard policy over std_clipboard_pal.
//
// This facade re-exports every public name and keeps the CreateWindowExA
// declaration owned here (delegating the implementation call through a small
// bridge into the core leaf), preserving the frozen binding-owner contract.

@cInclude("<windows.h>");
@cInclude("<ddraw.h>");
@cInclude("<std_os_prelude.h>");

const arena_mod = @import("std_arena.zig");
const std_cell = @import("std_cell.zig");
const std_present = @import("std_present.zig");
const core = @import("std_gfx_core_pal.zig");
const px_pal = @import("std_gfx_px_pal.zig");
const text_pal = @import("std_gfx_text_pal.zig");
const clip_pal = @import("std_gfx_clip_pal.zig");

pub extern "stdcall" fn CreateWindowExA(ex_style: u32, cls: *void, title: *void, style: u32, x: i32, y: i32, w: i32, h: i32, parent: *void, menu: *void, inst: *void, param: *void) *void;

pub const DDERR_SURFACELOST = core.DDERR_SURFACELOST;

pub const GetTickCount = core.GetTickCount;
pub const GetStdHandle = core.GetStdHandle;
pub const GetDC = core.GetDC;
pub const ReleaseDC = core.ReleaseDC;
pub const CreateCompatibleDC = core.CreateCompatibleDC;
pub const SelectObject = core.SelectObject;
pub const BitBlt = core.BitBlt;
pub const DeleteDC = core.DeleteDC;
pub const DeleteObject = core.DeleteObject;
pub const OpenClipboard = core.OpenClipboard;
pub const EmptyClipboard = core.EmptyClipboard;
pub const CloseClipboard = core.CloseClipboard;
pub const SetClipboardData = core.SetClipboardData;
pub const GetClipboardData = core.GetClipboardData;
pub const GlobalAlloc = core.GlobalAlloc;
pub const GlobalLock = core.GlobalLock;
pub const GlobalUnlock = core.GlobalUnlock;
pub const GlobalFree = core.GlobalFree;
pub const GlobalSize = core.GlobalSize;

pub const GetModuleHandleA = core.GetModuleHandleA;
pub const LoadLibraryA = core.LoadLibraryA;
pub const GetProcAddress = core.GetProcAddress;
pub const FreeLibrary = core.FreeLibrary;
pub const IsWindow = core.IsWindow;
pub const IsWindowVisible = core.IsWindowVisible;
pub const RegisterClassA = core.RegisterClassA;
pub const DefWindowProcA = core.DefWindowProcA;
pub const ShowWindow = core.ShowWindow;
pub const UpdateWindow = core.UpdateWindow;
pub const SetForegroundWindow = core.SetForegroundWindow;
pub const GetForegroundWindow = core.GetForegroundWindow;
pub const SetWindowTextA = core.SetWindowTextA;
pub const DestroyWindow = core.DestroyWindow;
pub const UnregisterClassA = core.UnregisterClassA;
pub const LoadCursorA = core.LoadCursorA;
pub const PeekMessageA = core.PeekMessageA;
pub const TranslateMessage = core.TranslateMessage;
pub const DispatchMessageA = core.DispatchMessageA;
pub const PostQuitMessage = core.PostQuitMessage;
pub const PostMessageA = core.PostMessageA;
pub const MsgWaitForMultipleObjectsEx = core.MsgWaitForMultipleObjectsEx;
pub const GetKeyState = core.GetKeyState;
pub const GetClientRect = core.GetClientRect;
pub const GetUpdateRect = core.GetUpdateRect;
pub const ClientToScreen = core.ClientToScreen;
pub const AdjustWindowRect = core.AdjustWindowRect;
pub const SetWindowPos = core.SetWindowPos;
pub const SetWindowLongA = core.SetWindowLongA;
pub const GetDeviceCaps = core.GetDeviceCaps;
pub const GetEnvironmentVariableA = core.GetEnvironmentVariableA;
pub const MessageBoxA = core.MessageBoxA;
pub const FillRect = core.FillRect;
pub const CreateSolidBrush = core.CreateSolidBrush;
pub const GetStockObject = core.GetStockObject;
pub const SetBkMode = core.SetBkMode;
pub const SetTextColor = core.SetTextColor;
pub const GetTextMetricsA = core.GetTextMetricsA;
pub const TextOutA = core.TextOutA;
pub const CreateCompatibleBitmap = core.CreateCompatibleBitmap;
pub const CreateBitmap = core.CreateBitmap;
pub const StretchDIBits = core.StretchDIBits;
pub const SetDIBitsToDevice = core.SetDIBitsToDevice;

pub const State = core.State;
pub const RawEvent = core.RawEvent;
pub const Work = core.Work;

pub fn wheelLines(raw_delta: i32) i32 {
    return core.wheelLines(raw_delta);
}

pub fn workReset() void {
    core.workReset();
}

pub fn workGet(out: *Work) void {
    core.workGet(out);
}

pub fn presenterInfo(st: *State) std_present.PresenterInfo {
    return core.presenterInfo(st);
}

pub fn presenterStats(st: *State, out: *std_present.PresenterStats) void {
    core.statsGet(st, out);
}

pub fn presenterStatsReset(st: *State) void {
    core.statsReset(st);
}

pub fn beginSharedFrame(st: *State) bool {
    return core.beginSharedFrame(st);
}

pub fn abortFrame(st: *State) void {
    core.abortFrame(st);
}

pub fn drawCellRun(st: *State, run: *const std_cell.Run) bool {
    return text_pal.drawCellRun(st, run);
}

pub fn scrollBackend(st: *State, x: u32, y: u32, w: u32, h: u32, dy: i32) bool {
    return core.scrollBackend(st, x, y, w, h, dy);
}

pub fn markDirty(st: *State) void {
    core.markDirty(st);
}

pub fn requestPresent(st: *State) void {
    core.requestPresent(st);
}

pub fn pxDepthOk() bool {
    return px_pal.pxDepthOk();
}

pub fn pxFixClient(st: *State, w: u32, h: u32) bool {
    return px_pal.pxFixClient(st, w, h);
}

pub fn setClientSize(st: *State, w: u32, h: u32) bool {
    return core.setClientSize(st, w, h);
}

pub fn pxWindowVisible(hwnd: *void) bool {
    return px_pal.pxWindowVisible(hwnd);
}

pub fn pxCreate565(dd7: *void, w: u32, h: u32) *void {
    return px_pal.pxCreate565(dd7, w, h);
}

pub fn pxCreateRgb32(dd7: *void, w: u32, h: u32) *void {
    return px_pal.pxCreateRgb32(dd7, w, h);
}

pub fn pxRelease(p: *void) void {
    px_pal.pxRelease(p);
}

pub fn pxLock(surface: *void, out_pixels: **void, out_pitch: *i32) bool {
    return px_pal.pxLock(surface, out_pixels, out_pitch);
}

pub fn pxUnlock(surface: *void) bool {
    return px_pal.pxUnlock(surface);
}

pub fn pxRestore(surface: *void) bool {
    return px_pal.pxRestore(surface);
}

pub fn pxIsLost(surface: *void) bool {
    return px_pal.pxIsLost(surface);
}

pub fn pxPrimaryIs565(primary: *void) bool {
    return px_pal.pxPrimaryIs565(primary);
}

pub fn pxPrimaryIsRgb32(primary: *void) bool {
    return px_pal.pxPrimaryIsRgb32(primary);
}

pub fn pxPresentRect(primary: *void, hwnd: *void, src: *void, x: i32, y: i32, w: i32, h: i32) u32 {
    return px_pal.pxPresentRect(primary, hwnd, src, x, y, w, h);
}

pub fn pxGdiPresent565(hwnd: *void, src: *void, x: i32, y: i32, w: i32, h: i32) bool {
    return px_pal.pxGdiPresent565(hwnd, src, x, y, w, h);
}

pub fn pxGdiPresentRgb32(hwnd: *void, src: *void, x: i32, y: i32, w: i32, h: i32) bool {
    return px_pal.pxGdiPresentRgb32(hwnd, src, x, y, w, h);
}

pub fn pxGdiPresentRgb32Scaled(hwnd: *void, src: *void, scale: u32) bool {
    return px_pal.pxGdiPresentRgb32Scaled(hwnd, src, scale);
}

pub fn guiProcess() bool {
    return core.guiProcess();
}

pub fn nullHandle() *void {
    return core.nullHandle();
}

pub fn clearState(st: *State) void {
    core.clearState(st);
    text_pal.resetTextState();
}

pub fn isWindowOpen(st: *State) bool {
    return core.isWindowOpen(st);
}

pub fn showError(hwnd: *void, title: []const u8, msg: []const u8) void {
    core.showError(hwnd, title, msg);
}

pub fn setTitle(st: *State, title: []const u8) bool {
    return core.setTitle(st, title);
}

pub fn scrollGdi(st: *State, x: u32, y: u32, w: u32, h: u32, dy: i32) bool {
    return core.scrollGdi(st, x, y, w, h, dy);
}

pub fn setTheme(st: *State, theme_in: u8) bool {
    return text_pal.setTheme(st, theme_in);
}

pub fn getTheme(st: *State) u8 {
    return text_pal.getTheme(st);
}

fn createWindowBridge(ex_style: u32, cls: *void, title: *void, style: u32,
    x: i32, y: i32, w: i32, h: i32, parent: *void, menu: *void,
    inst: *void, param: *void) *void {
    return CreateWindowExA(ex_style, cls, title, style, x, y, w, h,
        parent, menu, inst, param);
}

pub fn open(title: []const u8, cols: u32, rows: u32, st: *State) bool {
    text_pal.prepareOpen();
    if (!core.openWindow(title, cols, rows, st, createWindowBridge)) {
        close(st);
        return false;
    }
    if (!text_pal.buildAtlas(st)) {
        core.logLine("glyph atlas build failed");
        close(st);
        return false;
    }
    const cache_ok = text_pal.glyphCacheEligible(st);
    core.chooseCellPresenter(st, cache_ok);
    core.logBackend(st);
    return true;
}

pub fn close(st: *State) void {
    core.releaseFrameDc(st);
    text_pal.shutdown(st);
    core.closeWindow(st);
}

pub fn beginFrame(st: *State) bool {
    return core.beginFrame(st);
}

pub fn endFrame(st: *State) bool {
    return core.endFrame(st);
}

pub fn fillRect(st: *State, px: i32, py: i32, pw: i32, ph: i32, fg: u8, bg: u8) void {
    core.fillRect(st, px, py, pw, ph, fg, bg);
}

pub fn drawText(st: *State, px: i32, py: i32, s: []const u8, fg: u8, bg: u8, cw: u32, ch: u32) void {
    text_pal.drawText(st, px, py, s, fg, bg, cw, ch);
}

pub fn testResizePixels(st: *State, w: u32, h: u32) bool {
    return core.testResizePixels(st, w, h);
}

pub fn testResizeClient(st: *State, cols: u32, rows: u32) bool {
    return core.testResizeClient(st, cols, rows);
}

pub fn testMinimize(st: *State) bool {
    return core.testMinimize(st);
}

pub fn testRestore(st: *State) bool {
    return core.testRestore(st);
}

pub fn testClose(st: *State) bool {
    return core.testClose(st);
}

pub fn testKey(st: *State, vk: u16) bool {
    return core.testKey(st, vk);
}

pub fn testSetMods(st: *State, mods: u8) void {
    core.testSetMods(st, mods);
}

pub fn testClearMods(st: *State) void {
    core.testClearMods(st);
}

pub fn testKeyDown(st: *State, vk: u16, sys: bool) bool {
    return core.testKeyDown(st, vk, sys);
}

pub fn testChar(st: *State, ch: u8) bool {
    return core.testChar(st, ch);
}

pub fn testWheelClient(st: *State, px: u32, py: u32, delta: i32) bool {
    return core.testWheelClient(st, px, py, delta);
}

pub fn testMouse(st: *State, px: u32, py: u32) bool {
    return core.testMouse(st, px, py);
}

pub fn testFocus(st: *State, focused: bool) void {
    core.testFocus(st, focused);
}

pub fn waitEvent(st: *State, timeout_ms: u32, raw: *RawEvent) bool {
    return core.waitEvent(st, timeout_ms, raw);
}

pub fn pollEvent(st: *State, raw: *RawEvent) bool {
    return core.pollEvent(st, raw);
}

pub fn clipboardSet(st: *State, s: []const u8) bool {
    return clip_pal.clipboardSet(st, s);
}

pub fn clipboardGet(st: *State, arena: *arena_mod.Arena) ?[]u8 {
    return clip_pal.clipboardGet(st, arena);
}
