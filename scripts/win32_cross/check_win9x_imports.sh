#!/usr/bin/env bash
# check_win9x_imports.sh — closed-world PE import gate for the 9x/nt profiles.
#
# usage: check_win9x_imports.sh <exe> <9x|nt>
#
# Windows 9x resolves the complete import table at load time, so the mechanical
# per-DLL/per-import whitelist is the loadability gate (Wine is not a Win98
# loader). Unknown DLLs and unknown import names FAIL. On the 9x profile
# msvcrt.dll is a policy failure even though the DLL exists on 9x (the default
# profile is no-CRT).
set -u

EXE=${1:?usage: check_win9x_imports.sh <exe> <9x|nt>}
PROFILE=${2:?usage: check_win9x_imports.sh <exe> <9x|nt>}
case "$PROFILE" in 9x|nt) ;; *) echo "error: profile must be 9x or nt" >&2; exit 2;; esac

[ -f "$EXE" ] || { echo "error: '$EXE' not found" >&2; exit 2; }
command -v i686-w64-mingw32-objdump >/dev/null 2>&1 || { echo "error: objdump missing" >&2; exit 2; }

if ! file "$EXE" | grep -q 'PE32 executable.*Intel 80386'; then
    echo "FAIL: not a PE32 i386 executable: $EXE"
    file "$EXE"
    exit 1
fi

KERNEL32_9X="CloseHandle ContinueDebugEvent CreateDirectoryA CreateEventA CreateFileA CreateProcessA DeleteCriticalSection DeleteFileA EnterCriticalSection ExitProcess FillConsoleOutputCharacterA FindClose FindFirstFileA FindNextFileA FlushFileBuffers FlushInstructionCache FreeEnvironmentStringsA FreeLibrary GetACP GetCPInfo GetCommandLineA GetCommandLineW GetConsoleCursorInfo GetConsoleMode GetConsoleScreenBufferInfo GetCurrentDirectoryA GetCurrentProcess GetCurrentThreadId GetEnvironmentStringsA GetEnvironmentVariableA GetFileAttributesA GetFileSize GetFileType GetLastError GetModuleFileNameA GetModuleFileNameW GetModuleHandleA GetNumberOfConsoleInputEvents GetOEMCP GetProcAddress GetStartupInfoA GetStdHandle GetSystemTimeAsFileTime GetLocalTime GetThreadContext GetTickCount GetVersion GlobalAlloc GlobalFree GlobalLock GlobalSize GlobalUnlock InitializeCriticalSection LeaveCriticalSection LoadLibraryA MoveFileA MultiByteToWideChar QueryPerformanceCounter QueryPerformanceFrequency ReadConsoleInputA ReadFile ReadProcessMemory SetConsoleCtrlHandler SetConsoleCursorInfo SetConsoleCursorPosition SetConsoleMode SetErrorMode SetEnvironmentVariableA SetEnvironmentVariableW SetFilePointer SetLastError SetStdHandle SetSystemTime SetThreadContext SetUnhandledExceptionFilter Sleep TerminateProcess TlsGetValue UnhandledExceptionFilter VirtualAlloc VirtualFree VirtualProtect VirtualQuery WaitForDebugEvent WideCharToMultiByte WriteConsoleA WriteFile WriteProcessMemory CreateMutexA GetCurrentProcessId GlobalMemoryStatus WaitForSingleObject GetExitCodeProcess"
KERNEL32_NT="$KERNEL32_9X GetFileAttributesExA GetFileSizeEx SetFilePointerEx"
WINMM_ALL="timeBeginPeriod timeEndPeriod waveOutClose waveOutOpen waveOutPrepareHeader waveOutReset waveOutUnprepareHeader waveOutWrite"
WSOCK32_ALL="WSACleanup WSAGetLastError WSAStartup accept bind closesocket connect gethostbyname getsockopt htonl htons ioctlsocket listen recv recvfrom select send sendto setsockopt socket WSAAsyncSelect gethostname"
MSVCRT_ALL="__getmainargs __initenv __p__acmdln __p__commode __p__fmode __set_app_type __setusermatherr _amsg_exit _cexit _initterm _iob _onexit abort calloc exit fprintf free fwrite getchar getenv malloc memcpy putchar signal strlen strncmp vfprintf time"
# P5-M4C publish/pairing apps (z98arch/z98sky/z98up/z98clip/qrtool) import only
# symbols already listed here; the exact 9x gate passes with no additions.
# P5-M4D native clients (z98gem/z98irc/z98print) import KERNEL32/USER32/GDI32/
# WSOCK32 and z98shot imports KERNEL32/USER32/GDI32/SHELL32/ADVAPI32; every
# symbol is already listed, so these apps add no whitelist entries.
# P4-M1 std_gfx/gfx_demo (Phase 2). Seeded from the T0-pre DirectDraw/GDI
# probe and then trimmed to exactly the symbols the real no-CRT exe imports.
DDRAW_ALL="DirectDrawCreate"
GDI32_ALL="BitBlt CreateBitmap CreateCompatibleBitmap CreateCompatibleDC CreateSolidBrush DeleteDC DeleteObject GetDeviceCaps GetPixel GetStockObject GetTextMetricsA SelectObject SetBkMode SetDIBitsToDevice SetTextColor StretchDIBits TextOutA CreateDIBSection GdiFlush"
USER32_ALL="AdjustWindowRect CharUpperA ClientToScreen CloseClipboard CreateWindowExA DefWindowProcA DestroyWindow DispatchMessageA EmptyClipboard FillRect GetAsyncKeyState GetClientRect GetClipboardData GetDC GetForegroundWindow GetKeyState GetUpdateRect IsWindow IsWindowVisible LoadCursorA MessageBoxA MsgWaitForMultipleObjectsEx OpenClipboard PeekMessageA PostMessageA PostQuitMessage RegisterClassA ReleaseDC SetClipboardData SetForegroundWindow SetWindowLongA SetWindowPos SetWindowTextA ShowWindow TranslateMessage UnregisterClassA UpdateWindow LoadIconA GetMessageA CreatePopupMenu AppendMenuA TrackPopupMenu DestroyMenu SetTimer KillTimer GetSystemMetrics SystemParametersInfoA FindWindowA DrawIconEx GetWindowLongA GetCursorPos ScrollDC"
SHELL32_ALL="Shell_NotifyIconA ShellExecuteA"
ADVAPI32_ALL="RegCreateKeyExA RegSetValueExA RegOpenKeyExA RegDeleteValueA RegCloseKey CryptAcquireContextA CryptGenRandom CryptReleaseContext"

