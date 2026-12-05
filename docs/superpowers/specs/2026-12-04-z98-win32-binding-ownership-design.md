# Z98 P5-M2 Win32 Binding Ownership Design

Status: Task 11a / I1 frozen ownership contract. Docs only; no product or seed
change in this step.
Date: 2026-12-04
Worktree: `.worktrees/p5-m2-bytes-in-out`
Branch: `p5/m2-bytes-in-out`
HEAD at freeze: `c0d47f98`
Baseline: `docs/superpowers/specs/2026-12-04-z98-win32-binding-ownership-baseline.md`
Seed at freeze: v159, fixed point `9b0f17fb245692bd4a93bc8008d4ef7c`
Authority: the amended Task 11 plan. This document freezes only what Task 11a
requires; Task 11b (I2) may re-open only the high-risk exceptions named in
§7 under the rule in §12.

## 1. Purpose and result

Task 10 proved that `std_shell` + `std_resident` cannot share one translation
unit because `std_shell_pal.zig` includes `<shellapi.h>` while
`std_resident_pal.zig` injects a different `Shell_NotifyIconA` prototype. The
same duplication inventory is recorded in the baseline and blocks `z98drop`,
`z98res`, and any combined import.

This design establishes one declaration owner per shared Win32 symbol without
a monolithic `std_win32.zig` and without merging DDraw into Gfx. The result is
three declaration-only shared modules (`std_win32_shell`, `std_win32_base`,
`std_win32_gdi`), PALs that keep behavior and headers, and explicit NO-GO
records for DDraw, audio, and input.

## 2. Frozen architecture

1. **One owner per shared extern.** Every Win32 extern named in §5 is declared
   in exactly one shared module. No PAL keeps a second `pub extern` for a
   shared symbol.
2. **Declaration-only owners.** The three new modules contain only Zig `pub
   extern` declarations, `pub const` types/aliases, and (for the shell owner)
   the injected C prototype string in §5.1. They have no wrapper bodies, no
   state, and no direct `@cInclude` of a Windows-only header. A module with no
   function bodies emits no C call sites, so it emits no synthesized extern
   prototypes of its own.
3. **PALs keep behavior and headers.** PALs keep their `@cInclude` preludes,
   `@isWindows()` guards, local struct layouts, constants, and wrapper logic.
   Platform headers remain the C prototype source for all non-shellapi symbols.
4. **Owner declarations reach callers through the PAL or direct import.**
   A PAL that previously declared a moved extern imports the owner and
   re-exports it under the original name (`pub const X = owner.X;`) or the
   caller imports the owner directly. Either way there is one `pub extern`
   declaration. No PAL keeps a duplicate `pub extern`.
5. **Target-neutral means no unconditional Windows header.** `std_win32_base`
   and `std_win32_shell` are target-neutral modules: they do not include a
   Windows-only header unconditionally, and their call sites are guarded by
   `@isWindows()`. `std_win32_gdi` is Windows-only because every consumer is
   Windows-only, even though the module itself is declaration-only.
6. **No new compiler provider entries.** The `win32_extern_header_map` is not
   extended in Task 11. Symbols already in the map keep the direct-call path;
   symbols absent from the map keep the existing cast path. The binding gate
   keys off the frozen owner tables in this document, not the compiler map.

## 3. Module registry

New modules created by Task 11 (all under `sf/src/`):

| Module | Tier | Responsibility |
|---|---|---|
| `std_win32_shell.zig` | target-neutral | shell32, advapi32 registry, and user32 shell/tray/menu/timer declarations, plus the two shellapi stdcall prototype injections |
| `std_win32_base.zig` | target-neutral | duplicated kernel32 base and user32 window/message declarations |
| `std_win32_gdi.zig` | Windows-only | GDI, bitmap, DC/object, and clipboard declarations |

Modules explicitly **not** created in Task 11:

| Candidate | Ruling |
|---|---|
| `std_win32_ddraw.zig` | NO-GO in I1; I2 may re-open |
| `std_win32_audio.zig` | NO-GO in I1; I2 may re-open |
| `std_win32_input.zig` | NO-GO in I1; I2 may re-open |

No `std_win32.zig` monolith is permitted.

## 4. Header/provider abbreviations

- `mapped` means the symbol is already in `win32_extern_header_map`
  (`sf/src/c89_emit.zig`), so the header-aware direct-call path is available.
- `cast` means the symbol is absent from that map and stays on the existing
  cast path. I1 adds no map entries.
- Header names below are the C declarations the canonical signature mirrors.
  `winreg.h` is reached through `windows.h`; `shellapi.h` is allowed only in
  `std_shell_pal.zig`, and the §5.1 injection must match it exactly.

