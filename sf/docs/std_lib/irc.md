> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# IRC — `std_irc`

| | |
|---|---|
| **Modules** | `std_irc` |
| **Layers** | `L5` — pure IRC protocol codec |
| **Import (by path)** | `const std_irc = @import("std_irc");` |

## Module overview

`std_irc` is the pure IRC codec used by `z98irc`. It parses protocol lines into
fixed structs, casefolds nicknames/channels, accumulates CAP LS 302
capabilities, recognizes CTCP, converts mIRC formatting into styled runs, and
builds the SASL PLAIN payload. Everything is caller-buffered: there are no
sockets, no hidden heap allocation, and no app state.

Parsed message slices alias the caller's line. The tag block is returned raw
(without the leading `@`); `ircTagUnescape` applies the IRCv3 escape mapping
when a tag value is consumed. Output functions write into a caller slice and
return `null` when that slice is too small.

## Quick start

```zig
const std = @import("std");
const std_irc = @import("std_irc");

pub fn main() void {
    var msg: std_irc.IrcMessage = undefined;
    if (std_irc.ircParseLine(":srv PRIVMSG #chan :hello", &msg)) {
        // msg.prefix == "srv", msg.command == "PRIVMSG",
        // msg.params[0] == "#chan", msg.trailing == "hello"
        std.io.write(msg.trailing);
        std.io.write("\n");
    }
}
```

## API

### `IrcMessage`

**Purpose** — the parsed components of one IRC line.

**When to use** — as the output of `ircParseLine` and the input to
`ircCtcp`.

**Signature** — `pub const IrcMessage = struct { tags: []const u8, prefix: []const u8, command: []const u8, params: [15][]const u8, param_count: u8, trailing: []const u8 };`

**Parameters** (fields)
- `tags` — the raw tag block without the leading `@` (empty when absent).
- `prefix` — the source prefix without the leading `:` (empty when absent).
- `command` — the command token.
- `params` — up to 15 middle parameters.
- `param_count` — number of valid entries in `params`.
- `trailing` — the text after a `:` parameter marker (empty when absent).

**Returns** — a plain value; every slice aliases the input line.

**Errors** — none.

### `IrcIsupport`

**Purpose** — the parsed ISUPPORT values used by the client.

**Signature** — `pub const IrcIsupport = struct { prefix: []const u8, chantypes: []const u8, chanmodes: []const u8, casemapping: u8, nicklen: u32, channellen: u32, topiclen: u32, network: []const u8, targmax: []const u8, statusmsg: []const u8, monitor: u32 };`

**Parameters** (fields)
- `prefix` — the `PREFIX` value (for example `(ov)@+`).
- `chantypes` — the `CHANTYPES` value.
- `chanmodes` — the `CHANMODES` value.
- `casemapping` — one of the `casemap_*` constants.
- `nicklen`, `channellen`, `topiclen`, `monitor` — decimal limits (`0` when
  absent or malformed).
- `network` — the `NETWORK` value.
- `targmax` — the raw `TARGMAX` value.
- `statusmsg` — the `STATUSMSG` value.

### `ircParseLine`

**Purpose** — parses one IRC line into `IrcMessage`.

**Signature** — `pub fn ircParseLine(line: []const u8, out: *IrcMessage) bool`

**Parameters**
- `line` — the line, optionally ending in CRLF. An untagged line is capped at
  512 bytes; a line beginning with `@` is capped at 8192 bytes.
- `out` — receives the parsed fields; every slice aliases `line`.

**Returns** — `true` on success; `false` for an empty/command-less line, an
overlong line, or more than 15 middle parameters. `out` is reset before
parsing, so a rejected overlong continuation is never treated as a command.

**Errors** — none.

**Gotchas** — tags are returned raw. Use `ircTagUnescape` before interpreting
tag values. A failure leaves `out` with empty fields and `param_count == 0`.

### `ircTagUnescape`

**Purpose** — decodes the IRCv3 message-tag escapes.

**Signature** — `pub fn ircTagUnescape(src: []const u8, out: []u8) ?[]const u8`

**Parameters**
- `src` — a raw tag block (the `IrcMessage.tags` value).
- `out` — destination buffer; it must be at least `src.len` bytes.

