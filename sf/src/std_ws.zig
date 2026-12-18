// std_ws.zig — Z98 std lib L5: pure RFC 6455 client-side WebSocket protocol.
//
// SHA-1: WebSocket handshake only (RFC 6455 §4.1). Never use in TLS or signatures.
//
// Consumes std_base64, std_crypto SHA-1, std_utf8, std_arena. No sockets/TLS:
// callers supply handshake bytes (HTTP 101 head parsing lives in std_http's
// HeadParser), caller-supplied masks, and a synchronous FrameSink.
//
// Parser contract: parseInit(client_side); a client-side endpoint expects
// unmasked server frames and a server-side endpoint expects masked client
// frames. feed() processes as much of the supplied chunk as possible, retains
// partial-header/control/UTF-8/mask state in fixed parser storage (<=64 KiB),
// streams data payloads via payload_fn, emits complete controls via
// control_fn, and reports data frame ends via end_frame_fn. `final` on
// payload_fn is true only on the last payload chunk of the final (FIN) frame
// of a message; zero-length data frames emit one empty payload_fn call.
// Incomplete input simply returns; errors are sticky-terminal and a valid
// close frame leaves the parser Closed. Parsed payload/control slices are
// valid only during their callback (GC3).

const std_arena = @import("std_arena.zig");
const std_base64 = @import("std_base64.zig");
const std_crypto = @import("std_crypto.zig");
const std_utf8 = @import("std_utf8.zig");

pub const WsError = error{
    OutOfMemory,
    Malformed,
    ProtocolError,
    BadAccept,
    Utf8Error,
    TooLarge,
    OutputTooSmall,
    Closed,
};

pub const MAX_PARSER_BYTES: usize = 65536;
pub const MAX_MESSAGE_BYTES: u32 = 1048576;
pub const MAX_CONTROL_PAYLOAD: usize = 125;
pub const MAX_FRAGMENTS: u16 = 1024;
pub const WS_GUID: []const u8 = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11";

pub const OP_CONTINUATION: u8 = 0;
pub const OP_TEXT: u8 = 1;
pub const OP_BINARY: u8 = 2;
pub const OP_CLOSE: u8 = 8;
pub const OP_PING: u8 = 9;
pub const OP_PONG: u8 = 10;

const STATE_HEADER: u8 = 0;
const STATE_PAYLOAD: u8 = 1;
const STATE_CONTROL: u8 = 2;

const ERR_NONE: u8 = 0;
const ERR_OUT_OF_MEMORY: u8 = 1;
const ERR_MALFORMED: u8 = 2;
const ERR_PROTOCOL: u8 = 3;
const ERR_BAD_ACCEPT: u8 = 4;
const ERR_UTF8: u8 = 5;
const ERR_TOO_LARGE: u8 = 6;
const ERR_OUTPUT_SMALL: u8 = 7;
const ERR_CLOSED: u8 = 8;

const SCRATCH_BYTES: usize = 8192;

pub const FrameHeader = struct {
    fin: bool,
    rsv: u8,
    opcode: u8,
    masked: bool,
    payload_len: u64,
};

pub const FrameSink = struct {
    ctx: *void,
    payload_fn: fn (*void, data: []const u8, final: bool) WsError!void,
    control_fn: fn (*void, opcode: u8, data: []const u8) WsError!void,
    end_frame_fn: fn (*void, opcode: u8) WsError!void,
};

// ---------------------------------------------------------------------------
// Handshake helpers
// ---------------------------------------------------------------------------

fn sha1Accept(key_b64: []const u8, out: *[20]u8) void {
    var h = std_crypto.sha1Init();
    std_crypto.sha1Update(&h, key_b64);
    std_crypto.sha1Update(&h, WS_GUID);
    std_crypto.sha1Final(&h, out);
}

pub fn acceptValue(ar: *std_arena.Arena, key_b64: []const u8) WsError![]u8 {
    var digest: [20]u8 = undefined;
    sha1Accept(key_b64, &digest);
    const out = std_base64.encode(ar, digest[0..]) catch return error.OutOfMemory;
    return out;
}

pub fn verifyAccept(key_b64: []const u8, accept: []const u8) bool {
    var digest: [20]u8 = undefined;
    sha1Accept(key_b64, &digest);
    var tmp: [64]u8 = undefined;
    var ar = std_arena.init(tmp[0..]);
    const enc = std_base64.encode(&ar, digest[0..]) catch return false;
    if (enc.len != accept.len) return false;
    var diff: u8 = 0;
    var i: usize = 0;
    while (i < accept.len) : (i += 1) {
        diff = diff | (enc[i] ^ accept[i]);
    }
    return diff == 0;
}

