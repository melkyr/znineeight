// std_rsa.zig — Z98 std lib: verify-only RSA PKCS#1 v1.5 / PSS (RFC 8017).
//
// Contract: alloc no | errors only Corrupt/BadSignature | coroutine no.
// Imports the pure `std_crypto` module for SHA-256/384/512 hashing; callers
// supply modulus, exponent, digest, and signature. Fixed 512-byte (4096-bit)
// scratch only; no heap.
const crypto = @import("std_crypto.zig");

pub const HashAlg = enum {
    sha256,
    sha384,
    sha512,
};

fn hashAlgLen(alg: HashAlg) usize {
    if (alg == HashAlg.sha256) return 32;
    if (alg == HashAlg.sha384) return 48;
    return 64;
}

fn hashData(alg: HashAlg, data: []const u8, out: []u8) void {
    var i: usize = 0;
    if (alg == HashAlg.sha256) {
        var s = crypto.sha256Init();
        crypto.sha256Update(&s, data);
        var d: [32]u8 = undefined;
        crypto.sha256Final(&s, &d);
        while (i < 32 and i < out.len) : (i += 1) out[i] = d[i];
    } else if (alg == HashAlg.sha384) {
        var s = crypto.sha384Init();
        crypto.sha384Update(&s, data);
        var d: [48]u8 = undefined;
        crypto.sha384Final(&s, &d);
        while (i < 48 and i < out.len) : (i += 1) out[i] = d[i];
    } else {
        var s = crypto.sha512Init();
        crypto.sha512Update(&s, data);
        var d: [64]u8 = undefined;
        crypto.sha512Final(&s, &d);
        while (i < 64 and i < out.len) : (i += 1) out[i] = d[i];
    }
}

const BigMaxBytes: usize = 512;
const BigMaxWords: usize = 128;

fn bigFromBytes(src: []const u8, dst: []u32) void {
    var i: usize = 0;
    while (i < BigMaxWords) : (i += 1) dst[i] = 0;
    var b: usize = 0;
    while (b < src.len) : (b += 1) {
        var from_lsb: usize = src.len - 1 - b;
        var word: usize = from_lsb / 4;
        var sh: u32 = @intCast(u32, (from_lsb % 4) * 8);
        if (word < BigMaxWords) {
            dst[word] = dst[word] | (@intCast(u32, src[b]) << sh);
        }
    }
}

fn bigToBytes(src: []const u32, dst: []u8) void {
    var i: usize = 0;
    while (i < dst.len) : (i += 1) dst[i] = 0;
    var b: usize = 0;
    while (b < dst.len) : (b += 1) {
        var from_lsb: usize = dst.len - 1 - b;
        var word: usize = from_lsb / 4;
        var sh: u32 = @intCast(u32, (from_lsb % 4) * 8);
        if (word < BigMaxWords) {
            dst[b] = @intCast(u8, (src[word] >> sh) & 0xFF);
        }
    }
}

fn bigCmp(a: []const u32, b: []const u32) i32 {
    var i: usize = BigMaxWords;
    while (i > 0) {
        i -= 1;
        if (a[i] > b[i]) return 1;
        if (a[i] < b[i]) return -1;
    }
    return 0;
}

fn bigSub(a: []u32, b: []const u32) void {
    var borrow: u32 = 0;
    var i: usize = 0;
    while (i < BigMaxWords) : (i += 1) {
        var av: u64 = @intCast(u64, a[i]);
        var bv: u64 = @intCast(u64, b[i]) + @intCast(u64, borrow);
        a[i] = @intCast(u32, (av -% bv) & 0xFFFFFFFF);
        if (av < bv) {
            borrow = 1;
        } else {
            borrow = 0;
        }
    }
}

fn bigDoubleMod(x: []u32, n: []const u32) void {
    var carry: u32 = 0;
    var i: usize = 0;
    while (i < BigMaxWords) : (i += 1) {
        var v: u64 = (@intCast(u64, x[i]) << 1) | @intCast(u64, carry);
        x[i] = @intCast(u32, v & 0xFFFFFFFF);
        carry = @intCast(u32, v >> 32);
    }
    if (carry != 0 or bigCmp(x, n) >= 0) {
        bigSub(x, n);
    }
}

