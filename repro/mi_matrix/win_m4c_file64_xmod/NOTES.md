> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# win_m4c_file64_xmod

Purpose: Windows-only high-word evidence for `std_file` 64-bit offsets
(Task 2, M4C). Not in `scripts/stdlib/expected_dirs.txt`; this is a
Windows/Wine fixture, not a native Linux gate fixture.

## What it pins

`stdlib_file_seek64_xmod` already pins the POSIX `_llseek` path with a sparse
`>2 GiB` file. This fixture pins the Windows default (Win9x, `ZIG_WIN_NT`
unset) `pal_file_seek64` / `pal_file_size` high-word handling **without
creating a >2 GiB file**:

- High-word-denominated `SEEK_SET` by `4 GiB + 1 KiB` (`HI = 4294968320`,
  distance high DWORD = 1) returns that exact `i64`; this exercises
  `distance >> 32` and `((i64)high << 32) | low`.
- Seeking beyond EOF does not grow the file: `size()` still reports `4`, and
  a `read` at `HI` returns `0` (EOF).
- Negative high-word `SEEK_CUR` by `-HI` (high DWORD `0xFFFFFFFF`) returns to
  `0`.
- High-word `SEEK_END` by `HI` returns `4 + HI = 4294968324`.
- `pal_file_size`'s `GetFileSize(handle, &hi)` path runs on the small file
  (high DWORD 0), must not move the current position, and reports `4`; the
  same `((i64)hi << 32) | lo` merge is covered with a nonzero high word by
  the seeks above. A nonzero `GetFileSize` high DWORD requires a file of at
  least `4 GiB`, so this fixture deliberately leaves the file tiny.
- The marker `Z98!` is still readable after every seek.

Both Windows PAL branches are built and run with the same assertions: the
default 9x build imports `GetFileSize`/`SetFilePointer`; the `-DZIG_WIN_NT`
build imports `GetFileSizeEx`/`SetFilePointerEx`.

`expected.txt`: the recorded stdout below; `expected.rc`: `0`.

## Refresh the work lib first

```sh
cd /workspace/znineeight/.worktrees/p5-m4c-publish-apps
cp sf/src/std*.zig /tmp/p5m4c_work/lib/
```

## Default Win9x branch (`ZIG_WIN_NT` unset)

Build:

```sh
ROOT="$PWD" DUMP_TARGET=-osw \
  bash scripts/win32_cross/cross_nocrt.sh /tmp/p5m4c_work/zig1_5_clean \
  repro/mi_matrix/win_m4c_file64_xmod/main.zig \
  /tmp/p5m4c_t2/win9x /tmp/p5m4c_t2/win9x/prog.exe
```

Observed: `XRUNRC=0` (`dump: rc=0 error_brk=0 panic=0 c=10 no-crt link ok`).

Run:

```sh
cd /tmp/p5m4c_t2/win9x
rm -rf /tmp/p5m4c_t2/wine9x && mkdir -p /tmp/p5m4c_t2/wine9x
WINEPREFIX=/tmp/p5m4c_t2/wine9x WINEARCH=win32 WINEDEBUG=-all \
  timeout 180 wine ./prog.exe
```

Observed: exit code `0`, stdout byte-identical to `expected.txt`.

Import gate:

```sh
cd /workspace/znineeight/.worktrees/p5-m4c-publish-apps
bash scripts/win32_cross/check_win9x_imports.sh /tmp/p5m4c_t2/win9x/prog.exe 9x
```

Observed: `IMPORT GATE PASS (9x)`; `KERNEL32.DLL` imports include
`GetFileSize` and `SetFilePointer` (no `*Ex`).

## `ZIG_WIN_NT` branch

Build (the extra `-DZIG_WIN_NT` is applied to every emitted C file, selecting
`GetFileSizeEx`/`SetFilePointerEx` in `zig_pal.c`):

```sh
ROOT="$PWD" DUMP_TARGET=-osw \
  bash scripts/win32_cross/cross_nocrt.sh /tmp/p5m4c_work/zig1_5_clean \
  repro/mi_matrix/win_m4c_file64_xmod/main.zig \
  /tmp/p5m4c_t2/winnt /tmp/p5m4c_t2/winnt/prog.exe -DZIG_WIN_NT
```

Observed: `XRUNRC=0`.

Run:

```sh
cd /tmp/p5m4c_t2/winnt
rm -rf /tmp/p5m4c_t2/winent && mkdir -p /tmp/p5m4c_t2/winent
WINEPREFIX=/tmp/p5m4c_t2/winent WINEARCH=win32 WINEDEBUG=-all \
  timeout 180 wine ./prog.exe
```

Observed: exit code `0`, stdout byte-identical to `expected.txt` (same values
as the 9x branch).

Import gate:

```sh
cd /workspace/znineeight/.worktrees/p5-m4c-publish-apps
bash scripts/win32_cross/check_win9x_imports.sh /tmp/p5m4c_t2/winnt/prog.exe nt
```

Observed: `IMPORT GATE PASS (nt)`; `KERNEL32.DLL` imports include
`GetFileSizeEx` and `SetFilePointerEx` (no non-`Ex` calls).

## Expected stdout

```
size = 4
hi seek = 4294968320
hi cur = 0
hi end = 4294968324
marker = Z98!
file64 ok
```

Wine-only evidence; real Win9x hardware remains PENDING.
