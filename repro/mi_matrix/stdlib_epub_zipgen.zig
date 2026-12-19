// stdlib_epub_zipgen.zig — deterministic PKZIP builder for stdlib_epub fixtures.
//
// Locally authored fixture helper (no host zip/compression tool). Writes
// stored (method 0), stored-deflate-block (method 8), and fixed-Huffman run
// deflate (method 9, stored as ZIP method 8) entries with fixed timestamps and
// CRC-32 from std_crypto. Used only by repro fixtures.
const crypto = @import("std_crypto.zig");

pub const Entry = struct {
    name: []const u8,
    data: []const u8,
    method: u16,
};

fn put16(out: []u8, at: usize, v: u16) void {
    out[at] = @intCast(u8, v & 255);
    out[at + 1] = @intCast(u8, (v >> 8) & 255);
}

fn put32(out: []u8, at: usize, v: u32) void {
    out[at] = @intCast(u8, v & 255);
    out[at + 1] = @intCast(u8, (v >> 8) & 255);
    out[at + 2] = @intCast(u8, (v >> 16) & 255);
    out[at + 3] = @intCast(u8, (v >> 24) & 255);
}

fn deflateLen(n: usize) usize {
    if (n == 0) return 5;
    const blocks: usize = (n + 65534) / 65535;
    return n + blocks * 5;
}

fn writeDeflate(out: []u8, at: usize, data: []const u8) usize {
    var pos: usize = at;
    if (data.len == 0) {
        out[pos] = 0x01;
        put16(out, pos + 1, 0);
        put16(out, pos + 3, 0xFFFF);
        return pos + 5;
    }
    var off: usize = 0;
    while (off < data.len) {
        const remain = data.len - off;
        const chunk: usize = if (remain > 65535) 65535 else remain;
        const final = (off + chunk >= data.len);
        out[pos] = if (final) 0x01 else 0x00;
        pos += 1;
        put16(out, pos, @intCast(u16, chunk));
        pos += 2;
        put16(out, pos, @intCast(u16, 65535 - chunk));
        pos += 2;
        var k: usize = 0;
        while (k < chunk) : (k += 1) {
            out[pos + k] = data[off + k];
        }
        pos += chunk;
        off += chunk;
    }
    return pos;
}

const FixedBits = struct {
    out: []u8,
    pos: usize,
    cur: u8,
    nbits: u8,
};

fn fixedPutBit(bw: *FixedBits, bit: u32) void {
    if ((bit & 1) != 0) bw.cur |= (@intCast(u8, 1) << bw.nbits);
    bw.nbits += 1;
    if (bw.nbits == 8) {
        bw.out[bw.pos] = bw.cur;
        bw.pos += 1;
        bw.cur = 0;
        bw.nbits = 0;
    }
}

fn fixedPutBits(bw: *FixedBits, code: u32, len: u8) void {
    var i: u8 = 0;
    while (i < len) : (i += 1) {
        const shift: u8 = len - 1 - i;
        fixedPutBit(bw, (code >> @intCast(u32, shift)) & 1);
    }
}

fn fixedPutLit(bw: *FixedBits, b: u8) void {
    if (b <= 143) {
        fixedPutBits(bw, @intCast(u32, 0x30) + @intCast(u32, b), 8);
    } else {
        fixedPutBits(bw, @intCast(u32, 0x190) + @intCast(u32, b - 144), 9);
    }
}

fn fixedRun258(data: []const u8, i: usize) bool {
    if (i == 0 or data.len - i < 258) return false;
    const prev = data[i - 1];
    var k: usize = 0;
    while (k < 258) : (k += 1) {
        if (data[i + k] != prev) return false;
    }
    return true;
}

fn fixedDeflateLen(data: []const u8) usize {
    var bits: usize = 3 + 7;
    var i: usize = 0;
    while (i < data.len) {
        if (fixedRun258(data, i)) {
            bits += 8 + 5;
            i += 258;
        } else {
            bits += if (data[i] <= 143) 8 else 9;
            i += 1;
        }
    }
    return (bits + 7) / 8;
}

