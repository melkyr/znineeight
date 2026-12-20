> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# z98res — resident tray hub

`z98res.exe` is the P5-M2 resident tray hub. It owns one hidden `std_resident`
window/menu/tray and five tasks:

| Slot | Task | Timer | Responsibility |
|:--|:--|:--|:--|
| 0 | clock | 30 s retry, then 24 h | `std_time_sync.timeEnsure` |
| 1 | drop | 1 s housekeeping + `WM_SOCKET` | shared `drop.zig` listener/reaper |
| 2 | shot | on demand | shared `z98shot` capture writer |
| 3 | wall | 6 h after the first launch | no-arg `z98wall.exe --once` worker |
| 4 | ingest | 5 s | `ReadDir` poll of `COLLECT\INBOX`, one `z98wall.exe --ingest` worker per file |

The drop engine is `../z98drop/drop.zig`; the capture writer is the public
`writeShot` entry in `../z98shot/shot.zig`. There is no second drop or capture
implementation. The wall task launches the no-arg `z98wall.exe --once` worker
through `residentLaunch` (`spawn_wait`, 120 s bounded wait, explicit cwd = exe
dir, singleton) at startup and re-launches it on each `WM_TIMER`; the worker
exit code, timeout, and busy refusal are logged. The resident never opens a
`std_gfx` window outside the in-process QR action and never writes normal
status text to stdout.

## Tray menu

- **Show upload URL / QR** — choose the URL host, verify the 134-byte QR limit,
  write `qr.bmp`, copy the URL to the clipboard, and shell-open the BMP.
- **Show drop QR** — open the non-blocking in-process QR window directly with
  the hub's drop token; no second listener and no `z98drop --qr`.
- **Refresh wallpaper now** — run the configured `z98wall.exe --once` worker
  immediately.
- **Choose LAN address** — when several private addresses exist, one entry per
  `lanCandidates` address is added; the choice is persisted as `lan_ip=`.
- **Open inbox** / **Open outbox** — `ShellExecuteA` the configured folders.
- **Capture screenshot** — write a `SHOT.BMP`/`SHOT~N.BMP` into the shot outbox.
- **Sync time now** — run `timeEnsure` immediately; success schedules the 24 h
  clock tick, failure returns to the 30 s retry.
- **Start with Windows** — toggle the `HKCU\...\Run` value.
- **Exit** — close the hidden window and quit.

`WM_COMMAND` is broadcast to all tasks; each task ignores IDs it does not own.
The wall/menu/QR/LAN entries are loaded from `[menu.N]` in `resident.ini`
(see `resident.ini.sample`). The resident loop is a `PeekMessage`/`MsgWait`
pump that calls `pollQrWindow` before dispatch, so QR Esc/click is never
consumed by a nested `GetMessage` pump.

## Photo ingest poll

The ingest task reads `wall.ini` (`collection=`, default `COLLECT`), resolves
it against the writable base, creates `COLLECT\INBOX`, `COLLECT\INBOX\WORK`,
and `COLLECT\INBOX\REJECT` with `ensureDir`, and arms a 5 s `WM_TIMER`. Each
tick uses `std_file.openDir`/`readDir` once (never `ReadDirectoryChangesW`),
skips `.`/`..` and drop `PART*.TMP` files, claims the first remaining file by
moving it into `WORK`, and spawns one detached
`z98wall.exe --ingest <absolute WORK path>` worker with cwd = writable base.
The timer never blocks on the worker: if a worker is still running the tick
logs `ingest busy` and retries next tick, so no second worker and no timer
re-entry. Worker exit codes are logged; a nonzero/crashed worker is isolated
and the resident keeps running. A transient `CreateProcess` failure retries
the same claim up to three ticks before moving it to `REJECT`. Over-long or
invalid names are rejected to `REJECT\INGEST.BAD`, never retried forever.
The last wallpaper stays on any worker move/manifest failure because the
worker applies `wall.bmp` only after the collection add succeeds.

## Config: `resident.ini`

Read from `std_shell.writableDir` (the exe directory when writable, else
`%TEMP%`, else `C:\WINDOWS\TEMP`). Missing or unreadable config keeps the
defaults.