## 5. Canonical signatures and owner map

Signatures use the Z98 spellings already accepted by the seed compiler. A
`*void` parameter or return is a Win32 handle/pointer; it is ABI-equivalent on
i386. The baseline drift on `GetModuleFileNameA` (`u32` instead of `HMODULE`)
is frozen as `u32` because every M2 caller passes `0`; `ShellExecuteA` is
frozen as `*void` (HINSTANCE shape) and its call site uses `@ptrToInt`. No
choice reintroduces a header conflict.

### 5.1 `std_win32_shell` (target-neutral)

The module carries one injected prelude string. It is the only **new**
hand-written C prototype site allowed in the stdlib after Task 11, and it
replaces the resident injection with an exact-match shellapi prototype. (The
existing `std_net.zig` `gethostname` injection is grandfathered because the
net/WinSock split is deferred; see §7.) The injection keeps `stdcall` correct
on Windows while expanding to nothing on POSIX (`Z98_STDCALL` is empty
off-Windows):

```c
<std_os_prelude.h>
struct _NOTIFYICONDATAA;
Z98_STDCALL int Shell_NotifyIconA(unsigned long, struct _NOTIFYICONDATAA*);
```

The first line is the existing target-neutral prelude. The next two lines are
the frozen exact-match shape of shellapi.h's
`SHSTDAPI_(WINBOOL) Shell_NotifyIconA(DWORD, PNOTIFYICONDATAA)`
(`DWORD` = `unsigned long`; `PNOTIFYICONDATAA` = `struct _NOTIFYICONDATAA*`).
`std_shell_pal.zig` may keep `@cInclude("<shellapi.h>")` for `ShellExecuteA`
because the two `Shell_NotifyIconA` prototypes are now identical.

| Symbol | Canonical Z98 signature | Header | Provider | Tier |
|---|---|---|---|---|
| `Shell_NotifyIconA` | `fn(dwMessage: u32, lpData: *void) i32` | `shellapi.h` | `cast` (exact-match injection) | target-neutral |
| `ShellExecuteA` | `fn(hwnd: *void, lpOperation: [*]const u8, lpFile: [*]const u8, lpParameters: [*]const u8, lpDirectory: [*]const u8, nShowCmd: i32) *void` | `shellapi.h` | `cast` (header in `std_shell_pal`) | target-neutral |
| `RegCreateKeyExA` | `fn(hKey: *void, lpSubKey: [*]const u8, Reserved: u32, lpClass: *void, dwOptions: u32, samDesired: u32, lpSecurityAttributes: *void, phkResult: *void, lpdwDisposition: *u32) i32` | `winreg.h` | `cast` | target-neutral |
| `RegSetValueExA` | `fn(hKey: *void, lpValueName: [*]const u8, Reserved: u32, dwType: u32, lpData: [*]const u8, cbData: u32) i32` | `winreg.h` | `cast` | target-neutral |
| `RegOpenKeyExA` | `fn(hKey: *void, lpSubKey: [*]const u8, ulOptions: u32, samDesired: u32, phkResult: *void) i32` | `winreg.h` | `cast` | target-neutral |
| `RegDeleteValueA` | `fn(hKey: *void, lpValueName: [*]const u8) i32` | `winreg.h` | `cast` | target-neutral |
| `RegCloseKey` | `fn(hKey: *void) i32` | `winreg.h` | `cast` | target-neutral |
| `LoadIconA` | `fn(hInstance: *void, lpIconName: *void) *void` | `windows.h` | `cast` | target-neutral |
| `FindWindowA` | `fn(lpClassName: [*]const u8, lpWindowName: [*]const u8) *void` | `windows.h` | `cast` | target-neutral |
| `GetCursorPos` | `fn(lpPoint: *void) i32` | `windows.h` | `cast` | target-neutral |
| `CreatePopupMenu` | `fn() *void` | `windows.h` | `cast` | target-neutral |
| `AppendMenuA` | `fn(hMenu: *void, uFlags: u32, uIDNewItem: u32, lpNewItem: [*]const u8) i32` | `windows.h` | `cast` | target-neutral |
| `TrackPopupMenu` | `fn(hMenu: *void, uFlags: u32, x: i32, y: i32, nReserved: i32, hWnd: *void, prcRect: *void) i32` | `windows.h` | `cast` | target-neutral |
| `DestroyMenu` | `fn(hMenu: *void) i32` | `windows.h` | `cast` | target-neutral |
| `SetTimer` | `fn(hWnd: *void, nIDEvent: u32, uElapse: u32, lpTimerFunc: *void) u32` | `windows.h` | `cast` | target-neutral |