**Returns** — the unescaped bytes in `out`, or `null` when `out` is too small.
`\:` becomes `;`, `\s` becomes a space, `\\` becomes `\`, and `\r`/`\n` become
CR/LF. Any other escaped byte loses the backslash; a trailing backslash is
dropped.

### `ircCasefold`

**Purpose** — casefolds a nickname or channel using the requested mapping.

**Signature** — `pub fn ircCasefold(mode: u8, src: []const u8, out: []u8) ?[]const u8`

**Parameters**
- `mode` — `casemap_ascii`, `casemap_rfc1459`, or
  `casemap_rfc1459_strict`.
- `src` — bytes to fold.
- `out` — destination buffer; it must be at least `src.len` bytes.

**Returns** — the folded slice in `out`, or `null` for an unknown mode or a
short buffer.

**Gotchas** — `rfc1459` also maps `[`→`{`, `]`→`}`, `\`→`|`, and `^`→`~`.
`rfc1459-strict` omits the `^`/`~` equivalence.

### `ircIsupport`

**Purpose** — parses a whitespace-separated ISUPPORT token list.

**Signature** — `pub fn ircIsupport(src: []const u8, out: *IrcIsupport) bool`

**Parameters**
- `src` — tokens such as
  `PREFIX=(ov)@+ CHANTYPES=# CHANMODES=beI,k,l,... CASEMAPPING=rfc1459`.
  Tokens are case-insensitive; tokens without `=` (including the trailing
  `:are supported` text) are ignored.
- `out` — receives the recognized values.

**Returns** — `true` when at least one of the 11 design tokens was recognized
(`PREFIX`, `CHANTYPES`, `CHANMODES`, `CASEMAPPING`, `NICKLEN`, `CHANNELLEN`,
`TOPICLEN`, `NETWORK`, `TARGMAX`, `STATUSMSG`, `MONITOR`), otherwise `false`.

**Gotchas** — fields are initialized first; absent numeric tokens are `0` and
absent string tokens are empty. `CASEMAPPING` defaults to `rfc1459` before the
tokens are applied.

### `ircCapAccumulate`

**Purpose** — accumulates the capability list across CAP LS 302 lines.

**Signature** — `pub fn ircCapAccumulate(prev: []const u8, line: []const u8, out: []u8) ?[]const u8`

**Parameters**
- `prev` — the previous accumulation (`""` for the first line).
- `line` — a full `CAP <target> LS [*] :caps` line.
- `out` — destination buffer.

**Returns** — `prev` followed by one space and the new capability list, or
`null` when the line is not `CAP ... LS` or `out` is too small.

**Gotchas** — the `*` multiline marker and protocol wrapper are not included.
The caller decides when the list is complete (the final line has no `*`).

### `ircCtcp`

**Purpose** — extracts a supported CTCP body from `PRIVMSG`/`NOTICE`.

**Signature** — `pub fn ircCtcp(msg: *const IrcMessage, out: []u8) ?[]const u8`

**Parameters**
- `msg` — a parsed message.
- `out` — destination buffer.

**Returns** — the inner payload without the SOH delimiters for ACTION, VERSION,
or PING; `null` for DCC, any other CTCP command, a non-CTCP message, or a
short buffer. An ACTION result still contains the literal `ACTION ` prefix.

**Gotchas** — DCC is always ignored; `z98irc` never offers file transfer.

### `ircMircRuns`

**Purpose** — converts mIRC colour/bold/italic/underline/reset codes into
merged style runs.

**Signature** — `pub fn ircMircRuns(text: []const u8, out: []u8) usize`

**Parameters**
- `text` — raw message text, possibly containing mIRC control codes.
- `out` — run-record buffer.

**Returns** — the number of complete run records written. A record is:

```text
style: u8, fg: u8, bg: u8, len_lo: u8, len_hi: u8, text: [len]u8
```

`len` is little-endian. Style bits are `mirc_bold`, `mirc_italic`,
`mirc_underline`, and `mirc_color`; `fg`/`bg` are mIRC colour numbers with
`0xFF` meaning unset. Adjacent text with the same style is merged into one run.
Formatting codes are removed from the text. If the next record does not fit,
the function returns the number of complete records already emitted.

**Gotchas** — `0x03` sets colour (bare `0x03` clears colour), `0x02`/`0x1D`/
`0x1F` toggle bold/italic/underline, and `0x0F` resets all style. The app maps
colour numbers to its palette.

### `ircSaslPlain`

**Purpose** — builds the SASL PLAIN payload for AUTHENTICATE.

**Signature** — `pub fn ircSaslPlain(user: []const u8, pass: []const u8, out: []u8) ?[]const u8`

**Parameters**
- `user` — the authentication identity (also used as the account name).
- `pass` — the password.
- `out` — destination buffer for the base64 text.

**Returns** — the base64 encoding of `\0user\0pass` (empty authorization
identity), or `null` when the combined credentials exceed 8190 bytes or `out`
is too small.

**Gotchas** — the encoding reuses the existing `std_base64` encoder; `std_irc`
does not contain a second base64 implementation. Credentials are never logged
by this module.