pub fn checkAccept(key_b64: []const u8, accept: []const u8) WsError!void {
    if (!verifyAccept(key_b64, accept)) return error.BadAccept;
    return;
}

// Deterministic request-header builder. Caller supplies 16 entropy bytes in
// key_out[0..16]; key_out[0..24] is overwritten with the base64 key. headers_out
// receives the Upgrade/Connection/Sec-WebSocket-Key/Version header block with
// trailing CRLFCRLF; returns bytes written. Callers prepend the request line
// and Host header (or map these into std_http.Header values).
pub fn buildRequest(key_out: []u8, headers_out: []u8) WsError!usize {
    if (key_out.len < 24) return error.OutputTooSmall;
    var raw16: [16]u8 = undefined;
    var i: usize = 0;
    while (i < 16) : (i += 1) raw16[i] = key_out[i];
    var tmp: [64]u8 = undefined;
    var ar = std_arena.init(tmp[0..]);
    const b64 = std_base64.encode(&ar, raw16[0..]) catch return error.OutOfMemory;
    if (b64.len != 24) return error.Malformed;
    const pre: []const u8 = "Upgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Key: ";
    const suf: []const u8 = "\r\nSec-WebSocket-Version: 13\r\n\r\n";
    const need: usize = pre.len + 24 + suf.len;
    if (headers_out.len < need) return error.OutputTooSmall;
    i = 0;
    while (i < 24) : (i += 1) key_out[i] = b64[i];
    var o: usize = 0;
    i = 0;
    while (i < pre.len) : (i += 1) {
        headers_out[o] = pre[i];
        o += 1;
    }
    i = 0;
    while (i < 24) : (i += 1) {
        headers_out[o] = b64[i];
        o += 1;
    }
    i = 0;
    while (i < suf.len) : (i += 1) {
        headers_out[o] = suf[i];
        o += 1;
    }
    return need;
}

// ---------------------------------------------------------------------------
// Close / control helpers
// ---------------------------------------------------------------------------

pub fn validCloseCode(code: u16) bool {
    if (code == 1000) return true;
    if (code == 1001) return true;
    if (code == 1002) return true;
    if (code == 1003) return true;
    if (code == 1007) return true;
    if (code == 1008) return true;
    if (code == 1009) return true;
    if (code == 1010) return true;
    if (code == 1011) return true;
    if (code >= 3000 and code <= 4999) return true;
    return false;
}

pub fn errorCloseCode(e: WsError) u16 {
    if (e == error.ProtocolError) return 1002;
    if (e == error.Utf8Error) return 1007;
    if (e == error.TooLarge) return 1009;
    return 1002;
}

fn utfStep(s: []const u8) u8 {
    if (std_utf8.decode(s) == null) return 0;
    return std_utf8.codepointLen(s[0]);
}

fn isValidUtf8(s: []const u8) bool {
    var i: usize = 0;
    while (i < s.len) {
        const n = utfStep(s[i..]);
        if (n == 0) return false;
        i += @intCast(usize, n);
    }
    return true;
}

// Builds an unmasked control frame (server style / test replay helper).
pub fn pongFrame(payload: []const u8, out: []u8) WsError!usize {
    if (payload.len > MAX_CONTROL_PAYLOAD) return error.ProtocolError;
    const need: usize = 2 + payload.len;
    if (out.len < need) return error.OutputTooSmall;
    out[0] = @intCast(u8, 0x80 | OP_PONG);
    out[1] = @intCast(u8, payload.len);
    var i: usize = 0;
    while (i < payload.len) : (i += 1) out[2 + i] = payload[i];
    return need;
}

// Builds an unmasked close frame. Reason is validated UTF-8 and truncated to
// at most 123 bytes on a codepoint boundary (payload total <=125).
pub fn closeFrame(code: u16, reason: []const u8, out: []u8) WsError!usize {
    if (!validCloseCode(code)) return error.ProtocolError;
    if (!isValidUtf8(reason)) return error.Utf8Error;
    var trunc: usize = 0;
    var pos: usize = 0;
    while (pos < reason.len) {
        const n = utfStep(reason[pos..]);
        if (n == 0) return error.Utf8Error;
        const un: usize = @intCast(usize, n);
        if (pos + un > 123) break;
        pos += un;
    }
    trunc = pos;
    const payload_len: usize = 2 + trunc;
    const need: usize = 2 + payload_len;
    if (out.len < need) return error.OutputTooSmall;
    out[0] = @intCast(u8, 0x80 | OP_CLOSE);
    out[1] = @intCast(u8, payload_len);
    out[2] = @intCast(u8, code >> 8);
    out[3] = @intCast(u8, code & 0xFF);
    var i: usize = 0;
    while (i < trunc) : (i += 1) out[4 + i] = reason[i];
    return need;
}

