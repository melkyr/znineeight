// std_ipp.zig — Z98 std lib L5: pure IPP 1.1 codec (P5-M4D design §6.8).
//
// Pure codec: caller-provided buffers, fixed arrays, no allocation, no sockets,
// no app state. `sf/src/std.zig` is NOT modified (L5 modules are imported by
// path).
//
//   ippEncode(out, operation, request_id, attrs) ?usize
//       write an IPP 1.1 request: 8-byte header (version 1.1, operation-id,
//       request-id), one group delimiter per group change, every attribute,
//       then end-of-attributes (0x03). Returns the bytes written, or null for
//       request_id == 0, an invalid group, a name/value over 65535 bytes, or a
//       short output buffer.
//   ippDecode(src, resp, attrs) ?usize
//       parse a complete IPP response into the caller's Attr array. Names and
//       values alias src. Returns the consumed byte count (== src.len, because
//       trailing bytes are rejected) and sets resp.attrs to the used prefix of
//       the caller's array, or null for a truncated/invalid/trailing response
//       or an attribute array that is too small.
//
// Header and 16-bit name/value lengths are big-endian. The caller supplies a
// nonzero request-id (the app increments it per connection) and places
// `attributes-charset` and `attributes-natural-language` first in the operation
// group. The encoder preserves attribute order verbatim; the decoder surfaces
// unknown value tags as zero-copy slices.

pub const version_major: u8 = 1;
pub const version_minor: u8 = 1;

pub const group_operation: u8 = 0x01;
pub const group_job: u8 = 0x02;
pub const group_end: u8 = 0x03;
pub const group_printer: u8 = 0x04;
pub const group_unsupported: u8 = 0x05;

pub const tag_integer: u8 = 0x21;
pub const tag_boolean: u8 = 0x22;
pub const tag_enum: u8 = 0x23;
pub const tag_octet_string: u8 = 0x30;
pub const tag_range_of_integer: u8 = 0x33;
pub const tag_text_without_language: u8 = 0x41;
pub const tag_name_without_language: u8 = 0x42;
pub const tag_keyword: u8 = 0x44;
pub const tag_uri: u8 = 0x45;
pub const tag_charset: u8 = 0x47;
pub const tag_natural_language: u8 = 0x48;
pub const tag_mime_media_type: u8 = 0x49;

pub const op_print_job: u16 = 0x0002;
pub const op_validate_job: u16 = 0x0004;
pub const op_create_job: u16 = 0x0005;
pub const op_send_document: u16 = 0x0006;
pub const op_cancel_job: u16 = 0x0008;
pub const op_get_job_attributes: u16 = 0x0009;
pub const op_get_jobs: u16 = 0x000A;
pub const op_get_printer_attributes: u16 = 0x000B;
pub const op_cups_get_printers: u16 = 0x4002;

pub const Attr = struct {
    group: u8,
    name: []const u8,
    value_tag: u8,
    value: []const u8,
};

pub const IppResponse = struct {
    major: u8,
    minor: u8,
    status: u16,
    request_id: u32,
    attrs: []Attr,
};

fn validGroup(tag: u8) bool {
    return tag == group_operation or tag == group_job or
        tag == group_printer or tag == group_unsupported;
}

fn readU16(src: []const u8, off: usize) u16 {
    return (@intCast(u16, src[off]) << 8) | @intCast(u16, src[off + 1]);
}

fn readU32(src: []const u8, off: usize) u32 {
    return (@intCast(u32, src[off]) << 24) |
        (@intCast(u32, src[off + 1]) << 16) |
        (@intCast(u32, src[off + 2]) << 8) |
        @intCast(u32, src[off + 3]);
}

fn writeU16(out: []u8, off: usize, v: u16) void {
    out[off] = @intCast(u8, v >> 8);
    out[off + 1] = @intCast(u8, v & 0xFF);
}

fn writeU32(out: []u8, off: usize, v: u32) void {
    out[off] = @intCast(u8, v >> 24);
    out[off + 1] = @intCast(u8, (v >> 16) & 0xFF);
    out[off + 2] = @intCast(u8, (v >> 8) & 0xFF);
    out[off + 3] = @intCast(u8, v & 0xFF);
}