fn writeFixedDeflate(out: []u8, at: usize, data: []const u8) usize {
    var bw = FixedBits{ .out = out, .pos = at, .cur = 0, .nbits = 0 };
    fixedPutBit(&bw, 1);
    fixedPutBit(&bw, 1);
    fixedPutBit(&bw, 0);
    var i: usize = 0;
    while (i < data.len) {
        if (fixedRun258(data, i)) {
            fixedPutBits(&bw, 0xC5, 8);
            fixedPutBits(&bw, 0, 5);
            i += 258;
        } else {
            fixedPutLit(&bw, data[i]);
            i += 1;
        }
    }
    fixedPutBits(&bw, 0, 7);
    if (bw.nbits != 0) {
        bw.out[bw.pos] = bw.cur;
        bw.pos += 1;
    }
    return bw.pos;
}

fn zipMethod(method: u16) u16 {
    if (method == 8 or method == 9) return 8;
    return method;
}

fn zipCsize(e: Entry) usize {
    if (e.method == 8) return deflateLen(e.data.len);
    if (e.method == 9) return fixedDeflateLen(e.data);
    return e.data.len;
}

pub fn build(out: []u8, entries: []const Entry) usize {
    var at: usize = 0;
    var offsets: [2060]u32 = undefined;
    if (entries.len > offsets.len) @panic("zipgen too many entries");
    var i: usize = 0;
    while (i < entries.len) : (i += 1) {
        const e = entries[i];
        offsets[i] = @intCast(u32, at);
        const csize: usize = zipCsize(e);
        const crc = crypto.crc32(e.data);
        put32(out, at, 0x04034B50);
        put16(out, at + 4, 20);
        put16(out, at + 6, 0);
        put16(out, at + 8, zipMethod(e.method));
        put16(out, at + 10, 0);
        put16(out, at + 12, 0);
        put32(out, at + 14, crc);
        put32(out, at + 18, @intCast(u32, csize));
        put32(out, at + 22, @intCast(u32, e.data.len));
        put16(out, at + 26, @intCast(u16, e.name.len));
        put16(out, at + 28, 0);
        at += 30;
        var j: usize = 0;
        while (j < e.name.len) : (j += 1) {
            out[at + j] = e.name[j];
        }
        at += e.name.len;
        if (e.method == 8) {
            at = writeDeflate(out, at, e.data);
        } else if (e.method == 9) {
            at = writeFixedDeflate(out, at, e.data);
        } else {
            j = 0;
            while (j < e.data.len) : (j += 1) {
                out[at + j] = e.data[j];
            }
            at += e.data.len;
        }
    }
    const cd_start = at;
    i = 0;
    while (i < entries.len) : (i += 1) {
        const e = entries[i];
        const csize: usize = zipCsize(e);
        const crc = crypto.crc32(e.data);
        put32(out, at, 0x02014B50);
        put16(out, at + 4, 20);
        put16(out, at + 6, 20);
        put16(out, at + 8, 0);
        put16(out, at + 10, zipMethod(e.method));
        put16(out, at + 12, 0);
        put16(out, at + 14, 0);
        put32(out, at + 16, crc);
        put32(out, at + 20, @intCast(u32, csize));
        put32(out, at + 24, @intCast(u32, e.data.len));
        put16(out, at + 28, @intCast(u16, e.name.len));
        put16(out, at + 30, 0);
        put16(out, at + 32, 0);
        put16(out, at + 34, 0);
        put16(out, at + 36, 0);
        put32(out, at + 38, 0);
        put32(out, at + 42, offsets[i]);
        at += 46;
        var j: usize = 0;
        while (j < e.name.len) : (j += 1) {
            out[at + j] = e.name[j];
        }
        at += e.name.len;
    }
    const cd_size = at - cd_start;
    put32(out, at, 0x06054B50);
    put16(out, at + 4, 0);
    put16(out, at + 6, 0);
    put16(out, at + 8, @intCast(u16, entries.len));
    put16(out, at + 10, @intCast(u16, entries.len));
    put32(out, at + 12, @intCast(u32, cd_size));
    put32(out, at + 16, @intCast(u32, cd_start));
    put16(out, at + 20, 0);
    return at + 22;
}

