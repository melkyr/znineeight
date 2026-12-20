// mingw_app_libs_missing_xmod — P5-M2 I2 build-origin repro.
//
// PURPOSE: force a Z98 `-osw` dump whose emitted C calls shell32, advapi32, and
// user32, so the compiler-generated MinGW no-CRT link line can be compared with
// the app's real import dependencies. The generated line carries only the
// compiler's generic base libraries (kernel32/winmm, plus wsock32 when the net
// prelude is present); it does not carry shell32/advapi32/user32.
//
// Consequence on a no-CRT MinGW build (`-nostdlib`, no implicit CRT import
// libs): the link fails on Shell_NotifyIconA@8 (shell32), Reg* (advapi32), and
// the clipboard/user32 family. A CRT-linked MinGW build happens to succeed only
// because the CRT toolchain implicitly links user32/advapi32/shell32, which
// masks the missing manifest policy.
//
// HOST-GUARD: the corpus classifier enumerates this directory and dumps it for
// the host target with host gcc. The shell/user32 arm is behind the folded
// `@isWindows()` test below, so the host dump never emits <shellapi.h> and
// stays corpus-neutral. The `-osw` dump still reaches the Windows modules.
//
// This is a build-only fixture. It is not in scripts/stdlib/expected_dirs.txt.
//
// Dump:
//   <zig1> -osw --output-dir <out> \
//     repro/mi_matrix/mingw_app_libs_missing_xmod/main.zig
//
// Expected proof (see NOTES.md): the generated MinGW link line omits the app
// libs; `sh build_target.sh mingw` fails on the three Windows DLL families;
// relinking the same objects with kernel32,user32,shell32,advapi32 succeeds.
const arena_mod = @import("std_arena.zig");

// Only the live arm is resolved. On POSIX the fallback module is never
// referenced; every Win32 shell use is inside the folded @isWindows() arm.
const win32_shell = if (@isWindows()) @import("std_win32_shell.zig") else @import("std_os.zig");
const shell = if (@isWindows()) @import("std_shell.zig") else @import("std_os.zig");

var g_arena_buf: [65536]u8 = undefined;

pub fn main() void {
    if (@isWindows()) {
        var arena = arena_mod.init(g_arena_buf[0..]);
        _ = shell.writableDir(&arena) catch {};
        _ = win32_shell.Shell_NotifyIconA(0, @ptrCast(*void, @as(usize, 0)));
    }
}
