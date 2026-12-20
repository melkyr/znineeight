// std_win32_base.zig — shared target-neutral declaration owner for the minimal
// Win32 base pair approved by P5-M2 Task 11d (design §5.2). Declaration-only:
// consumers import this module and re-export/call the shared externs. No
// wrapper bodies, no @cInclude, no extra symbols.
//
// Both symbols are covered by <windows.h>, so no injected prototype is needed
// and these declarations emit no C text. The base is deliberately minimal:
// only GetTickCount (time -> gfx) and GetStdHandle (stdin -> gfx) live here.

// win32 (kernel32, always present on win9x): milliseconds since boot; wraps
// every ~49.7 days.
pub extern "stdcall" fn GetTickCount() u32;

// win32 (kernel32): the process standard handle for STD_INPUT_HANDLE et al.
pub extern "stdcall" fn GetStdHandle(nStdHandle: i32) *void;
