> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_resident_launch_xmod

GREEN fixture for the Task 3 resident launcher API:

- `std_resident.LaunchMode = enum(u8) { in_process = 0, spawn_wait = 1, spawn_detached = 2 }`
- `std_resident.MenuItem`, `std_resident.LaunchError`, `std_resident.LaunchIo`
- `std_resident.residentLaunch(r, item, io) LaunchError!u32`
- `std_resident.residentMenuLoad(r, ini_path) ResError!void`
- `Resident` PID/handle singleton table, `ResError.MenuParse`

The fixture is pure: a fake `LaunchIo` covers every launch branch on Linux
without any Win32 symbol. `residentLaunch` still builds the executable path from
`exeDir` (POSIX returns `"."`), passes cwd = that directory, and passes
`CREATE_NO_WINDOW` (`0x08000000`) as the creation flags; the fixture asserts the
`DEBUG_ONLY_THIS_PROCESS` bit (`0x00000002`) is never set.

## Coverage

- `menu load ok`: `[menu.0]`-style INI parsing. Asserts label/exe/args/
  command_id/mode/timeout_ms/singleton for `spawn_wait`, `in_process`, and
  `spawn_detached` entries and the `[resident]` section is ignored.
- `menu missing exe MenuParse`, `menu unknown mode MenuParse`,
  `menu duplicate number MenuParse`: malformed INI is rejected.
- `spawn wait ok code 7`: fake spawn succeeds, wait returns `WAIT_OBJECT_0`,
  exit code 7, one close; asserts flags, cwd `"."`, and command line
  `"./z98wall.exe" --once`.
- `spawn wait timeout TimedOut`: wait returns `WAIT_TIMEOUT` (258); the launcher
  terminates once, closes once, and returns `error.TimedOut` (logged).
- `spawn failed SpawnFailed`: spawn returns 0; no terminate/close.
- `detached pid 5000` then `detached singleton AlreadyRunning`: the first
  detached singleton is recorded; a second launch sees the handle still running
  (wait 0 = timeout), refuses with `error.AlreadyRunning`, and does not spawn.
- `detached reap ok`: a later launch's wait(handle, 0) reports exit, closes and
  clears the old entry, then spawns the next PID (5001).
- `in process 200`: `in_process` routes `dispatchMessage(WM_COMMAND,
  command_id, 0)` and returns the command id.
- `resident launch ok`: only reached when every check passed (RUNRC=0).

`residentLaunch` returns the exit code for `spawn_wait`, the PID for
`spawn_detached`, and the command id for `in_process`.

## Commands

Focused (`-ffast` regression harness):

```sh
ZIG=/tmp/p5m4a_work/zig1_5_clean
cp sf/src/std*.zig /tmp/p5m4a_work/lib/
bash scripts/stdlib/run_fixtures.sh "$ZIG" repro/mi_matrix/stdlib_resident_launch_xmod
```

Default-mode (`-fsafe`) safety harness:

```sh
bash scripts/stdlib/run_crypto_safe.sh /tmp/p5m4a_work/zig1_5_clean \
  repro/mi_matrix/stdlib_resident_launch_xmod
```

The Windows counterpart is `repro/mi_matrix/win_m4a_resident_launch_xmod`
(not pinned in `expected_dirs.txt`).