Frozen shell decisions:

- `Shell_NotifyIconA` is `(u32, *void) -> i32` in Zig. The C injection is
  `int (unsigned long, struct _NOTIFYICONDATAA*)`, exactly matching shellapi.h.
  The resident injection line is deleted; the shared owner's injection replaces
  it. `std_shell_pal.zig` may keep `<shellapi.h>` because the prototypes are
  now identical, so shell + resident + gfx combined TUs are safe.
- `ShellExecuteA` returns `*void` (HINSTANCE shape). Its C prototype is
  shellapi.h's real `HINSTANCE` in `std_shell_pal.zig`;
  `std_shell_pal.shellOpen` compares `@ptrToInt(rc) > 32`.
- `SetTimer` passes `lpTimerFunc` as `*void` (always null in M2). The real
  `TIMERPROC` prototype from `windows.h` remains the C-side declaration.
- `NotifyIconDataA`, `WndClassA`, `Msg`, and `Point` stay PAL-local in
  `std_resident_pal.zig`; only extern declarations move.

### 5.2 `std_win32_base` (target-neutral)

This module owns only the duplicated kernel32 base and user32 window/message
symbols. Unique base-family symbols stay PAL-local (§9) to keep the migration
small. All symbols are covered by `windows.h`, so no injection is required and
the module's declarations emit no C text.

| Symbol | Canonical Z98 signature | Header | Provider | Tier |
|---|---|---|---|---|
| `GetModuleFileNameA` | `fn(hModule: u32, lpFilename: [*]u8, nSize: u32) u32` | `windows.h` | `mapped` | target-neutral |
| `CloseHandle` | `fn(hObject: *void) i32` | `windows.h` | `mapped` | target-neutral |
| `QueryPerformanceCounter` | `fn(lpPerformanceCount: *i64) i32` | `windows.h` | `mapped` | target-neutral |
| `QueryPerformanceFrequency` | `fn(lpFrequency: *i64) i32` | `windows.h` | `mapped` | target-neutral |
| `GetTickCount` | `fn() u32` | `windows.h` | `mapped` | target-neutral |
| `GetStdHandle` | `fn(nStdHandle: i32) *void` | `windows.h` | `mapped` | target-neutral |
| `GetModuleHandleA` | `fn(lpModuleName: *void) *void` | `windows.h` | `mapped` | target-neutral |
| `LoadLibraryA` | `fn(name: [*]const u8) *void` | `windows.h` | `mapped` | target-neutral |
| `GetProcAddress` | `fn(mod: *void, name: [*]const u8) *void` | `windows.h` | `mapped` | target-neutral |
| `FreeLibrary` | `fn(mod: *void) i32` | `windows.h` | `mapped` | target-neutral |
| `RegisterClassA` | `fn(lpWndClass: *void) u16` | `windows.h` | `mapped` | target-neutral |
| `CreateWindowExA` | `fn(ex_style: u32, lpClassName: *void, lpWindowName: *void, dwStyle: u32, x: i32, y: i32, w: i32, h: i32, hWndParent: *void, hMenu: *void, hInstance: *void, lpParam: *void) *void` | `windows.h` | `mapped` | target-neutral |
| `DefWindowProcA` | `fn(hwnd: *void, msg: u32, wparam: u32, lparam: i32) i32` | `windows.h` | `mapped` | target-neutral |
| `DestroyWindow` | `fn(hwnd: *void) i32` | `windows.h` | `mapped` | target-neutral |
| `UnregisterClassA` | `fn(lpClassName: [*]const u8, hInstance: *void) i32` | `windows.h` | `mapped` | target-neutral |
| `TranslateMessage` | `fn(lpMsg: *const void) i32` | `windows.h` | `mapped` | target-neutral |
| `DispatchMessageA` | `fn(lpMsg: *const void) i32` | `windows.h` | `mapped` | target-neutral |
| `PostQuitMessage` | `fn(nExitCode: i32) void` | `windows.h` | `mapped` | target-neutral |
| `SetForegroundWindow` | `fn(hwnd: *void) i32` | `windows.h` | `mapped` | target-neutral |
| `PostMessageA` | `fn(hwnd: *void, msg: u32, wparam: u32, lparam: i32) i32` | `windows.h` | `mapped` | target-neutral |
| `ShowWindow` | `fn(hwnd: *void, cmd: i32) i32` | `windows.h` | `mapped` | target-neutral |
| `UpdateWindow` | `fn(hwnd: *void) i32` | `windows.h` | `mapped` | target-neutral |
| `LoadCursorA` | `fn(inst: *void, name: *void) *void` | `windows.h` | `mapped` | target-neutral |
| `PeekMessageA` | `fn(msg: *void, hwnd: *void, min: u32, max: u32, remove: u32) i32` | `windows.h` | `mapped` | target-neutral |
| `GetClientRect` | `fn(hwnd: *void, rc: *void) i32` | `windows.h` | `mapped` | target-neutral |
| `ClientToScreen` | `fn(hwnd: *void, pt: *void) i32` | `windows.h` | `mapped` | target-neutral |
| `AdjustWindowRect` | `fn(rc: *void, style: u32, menu: i32) i32` | `windows.h` | `mapped` | target-neutral |
| `SetWindowPos` | `fn(hwnd: *void, after: *void, x: i32, y: i32, w: i32, h: i32, flags: u32) i32` | `windows.h` | `mapped` | target-neutral |
| `IsWindow` | `fn(hwnd: *void) i32` | `windows.h` | `mapped` | target-neutral |