// ---------------------------------------------------------------------------
// Masking / frame encoding (align-safe u32 stride)
// ---------------------------------------------------------------------------

fn wordMaskAt(mask: [4]u8, idx: usize) u32 {
    const m0: u32 = @intCast(u32, mask[idx & 3]);
    const m1: u32 = @intCast(u32, mask[(idx + 1) & 3]);
    const m2: u32 = @intCast(u32, mask[(idx + 2) & 3]);
    const m3: u32 = @intCast(u32, mask[(idx + 3) & 3]);
    return m0 | (m1 << 8) | (m2 << 16) | (m3 << 24);
}

pub fn maskPayload(payload: []u8, mask: [4]u8) void {
    if (payload.len == 0) return;
    var i: usize = 0;
    const addr: usize = @ptrToInt(payload.ptr);
    var head: usize = (4 - (addr & 3)) & 3;
    if (head > payload.len) head = payload.len;
    while (i < head) : (i += 1) {
        payload[i] = payload[i] ^ mask[i & 3];
    }
    if (i + 4 <= payload.len) {
        const mw: u32 = wordMaskAt(mask, i);
        const words: usize = (payload.len - i) / 4;
        const base32: [*]u32 = @ptrCast([*]u32, payload.ptr + i);
        var w: usize = 0;
        while (w < words) : (w += 1) {
            base32[w] = base32[w] ^ mw;
        }
        i += words * 4;
    }
    while (i < payload.len) : (i += 1) {
        payload[i] = payload[i] ^ mask[i & 3];
    }
}

fn copyBytes(dst: []u8, src: []const u8) void {
    var i: usize = 0;
    while (i < src.len) : (i += 1) dst[i] = src[i];
}

fn validOpcode(op: u8) bool {
    if (op == OP_CONTINUATION) return true;
    if (op == OP_TEXT) return true;
    if (op == OP_BINARY) return true;
    if (op == OP_CLOSE) return true;
    if (op == OP_PING) return true;
    if (op == OP_PONG) return true;
    return false;
}

pub fn encodeClientFrame(out: []u8, opcode: u8, fin: bool, payload: []const u8, mask: [4]u8, filled: *usize) WsError!void {
    filled.* = 0;
    if (!validOpcode(opcode)) return error.ProtocolError;
    if ((opcode & 8) != 0) {
        if (!fin) return error.ProtocolError;
        if (payload.len > MAX_CONTROL_PAYLOAD) return error.ProtocolError;
    }
    const n: usize = payload.len;
    var ext: usize = 0;
    if (n > 65535) {
        ext = 8;
    } else if (n >= 126) {
        ext = 2;
    }
    const need: usize = 2 + ext + 4 + n;
    if (out.len < need) return error.OutputTooSmall;

    var pos: usize = 0;
    var b0: u8 = opcode & 15;
    if (fin) b0 = b0 | 128;
    out[pos] = b0;
    pos += 1;
    if (ext == 0) {
        out[pos] = @intCast(u8, 128 + n);
        pos += 1;
    } else if (ext == 2) {
        out[pos] = @intCast(u8, 128 + 126);
        pos += 1;
        out[pos] = @intCast(u8, (n >> 8) & 255);
        pos += 1;
        out[pos] = @intCast(u8, n & 255);
        pos += 1;
    } else {
        out[pos] = @intCast(u8, 128 + 127);
        pos += 1;
        const v: u64 = @intCast(u64, n);
        out[pos] = @intCast(u8, (v >> 56) & 255);
        pos += 1;
        out[pos] = @intCast(u8, (v >> 48) & 255);
        pos += 1;
        out[pos] = @intCast(u8, (v >> 40) & 255);
        pos += 1;
        out[pos] = @intCast(u8, (v >> 32) & 255);
        pos += 1;
        out[pos] = @intCast(u8, (v >> 24) & 255);
        pos += 1;
        out[pos] = @intCast(u8, (v >> 16) & 255);
        pos += 1;
        out[pos] = @intCast(u8, (v >> 8) & 255);
        pos += 1;
        out[pos] = @intCast(u8, v & 255);
        pos += 1;
    }
    out[pos] = mask[0];
    out[pos + 1] = mask[1];
    out[pos + 2] = mask[2];
    out[pos + 3] = mask[3];
    pos += 4;
    copyBytes(out[pos .. pos + n], payload);
    maskPayload(out[pos .. pos + n], mask);
    filled.* = need;
    return;
}

