// std_stdin_pal.zig — Z98 std_stdin std-side PAL: the process stdin handle
// (the std_os_pal.zig / std_file_pal.zig pattern, R8). The compiler PAL
// (pal.zig / zig_pal.c) is NOT touched, and the compiler-PAL `pal_file_*`
// surface is neither used nor extended: the compiler's cost is what it
// imports, the library's cost is what emits.
//
// POSIX stdin is the well-known descriptor 0 and needs no extern. win32 stdin
// is GetStdHandle(STD_INPUT_HANDLE) (kernel32, always present on win9x); that
// extern now lives in the shared target-neutral std_win32_base declaration
// owner. The @isWindows() guard lives in std_stdin.zig. Plan B is not
// authorized to add a new compiler-emitted prelude (R8), so the shared OS
// include prelude is reused.

@cInclude("<std_os_prelude.h>");

const win32_base = @import("std_win32_base.zig");

// win32: the process standard handle for STD_INPUT_HANDLE. The extern is owned
// by the shared std_win32_base module; this PAL-local wrapper keeps the
// original name/signature for std_stdin.zig and keeps the call inside
// @isWindows() so native C never references the extern.
pub fn GetStdHandle(nStdHandle: i32) *void {
    if (@isWindows()) return win32_base.GetStdHandle(nStdHandle);
    return @intToPtr(*void, 0);
}