Frozen base decisions:

- `GetModuleFileNameA.hModule` stays `u32` because every M2 caller passes `0`
  (a null `HMODULE`); this preserves the target-neutral `std_os.zig` call site
  and is ABI-compatible with the i386 null handle.
- `CreateWindowExA` freezes the `*void` class/title shape. The resident call
  site adds `@ptrCast(*void, ...)`; DDraw and Gfx already use this shape.
- `QueryPerformanceCounter/Frequency` use `*i64` (`LARGE_INTEGER*`); the
  pointer shape is ABI-correct on i386.

### 5.3 `std_win32_gdi` (Windows-only)

Declaration-only; every consumer includes `windows.h`, so no injection is
required. Clipboard is owned here, matching the baseline candidate.

| Symbol | Canonical Z98 signature | Header | Provider | Tier |
|---|---|---|---|---|
| `GetSystemMetrics` | `fn(index: i32) i32` | `windows.h` | `cast` | Windows-only |
| `GetDC` | `fn(hwnd: *void) *void` | `windows.h` | `mapped` | Windows-only |
| `ReleaseDC` | `fn(hwnd: *void, hdc: *void) i32` | `windows.h` | `mapped` | Windows-only |
| `CreateCompatibleDC` | `fn(hdc: *void) *void` | `windows.h` | `mapped` | Windows-only |
| `CreateCompatibleBitmap` | `fn(hdc: *void, w: i32, h: i32) *void` | `windows.h` | `mapped` | Windows-only |
| `CreateBitmap` | `fn(w: i32, h: i32, planes: u32, bits: u32, data: *void) *void` | `windows.h` | `mapped` | Windows-only |
| `CreateDIBSection` | `fn(dc: *void, bmi: *void, usage: u32, bits: **void, section: *void, offset: u32) *void` | `windows.h` | `cast` | Windows-only |
| `SelectObject` | `fn(hdc: *void, obj: *void) *void` | `windows.h` | `mapped` | Windows-only |
| `BitBlt` | `fn(dest: *void, x: i32, y: i32, w: i32, h: i32, src: *void, sx: i32, sy: i32, rop: u32) i32` | `windows.h` | `mapped` | Windows-only |
| `GdiFlush` | `fn() i32` | `windows.h` | `cast` | Windows-only |
| `DeleteDC` | `fn(dc: *void) i32` | `windows.h` | `mapped` | Windows-only |
| `DeleteObject` | `fn(obj: *void) i32` | `windows.h` | `mapped` | Windows-only |
| `DrawIconEx` | `fn(dc: *void, x: i32, y: i32, icon: *void, cx: i32, cy: i32, step: u32, brush: *void, flags: u32) i32` | `windows.h` | `cast` | Windows-only |
| `GetDeviceCaps` | `fn(hdc: *void, index: i32) i32` | `windows.h` | `mapped` | Windows-only |
| `StretchDIBits` | `fn(dc: *void, x_dst: i32, y_dst: i32, w_dst: i32, h_dst: i32, x_src: i32, y_src: i32, w_src: i32, h_src: i32, bits: *void, bmi: *void, usage: u32, rop: u32) i32` | `windows.h` | `mapped` | Windows-only |
| `SetDIBitsToDevice` | `fn(dc: *void, x_dst: i32, y_dst: i32, w_dst: u32, h_dst: u32, x_src: i32, y_src: i32, start_scan: u32, scan_lines: u32, bits: *void, bmi: *void, usage: u32) i32` | `windows.h` | `mapped` | Windows-only |
| `FillRect` | `fn(hdc: *void, rc: *const void, brush: *void) i32` | `windows.h` | `mapped` | Windows-only |
| `CreateSolidBrush` | `fn(color: u32) *void` | `windows.h` | `mapped` | Windows-only |
| `GetStockObject` | `fn(kind: i32) *void` | `windows.h` | `mapped` | Windows-only |
| `SetBkMode` | `fn(hdc: *void, mode: i32) i32` | `windows.h` | `mapped` | Windows-only |
| `SetTextColor` | `fn(hdc: *void, color: u32) u32` | `windows.h` | `mapped` | Windows-only |
| `GetTextMetricsA` | `fn(hdc: *void, tm: *void) i32` | `windows.h` | `mapped` | Windows-only |
| `TextOutA` | `fn(hdc: *void, x: i32, y: i32, s: [*]const u8, len: i32) i32` | `windows.h` | `mapped` | Windows-only |
| `OpenClipboard` | `fn(hwnd: *void) i32` | `windows.h` | `mapped` | Windows-only |
| `EmptyClipboard` | `fn() i32` | `windows.h` | `mapped` | Windows-only |
| `SetClipboardData` | `fn(fmt: u32, data: *void) *void` | `windows.h` | `mapped` | Windows-only |
| `GetClipboardData` | `fn(fmt: u32) *void` | `windows.h` | `mapped` | Windows-only |
| `CloseClipboard` | `fn() i32` | `windows.h` | `mapped` | Windows-only |
| `GlobalAlloc` | `fn(flags: u32, bytes: u32) *void` | `windows.h` | `mapped` | Windows-only |
| `GlobalLock` | `fn(mem: *void) *void` | `windows.h` | `mapped` | Windows-only |
| `GlobalUnlock` | `fn(mem: *void) i32` | `windows.h` | `mapped` | Windows-only |
| `GlobalFree` | `fn(mem: *void) *void` | `windows.h` | `mapped` | Windows-only |
| `GlobalSize` | `fn(mem: *void) u32` | `windows.h` | `mapped` | Windows-only |

