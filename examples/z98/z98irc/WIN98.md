> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# z98irc on Windows 9x

`z98irc` builds as one no-CRT PE32 console/GUI image with the repo's
`scripts/win32_cross/cross_nocrt.sh` harness:

```sh
ROOT=$PWD DUMP_TARGET=-osw \
  EXTRA_LIBS="-lwsock32 -luser32 -lgdi32" \
  bash scripts/win32_cross/cross_nocrt.sh \
  <zig1> examples/z98/z98irc/main.zig <work> z98irc.exe
```

The import set is the Win9x-approved closed world: `KERNEL32.DLL`, `USER32.DLL`,
`GDI32.DLL`, and `WSOCK32.DLL` (`check_win9x_imports.sh 9x`). The test tier runs
the image under Wine/Xvfb on Linux; that is Linux-hosted evidence only.

## Runtime files

The app reads and writes these files in the current directory:

- `profile.ini` — server/nick/channel and credential-file name;
- `z98irc.cred` — plaintext-at-rest SASL credential via `common/cred.zig`
  (`std_state` CRC + `.tp`/`.bk` rollback);
- `time_state.ini` — time-ensure state;
- `crash.log` / `crash.dmp` — redacted crash output when no secret is loaded;
- `server.bin` / `events.txt` — test-only replay-harness inputs, not production app files.

## Credentials

`--set-password user:password` saves the credential; `--forget` removes it and
its rollback siblings. The app installs crash redaction before loading the
credential and never prints the SASL payload. The credential file itself is
plaintext at rest; there is no OS keystore.

## Input and display

The input field keeps the block caret in view and supports Win9x `CF_TEXT`
clipboard copy/cut/paste (`Ctrl+A/C/X/V`). The shared UI folds UTF-8 display
cells to the 8-bit cell grid and wraps long messages into virtual rows; the
scrollback pane keeps the user's position until they return to the bottom.
`Tab` completes a nick only without modifiers; `Shift+Tab` moves focus, and
`PageUp`/`PageDown`/`End` scroll the message pane. `F1` (and `/help`) opens the
focus-trapped help overlay with the key map, slash commands, and 16-token
colour legend; `F1`, `Esc`, or `Enter` closes it and returns focus to the
input. The hint row advertises `Enter send`, `F1 help`, and `/commands`.
Successful sent messages echo locally once; failed or flood-denied sends append
nothing, and `/list` renders bounded 321/322/323 system lines.

## Status

No real Win98 hardware, OWC/MSVC, or live IRC-server run is claimed here. Those
operator-only checks remain **PENDING**. TLS 1.3-only enforcement, CAP/SASL,
and the recorded transcript path are unchanged on 9x.
