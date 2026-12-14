// std_qr.zig — Z98 std lib L5: QR Code Model 2 encoder (M1 spec §8.6).
//
// Contract: no allocation | errors TooLong only for payloads >134 bytes |
// coroutine no.  Byte mode, versions 1-6, ECC L (GF(256), primitive
// polynomial 0x11D), Model 2 placement, all eight masks scored with penalty
// rules 1-4, BCH(15,5) format info XOR 0x5412.  Version 6 uses two
// Reed-Solomon blocks (68 data / 18 ECC each) with codeword interleaving.
// No version information is needed below version 7.
//
// encodeBytes keeps its caller signature and uses a module-scope QrWorkspace;
// encodeBytesWithWorkspace is the explicit form.  All encode scratch lives in
// the workspace so no encode call has a >4 KB stack frame.
//
// renderCells writes (size + 8) x (size + 8) cells (0/1) including the
// 4-module quiet zone; renderMono writes the same grid at `scale` pixels per
// module as 0/255 bytes.  Callers provide a row `stride` in bytes.

pub const QrError = error{ TooLong, UnsupportedVersion, OutOfMemory };

pub const MAX_URL: usize = 134;
pub const MAX_MODULES: usize = 41;
pub const QR_MAX_CELLS: usize = 1681;

const MAX_CODEWORDS: usize = 172;
const MAX_ECC: usize = 36;
const MAX_GEN: usize = 28;

pub const QrCode = struct {
    version: u8,
    size: u8,
    mask: u8,
    mask_scores: [8]u32,
    modules: [MAX_MODULES][MAX_MODULES]u8,
};

// All encode scratch.  encodeBytes uses the module-scope g_workspace; callers
// that need an explicit lifetime can pass their own via
// encodeBytesWithWorkspace.  Fields are sized for the largest version (6).
pub const QrWorkspace = struct {
    codewords: [MAX_CODEWORDS]u8,
    data: [MAX_CODEWORDS]u8,
    ecc: [MAX_CODEWORDS]u8,
    bits: [MAX_CODEWORDS]u8,
    base: [QR_MAX_CELLS]u8,
    reserved: [QR_MAX_CELLS]u8,
    best: [QR_MAX_CELLS]u8,
    cand: [QR_MAX_CELLS]u8,
    out_mods: [QR_MAX_CELLS]u8,
    exp: [512]u8,
    log: [256]u8,
    gen: [MAX_GEN]u8,
    gen_next: [MAX_GEN]u8,
    rem: [MAX_ECC]u8,
    block_data: [2 * 68]u8,
    block_ecc: [2 * MAX_ECC]u8,
};

var g_workspace: QrWorkspace = undefined;

fn cell(y: usize, x: usize) usize {
    return y * MAX_MODULES + x;
}

fn versionForLength(len: usize) u8 {
    if (len <= 17) return 1;
    if (len <= 32) return 2;
    if (len <= 53) return 3;
    if (len <= 78) return 4;
    if (len <= 106) return 5;
    if (len <= 134) return 6;
    return 0;
}

fn dataCodewords(version: u8) usize {
    if (version == 1) return 19;
    if (version == 2) return 34;
    if (version == 3) return 55;
    if (version == 4) return 80;
    if (version == 5) return 108;
    if (version == 6) return 136;
    return 0;
}

fn eccCodewords(version: u8) usize {
    if (version == 1) return 7;
    if (version == 2) return 10;
    if (version == 3) return 15;
    if (version == 4) return 20;
    if (version == 5) return 26;
    if (version == 6) return 36;
    return 0;
}

