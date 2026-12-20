// std_clipboard_pal.zig — shared Win32 CF_TEXT clipboard helper.
//
// Callers pass a Config describing their historical policy: null vs hwnd
// clipboard ownership, bounded OpenClipboard retries, MAX_CLIP capping, and
// LF->CRLF expansion on set. The Win32 clipboard declarations remain owned by
// std_win32_shell; no new externs are declared here.

@cInclude("<std_os_prelude.h>");

const win32_shell = @import("std_win32_shell.zig");
const arena_mod = @import("std_arena.zig");
const shell_clip = @import("std_shell_clip.zig");

const CF_TEXT: u32 = 1;
const GMEM_MOVEABLE: u32 = 0x0002;

pub const Config = struct {
    hwnd: *void,
    require_hwnd: bool,
    open_attempts: u32,
    max_clip: usize,
    expand_crlf: bool,
};

fn nullVoid() *void {
    return @ptrCast(*void, @intToPtr(*void, 0));
}

fn isNull(p: *void) bool {
    return @ptrToInt(p) == 0;
}

fn bareLfExtra(s: []const u8) usize {
    var extra: usize = 0;
    var i: usize = 0;
    while (i < s.len) : (i += 1) {
        if (s[i] == '\n' and (i == 0 or s[i - 1] != '\r')) extra += 1;
    }
    return extra;
}

pub fn setText(s: []const u8, cfg: Config) bool {
    if (cfg.require_hwnd and isNull(cfg.hwnd)) return false;
    if (win32_shell.OpenClipboard(cfg.hwnd) == 0) return false;
    _ = win32_shell.EmptyClipboard();

    var extra: usize = 0;
    if (cfg.expand_crlf) extra = bareLfExtra(s);
    const total: usize = s.len + extra;
    const n: u32 = @intCast(u32, total + 1);
    const mem = win32_shell.GlobalAlloc(GMEM_MOVEABLE, n);
    if (isNull(mem)) {
        _ = win32_shell.CloseClipboard();
        return false;
    }
    const dst = win32_shell.GlobalLock(mem);
    if (isNull(dst)) {
        _ = win32_shell.GlobalFree(mem);
        _ = win32_shell.CloseClipboard();
        return false;
    }
    const dp: [*]u8 = @ptrCast([*]u8, dst);
    var di: usize = 0;
    if (cfg.expand_crlf) {
        const expanded = shell_clip.expandLfToCrlf(s, dp[0..total]);
        if (expanded) |out_len| {
            di = out_len;
        } else {
            _ = win32_shell.GlobalUnlock(mem);
            _ = win32_shell.GlobalFree(mem);
            _ = win32_shell.CloseClipboard();
            return false;
        }
    } else {
        var i: usize = 0;
        while (i < s.len) : (i += 1) {
            dp[di] = s[i];
            di += 1;
        }
    }
    dp[di] = 0;
    _ = win32_shell.GlobalUnlock(mem);
    const owned = win32_shell.SetClipboardData(CF_TEXT, mem);
    if (isNull(owned)) {
        _ = win32_shell.GlobalFree(mem);
        _ = win32_shell.CloseClipboard();
        return false;
    }
    _ = win32_shell.CloseClipboard();
    return true;
}

pub fn getText(arena: *arena_mod.Arena, cfg: Config) ?[]u8 {
    if (cfg.require_hwnd and isNull(cfg.hwnd)) return null;
    const attempts: u32 = if (cfg.open_attempts == 0) 1 else cfg.open_attempts;
    var attempt: u32 = 0;
    var opened = false;
    while (attempt < attempts) : (attempt += 1) {
        if (win32_shell.OpenClipboard(cfg.hwnd) != 0) {
            opened = true;
            break;
        }
    }
    if (!opened) return null;

    const mem = win32_shell.GetClipboardData(CF_TEXT);
    if (isNull(mem)) {
        _ = win32_shell.CloseClipboard();
        return null;
    }

    const cap: usize = @intCast(usize, win32_shell.GlobalSize(mem));
    const locked = win32_shell.GlobalLock(mem);
    if (isNull(locked)) {
        _ = win32_shell.CloseClipboard();
        return null;
    }

    var limit: usize = cap;
    if (cfg.max_clip != 0 and cfg.max_clip < limit) limit = cfg.max_clip;
    const src: [*]const u8 = @ptrCast([*]const u8, locked);
    var len: usize = 0;
    while (len < limit and src[len] != 0) : (len += 1) {}

    const raw: [*]u8 = arena_mod.alloc(arena, len) catch {
        _ = win32_shell.GlobalUnlock(mem);
        _ = win32_shell.CloseClipboard();
        return null;
    };
    var i: usize = 0;
    while (i < len) : (i += 1) raw[i] = src[i];
    _ = win32_shell.GlobalUnlock(mem);
    _ = win32_shell.CloseClipboard();
    return raw[0..len];
}

pub fn noHwndConfig(attempts: u32, max_clip: usize) Config {
    return Config{
        .hwnd = nullVoid(),
        .require_hwnd = false,
        .open_attempts = attempts,
        .max_clip = max_clip,
        .expand_crlf = false,
    };
}