## 6. Duplicate-cluster resolution

| Baseline cluster | Frozen owner | Consumers after migration |
|---|---|---|
| `LoadLibraryA`, `GetProcAddress`, `FreeLibrary` | `std_win32_base` | gdi_capture, gfx, ddraw, dinput, dsound |
| `GetModuleHandleA` | `std_win32_base` | ddraw, dinput, gfx, resident |
| `RegisterClassA`, `DefWindowProcA`, `DestroyWindow`, `UnregisterClassA`, `TranslateMessage`, `DispatchMessageA`, `PostQuitMessage`, `SetForegroundWindow` | `std_win32_base` | ddraw, gfx, resident |
| `CreateWindowExA` | `std_win32_base` | ddraw, gfx, resident |
| `CloseHandle` | `std_win32_base` | file, os, resident |
| clipboard API | `std_win32_gdi` | shell, gfx |
| GDI API | `std_win32_gdi` | gdi_capture, gfx |
| `GetModuleFileNameA` | `std_win32_base` | os, shell |
| `QueryPerformanceCounter`, `QueryPerformanceFrequency` | `std_win32_base` | time, dsound |
| `GetTickCount` | `std_win32_base` | time, gfx |
| `GetStdHandle` | `std_win32_base` | stdin, gfx |
| `Shell_NotifyIconA` | `std_win32_shell` | resident |
| shell32/advapi32 shell symbols | `std_win32_shell` | shell, resident |
| POSIX `open`, `close`, `__errno_location` | PAL-local (not Win32) | unchanged |

The window/message cluster also covers the ddraw/gfx-only duplicates
`ShowWindow`, `UpdateWindow`, `LoadCursorA`, `PeekMessageA`, `GetClientRect`,
`ClientToScreen`, `AdjustWindowRect`, `SetWindowPos`, `PostMessageA`, and
`IsWindow`. User32 symbols used by only one PAL (`GetMessageA`, `IsWindowVisible`,
`GetForegroundWindow`, `MsgWaitForMultipleObjectsEx`, `GetKeyState`,
`GetUpdateRect`, `SetWindowTextA`, `SetWindowLongA`, `MessageBoxA`) stay
PAL-local.

## 7. Deferred / NO-GO symbols and modules

These stay local and are not given shared owners in Task 11:

