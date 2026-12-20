> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# z98irc — native IRC client (P5-M4D)

`z98irc` is a cell-native IRC client built on `std_ui`/`std_gfx` with a
TLS 1.3-only transport (`std_tls` / `std_tls_io`), the frozen `std_irc` codec,
and the shared `common/cred.zig` credential store. It is not a DCC client.

## Usage

```text
z98irc [--profile <path>] [--join <#channel>]
z98irc --set-password <user:password>
z98irc --forget
```

Normal use reads `profile.ini`, calls `timeEnsure`, connects over TLS 1.3 with
the public CA store (`offer_aes256=true`), registers with CAP LS 302
accumulation and optional SASL PLAIN (or a free nick when no credential is
stored), joins the configured channel, and runs the window. `--set-password`
stores `user:password` in the credential file; `--forget` removes it.
`--join <#channel>` overrides the profile channel for normal runs.

## Profile

`profile.ini` is plaintext `key=value` text. Keys: `server`, `port`, `nick`,
`user`, `realname`, `channel`, `cred_file`, `time_state`. Unknown keys are
ignored. Test profiles may add a `scenario` key for the separate replay
harness (`tests/z98irc_replay.zig`), which selects a section from the recorded
`server.bin` transcript (default `full`).

There is no implicit default channel. A normal run requires
either `--join <#channel>` or an explicit `channel=...` line in the profile;
the channel must start with `#` or `&`, contain no spaces/control characters or
`,`, and fit the profile slot. Missing or invalid channels are rejected at
startup with a nonzero exit code. `--join` is validated with the same rules
and overrides the profile value.

## Features

- tabs, topic, virtual message pane, nick list, splitter, hint row, input,
  status bar;
- scrollback ring with a proportional scrollbar; wheel, PageUp/PageDown and
  End; auto-follow only while pinned to the bottom (user scroll is preserved);
- selectable tabs and a draggable nick-pane splitter;
- Tab/Shift+Tab focus travel; unmodified Tab in the input completes a nick;
- 2000-line scrollback ring with RLE styled runs; 10k-message survival;
- long messages wrap into virtual rows (and UTF-8 folds to display cells)
  instead of being silently clipped;
- caret movement, selection, and Ctrl+A/C/X/V clipboard editing in the input;
- CAP LS 302 multiline accumulation completes before `CAP END`; with a
  credential SASL PLAIN (`std_irc` + `std_base64`) starts after `CAP ACK`,
  while no credential uses free-nick registration without SASL;
- NICK/USER, 001 join, PING/PONG; a `433` taken nick without a credential is
  surfaced (`nick_in_use`) and stays unregistered rather than hanging;
- local echo appends successful `PRIVMSG` and `/me` ACTION messages once with
  the own nick and timestamp; failed or flood-denied sends append nothing;
  `echo-message` is not negotiated and server own-nick messages render normally;
- `/help` opens the same focus-trapped F1 help overlay (full key map, slash
  commands, 16-token colour legend; close with F1/Esc/Enter); `/list` sends
  `LIST` and renders 321/322/323 as bounded system lines (at most 128 `322`
  entries per response, truncated marker on 323); the hint row advertises
  `Enter send`, `F1 help`, and `/commands`;
- input history, flood token bucket, async reconnect/backoff status shown in
  the status bar, and send-failure feedback that keeps the input for retry;
- overlong lines discarded; 512-byte classic and 8192-byte IRCv3 caps;
- all 11 ISUPPORT tokens; CTCP ACTION/VERSION/PING; DCC ignored;
- `Ui` lives in static storage; all buffers are fixed and caller-supplied.

## Credentials and redaction

The app calls `cred.installCrashRedaction()` before loading the credential.
Crash text is redacted before it is written to `crash.log`; the SASL payload is
never printed or placed in the test send log. The credential file is plaintext
at rest through the shared `std_state` CRC/rollback store.

## Testing

`tests/tier_irc.sh` regenerates the committed `server.bin` transcript with
`irc_test.zig`, proves the fixture is byte-stable, cross-builds production
`z98irc` and the separate replay harness `tests/z98irc_replay.zig` as no-CRT
PE32 images with `scripts/win32_cross/cross_nocrt.sh`, runs the Win9x import
gate, and replays fixed events through the harness under Wine/Xvfb while the
production binary is checked for normal CLI and rejection of removed test flags
(`--test-events`). The harness replay owns fixed `UiEvent` records
(`kind target ch code mods x y button clicks wheel cmd now_ms cols rows`) and
the `scenario` profile selector; it is not part of normal CLI. It covers the
TLS 1.3-only config derived
from the connection config plus a TLS 1.2 server-flight rejection, time-ensure,
CAP LS 302 accumulation/SASL success and failure, free-nick registration,
taken nick without password, `--join` override and missing/invalid channel
rejection, registration/join/PING, 10k messages, the RLE
ring, completion/history/flood, local echo of successful `PRIVMSG`/`/me`
(no echo on failed or flood-denied sends, server own-nick messages rendered
normally), reconnect/backoff and reconnect status,
exact-8192-prefix and CR-boundary overflow discard across a split would-block
with a valid max-length line, classic caps, ISUPPORT, DCC ignore, credential
set/load/forget/redaction, F1 and `/help` overlay open/close/focus-trap/content
(including `/list` 321/322/323 bounded output), and the full UI contract:
wheel/PageUp/End scrollback,
auto-follow hold/follow, proportional scrollbar drag, tabs, splitter, Tab and
Shift+Tab focus, caret/clipboard editing, send-failure feedback, long-line
wrapping, and UTF-8 display folding. The replay uses live Win32 virtual-key and
wheel codes as well as recorded UiEvents. No live network is used.

Hardware/Win98/OWC/MSVC and live IRC servers remain operator-only PENDING.
