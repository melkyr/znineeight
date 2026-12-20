// std_shake.zig — Z98 std lib: SHAKE128/256 and SHA3-256/512 on Keccak-f[1600].
//
// Contract: alloc no | errors no | coroutine no. Pure (no imports). Caller
// provides output storage. Keccak state is [50]u32 (25 lanes, lo word then hi
// word, 32-bit interleaved) and always aligned to 4; Keccak-f[1600] runs a
// fixed 24 rounds with no data-dependent branches. All lane rotations mask the
// shifted half first so the default -fsafe build never traps on a discarded
// high bit.

pub const State = [50]u32;

const Rot = struct {
    lo: u32,
    hi: u32,
};

fn mask(bits: u32) u32 {
    if (bits == 0) return 0;
    if (bits >= 32) return ~@intCast(u32, 0);
    var one: u32 = 1;
    return (one << bits) - 1;
}

fn rotl64(lo: u32, hi: u32, n: u32) Rot {
    var r: Rot = undefined;
    var s: u32 = n % 64;
    if (s == 0) {
        r.lo = lo;
        r.hi = hi;
        return r;
    }
    if (s == 32) {
        r.lo = hi;
        r.hi = lo;
        return r;
    }
    if (s < 32) {
        var keep_lo: u32 = lo & mask(32 - s);
        var keep_hi: u32 = hi & mask(32 - s);
        r.lo = (keep_lo << s) | (hi >> (32 - s));
        r.hi = (keep_hi << s) | (lo >> (32 - s));
        return r;
    }
    var t: u32 = s - 32;
    var keep_lo2: u32 = lo & mask(32 - t);
    var keep_hi2: u32 = hi & mask(32 - t);
    r.lo = (keep_hi2 << t) | (lo >> (32 - t));
    r.hi = (keep_lo2 << t) | (hi >> (32 - t));
    return r;
}

const RotOffsets = [_]u32{
    0, 1, 62, 28, 27,
    36, 44, 6, 55, 20,
    3, 10, 43, 25, 39,
    41, 45, 15, 21, 8,
    18, 2, 61, 56, 14,
};

const RoundLo = [_]u32{
    0x00000001, 0x00008082, 0x0000808A, 0x80008000,
    0x0000808B, 0x80000001, 0x80008081, 0x00008009,
    0x0000008A, 0x00000088, 0x80008009, 0x8000000A,
    0x8000808B, 0x0000008B, 0x00008089, 0x00008003,
    0x00008002, 0x00000080, 0x0000800A, 0x8000000A,
    0x80008081, 0x00008080, 0x80000001, 0x80008008,
};

const RoundHi = [_]u32{
    0x00000000, 0x00000000, 0x80000000, 0x80000000,
    0x00000000, 0x00000000, 0x80000000, 0x80000000,
    0x00000000, 0x00000000, 0x00000000, 0x00000000,
    0x00000000, 0x80000000, 0x80000000, 0x80000000,
    0x80000000, 0x80000000, 0x00000000, 0x80000000,
    0x80000000, 0x80000000, 0x00000000, 0x80000000,
};

pub fn keccakF1600(st: *State) void {
    var c: [10]u32 = undefined;
    var d: [10]u32 = undefined;
    var b: [50]u32 = undefined;
    var round: usize = 0;
    while (round < 24) : (round += 1) {
        var x: usize = 0;
        while (x < 5) : (x += 1) {
            var i0: usize = x;
            var i1: usize = x + 5;
            var i2: usize = x + 10;
            var i3: usize = x + 15;
            var i4: usize = x + 20;
            c[x * 2] = st[i0 * 2] ^ st[i1 * 2] ^ st[i2 * 2] ^ st[i3 * 2] ^ st[i4 * 2];
            c[x * 2 + 1] = st[i0 * 2 + 1] ^ st[i1 * 2 + 1] ^ st[i2 * 2 + 1] ^ st[i3 * 2 + 1] ^ st[i4 * 2 + 1];
        }

        x = 0;
        while (x < 5) : (x += 1) {
            var xm: usize = (x + 4) % 5;
            var xp: usize = (x + 1) % 5;
            var cl: u32 = c[xp * 2];
            var ch: u32 = c[xp * 2 + 1];
            var keep_l: u32 = cl & mask(31);
            var keep_h: u32 = ch & mask(31);
            var rl: u32 = (keep_l << 1) | (ch >> 31);
            var rh: u32 = (keep_h << 1) | (cl >> 31);
            d[x * 2] = c[xm * 2] ^ rl;
            d[x * 2 + 1] = c[xm * 2 + 1] ^ rh;
        }

        x = 0;
        while (x < 5) : (x += 1) {
            var y: usize = 0;
            while (y < 5) : (y += 1) {
                var idx: usize = x + 5 * y;
                var lo: u32 = st[idx * 2] ^ d[x * 2];
                var hi: u32 = st[idx * 2 + 1] ^ d[x * 2 + 1];
                var p: Rot = rotl64(lo, hi, RotOffsets[idx]);
                var bi: usize = y + 5 * ((2 * x + 3 * y) % 5);
                b[bi * 2] = p.lo;
                b[bi * 2 + 1] = p.hi;
            }
        }

        x = 0;
        while (x < 5) : (x += 1) {
            var y2: usize = 0;
            while (y2 < 5) : (y2 += 1) {
                var i: usize = x + 5 * y2;
                var i1: usize = ((x + 1) % 5) + 5 * y2;
                var i2: usize = ((x + 2) % 5) + 5 * y2;
                st[i * 2] = b[i * 2] ^ ((~b[i1 * 2]) & b[i2 * 2]);
                st[i * 2 + 1] = b[i * 2 + 1] ^ ((~b[i1 * 2 + 1]) & b[i2 * 2 + 1]);
            }
        }

        st[0] = st[0] ^ RoundLo[round];
        st[1] = st[1] ^ RoundHi[round];
    }
}

