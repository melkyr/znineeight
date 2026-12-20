> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# win_m4a_resident_launch_xmod

Purpose: Windows cross/Wine evidence for the Task 3 resident launcher
(`std_resident.residentLaunch` + `std_os.spawnProcessA`/`WaitForSingleObject`/
`GetExitCodeProcess`).

- Not in `scripts/stdlib/expected_dirs.txt`; this is a Windows-only fixture.
- Parent maps its own module path to a base name, then calls `residentLaunch`
  in `spawn_wait` mode (singleton, 10 s timeout). The `LaunchIo` spawn is
  `std_os.spawnProcessA` with `CREATE_NO_WINDOW` and cwd = `std_shell.exeDir`.
  The fixture rejects a missing `CREATE_NO_WINDOW`, any
  `DEBUG_ONLY_THIS_PROCESS` bit, or an empty cwd.
- The wait uses a fixture-local `MsgWaitForMultipleObjectsEx` +
  `PeekMessageA`/`TranslateMessage`/`DispatchMessageA` pump; those local
  declarations are test-only and are not new stdlib binding owners.
- Child mode (`--child`) exits 7; the parent asserts exit code 7, closes the
  process handle, prints `parent ok`, and exits 0. `spawnProcessA` uses
  `bInheritHandles = 0`, so the child does not inherit stdout; the exit code is
  the child-ran evidence.
- `expected.txt`: `parent ok`; `expected.rc`: `0`.

Command:

```sh
ROOT="$PWD" DUMP_TARGET=-osw EXTRA_LIBS="-luser32 -lshell32 -ladvapi32" \
  bash scripts/win32_cross/cross_nocrt.sh /tmp/p5m4a_work/zig1_5_clean \
  repro/mi_matrix/win_m4a_resident_launch_xmod/main.zig \
  /tmp/p5m4a_res_launch /tmp/p5m4a_res_launch/prog.exe
```

Run:

```sh
WINEPREFIX=/tmp/p5m4a_res_wine WINEARCH=win32 \
  xvfb-run -a wine /tmp/p5m4a_res_launch/prog.exe
```

Expected: `parent ok` only (`spawnProcessA` uses `bInheritHandles = 0`, so the
child's stdout is not inherited; the parent asserts the child exit code 7
before printing), run exit code 0. Import gate:

```sh
bash scripts/win32_cross/check_win9x_imports.sh /tmp/p5m4a_res_launch/prog.exe 9x
```
