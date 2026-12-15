# Z98 P5-M2 Win32 Binding Ownership Design

Status: Task 11a / I1 frozen ownership contract, plus Task 11b / I2 high-risk
exception resolution (NO-GO/defer in §15). Docs only; no product or seed change
in either step.
Date: 2026-12-04
Worktree: `.worktrees/p5-m2-bytes-in-out`
Branch: `p5/m2-bytes-in-out`
HEAD at I1 freeze: `c0d47f98`
HEAD at I2 resolution: `33415074`
Baseline: `docs/superpowers/specs/2026-12-04-z98-win32-binding-ownership-baseline.md`
Seed at freeze: v159, fixed point `9b0f17fb245692bd4a93bc8008d4ef7c`
Authority: the amended Task 11 plan. This document freezes only what Task 11a
requires. Task 11b (I2) re-opened only the high-risk exceptions named in §7
under the rule in §12 and resolved them in §15; no other freeze changes.

## 1. Purpose and result

Task 10 proved that `std_shell` + `std_resident` cannot share one translation
unit because `std_shell_pal.zig` includes `<shellapi.h>` while
`std_resident_pal.zig` injects a different `Shell_NotifyIconA` prototype. The
same duplication inventory is recorded in the baseline and blocks `z98drop`,
`z98res`, and any combined import.

This design establishes one declaration owner for every symbol Task 11
centralizes, without a monolithic `std_win32.zig` and without merging DDraw
into Gfx. The result is three declaration-only shared modules
(`std_win32_shell`, `std_win32_base`, `std_win32_gdi`), PAL-local declarations
for every symbol outside the approved step scope, and explicit NO-GO records
for DDraw, audio, and input. Task 11b (I2) re-opened only those exceptions and
the `CreateWindowExA` signature drift; it confirmed every I1 NO-GO/defer with
source evidence in §15 and did not authorize a fourth shared module.

## 2. Frozen architecture

1. **One owner per centralized extern.** Every Win32 extern named in §5 is
   declared in exactly one shared module; no PAL keeps a second `pub extern`
   for a §5 symbol. Symbols outside §5 are owned by one local PAL each, except
   the explicitly frozen deferred duplicates in §6/§7.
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
   and `std_win32_shell` are target-neutral owner modules: they do not require
   a Windows-only header unconditionally. Their consumers keep the existing
   guards: `std_resident_pal` is target-neutral and guards Win32 calls with
   `@isWindows()`, while `std_shell_pal` is Windows-only and may import the
   target-neutral shell owner. `std_win32_gdi` is Windows-only because every
   consumer is Windows-only, even though the module itself is declaration-only.
6. **No new compiler provider entries.** The `win32_extern_header_map` is not
   extended in Task 11. Symbols already in the map keep the direct-call path;
   symbols absent from the map keep the existing cast path. The binding gate
   keys off the frozen owner tables in this document, not the compiler map.

## 3. Module registry

New modules created by Task 11 (all under `sf/src/`):

| Module | Tier | Responsibility |
|---|---|---|
| `std_win32_shell.zig` | target-neutral | shell32, advapi32 registry, user32 shell/tray/menu/timer, and the user32 clipboard family used by `std_shell_pal`/`std_gfx_pal`; carries the one `Shell_NotifyIconA` prototype injection |
| `std_win32_base.zig` | target-neutral | only the two 11d-approved overlapping declarations that can be centralized without extending step scope: `GetTickCount` (time → gfx) and `GetStdHandle` (stdin → gfx) |
| `std_win32_gdi.zig` | Windows-only | only the GDI DC/object/blit declarations duplicated between `std_gdi_capture` and `std_gfx_pal` |

Modules explicitly **not** created in Task 11:

| Candidate | Ruling |
|---|---|
| `std_win32_ddraw.zig` | NO-GO in I1; I2 re-opened and confirmed NO-GO (§15.1) |
| `std_win32_audio.zig` | NO-GO in I1; I2 re-opened and confirmed NO-GO (§15.2) |
| `std_win32_input.zig` | NO-GO in I1; I2 re-opened and confirmed NO-GO (§15.3) |

No `std_win32.zig` monolith is permitted. I2 authorizes no fourth shared
declaration module; the frozen new-module count remains three (§11).

## 4. Header/provider abbreviations

- `mapped` means the symbol is already in `win32_extern_header_map`
  (`sf/src/c89_emit.zig`), so the header-aware direct-call path is available.
- `cast` means the symbol is absent from that map and stays on the existing
  cast path. I1 adds no map entries.
- Header names below are the C declarations the canonical signature mirrors.
  `winreg.h` is reached through `windows.h`; `shellapi.h` is allowed only in
  `std_shell_pal.zig`, and the §5.1 injection must stay type-compatible with it.

## 5. Canonical signatures and owner map

Signatures use the Z98 spellings already accepted by the seed compiler. A
`*void` parameter or return is a Win32 handle/pointer; it is ABI-equivalent on
i386. The baseline drift on `GetModuleFileNameA` (`u32` instead of `HMODULE`)
is frozen as `u32` because every M2 caller passes `0`; `ShellExecuteA` is
frozen as `*void` (HINSTANCE shape) and its call site uses `@ptrToInt`. No
choice reintroduces a header conflict.

### 5.1 `std_win32_shell` (target-neutral)

The module carries one injected prelude string. It is the only **new**
hand-written C prototype site allowed in the stdlib after Task 11.
(The existing `std_net.zig` `gethostname` injection is grandfathered because the
net/WinSock split is deferred; see §7.) On `_WIN32` the injection includes the
authoritative `<shellapi.h>` before any declaration and omits the hand
prototype; on POSIX it keeps a type-compatible fallback so the `stdcall`
spelling survives without the Windows header (`Z98_STDCALL` is empty
off-Windows):

```c
<std_os_prelude.h>
#ifdef _WIN32
#include <shellapi.h>
#else
struct _NOTIFYICONDATAA;
int Z98_STDCALL Shell_NotifyIconA(unsigned long, struct _NOTIFYICONDATAA*);
#endif
```