fn bigInvWord(a: u32) u32 {
    var x: u32 = a;
    var i: u32 = 0;
    while (i < 5) : (i += 1) {
        x = x *% (2 -% (a *% x));
    }
    return x;
}

fn bigMontMul(a: []const u32, b: []const u32, n: []const u32, n0inv: u32, out: []u32) void {
    var t: [BigMaxWords + 2]u32 = undefined;
    var i: usize = 0;
    while (i < BigMaxWords + 2) : (i += 1) t[i] = 0;

    i = 0;
    while (i < BigMaxWords) : (i += 1) {
        var carry: u64 = 0;
        var j: usize = 0;
        while (j < BigMaxWords) : (j += 1) {
            var uv: u64 = @intCast(u64, t[j]) + @intCast(u64, a[j]) * @intCast(u64, b[i]) + carry;
            t[j] = @intCast(u32, uv & 0xFFFFFFFF);
            carry = uv >> 32;
        }
        var uv2: u64 = @intCast(u64, t[BigMaxWords]) + carry;
        t[BigMaxWords] = @intCast(u32, uv2 & 0xFFFFFFFF);
        t[BigMaxWords + 1] = @intCast(u32, uv2 >> 32);

        var m: u32 = t[0] *% n0inv;
        carry = 0;
        j = 0;
        while (j < BigMaxWords) : (j += 1) {
            var uv: u64 = @intCast(u64, t[j]) + @intCast(u64, m) * @intCast(u64, n[j]) + carry;
            if (j > 0) t[j - 1] = @intCast(u32, uv & 0xFFFFFFFF);
            carry = uv >> 32;
        }
        var uv3: u64 = @intCast(u64, t[BigMaxWords]) + carry;
        t[BigMaxWords - 1] = @intCast(u32, uv3 & 0xFFFFFFFF);
        var top: u64 = @intCast(u64, t[BigMaxWords + 1]) + (uv3 >> 32);
        t[BigMaxWords] = @intCast(u32, top & 0xFFFFFFFF);
    }

    i = 0;
    while (i < BigMaxWords) : (i += 1) out[i] = t[i];
    if (t[BigMaxWords] != 0 or bigCmp(out, n) >= 0) {
        bigSub(out, n);
    }
}

fn rsaPublicDecrypt(n: []const u8, e: u32, sig: []const u8, out: []u8) bool {
    if (n.len == 0 or n.len > BigMaxBytes or sig.len != n.len or out.len != n.len) return false;

    var nl: [BigMaxWords]u32 = undefined;
    bigFromBytes(n, nl[0..]);
    if ((nl[0] & 1) == 0) return false;

    var sl: [BigMaxWords]u32 = undefined;
    bigFromBytes(sig, sl[0..]);
    if (bigCmp(sl[0..], nl[0..]) >= 0) return false;

    var inv: u32 = bigInvWord(nl[0]);
    var zero: u32 = 0;
    var n0inv: u32 = zero -% inv;

    var rmod: [BigMaxWords]u32 = undefined;
    var i: usize = 0;
    while (i < BigMaxWords) : (i += 1) rmod[i] = 0;
    rmod[0] = 1;
    i = 0;
    while (i < 32 * BigMaxWords) : (i += 1) {
        bigDoubleMod(rmod[0..], nl[0..]);
    }

    var r2: [BigMaxWords]u32 = undefined;
    i = 0;
    while (i < BigMaxWords) : (i += 1) r2[i] = rmod[i];
    i = 0;
    while (i < 32 * BigMaxWords) : (i += 1) {
        bigDoubleMod(r2[0..], nl[0..]);
    }

    var ym: [BigMaxWords]u32 = undefined;
    bigMontMul(sl[0..], r2[0..], nl[0..], n0inv, ym[0..]);

    var acc: [BigMaxWords]u32 = undefined;
    i = 0;
    while (i < BigMaxWords) : (i += 1) acc[i] = rmod[i];

    var base: [BigMaxWords]u32 = undefined;
    i = 0;
    while (i < BigMaxWords) : (i += 1) base[i] = ym[i];

    var ee: u32 = e;
    while (ee != 0) {
        if ((ee & 1) != 0) {
            bigMontMul(acc[0..], base[0..], nl[0..], n0inv, acc[0..]);
        }
        ee = ee >> 1;
        if (ee != 0) {
            bigMontMul(base[0..], base[0..], nl[0..], n0inv, base[0..]);
        }
    }

    var one: [BigMaxWords]u32 = undefined;
    i = 0;
    while (i < BigMaxWords) : (i += 1) one[i] = 0;
    one[0] = 1;
    var res: [BigMaxWords]u32 = undefined;
    bigMontMul(acc[0..], one[0..], nl[0..], n0inv, res[0..]);
    bigToBytes(res[0..], out);
    return true;
}

