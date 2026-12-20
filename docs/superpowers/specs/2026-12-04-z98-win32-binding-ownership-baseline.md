# Z98 P5-M2 Win32 Binding Ownership Baseline

Status: Task 10 baseline. Read-only exploration results. No product or seed change.
Date: 2026-12-04
Worktree: `.worktrees/p5-m2-bytes-in-out`
Branch: `p5/m2-bytes-in-out`
HEAD at capture: `5137ab26`
Seed: v159
Fixed point: `9b0f17fb245692bd4a93bc8008d4ef7c`

## 1. Purpose

This document records the Win32 declaration, header, and import findings that
already exist in the M2 stdlib, so Task 11 does not repeat a broad discovery
pass. It identifies the hard blocker, the latent duplication, and the
constraints that Task 11a/11b must resolve.

No monolithic `std_win32.zig` is assumed. The candidate direction is one
declaration owner per header family, with PALs retaining behavior and their
existing preludes.

## 2. Current M2 state

- `z98shot` is committed at `ef91eb48`; it imports `std_shell` but not
  `std_resident`, so it builds and its tier passed.
- `z98drop` is an uncommitted draft; it imports both `std_resident` and
  `std_shell` and cannot build.
- `z98res` is not started; it would import both and also uses the shared
  `z98shot` writer.
- Seed v159 remains the frozen stdlib seed. Task 10 does not change it.

## 3. Hard failure

`std_shell_pal.zig:8` includes `<shellapi.h>`, which declares:

```c
BOOL WINAPI Shell_NotifyIconA(DWORD, PNOTIFYICONDATAA);
```

`std_resident_pal.zig:22,139` injects and declares:

```c
Z98_STDCALL int Shell_NotifyIconA(unsigned int, void*);
```

When a translation unit reaches both modules, C89 reports:

```text
conflicting types for 'Shell_NotifyIconA'
```

Minimal repro: `repro/mi_matrix/win_m2_shell_resident_xmod/`.
It is a Windows cross fixture and is not in the stdlib pin.

This is a compile-time declaration conflict, not a missing DLL and not a
runtime DLL problem.

## 4. Inventory summary

The exploration covered `sf/src/std_*.zig`, the `std_*_pal.zig` files, and the
uncommitted `z98drop` draft.

- about 200 unique Windows extern names
- 48 duplicated names
- 69 duplicate declaration lines beyond the first
- 26 duplicated type names
- 25 used names absent from `win32_extern_header_map`

Most duplicate extern declarations do not currently emit duplicate C
prototypes: a module carrying any `@cInclude` suppresses synthesized extern
declarations (`sf/src/c89_emit.zig:2694`). The dangerous cases are injected
prototypes, incompatible signatures, missing provider entries, and untested
combined imports.

## 5. Duplicate clusters

Exact-match duplicates:

| Symbol group | Copies | Files |
|---|---:|---|
| `LoadLibraryA`, `GetProcAddress`, `FreeLibrary` | 5 | ddraw, dinput, dsound, gdi capture, gfx |
| `GetModuleHandleA` | 4 | ddraw, dinput, gfx, resident |
| `RegisterClassA`, `DefWindowProcA`, `DestroyWindow`, `UnregisterClassA`, `TranslateMessage`, `DispatchMessageA`, `PostQuitMessage`, `SetForegroundWindow` | 3 | ddraw, gfx, resident |
| `CreateWindowExA` | 3 | ddraw, gfx, resident; two signature shapes |
| `CloseHandle` | 3 | file, os, resident |
| clipboard API (`OpenClipboard`, `EmptyClipboard`, `SetClipboardData`, `GlobalAlloc`, `GlobalLock`, `GlobalUnlock`, `GlobalFree`, `CloseClipboard`) | 2 | shell, gfx |
| GDI API (`GetDC`, `ReleaseDC`, `CreateCompatibleDC`, `SelectObject`, `BitBlt`, `DeleteDC`, `DeleteObject`) | 2 | gdi capture, gfx |
| `GetModuleFileNameA` | 2 | os, shell |
| `QueryPerformanceCounter`, `QueryPerformanceFrequency` | 2 | time, dsound |
| `GetTickCount`, `GetStdHandle` | 2 | time/gfx, stdin/gfx |
| POSIX `open`, `close`, `__errno_location` | 2 | file/os, net/os |

Potentially conflicting or drifted signatures:

| Symbol | Issue | Files |
|---|---|---|
| `Shell_NotifyIconA` | hard conflict: `shellapi.h` vs injected `void*` prototype | shell PAL, resident PAL |
| `CreateWindowExA` | three copies, two pointer spellings | ddraw, gfx, resident |
| `gethostname` | injected prototype and extern duplicate; winsock also provides it | net |
| `gethostbyname` | returns `usize` where winsock returns a pointer | net |
| `ioctlsocket` | `*u32` where winsock uses `u_long*` | net |
| `shutdown` | Zig declaration returns `void`; winsock returns `int` | net |
| `SetTimer` | final argument typed `*void`; winsock/winuser uses a timer callback | resident |
| `GetModuleFileNameA` | `hModule: u32` where Windows uses `HMODULE` | os, shell |
| `QueryPerformanceCounter/Frequency` | `*i64` where Windows uses `LARGE_INTEGER*` | time, dsound |
| `ShellExecuteA` | returns `usize` where Windows returns `HINSTANCE` | shell |

## 6. Manual declarations and provider gaps

Names used but absent from `win32_extern_header_map` include:

