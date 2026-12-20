> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_irc_xmod

Task 10 fixture for the pure `std_irc` codec (P5-M4D design §6.7).

## Contract

Drives the codec with caller-provided buffers only (no sockets, no app state).
GREEN contract: deterministic byte-exact stdout `irc codec ok\n` with exit code
0. Any mismatch increments `g_fail` and calls `@panic`.

## Covered

- `ircParseLine`: tags (raw tag block), `ircTagUnescape` (`\:` `\s` `\\`),
  prefix, command, one parameter, 15 parameters, empty trailing, no-prefix
  line, empty/tag-only rejects.
- Line caps: an untagged 512-byte line is accepted and 513 is rejected; a
  tagged 8192-byte line is accepted and 8193 is rejected; an overlong
  continuation-looking line is rejected instead of being parsed as a command.
- `ircCasefold`: `ascii`, `rfc1459`, `rfc1459-strict`; output-full and invalid
  mode return `null`.
- `ircIsupport`: all 11 tokens (`PREFIX`, `CHANTYPES`, `CHANMODES`,
  `CASEMAPPING`, `NICKLEN`, `CHANNELLEN`, `TOPICLEN`, `NETWORK`, `TARGMAX`,
  `STATUSMSG`, `MONITOR`), lowercase keys, and an unknown-only reject.
- `ircCtcp`: ACTION, VERSION, PING; DCC, plain text, other CTCP, and
  output-full return `null`.
- `ircMircRuns`: bold/italic/underline/color/reset style changes and RLE
  merging; foreground/background colour; output-full and empty input.
- `ircCapAccumulate`: CAP LS 302 `*` multiline accumulation across three lines,
  non-CAP ignore, and output-full.
- `ircSaslPlain`: the base64 vector for `\0user\0pass`
  (`AHVzZXIAcGFzcw==`) and output-full.

## Semantics pinned

- `tags` is the raw tag block without the leading `@`; escapes are preserved
  and `ircTagUnescape` performs the IRCv3 mapping.
- Untagged lines cap at 512 bytes; lines with a leading tag block cap at 8192.
- `ircCasefold` mode constants are `casemap_ascii`,
  `casemap_rfc1459`, and `casemap_rfc1459_strict`.
- `ircCtcp` returns the inner CTCP body without the SOH delimiters for
  ACTION/VERSION/PING only; DCC and every other CTCP return `null`.
- `ircMircRuns` emits run records of `style, fg, bg, len_lo, len_hi, text`.
  Style bits are `mirc_bold`, `mirc_italic`, `mirc_underline`, `mirc_color`;
  an unset colour is `0xFF`. It returns the number of complete runs emitted.
- `ircCapAccumulate` accepts a CAP LS line, ignores the protocol wrapper and
  the `*` marker, and appends the capability list to `prev` with one space.
- `ircSaslPlain` builds `\0user\0pass` and base64-encodes it through the
  existing `std_base64` encoder.