// ---------------------------------------------------------------------------
// Streaming frame parser
// ---------------------------------------------------------------------------

pub const WsParser = struct {
    client_side: bool,
    state: u8,
    err_code: u8,
    closed: bool,

    hdr: [14]u8,
    hdr_len: u8,
    hdr_need: u8,

    frame_fin: bool,
    frame_opcode: u8,
    frame_masked: bool,
    frame_control: bool,
    mask: [4]u8,
    frame_len: u64,
    frame_rem: u64,
    frame_pos: u64,

    ctrl: [MAX_CONTROL_PAYLOAD]u8,
    ctrl_len: u8,

    scratch: [SCRATCH_BYTES]u8,

    message_utf8: bool,
    utf_buf: [4]u8,
    utf_len: u8,
    utf_need: u8,

    frag_opcode: u8,
    frag_len: u32,
    frag_count: u16,
};

pub fn parseInit(client_side: bool) WsParser {
    return WsParser{
        .client_side = client_side,
        .state = STATE_HEADER,
        .err_code = ERR_NONE,
        .closed = false,
        .hdr = undefined,
        .hdr_len = 0,
        .hdr_need = 0,
        .frame_fin = false,
        .frame_opcode = 0,
        .frame_masked = false,
        .frame_control = false,
        .mask = undefined,
        .frame_len = 0,
        .frame_rem = 0,
        .frame_pos = 0,
        .ctrl = undefined,
        .ctrl_len = 0,
        .scratch = undefined,
        .message_utf8 = false,
        .utf_buf = undefined,
        .utf_len = 0,
        .utf_need = 0,
        .frag_opcode = 0,
        .frag_len = 0,
        .frag_count = 0,
    };
}

fn codeOf(e: WsError) u8 {
    if (e == error.OutOfMemory) return ERR_OUT_OF_MEMORY;
    if (e == error.Malformed) return ERR_MALFORMED;
    if (e == error.ProtocolError) return ERR_PROTOCOL;
    if (e == error.BadAccept) return ERR_BAD_ACCEPT;
    if (e == error.Utf8Error) return ERR_UTF8;
    if (e == error.TooLarge) return ERR_TOO_LARGE;
    if (e == error.OutputTooSmall) return ERR_OUTPUT_SMALL;
    if (e == error.Closed) return ERR_CLOSED;
    return ERR_MALFORMED;
}

pub fn errorCode(p: *const WsParser) WsError {
    if (p.err_code == ERR_OUT_OF_MEMORY) return error.OutOfMemory;
    if (p.err_code == ERR_PROTOCOL) return error.ProtocolError;
    if (p.err_code == ERR_BAD_ACCEPT) return error.BadAccept;
    if (p.err_code == ERR_UTF8) return error.Utf8Error;
    if (p.err_code == ERR_TOO_LARGE) return error.TooLarge;
    if (p.err_code == ERR_OUTPUT_SMALL) return error.OutputTooSmall;
    if (p.err_code == ERR_CLOSED) return error.Closed;
    if (p.err_code == ERR_MALFORMED) return error.Malformed;
    if (p.closed) return error.Closed;
    return error.Malformed;
}

pub fn isClosed(p: *const WsParser) bool {
    return p.closed;
}

fn validateFirstTwo(p: *WsParser) WsError!void {
    const b0 = p.hdr[0];
    const b1 = p.hdr[1];
    const rsv: u8 = (b0 >> 4) & 7;
    if (rsv != 0) return error.ProtocolError;
    const op: u8 = b0 & 15;
    if (!validOpcode(op)) return error.ProtocolError;
    const fin: bool = (b0 & 128) != 0;
    const control: bool = (op & 8) != 0;
    if (control) {
        if (!fin) return error.ProtocolError;
        if ((b1 & 127) > 125) return error.ProtocolError;
    }
    const masked: bool = (b1 & 128) != 0;
    if (p.client_side and masked) return error.ProtocolError;
    if (!p.client_side and !masked) return error.ProtocolError;
    const len7: u8 = b1 & 127;
    var need: u8 = 2;
    if (len7 == 126) need += 2;
    if (len7 == 127) need += 8;
    if (masked) need += 4;
    p.hdr_need = need;
    return;
}

