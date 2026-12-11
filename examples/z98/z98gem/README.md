# z98gem — native Gemini browser (P5-M4D)

`z98gem` is a cell-native Gemini client built on `std_ui`/`std_gfx` with a
TLS-only transport (`std_tls` / `std_tls_io`), TOFU certificate pinning, and the
frozen stdlib Gemini codec. It is not an HTTP client.

## Usage

```text
z98gem [--test-events <path>] <gemini-url>
```

Normal use opens the window, fetches the URL, and drives the address bar,
document pane, and status bar. `--test-events` is test-only: it replays fixed
`UiEvent` records (`kind target ch code mods x y button clicks wheel cmd
now_ms cols rows`) from a file and is not part of normal CLI.

## Features

- address bar, document pane, status bar;
- Gemini over TLS with TOFU first-contact and mismatch modals;
- pin state `new` / `pinned` / `CHANGED`; mismatch is a hard block;
- expired certificate warns and requires explicit continuation;
- text/gemini headings, lists, quotes, preformatted blocks, and links;
- link navigation (`Enter`), `Ctrl+1..9`, back/forward (`Alt+Left/Right`);
- bookmark current page (`Ctrl+D`), save body to `saved.gmi` (`Ctrl+S`);
- status fields: MIME, body bytes, pin state, link count;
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

`tests/tier_gem.sh` records the TLS server flight from the app's deterministic
test ClientHello, cross-builds a no-CRT PE32 with
`scripts/win32_cross/cross_nocrt.sh`, and replays fixed events under Wine/Xvfb
with a sibling `response.gmi` script. It covers TOFU unknown/match/mismatch/
CHANGED, persistence, expired continuation, same-host/different-port pins,
header classes, redirect cap/loop, rendering, navigation, history, bookmark,
save, status, body-to-EOF, and truncation. No live network is used.

Hardware/Win98/OWC/MSVC and live capsules remain operator-only PENDING.
