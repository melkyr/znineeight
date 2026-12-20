> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# z98clip on Windows 98 / Win9x — build and operator checklist

`z98clip.exe` is the P5-M4C clipboard handoff server. This note is the Win9x
build/run guide and the real-hardware acceptance checklist. Wine results are
evidence only; every hardware line below is **PENDING** until the operator runs
it on a real Win98 machine, and is never recorded as PASS from CI.

## Build (no-CRT Win9x)

Run from the repo root with the v173 seed-built compiler:

```sh
ROOT="$PWD" DUMP_TARGET=-osw \
  EXTRA_LIBS="-lwsock32 -luser32 -lshell32 -ladvapi32 -lgdi32" \
  bash scripts/win32_cross/cross_nocrt.sh \
  /tmp/p5m4c_work/zig1_5_clean examples/z98/z98clip/main.zig \
  /tmp/p5m4c_clip/win /tmp/p5m4c_clip/z98clip.exe
bash scripts/win32_cross/check_win9x_imports.sh \
  /tmp/p5m4c_clip/z98clip.exe 9x
```

Expected: `XRUNRC=0` and `IMPORT GATE PASS (9x)`. The PE imports KERNEL32,
USER32, GDI32, SHELL32, ADVAPI32, and WSOCK32; **no MSVCRT.DLL**. Copy
`z98clip.exe` and a `resident.ini` (below) into the same Win98 directory.

```ini
[resident]
lan_ip=

[clip]
clip_enabled=1
clip_ttl=300
host=
port=8081
```

`clip_enabled=1` is required; with it absent or `0`, the app exits 0 without
opening a listener and writes no `clip.state`/`clip.log`.

## Operator checklist (real Win98)

1. **Default off.** Start once with `clip_enabled=0`. Expected: exit 0, no
   listener, no `clip.state`/`clip.log`.

2. **Start from z98res.** With `clip_enabled=1`, choose `Share clipboard` in
   the z98res tray menu. Expected: `z98clip.exe` appears detached, a tray tip
   reads clipboard sharing active, `clip.state`/`clip.log` appear beside the
   exe, and a `z98clip QR` window opens (or `z98clip-qr.bmp` is written).

3. **Phone page.** Scan the QR, or open `http://HOST:8081/clip?t=TOKEN` from
   the phone. Expected: a textarea showing the current Win98 clipboard. A
   wrong or missing token shows `403 Forbidden`.

4. **Set from phone.** Type text, press `Set clipboard`, then paste in a Win98
   app. Expected: the pasted text matches the phone text, with control bytes
   removed and at most 32 KiB kept.

5. **Busy clipboard.** Hold the clipboard open in another Win98 app and reload
   the phone page. Expected: `Clipboard busy. Try again shortly.`; posting
   while busy returns `503`. After the other app releases the clipboard, the
   page reads it again.

6. **TTL.** Set `clip_ttl=1`, restart, and wait. Expected: `clip.log` records
   `z98clip: ttl expired`, the listener closes, and `z98clip.exe` exits within
   a couple of seconds.

7. **Record.** Record the exact tray text, QR scan result, phone text, TTL
   duration, `clip.log` lines, and exit codes. Do not record Wine as a Win98
   PASS.

## Notes

- `z98clip` owns a standalone listener; it never shares or starts `z98drop`.
- It runs one resident message loop (`pollQrWindow` then
  `PeekMessage`/`MsgWaitForMultipleObjectsEx`); there is no second pump.
- The token is per-run and written to `clip.state`; there is no persisted
  credential and no `--forget`.
- The QR is capped at 134 bytes; longer URLs use the `z98clip-qr.bmp` text
  fallback.
