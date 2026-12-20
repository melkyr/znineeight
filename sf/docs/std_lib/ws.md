> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# WebSocket — `std_ws`

| | |
|---|---|
| **Modules** | `std_ws` |
| **Layers** | `L5` — pure RFC 6455 client-side WebSocket protocol |
| **Import (by path)** | `const std_ws = @import("std_ws");` |

## Module overview

`std_ws` is a pure, replayable RFC 6455 client-side protocol library. It
consumes `std_base64`, `std_crypto` SHA-1, `std_utf8`, and `std_arena`; it has
no sockets, no TLS, no file I/O, and no internal allocation in the streaming
parser. HTTP 101 response-head parsing and header split/carry live in
`std_http` (`HeadParser`/`headParserFeed`); `std_ws` supplies the handshake
value helpers (`acceptValue`, `verifyAccept`, `checkAccept`, `buildRequest`),
the streaming frame parser/encoder, and control/close helpers.

SHA-1 is used **only** for the RFC 6455 §4.1 `Sec-WebSocket-Accept` handshake
value via `std_crypto` (`sha1Init`/`sha1Update`/`sha1Final`). There is no
`std_sha1` module and no SHA-1 in `std_tls*`; the binding gate
`scripts/stdlib/check_ws_sha1_scope.sh` (with fixture self-test) enforces this
scope. The module header carries the warning: `// SHA-1: WebSocket handshake
only (RFC 6455 §4.1). Never use in TLS or signatures.`

Supported: client/server frame parsing for replay and transport loops, client
masked frame encoding, fragmentation, interleaved control frames, incremental
UTF-8 validation across chunk/fragment boundaries, ping/pong and close
helpers, close-code validation, and the 1 MiB aggregate message cap. Not
supported: `permessage-deflate`/extensions (all RSV bits are rejected),
server apps, MQTT-over-WS.

## Quick start

```zig
const std = @import("std");
const std_http = @import("std_http");
const std_ws = @import("std_ws");

fn onPayload(ctx: *void, data: []const u8, final: bool) std_ws.WsError!void {
    _ = ctx;
    _ = data; // valid only during this callback unless copied
    _ = final; // true on the last payload chunk of the message's FIN frame
}

fn onControl(ctx: *void, opcode: u8, data: []const u8) std_ws.WsError!void {
    _ = ctx;
    _ = opcode;
    _ = data; // complete control payload, valid only during this callback
}

fn onEnd(ctx: *void, opcode: u8) std_ws.WsError!void {
    _ = ctx;
    _ = opcode;
}

pub fn main() !void {
    // Handshake response head: feed raw bytes into std_http.HeadParser.
    // Caller verifies status == 101 and headers, then:
    const ok = std_ws.verifyAccept("dGhlIHNhbXBsZSBub25jZQ==",
        "s3pPLMBiTxaQ9kYGzzhZRbK+xOo=");
    _ = ok;

    var p = std_ws.parseInit(true); // client endpoint: server frames unmasked
    var sink = std_ws.FrameSink{
        .ctx = undefined,
        .payload_fn = onPayload,
        .control_fn = onControl,
        .end_frame_fn = onEnd,
    };
    // feed(&p, incoming_bytes, &sink) ...
}
```

## API

### `WsError`

**Signature** — `pub const WsError = error{ OutOfMemory, Malformed, ProtocolError, BadAccept, Utf8Error, TooLarge, OutputTooSmall, Closed };`

**Semantics** — `ProtocolError` maps to close code 1002 (RFC protocol
violations: RSV bits, invalid opcode, non-minimal/overflow lengths, mask rule,
control >125/fragmented, close length 1/invalid close code, bad continuation
order, >1024 fragments); `Utf8Error` maps to 1007; `TooLarge` maps to 1009;
`BadAccept` is returned by `checkAccept` (and kept in the set for handshake
flows); `OutputTooSmall` is returned by encoders/helpers when the output buffer
is too short; `Closed` is returned by `feed` after a valid close frame.
`errorCloseCode(e)` returns the matching close code (`1002`/`1007`/`1009`,
default `1002`).

### `acceptValue` / `verifyAccept` / `checkAccept`

**Signatures**
- `pub fn acceptValue(arena: *std_arena.Arena, key_b64: []const u8) WsError![]u8`
- `pub fn verifyAccept(key_b64: []const u8, accept: []const u8) bool`
- `pub fn checkAccept(key_b64: []const u8, accept: []const u8) WsError!void`

