# z98irc — native IRC client (P5-M4D)

`z98irc` is a cell-native IRC client built on `std_ui`/`std_gfx` with a
TLS 1.3-only transport (`std_tls` / `std_tls_io`), the frozen `std_irc` codec,
and the shared `common/cred.zig` credential store. It is not a DCC client.

## Usage

```text
z98irc [--profile <path>] [--test-events <path>]
z98irc --set-password <user:password>
z98irc --forget
```

Normal use reads `profile.ini`, calls `timeEnsure`, connects over TLS 1.3 with
the public CA store, registers with CAP/SASL PLAIN, joins the configured
channel, and runs the window. `--set-password` stores `user:password` in the
credential file; `--forget` removes it. `--test-events` is test-only: it replays
fixed `UiEvent` records (`kind target ch code mods x y button clicks wheel cmd
now_ms cols rows`) and is not part of normal CLI.

## Profile

`profile.ini` is plaintext `key=value` text. Keys: `server`, `port`, `nick`,
`user`, `realname`, `channel`, `cred_file`, `time_state`. Test profiles also
select a `scenario` section from the recorded `server.bin` transcript.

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
- CAP LS 302 multiline negotiation, SASL PLAIN (`std_irc` + `std_base64`),
  NICK/USER, 001 join, PING/PONG;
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
`irc_test.zig`, proves the fixture is byte-stable, cross-builds a no-CRT PE32
with `scripts/win32_cross/cross_nocrt.sh`, runs the Win9x import gate, and
replays fixed events under Wine/Xvfb. It covers the TLS 1.3-only config derived
from the connection config plus a TLS 1.2 server-flight rejection, time-ensure,
CAP/SASL success and failure, registration/join/PING, 10k messages, the RLE
ring, completion/history/flood, reconnect/backoff and reconnect status,
exact-8192-prefix and CR-boundary overflow discard across a split would-block
with a valid max-length line, classic caps, ISUPPORT, DCC ignore, credential
set/load/forget/redaction, and the full UI contract: wheel/PageUp/End scrollback,
auto-follow hold/follow, proportional scrollbar drag, tabs, splitter, Tab and
Shift+Tab focus, caret/clipboard editing, send-failure feedback, long-line
wrapping, and UTF-8 display folding. The replay uses live Win32 virtual-key and
wheel codes as well as recorded UiEvents. No live network is used.

Hardware/Win98/OWC/MSVC and live IRC servers remain operator-only PENDING.
