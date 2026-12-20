// win_m4c_clipboard_xmod — Windows/Wine evidence for the Task 8 PAL getter
// std_shell.clipboardGetText plus the existing clipboardSetText round-trip.
//
// Covers:
//   - round-trip set -> get;
//   - empty CF_TEXT (non-null, zero length) vs missing format (null);
//   - oversized text capped at 32768 bytes;
//   - the OpenClipboard busy/failure path: a child process opens the clipboard
//     with a real window handle and holds it; the parent getter retries a
//     bounded number of times, returns null (does not hang), and works again
//     after the holder closes.
//
// The busy holder must open with a non-null HWND: Wine's server only rejects a
// second open when the current open window differs, and OpenClipboard(NULL)
// from the parent then fails as it does on Windows. The child is spawned with
// std_os.spawnProcessA (CREATE_NO_WINDOW). Window symbols used here are all in
// the Win9x import gate. Not pinned in scripts/stdlib/expected_dirs.txt:
// Windows-only fixture.

const std = @import("std");
const shell = @import("std_shell.zig");
const arena_mod = @import("std_arena.zig");
const win32_shell = @import("std_win32_shell.zig");
const os = @import("std_os.zig");
const io = @import("std_io.zig");

const WndProc = extern "stdcall" fn(hwnd: *void, msg: u32, wparam: u32, lparam: i32) i32;

const WndClassA = struct {
    style: u32,
    lpfnWndProc: WndProc,
    cbClsExtra: i32,
    cbWndExtra: i32,
    hInstance: *void,
    hIcon: *void,
    hCursor: *void,
    hbrBackground: *void,
    lpszMenuName: *void,
    lpszClassName: *void,
};

const ProcessInfo = struct {
    hProcess: *void,
    hThread: *void,
    dwProcessId: u32,
    dwThreadId: u32,
};

pub extern "stdcall" fn RegisterClassA(wc: *void) u16;
pub extern "stdcall" fn CreateWindowExA(ex_style: u32, cls: [*]const u8, title: [*]const u8, style: u32, x: i32, y: i32, w: i32, h: i32, parent: *void, menu: *void, inst: *void, param: *void) *void;
pub extern "stdcall" fn DefWindowProcA(hwnd: *void, msg: u32, wparam: u32, lparam: i32) i32;
pub extern "stdcall" fn DestroyWindow(hwnd: *void) i32;
pub extern "stdcall" fn UnregisterClassA(name: [*]const u8, inst: *void) i32;
pub extern "stdcall" fn GetModuleHandleA(name: *void) *void;

const HOLD_MS: u32 = 8000;

fn nullVoid() *void {
    return @ptrCast(*void, @intToPtr(*void, 0));
}

fn nullConst() *const void {
    return @ptrCast(*const void, @intToPtr(*void, 0));
}

fn fail(what: []const u8) noreturn {
    io.write(what);
    io.write("\n");
    os.exit(1);
}

fn strEql(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (a[i] != b[i]) return false;
    }
    return true;
}

fn cstr(s: []const u8, out: []u8) bool {
    if (s.len >= out.len) return false;
    var i: usize = 0;
    while (i < s.len) : (i += 1) out[i] = s[i];
    out[s.len] = 0;
    return true;
}

fn zeroBytes(b: []u8) void {
    var i: usize = 0;
    while (i < b.len) : (i += 1) b[i] = 0;
}

fn setText(s: []const u8) void {
    shell.clipboardSetText(s) catch {
        fail("clipboard set failed");
    };
}

fn clearClipboard() void {
    if (win32_shell.OpenClipboard(nullVoid()) == 0) fail("clear open failed");
    _ = win32_shell.EmptyClipboard();
    _ = win32_shell.CloseClipboard();
}

extern "stdcall" fn holderWndProc(hwnd: *void, msg: u32, wparam: u32, lparam: i32) i32 {
    return DefWindowProcA(hwnd, msg, wparam, lparam);
}

// Child mode: create a real window, open the clipboard with it, hold it for a
// few seconds, then close. OpenClipboard with a non-null window makes a
// concurrent OpenClipboard(NULL) from the parent fail on both Wine and Windows.
fn holdClipboard() void {
    var cls: [32]u8 = undefined;
    var title: [32]u8 = undefined;
    if (!cstr("Z98ClipHoldWnd", cls[0..])) os.exit(11);
    if (!cstr("z98cliphold", title[0..])) os.exit(11);

    const hinst = GetModuleHandleA(nullVoid());
    const wnd_proc: WndProc = holderWndProc;
    var wc: WndClassA = WndClassA{
        .style = 0,
        .lpfnWndProc = wnd_proc,
        .cbClsExtra = 0,
        .cbWndExtra = 0,
        .hInstance = hinst,
        .hIcon = nullVoid(),
        .hCursor = nullVoid(),
        .hbrBackground = nullVoid(),
        .lpszMenuName = nullVoid(),
        .lpszClassName = @ptrCast(*void, &cls[0]),
    };
    if (RegisterClassA(@ptrCast(*void, &wc)) == 0) os.exit(12);

    const hwnd = CreateWindowExA(0, @ptrCast([*]const u8, &cls[0]), @ptrCast([*]const u8, &title[0]), 0, 0, 0, 0, 0, nullVoid(), nullVoid(), hinst, nullVoid());
    if (@ptrToInt(hwnd) == 0) {
        _ = UnregisterClassA(@ptrCast([*]const u8, &cls[0]), hinst);
        os.exit(13);
    }
    if (win32_shell.OpenClipboard(hwnd) == 0) {
        _ = DestroyWindow(hwnd);
        _ = UnregisterClassA(@ptrCast([*]const u8, &cls[0]), hinst);
        os.exit(14);
    }

    io.sleepMs(HOLD_MS);

    _ = win32_shell.CloseClipboard();
    _ = DestroyWindow(hwnd);
    _ = UnregisterClassA(@ptrCast([*]const u8, &cls[0]), hinst);
    os.exit(0);
}

