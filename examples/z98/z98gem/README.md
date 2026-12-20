> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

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
truncated-header responses surfacing `header-truncated`. That replay tier uses
no live network.

`tests/tier_gem_live.sh` is the separate real-site verification tier (Task
A0b). It cross-builds `tests/gem_live.zig` (importing production
`transport.zig`/`render.zig`/`ui.zig` with the default live network/TLS/TOFU/
request/response hooks) and runs mandatory live navigation against
`gemini://geminiprotocol.net/` and `gemini://sdf.org/`. Each target runs in a
fresh temp dir with clean `known_hosts.ini`, drives the real TOFU new-cert
Accept path through the production modal Enter handler, sends the exact
`<url>\r\n` request through the production write pump, reads and renders the
real response, persists the pin, and follows one real discovered `gemini://`
link through production navigation. It asserts per target no `header-truncated`,
error `none`, valid 2x response, body bytes > 0, rendered lines/links > 0, pin
`pinned`/persisted, and link navigation success; logs are preserved under `OUT`
and no replay/synthetic substitution is allowed.

Initial live checks passed on 2026-12-18 (Linux-hosted Wine/Xvfb, seed v182):
`geminiprotocol.net` and `sdf.org` both returned `20 text/gemini` with
`error=none`, `pin=pinned`, `truncated=0`; both discovered link navigations
(`geminiprotocol.net/news/` and `sdf.org/bottles/`) also passed.

The A7 final regression re-ran `tier_gem_live.sh` on 2026-12-19 with the
committed seed v183 (P5M5 post-audit stdlib batch) compiler under
Linux-hosted Wine/Xvfb. Both targets passed the same real TOFU accept, request
send, response read/render, pin persistence, and discovered-link navigation
checks (`gemini://geminiprotocol.net/` -> `/news/`, `gemini://sdf.org/` ->
`/xiaotu/`), all `code=20`, `error=none`, `pin=pinned`, `truncated=0`.
Hardware/Win98/OWC/MSVC remain operator-only PENDING.
