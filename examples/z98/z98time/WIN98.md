> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# z98time on Windows 98 / Win9x — build, run, operator checklist

`z98time.exe` is the P5-M1 clock-rescue console tool. This note is the Win9x
build/run guide and the real-hardware acceptance checklist. Wine/Xvfb results
are evidence only; every hardware line below is **PENDING** until the operator
runs it on a real Win98 machine, and is never recorded as PASS from CI.

See also [`../qrtool/WIN98.md`](../qrtool/WIN98.md) for the QR/BMP half of the
end-to-end flow.

## Build (no-CRT Win9x)

Run from the repo root with the v158 seed-built compiler:

```sh
ROOT="$PWD" DUMP_TARGET=-osw EXTRA_LIBS="-lwsock32" \
  bash scripts/win32_cross/cross_nocrt.sh \
  /tmp/p5m1_std_fix/zig1_5_clean examples/z98/z98time/main.zig \
  /tmp/p5m1_time/win /tmp/p5m1_time/z98time.exe
bash scripts/win32_cross/check_win9x_imports.sh /tmp/p5m1_time/z98time.exe 9x
```

Expected: `XRUNRC=0` and `IMPORT GATE PASS (9x)`. Imports are KERNEL32
(`SetSystemTime` is the only clock setter) and WSOCK32 only; **no MSVCRT.DLL**.
Copy `z98time.exe` to the Win98 test directory (8.3-safe paths).

## Config and state (expected files)

Config is `z98time.ini`, section `[time]`, in the writable directory: the exe
directory when the create+delete probe succeeds, else `%TEMP%`, else
`C:\WINDOWS\TEMP`. Defaults:

```ini
[time]
floor=1767225600
slack=86400
timeout_ms=1500
servers=pool.ntp.org,time.windows.com
state=z98time.st
allow_approximate=false
```

State `z98time.st` is a text body plus a CRC-32 tail:

```text
version=1
last_good=1760000000
source=sntp
uncertainty_ms=1500
[crc32]
hash=0x........
```

A missing or CRC-corrupt state is ignored; the `.tp`/`.bk` sibling sequence is
the rollback-safe write path. No fallback subdirectory is created.

## Operator checklist (real Win98)

Run each command from the Win98 command prompt and record the exact output.

1. **Dead CMOS.** Boot with a dead/discharged CMOS battery (or pull it) and let
   the RTC come up at an implausible date (1980/1998). Confirm the clock is
   wrong to the operator. This is the state the tool exists to repair.
2. **Clock rescue.** Run:

   ```text
   z98time.exe --ensure
   ```

   Expected on success: `ensure=ready` and exit code 0 (network reachable,
   SNTP accepted). It exits 1 for `ensure=invalid` or a network failure. It can
   exit 5 with `ensure=approximate` only when `allow_approximate=true` is
   explicitly set **and** a prior manual/last-good state exists; on dead CMOS
   with no state, `allow_approximate` alone still gives `ensure=invalid` and
   exit 1. A successful run sets the clock and writes `source=sntp` state.
3. **Confirm trusted status.** Run:

   ```text
   z98time.exe --status
   ```

   Expected: exit code 0 and lines `rtc=<unix>`, `last_good=<unix>`,
   `source=sntp`, `uncertainty_ms=<ms>`, `status=ready`. `rtc`/`last_good` are
   the current/saved UTC Unix seconds. With no state file the expected lines
   are `last_good=none`, `source=none` with `status=ready` when the RTC itself
   is plausible.
4. **Query without setting.** Run:

   ```text
   z98time.exe --query
   ```

   Expected: exit code 0 and a printed sample `server=<host>`,
   `unix=<int>`, `offset_ms=<int>`, `rtt_ms=<uint>`, `stratum=<uint>`.
   `--query` only prints the SNTP sample; it never sets the clock and never
   writes state. Confirm `--status` still reports `source=sntp`/the prior state
   (the RTC is not reset by `--query`).
5. **Valid manual set (scratch/non-critical clock only).** On a test machine
   whose clock is expendable, pick a UTC in range and run:

   ```text
   z98time.exe --set-manual 2026-01-02T03:04:05Z
   ```

   Expected: `set-manual: ok`, exit code 0. Then run `--status`: expected
   `last_good=<that UTC as Unix seconds>`, `source=manual`, and
   `status=approximate` (exit code 5). Manual time is deliberately
   approximate/valid-low-trust; the source/validity pair must be
   `manual`/`approximate`. Malformed, invalid-calendar, out-of-range, or
   non-`Z` values must print `z98time: bad --set-manual UTC value` and exit 2
   with no state write.
6. **Read-only exe directory + TEMP fallback.** Run the exe from a
   write-protected location (a write-protected floppy or a read-only network
   share) with `TEMP` pointing at a writable directory, e.g.:

   ```text
   set TEMP=C:\TEMP
   A:\z98time.exe --set-manual 2026-01-02T03:04:05Z
   A:\z98time.exe --status
   ```

   Expected: the state write/read happens in `%TEMP%\z98time.st`, config is
   read from `%TEMP%\z98time.ini` when present, and **no** `z98time.ini`,
   `z98time.st`, or `z98probe.tmp` is created in the read-only exe directory.
7. **End-to-end acceptance (clock -> QR -> Paint).** With the clock now
   trusted, continue to [`../qrtool/WIN98.md`](../qrtool/WIN98.md): export a
   QR BMP, scan it with a phone, and open the same BMP in Paint. Record the
   phone decode and the Paint result.

## PENDING real-hardware evidence (never PASS from CI)

- Live-network SNTP `--query`/`--ensure` rescue.
- Real `SetSystemTime` host-clock set for `--set-manual` and SNTP success.
- The dead-CMOS -> SNTP -> `--status` checklist above.
- The phone QR scan and Paint check in the end-to-end flow.
