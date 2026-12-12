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

## Status

No real Win98 hardware, OWC/MSVC, or live-capsule run is claimed here. Those
operator-only checks remain **PENDING**. The TOFU semantics are unchanged on
9x: mismatch is a hard block, expiry requires explicit continuation, and
CertificateVerify/key possession is still enforced.

Local Gemini pins and saved bodies are plaintext at rest.