**Semantics** — `acceptValue` computes
`base64(SHA1(key_b64 ++ "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"))` using
`std_crypto` SHA-1 and `std_base64.encode` (arena-owned 28-byte output).
`verifyAccept` recomputes it in fixed stack storage and compares
constant-time-ish (full-length XOR/OR); wrong/empty/truncated values return
false. `checkAccept` returns `error.BadAccept` when `verifyAccept` is false.
The RFC 6455 §4.1 example (`dGhlIHNhbXBsZSBub25jZQ==` ->
`s3pPLMBiTxaQ9kYGzzhZRbK+xOo=`) is pinned by fixtures.

### `buildRequest`

**Signature** — `pub fn buildRequest(key_out: []u8, headers_out: []u8) WsError!usize`

**Semantics** — Deterministic request-header builder. Caller supplies 16 bytes
of key entropy in `key_out[0..16]`; `buildRequest` overwrites `key_out[0..24]`
with the base64 `Sec-WebSocket-Key` and writes this header block into
`headers_out` (trailing CRLFCRLF included):

```
Upgrade: websocket\r\n
Connection: Upgrade\r\n
Sec-WebSocket-Key: <24-char key>\r\n
Sec-WebSocket-Version: 13\r\n
\r\n
```

Returns bytes written. `key_out.len < 24` or a short `headers_out` returns
`error.OutputTooSmall` with no partial output and `key_out` left unchanged;
`key_out` encodes 16 bytes to 24 base64 characters.

### Handshake HTTP 101 parsing (in `std_http`)

`std_http.HeadParser` / `headParserFeed(p, arena, chunk, out, consumed)`
owns HTTP response-head split/carry: it accepts arbitrary chunks, retains a
bounded 8 KiB head buffer, detects the first `\r\n\r\n` terminator, parses the
head into an arena-owned `std_http.Response` (status, headers, empty body),
returns `.done`/`.need_more`, and reports in `consumed` how many bytes of the
current chunk belonged to the head so trailing bytes (first WS frame) remain
with the caller. Errors are sticky-terminal. Callers validate `status == 101`
and the `Upgrade`/`Connection`/`Sec-WebSocket-Accept` headers (using
`verifyAccept`).

### `FrameHeader`

**Signature** — `pub const FrameHeader = struct { fin: bool, rsv: u8, opcode: u8, masked: bool, payload_len: u64 };`

**Semantics** — Protocol frame metadata shape (the streaming parser keeps the
active frame fields in `WsParser`; `FrameHeader` is the public value shape).

### `FrameSink`

**Signature**
```zig
pub const FrameSink = struct {
    ctx: *void,
    payload_fn: fn (*void, data: []const u8, final: bool) WsError!void,
    control_fn: fn (*void, opcode: u8, data: []const u8) WsError!void,
    end_frame_fn: fn (*void, opcode: u8) WsError!void,
};
```

**Semantics** — Synchronous callbacks during `feed` (no `?fn`).
`payload_fn` receives data payload chunks (text/binary/continuation) with
`final == true` only on the last chunk of the final (FIN) frame of a message;
a zero-length data frame emits one `payload_fn(ctx, "", frame.fin)` call.
`control_fn` receives the complete payload (≤125 bytes) of a control frame
(close/ping/pong) once; it is not followed by `end_frame_fn`. `end_frame_fn`
runs when each data frame completes with that frame's opcode (`1`, `2`, or
`0`). Slices are valid only during the callback (GC3): unmasked payloads alias
the caller chunk; masked payloads and control payloads alias parser-owned
buffers. Callback errors are name-subsets of `WsError`, propagate from
`feed`, and become sticky-terminal.

### `pongFrame` / `closeFrame`

**Signatures**
- `pub fn pongFrame(payload: []const u8, out: []u8) WsError!usize`
- `pub fn closeFrame(code: u16, reason: []const u8, out: []u8) WsError!usize`

**Semantics** — Build complete **unmasked** control frames (server-style /
replay helper; return bytes written). `pongFrame` requires payload ≤125
(`ProtocolError` otherwise) and writes FIN+opcode `0xA`. `closeFrame`
validates the close code (`validCloseCode`), validates `reason` as UTF-8
(`Utf8Error`), truncates the reason to at most 123 bytes on a UTF-8 codepoint
boundary, and writes FIN+opcode `0x8` plus big-endian code and reason
(`OutputTooSmall` if `out` is short). A client sending ping replies/close over
the wire uses `encodeClientFrame` with opcode `0xA`/`0x8` and a fresh caller
mask (client frames MUST be masked). `validCloseCode` accepts exactly
`1000, 1001, 1002, 1003, 1007, 1008, 1009, 1010, 1011, 3000..=4999`;
everything else (including 1004/1005/1006/1012/1015/0..999/5000+) is rejected.

