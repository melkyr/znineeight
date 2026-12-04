// std_qr.zig — Z98 std lib L5: QR Code Model 2 encoder (M1 spec §8.6).
//
// Contract: no allocation | errors TooLong only for payloads >53 bytes |
// coroutine no.  Byte mode, versions 1-3, ECC L, one Reed-Solomon block per
// version (GF(256), primitive polynomial 0x11D), Model 2 placement, all eight
// masks scored with penalty rules 1-4, BCH(15,5) format info XOR 0x5412.
// No version information is needed below version 7.
//
// renderCells writes (size + 8) x (size + 8) cells (0/1) including the
// 4-module quiet zone; renderMono writes the same grid at `scale` pixels per
// module as 0/255 bytes.  Callers provide a row `stride` in bytes.

pub const QrError = error{ TooLong, UnsupportedVersion, OutOfMemory };

pub const QrCode = struct {
    version: u8,
    size: u8,
    mask: u8,
    mask_scores: [8]u32,
    modules: [29][29]u8,
};

const CELLS: usize = 841;

fn cell(y: usize, x: usize) usize {
    return y * 29 + x;
}

fn versionForLength(len: usize) u8 {
    if (len <= 17) return 1;
    if (len <= 32) return 2;
    if (len <= 53) return 3;
    return 0;
}

fn dataCodewords(version: u8) usize {
    if (version == 1) return 19;
    if (version == 2) return 34;
    return 55;
}

fn eccCodewords(version: u8) usize {
    if (version == 1) return 7;
    if (version == 2) return 10;
    return 15;
}

fn sizeForVersion(version: u8) usize {
    return @intCast(usize, @intCast(u8, 4 * version + 17));
}

fn zeroCells(m: []u8) void {
    var i: usize = 0;
    while (i < m.len) : (i += 1) m[i] = 0;
}

fn zeroBytes(buf: []u8) void {
    var i: usize = 0;
    while (i < buf.len) : (i += 1) buf[i] = 0;
}

// --- byte-mode bit stream and Reed-Solomon ---------------------------------

fn setBit(buf: *[56]u8, pos: usize, bit: u8) void {
    if (bit == 0) return;
    const one: u32 = 1;
    const mask: u32 = one << @intCast(u32, 7 - (pos & 7));
    const idx = pos >> 3;
    buf[idx] = buf[idx] | @intCast(u8, mask);
}

fn putValue(buf: *[56]u8, pos: *usize, value: u32, nbits: usize) void {
    var i: usize = 0;
    while (i < nbits) : (i += 1) {
        const sh: u32 = @intCast(u32, nbits - 1 - i);
        const bit: u8 = @intCast(u8, (value >> sh) & 1);
        setBit(buf, pos.*, bit);
        pos.* += 1;
    }
}

fn gfInit(exp: *[512]u8, log: *[256]u8) void {
    var x: u16 = 1;
    var i: usize = 0;
    while (i < 255) : (i += 1) {
        exp[i] = @intCast(u8, x);
        log[@intCast(usize, x)] = @intCast(u8, i);
        x = x << 1;
        if ((x & 0x100) != 0) x = x ^ 0x11D;
    }
    i = 255;
    while (i < 512) : (i += 1) exp[i] = exp[i - 255];
}

fn gfMul(a: u8, b: u8, exp: []const u8, log: []const u8) u8 {
    if (a == 0 or b == 0) return 0;
    const s: usize = @intCast(usize, log[@intCast(usize, a)]) +
        @intCast(usize, log[@intCast(usize, b)]);
    return exp[s];
}