fn finishDataFrame(p: *WsParser, sink: *FrameSink) WsError!void {
    const fin = p.frame_fin;
    const op = p.frame_opcode;
    if (fin) {
        if (p.message_utf8 and (p.utf_len != 0 or p.utf_need != 0)) return error.Utf8Error;
        p.frag_opcode = 0;
        p.frag_len = 0;
        p.frag_count = 0;
        p.utf_len = 0;
        p.utf_need = 0;
    }
    p.state = STATE_HEADER;
    p.hdr_len = 0;
    p.hdr_need = 0;
    try sink.end_frame_fn(sink.ctx, op);
    return;
}

fn emitZeroDataFrame(p: *WsParser, sink: *FrameSink) WsError!void {
    try sink.payload_fn(sink.ctx, "", p.frame_fin);
    try finishDataFrame(p, sink);
    return;
}

fn finishControl(p: *WsParser, sink: *FrameSink) WsError!void {
    const op = p.frame_opcode;
    const len: usize = @intCast(usize, p.ctrl_len);
    if (op == OP_CLOSE) {
        if (len == 1) return error.ProtocolError;
        if (len >= 2) {
            const code: u16 = (@intCast(u16, p.ctrl[0]) << 8) | @intCast(u16, p.ctrl[1]);
            if (!validCloseCode(code)) return error.ProtocolError;
            if (!isValidUtf8(p.ctrl[2..len])) return error.Utf8Error;
        }
    }
    try sink.control_fn(sink.ctx, op, p.ctrl[0..len]);
    p.state = STATE_HEADER;
    p.hdr_len = 0;
    p.hdr_need = 0;
    p.ctrl_len = 0;
    if (op == OP_CLOSE) p.closed = true;
    return;
}

fn completeHeader(p: *WsParser, sink: *FrameSink) WsError!void {
    const b0 = p.hdr[0];
    const b1 = p.hdr[1];
    const op: u8 = b0 & 15;
    const fin: bool = (b0 & 128) != 0;
    const masked: bool = (b1 & 128) != 0;
    const control: bool = (op & 8) != 0;
    const len7: u8 = b1 & 127;

    var plen: u64 = 0;
    var idx: usize = 2;
    if (len7 < 126) {
        plen = @intCast(u64, len7);
    } else if (len7 == 126) {
        const v: u16 = (@intCast(u16, p.hdr[2]) << 8) | @intCast(u16, p.hdr[3]);
        if (v < 126) return error.ProtocolError;
        plen = @intCast(u64, v);
        idx = 4;
    } else {
        if ((p.hdr[2] & 128) != 0) return error.ProtocolError;
        var v: u64 = 0;
        var j: usize = 0;
        while (j < 8) : (j += 1) {
            v = (v << 8) | @intCast(u64, p.hdr[2 + j]);
        }
        if (v <= 65535) return error.ProtocolError;
        plen = v;
        idx = 10;
    }
    if (masked) {
        p.mask[0] = p.hdr[idx];
        p.mask[1] = p.hdr[idx + 1];
        p.mask[2] = p.hdr[idx + 2];
        p.mask[3] = p.hdr[idx + 3];
        idx += 4;
    }

    if (control) {
        if (plen > 125) return error.ProtocolError;
    } else if (op == OP_CONTINUATION) {
        if (p.frag_opcode == 0) return error.ProtocolError;
        if (p.frag_count >= MAX_FRAGMENTS) return error.ProtocolError;
        p.frag_count += 1;
        const total: u64 = @intCast(u64, p.frag_len) + plen;
        if (total > @intCast(u64, MAX_MESSAGE_BYTES)) return error.TooLarge;
        p.frag_len = @intCast(u32, total);
    } else {
        if (p.frag_opcode != 0) return error.ProtocolError;
        if (plen > @intCast(u64, MAX_MESSAGE_BYTES)) return error.TooLarge;
        p.frag_opcode = op;
        p.frag_len = @intCast(u32, plen);
        p.frag_count = 1;
        p.message_utf8 = (op == OP_TEXT);
        p.utf_len = 0;
        p.utf_need = 0;
    }

    p.frame_fin = fin;
    p.frame_opcode = op;
    p.frame_masked = masked;
    p.frame_control = control;
    p.frame_len = plen;
    p.frame_rem = plen;
    p.frame_pos = 0;
    p.hdr_len = 0;
    p.hdr_need = 0;

    if (control) {
        p.state = STATE_CONTROL;
        p.ctrl_len = 0;
        if (plen == 0) try finishControl(p, sink);
    } else {
        p.state = STATE_PAYLOAD;
        if (plen == 0) try emitZeroDataFrame(p, sink);
    }
    return;
}

