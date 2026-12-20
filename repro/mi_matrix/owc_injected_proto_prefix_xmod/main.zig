// owc_injected_proto_prefix_xmod — P5-M2 I1 OWC injected-prototype repro.
//
// PURPOSE: drive the two *actual* stdlib Win32 injections into a `-osw` dump so
// the emitted module headers keep their real spellings:
//
//   std_win32_shell_*.h:  <std_os_prelude.h> / struct _NOTIFYICONDATAA; /
//                         Z98_STDCALL int Shell_NotifyIconA(unsigned long, ...);
//   std_net_*.h:          #ifdef _WIN32 / Z98_STDCALL int gethostname(char*, int);
//
// OWC 1.9 rejects that prefix form (`Z98_STDCALL int ...`) with
//   E1026 Invalid declarator / E1009 Expecting ';' but found 'int'
// because Watcom places the calling-convention keyword after the return type
// (`int Z98_STDCALL ...`), the form already used by the resident WndProc.
//
// This fixture is DUMP-ONLY and Windows-target only. It calls into shell32 /
// wsock32 so the owning modules are not pruned, so it is not a host runtime
// fixture. It is not in scripts/stdlib/expected_dirs.txt.
//
// Dump:
//   <zig1> -osw --lib-dir <seed>/lib --output-dir <out> \
//     repro/mi_matrix/owc_injected_proto_prefix_xmod/main.zig
//
// PRE-FIX emitted shapes (the defect):
//   std_win32_shell_547433DF.h:8: Z98_STDCALL int Shell_NotifyIconA(unsigned long, struct _NOTIFYICONDATAA*);
//   std_net_A8A17192.h:10:        Z98_STDCALL int gethostname(char*, int);
//
// POST-FIX (F1) frozen shapes:
//   std_win32_shell_547433DF.h: int Z98_STDCALL Shell_NotifyIconA(unsigned long, struct _NOTIFYICONDATAA*);
//   std_net_A8A17192.h:         int Z98_STDCALL gethostname(char*, int);
const win32_shell = @import("std_win32_shell.zig");
const net = @import("std_net.zig");

pub fn main() void {
    const notify = win32_shell.Shell_NotifyIconA(0, @ptrCast(*void, @as(usize, 0)));
    _ = notify;
    _ = net.init();
    net.cleanup();
}