fn decName(name: []u8, v: usize) void {
    var n = v;
    var i: usize = 0;
    var tmp: [16]u8 = undefined;
    if (n == 0) {
        tmp[i] = '0';
        i += 1;
    } else {
        while (n > 0) {
            tmp[i] = @intCast(u8, '0' + (n % 10));
            i += 1;
            n = n / 10;
        }
    }
    var j: usize = 0;
    while (j < i) : (j += 1) {
        name[j] = tmp[i - 1 - j];
    }
    name[i] = '.';
    name[i + 1] = 't';
    name[i + 2] = 'x';
    name[i + 3] = 't';
}

pub fn buildMany(out: []u8, count: usize) usize {
    var names: [2060][16]u8 = undefined;
    var offsets: [2060]u32 = undefined;
    if (count > offsets.len) @panic("zipgen many");
    var at: usize = 0;
    var i: usize = 0;
    while (i < count) : (i += 1) {
        var k: usize = 0;
        while (k < 16) : (k += 1) names[i][k] = 0;
        decName(names[i][0..], i);
    }
    i = 0;
    while (i < count) : (i += 1) {
        offsets[i] = @intCast(u32, at);
        var nlen: usize = 0;
        while (nlen < 16 and names[i][nlen] != 0) : (nlen += 1) {}
        put32(out, at, 0x04034B50);
        put16(out, at + 4, 20);
        put16(out, at + 6, 0);
        put16(out, at + 8, 0);
        put16(out, at + 10, 0);
        put16(out, at + 12, 0);
        put32(out, at + 14, 0);
        put32(out, at + 18, 0);
        put32(out, at + 22, 0);
        put16(out, at + 26, @intCast(u16, nlen));
        put16(out, at + 28, 0);
        at += 30;
        var j: usize = 0;
        while (j < nlen) : (j += 1) out[at + j] = names[i][j];
        at += nlen;
    }
    const cd_start = at;
    i = 0;
    while (i < count) : (i += 1) {
        var nlen: usize = 0;
        while (nlen < 16 and names[i][nlen] != 0) : (nlen += 1) {}
        put32(out, at, 0x02014B50);
        put16(out, at + 4, 20);
        put16(out, at + 6, 20);
        put16(out, at + 8, 0);
        put16(out, at + 10, 0);
        put16(out, at + 12, 0);
        put16(out, at + 14, 0);
        put32(out, at + 16, 0);
        put32(out, at + 20, 0);
        put32(out, at + 24, 0);
        put16(out, at + 28, @intCast(u16, nlen));
        put16(out, at + 30, 0);
        put16(out, at + 32, 0);
        put16(out, at + 34, 0);
        put16(out, at + 36, 0);
        put32(out, at + 38, 0);
        put32(out, at + 42, offsets[i]);
        at += 46;
        var j: usize = 0;
        while (j < nlen) : (j += 1) out[at + j] = names[i][j];
        at += nlen;
    }
    const cd_size = at - cd_start;
    put32(out, at, 0x06054B50);
    put16(out, at + 4, 0);
    put16(out, at + 6, 0);
    put16(out, at + 8, @intCast(u16, count));
    put16(out, at + 10, @intCast(u16, count));
    put32(out, at + 12, @intCast(u32, cd_size));
    put32(out, at + 16, @intCast(u32, cd_start));
    put16(out, at + 20, 0);
    return at + 22;
}