The first line is the existing target-neutral prelude. On `_WIN32` the next
line pulls shellapi.h's declaration first; the `#else` branch keeps the frozen
fallback shape of shellapi.h's
`SHSTDAPI_(WINBOOL) Shell_NotifyIconA(DWORD, PNOTIFYICONDATAA)`
(`DWORD` = `unsigned long`; `PNOTIFYICONDATAA` = `struct _NOTIFYICONDATAA*`).
The fallback spelling is `int` without `DECLSPEC_IMPORT`, while shellapi uses
`WINBOOL` with `DECLSPEC_IMPORT`; those are type-compatible for a C89 prototype
on i386, but they are **not declaration-order safe**. OWC rejects the fallback
when it precedes shellapi.h with E1057 "modifiers disagree". The invariant is
therefore order, not just type compatibility: shellapi.h must be reached
first. `std_shell_pal.zig` may keep `@cInclude("<shellapi.h>")` for
`ShellExecuteA`.

| Symbol | Canonical Z98 signature | Header | Provider | Tier |
|---|---|---|---|---|
| `Shell_NotifyIconA` | `fn(dwMessage: u32, lpData: *void) i32` | `shellapi.h` | `cast` (type-compatible injection) | target-neutral |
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
| `OpenClipboard` | `fn(hwnd: *void) i32` | `windows.h` | `mapped` | target-neutral |
| `EmptyClipboard` | `fn() i32` | `windows.h` | `mapped` | target-neutral |
| `SetClipboardData` | `fn(fmt: u32, data: *void) *void` | `windows.h` | `mapped` | target-neutral |
| `GetClipboardData` | `fn(fmt: u32) *void` | `windows.h` | `mapped` | target-neutral |
| `CloseClipboard` | `fn() i32` | `windows.h` | `mapped` | target-neutral |
| `GlobalAlloc` | `fn(flags: u32, bytes: u32) *void` | `windows.h` | `mapped` | target-neutral |
| `GlobalLock` | `fn(mem: *void) *void` | `windows.h` | `mapped` | target-neutral |
| `GlobalUnlock` | `fn(mem: *void) i32` | `windows.h` | `mapped` | target-neutral |
| `GlobalFree` | `fn(mem: *void) *void` | `windows.h` | `mapped` | target-neutral |
| `GlobalSize` | `fn(mem: *void) u32` | `windows.h` | `mapped` | target-neutral |

Frozen shell decisions:

- `Shell_NotifyIconA` is `(u32, *void) -> i32` in Zig. On Windows the C
  declaration is `<shellapi.h>`, included first by the shared injection; the
  `int (unsigned long, struct _NOTIFYICONDATAA*)` hand prototype is the
  non-Windows fallback only. The resident injection line is deleted; the shared
  owner's injection replaces it. `std_shell_pal.zig` may keep `<shellapi.h>`,
  and shell + resident + gfx combined TUs are safe because no consumer reaches
  a `Shell_NotifyIconA` declaration before shellapi.h.
- `ShellExecuteA` returns `*void` (HINSTANCE shape). Its C prototype is
  shellapi.h's real `HINSTANCE` in `std_shell_pal.zig`;
  `std_shell_pal.shellOpen` compares `@ptrToInt(rc) > 32`.
- The clipboard family is owned here because `std_shell_pal` is migrated in
  11c and `std_gfx_pal` in 11e; putting it in GDI would force an out-of-scope
   shell change in 11e.
- `SetTimer` passes `lpTimerFunc` as `*void` (always null in M2). The real
  `TIMERPROC` prototype from `windows.h` remains the C-side declaration.
- `NotifyIconDataA`, `WndClassA`, `Msg`, and `Point` stay PAL-local in
  `std_resident_pal.zig`; only extern declarations move.

### 5.2 `std_win32_base` (target-neutral)

This module is deliberately minimal. It owns only the overlapping declarations
that can be migrated entirely inside the allowed step scope: `GetTickCount`
(`std_time_pal` in 11d → `std_gfx_pal` in 11e) and `GetStdHandle`
(`std_stdin_pal` in 11d → `std_gfx_pal` in 11e). Any other shared base symbol
stays local because at least one consumer is outside 11d/11e (resident or shell)
or is NO-GO (ddraw/dinput/dsound); moving it would extend plan scope. All
symbols are covered by `windows.h`, so no injection is required and the
module's declarations emit no C text.

| Symbol | Canonical Z98 signature | Header | Provider | Tier |
|---|---|---|---|---|
| `GetTickCount` | `fn() u32` | `windows.h` | `mapped` | target-neutral |
| `GetStdHandle` | `fn(nStdHandle: i32) *void` | `windows.h` | `mapped` | target-neutral |

Frozen base decisions:

- 11d migrates `GetTickCount` from `std_time_pal` and `GetStdHandle` from
  `std_stdin_pal`; 11e migrates the gfx copies. No other PAL changes in 11d.
- `std_page_pal` has no approved overlapping declaration; it is unchanged.
- `GetModuleFileNameA`, `CloseHandle`, `QueryPerformanceCounter`,
  `QueryPerformanceFrequency`, `GetModuleHandleA`, `LoadLibraryA`,
  `GetProcAddress`, `FreeLibrary`, and the whole user32 window/message set stay
  local (§7/§9). Their other consumers are resident/shell (outside 11d/11e) or
  ddraw/dinput/dsound (NO-GO), so centralizing them would extend scope or create
  multiple owners.

### 5.3 `std_win32_gdi` (Windows-only)

Declaration-only; every consumer includes `windows.h`, so no injection is
required. It owns only the GDI declarations duplicated between
`std_gdi_capture` and `std_gfx_pal`; GDI symbols used by only one of them stay
local.

| Symbol | Canonical Z98 signature | Header | Provider | Tier |
|---|---|---|---|---|
| `GetDC` | `fn(hwnd: *void) *void` | `windows.h` | `mapped` | Windows-only |
| `ReleaseDC` | `fn(hwnd: *void, hdc: *void) i32` | `windows.h` | `mapped` | Windows-only |
| `CreateCompatibleDC` | `fn(hdc: *void) *void` | `windows.h` | `mapped` | Windows-only |
| `SelectObject` | `fn(hdc: *void, obj: *void) *void` | `windows.h` | `mapped` | Windows-only |
| `BitBlt` | `fn(dest: *void, x: i32, y: i32, w: i32, h: i32, src: *void, sx: i32, sy: i32, rop: u32) i32` | `windows.h` | `mapped` | Windows-only |
| `DeleteDC` | `fn(dc: *void) i32` | `windows.h` | `mapped` | Windows-only |
| `DeleteObject` | `fn(obj: *void) i32` | `windows.h` | `mapped` | Windows-only |

Frozen GDI decisions:

- `GetSystemMetrics`, `CreateDIBSection`, `GdiFlush`, and `DrawIconEx` stay
  local to `std_gdi_capture`; the gfx-only bitmap, text, brush, and DIB blit
  declarations stay local to `std_gfx_pal` (§9).