fn validateUtf8Chunk(p: *WsParser, data: []const u8) WsError!void {
    var i: usize = 0;
    while (i < data.len) : (i += 1) {
        const b = data[i];
        if (p.utf_need == 0) {
            if (b < 0x80) continue;
            const n = std_utf8.codepointLen(b);
            if (n == 0) return error.Utf8Error;
            p.utf_buf[0] = b;
            p.utf_len = 1;
            p.utf_need = n - 1;
        } else {
            if (b < 0x80 or b > 0xBF) return error.Utf8Error;
            const ul: usize = @intCast(usize, p.utf_len);
            p.utf_buf[ul] = b;
            p.utf_len += 1;
            p.utf_need -= 1;
            if (p.utf_need == 0) {
                const d = std_utf8.decode(p.utf_buf[0..@intCast(usize, p.utf_len)]);
                if (d == null) return error.Utf8Error;
                p.utf_len = 0;
            }
        }
    }
    return;
}

fn feedLoop(p: *WsParser, bytes: []const u8, sink: *FrameSink) WsError!void {
    var pos: usize = 0;
    while (pos < bytes.len) {
        if (p.closed) return;
        if (p.state == STATE_HEADER) {
            const hl: usize = @intCast(usize, p.hdr_len);
            if (hl >= 14) return error.ProtocolError;
            p.hdr[hl] = bytes[pos];
            p.hdr_len += 1;
            pos += 1;
            if (p.hdr_len == 2) try validateFirstTwo(p);
            if (p.hdr_len >= 2 and p.hdr_len == p.hdr_need) {
                try completeHeader(p, sink);
            }
            continue;
        }
        if (p.state == STATE_CONTROL) {
            const avail: usize = bytes.len - pos;
            const rem: usize = @intCast(usize, p.frame_rem);
            var take: usize = avail;
            if (take > rem) take = rem;
            var k: usize = 0;
            while (k < take) : (k += 1) {
                var b = bytes[pos + k];
                if (p.frame_masked) {
                    const mi: usize = @intCast(usize, (p.frame_pos + @intCast(u64, k)) & 3);
                    b = b ^ p.mask[mi];
                }
                const cl: usize = @intCast(usize, p.ctrl_len);
                p.ctrl[cl] = b;
                p.ctrl_len += 1;
            }
            p.frame_pos += @intCast(u64, take);
            p.frame_rem -= @intCast(u64, take);
            pos += take;
            if (p.frame_rem == 0) try finishControl(p, sink);
            continue;
        }
        if (p.state == STATE_PAYLOAD) {
            const avail: usize = bytes.len - pos;
            const rem: u64 = p.frame_rem;
            var take: usize = avail;
            if (rem < @intCast(u64, take)) take = @intCast(usize, rem);
            if (p.frame_masked and take > p.scratch.len) take = p.scratch.len;
            if (take == 0) return error.Malformed;
            const will_finish: bool = p.frame_rem == @intCast(u64, take);
            const is_final: bool = p.frame_fin and will_finish;
            if (p.frame_masked) {
                var k: usize = 0;
                while (k < take) : (k += 1) {
                    const mi: usize = @intCast(usize, (p.frame_pos + @intCast(u64, k)) & 3);
                    p.scratch[k] = bytes[pos + k] ^ p.mask[mi];
                }
            }
            const data: []const u8 = if (p.frame_masked) p.scratch[0..take] else bytes[pos .. pos + take];
            if (p.message_utf8) try validateUtf8Chunk(p, data);
            try sink.payload_fn(sink.ctx, data, is_final);
            p.frame_pos += @intCast(u64, take);
            p.frame_rem -= @intCast(u64, take);
            pos += take;
            if (p.frame_rem == 0) try finishDataFrame(p, sink);
            continue;
        }
        return error.Malformed;
    }
    return;
}

pub fn feed(p: *WsParser, bytes: []const u8, sink: *FrameSink) WsError!void {
    if (p.err_code != ERR_NONE) return errorCode(p);
    if (p.closed) return error.Closed;
    feedLoop(p, bytes, sink) catch |e| {
        if (p.err_code == ERR_NONE) p.err_code = codeOf(e);
        return errorCode(p);
    };
    return;
}
