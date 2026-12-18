// std_xml.zig — Z98 std lib L5: resumable pull XML parser.
//
// Contract: fixed parser storage <= 16 KiB; no whole-chunk copy; only the
// predefined XML entities and validated numeric character references are
// resolved. DOCTYPE internal subsets are skipped without parsing declarations,
// so custom/external entities and entity expansion (XXE / billion laughs) are
// impossible by construction. Comments and PIs are emitted as events; DOCTYPE
// produces no event. Encodings: UTF-8 and ISO-8859-1 (normalized to UTF-8).
//
// Feed/drain contract: feed() processes at most one event and retains the
// caller chunk until need_more/finish. After an event the caller calls
// feed(p, "", out) to drain retained bytes; an exhausted chunk returns
// need_more. finish() signals EOF and drains pending events; clean end returns
// eof, unclosed constructs return malformed with errorCode() describing the
// cause. Parser errors are sticky-terminal.

const std_arena = @import("std_arena.zig");

pub const XmlError = error{
    OutOfMemory,
    Malformed,
    BadUtf8,
    TooDeep,
    TooManyAttrs,
    NameTooLong,
    TooManyNs,
    TextTooLong,
    UnsupportedEncoding,
};

pub const Encoding = enum(u8) { utf8, latin1 };

pub const EventKind = enum(u8) {
    none,
    need_more,
    start_elem,
    end_elem,
    text,
    cdata,
    comment,
    pi,
    eof,
    malformed,
};

pub const Node = struct {
    kind: u8,
    local: []const u8,
    prefix: []const u8,
    ns: []const u8,
    text: []const u8,
    attr_count: u16,
    depth: u16,
    self_close: bool,
};

pub const Attr = struct {
    local: []const u8,
    ns: []const u8,
    value: []const u8,
    resolved: bool,
};

const MAX_DEPTH: usize = 64;
const MAX_ATTRS: usize = 64;
const MAX_NAME: usize = 256;
const MAX_NS_URI: usize = 1024;
const MAX_NS_DECLS: usize = 8;
const MAX_NS_SCOPES: usize = 32;
const MAX_NS_BINDINGS: usize = 256;
const NS_POOL_BYTES: usize = 2048;
const CARRY_BYTES: usize = 512;
const SCRATCH_BYTES: usize = 8192;
const TEXT_CHUNK: usize = 8192;

const ERR_NONE: u8 = 0;
const ERR_OUT_OF_MEMORY: u8 = 1;
const ERR_MALFORMED: u8 = 2;
const ERR_BAD_UTF8: u8 = 3;
const ERR_TOO_DEEP: u8 = 4;
const ERR_TOO_MANY_ATTRS: u8 = 5;
const ERR_NAME_TOO_LONG: u8 = 6;
const ERR_TOO_MANY_NS: u8 = 7;
const ERR_TEXT_TOO_LONG: u8 = 8;
const ERR_UNSUPPORTED_ENCODING: u8 = 9;

const State = enum(u8) {
    text,
    tag_open,
    bang,
    start_name,
    attr_ws,
    attr_name,
    attr_after_name,
    attr_before_val,
    attr_val,
    attr_sep,
    self_close,

    end_name,
    end_after_name,
    comment,
    cdata,
    pi,
    doctype,
    entity,
    entity_name,
    charref,
};

pub const Parser = struct {
    encoding: Encoding,
    state: State,
    has_utf8_bom: bool,
    doc_start: bool,
    seen_root: bool,
    seen_decl: bool,
    seen_doctype: bool,
    at_eof: bool,
    eof_done: bool,
    err_code: u8,

    in_data: []const u8,
    in_pos: usize,

    utf_need: u8,
    utf_cp: u32,
    utf_min: u32,

    bom: [4]u8,
    bom_len: u8,
    bom_kind: u8,

    text_tail: [4]u8,
    text_tail_len: u8,
    text_brackets: u8,

    tok_buf: [MAX_NAME]u8,
    tok_start: u16,
    tok_len: u16,
    tok_colon_pos: u16,
    tok_colon_seen: bool,
    tok_need_start: bool,
    tok_kind: u8,

    elem_local: []const u8,
    elem_prefix: []const u8,
    elem_hash: u64,
    elem_hash2: u64,
    elem_qlen: u16,

    end_local: []const u8,
    end_prefix: []const u8,
    end_ns: []const u8,

    attrs_arr: [MAX_ATTRS]Attr,
    attr_pre_off: [MAX_ATTRS]u16,
    attr_pre_len: [MAX_ATTRS]u16,
    attr_stored: [MAX_ATTRS]u8,
    attr_count: u16,
    pub_count: u16,
    quote: u8,
    val_start: usize,
    val_mat: bool,
    val_resolved: bool,
    val_mat_start: u16,
    val_len: u16,

    ent_in_attr: bool,
    ent_is_char: bool,
    ent_hex: bool,
    ent_first: bool,
    ent_digits: u16,
    ent_value: u32,
    carry: [CARRY_BYTES]u8,
    carry_len: u16,

    scratch: [SCRATCH_BYTES]u8,
    scratch_len: u16,

    sub: u8,
    bang_mode: u8,
    bang_pos: u8,
    dq_quote: u8,
    bracket_depth: u16,

    ns_pool: [NS_POOL_BYTES]u8,
    ns_pool_len: u16,
    ns_pre_off: [MAX_NS_BINDINGS]u16,
    ns_uri_off: [MAX_NS_BINDINGS]u16,
    ns_total: u16,
    ns_frame_base: [MAX_NS_SCOPES]u16,
    ns_frame_count: [MAX_NS_SCOPES]u16,
    ns_frame_save: [MAX_NS_SCOPES]u16,
    ns_frames: u16,

    elem_hash_stack: [MAX_DEPTH]u64,
    elem_hash2_stack: [MAX_DEPTH]u64,
    elem_qlen_stack: [MAX_DEPTH]u16,
    elem_decl_stack: [MAX_DEPTH]u8,
    depth: u16,
};

pub fn parserInit(encoding: Encoding) Parser {
    var p = Parser{
        .encoding = encoding,
        .state = .text,
        .has_utf8_bom = false,
        .doc_start = true,
        .seen_root = false,
        .seen_decl = false,
        .seen_doctype = false,
        .at_eof = false,
        .eof_done = false,
        .err_code = ERR_NONE,
        .in_data = "",
        .in_pos = 0,
        .utf_need = 0,
        .utf_cp = 0,
        .utf_min = 0,
        .bom = undefined,
        .bom_len = 0,
        .bom_kind = 0,
        .text_tail = undefined,
        .text_tail_len = 0,
        .text_brackets = 0,
        .tok_buf = undefined,
        .tok_start = 0,
        .tok_len = 0,
        .tok_colon_pos = 0,
        .tok_colon_seen = false,
        .tok_need_start = true,
        .tok_kind = 0,
        .elem_local = "",
        .elem_prefix = "",
        .elem_hash = 0,
        .elem_hash2 = 0,
        .elem_qlen = 0,
        .end_local = "",
        .end_prefix = "",
        .end_ns = "",
        .attrs_arr = undefined,
        .attr_pre_off = undefined,
        .attr_pre_len = undefined,
        .attr_stored = undefined,
        .attr_count = 0,
        .pub_count = 0,
        .quote = 0,
        .val_start = 0,
        .val_mat = false,
        .val_resolved = false,
        .val_mat_start = 0,
        .val_len = 0,
        .ent_in_attr = false,
        .ent_is_char = false,
        .ent_hex = false,
        .ent_first = false,
        .ent_digits = 0,
        .ent_value = 0,
        .carry = undefined,
        .carry_len = 0,
        .scratch = undefined,
        .scratch_len = 0,
        .sub = 0,
        .bang_mode = 0,
        .bang_pos = 0,
        .dq_quote = 0,
        .bracket_depth = 0,
        .ns_pool = undefined,
        .ns_pool_len = 0,
        .ns_pre_off = undefined,
        .ns_uri_off = undefined,
        .ns_total = 0,
        .ns_frame_base = undefined,
        .ns_frame_count = undefined,
        .ns_frame_save = undefined,
        .ns_frames = 0,
        .elem_hash_stack = undefined,
        .elem_hash2_stack = undefined,
        .elem_qlen_stack = undefined,
        .elem_decl_stack = undefined,
        .depth = 0,
    };
    return p;
}

fn codeOf(e: XmlError) u8 {
    if (e == error.OutOfMemory) return ERR_OUT_OF_MEMORY;
    if (e == error.Malformed) return ERR_MALFORMED;
    if (e == error.BadUtf8) return ERR_BAD_UTF8;
    if (e == error.TooDeep) return ERR_TOO_DEEP;
    if (e == error.TooManyAttrs) return ERR_TOO_MANY_ATTRS;
    if (e == error.NameTooLong) return ERR_NAME_TOO_LONG;
    if (e == error.TooManyNs) return ERR_TOO_MANY_NS;
    if (e == error.TextTooLong) return ERR_TEXT_TOO_LONG;
    if (e == error.UnsupportedEncoding) return ERR_UNSUPPORTED_ENCODING;
    return ERR_MALFORMED;
}