fn blockCount(version: u8) usize {
    if (version == 6) return 2;
    return 1;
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

fn setBit(buf: *[MAX_CODEWORDS]u8, pos: usize, bit: u8) void {
    if (bit == 0) return;
    const one: u32 = 1;
    const mask: u32 = one << @intCast(u32, 7 - (pos & 7));
    const idx = pos >> 3;
    buf[idx] = buf[idx] | @intCast(u8, mask);
}

fn putValue(buf: *[MAX_CODEWORDS]u8, pos: *usize, value: u32, nbits: usize) void {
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

// Build the ECC codewords for one block; `out` receives ecc_len bytes.
fn buildEccForBlock(ws: *QrWorkspace, data: []const u8, ecc_len: usize,
    out: []u8) void {
    zeroBytes(ws.exp[0..]);
    zeroBytes(ws.log[0..]);
    gfInit(&ws.exp, &ws.log);

    zeroBytes(ws.gen[0..]);
    zeroBytes(ws.gen_next[0..]);
    ws.gen[0] = 1;
    var glen: usize = 1;

    var r: usize = 0;
    while (r < ecc_len) : (r += 1) {
        const root = ws.exp[r];
        zeroBytes(ws.gen_next[0..]);
        var i: usize = 0;
        while (i < glen) : (i += 1) {
            ws.gen_next[i] ^= ws.gen[i];
            ws.gen_next[i + 1] ^= gfMul(ws.gen[i], root, ws.exp[0..], ws.log[0..]);
        }
        glen += 1;
        i = 0;
        while (i < glen) : (i += 1) ws.gen[i] = ws.gen_next[i];
    }

    zeroBytes(ws.rem[0..]);
    var d: usize = 0;
    while (d < data.len) : (d += 1) {
        const factor = data[d] ^ ws.rem[0];
        var j: usize = 0;
        while (j + 1 < ecc_len) : (j += 1) ws.rem[j] = ws.rem[j + 1];
        ws.rem[ecc_len - 1] = 0;
        j = 0;
        while (j < ecc_len) : (j += 1) {
            ws.rem[j] ^= gfMul(ws.gen[j + 1], factor, ws.exp[0..], ws.log[0..]);
        }
    }
    d = 0;
    while (d < ecc_len) : (d += 1) out[d] = ws.rem[d];
}

// --- matrix construction (flat MAX_MODULES x MAX_MODULES row-major) --------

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

    // Versions 2-6 have one alignment pattern at (size - 7, size - 7).
    if (version >= 2) {
        placeAlignment(modules, reserved, size - 7, size - 7);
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
    run: *[42]i32) usize {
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

fn calcN1N3(run: *const [42]i32, length: usize) u32 {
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
        var run: [42]i32 = undefined;
        const len = runLengths(data, n, y, false, &run);
        demerit += calcN1N3(&run, len);
    }
    var col: usize = 0;
    while (col < n) : (col += 1) {
        var run: [42]i32 = undefined;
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

pub fn penaltyScore(modules: *const [MAX_MODULES][MAX_MODULES]u8, size: u8) u32 {
    const n: usize = @intCast(usize, size);
    if (n == 0) return 0;
    const raw: [*]const u8 = @ptrCast([*]const u8, modules);
    var data: [QR_MAX_CELLS]u8 = undefined;
    var i: usize = 0;
    while (i < QR_MAX_CELLS) : (i += 1) data[i] = raw[i];
    return penaltyData(data[0..], n);
}

// --- public encode/render --------------------------------------------------

pub fn encodeBytes(data: []const u8, out: *QrCode) QrError!void {
    return encodeBytesWithWorkspace(data, out, &g_workspace);
}

pub fn encodeBytesWithWorkspace(data: []const u8, out: *QrCode,
    ws: *QrWorkspace) QrError!void {
    const version = versionForLength(data.len);
    if (version == 0) return error.TooLong;

    const dlen = dataCodewords(version);
    const elen = eccCodewords(version);
    const total = dlen + elen;

    zeroBytes(ws.bits[0..]);

    var pos: usize = 0;
    putValue(&ws.bits, &pos, 4, 4);
    putValue(&ws.bits, &pos, @intCast(u32, data.len), 8);
    var di: usize = 0;
    while (di < data.len) : (di += 1) {
        putValue(&ws.bits, &pos, @intCast(u32, data[di]), 8);
    }
    const capacity = dlen * 8;
    var term = capacity - pos;
    if (term > 4) term = 4;
    pos += term;
    while ((pos & 7) != 0) pos += 1;
    var pad: u8 = 0xEC;
    while (pos < capacity) {
        putValue(&ws.bits, &pos, @intCast(u32, pad), 8);
        if (pad == 0xEC) {
            pad = 0x11;
        } else {
            pad = 0xEC;
        }
    }
    di = 0;
    while (di < dlen) : (di += 1) ws.codewords[di] = ws.bits[di];

    const blocks = blockCount(version);
    if (blocks == 1) {
        buildEccForBlock(ws, ws.codewords[0..dlen], elen, ws.ecc[0..elen]);
        di = 0;
        while (di < dlen) : (di += 1) ws.data[di] = ws.codewords[di];
        di = 0;
        while (di < elen) : (di += 1) ws.data[dlen + di] = ws.ecc[di];
    } else {
        const bd: usize = 68;
        const be: usize = 18;
        var b: usize = 0;
        while (b < blocks) : (b += 1) {
            var i: usize = 0;
            while (i < bd) : (i += 1) {
                ws.block_data[b * bd + i] = ws.codewords[b * bd + i];
            }
            buildEccForBlock(ws, ws.block_data[b * bd .. b * bd + bd], be,
                ws.block_ecc[b * be .. b * be + be]);
        }
        var i: usize = 0;
        while (i < bd) : (i += 1) {
            b = 0;
            while (b < blocks) : (b += 1) {
                ws.data[i * blocks + b] = ws.block_data[b * bd + i];
            }
        }
        i = 0;
        while (i < be) : (i += 1) {
            b = 0;
            while (b < blocks) : (b += 1) {
                ws.data[bd * blocks + i * blocks + b] = ws.block_ecc[b * be + i];
            }
        }
    }

    const size = buildBase(ws.base[0..], ws.reserved[0..], version);
    placeData(ws.base[0..], ws.reserved[0..], size, ws.data[0..], total);

    zeroCells(ws.best[0..]);
    var scores: [8]u32 = undefined;
    var best_score: u32 = 0xFFFFFFFF;
    var chosen: u8 = 0;
    var mask: u8 = 0;
    while (mask < 8) : (mask += 1) {
        applyMask(ws.base[0..], ws.reserved[0..], size, mask, ws.cand[0..]);
        writeFormat(ws.cand[0..], mask, size);
        const score = penaltyData(ws.cand[0..], size);
        scores[@intCast(usize, mask)] = score;
        if (score < best_score) {
            best_score = score;
            chosen = mask;
            var y: usize = 0;
            while (y < size) : (y += 1) {
                var x: usize = 0;
                while (x < size) : (x += 1) {
                    ws.best[cell(y, x)] = ws.cand[cell(y, x)];
                }
            }
        }
    }

    out.version = version;
    out.size = @intCast(u8, size);
    out.mask = chosen;
    out.mask_scores = scores;
    const dst: [*]u8 = @ptrCast([*]u8, &out.modules);
    var oy: usize = 0;
    while (oy < MAX_MODULES) : (oy += 1) {
        var ox: usize = 0;
        while (ox < MAX_MODULES) : (ox += 1) dst[oy * MAX_MODULES + ox] = 0;
    }
    oy = 0;
    while (oy < size) : (oy += 1) {
        var ox: usize = 0;
        while (ox < size) : (ox += 1) {
            dst[oy * MAX_MODULES + ox] = ws.best[cell(oy, ox)];
        }
    }
}

pub fn cellDim(q: *const QrCode) usize {
    return @intCast(usize, q.size) + 8;
}

// Quiet-zone-aware cell coordinate lookup: (0,0) is the top-left cell of the
// 4-module quiet zone; cells outside [0, cellDim) and quiet-zone cells are 0.
pub fn moduleAt(q: *const QrCode, cx: usize, cy: usize) u8 {
    const n: usize = @intCast(usize, q.size);
    const dim = n + 8;
    if (cx >= dim or cy >= dim) return 0;
    if (cx < 4 or cy < 4 or cx >= 4 + n or cy >= 4 + n) return 0;
    const mods: [*]const u8 = @ptrCast([*]const u8, &q.modules);
    return mods[(cy - 4) * MAX_MODULES + (cx - 4)];
}

pub fn renderCells(q: *const QrCode, buf: []u8, stride: usize) void {
    const dim = cellDim(q);
    var y: usize = 0;
    while (y < dim) : (y += 1) {
        var x: usize = 0;
        while (x < dim) : (x += 1) {
            const idx = y * stride + x;
            if (idx >= buf.len) continue;
            buf[idx] = moduleAt(q, x, y);
        }
    }
}

pub fn renderMono(q: *const QrCode, scale: u8, buf: []u8, stride: usize) void {
    // A zero module scale has no pixels to write and must not reach the
    // `py / s` divide below. Return cleanly (no writes, no trap).
    if (scale == 0) return;
    const cells = cellDim(q);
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
            if (moduleAt(q, cx, cy) != 0) v = 255;
            buf[idx] = v;
        }
    }
}