### `encodeClientFrame` / `maskPayload`

**Signatures**
- `pub fn encodeClientFrame(out: []u8, opcode: u8, fin: bool, payload: []const u8, mask: [4]u8, filled: *usize) WsError!void`
- `pub fn maskPayload(payload: []u8, mask: [4]u8) void`

**Semantics** — `encodeClientFrame` writes a complete masked client frame
(FIN/RSV=0/opcode, MASK=1, caller-supplied 4-byte mask, 7/16/64-bit length
form as needed, and XOR-masked payload). `filled` receives bytes written on
success; on `OutputTooSmall` nothing is written and `filled` is set to 0.
Opcode must be `0/1/2/8/9/A`; control opcodes require `fin=true` and payload
≤125 (`ProtocolError`). Each call uses exactly the caller-supplied mask; the
caller is responsible for supplying a fresh mask per frame. `maskPayload` XORs
in place with an alignment-safe strategy: scalar head bytes to a 4-byte
boundary, u32-stride body words, scalar tail bytes (no unaligned u32 pointer
access). Both are benchmarked at ≥30 MB/s and ≤64 KiB working state.

### `WsParser` / `parseInit` / `feed`

**Signatures**
- `pub const WsParser = struct { ...; frag_opcode: u8; frag_len: u32; frag_count: u16; ... }`
- `pub fn parseInit(client_side: bool) WsParser`
- `pub fn feed(p: *WsParser, bytes: []const u8, sink: *FrameSink) WsError!void`
- `pub fn errorCode(p: *const WsParser) WsError`
- `pub fn isClosed(p: *const WsParser) bool`

**Semantics**
- `client_side == true`: parser is on the client endpoint, so incoming server
  frames MUST be unmasked (MASK=1 -> `ProtocolError`). `client_side == false`:
  parser is on the server endpoint, so incoming client frames MUST be masked
  (MASK=0 -> `ProtocolError`).
- `feed` is streaming: it consumes what it can, emits callbacks during the
  call, and returns successfully on incomplete input (no error). Partial
  header/short payload/control/mask/UTF-8 state is retained in fixed
  parser-owned storage (`@sizeOf(WsParser) <= 64 KiB`; no whole-message
  allocation, no payload copy for unmasked frames). Large masked payloads are
  unmasked in bounded scratch windows and delivered chunk by chunk.
- Header checks: RSV must be 0 (RSV1/permessage-deflate rejected); opcode must
  be `0/1/2/8/9/A`; control frames must have FIN=1 and length ≤125; lengths
  126/127 must use minimal encoding and 64-bit length must have MSB 0;
  `payload_len > 1_048_576` or aggregate `frag_len + payload_len > 1_048_576`
  trips `TooLarge` at the header before payload consumption (exactly
  1_048_576 is allowed).
- Fragment state: public fields `frag_opcode`, `frag_len` (aggregate payload
  bytes), `frag_count` (frames in current message, max 1024; 1025th ->
  `ProtocolError`) reset to 0 after the final frame. Continuation without a
  started data message, a new data frame while fragmented, and new data before
  a final continuation are `ProtocolError`. Control frames may interleave
  freely and do not disturb fragment state.
- UTF-8: text messages are validated incrementally across feed chunks and
  fragments (multi-byte codepoints may span chunks/frames); invalid lead/
  continuation, overlong, surrogate, >U+10FFFF, or an incomplete codepoint at
  the end of the final frame return `Utf8Error` (1007). Binary payloads are
  not UTF-8 validated.
- Close: control opcode `0x8` payload length must be 0 or ≥2 (length 1 ->
  `ProtocolError`); ≥2 validates the big-endian code against
  `validCloseCode` (`ProtocolError` otherwise) and validates the reason bytes
  as UTF-8 (`Utf8Error` otherwise). Control payload is emitted via
  `control_fn`; a valid close sets `closed=true` and later `feed` calls return
  `Closed`. Echo replies use the received code/reason via `closeFrame` (reason
  bounded to 123 bytes).
