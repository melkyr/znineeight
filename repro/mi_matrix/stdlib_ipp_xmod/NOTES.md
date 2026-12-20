> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_ipp_xmod

Task 11 fixture for the pure `std_ipp` codec (P5-M4D design §6.8).

## Contract

Drives the IPP 1.1 codec with caller-provided buffers only (no sockets, no app
state). GREEN contract: deterministic byte-exact stdout `ipp codec ok\n` with
exit code 0. Any mismatch increments `g_fail` and calls `@panic`.

## Covered

- Minimal `Get-Printer-Attributes` request: exact header bytes (version 1.1,
  operation, request-id), operation group delimiter, both operation attributes
  (`attributes-charset` then `attributes-natural-language`), attribute order,
  end-of-attributes delimiter, and the exact 72-byte length.
- Decode of that request: full-buffer consumption, version/operation/status and
  request-id passthrough, attribute slices and tags.
- Response header passthrough: a patched status `0x0400` and request-id
  `0x01020304` decode unchanged.
- Request-id zero reject: `ippEncode` returns `null` for `request_id == 0`.
- Round-trip with every listed value tag: integer (`0x21`), boolean (`0x22`),
  enum (`0x23`), octetString (`0x30`), rangeOfInteger (`0x33`),
  textWithoutLanguage (`0x41`), nameWithoutLanguage (`0x42`), keyword (`0x44`),
  uri (`0x45`), charset (`0x47`), naturalLanguage (`0x48`), mimeMediaType
  (`0x49`).
- Multiple groups and group delimiters: operation, job, printer, revisited job,
  and unsupported; each decoded attribute carries its group delimiter tag.
- `1setOf` repeated attributes with zero-length names (two empty-name keyword
  values in the printer group, in order).
- An unknown value tag (`0x7F`) with a 4096-byte value: decode surfaces a
  zero-copy slice; the length and boundary bytes are checked.
- Every shorter prefix of the encoded request is rejected as truncated; a
  trailing byte (including a second end-of-attributes tag) is rejected.
- Every listed operation: Get-Printer-Attributes (`0x000B`), Validate-Job
  (`0x0004`), Print-Job (`0x0002`), Create-Job (`0x0005`), Send-Document
  (`0x0006`), Get-Job-Attributes (`0x0009`), Get-Jobs (`0x000A`), Cancel-Job
  (`0x0008`), CUPS-Get-Printers (`0x4002`). Each operation is encoded with a
  nonzero request-id, its two header bytes are checked, and decode passes the
  operation field through as `status`.
- Output 256/8192-byte buffers are caller-owned; the codec does not allocate.

## Semantics pinned

- Encoding always writes IPP version 1.1 (`major = 1`, `minor = 1`). The
  operation-id occupies the header field that a response uses for status.
- Integers are big-endian; multi-byte header and length fields are big-endian.
- Each `Attr.group` is emitted as a group delimiter only when it changes; the
  encoder accepts operation (`0x01`), job (`0x02`), printer (`0x04`), and
  unsupported (`0x05`) groups. `0x03` is reserved for end-of-attributes.
- Names and values are limited to 65535 bytes (the IPP 16-bit length field).
- `ippEncode` returns the bytes written or `null` for a zero request-id, an
  invalid group, an over-long name/value, or a short output buffer.
- `ippDecode` requires a complete response: at least the 8-byte header, a group
  delimiter before the first attribute, an end-of-attributes tag, and no
  trailing bytes. It returns the consumed byte count (equal to `src.len`) and
  sets `resp.attrs` to the used prefix of the caller's `attrs` array. Names and
  values alias `src`; nothing is allocated. Nonzero value tags, including
  unknown ones, are surfaced as zero-copy slices.
- A response request-id is only passed through by the decoder; the nonzero
  requirement applies to the caller-supplied encoder request-id.