fn buildEcc(codewords: *[70]u8, data_len: usize, ecc_len: usize) void {
    var exp: [512]u8 = undefined;
    var log: [256]u8 = undefined;
    zeroBytes(exp[0..]);
    zeroBytes(log[0..]);
    gfInit(&exp, &log);

    var g: [16]u8 = undefined;
    var ng: [16]u8 = undefined;
    zeroBytes(g[0..]);
    zeroBytes(ng[0..]);
    g[0] = 1;
    var glen: usize = 1;

    var r: usize = 0;
    while (r < ecc_len) : (r += 1) {
        const root = exp[r];
        zeroBytes(ng[0..]);
        var i: usize = 0;
        while (i < glen) : (i += 1) {
            ng[i] ^= g[i];
            ng[i + 1] ^= gfMul(g[i], root, exp[0..], log[0..]);
        }
        glen += 1;
        i = 0;
        while (i < glen) : (i += 1) g[i] = ng[i];
    }

    var rem: [16]u8 = undefined;
    zeroBytes(rem[0..]);
    var d: usize = 0;
    while (d < data_len) : (d += 1) {
        const factor = codewords[d] ^ rem[0];
        var j: usize = 0;
        while (j + 1 < ecc_len) : (j += 1) rem[j] = rem[j + 1];
        rem[ecc_len - 1] = 0;
        j = 0;
        while (j < ecc_len) : (j += 1) {
            rem[j] ^= gfMul(g[j + 1], factor, exp[0..], log[0..]);
        }
    }
    d = 0;
    while (d < ecc_len) : (d += 1) codewords[data_len + d] = rem[d];
}

// --- matrix construction (flat 29 x 29 row-major) --------------------------

fn placeFinder(modules: []u8, reserved: []u8, oy: usize, ox: usize) void {
    var y: usize = 0;
    while (y < 7) : (y += 1) {
        var x: usize = 0;
        while (x < 7) : (x += 1) {
            reserved[cell(oy + y, ox + x)] = 1;
            const on = x == 0 or x == 6 or y == 0 or y == 6 or
                (x >= 2 and x <= 4 and y >= 2 and y <= 4);
            modules[cell(oy + y, ox + x)] = if (on) 1 else 0;
        }
    }
}

fn placeAlignment(modules: []u8, reserved: []u8, cy: usize, cx: usize) void {
    var dy: usize = 0;
    while (dy < 5) : (dy += 1) {
        var dx: usize = 0;
        while (dx < 5) : (dx += 1) {
            const y = cy - 2 + dy;
            const x = cx - 2 + dx;
            reserved[cell(y, x)] = 1;
            const on = dx == 0 or dx == 4 or dy == 0 or dy == 4 or
                (dx == 2 and dy == 2);
            modules[cell(y, x)] = if (on) 1 else 0;
        }
    }
}

fn reserveFormat(modules: []u8, reserved: []u8, size: usize) void {
    var i: usize = 0;
    while (i < 8) : (i += 1) {
        reserved[cell(8, size - 1 - i)] = 1;
        if (i < 6) {
            reserved[cell(i, 8)] = 1;
        } else {
            reserved[cell(i + 1, 8)] = 1;
        }
    }
    i = 0;
    while (i < 7) : (i += 1) {
        reserved[cell(size - 7 + i, 8)] = 1;
        if (i == 0) {
            reserved[cell(8, 7)] = 1;
        } else {
            reserved[cell(8, 6 - i)] = 1;
        }
    }
    reserved[cell(size - 8, 8)] = 1;
    modules[cell(size - 8, 8)] = 1;
}

fn buildBase(modules: []u8, reserved: []u8, version: u8) usize {
    zeroCells(modules);
    zeroCells(reserved);
    const size = sizeForVersion(version);

    placeFinder(modules, reserved, 0, 0);
    placeFinder(modules, reserved, 0, size - 7);
    placeFinder(modules, reserved, size - 7, 0);

    var i: usize = 0;
    while (i < 8) : (i += 1) {
        reserved[cell(7, i)] = 1;
        reserved[cell(i, 7)] = 1;
        reserved[cell(7, size - 8 + i)] = 1;
        reserved[cell(i, size - 8)] = 1;
        reserved[cell(size - 8, i)] = 1;
        reserved[cell(size - 8 + i, 7)] = 1;
        modules[cell(7, i)] = 0;
        modules[cell(i, 7)] = 0;
        modules[cell(7, size - 8 + i)] = 0;
        modules[cell(i, size - 8)] = 0;
        modules[cell(size - 8, i)] = 0;
        modules[cell(size - 8 + i, 7)] = 0;
    }

    var t: usize = 8;
    while (t < size - 8) : (t += 1) {
        reserved[cell(6, t)] = 1;
        reserved[cell(t, 6)] = 1;
        const v: u8 = if ((t & 1) == 0) 1 else 0;
        modules[cell(6, t)] = v;
        modules[cell(t, 6)] = v;
    }

    if (version == 2) {
        placeAlignment(modules, reserved, 18, 18);
    } else if (version == 3) {
        placeAlignment(modules, reserved, 22, 22);
    }

    reserveFormat(modules, reserved, size);
    return size;
}