pub fn errorCode(p: *const Parser) XmlError {
    if (p.err_code == ERR_OUT_OF_MEMORY) return error.OutOfMemory;
    if (p.err_code == ERR_BAD_UTF8) return error.BadUtf8;
    if (p.err_code == ERR_TOO_DEEP) return error.TooDeep;
    if (p.err_code == ERR_TOO_MANY_ATTRS) return error.TooManyAttrs;
    if (p.err_code == ERR_NAME_TOO_LONG) return error.NameTooLong;
    if (p.err_code == ERR_TOO_MANY_NS) return error.TooManyNs;
    if (p.err_code == ERR_TEXT_TOO_LONG) return error.TextTooLong;
    if (p.err_code == ERR_UNSUPPORTED_ENCODING) return error.UnsupportedEncoding;
    return error.Malformed;
}

pub fn attrs(p: *const Parser) []const Attr {
    return p.attrs_arr[0..p.pub_count];
}

fn eqBytes(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (a[i] != b[i]) return false;
    }
    return true;
}

fn eqIgnoreCase(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        var x = a[i];
        var y = b[i];
        if (x >= 'A' and x <= 'Z') x = x + @intCast(u8, 32);
        if (y >= 'A' and y <= 'Z') y = y + @intCast(u8, 32);
        if (x != y) return false;
    }
    return true;
}

fn isSpace(b: u8) bool {
    return b == ' ' or b == '\t' or b == '\n' or b == '\r';
}

fn isNameStartAscii(b: u8) bool {
    if (b >= 'A' and b <= 'Z') return true;
    if (b >= 'a' and b <= 'z') return true;
    if (b == '_') return true;
    return false;
}

fn isNameCharAscii(b: u8) bool {
    if (isNameStartAscii(b)) return true;
    if (b >= '0' and b <= '9') return true;
    if (b == '-' or b == '.') return true;
    return false;
}

fn isHexDigit(b: u8) bool {
    if (b >= '0' and b <= '9') return true;
    if (b >= 'a' and b <= 'f') return true;
    if (b >= 'A' and b <= 'F') return true;
    return false;
}

fn hexValue(b: u8) u32 {
    if (b >= '0' and b <= '9') return @intCast(u32, b - '0');
    if (b >= 'a' and b <= 'f') return @intCast(u32, b - 'a') + 10;
    return @intCast(u32, b - 'A') + 10;
}

fn isDecDigit(b: u8) bool {
    return b >= '0' and b <= '9';
}

fn validXmlChar(cp: u32) bool {
    if (cp == 0x9 or cp == 0xA or cp == 0xD) return true;
    if (cp >= 0x20 and cp <= 0xD7FF) return true;
    if (cp >= 0xE000 and cp <= 0xFFFD) return true;
    if (cp >= 0x10000 and cp <= 0x10FFFF) return true;
    return false;
}

fn encodeCp(cp: u32, out: *[4]u8) u8 {
    if (cp < 0x80) {
        out[0] = @intCast(u8, cp);
        return 1;
    }
    if (cp < 0x800) {
        out[0] = @intCast(u8, 0xC0 | (cp >> 6));
        out[1] = @intCast(u8, 0x80 | (cp & 0x3F));
        return 2;
    }
    if (cp < 0x10000) {
        out[0] = @intCast(u8, 0xE0 | (cp >> 12));
        out[1] = @intCast(u8, 0x80 | ((cp >> 6) & 0x3F));
        out[2] = @intCast(u8, 0x80 | (cp & 0x3F));
        return 3;
    }
    out[0] = @intCast(u8, 0xF0 | (cp >> 18));
    out[1] = @intCast(u8, 0x80 | ((cp >> 12) & 0x3F));
    out[2] = @intCast(u8, 0x80 | ((cp >> 6) & 0x3F));
    out[3] = @intCast(u8, 0x80 | (cp & 0x3F));
    return 4;
}

fn rawCpLen(b: u8) u8 {
    if (b < 0x80) return 1;
    if (b >= 0xC2 and b <= 0xDF) return 2;
    if (b >= 0xE0 and b <= 0xEF) return 3;
    if (b >= 0xF0 and b <= 0xF4) return 4;
    return 1;
}

fn validateRawByte(p: *Parser, b: u8) XmlError!void {
    if (p.encoding == .latin1) {
        if (b < 0x20 and !validXmlChar(@intCast(u32, b))) return error.Malformed;
        return;
    }
    if (p.utf_need == 0) {
        if (b < 0x80) {
            if (!validXmlChar(@intCast(u32, b))) return error.Malformed;
            p.utf_cp = 0;
            p.utf_min = 0;
            return;
        }
        if (b >= 0xC2 and b <= 0xDF) {
            p.utf_need = 1;
            p.utf_cp = @intCast(u32, b & 0x1F);
            p.utf_min = 0x80;
            return;
        }
        if (b >= 0xE0 and b <= 0xEF) {
            p.utf_need = 2;
            p.utf_cp = @intCast(u32, b & 0x0F);
            p.utf_min = 0x800;
            return;
        }
        if (b >= 0xF0 and b <= 0xF4) {
            p.utf_need = 3;
            p.utf_cp = @intCast(u32, b & 0x07);
            p.utf_min = 0x10000;
            return;
        }
        return error.BadUtf8;
    }
    if (b < 0x80 or b > 0xBF) return error.BadUtf8;
    p.utf_cp = (p.utf_cp << 6) | @intCast(u32, b & 0x3F);
    p.utf_need -= 1;
    if (p.utf_need == 0) {
        if (p.utf_cp < p.utf_min) return error.BadUtf8;
        if (p.utf_cp >= 0xD800 and p.utf_cp <= 0xDFFF) return error.BadUtf8;
        if (p.utf_cp > 0x10FFFF) return error.BadUtf8;
        if (!validXmlChar(p.utf_cp)) return error.Malformed;
    }
}

pub fn validateUtf8(src: []const u8) bool {
    var need: u8 = 0;
    var cp: u32 = 0;
    var mincp: u32 = 0;
    var i: usize = 0;
    while (i < src.len) : (i += 1) {
        const b = src[i];
        if (need == 0) {
            if (b < 0x80) {
                cp = 0;
                mincp = 0;
            } else if (b >= 0xC2 and b <= 0xDF) {
                need = 1;
                cp = @intCast(u32, b & 0x1F);
                mincp = 0x80;
            } else if (b >= 0xE0 and b <= 0xEF) {
                need = 2;
                cp = @intCast(u32, b & 0x0F);
                mincp = 0x800;
            } else if (b >= 0xF0 and b <= 0xF4) {
                need = 3;
                cp = @intCast(u32, b & 0x07);
                mincp = 0x10000;
            } else {
                return false;
            }
        } else {
            if (b < 0x80 or b > 0xBF) return false;
            cp = (cp << 6) | @intCast(u32, b & 0x3F);
            need -= 1;
            if (need == 0) {
                if (cp < mincp) return false;
                if (cp >= 0xD800 and cp <= 0xDFFF) return false;
                if (cp > 0x10FFFF) return false;
            }
        }
    }
    return need == 0;
}

fn scratchAppendByte(p: *Parser, b: u8) XmlError!void {
    if (@intCast(usize, p.scratch_len) >= SCRATCH_BYTES) return error.TextTooLong;
    const idx: usize = @intCast(usize, p.scratch_len);
    p.scratch[idx] = b;
    p.scratch_len = @intCast(u16, idx + 1);
}

fn scratchAppendNorm(p: *Parser, b: u8) XmlError!void {
    if (p.encoding == .latin1 and b >= 0x80) {
        try scratchAppendByte(p, @intCast(u8, 0xC0 | (b >> 6)));
        try scratchAppendByte(p, @intCast(u8, 0x80 | (b & 0x3F)));
        return;
    }
    try scratchAppendByte(p, b);
}

fn tokenAppendNormalized(p: *Parser, b: u8) XmlError!void {
    if (p.encoding == .latin1 and b >= 0x80) {
        if (@intCast(usize, p.tok_len) + 2 > MAX_NAME) return error.NameTooLong;
        const i0: usize = @intCast(usize, p.tok_len);
        p.tok_buf[i0] = @intCast(u8, 0xC0 | (b >> 6));
        p.tok_buf[i0 + 1] = @intCast(u8, 0x80 | (b & 0x3F));
        p.tok_len = @intCast(u16, i0 + 2);
        return;
    }
    if (@intCast(usize, p.tok_len) + 1 > MAX_NAME) return error.NameTooLong;
    const i1: usize = @intCast(usize, p.tok_len);
    p.tok_buf[i1] = b;
    p.tok_len = @intCast(u16, i1 + 1);
}

fn hashBytes(s: []const u8) u64 {
    var h: u64 = 1469598103934665603;
    var i: usize = 0;
    while (i < s.len) : (i += 1) {
        h = h ^ @intCast(u64, s[i]);
        h = h *% 1099511628211;
    }
    return h;
}

fn hashBytes2(s: []const u8) u64 {
    var h: u64 = 5381;
    var i: usize = 0;
    while (i < s.len) : (i += 1) {
        h = h *% 33;
        h = h +% @intCast(u64, s[i]);
    }
    return h;
}

fn clearNode(out: *Node, kind: EventKind) void {
    out.kind = @intCast(u8, kind);
    out.local = "";
    out.prefix = "";
    out.ns = "";
    out.text = "";
    out.attr_count = 0;
    out.depth = 0;
    out.self_close = false;
}

fn needMore(p: *Parser, out: *Node) EventKind {
    clearNode(out, .need_more);
    return .need_more;
}

fn fail(p: *Parser, out: *Node, e: XmlError) EventKind {
    if (p.err_code == ERR_NONE) p.err_code = codeOf(e);
    clearNode(out, .malformed);
    return .malformed;
}

fn evOk(k: EventKind) XmlError!EventKind {
    var v: EventKind = k;
    return v;
}

