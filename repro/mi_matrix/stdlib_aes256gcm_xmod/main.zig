// stdlib_aes256gcm_xmod — STDLIB std_cipher AES-256/GCM + std_crypto
// HMAC/HKDF-SHA384 GREEN fixture.
//
// std_cipher.zig and std_crypto.zig are PURE (no imports, no allocation) Z98
// modules; this fixture imports them by module basename and exercises:
//   - aes256Init / aes256EncryptBlock (FIPS-197 Appendix C.3)
//   - aes256GcmSeal / Open over the canonical GCM spec test cases 13-16
//     (AES-256: empty PT/AD, one full block, full block counts, non-empty AD)
//   - a tampered AES-256-GCM tag MUST return error.AuthenticationFailed
//   - a ct/pt length mismatch MUST return error.Corrupt
//   - hmacSha384 one-shot + streaming (RFC 4231 cases 1-4, 6, 7)
//   - hkdfExtractSha384 / hkdfExpandSha384 (RFC 5869 algorithm applied to
//     SHA-384 using the RFC 5869 A.1-A.3 inputs; PRK is exactly 48 bytes and
//     the expected PRK/OKM were computed with an independent SHA-384 oracle)
//   - hkdfExpandSha384 output longer than 255*48 MUST return error.Corrupt
//
// GREEN (contract): deterministic byte-exact stdout
// `cipher aes256gcm sha384 ok\n` (RUNRC=0). A mismatch increments g_fail and
// calls @panic.
const std = @import("std");
const cipher = @import("std_cipher.zig");
const crypto = @import("std_crypto.zig");

var g_fail: u32 = 0;

var g_big_out: [255 * 48 + 1]u8 = undefined;

fn ck(cond: bool, what: []const u8) void {
    if (!cond) {
        g_fail += 1;
        @panic(what);
    }
}

fn hexNib(c: u8) u8 {
    if (c >= '0' and c <= '9') return c - '0';
    if (c >= 'a' and c <= 'f') return c - 'a' + 10;
    return c - 'A' + 10;
}

fn unhex(s: []const u8, out: []u8) usize {
    var i: usize = 0;
    while (i * 2 + 1 < s.len) : (i += 1) {
        out[i] = (hexNib(s[i * 2]) << 4) | hexNib(s[i * 2 + 1]);
    }
    return i;
}

fn ckHex(got: []const u8, hex: []const u8, what: []const u8) void {
    var want: [256]u8 = undefined;
    var n: usize = unhex(hex, want[0..]);
    ck(got.len == n, what);
    var i: usize = 0;
    while (i < n) : (i += 1) {
        ck(got[i] == want[i], what);
    }
}

fn gcmCase256(kh: []const u8, ih: []const u8, ah: []const u8, ph: []const u8, ch: []const u8, th: []const u8, what: []const u8) void {
    var key: [32]u8 = undefined;
    var iv: [12]u8 = undefined;
    var ad: [256]u8 = undefined;
    var pt: [256]u8 = undefined;
    var want_tag: [16]u8 = undefined;
    var got_ct: [256]u8 = undefined;
    var got_pt: [256]u8 = undefined;
    var tag: [16]u8 = undefined;
    _ = unhex(kh, key[0..]);
    _ = unhex(ih, iv[0..]);
    var an: usize = unhex(ah, ad[0..]);
    var pn: usize = unhex(ph, pt[0..]);
    _ = unhex(th, want_tag[0..]);

    cipher.aes256GcmSeal(&key, &iv, ad[0..an], pt[0..pn], got_ct[0..pn], &tag) catch {
        ck(false, what);
    };
    ckHex(got_ct[0..pn], ch, what);
    ckHex(tag[0..], th, what);

    cipher.aes256GcmOpen(&key, &iv, ad[0..an], got_ct[0..pn], &tag, got_pt[0..pn]) catch {
        ck(false, what);
    };
    var i: usize = 0;
    while (i < pn) : (i += 1) ck(got_pt[i] == pt[i], what);
}

fn checkHmacSha384Hex(kh: []const u8, mh: []const u8, wh: []const u8, what: []const u8) void {
    var key: [256]u8 = undefined;
    var msg: [256]u8 = undefined;
    var want: [64]u8 = undefined;
    var kn: usize = unhex(kh, key[0..]);
    var mn: usize = unhex(mh, msg[0..]);
    var wn: usize = unhex(wh, want[0..]);
    ck(wn == 48, what);

    var got: [48]u8 = undefined;
    crypto.hmacSha384(key[0..kn], msg[0..mn], &got);
    var i: usize = 0;
    while (i < 48) : (i += 1) ck(got[i] == want[i], what);

    var s = crypto.hmacSha384Init(key[0..kn]);
    i = 0;
    while (i < mn) {
        var end: usize = i + 7;
        if (end > mn) end = mn;
        crypto.hmacSha384Update(&s, msg[i..end]);
        i = end;
    }
    var got2: [48]u8 = undefined;
    crypto.hmacSha384Final(&s, &got2);
    i = 0;
    while (i < 48) : (i += 1) ck(got2[i] == want[i], what);
}

