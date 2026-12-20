> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# Gemini — `std_gemini`

| | |
|---|---|
| **Modules** | `std_gemini` |
| **Layers** | `L5` — pure Gemini response/text codec (no TLS, no sockets) |
| **Import (by path)** | `const std_gemini = @import("std_gemini");` |

## Module overview

`std_gemini` is the pure codec half of a Gemini (`gemini://`) client. It parses
the response header, turns a `text/gemini` body into typed lines, and resolves
link/redirect URIs. Everything it produces is written into caller-provided
buffers; it allocates nothing, opens no sockets, and keeps no state. A client
supplies the TLS transport, reads the body to EOF/close, and owns the redirect
policy (the 5-hop cap and visited-set loop detection).

The response model is: a header line is `2 status digits`, one space, a meta
string of at most 1024 bytes, and CRLF. The body is every byte after that CRLF;
truncation is visible to the caller because the codec never invents bytes.
Status classes are `1x` (input), `2x` (success), `3x` (redirect), `4x`
(temporary failure), `5x` (permanent failure), and `6x` (client certificate);
the codec rejects any other class.

URI resolution follows the RFC 3986 relative-reference rules for hierarchical
URIs: dot segments are normalized and the path/query are percent-encoded,
preserving existing valid `%XX` escapes. Hosts are ASCII; a raw non-ASCII (IDN)
host is rejected in v1. The codec resolves a redirect target but does not
follow it.

Every returned slice aliases the supplied output buffer (or the input body for
line text/link), so keep that buffer alive while the value is used.

## Quick start

```zig
const std = @import("std");
const std_gemini = @import("std_gemini");

var meta_buf: [1024]u8 = undefined;
var line_buf: [64]std_gemini.GeminiLine = undefined;
var uri_buf: [1024]u8 = undefined;

pub fn main() !void {
    const response: []const u8 = "20 text/gemini\r\n# Hi\n=> /next next page\n";
    var consumed: usize = 0;
    const status = std_gemini.geminiHeader(response, meta_buf[0..], &consumed) orelse
        return;
    _ = status;                                           // 20
    const meta = meta_buf[0 .. consumed - 5];             // "text/gemini"
    _ = meta;
    const body = response[consumed..];

    const n = std_gemini.geminiLines(body, line_buf[0..]) orelse return;
    _ = n;
    const next = std_gemini.geminiResolveUri("gemini://example.test/", "/next", uri_buf[0..]) orelse
        return;
    std.io.write(next);
    std.io.write("\n");
}
```

## API

### `GeminiLineKind`

**Purpose** — the six `text/gemini` line kinds.

**Signature** — `pub const GeminiLineKind = enum(u8) { link, preformat, heading, list, quote, text };`