const Sponge = struct {
    st: State,
    buf: [168]u8,
    buf_len: usize,
    rate: usize,
    pad: u8,
    squeezing: bool,
    squeeze_pos: usize,
};

pub const Shake128 = Sponge;
pub const Shake256 = Sponge;
pub const Sha3_256 = Sponge;
pub const Sha3_512 = Sponge;

fn spongeInit(rate: usize, pad: u8) Sponge {
    var s: Sponge = undefined;
    var i: usize = 0;
    while (i < 50) : (i += 1) s.st[i] = 0;
    s.buf_len = 0;
    s.rate = rate;
    s.pad = pad;
    s.squeezing = false;
    s.squeeze_pos = 0;
    return s;
}

fn xorStateByte(st: *State, idx: usize, v: u8) void {
    var word: usize = idx / 4;
    var shift: u32 = @intCast(u32, (idx % 4) * 8);
    st[word] = st[word] ^ (@intCast(u32, v) << shift);
}

fn stateByte(st: *const State, idx: usize) u8 {
    var word: usize = idx / 4;
    var shift: u32 = @intCast(u32, (idx % 4) * 8);
    return @intCast(u8, (st[word] >> shift) & 0xFF);
}

fn absorbBlock(s: *Sponge) void {
    var i: usize = 0;
    while (i < s.rate) : (i += 1) {
        xorStateByte(&s.st, i, s.buf[i]);
    }
    keccakF1600(&s.st);
}

fn spongeUpdate(s: *Sponge, data: []const u8) void {
    var i: usize = 0;
    while (i < data.len) {
        if (s.buf_len == s.rate) {
            absorbBlock(s);
            s.buf_len = 0;
        }
        var take: usize = s.rate - s.buf_len;
        var remaining: usize = data.len - i;
        if (take > remaining) take = remaining;
        var j: usize = 0;
        while (j < take) : (j += 1) {
            s.buf[s.buf_len + j] = data[i + j];
        }
        s.buf_len += take;
        i += take;
        if (s.buf_len == s.rate) {
            absorbBlock(s);
            s.buf_len = 0;
        }
    }
}

fn finishAbsorb(s: *Sponge) void {
    if (s.squeezing) return;
    var i: usize = 0;
    while (i < s.buf_len) : (i += 1) {
        xorStateByte(&s.st, i, s.buf[i]);
    }
    xorStateByte(&s.st, s.buf_len, s.pad);
    xorStateByte(&s.st, s.rate - 1, 0x80);
    keccakF1600(&s.st);
    s.buf_len = 0;
    s.squeezing = true;
    s.squeeze_pos = 0;
}

fn spongeFinal(s: *Sponge, out: []u8) void {
    finishAbsorb(s);
    var i: usize = 0;
    while (i < out.len) : (i += 1) {
        if (s.squeeze_pos == s.rate) {
            keccakF1600(&s.st);
            s.squeeze_pos = 0;
        }
        out[i] = stateByte(&s.st, s.squeeze_pos);
        s.squeeze_pos += 1;
    }
}

pub fn shake128Init() Shake128 {
    return spongeInit(168, 0x1F);
}

pub fn shake128Update(s: *Shake128, data: []const u8) void {
    spongeUpdate(s, data);
}

pub fn shake128Final(s: *Shake128, out: []u8) void {
    spongeFinal(s, out);
}

pub fn shake128(input: []const u8, out: []u8) void {
    var s = shake128Init();
    shake128Update(&s, input);
    shake128Final(&s, out);
}

pub fn shake256Init() Shake256 {
    return spongeInit(136, 0x1F);
}

pub fn shake256Update(s: *Shake256, data: []const u8) void {
    spongeUpdate(s, data);
}

pub fn shake256Final(s: *Shake256, out: []u8) void {
    spongeFinal(s, out);
}

pub fn shake256(input: []const u8, out: []u8) void {
    var s = shake256Init();
    shake256Update(&s, input);
    shake256Final(&s, out);
}

pub fn sha3_256Init() Sha3_256 {
    return spongeInit(136, 0x06);
}

pub fn sha3_256Update(s: *Sha3_256, data: []const u8) void {
    spongeUpdate(s, data);
}

pub fn sha3_256Final(s: *Sha3_256, out: *[32]u8) void {
    var o = out[0..32];
    spongeFinal(s, o);
}

pub fn sha3_256(input: []const u8, out: *[32]u8) void {
    var s = sha3_256Init();
    sha3_256Update(&s, input);
    sha3_256Final(&s, out);
}

pub fn sha3_512Init() Sha3_512 {
    return spongeInit(72, 0x06);
}

pub fn sha3_512Update(s: *Sha3_512, data: []const u8) void {
    spongeUpdate(s, data);
}

pub fn sha3_512Final(s: *Sha3_512, out: *[64]u8) void {
    var o = out[0..64];
    spongeFinal(s, o);
}

pub fn sha3_512(input: []const u8, out: *[64]u8) void {
    var s = sha3_512Init();
    sha3_512Update(&s, input);
    sha3_512Final(&s, out);
}