fn placeData(modules: []u8, reserved: []const u8, size: usize,
    codewords: []const u8, total: usize) void {
    var right: i32 = @intCast(i32, size) - 1;
    var bitpos: usize = 0;
    while (right >= 1) : (right -= 2) {
        if (right == 6) right = 5;
        const upward = ((right + 1) & 2) == 0;
        var vert: usize = 0;
        while (vert < size) : (vert += 1) {
            var j: usize = 0;
            while (j < 2) : (j += 1) {
                const x: usize = @intCast(usize, right - @intCast(i32, j));
                const y: usize = if (upward) size - 1 - vert else vert;
                if (reserved[cell(y, x)] == 0) {
                    var v: u8 = 0;
                    if (bitpos < total * 8) {
                        const byte: u32 = @intCast(u32, codewords[bitpos >> 3]);
                        const sh: u32 = @intCast(u32, 7 - (bitpos & 7));
                        const shifted: u32 = byte >> sh;
                        v = @intCast(u8, shifted & 1);
                    }
                    modules[cell(y, x)] = v;
                    bitpos += 1;
                }
            }
        }
    }
}

fn maskApplies(mask: u8, x: usize, y: usize) bool {
    const xi: i32 = @intCast(i32, x);
    const yi: i32 = @intCast(i32, y);
    if (mask == 0) return ((xi + yi) & 1) == 0;
    if (mask == 1) return (yi & 1) == 0;
    if (mask == 2) return (xi % 3) == 0;
    if (mask == 3) return ((xi + yi) % 3) == 0;
    if (mask == 4) return ((yi / 2 + xi / 3) & 1) == 0;
    const p = xi * yi;
    if (mask == 5) return ((p & 1) + (p % 3)) == 0;
    if (mask == 6) return (((p & 1) + (p % 3)) & 1) == 0;
    return (((p % 3) + ((xi + yi) & 1)) & 1) == 0;
}

fn applyMask(base: []const u8, reserved: []const u8, size: usize,
    mask: u8, out: []u8) void {
    var y: usize = 0;
    while (y < size) : (y += 1) {
        var x: usize = 0;
        while (x < size) : (x += 1) {
            var v = base[cell(y, x)];
            if (reserved[cell(y, x)] == 0 and maskApplies(mask, x, y)) v = v ^ 1;
            out[cell(y, x)] = v;
        }
    }
}

fn bitLength(v: u32) u32 {
    var n: u32 = 0;
    var t = v;
    while (t != 0) {
        n += 1;
        t = t >> 1;
    }
    return n;
}

fn formatBits(mask: u8) u16 {
    const one: u32 = 1;
    const data: u32 = (one << 3) | @intCast(u32, mask);
    var d: u32 = data << 10;
    const gen: u32 = 0x537;
    while (true) {
        const bl = bitLength(d);
        if (bl < 11) break;
        const shifted: u32 = gen << @intCast(u32, bl - 11);
        d = d ^ shifted;
    }
    return @intCast(u16, ((data << 10) | d) ^ 0x5412);
}

fn writeFormat(modules: []u8, mask: u8, size: usize) void {
    const fmt = formatBits(mask);
    var i: usize = 0;
    while (i < 8) : (i += 1) {
        const bit: u8 = @intCast(u8, (@intCast(u32, fmt) >> @intCast(u32, i)) & 1);
        modules[cell(8, size - 1 - i)] = bit;
        if (i < 6) {
            modules[cell(i, 8)] = bit;
        } else {
            modules[cell(i + 1, 8)] = bit;
        }
    }
    i = 0;
    while (i < 7) : (i += 1) {
        const bit: u8 = @intCast(u8, (@intCast(u32, fmt) >> @intCast(u32, 8 + i)) & 1);
        modules[cell(size - 7 + i, 8)] = bit;
        if (i == 0) {
            modules[cell(8, 7)] = bit;
        } else {
            modules[cell(8, 6 - i)] = bit;
        }
    }
}