fn poolAddString(p: *Parser, s: []const u8) XmlError!u16 {
    const off: usize = @intCast(usize, p.ns_pool_len);
    if (off + 2 + s.len > NS_POOL_BYTES) return error.NameTooLong;
    p.ns_pool[off] = @intCast(u8, s.len & 0xFF);
    p.ns_pool[off + 1] = @intCast(u8, (s.len >> 8) & 0xFF);
    var i: usize = 0;
    while (i < s.len) : (i += 1) {
        p.ns_pool[off + 2 + i] = s[i];
    }
    p.ns_pool_len = @intCast(u16, off + 2 + s.len);
    return @intCast(u16, off);
}

fn poolString(p: *const Parser, off: u16) []const u8 {
    const o: usize = @intCast(usize, off);
    const l: usize = @intCast(usize, p.ns_pool[o]) | (@intCast(usize, p.ns_pool[o + 1]) << 8);
    return p.ns_pool[o + 2 .. o + 2 + l];
}

fn lookupNs(p: *const Parser, prefix: []const u8, out: *[]const u8) bool {
    if (prefix.len == 0) {
        if (p.ns_frames > 0) {
            var f: usize = @intCast(usize, p.ns_frames);
            while (f > 0) {
                f -= 1;
                const base: usize = @intCast(usize, p.ns_frame_base[f]);
                const cnt: usize = @intCast(usize, p.ns_frame_count[f]);
                var j: usize = cnt;
                while (j > 0) {
                    j -= 1;
                    const idx = base + j;
                    const pre = poolString(p, p.ns_pre_off[idx]);
                    if (pre.len == 0) {
                        out.* = poolString(p, p.ns_uri_off[idx]);
                        return true;
                    }
                }
            }
        }
        out.* = "";
        return true;
    }
    if (eqBytes(prefix, "xml")) {
        out.* = "http://www.w3.org/XML/1998/namespace";
        return true;
    }
    if (p.ns_frames > 0) {
        var f: usize = @intCast(usize, p.ns_frames);
        while (f > 0) {
            f -= 1;
            const base: usize = @intCast(usize, p.ns_frame_base[f]);
            const cnt: usize = @intCast(usize, p.ns_frame_count[f]);
            var j: usize = cnt;
            while (j > 0) {
                j -= 1;
                const idx = base + j;
                const pre = poolString(p, p.ns_pre_off[idx]);
                if (eqBytes(pre, prefix)) {
                    out.* = poolString(p, p.ns_uri_off[idx]);
                    return true;
                }
            }
        }
    }
    out.* = "";
    return false;
}

fn attrPrefix(p: *const Parser, idx: usize) []const u8 {
    const l: usize = @intCast(usize, p.attr_pre_len[idx]);
    if (l == 0) return "";
    const o: usize = @intCast(usize, p.attr_pre_off[idx]);
    return p.scratch[o .. o + l];
}

fn attrIsNsDecl(p: *const Parser, idx: usize) bool {
    const pre = attrPrefix(p, idx);
    if (pre.len == 0) return eqBytes(p.attrs_arr[idx].local, "xmlns");
    return eqBytes(pre, "xmlns");
}

fn nsDeclPrefix(p: *const Parser, idx: usize) []const u8 {
    const pre = attrPrefix(p, idx);
    if (pre.len == 0) return "";
    return p.attrs_arr[idx].local;
}

fn popNsFrame(p: *Parser) void {
    if (p.ns_frames == 0) return;
    p.ns_frames -= 1;
    const f: usize = @intCast(usize, p.ns_frames);
    p.ns_total = p.ns_frame_base[f];
    p.ns_pool_len = p.ns_frame_save[f];
}

fn consumeByte(p: *Parser, out_b: *u8) XmlError!bool {
    if (p.in_pos >= p.in_data.len) return false;
    const b = p.in_data[p.in_pos];
    try validateRawByte(p, b);
    p.in_pos += 1;
    out_b.* = b;
    return true;
}

fn peekByte(p: *const Parser, out_b: *u8) bool {
    if (p.in_pos >= p.in_data.len) return false;
    out_b.* = p.in_data[p.in_pos];
    return true;
}

fn startEntity(p: *Parser, in_attr: bool) void {
    p.ent_in_attr = in_attr;
    p.ent_is_char = false;
    p.ent_hex = false;
    p.ent_first = false;
    p.ent_digits = 0;
    p.ent_value = 0;
    p.carry_len = 0;
    p.state = .entity;
}

fn materializeAttrValTo(p: *Parser, end_pos: usize) XmlError!void {
    if (p.val_mat) return;
    p.val_mat_start = p.scratch_len;
    var i: usize = p.val_start;
    while (i < end_pos) : (i += 1) {
        try scratchAppendByte(p, p.in_data[i]);
    }
    p.val_mat = true;
}

fn materializeCompletedTagValues(p: *Parser) XmlError!void {
    var i: usize = 0;
    while (i < @intCast(usize, p.attr_count)) : (i += 1) {
        if (p.attr_stored[i] == 0) {
            const v = p.attrs_arr[i].value;
            const start: usize = @intCast(usize, p.scratch_len);
            var j: usize = 0;
            while (j < v.len) : (j += 1) {
                try scratchAppendByte(p, v[j]);
            }
            p.attrs_arr[i].value = p.scratch[start .. start + v.len];
            p.attr_stored[i] = 1;
        }
    }
}

fn materializeAttrValueStart(p: *Parser, end_pos: usize) XmlError!void {
    try materializeCompletedTagValues(p);
    try materializeAttrValTo(p, end_pos);
}

fn tokenBegin(p: *Parser, kind: u8) void {
    p.tok_start = 0;
    p.tok_len = 0;
    p.tok_colon_pos = 0;
    p.tok_colon_seen = false;
    p.tok_need_start = true;
    p.tok_kind = kind;
}

fn tokenAppendAscii(p: *Parser, b: u8) XmlError!void {
    if (p.tok_need_start) {
        if (!isNameStartAscii(b)) return error.Malformed;
        p.tok_need_start = false;
    } else if (b == ':') {
        if (p.tok_colon_seen) return error.Malformed;
        p.tok_colon_seen = true;
        p.tok_colon_pos = p.tok_len;
        p.tok_need_start = true;
    } else {
        if (!isNameCharAscii(b)) return error.Malformed;
    }
    if (@intCast(usize, p.tok_len) + 1 > MAX_NAME) return error.NameTooLong;
    const i0: usize = @intCast(usize, p.tok_len);
    p.tok_buf[i0] = b;
    p.tok_len = @intCast(u16, i0 + 1);
}

fn tokenAppendHigh(p: *Parser, b: u8) XmlError!void {
    p.tok_need_start = false;
    try tokenAppendNormalized(p, b);
}

fn tokenNameValid(p: *const Parser) bool {
    if (p.tok_len == 0) return false;
    if (p.tok_need_start) return false;
    return true;
}

fn copyTokenToScratch(p: *Parser) XmlError!u16 {
    const start: u16 = p.scratch_len;
    var i: usize = 0;
    while (i < @intCast(usize, p.tok_len)) : (i += 1) {
        try scratchAppendByte(p, p.tok_buf[i]);
    }
    return start;
}

