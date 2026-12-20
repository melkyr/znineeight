> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# z98res on Windows 98 / Win9x — build, run, operator checklist

`z98res.exe` is the P5-M2 resident tray hub. This note is the Win9x build/run
guide and the real-hardware acceptance checklist. Wine/Xvfb results are
evidence only; every hardware line below is **PENDING** until the operator runs
it on a real Win98 machine, and is never recorded as PASS from CI.

## Build (no-CRT Win9x)

Run from the repo root with the seed-built compiler:

```sh
ROOT="$PWD" DUMP_TARGET=-osw \
  EXTRA_LIBS="-luser32 -lshell32 -lwsock32 -ladvapi32 -lgdi32" \
  bash scripts/win32_cross/cross_nocrt.sh \
  /tmp/p5m2_binding_std/zig1_5_clean examples/z98/z98res/main.zig \
  /tmp/p5m2_res/work /tmp/p5m2_res/z98res.exe
bash scripts/win32_cross/check_win9x_imports.sh /tmp/p5m2_res/z98res.exe 9x
```

Expected: `XRUNRC=0` and `IMPORT GATE PASS (9x)`. Task 14 added the exact
SHELL32/ADVAPI32 and KERNEL32/USER32/GDI32/WSOCK32 whitelist cases, so the
binary must import no `MSVCRT.DLL`, no unexpected DLL, and no non-§13 symbol.
Copy `z98res.exe` to an 8.3-safe test directory on the Win98 machine.


## Files and config

The writable directory is the exe directory when its create+delete probe
succeeds, else `%TEMP%`, else `C:\WINDOWS\TEMP`. Expected files:

- `resident.ini` — `[resident] autostart/state_dir/lan_ip`, `[drop] host/port/
  inbox/outbox/max_file_mb/max_conn`, `[shot] outdir/delay/cursor`, and
  `[menu.N]` wall/drop-QR/LAN entries (copy `resident.ini.sample`).
- `wall.ini` — `collection=` (default `COLLECT`) selects the photo-ingest
  collection; the poll creates `COLLECT\INBOX`, `COLLECT\INBOX\WORK`, and
  `COLLECT\INBOX\REJECT` and spawns one detached `z98wall.exe --ingest` worker
  per 5 s tick, skipping while the previous worker still runs. Optional
  `ntfy_topic=` enables the worker's TLS ntfy hook.
- `z98time.ini` — M1 `[time]` keys: `floor=1767225600`, `slack=86400`,
  `timeout_ms=1500`, `servers`, `state=z98time.st`, `allow_approximate=false`.
- `drop.state`, `drop.log`, `resident.log`, `crash.dmp`, `crash.log`, `qr.bmp`.

`state_dir`, `inbox`, and `outbox` are created one level with `ensureDir`.
Relative `state_dir`, `[shot] outdir`, and time `state` values resolve against
the writable directory. `[drop]` is parsed by `drop.zig`, so relative `inbox`
and `outbox` values resolve against the process current working directory. No
time or token is written to the registry. `[menu.0]` must point at
`z98wall.exe` with `args=--once`; the hub spawns it at startup and every 6
hours with a 120 s bounded wait and cwd = exe dir. `[menu.1]` opens the
in-process drop QR window (never `z98drop --qr`); `[menu.2]` is the LAN picker,
which persists `lan_ip=` in `[resident]`.

## LAN threat model (spec §11)

This is a casual-LAN tool. The 22-character token protects URL/QR access on
every route (upload, listing, and download); it is not hostile-network
hardening, and the hub provides no TLS. Do not expose the listener to an
untrusted network.

## Command-line modes

```text
z98res.exe                 resident tray loop
z98res.exe --install       write HKCU\...\Run\z98res with the quoted absolute exe
z98res.exe --uninstall     remove that Run value
z98res.exe --self-test     openTest; 100 ticks; 134/135 QR vectors; writes qr.bmp
```

`--self-test` never calls `Shell_NotifyIconA`, starts no listener, launches no
wall worker, sets no clock, and does not touch the clipboard or shell-open the
BMP.

## Operator checklist (real Win98)

Record exact output/screenshots for each entry.

1. **Tray icon and menu.** Start `z98res.exe`, confirm the tray icon appears.
   Right-click and confirm the base entries (Show upload URL / QR, Open inbox,
   Open outbox, Capture screenshot, Sync time now, Start with Windows, Exit)
   plus the loaded Refresh wallpaper now, Show drop QR, and Choose LAN address
   entries.
