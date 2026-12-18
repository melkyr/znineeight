# z98gem — native Gemini browser (P5-M4D)

`z98gem` is a cell-native Gemini client built on `std_ui`/`std_gfx` with a
TLS-only transport (`std_tls` / `std_tls_io`), TOFU certificate pinning, and the
frozen stdlib Gemini codec. It is not an HTTP client.

## Usage

```text
z98gem <gemini-url>
```

Normal use opens the window, fetches the URL, and drives the address bar,
document pane, and status bar. Test-only event replay lives in
`tests/gem_replay.zig`, which imports the production `transport.zig`,
`render.zig`, and `ui.zig` modules and is not part of the production CLI.

## Features

- address bar, document pane, status bar;
- Gemini over TLS 1.2/1.3 with TOFU first-contact and mismatch modals;
  `offer_aes256=true` offers TLS 1.3 AES-256-GCM alongside the default
  AES-128-GCM/ChaCha20 suites;
- pin state `new` / `pinned` / `CHANGED`; mismatch is a hard block;
- expired certificate warns and requires explicit continuation;
- after successful TOFU/pin/expiry validation, sends the exact `<url>\r\n`
  Gemini request over the established TLS connection before reading the
  response; a write failure closes the connection and reports `connect`;
- Gemini status 60 (client certificate required) is surfaced distinctly as
  `certificate-required` with no rendered body or links;
- text/gemini headings, lists, quotes, preformatted blocks, and links;
- long lines wrap to the pane width instead of being silently clipped;
- links open on click or double-click; `Enter` opens the selected row;
- keyboard selection follows the visible window (`Up`/`Down`, live VK codes);
- `Ctrl+1..9` opens a numbered link; back/forward is `Alt+Left/Right`;
- bookmark current page (`Ctrl+D`) and save the body to `saved.gmi` (`Ctrl+S`),
  with status-bar feedback and a live bookmark count;
- dynamic window title from the page heading (host fallback);
- `Ctrl+T` toggles solarized/white and persists `ui_settings.ini`;
- TOFU modal shows host, SHA-256 fingerprint, first-seen, and not-after;
  `Enter` activates the default button (Accept/Continue), while Cancel/Esc
  cancels without writing a pin;
- pre-fetch status/notice (`connecting <host>`) is painted before the
  synchronous time/connect work blocks; failures surface in status `error=`;
- `F1` opens a focus-trapped help overlay (close with `F1`/`Esc`/`Enter`) with
  the Gemini key map, CLI/commands, and 16-token colour legend, and the status
  bar advertises `F1 help`;
- status fields: MIME, body bytes, pin state, error, link count, bookmarks;
- body is read after the header CRLF until TLS close/EOF; truncation is shown.

## TOFU and local state

Pins live in `known_hosts.ini` in the current directory as plaintext text. Pin
identity is `(host, port)`, so the same host on different ports has distinct
pins. A host line stores `host[256]`, `port`, `sha256[32]`, `first_seen`, and
`not_after`. TOFU replaces chain trust only; `CertificateVerify`/key possession
is still verified. Local Gemini pins and saved bodies are plaintext at rest.

The app calls `timeEnsure` before every connect. Pins, bookmarks, and the saved
body are local; no credentials are stored.

## Testing

`tests/tier_gem.sh` records the TLS server flight from the deterministic test
ClientHello (matching the app's `offer_aes256=true` config), cross-builds
no-CRT PE32 production and replay-harness images with
`scripts/win32_cross/cross_nocrt.sh`, and replays fixed events through
`tests/gem_replay.zig` under Wine/Xvfb with a sibling `response.gmi` script.
The production binary is also checked to reject removed test flags. It covers
TOFU unknown/match/mismatch/CHANGED with host/fingerprint/first-seen/not-after
fields, Enter default Accept persistence plus post-accept pin lookup/second
fetch/body render, failure error visibility, Cancel/Esc, pre-fetch
status/notice repaint before blocking connect, F1 help overlay open/close/focus
trap/key map/CLI/legend and status `F1 help` discoverability, expired
continuation, same-host/different-port pins, header classes, distinct Gemini
status 60 via `tests/fixtures/status60.gmi`, redirect cap/loop, rendering,
long-line wrapping, click/double-click links, keyboard selection-follow,
dynamic title, theme persistence, navigation, history, bookmark/save feedback,
status, body-to-EOF, and truncation. Request replay asserts exact `<url>\r\n`
bytes for initial fetch, link navigation, and redirect targets, asserts no
request before TOFU acceptance/refusal or expiry continuation, and keeps real
truncated-header responses surfacing `header-truncated`. No live network is used.

Hardware/Win98/OWC/MSVC and live capsules remain operator-only PENDING.
