// win_postm4d_shell_binding_xmod — Windows-only regression fixture for the
// post-M4D OWC shell binding fix (repair plan Task 1F; verdict Task 1I).
//
// The shared owner `std_win32_shell` must emit `#include <shellapi.h>` before
// any `Shell_NotifyIconA` declaration on `_WIN32`; the old hand prototype is
// kept only for the non-Windows fallback. This fixture imports std_shell_pal
// (which imports the shared owner) so the emitted std_win32_shell header is
// produced and scripts/compiler/check_shellapi_order.sh has a stable target.
//
// Not in scripts/stdlib/expected_dirs.txt; this is a Windows-only cross
// fixture. Native emission is enough for the generated-C order check; the
// MinGW build/run is the Windows shell regression.
const shell_pal = @import("std_shell_pal.zig");
const io = @import("std_io.zig");

pub fn main() void {
    var buf: [4096]u8 = undefined;
    _ = shell_pal.modulePath(buf[0..]);
    io.write("shell binding ok\n");
}