// Spawn this executable with `--hold` and return the child process handle.
fn spawnHolder(path: []const u8) ?*void {
    var cmd: [8192]u8 = undefined;
    var c: usize = 0;
    cmd[c] = '"';
    c += 1;
    var i: usize = 0;
    while (i < path.len) : (i += 1) {
        if (c + 1 >= cmd.len) return null;
        cmd[c] = path[i];
        c += 1;
    }
    cmd[c] = '"';
    c += 1;
    const args: []const u8 = " --hold";
    i = 0;
    while (i < args.len) : (i += 1) {
        if (c + 1 >= cmd.len) return null;
        cmd[c] = args[i];
        c += 1;
    }
    cmd[c] = 0;

    var startup: [68]u8 = undefined;
    zeroBytes(startup[0..]);
    startup[0] = 68;

    var proc: ProcessInfo = undefined;
    const app: *const void = @ptrCast(*const void, path.ptr);
    const rc = os.spawnProcessA(app, @ptrCast([*]u8, &cmd[0]), nullConst(), @ptrCast(*void, &startup[0]), @ptrCast(*void, &proc), os.CREATE_NO_WINDOW);
    if (rc == 0) return null;
    _ = os.closeHandle(proc.hThread);
    return proc.hProcess;
}

pub fn main(argc: i32, argv: [*][*]u8) void {
    os.initArgs(argc, argv);
    if (argc >= 2 and strEql(os.argv(1), "--hold")) {
        holdClipboard();
        return;
    }

    var abuf: [262144]u8 = undefined;
    var arena = arena_mod.init(abuf[0..]);

    // Round-trip.
    const hello = "hello clipboard";
    setText(hello);
    const got1 = shell.clipboardGetText(&arena);
    if (got1) |g| {
        if (!strEql(g, hello)) fail("roundtrip mismatch");
    } else {
        fail("roundtrip returned null");
    }
    io.write("roundtrip ok\n");

    // Empty CF_TEXT is present but zero length.
    arena_mod.reset(&arena);
    setText("");
    const got2 = shell.clipboardGetText(&arena);
    if (got2) |g| {
        if (g.len != 0) fail("empty text length");
    } else {
        fail("empty text returned null");
    }
    io.write("empty text ok\n");

    // Missing format returns null.
    arena_mod.reset(&arena);
    clearClipboard();
    const got3 = shell.clipboardGetText(&arena);
    if (got3 != null) {
        fail("missing clipboard not null");
    }
    io.write("missing clipboard ok\n");

    // Oversized text is capped at 32768 bytes.
    arena_mod.reset(&arena);
    var big: [40000]u8 = undefined;
    var bi: usize = 0;
    while (bi < big.len) : (bi += 1) big[bi] = 'A';
    setText(big[0..]);
    const got4 = shell.clipboardGetText(&arena);
    if (got4) |g| {
        if (g.len != 32768) fail("oversized length");
        if (g[0] != 'A' or g[32767] != 'A') fail("oversized bytes");
    } else {
        fail("oversized returned null");
    }
    io.write("oversized cap ok\n");

    // Busy path: a child holds the clipboard with a real window; the getter
    // retries a bounded number of times and returns null instead of hanging.
    arena_mod.reset(&arena);
    const probe = "busy probe";
    setText(probe);

    var path_buf: [4096]u8 = undefined;
    const path_opt = os.modulePath(path_buf[0..]);
    var holder_opt: ?*void = null;
    if (path_opt) |path| {
        holder_opt = spawnHolder(path);
    } else {
        fail("module path failed");
    }
    var holder: *void = nullVoid();
    if (holder_opt) |h| {
        holder = h;
    } else {
        fail("spawn holder failed");
    }

    var busy = false;
    var tries: usize = 0;
    while (tries < 300) : (tries += 1) {
        io.sleepMs(20);
        arena_mod.reset(&arena);
        const probe_got = shell.clipboardGetText(&arena);
        if (probe_got) |g| {
            if (!strEql(g, probe)) fail("busy probe text changed");
        } else {
            busy = true;
            break;
        }
    }
    if (!busy) {
        _ = os.terminateProcess(holder, 1);
        _ = os.waitForSingleObject(holder, 5000);
        _ = os.closeHandle(holder);
        fail("busy not observed");
    }

    const w = os.waitForSingleObject(holder, 15000);
    if (w != os.WAIT_OBJECT_0) {
        _ = os.terminateProcess(holder, 1);
        _ = os.waitForSingleObject(holder, 5000);
        _ = os.closeHandle(holder);
        fail("holder did not exit");
    }
    var code: u32 = 0;
    _ = os.getExitCodeProcess(holder, &code);
    _ = os.closeHandle(holder);
    if (code != 0) fail("holder failed");

    arena_mod.reset(&arena);
    const got5 = shell.clipboardGetText(&arena);
    if (got5) |g| {
        if (!strEql(g, probe)) fail("release mismatch");
    } else {
        fail("release returned null");
    }
    io.write("busy null ok\n");
    io.write("busy release ok\n");

    io.write("clipboard ok\n");
    os.exit(0);
}
