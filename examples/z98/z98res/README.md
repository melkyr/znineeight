# z98res — resident tray hub

`z98res.exe` is the P5-M2 resident tray hub. It owns one hidden `std_resident`
window/menu/tray and three tasks:

| Slot | Task | Timer | Responsibility |
|:--|:--|:--|:--|
| 0 | clock | 30 s retry, then 24 h | `std_time_sync.timeEnsure` |
| 1 | drop | 1 s housekeeping + `WM_SOCKET` | shared `drop.zig` listener/reaper |
| 2 | shot | on demand | shared `z98shot` capture writer |

The drop engine is `../z98drop/drop.zig`; the capture writer is the public
`writeShot` entry in `../z98shot/main.zig`. There is no second drop or capture
implementation. The resident never opens a `std_gfx` window and never writes
normal status text to stdout.

## Tray menu

- **Show upload URL / QR** — choose the URL host, verify the 53-byte QR limit,
  write `qr.bmp`, copy the URL to the clipboard, and shell-open the BMP.
- **Open inbox** / **Open outbox** — `ShellExecuteA` the configured folders.
- **Capture screenshot** — write a `SHOT.BMP`/`SHOT~N.BMP` into the shot outbox.
- **Sync time now** — run `timeEnsure` immediately; success schedules the 24 h
  clock tick, failure returns to the 30 s retry.
- **Start with Windows** — toggle the `HKCU\...\Run` value.
- **Exit** — close the hidden window and quit.

`WM_COMMAND` is broadcast to all tasks; each task ignores IDs it does not own.

## Config: `resident.ini`

Read from `std_shell.writableDir` (the exe directory when writable, else
`%TEMP%`, else `C:\WINDOWS\TEMP`). Missing or unreadable config keeps the
defaults.

```ini
[resident]
autostart=0
state_dir=C:\Z98

[drop]
host=
port=8080
inbox=C:\INBOX
outbox=C:\OUTBOX
max_file_mb=32
max_conn=4

[shot]
outdir=C:\OUTBOX
delay=0
cursor=0
```

- `[resident] autostart` is the initial Start-with-Windows state; the menu
  toggle writes/removes the Run value.
- `state_dir`, `inbox`, and `outbox` are created with `std_shell.ensureDir`
  (one level). A relative `state_dir` resolves against the writable directory.
  `[drop]` is parsed by `drop.zig`; relative `inbox`/`outbox` values resolve
  against the process current working directory, not the writable directory.
- `[drop]` is owned by `drop.zig`; `host` is optional.
- `[shot] delay` is milliseconds, bounded `0..30000`.

## Time: `z98time.ini`

The M1 file is reused with its exact `[time]` keys and defaults:

```ini
[time]
floor=1767225600
slack=86400
timeout_ms=1500
servers=pool.ntp.org,time.windows.com
state=z98time.st
allow_approximate=false
```

A relative `state` resolves against the writable directory.

## URL and QR

The host is `[drop] host` only when it is a dotted IPv4 no longer than 15
characters; otherwise the app uses `std_net.localIp`. The URL is
`http://HOST:PORT/?t=TOKEN`. If the result is longer than 53 bytes (the M1 QR
version-3 payload limit), the app shows an error and does not write a QR.
`drop.qrUrlFits` is the shared predicate; the tier verifies synthetic 53-byte
accept and 54-byte reject vectors.

A valid URL writes `qr.bmp` as a 1-bit BMP through `std_qr`/`std_bmp`, copies
the URL to the clipboard, and shell-opens the BMP.

## State, logs, crash files

- `drop.state` — token and counters, written by `drop.zig` through `std_state`.
- `resident.log` — this app's normal lifecycle/menu log.
- `crash.dmp` / `crash.log` — M1 trap handler (`crash.dmp` plus a bounded
  backtrace).
- `drop.log` — the shared engine log.

## Modes and lifecycle

```text
z98res.exe
z98res.exe --install
z98res.exe --uninstall
z98res.exe --self-test
```

`--install` writes `HKCU\...\Run\z98res` with the quoted absolute exe path;
`--uninstall` removes it. One instance per title is enforced by the resident
identity (mutex/window/class). `WM_QUERYENDSESSION` runs each task's shutdown
(the drop socket/state path flushes and closes); `WM_ENDSESSION` lets the PAL
remove the tray and quit; `WM_DESTROY` posts quit.

`--self-test` uses `openTest`, so it never calls `Shell_NotifyIconA`. It ticks
the three task slots 100 times with task work disabled, checks the synthetic
53/54 `qrUrlFits` vectors, writes a deterministic `qr.bmp`, and exits. It does
not open the tray, start the listener, set the clock, touch the clipboard, or
shell-open the BMP. Plan Task 13 Step 6 requires the tier to run self-test and
prove the QR write, so the QR step is the plan-mandated deviation from the
spec §9.3 "ticks 100 times with no work" wording; the task ticks remain
work-free.

## Build and focused tier

```sh
ZIG=/tmp/p5m2_binding_std/zig1_5_clean OUT=/tmp/p5m2_res \
  sh examples/z98/z98res/tests/tier_res.sh
```

The tier cross-builds the no-CRT executable with
`DUMP_TARGET=-osw EXTRA_LIBS="-luser32 -lshell32 -lwsock32 -ladvapi32 -lgdi32"`,
runs the Win9x import check, runs `--self-test` under Wine, validates the
`qr.bmp` header, and exercises `--install`/`--uninstall` against the Run key.

Expected: `TIER_RES PASS`. The Task 14 exact §13 import whitelist is applied,
and the three app import gates (`z98shot`, `z98drop`, `z98res`) pass on the
v160 seed. Real Win98 tray/menu, QR scan, clipboard, shutdown flush, idle CPU,
and capture remain **PENDING** until the operator records them. Wine is
evidence only, never a hardware PASS.