fn eqRange(a: []const u8, start: usize, b: []const u8) bool {
    if (start + b.len > a.len) return false;
    var i: usize = 0;
    while (i < b.len) : (i += 1) {
        if (a[start + i] != b[i]) return false;
    }
    return true;
}

fn pkcs1Check(alg: HashAlg, hash: []const u8, em: []const u8) bool {
    if (em.len < 11) return false;
    if (em[0] != 0 or em[1] != 1) return false;
    var idx: usize = 2;
    var ff: usize = 0;
    while (idx < em.len and em[idx] == 0xFF) {
        idx += 1;
        ff += 1;
    }
    if (ff < 8) return false;
    if (idx >= em.len or em[idx] != 0) return false;
    idx += 1;

    if (alg == HashAlg.sha256) {
        var p = [_]u8{ 0x30, 0x31, 0x30, 0x0d, 0x06, 0x09, 0x60, 0x86, 0x48, 0x01, 0x65, 0x03, 0x04, 0x02, 0x01, 0x05, 0x00, 0x04, 0x20 };
        if (!eqRange(em, idx, p[0..])) return false;
        idx += 19;
    } else if (alg == HashAlg.sha384) {
        var p = [_]u8{ 0x30, 0x41, 0x30, 0x0d, 0x06, 0x09, 0x60, 0x86, 0x48, 0x01, 0x65, 0x03, 0x04, 0x02, 0x02, 0x05, 0x00, 0x04, 0x30 };
        if (!eqRange(em, idx, p[0..])) return false;
        idx += 19;
    } else {
        var p = [_]u8{ 0x30, 0x51, 0x30, 0x0d, 0x06, 0x09, 0x60, 0x86, 0x48, 0x01, 0x65, 0x03, 0x04, 0x02, 0x03, 0x05, 0x00, 0x04, 0x40 };
        if (!eqRange(em, idx, p[0..])) return false;
        idx += 19;
    }
    if (idx + hash.len != em.len) return false;
    return eqRange(em, idx, hash);
}

fn mgf1(alg: HashAlg, seed: []const u8, out: []u8) void {
    var hlen: usize = hashAlgLen(alg);
    var buf: [68]u8 = undefined;
    var t: [64]u8 = undefined;
    var counter: u32 = 0;
    var off: usize = 0;
    while (off < out.len) {
        var i: usize = 0;
        while (i < seed.len) : (i += 1) buf[i] = seed[i];
        buf[seed.len] = @intCast(u8, (counter >> 24) & 0xFF);
        buf[seed.len + 1] = @intCast(u8, (counter >> 16) & 0xFF);
        buf[seed.len + 2] = @intCast(u8, (counter >> 8) & 0xFF);
        buf[seed.len + 3] = @intCast(u8, counter & 0xFF);
        hashData(alg, buf[0 .. seed.len + 4], t[0..hlen]);
        var take: usize = out.len - off;
        if (take > hlen) take = hlen;
        i = 0;
        while (i < take) : (i += 1) out[off + i] = t[i];
        off += take;
        counter += 1;
    }
}