in_list() {
    local name=$1 list=$2
    case " $list " in *" $name "*) return 0;; *) return 1;; esac
}

TMP=$(mktemp "${TMPDIR:-/tmp}/win9x_imports.XXXXXX") || exit 2
trap 'rm -f "$TMP"' EXIT

i686-w64-mingw32-objdump -p "$EXE" | awk '
    /DLL Name:/ { dll=toupper($3); print "DLL " dll; in_imports=1; next }
    in_imports && /^\t[0-9a-fA-F]+\t/ { print "IMP " dll " " $3; next }
    /^$/ { in_imports=0 }
' > "$TMP"

fail=0
any=0
cur=""
while read -r kind a b; do
    if [ "$kind" = "DLL" ]; then
        cur=$a
        any=1
        echo "DLL $cur"
        case "$cur" in
            KERNEL32.DLL|KERNEL32.dll) ;;
            WINMM.DLL) ;;
            WSOCK32.DLL) ;;
            DDRAW.DLL) ;;
            GDI32.DLL) ;;
            USER32.DLL) ;;
            SHELL32.DLL) ;;
            ADVAPI32.DLL) ;;
            MSVCRT.DLL)
                if [ "$PROFILE" = "9x" ]; then
                    echo "  FAIL msvcrt.dll is not allowed on the 9x no-CRT profile"
                    fail=1
                fi
                ;;
            *)
                echo "  FAIL unknown DLL"
                fail=1
                ;;
        esac
    elif [ "$kind" = "IMP" ]; then
        name=$b
        case "$cur" in
            KERNEL32.DLL)
                if [ "$PROFILE" = "9x" ]; then
                    in_list "$name" "$KERNEL32_9X" || { echo "  FAIL $name not in 9x KERNEL32 whitelist"; fail=1; }
                else
                    in_list "$name" "$KERNEL32_NT" || { echo "  FAIL $name not in nt KERNEL32 whitelist"; fail=1; }
                fi
                ;;
            WINMM.DLL)
                in_list "$name" "$WINMM_ALL" || { echo "  FAIL $name not in WINMM whitelist"; fail=1; }
                ;;
            WSOCK32.DLL)
                in_list "$name" "$WSOCK32_ALL" || { echo "  FAIL $name not in WSOCK32 whitelist"; fail=1; }
                ;;
            DDRAW.DLL)
                in_list "$name" "$DDRAW_ALL" || { echo "  FAIL $name not in DDRAW whitelist"; fail=1; }
                ;;
            GDI32.DLL)
                in_list "$name" "$GDI32_ALL" || { echo "  FAIL $name not in GDI32 whitelist"; fail=1; }
                ;;
            USER32.DLL)
                in_list "$name" "$USER32_ALL" || { echo "  FAIL $name not in USER32 whitelist"; fail=1; }
                ;;
            SHELL32.DLL)
                in_list "$name" "$SHELL32_ALL" || { echo "  FAIL $name not in SHELL32 whitelist"; fail=1; }
                ;;
            ADVAPI32.DLL)
                in_list "$name" "$ADVAPI32_ALL" || { echo "  FAIL $name not in ADVAPI32 whitelist"; fail=1; }
                ;;

            MSVCRT.DLL)
                if [ "$PROFILE" = "nt" ]; then
                    in_list "$name" "$MSVCRT_ALL" || { echo "  FAIL $name not in msvcrt whitelist"; fail=1; }
                fi
                ;;
        esac
    fi
done < "$TMP"

if [ "$any" -eq 0 ]; then
    echo "FAIL: no import table found"
    exit 1
fi
if [ "$fail" -ne 0 ]; then
    echo "IMPORT GATE FAILED ($PROFILE): $EXE"
    exit 1
fi
echo "IMPORT GATE PASS ($PROFILE): $EXE"
exit 0