- Clipboard is owned by `std_win32_shell`, not GDI, because 11e may not modify
  `std_shell_pal`.

## 6. Duplicate-cluster resolution

| Baseline cluster | Frozen final owner | Consumers after migration |
|---|---|---|
| `Shell_NotifyIconA` | `std_win32_shell` (11c, injected) | resident |
| shell32/advapi32 shell symbols | `std_win32_shell` (11c) | shell, resident |
| user32 tray/menu/timer (`LoadIconA`, `FindWindowA`, `GetCursorPos`, `CreatePopupMenu`, `AppendMenuA`, `TrackPopupMenu`, `DestroyMenu`, `SetTimer`) | `std_win32_shell` (11c) | resident |
| clipboard API | `std_win32_shell` (11c shell; 11e gfx) | shell, gfx |
| `GetTickCount` | `std_win32_base` (11d time; 11e gfx) | time, gfx |
| `GetStdHandle` | `std_win32_base` (11d stdin; 11e gfx) | stdin, gfx |
| GDI duplicated API (`GetDC`, `ReleaseDC`, `CreateCompatibleDC`, `SelectObject`, `BitBlt`, `DeleteDC`, `DeleteObject`) | `std_win32_gdi` (11e) | gdi_capture, gfx |
| `LoadLibraryA`, `GetProcAddress`, `FreeLibrary` | PAL-local | gdi_capture, gfx, ddraw, dinput, dsound (deferred duplicate; ddraw/input/dsound NO-GO) |
| `GetModuleHandleA` | PAL-local | ddraw, dinput, gfx, resident (deferred duplicate) |
| core window/message cluster (`RegisterClassA`, `DefWindowProcA`, `DestroyWindow`, `UnregisterClassA`, `TranslateMessage`, `DispatchMessageA`, `PostQuitMessage`, `SetForegroundWindow`) | PAL-local | resident, gfx, ddraw (deferred duplicate; identical signatures) |
| `CreateWindowExA` | PAL-local | resident, gfx, ddraw; **named deferred pair confirmed by I2 (§15.4)** (resident `u32, [*]const u8, [*]const u8, ...` vs gfx/ddraw `u32, *void, *void, ...`; ABI-equivalent on i386) |
| gfx+ddraw-only window/message (`ShowWindow`, `UpdateWindow`, `LoadCursorA`, `PeekMessageA`, `GetClientRect`, `ClientToScreen`, `AdjustWindowRect`, `SetWindowPos`, `IsWindow`) | PAL-local | gfx, ddraw (deferred duplicate; identical signatures) |
| `PostMessageA` | PAL-local | resident, gfx (deferred duplicate; identical signatures) |
| `CloseHandle` | PAL-local | file, os, resident (deferred duplicate) |
| `GetModuleFileNameA` | PAL-local | os, shell (deferred duplicate) |
| `QueryPerformanceCounter`, `QueryPerformanceFrequency` | PAL-local | time, dsound (deferred duplicate; dsound NO-GO) |
| POSIX `open`, `close`, `__errno_location` | PAL-local (not Win32) | unchanged |
| WinSock/WSA symbols | PAL-local (net split deferred) | unchanged |

Deferred duplicates are explicit and frozen in §7: they retain identical
canonical signatures in each local owner and are exempt from the shared-owner
"multiple owners" failure only while listed there. The one exception is
`CreateWindowExA`, whose resident and gfx/ddraw shapes already differ; I2
confirmed in §15.4 that the two shapes are ABI-equivalent on i386 and are the
only named deferred pair rather than a silently accepted wildcard. User32
symbols used by only one PAL (`GetMessageA`,
`IsWindowVisible`, `GetForegroundWindow`, `MsgWaitForMultipleObjectsEx`,
`GetKeyState`, `GetUpdateRect`, `SetWindowTextA`, `SetWindowLongA`,
`MessageBoxA`, `GetEnvironmentVariableA`) stay PAL-local as unique owners.

## 7. Deferred / NO-GO symbols and modules

These stay local and are not given shared owners in Task 11:

| Subsystem | Symbols/types kept local | Owner | Ruling |
|---|---|---|---|
| DDraw | `DirectDrawCreateFn`, IID_IDirectDraw7 GUID bytes, `IDirectDraw7`, `IDirectDrawSurface7`, `IDirectDrawClipper` vtables and method fn types, DDSURFACEDESC2/DDPIXELFORMAT local structs | `std_ddraw_pal.zig` and `std_gfx_pal.zig` | NO-GO in I1; I2 re-opened and confirmed NO-GO (§15.1). Duplicate vtables are intentional and already diverge; M2 forbids DDraw/Gfx unification. |
| DirectSound / winmm | `DirectSoundCreateFn`, `IDirectSound`, `IDirectSoundBuffer` vtables and method fn types, DSBUFFERDESC/WAVEFORMATEX local layouts, `waveOutOpen`, `waveOutPrepareHeader`, `waveOutWrite`, `waveOutUnprepareHeader`, `waveOutReset`, `waveOutClose` | `std_dsound_pal.zig` | NO-GO in I1; I2 re-opened and confirmed NO-GO (§15.2). Single Windows-only PAL owner; no duplicate extern/vtable to centralize. |
| DirectInput | `DirectInput8CreateFn`, `IDirectInput8A`, `IDirectInputDevice8A` vtables and method fn types, DIDATAFORMAT/DIDEVCAPS/DIDEVICEOBJECTDATA local layouts, `GetAsyncKeyState` | `std_dinput_pal.zig` | NO-GO in I1; I2 re-opened and confirmed NO-GO (§15.3). Single Windows-only PAL owner; no duplicate extern/vtable to centralize. |
| Dynamic APIs | `GetCursorInfo` fn type, `GetDIBits` fn type | `std_gdi_capture.zig`, `std_gfx_pal.zig` | Not static imports; stay local. |
| WinSock / net | all winsock externs plus `gethostname`, `gethostbyname`, `ioctlsocket`, `shutdown`, `WSAAsyncSelect`. Signature drift deliberately deferred: `gethostbyname` returns `usize` where winsock returns a pointer, `ioctlsocket` takes `*u32` where winsock takes `u_long*`, and `shutdown` returns `void` where winsock returns `int`. | `std_net.zig`, `std_wsa_async.zig` | Split and drift deferred; no shared module and no signature change in Task 11. |
| POSIX CRT | `open`, `close`, `__errno_location`, `fork`/`execv`/`waitpid`/`ptrace`/`getpid`/`kill`/`dup2`, `read`/`write`/`syscall`/`fsync`/`unlink`/`rename`/`access`/`stat`/`fstat`, `opendir`/`readdir`/`closedir`, `gettimeofday`/`settimeofday`, `mmap`/`mprotect`/`munmap` | existing PALs | Out of scope (not Win32); stays local. |
| `CreateWindowExA` named deferred pair | resident shape: `fn(ex_style: u32, lpClassName: [*]const u8, lpWindowName: [*]const u8, dwStyle: u32, x: i32, y: i32, w: i32, h: i32, hWndParent: *void, hMenu: *void, hInstance: *void, lpParam: *void) *void`; gfx/ddraw shape: `fn(ex_style: u32, lpClassName: *void, lpWindowName: *void, dwStyle: u32, x: i32, y: i32, w: i32, h: i32, hWndParent: *void, hMenu: *void, hInstance: *void, lpParam: *void) *void` | `std_resident_pal.zig`, `std_gfx_pal.zig`, `std_ddraw_pal.zig` | I2 re-opened and confirmed this remains a deferred pair (§15.4): the shapes differ only in `LPCSTR`/`LPVOID` pointer spelling, are ABI-equivalent on i386, and share the same `windows.h` C prototype. The 11g gate must recognize exactly these two shapes as the named deferred pair, fail on any third/different shape, and never wildcard `CreateWindowExA`. |
| Deferred local base symbols | `LoadLibraryA`, `GetProcAddress`, `FreeLibrary`, `GetModuleHandleA`, the window/message cluster except `CreateWindowExA`, `CloseHandle`, `GetModuleFileNameA`, `QueryPerformanceCounter`, `QueryPerformanceFrequency` | their current PALs | Not migrated by 11d/11e/11f: at least one consumer is resident/shell (outside 11d/11e) or ddraw/dinput/dsound (NO-GO). Each keeps one canonical signature in every local owner. |