`AppendMenuA`, `CreateDIBSection`, `CreateDirectoryA`, `CreateMutexA`,
`CreatePopupMenu`, `DestroyMenu`, `DrawIconEx`, `FindWindowA`, `GdiFlush`,
`GetCursorPos`, `GetLastError`, `GetMessageA`, `GetSystemMetrics`, `LoadIconA`,
`RegCloseKey`, `RegCreateKeyExA`, `RegDeleteValueA`, `RegOpenKeyExA`,
`RegSetValueExA`, `SetSystemTime`, `SetTimer`, `ShellExecuteA`,
`Shell_NotifyIconA`, `TrackPopupMenu`, `WSAAsyncSelect`, `gethostname`.

These calls do not use the header-aware direct-call path; they fall back to a
cast. A shared declaration module does not fix this by itself. The Win32 map
and provider set must be extended where direct calls are required.

## 7. Header ownership today

| Header | Consumers |
|---|---|
| `<std_os_prelude.h>` | os, file, stdin, shell, resident, net |
| `<std_time_prelude.h>` | time |
| `<std_page_prelude.h>` | page |
| `<net_prelude.h>` | net, wsa_async |
| `<shellapi.h>` | shell PAL |
| `<windows.h>` | gdi capture, ddraw, dinput, dsound, gfx |
| `<ddraw.h>` | ddraw, gfx |
| `<dsound.h>`, `<mmsystem.h>` | dsound |
| `<wincrypt.h>` | uncommitted z98drop draft |

Target tiers:

- target-neutral Windows/POSIX: os, file, time, page, stdin, net, resident
- Windows-only: shell, gdi capture, gfx, ddraw, dinput, dsound, audio
- dynamically resolved: DDraw/DInput/DSound create functions, `GetCursorInfo`,
  `GetDIBits`

## 8. Import and collision map

Compile-proven combinations:

- shell only
- resident only
- net + wsa_async
- gdi capture only
- gdi capture + shell + net (`z98shot`)
- gfx alone and DDraw/DInput/DSound together (`z9gb`)

Hard failure:

- shell + resident

Untested combinations with risk:

- resident + shell + gdi + net (`z98res`)
- gdi capture + gfx
- shell + gfx
- resident + gfx (design-forbidden; resident must not open `std_gfx`)
- ddraw + gfx
- ddraw/dinput/dsound + gfx

## 9. Compiler and platform constraints

- `@cInclude` strings are emitted per module; a module with any `@cInclude`
  does not emit synthesized extern prototypes.
- Single-file mode unions all reachable includes; multi-file mode includes
  dependency headers and can put a real header and an injected prototype in one
  translation unit.
- Header-aware direct calls depend on the call-site import closure and the
  hardcoded Win32 map/provider set.
- Only `dirent.h` is pruned on Windows; there is no general "drop Windows
  headers on POSIX" rule.
- Target-neutral modules must not carry unconditional Windows headers.
- Win9x/MinGW needs local struct layouts, feature-test macros, and hand-written
  COM vtables; these are not safe to centralize blindly.
- The OS header remains the prototype source where it exists.
- A declaration-only shared module with no `@cInclude` and no wrapper bodies is
  the safest dedup shape; it does not authorize direct calls by itself.

## 10. Candidate ownership boundaries

These are candidates for Task 11a/11b, not frozen decisions:

- `std_win32_base`: target-neutral kernel32/user32 base declarations
- `std_win32_shell`: shell32/advapi32/user32 shell/tray declarations
- net declarations: keep in `std_net`/`std_wsa_async` unless a safe split is
  proven
- `std_win32_gdi`: GDI, bitmap headers, clipboard subset
- `std_win32_ddraw`: DDraw types and vtables; high risk
- `std_win32_audio`: DirectSound/winmm types and loader declarations
- `std_win32_input`: DirectInput declarations and vtables

DDraw/audio/input are explicitly high risk because the vtables and signatures
already diverge. A NO-GO/defer decision is valid where a safe owner is not
proven.

## 11. Open decisions for Task 11

- exact symbol -> owner map
- canonical signatures
- which modules are target-neutral vs Windows-only
- which declarations remain PAL-local
- header/provider updates and missing Win32 map entries
- DDraw/audio/input migrate vs defer
- exact new module count and seed v160 counts
- binding conflict gate shape
- combined import fixture set

## 12. Evidence

- Hard failure: `repro/mi_matrix/win_m2_shell_resident_xmod/`
- Initial conflict source: `sf/src/std_shell_pal.zig:8`,
  `sf/src/std_resident_pal.zig:22,139`
- Win32 map: `sf/src/c89_emit.zig:2460-2582`
- Header-aware call selection: `sf/src/c89_emit.zig:2080-2126`
- Extern suppression with includes: `sf/src/c89_emit.zig:2694`
- Include pruning: `sf/src/cinclude.zig:19-52`
- Target-neutral resident pattern: `sf/src/std_resident_pal.zig:17-22`
- Windows-only shell PAL: `sf/src/std_shell_pal.zig:7-8`
- GDI capture header use: `sf/src/std_gdi_capture.zig:20`
- DDraw/Gfx duplication: `sf/src/std_ddraw_pal.zig`, `sf/src/std_gfx_pal.zig`
- DInput/DirectSound headers and vtables: `sf/src/std_dinput_pal.zig`,
  `sf/src/std_dsound_pal.zig`

No product, test, seed, or app files were changed by this baseline task.