fn finishStartTag(p: *Parser, self_close: bool, out: *Node) XmlError!EventKind {
    if (p.depth >= MAX_DEPTH) return error.TooDeep;
    if (p.depth == 0 and p.seen_root) return error.Malformed;

    var decl_count: usize = 0;
    var i: usize = 0;
    while (i < @intCast(usize, p.attr_count)) : (i += 1) {
        if (!attrIsNsDecl(p, i)) continue;
        decl_count += 1;
        if (decl_count > MAX_NS_DECLS) return error.TooManyNs;
        const tpre = nsDeclPrefix(p, i);
        const uri = p.attrs_arr[i].value;
        var j: usize = 0;
        while (j < i) : (j += 1) {
            if (!attrIsNsDecl(p, j)) continue;
            const opre = nsDeclPrefix(p, j);
            if (eqBytes(opre, tpre)) return error.Malformed;
        }
        if (eqBytes(tpre, "xmlns")) return error.Malformed;
        if (uri.len > MAX_NS_URI) return error.NameTooLong;
        if (eqBytes(uri, "http://www.w3.org/2000/xmlns/")) return error.Malformed;
        if (eqBytes(tpre, "xml")) {
            if (!eqBytes(uri, "http://www.w3.org/XML/1998/namespace")) return error.Malformed;
        } else {
            if (eqBytes(uri, "http://www.w3.org/XML/1998/namespace")) return error.Malformed;
        }
    }

    var pushed_ns = false;
    if (decl_count > 0) {
        if (p.ns_frames >= MAX_NS_SCOPES) return error.TooDeep;
        if (@intCast(usize, p.ns_total) + decl_count > MAX_NS_BINDINGS) return error.TooManyNs;
        const f: usize = @intCast(usize, p.ns_frames);
        p.ns_frame_base[f] = p.ns_total;
        p.ns_frame_count[f] = @intCast(u16, decl_count);
        p.ns_frame_save[f] = p.ns_pool_len;
        p.ns_frames += 1;
        pushed_ns = true;
        var stored: usize = 0;
        i = 0;
        while (i < @intCast(usize, p.attr_count)) : (i += 1) {
            if (!attrIsNsDecl(p, i)) continue;
            const tpre = nsDeclPrefix(p, i);
            const uri = p.attrs_arr[i].value;
            const poff = try poolAddString(p, tpre);
            const uoff = try poolAddString(p, uri);
            const bi: usize = @intCast(usize, p.ns_total) + stored;
            p.ns_pre_off[bi] = poff;
            p.ns_uri_off[bi] = uoff;
            stored += 1;
        }
        p.ns_total = @intCast(u16, @intCast(usize, p.ns_total) + decl_count);
    }

    var elem_ns: []const u8 = "";
    if (p.elem_prefix.len == 0) {
        var dummy: []const u8 = "";
        const ok = lookupNs(p, "", &dummy);
        if (ok) elem_ns = dummy;
    } else {
        var got: []const u8 = "";
        if (!lookupNs(p, p.elem_prefix, &got)) return error.Malformed;
        elem_ns = got;
    }

    var out_count: usize = 0;
    i = 0;
    while (i < @intCast(usize, p.attr_count)) : (i += 1) {
        if (attrIsNsDecl(p, i)) continue;
        const pre = attrPrefix(p, i);
        var ans: []const u8 = "";
        if (pre.len != 0) {
            var got: []const u8 = "";
            if (!lookupNs(p, pre, &got)) return error.Malformed;
            ans = got;
        }
        p.attrs_arr[i].ns = ans;
        var dup: usize = 0;
        while (dup < out_count) : (dup += 1) {
            if (eqBytes(p.attrs_arr[dup].local, p.attrs_arr[i].local) and eqBytes(p.attrs_arr[dup].ns, ans)) {
                return error.Malformed;
            }
        }
        if (out_count != i) {
            p.attrs_arr[out_count] = p.attrs_arr[i];
        }
        out_count += 1;
    }
    p.pub_count = @intCast(u16, out_count);

    clearNode(out, .start_elem);
    out.local = p.elem_local;
    out.prefix = p.elem_prefix;
    out.ns = elem_ns;
    out.attr_count = p.pub_count;
    out.depth = p.depth;
    out.self_close = self_close;

    if (!self_close) {
        const idx: usize = @intCast(usize, p.depth);
        p.elem_hash_stack[idx] = p.elem_hash;
        p.elem_hash2_stack[idx] = p.elem_hash2;
        p.elem_qlen_stack[idx] = p.elem_qlen;
        p.elem_decl_stack[idx] = 0;
        if (pushed_ns) p.elem_decl_stack[idx] = 1;
        p.depth += 1;
        if (p.depth == 1) p.seen_root = true;
    } else {
        if (p.depth == 0) p.seen_root = true;
        if (pushed_ns) popNsFrame(p);
    }
    p.doc_start = false;
    p.state = .text;
    return evOk(.start_elem);
}

fn finishEndTag(p: *Parser, out: *Node) XmlError!EventKind {
    const elem_depth: u16 = p.depth - 1;
    clearNode(out, .end_elem);
    out.local = p.end_local;
    out.prefix = p.end_prefix;
    out.ns = p.end_ns;
    out.depth = elem_depth;
    const idx: usize = @intCast(usize, elem_depth);
    if (p.elem_decl_stack[idx] != 0) popNsFrame(p);
    p.depth -= 1;
    p.state = .text;
    return evOk(.end_elem);
}

fn textEof(p: *Parser, out: *Node) XmlError!EventKind {
    if (p.utf_need != 0) return error.BadUtf8;
    if (p.text_tail_len != 0) return error.BadUtf8;
    if (p.depth != 0) return error.Malformed;
    if (!p.seen_root) return error.Malformed;
    p.eof_done = true;
    clearNode(out, .eof);
    return evOk(.eof);
}

fn currentNodeDepth(p: *const Parser) u16 {
    if (p.depth == 0) return 0;
    return p.depth - 1;
}

fn hTextMat(p: *Parser, out: *Node) XmlError!EventKind {
    var boundary_pos: usize = p.in_pos;
    var boundary_scratch: u16 = p.scratch_len;
    while (p.in_pos < p.in_data.len) {
        const b = p.in_data[p.in_pos];
        if (b == '<' or b == '&') {
            if (p.utf_need != 0) return error.BadUtf8;
            break;
        }
        if (p.depth == 0 and !isSpace(b)) return error.Malformed;
        if (p.utf_need == 0) {
            var need_out: usize = 1;
            if (p.encoding == .latin1 and b >= 0x80) {
                need_out = 2;
            } else if (p.encoding == .utf8) {
                need_out = @intCast(usize, rawCpLen(b));
            }
            if (@intCast(usize, p.scratch_len) + need_out > TEXT_CHUNK) break;
        }
        if (b == '>') {
            if (p.text_brackets >= 2) return error.Malformed;
            p.text_brackets = 0;
        } else if (b == ']') {
            if (p.text_brackets < 2) p.text_brackets += 1;
        } else {
            p.text_brackets = 0;
        }
        try validateRawByte(p, b);
        if (p.encoding == .latin1 and b >= 0x80) {
            try scratchAppendByte(p, @intCast(u8, 0xC0 | (b >> 6)));
            try scratchAppendByte(p, @intCast(u8, 0x80 | (b & 0x3F)));
        } else {
            try scratchAppendByte(p, b);
        }
        p.in_pos += 1;
        if (p.utf_need == 0) {
            boundary_pos = p.in_pos;
            boundary_scratch = p.scratch_len;
        }
    }
    if (p.utf_need != 0) {
        p.text_tail_len = 0;
        var t: usize = boundary_pos;
        while (t < p.in_data.len) : (t += 1) {
            if (p.text_tail_len >= 4) return error.BadUtf8;
            const ti: usize = @intCast(usize, p.text_tail_len);
            p.text_tail[ti] = p.in_data[t];
            p.text_tail_len += 1;
        }
        p.scratch_len = boundary_scratch;
        if (p.scratch_len > 0) {
            clearNode(out, .text);
            p.doc_start = false;
            out.text = p.scratch[0..@intCast(usize, p.scratch_len)];
            out.depth = currentNodeDepth(p);
            return evOk(.text);
        }
        if (p.at_eof) return error.BadUtf8;
        return needMore(p, out);
    }
    if (p.scratch_len > 0) {
        clearNode(out, .text);
            p.doc_start = false;
        out.text = p.scratch[0..@intCast(usize, p.scratch_len)];
        out.depth = currentNodeDepth(p);
        return evOk(.text);
    }
    if (p.in_pos >= p.in_data.len) {
        if (p.at_eof) return textEof(p, out);
        return needMore(p, out);
    }
    var b2: u8 = 0;
    b2 = p.in_data[p.in_pos];
    if (b2 == '<') {
        try validateRawByte(p, b2);
        p.in_pos += 1;
        p.scratch_len = 0;
        p.text_brackets = 0;
        p.state = .tag_open;
        return evOk(.none);
    }
    if (b2 == '&') {
        try validateRawByte(p, b2);
        p.in_pos += 1;
        p.text_brackets = 0;
        startEntity(p, false);
        return evOk(.none);
    }
    return error.Malformed;
}

fn hText(p: *Parser, out: *Node) XmlError!EventKind {
    if (p.text_tail_len > 0) {
        while (p.utf_need != 0) {
            if (p.in_pos >= p.in_data.len) {
                if (p.at_eof) return error.BadUtf8;
                return needMore(p, out);
            }
            const b = p.in_data[p.in_pos];
            try validateRawByte(p, b);
            p.in_pos += 1;
            if (p.text_tail_len >= 4) return error.BadUtf8;
            const ti: usize = @intCast(usize, p.text_tail_len);
            p.text_tail[ti] = b;
            p.text_tail_len += 1;
        }
        p.scratch_len = 0;
        var k: usize = 0;
        while (k < @intCast(usize, p.text_tail_len)) : (k += 1) {
            try scratchAppendByte(p, p.text_tail[k]);
        }
        p.text_tail_len = 0;
        return hTextMat(p, out);
    }
    if (p.in_pos >= p.in_data.len) {
        if (p.at_eof) return textEof(p, out);
        return needMore(p, out);
    }
    var first: u8 = 0;
    first = p.in_data[p.in_pos];
    if (first == '<') {
        try validateRawByte(p, first);
        p.in_pos += 1;
        p.scratch_len = 0;
        p.text_brackets = 0;
        p.state = .tag_open;
        return evOk(.none);
    }
    if (first == '&') {
        try validateRawByte(p, first);
        p.in_pos += 1;
        p.text_brackets = 0;
        startEntity(p, false);
        return evOk(.none);
    }
    if (p.encoding == .latin1 and first >= 0x80) {
        p.scratch_len = 0;
        return hTextMat(p, out);
    }

    const start: usize = p.in_pos;
    var last_boundary: usize = start;
    while (p.in_pos < p.in_data.len) {
        const b = p.in_data[p.in_pos];
        if (b == '<' or b == '&') {
            if (p.utf_need != 0) return error.BadUtf8;
            break;
        }
        if (p.depth == 0 and !isSpace(b)) return error.Malformed;
        if (p.encoding == .latin1 and b >= 0x80) {
            const n: usize = p.in_pos - start;
            p.scratch_len = 0;
            var ci: usize = 0;
            while (ci < n) : (ci += 1) {
                try scratchAppendByte(p, p.in_data[start + ci]);
            }
            return hTextMat(p, out);
        }
        if (p.utf_need == 0) {
            const need_cp: usize = @intCast(usize, rawCpLen(b));
            if ((p.in_pos - start) + need_cp > TEXT_CHUNK) break;
        }
        if (b == '>') {
            if (p.text_brackets >= 2) return error.Malformed;
            p.text_brackets = 0;
        } else if (b == ']') {
            if (p.text_brackets < 2) p.text_brackets += 1;
        } else {
            p.text_brackets = 0;
        }
        try validateRawByte(p, b);
        p.in_pos += 1;
        if (p.utf_need == 0) last_boundary = p.in_pos;
    }
    if (p.utf_need != 0) {
        p.text_tail_len = 0;
        var t: usize = last_boundary;
        while (t < p.in_data.len) : (t += 1) {
            if (p.text_tail_len >= 4) return error.BadUtf8;
            const ti: usize = @intCast(usize, p.text_tail_len);
            p.text_tail[ti] = p.in_data[t];
            p.text_tail_len += 1;
        }
        if (last_boundary > start) {
            clearNode(out, .text);
            p.doc_start = false;
            out.text = p.in_data[start..last_boundary];
            out.depth = currentNodeDepth(p);
            return evOk(.text);
        }
        if (p.at_eof) return error.BadUtf8;
        return needMore(p, out);
    }
    const end: usize = p.in_pos;
    if (end > start) {
        clearNode(out, .text);
            p.doc_start = false;
        out.text = p.in_data[start..end];
        out.depth = currentNodeDepth(p);
        return evOk(.text);
    }
    if (p.in_pos >= p.in_data.len) {
        if (p.at_eof) return textEof(p, out);
        return needMore(p, out);
    }
    return evOk(.none);
}