| Subsystem | Symbols/types kept local | Owner | Ruling |
|---|---|---|---|
| DDraw | `DirectDrawCreateFn`, IID_IDirectDraw7 GUID bytes, `IDirectDraw7`, `IDirectDrawSurface7`, `IDirectDrawClipper` vtables and method fn types, DDSURFACEDESC2/DDPIXELFORMAT local structs | `std_ddraw_pal.zig` and `std_gfx_pal.zig` | NO-GO in I1; I2 may re-open. Duplicate vtables are intentional; M2 forbids DDraw/Gfx unification. |
| DirectSound / winmm | `DirectSoundCreateFn`, `IDirectSound`, `IDirectSoundBuffer` vtables and method fn types, DSBUFFERDESC/WAVEFORMATEX local layouts, `waveOutOpen`, `waveOutPrepareHeader`, `waveOutWrite`, `waveOutUnprepareHeader`, `waveOutReset`, `waveOutClose` | `std_dsound_pal.zig` | NO-GO in I1; I2 may re-open. |
| DirectInput | `DirectInput8CreateFn`, `IDirectInput8A`, `IDirectInputDevice8A` vtables and method fn types, DIDATAFORMAT/DIDEVCAPS/DIDEVICEOBJECTDATA local layouts, `GetAsyncKeyState` | `std_dinput_pal.zig` | NO-GO in I1; I2 may re-open. |
| Dynamic APIs | `GetCursorInfo` fn type, `GetDIBits` fn type | `std_gdi_capture.zig`, `std_gfx_pal.zig` | Not static imports; stay local. |
| WinSock / net | all winsock externs plus `gethostname`, `gethostbyname`, `ioctlsocket`, `shutdown`, `WSAAsyncSelect` | `std_net.zig`, `std_wsa_async.zig` | Split deferred; no shared module. |
| POSIX CRT | `open`, `close`, `__errno_location`, `fork`/`execv`/`waitpid`/`ptrace`/`getpid`/`kill`/`dup2`, `read`/`write`/`syscall`/`fsync`/`unlink`/`rename`/`access`/`stat`/`fstat`, `opendir`/`readdir`/`closedir`, `gettimeofday`/`settimeofday`, `mmap`/`mprotect`/`munmap` | existing PALs | Out of scope (not Win32); stays local. |

The DDraw duplicate vtables and the audio/input vtables are **type definitions
and function-pointer fields**, not extern symbol declarations. They are not
counted as "multiple owners" by the binding gate. If I2 upgrades a subsystem,
it must delete that row from this table, name the new module, add its exact
symbols/signatures, and update §11.

## 8. Frozen `Shell_NotifyIconA` conflict resolution

This is the hard blocker from Task 10 and the pilot for Task 11c:

1. `std_win32_shell.zig` adds the exact-match injection in §5.1. It is the
   only new hand-written C prototype site in the stdlib (the pre-existing
   `std_net.zig` `gethostname` injection stays under the deferred net split).
2. `std_shell_pal.zig` keeps `@cInclude("<shellapi.h>")` for `ShellExecuteA`
   but deletes its own `Shell_NotifyIconA`/`ShellExecuteA` extern
   declarations. It imports `std_win32_shell` for them.
3. `std_resident_pal.zig` deletes the old injected `@cInclude` line and its
   `Shell_NotifyIconA` extern declaration; it imports `std_win32_shell` and
   calls the shared declaration.
4. The shared injection and shellapi.h are compatible: both declare
   `int __stdcall Shell_NotifyIconA(unsigned long, struct _NOTIFYICONDATAA*)`.
   This remains true when `std_gfx_pal` pulls in a non-lean `<windows.h>` and
   therefore shellapi.h. The binding gate must fail if the injected text
   drifts from the exact-match form.
5. `repro/mi_matrix/win_m2_shell_resident_xmod/` must change from
   `XRUNRC=GCCFAIL` to a successful build/run after 11c.

Rationale: the resident's old injection used `unsigned int` and `void*`; the
header uses `DWORD` (`unsigned long`) and `PNOTIFYICONDATAA*`
(`struct _NOTIFYICONDATAA*`). C89 treats those as conflicting prototypes.
Matching the header exactly lets the injection and the header coexist in every
combined TU, and the `stdcall` prototype keeps the correct i386 `ret $N`
convention instead of falling back to an implicit cdecl declaration.

## 9. PALs that keep local declarations