2. **Single instance.** Launch `z98res.exe` a second time. Expected: the second
   process exits and the first window/menu comes to the foreground; no duplicate
   tray icon or listener.
3. **Show URL / QR.** Choose the entry. Expected: `qr.bmp` in 8.3 form, the URL
   on the clipboard, and the BMP opened by the shell. Scan the BMP with a phone
   and confirm the URL `http://HOST:PORT/?t=TOKEN` loads the upload form.
4. **Show drop QR.** Choose the entry. Expected: a QR window opens in-process
   without a second listener; Esc or a left click closes it, and `resident.log`
   records `qr window`.
5. **Refresh wallpaper now / 6-hour timer.** Choose Refresh wallpaper now and
   confirm `z98wall.exe --once` runs with cwd = exe dir and `resident.log`
   records its exit code. Leave the hub running: the worker runs at startup and
   again after the 6-hour timer; the 120 s wait terminates a hung worker.
5b. **Photo ingest.** With `wall.ini collection=COLLECT`, copy a PNG/JPEG into
   `COLLECT\INBOX`. Within ~5 s the hub should claim it into
   `COLLECT\INBOX\WORK` and spawn one detached
   `z98wall.exe --ingest <absolute WORK path>` worker; the original should move
   to `COLLECT\IMGnnn.EXT`, `COLLECT\MANIFEST.INI` should gain the slot, and the
   wallpaper should update. A second copy of the same bytes, WebP, or a
   >10,000,000 B file must land in `COLLECT\INBOX\REJECT`; `resident.log`
   records each worker exit code and a crashed/hung worker must not stop the
   hub or the next poll.
6. **Choose LAN address.** With several private adapters, select a candidate
   and confirm `lan_ip=` is written under `[resident]`; the next QR URL uses it.
7. **Upload.** Upload a file from the phone browser. Expected: the file appears
   in `[drop] inbox` with a safe 8.3 name; `drop.log` and `drop.state` update.
8. **Outbox / browser download.** Put a BMP in the outbox (or use Capture).
   Open `http://HOST:PORT/shots?t=TOKEN`, download the BMP, and confirm it is
   served as `image/bmp`.
9. **Capture.** Choose Capture screenshot. Expected: a new
   `SHOT.BMP`/`SHOT~N.BMP` in the shot outbox; confirm pixel content on the
   real display.
10. **Sync time now.** With SNTP reachable, choose Sync time now. Expected: the
    clock is repaired and the next attempt is scheduled 24 h away; on failure it
    retries after 30 s. Confirm `z98time.st` records `source=sntp`.
11. **Start with Windows.** Toggle it on, inspect
    `HKCU\Software\Microsoft\Windows\CurrentVersion\Run\z98res`, and confirm the
    data is the quoted absolute exe path. Reboot and confirm autostart. Toggle it
    off and confirm the value is removed.
12. **Shutdown flush.** Close Windows with the hub running. Expected:
   `WM_QUERYENDSESSION` flushes/closes the drop sockets and state, the tray icon
   leaves, and no `PART*.TMP` remains in the inbox.
13. **Idle CPU and memory.** Leave the hub idle for 100 timer ticks. Expected:
    0% idle CPU, timer tick < 0.2 ms, idle working set < 1.5 MiB.
14. **P2 throughput.** Upload and download a representative file over the
    Win98 network. Expected on a P2/300 with a 10 Mbps NIC: upload >= 150 KB/s
    and download >= 250 KB/s. Record the measured values and confirm integrity
    still matches after the transfer.
15. **Exit.** Choose Exit. Expected: the tray icon disappears and the process
    exits cleanly.

## PENDING real-hardware evidence (never PASS from CI)

- Tray icon/menu and single-instance surfacing.
- Phone QR scan, clipboard copy, and shell-open of `qr.bmp`.
- Win98 file transfer integrity/throughput and browser BMP download.
- `WM_QUERYENDSESSION` flush and `WM_ENDSESSION` tray removal.
- Run-key persistence across reboot and the menu toggle.
- 100-tick idle CPU, capture pixel content, and memory budget.
- 6-hour wall timer, process-per-run worker, and LAN picker persistence.
- Wall-clock 5 s ingest polling, real phone-drop-to-collection flow, and
  real-hardware ntfy delivery over TLS.