fn hTagOpen(p: *Parser, out: *Node) XmlError!EventKind {
    var b: u8 = 0;
    if (!try consumeByte(p, &b)) {
        if (p.at_eof) return error.Malformed;
        return needMore(p, out);
    }
    if (b == '/') {
        p.scratch_len = 0;
        tokenBegin(p, 1);
        p.state = .end_name;
        return evOk(.none);
    }
    if (b == '?') {
        p.scratch_len = 0;
        p.sub = 0;
        p.state = .pi;
        return evOk(.none);
    }
    if (b == '!') {
        p.bang_mode = 0;
        p.bang_pos = 0;
        p.state = .bang;
        return evOk(.none);
    }
    if (!isNameStartAscii(b) and b < 0x80) return error.Malformed;
    p.scratch_len = 0;
    p.attr_count = 0;
    p.pub_count = 0;
    p.elem_local = "";
    p.elem_prefix = "";
    p.elem_hash = 0;
    p.elem_hash2 = 0;
    p.elem_qlen = 0;
    tokenBegin(p, 0);
    p.state = .start_name;
    try appendTokenByte(p, b);
    return evOk(.none);
}

fn hBang(p: *Parser, out: *Node) XmlError!EventKind {
    var b: u8 = 0;
    if (!try consumeByte(p, &b)) {
        if (p.at_eof) return error.Malformed;
        return needMore(p, out);
    }
    if (p.bang_mode == 0) {
        if (b == '-') {
            p.bang_mode = 1;
            p.bang_pos = 1;
            return evOk(.none);
        }
        if (b == '[') {
            p.bang_mode = 2;
            p.bang_pos = 1;
            return evOk(.none);
        }
        if (b == 'D') {
            p.bang_mode = 3;
            p.bang_pos = 1;
            return evOk(.none);
        }
        return error.Malformed;
    }
    if (p.bang_mode == 1) {
        if (b != '-') return error.Malformed;
        p.bang_mode = 0;
        p.scratch_len = 0;
        p.sub = 0;
        p.state = .comment;
        return evOk(.none);
    }
    if (p.bang_mode == 2) {
        var want: []const u8 = "[CDATA[";
        const pos: usize = @intCast(usize, p.bang_pos);
        if (b != want[pos]) return error.Malformed;
        p.bang_pos += 1;
        if (pos == 6) {
            p.bang_mode = 0;
            p.bang_pos = 0;
            if (p.depth == 0) return error.Malformed;
            p.scratch_len = 0;
            p.sub = 0;
            p.state = .cdata;
        }
        return evOk(.none);
    }
    var want2: []const u8 = "DOCTYPE";
    const pos2: usize = @intCast(usize, p.bang_pos);
    if (b != want2[pos2]) return error.Malformed;
    p.bang_pos += 1;
    if (pos2 == 6) {
        p.bang_mode = 0;
        p.bang_pos = 0;
        if (p.seen_root or p.seen_doctype or p.depth != 0) return error.Malformed;
        p.seen_doctype = true;
        p.dq_quote = 0;
        p.bracket_depth = 0;
        p.state = .doctype;
    }
    return evOk(.none);
}

fn appendTokenByte(p: *Parser, b: u8) XmlError!void {
    if (b >= 0x80) {
        try tokenAppendHigh(p, b);
        return;
    }
    try tokenAppendAscii(p, b);
}

fn finishStartName(p: *Parser, b: u8, out: *Node) XmlError!EventKind {
    if (!tokenNameValid(p)) return error.Malformed;
    p.elem_qlen = p.tok_len;
    p.elem_hash = hashBytes(p.tok_buf[0..@intCast(usize, p.tok_len)]);
    p.elem_hash2 = hashBytes2(p.tok_buf[0..@intCast(usize, p.tok_len)]);
    const raw_start = try copyTokenToScratch(p);
    const raw: []const u8 = p.scratch[@intCast(usize, raw_start)..@intCast(usize, raw_start) + @intCast(usize, p.tok_len)];
    if (p.tok_colon_seen) {
        const cp: usize = @intCast(usize, p.tok_colon_pos);
        p.elem_prefix = raw[0..cp];
        p.elem_local = raw[cp + 1 .. raw.len];
    } else {
        p.elem_prefix = "";
        p.elem_local = raw;
    }
    if (b == '/') {
        p.in_pos += 1;
        p.state = .self_close;
        return evOk(.none);
    }
    if (b == '>') {
        p.in_pos += 1;
        return finishStartTag(p, false, out);
    }
    p.state = .attr_ws;
    return evOk(.none);
}

fn finishAttrName(p: *Parser, out: *Node) XmlError!EventKind {
    if (!tokenNameValid(p)) return error.Malformed;
    const idx: usize = @intCast(usize, p.attr_count);
    if (idx >= MAX_ATTRS) return error.TooManyAttrs;
    const raw_start = try copyTokenToScratch(p);
    const raw: []const u8 = p.scratch[@intCast(usize, raw_start)..@intCast(usize, raw_start) + @intCast(usize, p.tok_len)];
    if (p.tok_colon_seen) {
        const cp: usize = @intCast(usize, p.tok_colon_pos);
        p.attr_pre_off[idx] = raw_start;
        p.attr_pre_len[idx] = p.tok_colon_pos;
        p.attrs_arr[idx].local = raw[cp + 1 .. raw.len];
    } else {
        p.attr_pre_off[idx] = 0;
        p.attr_pre_len[idx] = 0;
        p.attrs_arr[idx].local = raw;
    }
    p.attrs_arr[idx].ns = "";
    p.attrs_arr[idx].value = "";
    p.attrs_arr[idx].resolved = false;
    p.attr_stored[idx] = 2;
    p.attr_count += 1;
    p.state = .attr_after_name;
    return evOk(.none);
}

fn hStartName(p: *Parser, out: *Node) XmlError!EventKind {
    while (true) {
        var b: u8 = 0;
        if (!peekByte(p, &b)) {
            if (p.at_eof) return error.Malformed;
            return needMore(p, out);
        }
        try validateRawByte(p, b);
        if (isSpace(b) or b == '/' or b == '>') {
            return finishStartName(p, b, out);
        }
        p.in_pos += 1;
        try appendTokenByte(p, b);
    }
    return error.Malformed;
}

fn hEndName(p: *Parser, out: *Node) XmlError!EventKind {
    while (true) {
        var b: u8 = 0;
        if (!peekByte(p, &b)) {
            if (p.at_eof) return error.Malformed;
            return needMore(p, out);
        }
        try validateRawByte(p, b);
        if (isSpace(b) or b == '>') {
            if (!tokenNameValid(p)) return error.Malformed;
            if (p.depth == 0) return error.Malformed;
            const h = hashBytes(p.tok_buf[0..@intCast(usize, p.tok_len)]);
            const h2 = hashBytes2(p.tok_buf[0..@intCast(usize, p.tok_len)]);
            const ql = p.tok_len;
            const top: usize = @intCast(usize, p.depth - 1);
            if (h != p.elem_hash_stack[top] or h2 != p.elem_hash2_stack[top] or ql != p.elem_qlen_stack[top]) return error.Malformed;
            const raw_start = try copyTokenToScratch(p);
            const raw_end_slice: []const u8 = p.scratch[@intCast(usize, raw_start)..@intCast(usize, raw_start) + @intCast(usize, p.tok_len)];
            if (p.tok_colon_seen) {
                const cp: usize = @intCast(usize, p.tok_colon_pos);
                p.end_prefix = raw_end_slice[0..cp];
                p.end_local = raw_end_slice[cp + 1 .. raw_end_slice.len];
            } else {
                p.end_prefix = "";
                p.end_local = raw_end_slice;
            }
            var got: []const u8 = "";
            if (p.end_prefix.len == 0) {
                var dummy: []const u8 = "";
                const ok = lookupNs(p, "", &dummy);
                if (ok) got = dummy;
            } else {
                if (!lookupNs(p, p.end_prefix, &got)) return error.Malformed;
            }
            p.end_ns = got;
            p.state = .end_after_name;
            if (b == '>') {
                p.in_pos += 1;
                return finishEndTag(p, out);
            }
            return evOk(.none);
        }
        p.in_pos += 1;
        try appendTokenByte(p, b);
    }
    return error.Malformed;
}