| PAL/module | Keeps local |
|---|---|
| `std_os_pal.zig` | `GetCurrentDirectoryA`, `getcwd`, `getenv`, `pal_getenv`, POSIX process/debug externs, Win32 debug API externs (`CreateProcessA` … `TerminateProcess`, except `CloseHandle`, which moves to base) |
| `std_file_pal.zig` | `CreateFileA`, `ReadFile`, `WriteFile`, `FlushFileBuffers`, `GetFileAttributesA`, `DeleteFileA`, `MoveFileA`, `FindFirstFileA`, `FindNextFileA`, `FindClose`, `Win32FindDataA`, `pal_file_*`, POSIX file/dir externs, `PosixDirent` |
| `std_time_pal.zig` | `TimeVal`, `gettimeofday`, `z98_time_monotonic_ns`, `z98_time_clock_monotonic_available`, `time`, `pal_wallclock_unix`, `WinSystemTime`, `SetSystemTime`, `settimeofday` |
| `std_page_pal.zig` | `mmap`, `mprotect`, `munmap`, `VirtualAlloc`, `VirtualFree`, all page constants |
| `std_stdin_pal.zig` | no extern after `GetStdHandle` moves; imports `std_win32_base` |
| `std_shell_pal.zig` | `CreateDirectoryA`; clipboard until 11e; local constants/helpers |
| `std_resident_pal.zig` | `WndClassA`, `Point`, `Msg`, `NotifyIconDataA`, local constants and dispatch state |
| `std_gfx_pal.zig` | DDraw/Gfx vtables/GUIDs; unique user32 symbols listed in §6; local constants/state |
| `std_ddraw_pal.zig` | DDraw vtables/GUIDs/local layouts; unique constants |
| `std_dinput_pal.zig` | DInput vtables/local layouts; `GetAsyncKeyState`; callback |
| `std_dsound_pal.zig` | DSound/waveOut vtables/local layouts; waveOut externs |
| `std_gdi_capture.zig` | local `CursorInfo`, `BitmapInfoHeader`, `GetCursorInfoFn`, constants; imports `std_win32_gdi` and `std_win32_base` |
| `std_net.zig`, `std_wsa_async.zig` | all net externs and preludes |

## 10. Migration order

The order keeps the hard conflict fix first and defers high risk last. The
binding gate runs only at 11g, after all migrations.

1. **11c — shell/tray pilot.** Create `std_win32_shell.zig`; migrate
   `std_shell_pal` (Reg*, ShellExecuteA) and `std_resident_pal`
   (Shell_NotifyIconA, tray/menu/timer). Replace the resident injection with
   the exact-match shell owner injection; `std_shell_pal` keeps shellapi.h for
   ShellExecuteA. Keep resident window/message and kernel32 declarations local
   for now. Task 10 repro must build and run.
2. **11d — base declarations.** Create `std_win32_base.zig`; migrate the
   duplicated kernel32/user32 declarations across `std_os_pal`,
   `std_file_pal`, `std_time_pal`, `std_stdin_pal`, `std_shell_pal`
   (`GetModuleFileNameA`), and `std_resident_pal` (GetModuleHandleA,
   CloseHandle, window/message). `std_page_pal` has no overlapping declaration
   and is unchanged. Resident is included because it has no later step and the
   frozen one-owner rule requires it; the five named target-neutral PALs
   remain the mandatory subset. Keep native/Linux builds working.
3. **11e — GDI/capture/clipboard.** Create `std_win32_gdi.zig`; migrate
   `std_gdi_capture` and `std_gfx_pal` GDI symbols plus the clipboard subset in
   `std_shell_pal` and `std_gfx_pal`. Also migrate the base-owned generic
   loader/module/tick/std-handle and window/message declarations in
   `std_gfx_pal`. Shell imports GDI for clipboard.
4. **11f — DDraw/audio/input.** Follow I2. Default is NO-GO: leave §7 local and
   record a durable note. Migrate the base-owned generic loader/module/QPC and
   window/message declarations still local in `std_ddraw_pal`,
   `std_dinput_pal`, and `std_dsound_pal`; their DDraw/input/audio-specific
   declarations stay local under the NO-GO row. Migrate a subsystem-specific
   owner only if I2 proves it safe and updates §7/§11.
5. **11g — gate, full gate, seed v160, z98shot revalidation.** No owner map
   change is permitted in 11g.

Transient states are allowed during 11c-11e (for example, shell clipboard is
local until 11e); the final state after 11f must match §5-§7 exactly.

## 11. Module and seed-count delta

Frozen I1 count (the three GO modules):

| Record | v159 | v160 expected | Delta |
|---|---:|---:|---:|
| std files (`std.zig` + `std_*.zig`) | 85 | 88 | +3 |
| `std_*.zig` files | 84 | 87 | +3 |
| by-path modules | 67 | 70 | +3 |
| by-path public/core | 55 | 58 | +3 |
| by-path `*_pal` | 11 | 11 | 0 |
| by-path `std_rootca_data` | 1 | 1 | 0 |