```ini
[resident]
autostart=0
state_dir=C:\Z98
lan_ip=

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

[menu.0]
label=Refresh wallpaper now
exe=z98wall.exe
args=--once
command_id=108
mode=spawn_wait
timeout_ms=120000
singleton=true

[menu.1]
label=Show drop QR
exe=z98res.exe
args=
command_id=109
mode=in_process
timeout_ms=0
singleton=false

[menu.2]
label=Choose LAN address
exe=z98res.exe
args=
command_id=110
mode=in_process
timeout_ms=0
singleton=false
```

- `[resident] autostart` is the initial Start-with-Windows state; the menu
  toggle writes/removes the Run value.
- `[resident] lan_ip` is the persisted LAN picker choice consumed by
  `std_net.lanAddress`; an empty value selects the first private candidate.
- `[menu.N]` sections (N 0..7, unique) load the tray wall/QR/LAN entries.
  `exe` must be non-empty; `mode` is `in_process`, `spawn_wait`, or
  `spawn_detached`. The Task 8 sample uses `spawn_wait`/120000 for the wall
  worker and `in_process` for the drop QR window and LAN picker.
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
characters; otherwise the app uses `std_net.lanAddress` with the persisted
`lan_ip` override, falling back to `std_net.localIp`. The URL is
`http://HOST:PORT/?t=TOKEN`. If the result is longer than 134 bytes (the QR
version-6 payload limit), the app shows an error and does not write a QR.
`drop.qrUrlFits` is the shared predicate; the tier verifies synthetic 134-byte
accept and 135-byte reject vectors.

A valid URL writes `qr.bmp` as a 1-bit BMP through `std_qr`/`std_bmp`, copies
the URL to the clipboard, and shell-opens the BMP. The **Show drop QR** menu
entry instead calls `showQrWindow` with the same in-process token and opens a
non-blocking window; the resident loop polls it on every iteration.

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
the clock/drop/shot slots 100 times with task work disabled, checks the
synthetic 134/135 `qrUrlFits` vectors, writes a deterministic `qr.bmp`, and
exits. It does not launch the wall worker, open the tray, start the listener,
set the clock, touch the clipboard, or shell-open the BMP. Plan Task 13 Step 6
requires the tier to run self-test and prove the QR write, so the QR step is
the plan-mandated deviation from the spec §9.3 "ticks 100 times with no work"
wording; the task ticks remain work-free.

## Build and focused tier

```sh
ZIG=/tmp/p5m4a_work/zig1_5_clean OUT=/tmp/p5m4a_res \
  sh examples/z98/z98res/tests/tier_res.sh
ZIG=/tmp/p5m4a_work/zig1_5_clean OUT=/tmp/p5m4a_res_launch \
  sh examples/z98/z98res/tests/tier_res_launch.sh
ZIG=/tmp/p5m4c_work/zig1_5_clean OUT=/tmp/p5m4c_ingest \
  sh examples/z98/z98res/tests/tier_ingest.sh
```

The tiers cross-build the no-CRT executable with
`DUMP_TARGET=-osw EXTRA_LIBS="-luser32 -lshell32 -lwsock32 -ladvapi32 -lgdi32"`,
run the Win9x import check, run `--self-test` under Wine, validate the
`qr.bmp` header, and exercise `--install`/`--uninstall` against the Run key.
`tier_res_launch.sh` additionally drives the real PE under Wine with test
`z98wall.exe`/`z98drop.exe` helpers: it verifies `[menu.N]` loading, the
no-arg `--once` spawn/cwd/exit-code log, the timeout termination, the
singleton refusal, a simulated `WM_TIMER` re-launch, the 6-hour timer arm, and
the in-process drop QR window (with no second listener). `tier_ingest.sh`
additionally builds the native ingest helper and both no-CRT executables, runs
`z98wall --ingest` against PNG/JPEG/GIF/BMP/TGA/PNM fixtures, checks CRC
dedupe, WebP/oversized rejection, EXIF orientation, accept/move/manifest, the
24,000,000 B stage constants, and a real z98res 5 s poll with a fake crashing
worker (crash isolation).

Expected: `TIER_RES PASS`, `TIER_RES_LAUNCH PASS`, and `TIER_INGEST PASS`.
Real Win98 tray/menu, QR scan, clipboard, shutdown flush, idle CPU, the 6-hour
wall timer, the wall-clock 5 s ingest poll, real-hardware ntfy delivery, the
LAN picker, and capture remain **PENDING** until the operator records them.
Wine is evidence only, never a hardware PASS.
