// std_endian.zig — Z98 std lib: shared byte-order, byte-equality, and strict
// lowercase hex helpers.
//
// Offsets are unchecked and caller-validated: every get/put assumes the caller
// has already ensured `off + width <= p.len` (the wrappers in std_buf/std_file/
// std_wireguard and the framed codecs in std_state/std_upload validate first).
// parseHex8 is deliberately strict lowercase-only ([0-9a-f], exactly 8 digits
// for the state hash field) and does not reuse case-insensitive std_hex rules.

pub fn getU16LE(p: []const u8, off: usize) u16 {
    return @intCast(u16, p[off]) |
        (@intCast(u16, p[off + 1]) << 8);
}

pub fn getU16BE(p: []const u8, off: usize) u16 {
    return (@intCast(u16, p[off]) << 8) |
        @intCast(u16, p[off + 1]);
}

pub fn getU32LE(p: []const u8, off: usize) u32 {
    return @intCast(u32, p[off]) |
        (@intCast(u32, p[off + 1]) << 8) |
        (@intCast(u32, p[off + 2]) << 16) |
        (@intCast(u32, p[off + 3]) << 24);
}

pub fn getU32BE(p: []const u8, off: usize) u32 {
    return (@intCast(u32, p[off]) << 24) |
        (@intCast(u32, p[off + 1]) << 16) |
        (@intCast(u32, p[off + 2]) << 8) |
        @intCast(u32, p[off + 3]);
}

pub fn getU64LE(p: []const u8, off: usize) u64 {
    return @intCast(u64, p[off]) |
        (@intCast(u64, p[off + 1]) << 8) |
        (@intCast(u64, p[off + 2]) << 16) |
        (@intCast(u64, p[off + 3]) << 24) |
        (@intCast(u64, p[off + 4]) << 32) |
        (@intCast(u64, p[off + 5]) << 40) |
        (@intCast(u64, p[off + 6]) << 48) |
        (@intCast(u64, p[off + 7]) << 56);
}

pub fn getU64BE(p: []const u8, off: usize) u64 {
    return (@intCast(u64, p[off]) << 56) |
        (@intCast(u64, p[off + 1]) << 48) |
        (@intCast(u64, p[off + 2]) << 40) |
        (@intCast(u64, p[off + 3]) << 32) |
        (@intCast(u64, p[off + 4]) << 24) |
        (@intCast(u64, p[off + 5]) << 16) |
        (@intCast(u64, p[off + 6]) << 8) |
        @intCast(u64, p[off + 7]);
}

pub fn putU16LE(p: []u8, off: usize, v: u16) void {
    p[off] = @intCast(u8, v & 0xFF);
    p[off + 1] = @intCast(u8, v >> 8);
}

pub fn putU16BE(p: []u8, off: usize, v: u16) void {
    p[off] = @intCast(u8, v >> 8);
    p[off + 1] = @intCast(u8, v & 0xFF);
}

pub fn putU32LE(p: []u8, off: usize, v: u32) void {
    p[off] = @intCast(u8, v & 0xFF);
    p[off + 1] = @intCast(u8, (v >> 8) & 0xFF);
    p[off + 2] = @intCast(u8, (v >> 16) & 0xFF);
    p[off + 3] = @intCast(u8, v >> 24);
}

pub fn putU32BE(p: []u8, off: usize, v: u32) void {
    p[off] = @intCast(u8, v >> 24);
    p[off + 1] = @intCast(u8, (v >> 16) & 0xFF);
    p[off + 2] = @intCast(u8, (v >> 8) & 0xFF);
    p[off + 3] = @intCast(u8, v & 0xFF);
}

pub fn putU64LE(p: []u8, off: usize, v: u64) void {
    p[off] = @intCast(u8, v & 0xFF);
    p[off + 1] = @intCast(u8, (v >> 8) & 0xFF);
    p[off + 2] = @intCast(u8, (v >> 16) & 0xFF);
    p[off + 3] = @intCast(u8, (v >> 24) & 0xFF);
    p[off + 4] = @intCast(u8, (v >> 32) & 0xFF);
    p[off + 5] = @intCast(u8, (v >> 40) & 0xFF);
    p[off + 6] = @intCast(u8, (v >> 48) & 0xFF);
    p[off + 7] = @intCast(u8, v >> 56);
}

pub fn putU64BE(p: []u8, off: usize, v: u64) void {
    p[off] = @intCast(u8, v >> 56);
    p[off + 1] = @intCast(u8, (v >> 48) & 0xFF);
    p[off + 2] = @intCast(u8, (v >> 40) & 0xFF);
    p[off + 3] = @intCast(u8, (v >> 32) & 0xFF);
    p[off + 4] = @intCast(u8, (v >> 24) & 0xFF);
    p[off + 5] = @intCast(u8, (v >> 16) & 0xFF);
    p[off + 6] = @intCast(u8, (v >> 8) & 0xFF);
    p[off + 7] = @intCast(u8, v & 0xFF);
}

pub fn eqBytes(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var diff: u8 = 0;
    var i: usize = 0;
    while (i < a.len) : (i += 1) diff |= a[i] ^ b[i];
    return diff == 0;
}

pub fn hex8(out: []u8, v: u32) void {
    var shift: u32 = 28;
    var i: usize = 0;
    while (i < 8) : (i += 1) {
        var nib: u32 = (v >> shift) & 0xF;
        if (nib < 10) {
            out[i] = @intCast(u8, '0' + nib);
        } else {
            out[i] = @intCast(u8, 'a' + (nib - 10));
        }
        if (i < 7) shift -= 4;
    }
}

fn lowerHexVal(c: u8) ?u8 {
    if (c >= '0' and c <= '9') return c - '0';
    if (c >= 'a' and c <= 'f') return c - 'a' + 10;
    return null;
}

pub fn parseHex8(bytes: []const u8) ?u32 {
    if (bytes.len != 8) return null;
    var v: u32 = 0;
    var i: usize = 0;
    while (i < 8) : (i += 1) {
        const hv = lowerHexVal(bytes[i]) orelse return null;
        v = (v << 4) | @intCast(u32, hv);
    }
    return v;
}
