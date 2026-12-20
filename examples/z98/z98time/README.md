> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# z98time — Win9x clock rescue CLI

`z98time.exe` restores a plausible UTC clock on a machine with a dead CMOS
battery, then reports the trusted state for other tools. It is a no-CRT Win9x
console tool built from the M1 trusted-base stdlib (`std_time`,
`std_time_sync`, `std_sntp`, `std_state`, `std_os`, `std_debug`, `std_file`).

## Usage

```text
z98time.exe --ensure
z98time.exe --status
z98time.exe --query
z98time.exe --set-manual YYYY-MM-DDTHH:MM:SSZ
```

- `--ensure` runs `timeEnsure`: if the clock is already plausible it does
  nothing; otherwise it tries SNTP, sets the clock, and writes the state. It
  exits 0 only for `ready`.
- `--status` prints the RTC Unix time, last-good state, source, and validity.
  It never mutates the clock or the state.
- `--query` queries SNTP and prints the sample (`server`, `unix`,
  `offset_ms`, `rtt_ms`, `stratum`). It does not set the clock.
- `--set-manual` validates the UTC value, sets the clock, and writes
  `source=manual` state.

Exit codes:

| Code | Meaning |
|:--|:--|
| 0 | `ready` / success |
| 1 | `invalid` or network failure |
| 2 | bad arguments (including malformed/out-of-range manual UTC) |
| 3 | state read/write failure |
| 4 | set-time failure |
| 5 | `approximate` (explicit `allow_approximate` override only) |

## Config: `z98time.ini`

The config lives in the writable directory: the executable directory when the
writable probe succeeds, else `TEMP` from `std_os.env("TEMP")`, else
`C:\WINDOWS\TEMP`. The same directory holds the default state file. No
fallback subdirectory is created.

```ini
[time]
floor=1767225600
slack=86400
timeout_ms=1500
servers=pool.ntp.org,time.windows.com
state=z98time.st
allow_approximate=false
```

Defaults: `floor` 2026-01-01T00:00:00Z (`1767225600`), `slack` `86400`,
`timeout_ms` `1500`, servers `pool.ntp.org,time.windows.com`,
`allow_approximate=false`. `state` is optional; a relative value is resolved in
the writable directory, an absolute value is used as given.

`allow_approximate` is an explicit operator override. `timeEnsure` returns
`approximate` only after SNTP fails and a manual/last-good state exists. It is
never an implicit upgrade.

## State: `z98time.st`

```text
version=1
last_good=1760000000
source=sntp
uncertainty_ms=1500
[crc32]
hash=0x........
```

The state is CRC-32 guarded by `std_state` and written through the rollback-safe
`.tp`/`.bk` sibling sequence. A missing or corrupt state is ignored.

## Crash files

The app installs `std.debug.setTrapHandler`:

- `crash.dmp` — captured register context (`std.debug.writeCoreDump`);
- `crash.log` — preallocated-buffer backtrace frames.

## Paths

- Exe directory: `std_os.modulePath` (Win32 `GetModuleFileNameA`), file name
  stripped. On POSIX `modulePath` is null, so the current directory is used.
- Writable probe: create then delete a probe file in the exe directory.
- State fallback order: writable exe directory, `TEMP`, `C:\WINDOWS\TEMP`.
- State filename: `z98time.st` (8.3-safe).

## Build

Native (host) focused build:

```sh
ZIG=/tmp/p5m1_std_fix/zig1_5_clean OUT=/tmp/p5m1_time \
  sh examples/z98/z98time/tests/tier_time.sh
```

No-CRT Win9x cross-build and import gate:

```sh
ROOT="$PWD" DUMP_TARGET=-osw EXTRA_LIBS="-lwsock32" \
  bash scripts/win32_cross/cross_nocrt.sh \
  /tmp/p5m1_std_fix/zig1_5_clean examples/z98/z98time/main.zig \
  /tmp/p5m1_time/win /tmp/p5m1_time/z98time.exe
bash scripts/win32_cross/check_win9x_imports.sh /tmp/p5m1_time/z98time.exe 9x
```

## Focused tier scope

The native tier covers missing/valid status, invalid arguments, state
write/read, `--query` invalid arguments and an empty server list, malformed and
out-of-range `--set-manual` rejection with no state write, approximate exit 5
with `allow_approximate=true`, invalid exit 1 without it, and a read-only
exe-directory/TEMP fallback. It uses a no-op `settimeofday` interposer so the
positive state-write path runs without changing the host clock, and it never
uses the live network.

Live-network SNTP rescue, the real `SetSystemTime` host-clock set, and the
dead-CMOS operator checklist on Win98 are **PENDING** real-hardware evidence,
never PASS from CI.