The DDraw duplicate vtables and the audio/input vtables are **type definitions
and function-pointer fields**, not extern symbol declarations. They are not
counted as "multiple owners" by the binding gate. Likewise, the deferred local
base symbols in the last row are exempt from the shared-owner "multiple owners"
failure only because they are explicitly listed here with identical canonical
signatures; any new duplicate or signature drift fails. `CreateWindowExA` is the
single named exception: it is a confirmed deferred pair, not a silently accepted
wildcard. The gate must compare it against the two signatures above and fail on
anything else (including a third spelling or a missing entry). I2 made no
migrate-now upgrade, so it did not rewrite these rows or §11; §15 records the
evidence and the 11g obligations. Any later upgrade still requires a plan
amendment and must delete or rewrite the affected row, name the new module or
chosen shape, add its exact symbols/signatures, and update §11.

## 8. Frozen `Shell_NotifyIconA` conflict resolution

This is the hard blocker from Task 10 and the pilot for Task 11c:

1. `std_win32_shell.zig` adds the type-compatible injection in §5.1. It is
   the only new hand-written C prototype site in the stdlib (the pre-existing
   `std_net.zig` `gethostname` injection stays under the deferred net split).
2. `std_shell_pal.zig` keeps `@cInclude("<shellapi.h>")` for `ShellExecuteA`
   but deletes its own `ShellExecuteA` extern declaration. It never declared
   `Shell_NotifyIconA` (only the header did); its shared declaration now comes
   from `std_win32_shell`.
3. `std_resident_pal.zig` deletes the old injected `@cInclude` line and its
   `Shell_NotifyIconA` extern declaration; it imports `std_win32_shell` and
   calls the shared declaration.
4. Declaration order is part of the contract. On `_WIN32` the shared injection
   includes `<shellapi.h>` first and keeps the hand prototype only in the
   non-Windows `#else` branch. Type compatibility alone was insufficient: OWC
   rejects a hand prototype that precedes shellapi.h with E1057 "modifiers
   disagree", and the post-M4D repair (Task 1F) moved the ordering into the
   shared source. The binding gate must fail if the injection drifts from the
   frozen form, and `scripts/compiler/check_shellapi_order.sh` must fail if a
   hand `Shell_NotifyIconA` prototype precedes `<shellapi.h>` in the emitted
   `std_win32_shell` header.
5. `repro/mi_matrix/win_m2_shell_resident_xmod/` must change from
   `XRUNRC=GCCFAIL` to a successful build/run after 11c.

Rationale: the resident's old injection used `unsigned int` and `void*`; the
header uses `DWORD` (`unsigned long`) and `PNOTIFYICONDATAA*`
(`struct _NOTIFYICONDATAA*`). C89 treats those as conflicting prototypes. The
type-compatible fallback spelling fixes the type mismatch, and the `stdcall`
prototype keeps the correct i386 `ret $N` convention instead of falling back to
an implicit cdecl declaration. Post-M4D OWC evidence showed that type
compatibility is not enough on its own: a fallback prototype emitted before
shellapi.h is still an E1057 modifier conflict, so on `_WIN32` the shared
injection must include shellapi.h first and omit the hand prototype.

## 9. PALs that keep local declarations