**Gotchas** — `preformat` lines are the content between ```` ``` ```` toggle
lines; the toggle lines themselves are not emitted.

### `GeminiLine`

**Purpose** — one typed Gemini body line.

**Signature** — `pub const GeminiLine = struct { kind: GeminiLineKind, text: []const u8, link: []const u8 };`

**Parameters** (fields)
- `kind` — the line type.
- `text` — display text. For `link` it is the label (may be empty); for
  `heading`, `list`, and `quote` it is the marker-stripped content; for `text`
  and `preformat` it is the whole line.
- `link` — the link URI for `link` lines; empty for every other kind.

**Returns** — a plain value whose slices alias the `src` body passed to
`geminiLines`.

**Gotchas** — keep the body alive while any line is used. Link URIs are
returned verbatim; pass them to `geminiResolveUri` before navigating.

### `geminiHeader`

**Purpose** — parses a Gemini response header.

**When to use** — as the first step after the transport has delivered at least
the header bytes. It does not read from a socket.

**Signature** — `pub fn geminiHeader(src: []const u8, meta: []u8, consumed: *usize) ?u16`

**Parameters**
- `src` — bytes beginning with the response header. It may include body bytes.
- `meta` — destination for the meta string (capacity at least the meta length).
- `consumed` — receives the offset of the first body byte on success.

**Returns** — the status (`10..69`) on success, or `null` on a malformed,
truncated, oversize, or out-of-class header. The meta length is
`consumed - 5`, so the caller can form `meta[0 .. consumed - 5]`.

**Errors** — none; failures are `null`.

**Gotchas** — a header is exactly `2 digits + ' ' + meta + CRLF`. LF-only
termination is rejected. A meta longer than 1024 bytes is rejected. On failure
`consumed` is left at `0`. The body is `src[consumed..]`; the codec does not
detect transport truncation.

### `geminiLines`

**Purpose** — splits a `text/gemini` body into typed lines.

**When to use** — to render or index a successfully fetched `text/gemini`
body. Use `geminiHeader` first to skip the response header.

**Signature** — `pub fn geminiLines(src: []const u8, out: []GeminiLine) ?usize`

**Parameters**
- `src` — the body bytes (after the header CRLF).
- `out` — caller-owned line array.

**Returns** — the number of lines written, or `null` when `out` cannot hold the
result.

**Errors** — none; an insufficient output array is `null`.

**Gotchas** — lines are separated by LF and an optional trailing CR is stripped.
A trailing newline terminates the last line rather than producing an extra
empty line. A final unterminated line is returned. Blank lines are `text` (or
`preformat` inside a block). Link lines start with `=>`; the URI is the first
whitespace-delimited token and the rest is the label. Heading lines start with
`#`, list lines with `* `, and quote lines with `>`. A line starting with three
backticks toggles preformat mode and is not emitted. On `null`, `out` may have
been partially filled; ignore it.

### `geminiResolveUri`

**Purpose** — resolves a link/redirect reference against an absolute base URI.

**When to use** — before navigating to a link from `GeminiLine.link` or a `3x`
redirect target. Nearest alternative: `geminiRedirect` when the target already
came from a status header.

**Signature** — `pub fn geminiResolveUri(base: []const u8, ref: []const u8, out: []u8) ?[]const u8`

**Parameters**
- `base` — an absolute hierarchical URI (`scheme://authority...`).
- `ref` — an absolute URI, a `//authority...` reference, an absolute path, a
  query-only reference, a fragment, or a relative path. Fragments are dropped.
- `out` — destination for the resolved URI.

**Returns** — the resolved URI in `out`, or `null` for an invalid/empty base, a
non-hierarchical absolute reference, a raw non-ASCII (IDN) host, or too-small
`out`.

**Errors** — none; failures are `null`.

**Gotchas** — the returned slice aliases `out`. Dot segments (`.`/`..`) are
normalized (never above the root), the path/query are percent-encoded with
uppercase hex, and existing valid `%XX` escapes are preserved. Only the host is
checked for IDN; non-ASCII path bytes are percent-encoded. The scheme is
inherited for relative references and kept verbatim for absolute ones.

### `geminiRedirect`

**Purpose** — resolves the target of a `3x` Gemini redirect.

**When to use** — when `geminiHeader` returned a `30..39` status. The client
still enforces the 5-hop cap and visited-set loop detection.

**Signature** — `pub fn geminiRedirect(status: u16, meta: []const u8, current: []const u8, next: []u8) ?[]const u8`

**Parameters**
- `status` — the response status; only `30..39` is a redirect.
- `meta` — the header meta, i.e. the redirect target URI.
- `current` — the URI that produced the response.
- `next` — destination for the resolved target URI.

**Returns** — the resolved target in `next`, or `null` for a non-`3x` status,
an empty meta, an invalid/IDN target, or too-small `next`.

**Errors** — none; failures are `null`.

**Gotchas** — this is exactly `geminiResolveUri(current, meta, next)` guarded by
the `3x` class and a non-empty meta. It does not follow, count, or de-duplicate
redirects; that is app policy.

## See also

- [`tls.md`](tls.md) — the TLS layer a Gemini client uses for the transport.
- [`net.md`](net.md) — the socket layer below that transport.
- [`STD_README.MD`](../../../STD_README.MD) — the curated std-lib index.
