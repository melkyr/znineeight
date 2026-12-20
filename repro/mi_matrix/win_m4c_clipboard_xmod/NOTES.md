> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# win_m4c_clipboard_xmod

Purpose: Windows/Wine evidence for the Task 8 PAL clipboard getter
`std_shell.clipboardGetText` and the existing `std_shell.clipboardSetText`
round-trip. Not in `scripts/stdlib/expected_dirs.txt`; Windows-only fixture.

## What it pins

- `roundtrip ok`: `clipboardSetText("hello clipboard")` then
  `clipboardGetText` returns the same bytes.
- `empty text ok`: a present but empty `CF_TEXT` returns a non-null, zero-length
  slice (empty is not the same as missing).
- `missing clipboard ok`: after `OpenClipboard`/`EmptyClipboard`/
  `CloseClipboard`, `GetClipboardData(CF_TEXT)` is absent and the getter returns
  null.
- `oversized cap ok`: a 40000-byte `CF_TEXT` is read back capped at
  32768 bytes (`MAX_CLIP`); the first and last returned bytes are `A`.
- `busy null ok`: the getter's bounded `OpenClipboard` retry returns null while
  another process holds the clipboard open; it does not hang.
- `busy release ok`: after the holder closes and exits, the same getter returns
  the original `busy probe` text.
- `clipboard ok`: only reached when every check passed (`RUNRC=0`).

The busy holder is this same executable spawned with `--hold` via
`std_os.spawnProcessA` (`CREATE_NO_WINDOW`). The child creates a real window
(`RegisterClassA`/`CreateWindowExA`) and calls `OpenClipboard(hwnd)` with that
non-null handle, then holds it for 8 s. The parent sets `busy probe`, then polls
the getter until it returns null. Wine's server only rejects a second open when
the existing open window differs, so a null-handle holder would not reproduce
the busy path; the real HWND does, matching Windows. All window/clipboard
symbols used are already in the Win9x import gate.

## Refresh the work lib first

```sh
cd /workspace/znineeight/.worktrees/p5-m4c-publish-apps
cp sf/src/std*.zig /tmp/p5m4c_work/lib/
```

## Build

```sh
ROOT="$PWD" DUMP_TARGET=-osw EXTRA_LIBS="-lshell32 -ladvapi32 -luser32" \
  bash scripts/win32_cross/cross_nocrt.sh /tmp/p5m4c_work/zig1_5_clean \
  repro/mi_matrix/win_m4c_clipboard_xmod/main.zig \
  /tmp/p5m4c_t8/win /tmp/p5m4c_t8/win/prog.exe
```

Observed: `XRUNRC=0` (`dump: rc=0 error_brk=0 panic=0 c=14 no-crt link ok`).

## Run

```sh
cd /tmp/p5m4c_t8/win
rm -rf /tmp/p5m4c_t8/wine && mkdir -p /tmp/p5m4c_t8/wine
WINEPREFIX=/tmp/p5m4c_t8/wine WINEARCH=win32 WINEDEBUG=-all \
  timeout 180 xvfb-run -a wine ./prog.exe
```

Observed: exit code `0`, stdout byte-identical to `expected.txt`. Wine writes
its prefix/config and the X shutdown notices to stderr only.

## Import gate

```sh
cd /workspace/znineeight/.worktrees/p5-m4c-publish-apps
bash scripts/win32_cross/check_win9x_imports.sh /tmp/p5m4c_t8/win/prog.exe 9x
```

Observed: `IMPORT GATE PASS (9x)` for `ADVAPI32.DLL`, `KERNEL32.DLL`,
`SHELL32.DLL`, and `USER32.DLL`.

## Expected stdout

```
roundtrip ok
empty text ok
missing clipboard ok
oversized cap ok
busy null ok
busy release ok
clipboard ok
```

Wine-only evidence; real Win9x hardware remains PENDING.
