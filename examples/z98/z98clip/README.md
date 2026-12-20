> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# z98clip — clipboard handoff

`z98clip.exe` is a standalone, no-CRT Win9x server that hands the desktop
clipboard to a phone on the LAN. It owns its own listener and does not share
`z98drop`'s listener or start a second message pump. `z98res` starts it
detached from the `Share clipboard` tray menu entry.

It is off by default. Enable the `[clip]` section of `resident.ini` beside the
executable:

```ini
[resident]
lan_ip=

[clip]
clip_enabled=1
clip_ttl=300
host=
port=8081
```

- `clip_enabled` must be `1`/`true`/`yes`/`on` (default off).
- `clip_ttl` is the sharing lifetime in seconds. Default `300`; values are
  clamped to `3600`. The server logs `z98clip: ttl expired`, closes its
  listener, and exits when the TTL ends.
- `host` is the URL host shown to the phone. Empty selects the LAN address
  (`lan_ip` override, then `std_net.lanAddress`, then `localIp`).
- `port` defaults to `8081` so it never collides with `z98drop` on `8080`.

On start the app writes the per-run token to `clip.state` beside the
executable, appends to `clip.log`, shows a tray tip (`clipboard sharing
active`), and shows a QR window for
`http://HOST:PORT/clip?t=TOKEN`. If the URL is longer than the 134-byte QR
cap, it writes the URL as a 1-bit BMP text fallback (`z98clip-qr.bmp`).

## Routes

All routes require the 22-character Base64url token in `t=TOKEN`; a missing or
mismatched token returns `403`.

```text
GET  /clip?t=TOKEN   textarea page showing the current clipboard
POST /clip?t=TOKEN   set the clipboard to the request body
```

- The body is treated as raw text. A leading `text=` produced by the page's
  `text/plain` form is stripped.
- Both directions pass through the shared `std_shell_clip.filterText`: only
  printable ANSI 32-126 plus TAB/CR/LF are kept and the result is capped at
  32 KiB. There is no local filter copy.
- `GET` renders `Clipboard busy. Try again shortly.` with an empty textarea
  when another app holds `OpenClipboard`; the getter retries and then reports
  busy instead of hanging.
- `POST` while the clipboard is busy returns `503`.
- Only `/clip` exists. Other paths return `404`; a path-like body is clipboard
  text and is never opened as a file.

## Build and focused tier

```sh
ZIG=/tmp/p5m4c_work/zig1_5_clean OUT=/tmp/p5m4c_clip \
  sh examples/z98/z98clip/tests/tier_clip.sh
```

Expected: `TIER_CLIP PASS`. The tier cross-builds the Win9x PE32, runs the 9x
import gate, drives the routes under Wine, checks the OS clipboard through a
helper, exercises the busy path, the >134-byte BMP fallback, the TTL, and the
default-off behavior. Real Win98 tray/QR/TTL are operator-only; see
`WIN98.md`.