fn pssCheck(alg: HashAlg, hash: []const u8, salt_len: u32, em: []const u8, em_bits: usize) bool {
    var hlen: usize = hashAlgLen(alg);
    var sl: usize = @intCast(usize, salt_len);
    if (sl > em.len) return false;
    if (em.len < hlen + sl + 2) return false;
    if (em[em.len - 1] != 0xbc) return false;

    var db_len: usize = em.len - hlen - 1;
    var unused: usize = 8 * em.len - em_bits;
    if (unused > 8) return false;
    if (unused > 0) {
        var shift: u32 = @intCast(u32, 8 - unused);
        var wide: u32 = @intCast(u32, 0xFF) << shift;
        var topmask: u8 = @intCast(u8, wide & 0xFF);
        if ((em[0] & topmask) != 0) return false;
    }

    var db: [BigMaxBytes]u8 = undefined;
    mgf1(alg, em[db_len .. db_len + hlen], db[0..db_len]);
    var i: usize = 0;
    while (i < db_len) : (i += 1) db[i] = db[i] ^ em[i];
    if (unused > 0) {
        var shift_clear: u32 = @intCast(u32, unused);
        var wide_clear: u32 = @intCast(u32, 0xFF) >> shift_clear;
        var clearmask: u8 = @intCast(u8, wide_clear & 0xFF);
        db[0] = db[0] & clearmask;
    }

    var ps_len: usize = db_len - sl - 1;
    i = 0;
    while (i < ps_len) : (i += 1) {
        if (db[i] != 0) return false;
    }
    if (db[ps_len] != 0x01) return false;

    var mp: [8 + 64 + BigMaxBytes]u8 = undefined;
    i = 0;
    while (i < 8) : (i += 1) mp[i] = 0;
    i = 0;
    while (i < hlen) : (i += 1) mp[8 + i] = hash[i];
    i = 0;
    while (i < sl) : (i += 1) mp[8 + hlen + i] = db[ps_len + 1 + i];

    var hp: [64]u8 = undefined;
    hashData(alg, mp[0 .. 8 + hlen + sl], hp[0..hlen]);
    return eqRange(hp[0..hlen], 0, em[db_len .. db_len + hlen]);
}

fn modulusBits(n: []const u8) usize {
    var i: usize = 0;
    while (i < n.len and n[i] == 0) : (i += 1) {}
    if (i >= n.len) return 0;
    var bits: usize = (n.len - i - 1) * 8;
    var v: u8 = n[i];
    while (v != 0) {
        bits += 1;
        v = v >> 1;
    }
    return bits;
}

pub fn rsaVerifyPkcs1v15(n: []const u8, e: u32, hash_alg: HashAlg, hash: []const u8, sig: []const u8) !void {
    var hlen: usize = hashAlgLen(hash_alg);
    if (hash.len != hlen) return error.Corrupt;
    if (n.len == 0 or n.len > BigMaxBytes or sig.len != n.len) return error.Corrupt;
    var em: [BigMaxBytes]u8 = undefined;
    if (!rsaPublicDecrypt(n, e, sig, em[0..n.len])) return error.BadSignature;
    if (!pkcs1Check(hash_alg, hash, em[0..n.len])) return error.BadSignature;
}

pub fn rsaVerifyPss(n: []const u8, e: u32, hash_alg: HashAlg, hash: []const u8, salt_len: u32, sig: []const u8) !void {
    var hlen: usize = hashAlgLen(hash_alg);
    if (hash.len != hlen) return error.Corrupt;
    if (n.len == 0 or n.len > BigMaxBytes or sig.len != n.len) return error.Corrupt;
    var mbits: usize = modulusBits(n);
    if (mbits < 2) return error.Corrupt;
    var em_bits: usize = mbits - 1;
    var em_len: usize = (em_bits + 7) / 8;
    if (em_len > n.len or em_len == 0) return error.Corrupt;
    var full: [BigMaxBytes]u8 = undefined;
    if (!rsaPublicDecrypt(n, e, sig, full[0..n.len])) return error.BadSignature;
    var start: usize = n.len - em_len;
    var i: usize = 0;
    while (i < start) : (i += 1) {
        if (full[i] != 0) return error.BadSignature;
    }
    if (!pssCheck(hash_alg, hash, salt_len, full[start..n.len], em_bits)) return error.BadSignature;
}