// --- penalty rules 1-4 -----------------------------------------------------

fn runLengths(data: []const u8, n: usize, index: usize, vertical: bool,
    run: *[30]i32) usize {
    const first: u8 = if (vertical) data[cell(0, index)] else data[cell(index, 0)];
    var head: usize = 0;
    if ((first & 1) != 0) {
        run[0] = -1;
        head = 1;
    }
    run[head] = 1;
    var prev = first;
    var i: usize = 1;
    while (i < n) : (i += 1) {
        const cur: u8 = if (vertical) data[cell(i, index)] else data[cell(index, i)];
        if ((cur & 1) != (prev & 1)) {
            head += 1;
            run[head] = 1;
            prev = cur;
        } else {
            run[head] += 1;
        }
    }
    return head + 1;
}

fn calcN1N3(run: *const [30]i32, length: usize) u32 {
    var demerit: u32 = 0;
    var i: usize = 0;
    while (i < length) : (i += 1) {
        const rl = run[i];
        if (rl >= 5) demerit += @intCast(u32, 3 + (rl - 5));
        if ((i & 1) != 0) {
            if (i >= 3 and i < length - 2 and (rl % 3) == 0) {
                const fact = rl / 3;
                if (run[i - 2] == fact and run[i - 1] == fact and
                    run[i + 1] == fact and run[i + 2] == fact) {
                    if (i == 3 or run[i - 3] >= fact * 4) {
                        demerit += 40;
                    } else if (i + 4 >= length or run[i + 3] >= fact * 4) {
                        demerit += 40;
                    }
                }
            }
        }
    }
    return demerit;
}

fn penaltyData(data: []const u8, n: usize) u32 {
    var demerit: u32 = 0;

    var y: usize = 1;
    while (y < n) : (y += 1) {
        var x: usize = 1;
        while (x < n) : (x += 1) {
            const v = data[cell(y, x)];
            if (data[cell(y - 1, x)] == v and data[cell(y, x - 1)] == v and
                data[cell(y - 1, x - 1)] == v) {
                demerit += 3;
            }
        }
    }

    y = 0;
    while (y < n) : (y += 1) {
        var run: [30]i32 = undefined;
        const len = runLengths(data, n, y, false, &run);
        demerit += calcN1N3(&run, len);
    }
    var col: usize = 0;
    while (col < n) : (col += 1) {
        var run: [30]i32 = undefined;
        const len = runLengths(data, n, col, true, &run);
        demerit += calcN1N3(&run, len);
    }

    var dark: u32 = 0;
    y = 0;
    while (y < n) : (y += 1) {
        var x: usize = 0;
        while (x < n) : (x += 1) {
            if ((data[cell(y, x)] & 1) != 0) dark += 1;
        }
    }
    const total: u32 = @intCast(u32, n * n);
    const bratio: u32 = (200 * dark + total) / total / 2;
    const diff: u32 = if (bratio < 50) 50 - bratio else bratio - 50;
    demerit += (diff / 5) * 10;
    return demerit;
}

pub fn penaltyScore(modules: *const [29][29]u8, size: u8) u32 {
    const n: usize = @intCast(usize, size);
    if (n == 0) return 0;
    const raw: [*]const u8 = @ptrCast([*]const u8, modules);
    var data: [841]u8 = undefined;
    var i: usize = 0;
    while (i < CELLS) : (i += 1) data[i] = raw[i];
    return penaltyData(data[0..], n);
}

// --- public encode/render --------------------------------------------------