fn checkHkdfSha384Hex(sh: []const u8, ih: []const u8, fh: []const u8, ph: []const u8, oh: []const u8, what: []const u8) void {
    var salt: [256]u8 = undefined;
    var ikm: [256]u8 = undefined;
    var info: [256]u8 = undefined;
    var want_prk: [64]u8 = undefined;
    var want_okm: [256]u8 = undefined;
    var sn: usize = unhex(sh, salt[0..]);
    var ikn: usize = unhex(ih, ikm[0..]);
    var infn: usize = unhex(fh, info[0..]);
    var pn: usize = unhex(ph, want_prk[0..]);
    var on: usize = unhex(oh, want_okm[0..]);
    ck(pn == 48, what);

    var prk: [48]u8 = undefined;
    crypto.hkdfExtractSha384(salt[0..sn], ikm[0..ikn], &prk);
    var i: usize = 0;
    while (i < 48) : (i += 1) ck(prk[i] == want_prk[i], what);

    var got_okm: [256]u8 = undefined;
    crypto.hkdfExpandSha384(&prk, info[0..infn], got_okm[0..on]) catch {
        ck(false, what);
    };
    i = 0;
    while (i < on) : (i += 1) ck(got_okm[i] == want_okm[i], what);
}

pub fn main() void {
    var key: [32]u8 = undefined;
    var plain: [16]u8 = undefined;
    var want: [16]u8 = undefined;
    var out: [16]u8 = undefined;
    _ = unhex("000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f", key[0..]);
    _ = unhex("00112233445566778899aabbccddeeff", plain[0..]);
    _ = unhex("8ea2b7ca516745bfeafc49904b496089", want[0..]);
    var a = cipher.aes256Init(&key);
    cipher.aes256EncryptBlock(&a, &plain, &out);
    var i: usize = 0;
    while (i < 16) : (i += 1) ck(out[i] == want[i], "aes256 block");

    gcmCase256("0000000000000000000000000000000000000000000000000000000000000000", "000000000000000000000000", "", "", "", "530f8afbc74536b9a963b4f1c4cb738b", "gcm256 13");
    gcmCase256("0000000000000000000000000000000000000000000000000000000000000000", "000000000000000000000000", "", "00000000000000000000000000000000", "cea7403d4d606b6e074ec5d3baf39d18", "d0d1c8a799996bf0265b98b5d48ab919", "gcm256 14");
    gcmCase256("feffe9928665731c6d6a8f9467308308feffe9928665731c6d6a8f9467308308", "cafebabefacedbaddecaf888", "", "d9313225f88406e5a55909c5aff5269a86a7a9531534f7da2e4c303d8a318a721c3c0c95956809532fcf0e2449a6b525b16aedf5aa0de657ba637b391aafd255", "522dc1f099567d07f47f37a32a84427d643a8cdcbfe5c0c97598a2bd2555d1aa8cb08e48590dbb3da7b08b1056828838c5f61e6393ba7a0abcc9f662898015ad", "b094dac5d93471bdec1a502270e3cc6c", "gcm256 15");
    gcmCase256("feffe9928665731c6d6a8f9467308308feffe9928665731c6d6a8f9467308308", "cafebabefacedbaddecaf888", "feedfacedeadbeeffeedfacedeadbeefabaddad2", "d9313225f88406e5a55909c5aff5269a86a7a9531534f7da2e4c303d8a318a721c3c0c95956809532fcf0e2449a6b525b16aedf5aa0de657ba637b39", "522dc1f099567d07f47f37a32a84427d643a8cdcbfe5c0c97598a2bd2555d1aa8cb08e48590dbb3da7b08b1056828838c5f61e6393ba7a0abcc9f662", "76fc6ece0f4e1768cddf8853bb2d551b", "gcm256 16");

    var tkey: [32]u8 = undefined;
    var tiv: [12]u8 = undefined;
    var ttag: [16]u8 = undefined;
    var tct: [16]u8 = undefined;
    _ = unhex("0000000000000000000000000000000000000000000000000000000000000000", tkey[0..]);
    _ = unhex("000000000000000000000000", tiv[0..]);
    cipher.aes256GcmSeal(&tkey, &tiv, ttag[0..0], tct[0..0], tct[0..0], &ttag) catch {
        ck(false, "gcm256 arena");
    };

    var bad: [16]u8 = undefined;
    _ = unhex("d0d1c8a799996bf0265b98b5d48ab919", bad[0..]);
    bad[15] = bad[15] ^ 1;
    var saw: bool = false;
    cipher.aes256GcmOpen(&tkey, &tiv, ttag[0..0], tct[0..0], &bad, tct[0..0]) catch |err| {
        ck(err == error.AuthenticationFailed, "gcm256 tamper tag");
        saw = true;
    };
    ck(saw, "gcm256 tamper tag");

    var short_ct: [15]u8 = undefined;
    var mismatch: bool = false;
    cipher.aes256GcmSeal(&tkey, &tiv, ttag[0..0], plain[0..], short_ct[0..], &ttag) catch |err| {
        ck(err == error.Corrupt, "gcm256 length mismatch");
        mismatch = true;
    };
    ck(mismatch, "gcm256 length mismatch");

    checkHmacSha384Hex("0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b", "4869205468657265", "afd03944d84895626b0825f4ab46907f15f9dadbe4101ec682aa034c7cebc59cfaea9ea9076ede7f4af152e8b2fa9cb6", "hmac384 rfc4231 case1");
    checkHmacSha384Hex("4a656665", "7768617420646f2079612077616e7420666f72206e6f7468696e673f", "af45d2e376484031617f78d2b58a6b1b9c7ef464f5a01b47e42ec3736322445e8e2240ca5e69e2c78b3239ecfab21649", "hmac384 rfc4231 case2");
    checkHmacSha384Hex("aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa", "dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd", "88062608d3e6ad8a0aa2ace014c8a86f0aa635d947ac9febe83ef4e55966144b2a5ab39dc13814b94e3ab6e101a34f27", "hmac384 rfc4231 case3");
    checkHmacSha384Hex("0102030405060708090a0b0c0d0e0f10111213141516171819", "cdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcd", "3e8a69b7783c25851933ab6290af6ca77a9981480850009cc5577c6e1f573b4e6801dd23c4a7d679ccf8a386c674cffb", "hmac384 rfc4231 case4");
    checkHmacSha384Hex("aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa", "54657374205573696e67204c6172676572205468616e20426c6f636b2d53697a65204b6579202d2048617368204b6579204669727374", "4ece084485813e9088d2c63a041bc5b44f9ef1012a2b588f3cd11f05033ac4c60c2ef6ab4030fe8296248df163f44952", "hmac384 rfc4231 case6");
    checkHmacSha384Hex("aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa", "5468697320697320612074657374207573696e672061206c6172676572207468616e20626c6f636b2d73697a65206b657920616e642061206c6172676572207468616e20626c6f636b2d73697a6520646174612e20546865206b6579206e6565647320746f20626520686173686564206265666f7265206265696e6720757365642062792074686520484d414320616c676f726974686d2e", "6617178e941f020d351e2f254e8fd32c602420feb0b8fb9adccebb82461e99c5a678cc31e799176d3860e6110c46523e", "hmac384 rfc4231 case7");

    checkHkdfSha384Hex("000102030405060708090a0b0c", "0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b", "f0f1f2f3f4f5f6f7f8f9", "704b39990779ce1dc548052c7dc39f303570dd13fb39f7acc564680bef80e8dec70ee9a7e1f3e293ef68eceb072a5ade", "9b5097a86038b805309076a44b3a9f38063e25b516dcbf369f394cfab43685f748b6457763e4f0204fc5", "hkdf384 a1");
    checkHkdfSha384Hex("606162636465666768696a6b6c6d6e6f707172737475767778797a7b7c7d7e7f808182838485868788898a8b8c8d8e8f909192939495969798999a9b9c9d9e9fa0a1a2a3a4a5a6a7a8a9aaabacadaeaf", "000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f202122232425262728292a2b2c2d2e2f303132333435363738393a3b3c3d3e3f404142434445464748494a4b4c4d4e4f", "b0b1b2b3b4b5b6b7b8b9babbbcbdbebfc0c1c2c3c4c5c6c7c8c9cacbcccdcecfd0d1d2d3d4d5d6d7d8d9dadbdcdddedfe0e1e2e3e4e5e6e7e8e9eaebecedeeeff0f1f2f3f4f5f6f7f8f9fafbfcfdfeff", "b319f6831dff9314efb643baa29263b30e4a8d779fe31e9c901efd7de737c85b62e676d4dc87b0895c6a7dc97b52cebb", "484ca052b8cc724fd1c4ec64d57b4e818c7e25a8e0f4569ed72a6a05fe0649eebf69f8d5c832856bf4e4fbc17967d54975324a94987f7f41835817d8994fdbd6f4c09c5500dca24a56222fea53d8967a8b2e", "hkdf384 a2");
    checkHkdfSha384Hex("", "0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b", "", "10e40cf072a4c5626e43dd22c1cf727d4bb140975c9ad0cbc8e45b40068f8f0ba57cdb598af9dfa6963a96899af047e5", "c8c96e710f89b0d7990bca68bcdec8cf854062e54c73a7abc743fade9b242daacc1cea5670415b52849c", "hkdf384 a3");

    var dummy_prk: [48]u8 = undefined;
    var too_big: bool = false;
    crypto.hkdfExpandSha384(&dummy_prk, "", g_big_out[0..]) catch |err| {
        ck(err == error.Corrupt, "hkdf384 too long");
        too_big = true;
    };
    ck(too_big, "hkdf384 too long");

    if (g_fail == 0) {
        std.io.write("cipher aes256gcm sha384 ok\n");
    } else {
        std.io.write("cipher aes256gcm sha384 FAIL\n");
    }
}