| PAL/module | Keeps local (unique or frozen deferred) |
|---|---|
| `std_os_pal.zig` | `GetCurrentDirectoryA`, `GetModuleFileNameA` (deferred), `CloseHandle` (deferred), `getcwd`, `getenv`, `pal_getenv`, `fork`, `execv`, `waitpid`, `ptrace`, `getpid`, `kill`, `open`, `dup2`, `close`, `__errno_location`, `CreateProcessA`, `WaitForDebugEvent`, `ContinueDebugEvent`, `GetThreadContext`, `SetThreadContext`, `ReadProcessMemory`, `WriteProcessMemory`, `FlushInstructionCache`, `TerminateProcess` |
| `std_file_pal.zig` | `CreateFileA`, `ReadFile`, `WriteFile`, `pal_file_size`, `pal_file_seek64`, `FlushFileBuffers`, `CloseHandle` (deferred), `GetFileAttributesA`, `DeleteFileA`, `MoveFileA`, `pal_file_mtime`, `Win32FindDataA`, `FindFirstFileA`, `FindNextFileA`, `FindClose`, POSIX `open`/`read`/`write`/`syscall`/`close`/`fsync`/`unlink`/`rename`/`access`/`stat`/`fstat`, `PosixDirent`, `opendir`/`readdir`/`closedir` |
| `std_time_pal.zig` | `TimeVal`, `QueryPerformanceCounter`/`QueryPerformanceFrequency` (deferred), `gettimeofday`, `z98_time_monotonic_ns`, `z98_time_clock_monotonic_available`, `time`, `pal_wallclock_unix`, `WinSystemTime`, `SetSystemTime`, `settimeofday`; `GetTickCount` moves to base |
| `std_page_pal.zig` | `mmap`, `mprotect`, `munmap`, `VirtualAlloc`, `VirtualFree`, all page constants |
| `std_stdin_pal.zig` | no extern after `GetStdHandle` moves to base; imports `std_win32_base` |
| `std_shell_pal.zig` | `GetModuleFileNameA` (deferred), `CreateDirectoryA`, local constants/helpers; Reg*, `ShellExecuteA`, and clipboard move to `std_win32_shell` |
| `std_resident_pal.zig` | `CreateMutexA`, `GetLastError`, `CloseHandle` (deferred), `GetModuleHandleA` (deferred), `RegisterClassA`, `CreateWindowExA` (named deferred pair, §15.4), `DefWindowProcA`, `DestroyWindow`, `PostQuitMessage`, `GetMessageA`, `TranslateMessage`, `DispatchMessageA`, `UnregisterClassA`, `SetForegroundWindow`, `PostMessageA`; structs `WndClassA`, `Point`, `Msg`, `NotifyIconDataA`, local constants/state. `Shell_NotifyIconA` and tray/menu/timer move to shell |
| `std_gfx_pal.zig` | `GetModuleHandleA`, `LoadLibraryA`, `GetProcAddress`, `FreeLibrary`, `IsWindow`, `IsWindowVisible`, `RegisterClassA`, `CreateWindowExA` (named deferred pair, §15.4), `DefWindowProcA`, `ShowWindow`, `UpdateWindow`, `SetForegroundWindow`, `GetForegroundWindow`, `SetWindowTextA`, `DestroyWindow`, `UnregisterClassA`, `LoadCursorA`, `PeekMessageA`, `TranslateMessage`, `DispatchMessageA`, `PostQuitMessage`, `PostMessageA`, `MsgWaitForMultipleObjectsEx`, `GetKeyState`, `GetClientRect`, `GetUpdateRect`, `ClientToScreen`, `AdjustWindowRect`, `SetWindowPos`, `SetWindowLongA`, `GetDeviceCaps`, `GetEnvironmentVariableA`, `MessageBoxA`, `FillRect`, `CreateSolidBrush`, `GetStockObject`, `SetBkMode`, `SetTextColor`, `GetTextMetricsA`, `TextOutA`, `CreateCompatibleBitmap`, `CreateBitmap`, `StretchDIBits`, `SetDIBitsToDevice`, DDraw/Gfx vtables/GUIDs. GDI DC/object/blit moves to GDI; `GetTickCount`/`GetStdHandle` to base; clipboard to shell |
| `std_ddraw_pal.zig` | all declarations are local under NO-GO: DDraw vtables/GUIDs/local layouts, `GetModuleHandleA`, `LoadLibraryA`, `GetProcAddress`, `FreeLibrary`, `IsWindow`, `RegisterClassA`, `CreateWindowExA` (named deferred pair, `*void` shape, §15.4), `DefWindowProcA`, `ShowWindow`, `UpdateWindow`, `SetForegroundWindow`, `DestroyWindow`, `UnregisterClassA`, `LoadCursorA`, `PeekMessageA`, `TranslateMessage`, `DispatchMessageA`, `PostQuitMessage`, `GetClientRect`, `ClientToScreen`, `AdjustWindowRect`, `SetWindowPos` |
| `std_dinput_pal.zig` | all declarations are local under NO-GO: DInput vtables/local layouts, `GetModuleHandleA`, `LoadLibraryA`, `GetProcAddress`, `FreeLibrary`, `GetAsyncKeyState`, enum callback |
| `std_dsound_pal.zig` | all declarations are local under NO-GO: DSound/waveOut vtables/local layouts, `LoadLibraryA`, `GetProcAddress`, `FreeLibrary`, `QueryPerformanceCounter`, `QueryPerformanceFrequency`, `waveOutOpen`, `waveOutPrepareHeader`, `waveOutWrite`, `waveOutUnprepareHeader`, `waveOutReset`, `waveOutClose` |
| `std_gdi_capture.zig` | `GetSystemMetrics`, `CreateDIBSection`, `GdiFlush`, `DrawIconEx`, `LoadLibraryA`, `GetProcAddress`, `FreeLibrary`, local `CursorInfo`/`BitmapInfoHeader`/`GetCursorInfoFn`/constants; the seven duplicated GDI calls come from `std_win32_gdi` |
| `std_net.zig`, `std_wsa_async.zig` | all net externs and preludes; net signature drift is deferred per §7 |

Task 35 facade-owner note: the gfx implementation/declarations moved to leaf
`std_gfx_core_pal.zig`, with facade aliases in `std_gfx_pal.zig`; the
`CreateWindowExA` binding-gate owner remains `std_gfx_pal.zig`.

## 10. Migration order

The order keeps the hard conflict fix first and defers high risk last. The
binding gate runs only at 11g, after all migrations.

1. **11c — shell/tray pilot.** Create `std_win32_shell.zig`; migrate
   `std_shell_pal` (Reg*, ShellExecuteA, clipboard) and `std_resident_pal`
   (`Shell_NotifyIconA`, tray/menu/timer). Replace the resident injection with
   the type-compatible shell owner injection; `std_shell_pal` keeps shellapi.h
   for `ShellExecuteA`. Resident kernel32 and window/message declarations stay
   local. Task 10 repro must build and run.
2. **11d — base declarations.** Create `std_win32_base.zig`; migrate ONLY
   `GetTickCount` from `std_time_pal` and `GetStdHandle` from
   `std_stdin_pal`. Do not touch `std_os_pal`, `std_file_pal`, or
   `std_page_pal`; `std_page_pal` has no approved overlapping declaration.
   Keep native/Linux builds working.
3. **11e — GDI/capture/clipboard.** Create `std_win32_gdi.zig`; migrate ONLY
   the seven GDI declarations duplicated between `std_gdi_capture` and
   `std_gfx_pal`. In `std_gfx_pal`, also move clipboard to `std_win32_shell`
   and `GetTickCount`/`GetStdHandle` to `std_win32_base`. Do not modify
   `std_shell_pal` in 11e.
