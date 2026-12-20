> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# IPP — `std_ipp`

| | |
|---|---|
| **Modules** | `std_ipp` |
| **Layers** | `L5` — pure IPP 1.1 protocol codec |
| **Import (by path)** | `const std_ipp = @import("std_ipp");` |

## Module overview

`std_ipp` encodes IPP 1.1 requests and decodes IPP responses used by `z98print`.
It is a pure codec: every buffer is caller-provided, nothing is allocated, and
there are no sockets or app-state dependencies. Decoded names and values are
slices that alias the response buffer, so they remain valid as long as that
buffer does.

The wire format is big-endian. An 8-byte header carries the version (the
encoder always writes 1.1), the operation-id in a request or the status-code in
a response, and the request-id. Attribute groups follow, each introduced by a
group delimiter tag (`operation` = `0x01`, `job` = `0x02`, `printer` = `0x04`,
`unsupported` = `0x05`), with attributes stored as
`value-tag, name-length, name, value-length, value`. `1setOf` repeats an
attribute with a zero-length name. The response ends with the
end-of-attributes delimiter (`0x03`); `ippDecode` rejects trailing bytes.

The caller owns protocol policy that the design assigns to the app layer:
`ippEncode` requires a nonzero request-id (the app increments it per
connection), and the operation group must put `attributes-charset` and
`attributes-natural-language` first. The codec preserves attribute order
verbatim.

## Quick start

Encode a `Get-Printer-Attributes` request and decode it back.

```zig
const std = @import("std");
const std_ipp = @import("std_ipp");

pub fn main() void {
    const attrs = [_]std_ipp.Attr{
        .{
            .group = std_ipp.group_operation,
            .name = "attributes-charset",
            .value_tag = std_ipp.tag_charset,
            .value = "utf-8",
        },
        .{
            .group = std_ipp.group_operation,
            .name = "attributes-natural-language",
            .value_tag = std_ipp.tag_natural_language,
            .value = "en",
        },
    };

    var wire: [256]u8 = undefined;
    const n = std_ipp.ippEncode(
        wire[0..],
        std_ipp.op_get_printer_attributes,
        1,
        attrs[0..],
    ) orelse @panic("encode");

    var parsed: [16]std_ipp.Attr = undefined;
    var resp: std_ipp.IppResponse = undefined;
    const used = std_ipp.ippDecode(wire[0..n], &resp, parsed[0..]) orelse
        @panic("decode");

    // used == n; resp.status == std_ipp.op_get_printer_attributes
    // (a request's operation-id is the response's status field);
    // resp.attrs[0].name == "attributes-charset".
    std.io.writeByte('\n');
}
```

## API

### Constants

Group delimiter tags: `group_operation` (`0x01`), `group_job` (`0x02`),
`group_end` (`0x03`), `group_printer` (`0x04`), `group_unsupported` (`0x05`).

Value tags: `tag_integer` (`0x21`), `tag_boolean` (`0x22`), `tag_enum`
(`0x23`), `tag_octet_string` (`0x30`), `tag_range_of_integer` (`0x33`),
`tag_text_without_language` (`0x41`), `tag_name_without_language` (`0x42`),
`tag_keyword` (`0x44`), `tag_uri` (`0x45`), `tag_charset` (`0x47`),
`tag_natural_language` (`0x48`), `tag_mime_media_type` (`0x49`).

Operations: `op_print_job` (`0x0002`), `op_validate_job` (`0x0004`),
`op_create_job` (`0x0005`), `op_send_document` (`0x0006`),
`op_cancel_job` (`0x0008`), `op_get_job_attributes` (`0x0009`),
`op_get_jobs` (`0x000A`), `op_get_printer_attributes` (`0x000B`),
`op_cups_get_printers` (`0x4002`).

The encoder writes `version_major` (`1`) and `version_minor` (`1`).

### `Attr`

**Purpose** — one IPP attribute in caller storage.

**Signature** — `pub const Attr = struct { group: u8, name: []const u8, value_tag: u8, value: []const u8 };`

**Parameters** (fields)
- `group` — the delimiter tag of the group this attribute belongs to
  (`group_operation`, `group_job`, `group_printer`, or `group_unsupported`).
- `name` — the attribute name; a zero-length name is valid for the second and
  later members of a `1setOf`.
- `value_tag` — the IPP value tag (for example `tag_integer`).
- `value` — the raw value bytes; multi-byte integers are big-endian and their
  width is implied by `value_tag`.

**Returns** — a plain value. On decode, `name` and `value` alias the source
buffer; on encode they are copied into the output.

**Errors** — none.

### `IppResponse`

**Purpose** — the decoded response header and attribute list.

**Signature** — `pub const IppResponse = struct { major: u8, minor: u8, status: u16, request_id: u32, attrs: []Attr };`

**Parameters** (fields)
- `major`, `minor` — the protocol version bytes as received.
- `status` — the 16-bit status-code field (or the operation-id when a request
  is decoded).
- `request_id` — the 32-bit request-id.
- `attrs` — the used prefix of the caller's `Attr` array.

**Returns** — a plain value; `attrs` points into the caller's array and its
attribute names/values point into the source buffer.

**Errors** — none.

### `ippEncode`

**Purpose** — writes an IPP 1.1 request.

**When to use** — to build a request for a printer or CUPS endpoint. The caller
owns the connection and the monotonically increasing request-id.

**Signature** — `pub fn ippEncode(out: []u8, operation: u16, request_id: u32, attrs: []const Attr) ?usize`

**Parameters**
- `out` — destination buffer; it must hold the entire request.
- `operation` — the operation-id, for example `op_print_job`.
- `request_id` — must be nonzero; the app increments it per connection.
- `attrs` — attributes in wire order. Put `attributes-charset` and
  `attributes-natural-language` first in the operation group. A group delimiter
  is emitted only when `Attr.group` changes.

**Returns** — the number of bytes written, or `null` for a zero request-id, an
attribute list whose first two entries are not exactly
`attributes-charset` then `attributes-natural-language` in the same group, a
group other than operation/job/printer/unsupported, a name or value longer than
65535 bytes, or an output buffer that is too small.

**Errors** — none; failure is `null`.

**Gotchas** — the encoder always writes version 1.1 and preserves attribute
order. The second header field holds the operation-id (the matching response
read by `ippDecode` reports it as `status`).

### `ippDecode`

**Purpose** — parses one complete IPP response.

**When to use** — after the app has read a full response body into a buffer.
The app still owns framing and the socket.

**Signature** — `pub fn ippDecode(src: []const u8, resp: *IppResponse, attrs: []Attr) ?usize`

**Parameters**
- `src` — the complete response bytes.
- `resp` — receives the header and the used `attrs` slice.
- `attrs` — caller storage for decoded attributes.

**Returns** — the consumed byte count (equal to `src.len`), or `null` when the
buffer is truncated, an attribute appears before a group delimiter, a name or
value runs past the buffer, there are more attributes than `attrs` can hold, the
end-of-attributes tag is missing, or trailing bytes follow it.

**Errors** — none; failure is `null`.

**Gotchas** — every attribute is surfaced, including unknown value tags, as a
zero-copy slice; there is no allocation and a large value is never copied. The
decoder passes the response request-id through unchanged (the nonzero rule
applies to the caller-supplied encoder id). The whole buffer must be consumed;
the app must not hand this function a buffer with bytes from the next message.