- Sticky-terminal: after the first error `feed` returns the same error without
  consuming further input; `errorCode` reports the stored cause (and `Closed`
  once closed). Errors from sink callbacks propagate and are sticky too. A
  valid close frame is terminal within the current chunk: remaining bytes in
  that chunk are ignored and no later data/control callbacks fire.

## Limits and memory

- Parser state: ≤64 KiB fixed (`MAX_PARSER_BYTES = 65536`, verified by
  `@sizeOf(WsParser) <= 65536`); payload is streamed (1 MiB cap is logical,
  not a 1 MiB parser buffer).
- Aggregate message cap: `MAX_MESSAGE_BYTES = 1_048_576` (strictly greater
  trips `TooLarge`/close 1009).
- Control payload cap: 125 bytes (`MAX_CONTROL_PAYLOAD`).
- Fragment count cap: 1024 (`MAX_FRAGMENTS`).
- Masking throughput gate: ≥30 MB/s via `std.time.highRes()/highResFreq()`.

## Fixtures and provenance

Primary fixtures live under `repro/mi_matrix/stdlib_ws_*_xmod/` (pinned in
`scripts/stdlib/expected_dirs.txt`), all with locally authored README
provenance:

- `stdlib_ws_handshake_xmod` — accept vector/wrong accepts, `checkAccept`,
  deterministic `buildRequest`, every 101 header split offset, byte-wise
  feeding, trailing-byte `consumed`, wrong accept header, non-101 status.
- `stdlib_ws_frames_xmod` — RFC masking bytes, lengths 0/1/125/126/127,
  `OutputTooSmall`/`filled`, fresh masks, align-safe `maskPayload`, split
  parsing both sides, RSV/opcode/length/mask errors, controls/interleave,
  ping/pong helper, close helper/parser, 64 KiB state.
- `stdlib_ws_fragments_xmod` — fragment fields/count cap, continuation order,
  UTF-8 valid/failure classes across chunks/fragments, binary bypass, close
  codes/reason/sticky/`Closed`, error close-code map.
- `stdlib_ws_limits_xmod` — exact 1 MiB single/fragmented accepted, +1
  `TooLarge`, header-only cap, huge/64-bit lengths, sticky errors.
- `stdlib_ws_replay_xmod` — **locally authored** recorded replay vectors
  (RFC 6455 handshake/masking examples plus local frame sequences). No Autobahn
  corpus is copied or vendored and these vectors do **not** claim Autobahn
  conformance; `scripts/stdlib/run_external_conformance.sh autobahn` is the
  S10 operator hook (`Z98_AUTOBAHN_DIR`).
- `stdlib_ws_fuzz_xmod` — deterministic LCG malformed/random chunked fuzz under
  `-fsafe`, both parser sides, no trap/crash, sticky-error stability.
- `stdlib_ws_perf_xmod` — `maskPayload` and `encodeClientFrame` ≥30 MB/s over
  32 MiB, parser state ≤64 KiB.

The SHA-1 scope gate is `scripts/stdlib/check_ws_sha1_scope.sh` with its
self-test fixture under `scripts/stdlib/ws_sha1_scope_fixture/` (locally
authored positive/negative source stubs). Run `check_ws_sha1_scope.sh
--self-test` and the default real-tree scan.

## Conformance, fuzz, and perf gates (S10 freeze)

- **CI mandatory fixtures:** pinned `repro/mi_matrix/stdlib_ws_*_xmod/` dirs
  plus locally authored replay vectors; no Autobahn corpus is vendored.
- **Fuzz/perf entry points:** `scripts/stdlib/p5m5_fuzz.sh ws` (10000 seeds
  under `-fsafe`, both parser sides) and `scripts/stdlib/p5m5_perf.sh ws`
  (`ws_mask_bytes_per_sec` >= 30000000 bytes/s).
- **Operator external hook:** `scripts/stdlib/run_external_conformance.sh
  autobahn` with `Z98_AUTOBAHN_DIR` (replay manifest/frame streams; missing
  corpus prints `SKIP autobahn: corpus not present` exit 0; present failing
  exits 1; CI SKIP is report-only, operator gate requires present+passing).
- **Supplemental:** `repro/p5m5/ws/README.md` and `repro/p5m5/fuzz/ws/`.


## See also

- [`http.md`](http.md) — `HeadParser`/status helpers for the HTTP 101 upgrade.
- [`crypto.md`](crypto.md) — `std_crypto` SHA-1 implementation.
- [`codecs.md`](codecs.md) — `std_base64`.
- [`text.md`](text.md) — `std_utf8`.