fn hAttrSep(p: *Parser, out: *Node) XmlError!EventKind {
    var b: u8 = 0;
    if (!peekByte(p, &b)) {
        try materializeCompletedTagValues(p);
        if (p.at_eof) return error.Malformed;
        return needMore(p, out);
    }
    try validateRawByte(p, b);
    if (isSpace(b)) {
        p.in_pos += 1;
        p.state = .attr_ws;
        return evOk(.none);
    }
    if (b == '/') {
        p.in_pos += 1;
        p.state = .self_close;
        return evOk(.none);
    }
    if (b == '>') {
        p.in_pos += 1;
        return finishStartTag(p, false, out);
    }
    return error.Malformed;
}

fn hAttrWs(p: *Parser, out: *Node) XmlError!EventKind {
    while (true) {
        var b: u8 = 0;
        if (!peekByte(p, &b)) {
            try materializeCompletedTagValues(p);
            if (p.at_eof) return error.Malformed;
            return needMore(p, out);
        }
        if (isSpace(b)) {
            p.in_pos += 1;
            continue;
        }
        if (b == '/') {
            p.in_pos += 1;
            p.state = .self_close;
            return evOk(.none);
        }
        if (b == '>') {
            p.in_pos += 1;
            return finishStartTag(p, false, out);
        }
        tokenBegin(p, 2);
        p.state = .attr_name;
        return evOk(.none);
    }
}

fn hAttrName(p: *Parser, out: *Node) XmlError!EventKind {
    while (true) {
        var b: u8 = 0;
        if (!peekByte(p, &b)) {
            try materializeCompletedTagValues(p);
            if (p.at_eof) return error.Malformed;
            return needMore(p, out);
        }
        try validateRawByte(p, b);
        if (isSpace(b) or b == '=' or b == '/' or b == '>') {
            return finishAttrName(p, out);
        }
        p.in_pos += 1;
        try appendTokenByte(p, b);
    }
    return error.Malformed;
}

fn hAttrAfterName(p: *Parser, out: *Node) XmlError!EventKind {
    while (true) {
        var b: u8 = 0;
        if (!peekByte(p, &b)) {
            try materializeCompletedTagValues(p);
            if (p.at_eof) return error.Malformed;
            return needMore(p, out);
        }
        try validateRawByte(p, b);
        if (isSpace(b)) {
            p.in_pos += 1;
            continue;
        }
        if (b == '=') {
            p.in_pos += 1;
            p.state = .attr_before_val;
            return evOk(.none);
        }
        return error.Malformed;
    }
}

fn hAttrBeforeVal(p: *Parser, out: *Node) XmlError!EventKind {
    while (true) {
        var b: u8 = 0;
        if (!peekByte(p, &b)) {
            try materializeCompletedTagValues(p);
            if (p.at_eof) return error.Malformed;
            return needMore(p, out);
        }
        try validateRawByte(p, b);
        if (isSpace(b)) {
            p.in_pos += 1;
            continue;
        }
        if (b == '\'' or b == '"') {
            p.in_pos += 1;
            p.quote = b;
            p.val_start = p.in_pos;
            p.val_mat = false;
            p.val_resolved = false;
            p.val_mat_start = 0;
            p.val_len = 0;
            p.state = .attr_val;
            return evOk(.none);
        }
        return error.Malformed;
    }
}

fn hAttrVal(p: *Parser, out: *Node) XmlError!EventKind {
    while (true) {
        var b: u8 = 0;
        if (!peekByte(p, &b)) {
            const endp = p.in_pos;
            try materializeAttrValueStart(p, endp);
            if (p.at_eof) return error.Malformed;
            return needMore(p, out);
        }
        try validateRawByte(p, b);
        const pos = p.in_pos;
        if (b == p.quote) {
            p.in_pos += 1;
            const idx: usize = @intCast(usize, p.attr_count - 1);
            if (p.val_mat) {
                p.attrs_arr[idx].value = p.scratch[@intCast(usize, p.val_mat_start)..@intCast(usize, p.scratch_len)];
                p.attr_stored[idx] = 1;
            } else {
                p.attrs_arr[idx].value = p.in_data[p.val_start..pos];
                p.attr_stored[idx] = 0;
            }
            p.attrs_arr[idx].resolved = p.val_resolved;
            p.state = .attr_sep;
            return evOk(.none);
        }
        if (b == '&') {
            try materializeAttrValueStart(p, pos);
            p.val_resolved = true;
            p.in_pos += 1;
            startEntity(p, true);
            return evOk(.none);
        }
        if (b == '<') return error.Malformed;
        if (isSpace(b)) {
            try materializeAttrValueStart(p, pos);
            p.val_resolved = true;
            if (@intCast(usize, p.val_len) + 1 > TEXT_CHUNK) return error.TextTooLong;
            p.val_len += 1;
            try scratchAppendByte(p, ' ');
            p.in_pos += 1;
            continue;
        }
        if (p.encoding == .latin1 and b >= 0x80) {
            try materializeAttrValueStart(p, pos);
            p.val_resolved = true;
            if (@intCast(usize, p.val_len) + 2 > TEXT_CHUNK) return error.TextTooLong;
            p.val_len += 2;
            try scratchAppendByte(p, @intCast(u8, 0xC0 | (b >> 6)));
            try scratchAppendByte(p, @intCast(u8, 0x80 | (b & 0x3F)));
            p.in_pos += 1;
            continue;
        }
        if (@intCast(usize, p.val_len) + 1 > TEXT_CHUNK) return error.TextTooLong;
        p.val_len += 1;
        if (p.val_mat) {
            try scratchAppendByte(p, b);
        }
        p.in_pos += 1;
    }
    return error.Malformed;
}

fn hSelfClose(p: *Parser, out: *Node) XmlError!EventKind {
    var b: u8 = 0;
    if (!try consumeByte(p, &b)) {
        try materializeCompletedTagValues(p);
        if (p.at_eof) return error.Malformed;
        return needMore(p, out);
    }
    if (b != '>') return error.Malformed;
    return finishStartTag(p, true, out);
}

fn hEndAfterName(p: *Parser, out: *Node) XmlError!EventKind {
    while (true) {
        var b: u8 = 0;
        if (!try consumeByte(p, &b)) {
            if (p.at_eof) return error.Malformed;
            return needMore(p, out);
        }
        if (isSpace(b)) continue;
        if (b == '>') return finishEndTag(p, out);
        return error.Malformed;
    }
}

fn hComment(p: *Parser, out: *Node) XmlError!EventKind {
    while (true) {
        var b: u8 = 0;
        if (!try consumeByte(p, &b)) {
            if (p.at_eof) return error.Malformed;
            return needMore(p, out);
        }
        if (p.sub == 0) {
            if (b == '-') {
                p.sub = 1;
                continue;
            }
            try scratchAppendNorm(p, b);
            continue;
        }
        if (p.sub == 1) {
            if (b == '-') {
                p.sub = 2;
                continue;
            }
            try scratchAppendByte(p, '-');
            try scratchAppendNorm(p, b);
            p.sub = 0;
            continue;
        }
        if (b == '>') {
            p.sub = 0;
            clearNode(out, .comment);
            out.text = p.scratch[0..@intCast(usize, p.scratch_len)];
            out.depth = currentNodeDepth(p);
            p.state = .text;
            p.doc_start = false;
            return evOk(.comment);
        }
        return error.Malformed;
    }
    return error.Malformed;
}

fn hCdata(p: *Parser, out: *Node) XmlError!EventKind {
    while (true) {
        var b: u8 = 0;
        if (!try consumeByte(p, &b)) {
            if (p.at_eof) return error.Malformed;
            return needMore(p, out);
        }
        if (p.sub == 0) {
            if (b == ']') {
                p.sub = 1;
                continue;
            }
            try scratchAppendNorm(p, b);
            continue;
        }
        if (p.sub == 1) {
            if (b == ']') {
                p.sub = 2;
                continue;
            }
            try scratchAppendByte(p, ']');
            try scratchAppendNorm(p, b);
            p.sub = 0;
            continue;
        }
        if (b == '>') {
            p.sub = 0;
            clearNode(out, .cdata);
            out.text = p.scratch[0..@intCast(usize, p.scratch_len)];
            out.depth = currentNodeDepth(p);
            p.state = .text;
            return evOk(.cdata);
        }
        if (b == ']') {
            try scratchAppendByte(p, ']');
            continue;
        }
        try scratchAppendByte(p, ']');
        try scratchAppendByte(p, ']');
        try scratchAppendNorm(p, b);
        p.sub = 0;
    }
    return error.Malformed;
}

fn hDoctype(p: *Parser, out: *Node) XmlError!EventKind {
    while (true) {
        var b: u8 = 0;
        if (!try consumeByte(p, &b)) {
            if (p.at_eof) return error.Malformed;
            return needMore(p, out);
        }
        if (p.dq_quote != 0) {
            if (b == p.dq_quote) p.dq_quote = 0;
            continue;
        }
        if (b == '\'' or b == '"') {
            p.dq_quote = b;
            continue;
        }
        if (b == '[') {
            p.bracket_depth += 1;
            continue;
        }
        if (b == ']') {
            if (p.bracket_depth > 0) p.bracket_depth -= 1;
            continue;
        }
        if (b == '>' and p.bracket_depth == 0) {
            p.doc_start = false;
            p.state = .text;
            return evOk(.none);
        }
    }
    return error.Malformed;
}