4. **11f — DDraw/audio/input.** Follow I2. I2 confirmed NO-GO for all three
   subsystems (§15.1-§15.3): all DDraw, audio, and input declarations remain
   local per §7, and the deferred local base symbols remain local. 11f performs
   no migration; it records the durable NO-GO note and changes no source.
5. **11g — gate, full gate, seed v160, z98shot revalidation.** No owner map
   change is permitted in 11g.

Transient states are allowed during 11c-11e (for example, gfx clipboard is
local until 11e); the final state after 11f must match §5-§7 exactly.

### 10.1 Frozen combined-import fixture set

| Fixture path | Modules | Before | After |
|---|---|---|---|
| `repro/mi_matrix/win_m2_shell_resident_xmod/main.zig` (Task 10, exists) | `std_shell` + `std_resident` | `XRUNRC=GCCFAIL`, conflicting `Shell_NotifyIconA` types | after 11c: `XRUNRC=0` and run |
| `repro/mi_matrix/win_m2_gdi_gfx_xmod/main.zig` (new in 11e) | `std_gdi_capture` + `std_gfx` | C build currently passes, but the ownership contract has seven duplicate GDI owners (a §12 gate failure) | after 11e: `XRUNRC=0`, run, and ownership gate PASS |
| `repro/mi_matrix/win_m2_shell_gfx_xmod/main.zig` (new in 11c) | `std_shell` + `std_gfx` | C build PASS today (regression guard: gfx's non-lean `windows.h` pulls shellapi.h) | after 11c: `XRUNRC=0`, run, and ownership gate PASS |

These three are Windows cross fixtures; they are not added to
`scripts/stdlib/expected_dirs.txt`. The Task 10 repro is the only one expected
to change from a hard C failure to a pass; the GDI fixture changes from a
shared-owner gate failure to a pass, and shell+gfx guards the non-lean
shellapi path.

## 11. Module and seed-count delta

Frozen I1 count after narrowing 11d to `GetTickCount`/`GetStdHandle`:
**3 new modules, +3 `std_*.zig`**. The base owner is retained because 11d
still has two approved overlapping declarations, but it is deliberately
minimal; no other shared base symbol is moved.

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

I2 upgraded no deferred subsystem, so this table and the three-module contract
are unchanged: no `std_win32_ddraw.zig`, `std_win32_audio.zig`, or
`std_win32_input.zig` exists in v160. Any later upgrade must amend the plan and
update this table and §7 before code is written. No other count change is
authorized in Task 11.

## 12. Binding gate contract (consumed by 11g)

`scripts/stdlib/check_win32_bindings.sh` must treat §5 as the shared-owner
registry and §6/§7 as the frozen local/deferred tables:

- fail if a shared-owner symbol (§5) is declared as `pub extern` in more than
  one shared-owner module;
- fail if a §5 symbol has no owner entry;
- fail if two declarations of the same symbol have different canonical
  signatures;
- fail if a target-neutral owner module requires a Windows-only header. Do NOT
  fail merely because a target-neutral symbol is imported by a Windows-only
  PAL (for example `std_shell_pal` importing `std_win32_shell`);
- fail if `<shellapi.h>` appears outside `std_shell_pal.zig` or the frozen §5.1
  shell injection (which includes it under `_WIN32`);
- fail if the §5.1 injection drifts from the frozen ordered form
  (`<std_os_prelude.h>`, then on `_WIN32` `#include <shellapi.h>` and no hand
  prototype, else the fallback
  `int Z98_STDCALL Shell_NotifyIconA(unsigned long, struct _NOTIFYICONDATAA*);`);
- run `scripts/compiler/check_shellapi_order.sh`: fail if the emitted
  `std_win32_shell` header has no `<shellapi.h>` or if a hand
  `Shell_NotifyIconA` prototype line precedes it (the post-M4D OWC E1057
  regression);
- fail if a new hand-written C prototype other than the §5.1 injection appears
  in `sf/src/std_*.zig` (the `std_net.zig` `gethostname` injection is the one
  grandfathered exception);
- allow the deferred local duplicates listed in §6/§7 only while they remain
  listed and keep identical canonical signatures; any unlisted duplicate or
  signature drift fails;
- treat `CreateWindowExA` as the single named deferred pair confirmed by I2:
  allow exactly the two §7 signatures (resident `[*]const u8` shape; gfx/ddraw
  `*void` shape) and fail on any other shape or a missing entry. This is an
  explicit pair, never a wildcard;
- ignore function-pointer fields and local type definitions in §7 (they are
  not extern symbol owners), including the divergent DDraw/Gfx, DirectSound,
  and DirectInput vtables and local structs confirmed NO-GO in §15;
- keep the three-module registry frozen: fail if a `std_win32_ddraw`,
  `std_win32_audio`, or `std_win32_input` module appears without a plan
  amendment, or if the module/seed count exceeds the §11 contract.

I2 resolved the re-open window: DDraw, audio, and input remain NO-GO, and the
`CreateWindowExA` pair remains deferred (§15). These rows stay frozen unless a
future plan amendment authorizes a specific migrate-now decision with the new
module name, symbols, signatures, and updated counts.

## 13. Risks and constraints

- Win9x/MinGW local struct layouts and COM vtables stay local; they are not
  safe to centralize blindly. This is why DDraw/audio/input are NO-GO in I1.
- Target-neutral owners must not require a Windows-only header. The shell
  injection keeps `std_os_prelude.h` + `Z98_STDCALL` target-neutral, and its
  `<shellapi.h>` include plus the hand prototype are both inside `#ifdef
  _WIN32` / `#else`, so POSIX sees only the existing empty-`Z98_STDCALL`
  fallback. `std_shell_pal` is Windows-only and may import the target-neutral
  shell owner; that direction is allowed.
- 11d/11e are deliberately narrow. Unique and deferred shared base symbols in
  resident/gfx/ddraw/dinput/dsound stay local; moving them would extend plan
  scope. The gate exempts only the §7 frozen local duplicates.
- `GetModuleFileNameA` stays local (os/shell) with `hModule: u32`;
  `ShellExecuteA` stays shellapi-typed in `std_shell_pal`. Both avoid touching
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
- Implement 11c, the narrowed 11d (`GetTickCount`/`GetStdHandle` only), the
  narrowed 11e (seven GDI duplicates plus gfx clipboard/base imports), and 11g
  exactly as ordered in §10.
- Add and run the §10.1 combined-import fixtures.
- Keep the target-neutral tiers, canonical signatures, and header/provider
  entries in §5.

NO-GO in I1:

- No `std_win32_ddraw.zig`, `std_win32_audio.zig`, or `std_win32_input.zig`.
- No net/WinSock shared module.
- No DDraw/Gfx unification.
- No migration of resident/gfx unique base symbols or of the deferred shared
  base symbols listed in §7; 11d moves only `GetTickCount`/`GetStdHandle`.
- No `<shellapi.h>` outside `std_shell_pal` and no new hand-written C
  prototype outside the §5.1 injection (the `std_net.zig` `gethostname`
  injection is grandfathered).
- No new `win32_extern_header_map` entries.
- No wildcard or blanket exemption for `CreateWindowExA` drift; only the two
  §7 shapes are allowed, as confirmed by I2 in §15.4.

I2 re-opened only DDraw, audio, input, and the `CreateWindowExA` drift and
confirmed NO-GO/defer for all four in §15. The NO-GO rows in §7 stay frozen; any
later change requires a plan amendment before code, not an I2-style re-open.

### Frozen contract (must hold at the 11g gate)

1. Exactly three new modules exist: `std_win32_shell.zig`,
   `std_win32_base.zig`, `std_win32_gdi.zig`.
2. §5 is the single symbol -> owner -> canonical-signature table; §6/§7 are
   the frozen local/deferred duplicate tables.
3. The only new hand-written C prototype in the stdlib is the §5.1
   type-compatible `Shell_NotifyIconA` injection; the pre-existing
   `std_net.zig` `gethostname` injection remains under the deferred net split.
4. `<shellapi.h>` appears only in `std_shell_pal.zig`; the §5.1 injection stays
   type-compatible so header and injection can coexist.
5. `std_shell_pal` never declared `Shell_NotifyIconA`, and
   `std_resident_pal` no longer does; the Task 10 repro builds and runs.
6. DDraw/audio/input declarations stay PAL-local; I2 confirmed the §7 NO-GO
   in §15 and authorized no shared module or source migration.
7. 11d migrates only `GetTickCount`/`GetStdHandle`; 11e migrates only the seven
   duplicated GDI declarations plus the gfx clipboard/base imports. Resident,
   gfx unique, ddraw, dinput, and dsound unique/deferred base declarations
   remain local.
8. `CreateWindowExA` is the single named deferred pair confirmed by I2; it keeps
   the two ABI-equivalent shapes. The 11g gate matches exactly those two §7
   shapes (resident `[*]const u8`; gfx/ddraw `*void`) and fails on any third
   shape, missing entry, or wildcard. No shared owner is created.
9. The §10.1 fixtures exist, build, run, and pass the binding gate:
   `win_m2_shell_resident_xmod`, `win_m2_gdi_gfx_xmod`,
   `win_m2_shell_gfx_xmod`.
10. Seed v160 has 88 std files / 87 `std_*.zig` / by-path 70 (58 public/core +
    11 PAL + 1 data) for the three-module contract.
11. The fixed point remains `9b0f17fb245692bd4a93bc8008d4ef7c`.

## 15. Task 11b / I2 high-risk exception resolution

I2 studied only the four exceptions the plan names: DDraw duplicate vtables,
audio, input, and the `CreateWindowExA` signature drift left open by I1. I2
re-opened each against the source at `33415074` and chose explicit NO-GO/defer
for all four. No module is created, no symbol is migrated, and the §11 seed
count stays unchanged; only the deferred-row wording and the 11g obligations are
made explicit here.

| Exception | I2 decision | Shared module | 11f source change |
|---|---|---|---|
| DDraw duplicate vtables | NO-GO / defer | none | none |
| Audio (DirectSound + winmm) | NO-GO / defer | none | none |
| Input (DirectInput8) | NO-GO / defer | none | none |
| `CreateWindowExA` drift | defer as named pair | none | none |

Common bar for a migrate-now choice: prove a single safe owner, replace every
local copy without changing Win9x/MinGW layouts or `stdcall` slot indices, keep
every combined TU building, and update §7/§11 before code. None of the four
passes that bar.

### 15.1 DDraw duplicate vtables — NO-GO

Evidence:

- `std_ddraw_pal.zig:200-323` and `std_gfx_pal.zig:453-563` each define private
  `DdVtbl`, `Dd7Vtbl`, `ClipperVtbl`, and `Surface7Vtbl` structs plus their
  `*Obj` accessors. They are `const` type definitions and function-pointer
  fields, not `pub extern` symbols, so today they emit no C prototypes and do
  not register as duplicate extern owners.
- The copies are not identical. For `Surface7Vtbl`, `std_ddraw_pal` types
  `QueryInterface`, `BltFast`, `GetDC`, `GetPixelFormat`, `GetSurfaceDesc`,
  `IsLost`, `ReleaseDC`, and `SetColorKey` as `fn() void` slots it does not
  call, while `std_gfx_pal` gives those same slots full signatures; ddraw also
  carries 13 trailing slots (`GetDDInterface`..`GetLOD`) that gfx omits.
- Both files separately mirror `DDSURFACEDESC2`, `DDPIXELFORMAT`, the
  `IID_IDirectDraw7` GUID bytes, and `DirectDrawCreateFn`, with comments tying
  the slot order to MinGW `ddraw.h` (`std_ddraw_pal.zig:13-17`,
  `std_gfx_pal.zig:15-20`).

Rationale: a `std_win32_ddraw` owner would have to unify two already-divergent
vtable type definitions and two window/present paths. That is the DDraw/Gfx
unification M2 forbids, and correcting a slot risks the wrong `stdcall` index on
Win9x. Centralizing types used by only these two modules adds import coupling
without removing a binding conflict.

Blast radius: the DDraw windowed-present path in `std_gfx` (z9gb, gfx demos) and
the separate raw-DDraw path in `std_ddraw` (z9gb Win32 platform,
`run_ddraw_probe.sh`), plus any DDraw+Gfx combined TU (untested per baseline
§8). A wrong vtable slot corrupts COM calls at runtime on Win98, the
highest-cost failure class in M2.

Affected PALs: `std_ddraw_pal.zig`, `std_gfx_pal.zig`; consumers
`std_ddraw.zig`, `std_gfx.zig`.

11g must: not create `std_win32_ddraw.zig`; keep the DDraw/Gfx vtables, GUID
bytes, and local structs as PAL-private type definitions ignored by the
multiple-owner check; fail if a shared DDraw module or a `pub` vtable export
appears without a plan amendment.

### 15.2 Audio (DirectSound + winmm) — NO-GO

Evidence:

- Only `std_dsound_pal.zig` owns the audio externs and vtables: `DsVtbl` and
  `BufVtbl` (`:125-161`), `DirectSoundCreateFn` (`:177`), the six `waveOut*`
  externs (`:185-190`), and `QueryPerformanceCounter`/`QueryPerformanceFrequency`
  (`:182-183`).
- `std_audio.zig` and `std_audio_core.zig` contain no `@cInclude` and no extern
  declarations; they are pure wrappers/cores over the PAL.
- The header set is Windows-only: `<windows.h>`, `<dsound.h>`, `<mmsystem.h>`
  (`std_dsound_pal.zig:33-35`), with DSBUFFERDESC/WAVEFORMATEX layouts kept
  local.

Rationale: there is no second audio owner to deduplicate. A shared
`std_win32_audio` module would move one PAL's types out of their only owner,
force a Windows-header boundary decision, and risk the Win9x
`dsound.h`/`mmsystem.h` struct layouts, with no binding-conflict benefit. The
only cross-module audio symbols are the QPC pair (deferred local duplicate with
`std_time_pal` per §7) and the loader cluster
`LoadLibraryA`/`GetProcAddress`/`FreeLibrary`, already frozen.

Blast radius: DirectSound static-buffer playback and the waveOut fallback used
by z9gb and `examples/z98/undersanded` audio probes; an ABI or layout mistake
silences or crashes audio only on Win9x.

Affected PALs: `std_dsound_pal.zig`; consumers `std_dsound.zig`, `std_audio.zig`,
`std_audio_core.zig`.

11g must: not create `std_win32_audio.zig`; keep QPC and the loader symbols as
the §7 deferred local duplicates with identical signatures; ignore the DSound
vtables and local layouts as type definitions; fail on any new audio extern
owner.

### 15.3 Input (DirectInput8) — NO-GO

Evidence:

- Only `std_dinput_pal.zig` owns the input externs and vtables: `Di8Vtbl` and
  `Dev8Vtbl` (`:160-207`), `DirectInput8CreateFn` (`:223`), and
  `GetAsyncKeyState` (`:229`).
- `std_dinput.zig` has no `@cInclude` and no extern declarations.
- The module is Windows-only (`@cInclude("<windows.h>")`, `:21`) and carries
  DIDATAFORMAT/DIDEVCAPS/DIDEVICEOBJECTDATA local layouts plus GUID bytes.

Rationale: there is no duplicate input owner. Moving one PAL's types to a shared
module would not remove a binding conflict and would turn the DirectInput
slot-order definitions into cross-module API, increasing the chance of a wrong
vtable index or struct-size drift on Win9x.

Blast radius: keyboard/gamepad input in z9gb and the dinput probe; a vtable or
layout error breaks input at runtime on Win9x.

Affected PALs: `std_dinput_pal.zig`; consumer `std_dinput.zig`.

11g must: not create `std_win32_input.zig`; ignore the DInput vtables and local
layouts as type definitions; keep `GetAsyncKeyState` PAL-local; fail on any new
input extern owner.

### 15.4 `CreateWindowExA` drift — defer as a named pair

Evidence:

- Resident declares `lpClassName`/`lpWindowName` as `[*]const u8`
  (`std_resident_pal.zig:115`); gfx and ddraw declare them as `*void`
  (`std_gfx_pal.zig:577`, `std_ddraw_pal.zig:333`). All other parameters match.
- Call sites match each local shape: resident passes
  `@ptrCast([*]const u8, ...)` (`std_resident_pal.zig:238`); gfx and ddraw pass
  `@ptrCast(*void, ...)` (`std_gfx_pal.zig:1660`, `std_ddraw_pal.zig:531`).
- All three modules `@cInclude("<windows.h>")`, so the emitted C prototype is
  always the canonical `HWND CreateWindowExA(DWORD, LPCSTR, LPCSTR, DWORD, int,
  int, int, int, HWND, HMENU, HINSTANCE, LPVOID)`. The Zig spelling only types
  the call; `LPCSTR` and `LPVOID` are both 32-bit pointers on i386, so the two
  shapes are ABI-equivalent and never produce a C conflict.

Rationale: the drift is type-level, not an ABI or C-prototype conflict. Choosing
one shape would still leave the symbol PAL-local because its three consumers
span resident, gfx, and ddraw, so it would not create a shared owner; it would
only force edits to resident or gfx/ddraw in steps 11c-11f that do not own this
symbol. That is unnecessary churn for zero binding benefit and would collide
with the DDraw NO-GO. Keeping the pair is the lowest-risk resolution and is
explicitly allowed by the §12 gate contract.

Blast radius if unified: resident tray window (z98res) and gfx/DDraw window
creation (z9gb, gfx demos); a bad pointer cast at window creation could fail
only at runtime on Win9x. Leaving it deferred has no runtime change.

Affected PALs: `std_resident_pal.zig`, `std_gfx_pal.zig`, `std_ddraw_pal.zig`.

11g must: keep exactly the two §7 shapes; fail on a third shape, a missing
entry, or any wildcard/blanket exemption; do not require a shared
`CreateWindowExA` owner.

### 15.5 I2 verdict and 11g checklist

**I2 verdict: NO-GO / defer confirmed for all four exceptions.** No
`std_win32_ddraw`, `std_win32_audio`, or `std_win32_input` module; no
`CreateWindowExA` migration; the I1 three-module contract and seed counts in
§11 are unchanged.

11g must, in addition to §12:

1. Keep the module registry at exactly three new shared modules and fail if a
   DDraw/audio/input shared module exists.
2. Treat DDraw/Gfx, DirectSound, and DirectInput vtables, GUID bytes, and local
   struct layouts as type definitions, not extern owners (no duplicate-owner
   failure).
3. Match `CreateWindowExA` against exactly the two §7 signatures and fail on
   anything else, including a third spelling or a missing entry.
4. Keep the §7 deferred local base symbols (QPC pair, loader cluster,
   `GetModuleHandleA`, `CloseHandle`, `GetModuleFileNameA`, and the
   window/message cluster except `CreateWindowExA`) exempt only while their
   signatures match.
5. Assert no new `@cInclude` or hand-written C prototype appears in these PALs
   beyond the one grandfathered `std_net.zig` `gethostname` injection and the
   §5.1 shell injection.
6. Re-derive the v160 counts and keep them at the §11 three-module delta; any
   change requires a plan amendment, not a gate override.
