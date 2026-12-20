> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# z98gem on Windows 9x

`z98gem` builds as one no-CRT PE32 console/GUI image with the repo's
`scripts/win32_cross/cross_nocrt.sh` harness:

```sh
ROOT=$PWD DUMP_TARGET=-osw \
  EXTRA_LIBS="-lwsock32 -luser32 -lgdi32" \
  bash scripts/win32_cross/cross_nocrt.sh \
  <zig1> examples/z98/z98gem/main.zig <work> z98gem.exe
```

The import set is the Win9x-approved closed world: `KERNEL32.DLL`, `USER32.DLL`,
`GDI32.DLL`, and `WSOCK32.DLL` (`check_win9x_imports.sh 9x`). The test tier runs
the image under Wine/Xvfb on Linux; that is Linux-hosted evidence only.

## Runtime files

The app reads and writes these files in the current directory:

- `known_hosts.ini` — plaintext TOFU pins;
- `saved.gmi` — body saved with `Ctrl+S`;
- `time_state.ini` — time-ensure state;
- `ui_settings.ini` — persisted theme (`solarized`/`white`) and grid;
- `server.bin` / `response.gmi` — test-only replay inputs.

## UI feedback and help

The status bar advertises `F1 help` and includes the current error state; `F1`
opens a focus-trapped help overlay closed by `F1`/`Esc`/`Enter` with the Gemini
key map, CLI/commands, and 16-token colour legend. Before the synchronous
time/connect work blocks, the status/notice shows `connecting <host>` and
repaints. The TOFU modal keeps `Enter` as the default button
(Accept/Continue); Cancel/Esc cancels without writing a pin. After successful
TOFU/pin/expiry validation, the exact `<url>\r\n` request is sent over the
established TLS connection before reading the response; write failure closes
the connection and reports `connect`.

## Status

Real live-capsule navigation is verified separately by
`tests/tier_gem_live.sh` under Linux-hosted Wine/Xvfb: fresh temp dir with clean
`known_hosts.ini`, real network/TLS against `gemini://geminiprotocol.net/` and
`gemini://sdf.org/` (plus one real discovered link), real TOFU new-cert accept,
request send, response read/render, and pin persistence. The A7 final
regression re-ran this live check with the committed seed v183 compiler and
both targets passed. No real Win98 hardware or OWC/MSVC run is claimed here;
those operator-only checks remain **PENDING**.
The TOFU semantics are unchanged on 9x: mismatch is a hard block, expiry
requires explicit continuation, and CertificateVerify/key possession is still
enforced.

Local Gemini pins and saved bodies are plaintext at rest.