pub fn encodeBytes(data: []const u8, out: *QrCode) QrError!void {
    const version = versionForLength(data.len);
    if (version == 0) return error.TooLong;

    const dlen = dataCodewords(version);
    const elen = eccCodewords(version);
    const total = dlen + elen;

    var codewords: [70]u8 = undefined;
    zeroBytes(codewords[0..]);
    var bits: [56]u8 = undefined;
    zeroBytes(bits[0..]);

    var pos: usize = 0;
    putValue(&bits, &pos, 4, 4);
    putValue(&bits, &pos, @intCast(u32, data.len), 8);
    var di: usize = 0;
    while (di < data.len) : (di += 1) {
        putValue(&bits, &pos, @intCast(u32, data[di]), 8);
    }
    const capacity = dlen * 8;
    var term = capacity - pos;
    if (term > 4) term = 4;
    pos += term;
    while ((pos & 7) != 0) pos += 1;
    var pad: u8 = 0xEC;
    while (pos < capacity) {
        putValue(&bits, &pos, @intCast(u32, pad), 8);
        if (pad == 0xEC) {
            pad = 0x11;
        } else {
            pad = 0xEC;
        }
    }
    di = 0;
    while (di < dlen) : (di += 1) codewords[di] = bits[di];
    buildEcc(&codewords, dlen, elen);

    var base: [841]u8 = undefined;
    var reserved: [841]u8 = undefined;
    const size = buildBase(base[0..], reserved[0..], version);
    placeData(base[0..], reserved[0..], size, codewords[0..], total);

    var best: [841]u8 = undefined;
    zeroCells(best[0..]);
    var scores: [8]u32 = undefined;
    var best_score: u32 = 0xFFFFFFFF;
    var chosen: u8 = 0;
    var mask: u8 = 0;
    while (mask < 8) : (mask += 1) {
        var cand: [841]u8 = undefined;
        applyMask(base[0..], reserved[0..], size, mask, cand[0..]);
        writeFormat(cand[0..], mask, size);
        const score = penaltyData(cand[0..], size);
        scores[@intCast(usize, mask)] = score;
        if (score < best_score) {
            best_score = score;
            chosen = mask;
            var y: usize = 0;
            while (y < size) : (y += 1) {
                var x: usize = 0;
                while (x < size) : (x += 1) best[cell(y, x)] = cand[cell(y, x)];
            }
        }
    }

    out.version = version;
    out.size = @intCast(u8, size);
    out.mask = chosen;
    out.mask_scores = scores;
    var out_mods: [29][29]u8 = undefined;
    var oy: usize = 0;
    while (oy < 29) : (oy += 1) {
        var ox: usize = 0;
        while (ox < 29) : (ox += 1) out_mods[oy][ox] = 0;
    }
    oy = 0;
    while (oy < size) : (oy += 1) {
        var ox: usize = 0;
        while (ox < size) : (ox += 1) out_mods[oy][ox] = best[cell(oy, ox)];
    }
    out.modules = out_mods;
}

pub fn renderCells(q: *const QrCode, buf: []u8, stride: usize) void {
    const n: usize = @intCast(usize, q.size);
    var mods: [29][29]u8 = q.modules;
    const dim = n + 8;
    var y: usize = 0;
    while (y < dim) : (y += 1) {
        var x: usize = 0;
        while (x < dim) : (x += 1) {
            const idx = y * stride + x;
            if (idx >= buf.len) continue;
            var v: u8 = 0;
            if (y >= 4 and y < 4 + n and x >= 4 and x < 4 + n) {
                v = mods[y - 4][x - 4];
            }
            buf[idx] = v;
        }
    }
}

pub fn renderMono(q: *const QrCode, scale: u8, buf: []u8, stride: usize) void {
    const n: usize = @intCast(usize, q.size);
    var mods: [29][29]u8 = q.modules;
    const cells = n + 8;
    const s: usize = @intCast(usize, scale);
    const dim = cells * s;
    var py: usize = 0;
    while (py < dim) : (py += 1) {
        var px: usize = 0;
        while (px < dim) : (px += 1) {
            const idx = py * stride + px;
            if (idx >= buf.len) continue;
            const cy = py / s;
            const cx = px / s;
            var v: u8 = 0;
            if (cy >= 4 and cy < 4 + n and cx >= 4 and cx < 4 + n) {
                if (mods[cy - 4][cx - 4] != 0) v = 255;
            }
            buf[idx] = v;
        }
    }
}