fn parseXmlDecl(p: *Parser) XmlError!void {
    const content: []const u8 = p.scratch[0..@intCast(usize, p.scratch_len)];
    if (content.len < 4) return error.Malformed;
    if (!eqBytes(content[0..3], "xml")) return error.Malformed;
    if (!isSpace(content[3])) return error.Malformed;
    var i: usize = 3;
    var stage: u8 = 0;
    var seen_version = false;
    while (i < content.len and isSpace(content[i])) : (i += 1) {}
    while (i < content.len) {
        const name_start = i;
        while (i < content.len and (isNameCharAscii(content[i]) or content[i] == '-')) : (i += 1) {}
        if (i == name_start) return error.Malformed;
        const name = content[name_start..i];
        while (i < content.len and isSpace(content[i])) : (i += 1) {}
        if (i >= content.len or content[i] != '=') return error.Malformed;
        i += 1;
        while (i < content.len and isSpace(content[i])) : (i += 1) {}
        if (i >= content.len or (content[i] != '\'' and content[i] != '"')) return error.Malformed;
        const q = content[i];
        i += 1;
        const val_start = i;
        while (i < content.len and content[i] != q) : (i += 1) {}
        if (i >= content.len) return error.Malformed;
        const val = content[val_start..i];
        i += 1;
        if (i < content.len and !isSpace(content[i])) return error.Malformed;
        if (eqBytes(name, "version")) {
            if (stage != 0 or seen_version) return error.Malformed;
            if (val.len < 3 or val[0] != '1' or val[1] != '.') return error.Malformed;
            var vi: usize = 2;
            while (vi < val.len) : (vi += 1) {
                if (!isDecDigit(val[vi])) return error.Malformed;
            }
            seen_version = true;
            stage = 1;
        } else if (eqBytes(name, "encoding")) {
            if (stage != 1) return error.Malformed;
            if (eqIgnoreCase(val, "UTF-8")) {
                if (p.has_utf8_bom) {
                    // matches BOM
                }
                p.encoding = .utf8;
            } else if (eqIgnoreCase(val, "ISO-8859-1")) {
                if (p.has_utf8_bom) return error.Malformed;
                p.encoding = .latin1;
            } else {
                return error.UnsupportedEncoding;
            }
            stage = 2;
        } else if (eqBytes(name, "standalone")) {
            if (stage < 1 or stage > 2) return error.Malformed;
            if (!eqBytes(val, "yes") and !eqBytes(val, "no")) return error.Malformed;
            stage = 3;
        } else {
            return error.Malformed;
        }
        while (i < content.len and isSpace(content[i])) : (i += 1) {}
    }
    if (!seen_version) return error.Malformed;
}

fn finishPi(p: *Parser, out: *Node) XmlError!EventKind {
    const content: []const u8 = p.scratch[0..@intCast(usize, p.scratch_len)];
    var tlen: usize = 0;
    while (tlen < content.len and !isSpace(content[tlen]) and content[tlen] != '?') : (tlen += 1) {}
    if (tlen == 0) return error.Malformed;
    const target = content[0..tlen];
    if (eqIgnoreCase(target, "xml")) {
        if (!p.doc_start or p.seen_decl or p.seen_root or p.depth != 0) return error.Malformed;
        if (!eqBytes(target, "xml")) return error.Malformed;
        try parseXmlDecl(p);
        p.seen_decl = true;
        p.doc_start = false;
        p.state = .text;
        return evOk(.none);
    }
    // Validate target as an XML name (no colon split needed for PI).
    var ti: usize = 0;
    while (ti < target.len) : (ti += 1) {
        const c = target[ti];
        if (c >= 0x80) continue;
        if (ti == 0) {
            if (!isNameStartAscii(c)) return error.Malformed;
        } else {
            if (!isNameCharAscii(c) and c != ':') return error.Malformed;
        }
    }
    var dstart: usize = tlen;
    while (dstart < content.len and isSpace(content[dstart])) : (dstart += 1) {}
    clearNode(out, .pi);
    out.local = content[0..tlen];
    out.text = content[dstart..content.len];
    out.depth = currentNodeDepth(p);
    p.doc_start = false;
    p.state = .text;
    return evOk(.pi);
}

fn hPi(p: *Parser, out: *Node) XmlError!EventKind {
    while (true) {
        var b: u8 = 0;
        if (!try consumeByte(p, &b)) {
            if (p.at_eof) return error.Malformed;
            return needMore(p, out);
        }
        if (p.sub == 0) {
            if (b == '?') {
                p.sub = 1;
            } else {
                try scratchAppendNorm(p, b);
            }
            continue;
        }
        if (b == '>') {
            p.sub = 0;
            return finishPi(p, out);
        }
        if (b == '?') {
            try scratchAppendByte(p, '?');
            continue;
        }
        try scratchAppendByte(p, '?');
        try scratchAppendNorm(p, b);
        p.sub = 0;
    }
    return error.Malformed;
}

fn outputEntityText(p: *Parser, out: *Node, bytes: []const u8) XmlError!EventKind {
    if (p.depth == 0) {
        var i: usize = 0;
        while (i < bytes.len) : (i += 1) {
            if (!isSpace(bytes[i])) return error.Malformed;
        }
    }
    p.scratch_len = 0;
    var j: usize = 0;
    while (j < bytes.len) : (j += 1) {
        try scratchAppendByte(p, bytes[j]);
    }
    p.text_brackets = 0;
    clearNode(out, .text);
            p.doc_start = false;
    out.text = p.scratch[0..@intCast(usize, p.scratch_len)];
    out.depth = currentNodeDepth(p);
    p.state = .text;
    return evOk(.text);
}

fn appendEntityAttr(p: *Parser, bytes: []const u8) XmlError!void {
    if (@intCast(usize, p.val_len) + bytes.len > TEXT_CHUNK) return error.TextTooLong;
    p.val_len = @intCast(u16, @intCast(usize, p.val_len) + bytes.len);
    var j: usize = 0;
    while (j < bytes.len) : (j += 1) {
        try scratchAppendByte(p, bytes[j]);
    }
}

fn finishNamedEntity(p: *Parser, out: *Node) XmlError!EventKind {
    const name: []const u8 = p.carry[0..@intCast(usize, p.carry_len)];
    var ch: [1]u8 = undefined;
    if (eqBytes(name, "lt")) {
        ch[0] = '<';
    } else if (eqBytes(name, "gt")) {
        ch[0] = '>';
    } else if (eqBytes(name, "amp")) {
        ch[0] = '&';
    } else if (eqBytes(name, "quot")) {
        ch[0] = '"';
    } else if (eqBytes(name, "apos")) {
        ch[0] = '\'';
    } else {
        return error.Malformed;
    }
    const bytes: []const u8 = ch[0..1];
    if (p.ent_in_attr) {
        try appendEntityAttr(p, bytes);
        p.state = .attr_val;
        return evOk(.none);
    }
    return outputEntityText(p, out, bytes);
}

fn finishNumericEntity(p: *Parser, out: *Node) XmlError!EventKind {
    if (p.ent_digits == 0) return error.Malformed;
    if (p.ent_value == 0) return error.Malformed;
    if (!validXmlChar(p.ent_value)) return error.Malformed;
    var enc: [4]u8 = undefined;
    const n = encodeCp(p.ent_value, &enc);
    const bytes: []const u8 = enc[0..@intCast(usize, n)];
    if (p.ent_in_attr) {
        try appendEntityAttr(p, bytes);
        p.state = .attr_val;
        return evOk(.none);
    }
    return outputEntityText(p, out, bytes);
}

fn hEntity(p: *Parser, out: *Node) XmlError!EventKind {
    var b: u8 = 0;
    if (!try consumeByte(p, &b)) {
        if (p.at_eof) return error.Malformed;
        return needMore(p, out);
    }
    if (b == '#') {
        p.ent_is_char = true;
        p.ent_hex = false;
        p.ent_first = true;
        p.ent_digits = 0;
        p.ent_value = 0;
        p.state = .charref;
        return evOk(.none);
    }
    if (!isNameStartAscii(b) and b < 0x80) return error.Malformed;
    if (p.carry_len >= CARRY_BYTES) return error.Malformed;
    const ci: usize = @intCast(usize, p.carry_len);
    p.carry[ci] = b;
    p.carry_len += 1;
    p.state = .entity_name;
    return evOk(.none);
}

fn hEntityName(p: *Parser, out: *Node) XmlError!EventKind {
    var b: u8 = 0;
    if (!try consumeByte(p, &b)) {
        if (p.at_eof) return error.Malformed;
        return needMore(p, out);
    }
    if (b == ';') {
        return finishNamedEntity(p, out);
    }
    if (!isNameCharAscii(b) and b != ':' and b < 0x80) return error.Malformed;
    if (p.carry_len >= CARRY_BYTES) return error.Malformed;
    if (b >= 0x80) return error.Malformed;
    const ci: usize = @intCast(usize, p.carry_len);
    p.carry[ci] = b;
    p.carry_len += 1;
    return evOk(.none);
}