fn copyBytes(dst: []u8, doff: usize, src: []const u8) void {
    var i: usize = 0;
    while (i < src.len) : (i += 1) dst[doff + i] = src[i];
}

fn roomFor(src: []const u8, pos: usize, need: usize) bool {
    if (pos > src.len) return false;
    return need <= src.len - pos;
}

fn nameEq(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (a[i] != b[i]) return false;
    }
    return true;
}

pub fn ippEncode(out: []u8, operation: u16, request_id: u32, attrs: []const Attr) ?usize {
    if (request_id == 0) return null;
    if (out.len < 8) return null;
    if (attrs.len < 2) return null;
    if (attrs[0].group != attrs[1].group) return null;
    if (!nameEq(attrs[0].name, "attributes-charset")) return null;
    if (!nameEq(attrs[1].name, "attributes-natural-language")) return null;

    out[0] = version_major;
    out[1] = version_minor;
    writeU16(out, 2, operation);
    writeU32(out, 4, request_id);

    var pos: usize = 8;
    var current_group: u8 = 0;
    var i: usize = 0;
    while (i < attrs.len) : (i += 1) {
        const a = attrs[i];
        if (!validGroup(a.group)) return null;
        if (a.name.len > 65535 or a.value.len > 65535) return null;

        if (a.group != current_group) {
            if (pos + 1 > out.len) return null;
            out[pos] = a.group;
            pos += 1;
            current_group = a.group;
        }

        if (pos + 3 > out.len) return null;
        out[pos] = a.value_tag;
        writeU16(out, pos + 1, @intCast(u16, a.name.len));
        pos += 3;

        if (a.name.len > out.len - pos) return null;
        copyBytes(out, pos, a.name);
        pos += a.name.len;

        if (pos + 2 > out.len) return null;
        writeU16(out, pos, @intCast(u16, a.value.len));
        pos += 2;

        if (a.value.len > out.len - pos) return null;
        copyBytes(out, pos, a.value);
        pos += a.value.len;
    }

    if (pos + 1 > out.len) return null;
    out[pos] = group_end;
    pos += 1;
    return pos;
}

pub fn ippDecode(src: []const u8, resp: *IppResponse, attrs: []Attr) ?usize {
    resp.major = 0;
    resp.minor = 0;
    resp.status = 0;
    resp.request_id = 0;
    resp.attrs = attrs[0..0];

    if (src.len < 8) return null;
    resp.major = src[0];
    resp.minor = src[1];
    resp.status = readU16(src, 2);
    resp.request_id = readU32(src, 4);

    var pos: usize = 8;
    var group: u8 = 0;
    var count: usize = 0;
    var saw_end: bool = false;

    while (pos < src.len) {
        const tag = src[pos];

        if (tag == group_end) {
            pos += 1;
            saw_end = true;
            break;
        }

        if (tag == group_operation or tag == group_job or
            tag == group_printer or tag == group_unsupported)
        {
            group = tag;
            pos += 1;
            continue;
        }

        if (group == 0) return null;
        if (tag < 0x10) return null;
        if (!roomFor(src, pos, 3)) return null;

        const value_tag = src[pos];
        const name_len: usize = @intCast(usize, readU16(src, pos + 1));
        pos += 3;
        if (!roomFor(src, pos, name_len)) return null;
        const name: []const u8 = src[pos .. pos + name_len];
        pos += name_len;

        if (!roomFor(src, pos, 2)) return null;
        const value_len: usize = @intCast(usize, readU16(src, pos));
        pos += 2;
        if (!roomFor(src, pos, value_len)) return null;
        const value: []const u8 = src[pos .. pos + value_len];
        pos += value_len;

        if (count >= attrs.len) return null;
        attrs[count] = Attr{
            .group = group,
            .name = name,
            .value_tag = value_tag,
            .value = value,
        };
        count += 1;
    }

    if (!saw_end) return null;
    if (pos != src.len) return null;

    resp.attrs = attrs[0..count];
    return pos;
}