The three new modules are `std_win32_shell.zig`, `std_win32_base.zig`, and
`std_win32_gdi.zig`. They are not re-exported by `std.zig`, not `*_pal`
companions, and not data, so they count as by-path public/core. Task 11g must
re-derive the exact `sf/src/std*.zig` counts and the archive/zip/manifest
generation counts; historical v158/v159 counts stay historical.

If I2 upgrades a deferred subsystem, it must update this table and §7 before
any code is written. No other count change is authorized in Task 11.

## 12. Binding gate contract (consumed by 11g)

`scripts/stdlib/check_win32_bindings.sh` must treat §5 as the authoritative
owner registry:

- fail if a shared symbol is declared as `pub extern` in more than one module;
- fail if a §5 symbol has no owner entry;
- fail if two declarations of the same symbol have different canonical
  signatures;
- fail if a Windows-only symbol appears in a target-neutral owner module, or a
  target-neutral symbol is forced into a Windows-only import closure;
- fail if `<shellapi.h>` appears outside `std_shell_pal.zig`;
- fail if the §5.1 injection text drifts from
  `Z98_STDCALL int Shell_NotifyIconA(unsigned long, struct _NOTIFYICONDATAA*);`;
- fail if a new hand-written C prototype other than the §5.1 injection appears
  in `sf/src/std_*.zig` (the `std_net.zig` `gethostname` injection is the one
  grandfathered exception);
- ignore function-pointer fields and local type definitions in §7 (they are
  not extern symbol owners).

I2 re-open rule: unless I2 records a specific migrate-now decision with the
new module name, symbols, signatures, and updated counts, the NO-GO rows in §7
remain frozen.

## 13. Risks and constraints

- Win9x/MinGW local struct layouts and COM vtables stay local; they are not
  safe to centralize blindly. This is why DDraw/audio/input are NO-GO in I1.
- Target-neutral owners must not carry an unconditional Windows header. The
  shell injection uses the existing `std_os_prelude.h` + `Z98_STDCALL` pattern,
  which expands to nothing on POSIX.
- `GetModuleFileNameA` keeps `hModule: u32` and `ShellExecuteA` keeps a
  pointer-shaped return; both are cast-path decisions that avoid touching
  target-neutral public modules.
- The three new modules must be copied into the stdlib work-lib during 11g, and
  the seed count must be derived, not assumed from this table.
- No new provider/map entry is authorized; a symbol that needs a header-aware
  direct call would require a separate plan decision.

## 14. GO / NO-GO verdict and frozen contract

**Verdict: GO** to continue Task 11 under this frozen contract, with the
following NO-GO carve-outs.

GO:

- Create `std_win32_shell.zig`, `std_win32_base.zig`, `std_win32_gdi.zig`.
- Implement 11c (shell/tray pilot), 11d (base), 11e (GDI/capture/clipboard),
  and 11g (gate/full gate/seed v160) exactly as ordered in §10.
- Keep the target-neutral tiers, canonical signatures, and header/provider
  entries in §5.

NO-GO in I1:

- No `std_win32_ddraw.zig`, `std_win32_audio.zig`, or `std_win32_input.zig`.
- No net/WinSock shared module.
- No DDraw/Gfx unification.
- No `<shellapi.h>` outside `std_shell_pal` and no new hand-written C
  prototype outside the §5.1 injection (the `std_net.zig` `gethostname`
  injection is grandfathered).
- No new `win32_extern_header_map` entries.

I2 may re-open only DDraw, audio, input, and signature drift that I1 could not
settle, and only by amending §7/§11 before writing code. Any other change
requires a plan amendment.

### Frozen contract (must hold at the 11g gate)

1. Exactly three new modules exist: `std_win32_shell.zig`,
   `std_win32_base.zig`, `std_win32_gdi.zig`.
2. §5 is the single symbol -> owner -> canonical-signature table.
3. The only new hand-written C prototype in the stdlib is the §5.1
   exact-match `Shell_NotifyIconA` injection; the pre-existing `std_net.zig`
   `gethostname` injection remains under the deferred net split.
4. `<shellapi.h>` appears only in `std_shell_pal.zig`; the §5.1 injection
   remains textually exact-match so header and injection can coexist.
5. `std_shell_pal` and `std_resident_pal` no longer declare
   `Shell_NotifyIconA` themselves; the Task 10 repro builds and runs.
6. DDraw/audio/input declarations stay PAL-local and are recorded NO-GO in §7
   unless I2 amends this document.
7. Seed v160 has 88 std files / 87 `std_*.zig` / by-path 70 (58 public/core +
   11 PAL + 1 data) for the three-module contract.
8. The fixed point remains `9b0f17fb245692bd4a93bc8008d4ef7c`.