fn hCharref(p: *Parser, out: *Node) XmlError!EventKind {
    var b: u8 = 0;
    if (!try consumeByte(p, &b)) {
        if (p.at_eof) return error.Malformed;
        return needMore(p, out);
    }
    if (p.ent_first) {
        if (b == 'x' or b == 'X') {
            p.ent_hex = true;
            p.ent_first = false;
            return evOk(.none);
        }
        p.ent_first = false;
    }
    if (b == ';') {
        return finishNumericEntity(p, out);
    }
    if (p.ent_hex) {
        if (!isHexDigit(b)) return error.Malformed;
        p.ent_value = (p.ent_value << 4) | hexValue(b);
    } else {
        if (!isDecDigit(b)) return error.Malformed;
        p.ent_value = p.ent_value * 10 + @intCast(u32, b - '0');
    }
    if (p.ent_value > 0x10FFFF) return error.Malformed;
    p.ent_digits += 1;
    if (p.ent_digits > 16) return error.Malformed;
    return evOk(.none);
}



fn dispatch(p: *Parser, out: *Node) XmlError!EventKind {
    switch (p.state) {
        .text => return hText(p, out),
        .tag_open => return hTagOpen(p, out),
        .bang => return hBang(p, out),
        .start_name => return hStartName(p, out),
        .attr_ws => return hAttrWs(p, out),
        .attr_name => return hAttrName(p, out),
        .attr_after_name => return hAttrAfterName(p, out),
        .attr_before_val => return hAttrBeforeVal(p, out),
        .attr_val => return hAttrVal(p, out),
        .attr_sep => return hAttrSep(p, out),
        .self_close => return hSelfClose(p, out),
        .end_name => return hEndName(p, out),
        .end_after_name => return hEndAfterName(p, out),
        .comment => return hComment(p, out),
        .cdata => return hCdata(p, out),
        .pi => return hPi(p, out),
        .doctype => return hDoctype(p, out),
        .entity => return hEntity(p, out),
        .entity_name => return hEntityName(p, out),
        .charref => return hCharref(p, out),
        else => return error.Malformed,
    }
}

fn step(p: *Parser, out: *Node) EventKind {
    if (p.err_code != ERR_NONE) {
        clearNode(out, .malformed);
        return .malformed;
    }
    if (p.eof_done) {
        clearNode(out, .eof);
        return .eof;
    }
    while (true) {
        const ev = dispatch(p, out) catch |e| return fail(p, out, e);
        if (ev != .none) return ev;
    }
    return .malformed;
}

fn detectBom(p: *Parser, out: *Node) XmlError!EventKind {
    if (p.bom_len == 0) {
        if (p.in_pos >= p.in_data.len) {
            if (p.at_eof) {
                p.bom_kind = 2;
                return evOk(.none);
            }
            return needMore(p, out);
        }
        const b0 = p.in_data[p.in_pos];
        if (b0 != 0xEF and b0 != 0xFF and b0 != 0xFE and b0 != 0x00) {
            p.bom_kind = 2;
            return evOk(.none);
        }
        p.in_pos += 1;
        p.bom[0] = b0;
        p.bom_len = 1;
    }
    const c0 = p.bom[0];
    if (c0 == 0xFF) {
        while (p.bom_len < 2) {
            if (p.in_pos >= p.in_data.len) {
                if (p.at_eof) return error.BadUtf8;
                return needMore(p, out);
            }
            const b = p.in_data[p.in_pos];
            p.in_pos += 1;
            p.bom[@intCast(usize, p.bom_len)] = b;
            p.bom_len += 1;
        }
        if (p.bom[1] == 0xFE) return error.UnsupportedEncoding;
        return error.BadUtf8;
    }
    if (c0 == 0xFE) {
        while (p.bom_len < 2) {
            if (p.in_pos >= p.in_data.len) {
                if (p.at_eof) return error.BadUtf8;
                return needMore(p, out);
            }
            const b = p.in_data[p.in_pos];
            p.in_pos += 1;
            p.bom[@intCast(usize, p.bom_len)] = b;
            p.bom_len += 1;
        }
        if (p.bom[1] == 0xFF) return error.UnsupportedEncoding;
        return error.BadUtf8;
    }
    if (c0 == 0x00) {
        while (p.bom_len < 4) {
            if (p.in_pos >= p.in_data.len) {
                if (p.at_eof) return error.BadUtf8;
                return needMore(p, out);
            }
            const b = p.in_data[p.in_pos];
            p.in_pos += 1;
            p.bom[@intCast(usize, p.bom_len)] = b;
            p.bom_len += 1;
            if (p.bom_len == 2 and p.bom[1] != 0x00) return error.Malformed;
            if (p.bom_len == 3 and p.bom[2] != 0xFE) return error.Malformed;
        }
        if (p.bom[3] == 0xFF) return error.UnsupportedEncoding;
        return error.Malformed;
    }
    while (p.bom_len < 3) {
        if (p.in_pos >= p.in_data.len) {
            if (p.at_eof) return error.BadUtf8;
            return needMore(p, out);
        }
        const b = p.in_data[p.in_pos];
        p.in_pos += 1;
        p.bom[@intCast(usize, p.bom_len)] = b;
        p.bom_len += 1;
        if (p.bom_len == 2 and p.bom[1] != 0xBB) {
            if (p.bom[1] >= 0x80 and p.bom[1] <= 0xBF) return error.Malformed;
            return error.BadUtf8;
        }
        if (p.bom_len == 3 and p.bom[2] != 0xBF) {
            if (p.bom[2] >= 0x80 and p.bom[2] <= 0xBF) return error.Malformed;
            if (p.bom[2] >= 0xC0) return error.Malformed;
            return error.BadUtf8;
        }
    }
    p.has_utf8_bom = true;
    p.encoding = .utf8;
    p.bom_kind = 2;
    return evOk(.none);
}

pub fn feed(p: *Parser, chunk: []const u8, out: *Node) EventKind {
    if (p.err_code != ERR_NONE) {
        clearNode(out, .malformed);
        return .malformed;
    }
    if (p.eof_done) {
        clearNode(out, .eof);
        return .eof;
    }
    if (chunk.len > 0) {
        p.in_data = chunk;
        p.in_pos = 0;
    }
    if (p.bom_kind == 0) {
        const b = detectBom(p, out) catch |e| return fail(p, out, e);
        if (b != .none) return b;
    }
    return step(p, out);
}

pub fn finish(p: *Parser, out: *Node) EventKind {
    if (p.err_code != ERR_NONE) {
        clearNode(out, .malformed);
        return .malformed;
    }
    if (p.eof_done) {
        clearNode(out, .eof);
        return .eof;
    }
    p.at_eof = true;
    if (p.bom_kind == 0) {
        const b = detectBom(p, out) catch |e| return fail(p, out, e);
        if (b != .none) return b;

    }
    return step(p, out);
}

fn decodeEntitiesPass(src: []const u8, out_buf: []u8, fill: bool, olen_out: *usize) XmlError!void {
    var olen: usize = 0;
    var i: usize = 0;
    while (i < src.len) {
        const c = src[i];
        if (c != '&') {
            if (olen >= TEXT_CHUNK) return error.TextTooLong;
            if (fill) out_buf[olen] = c;
            olen += 1;
            i += 1;
            continue;
        }
        i += 1;
        if (i >= src.len) return error.Malformed;
        if (src[i] == '#') {
            i += 1;
            var hex = false;
            if (i < src.len and (src[i] == 'x' or src[i] == 'X')) {
                hex = true;
                i += 1;
            }
            var digits: usize = 0;
            var val: u32 = 0;
            while (i < src.len and src[i] != ';') : (i += 1) {
                const d = src[i];
                if (hex) {
                    if (!isHexDigit(d)) return error.Malformed;
                    val = (val << 4) | hexValue(d);
                } else {
                    if (!isDecDigit(d)) return error.Malformed;
                    val = val * 10 + @intCast(u32, d - '0');
                }
                if (val > 0x10FFFF) return error.Malformed;
                digits += 1;
                if (digits > 16) return error.Malformed;
            }
            if (i >= src.len or digits == 0) return error.Malformed;
            i += 1;
            if (val == 0 or !validXmlChar(val)) return error.Malformed;
            var enc: [4]u8 = undefined;
            const n = encodeCp(val, &enc);
            if (olen + @intCast(usize, n) > TEXT_CHUNK) return error.TextTooLong;
            if (fill) {
                var k: usize = 0;
                while (k < @intCast(usize, n)) : (k += 1) {
                    out_buf[olen] = enc[k];
                    olen += 1;
                }
            } else {
                olen += @intCast(usize, n);
            }
            continue;
        }
        const name_start = i;
        while (i < src.len and src[i] != ';') : (i += 1) {}
        if (i >= src.len) return error.Malformed;
        const name = src[name_start..i];
        i += 1;
        if (olen >= TEXT_CHUNK) return error.TextTooLong;
        var ch: u8 = 0;
        if (eqBytes(name, "lt")) {
            ch = '<';
        } else if (eqBytes(name, "gt")) {
            ch = '>';
        } else if (eqBytes(name, "amp")) {
            ch = '&';
        } else if (eqBytes(name, "quot")) {
            ch = '"';
        } else if (eqBytes(name, "apos")) {
            ch = '\'';
        } else {
            return error.Malformed;
        }
        if (fill) out_buf[olen] = ch;
        olen += 1;
    }
    olen_out.* = olen;
    return;
}

pub fn decodeEntities(arena: *std_arena.Arena, src: []const u8) XmlError![]u8 {
    if (!validateUtf8(src)) return error.BadUtf8;
    var empty_buf: [0]u8 = undefined;
    var need: usize = 0;
    try decodeEntitiesPass(src, empty_buf[0..], false, &need);
    const raw = std_arena.alloc(arena, need) catch return error.OutOfMemory;
    var out_buf: []u8 = raw[0..need];
    try decodeEntitiesPass(src, out_buf, true, &need);
    return out_buf[0..need];
}
