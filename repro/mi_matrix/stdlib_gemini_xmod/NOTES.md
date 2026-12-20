> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_gemini_xmod

Task 9 fixture for the pure `std_gemini` codec (P5-M4D design §6.6).

## Contract

Drives the codec with caller-provided buffers only (no TLS, no sockets, no app
state). GREEN contract: deterministic byte-exact stdout `gemini codec ok\n`
with exit code 0. Any mismatch increments `g_fail` and calls `@panic`.

## Covered

- `geminiHeader`: status classes `1x`/`2x`/`3x`/`4x`/`5x`/`6x`; an empty meta;
  meta length derived as `consumed - 5`; the body pointer (`src[consumed..]`);
  a 1024-byte meta accepted and 1025 rejected; rejects for `7x`/`0x` status,
  non-digit status, LF-only termination, and a truncated header.
- `geminiRedirect`: `3x` relative/root/query/dot-dot/absolute/protocol-relative
  target resolution; `null` for a non-3x status, an empty meta, an IDN host,
  and an output buffer that is too small.
- `geminiResolveUri`: relative, `.`/`..`, root, query-only, empty, fragment,
  absolute, protocol-relative, above-root, and empty-base-path resolution;
  space/UTF-8 percent-encoding; existing `%XX` escapes preserved; IDN base and
  IDN reference rejected; empty base rejected; output-full returns `null`.
- `geminiLines`: all six kinds (`heading`, `list`, `quote`, `text`, `link`,
  `preformat`); link URI and label extraction; the preformat toggle and an
  unclosed final preformat; CRLF and blank-line handling; an unterminated final
  line; a stable cached second render; output-full returns `null`.

## Semantics pinned

- Header layout is 2 status digits + one space + meta + CRLF; `consumed` is the
  first body byte.
- URI output is `scheme://authority` + a dot-segment-normalized, percent-encoded
  path + an encoded query. Existing valid `%XX` escapes are preserved. Hosts
  containing raw non-ASCII bytes are rejected (IDN is deferred to v1).
- Link lines carry the URI in `link` and the display label in `text`; heading,
  list, and quote lines carry the marker-stripped content in `text`; text lines
  carry the whole line; preformat lines are emitted verbatim.
- The fixture controls redirects; `geminiRedirect` only resolves a `3x` target.
  The app owns the 5-hop cap and visited-set loop detection.
