// std_tls.zig — Z98 std lib: TLS 1.2/1.3 record layer + client handshake.
//
// Sans-I/O record codec + AEAD protection for the four TLS 1.2 suites and the
// two TLS 1.3 suites, plus the TLS 1.2 (ECDHE P-256/x25519, PRF_SHA256) and
// TLS 1.3 (x25519, HKDF-Expand-Label, SHA-256 schedule) client state machines.
// Imports the pure M2 primitives; no sockets and no wall-clock reads (the
// driver supplies `now_unix`).
//
// Record layer:
//   encodeRecord / parseRecordHeader / decodeRecord  (5-byte header, 16 KiB cap)
//   RecordReader                                      (incremental + memmove)
//   recordNonce / recordAad / sealFragment / openFragment
//   protectRecord / unprotectRecord                   (per-suite wire layout)
//
// Handshake (spec §5.6):
//   TlsAction / TlsConfig / TlsSession / tlsInit / tlsStep / tlsRead / tlsWrite
//   states SendClientHello .. Established. TLS 1.2 Finished verify_data is 12
//   bytes (PRF_SHA256); TLS 1.3 Finished verify_data is 32 bytes (finished_key).
//   ClientHello offers SNI, the two TLS 1.3 suites, and (when 1.2 is enabled)
//   the four M4 suites. All handshake messages feed one SHA-256 transcript.
//   TLS 1.2 derives master/key-block via PRF_SHA256; TLS 1.3 uses the
//   HKDF-Expand-Label schedule and resets sequence numbers per key epoch.
//
// Wire AEAD (TLS 1.2):
//   AES-128-GCM (RFC 5288): nonce = fixed_iv[4] || explicit[8]; explicit nonce
//     (= sequence number) is transmitted; AAD = seq || type || version || len.
//   ChaCha20-Poly1305 (RFC 7905): nonce = (0x00^4 || seq_be64) XOR fixed_iv[12];
//     no explicit nonce; AAD = seq || type || version || len.
//
// Wire AEAD (TLS 1.3):
//   always outer application_data; nonce = static_iv XOR seq; AAD = the 5-byte
//   TLSCiphertext header; plaintext = content || inner content type.
//
// Errors: Corrupt (malformed lengths/truncation), AuthenticationFailed (AEAD
// tag/nonce tamper), RecordTooLarge (> the plaintext or wire record limit, or
// reader overflow), Closed (clean end of stream at a record boundary), plus the
// handshake and certificate errors below. Every pre-Established failure fails
// closed.

const cipher = @import("std_cipher.zig");
const crypto = @import("std_crypto.zig");
const ecc = @import("std_ecc.zig");
const rand = @import("std_rand.zig");
const asn1 = @import("std_asn1.zig");
const x509 = @import("std_x509.zig");
const arena_mod = @import("std_arena.zig");
const mlkem = @import("std_mlkem.zig");
const pqhybrid = @import("std_pq_hybrid.zig");
const mldsa = @import("std_mldsa.zig");
const slhdsa = @import("std_slhdsa.zig");

// TLS 1.2 caps a plaintext record fragment at 2^14 bytes. TLS 1.3 permits a
// TLSCiphertext up to 2^14 + 256 bytes (RFC 8446 §5.2); that is the framing
// ceiling for every record. AEAD protection still enforces the 2^14 plaintext
// content cap.
pub const TLS_MAX_PLAINTEXT_RECORD: usize = 16384;
pub const TLS_MAX_RECORD: usize = TLS_MAX_PLAINTEXT_RECORD;
pub const TLS_MAX_WIRE_RECORD: usize = TLS_MAX_PLAINTEXT_RECORD + 256;
pub const RECORD_HEADER_LEN: usize = 5;
pub const TLS_VERSION_12: u16 = 0x0303;
pub const TLS_VERSION_13: u16 = 0x0304;

pub const content_change_cipher_spec: u8 = 20;
pub const content_alert: u8 = 21;
pub const content_handshake: u8 = 22;
pub const content_application_data: u8 = 23;

pub const CipherSuite = enum {
    ecdsa_aes_128_gcm_sha256,
    rsa_aes_128_gcm_sha256,
    ecdsa_chacha20_poly1305_sha256,
    rsa_chacha20_poly1305_sha256,
    tls13_aes_128_gcm_sha256,
    tls13_chacha20_poly1305_sha256,
    tls13_aes_256_gcm_sha384,
};

// RFC 7301 ALPN selection. `none` means no protocol was negotiated (either the
// client did not offer one or the server selected none).
pub const AlpnProtocol = enum(u8) {
    none = 0,
    h2 = 1,
    http11 = 2,
    other = 3,
};

pub const RecordError = error{
    Corrupt,
    AuthenticationFailed,
    RecordTooLarge,
    Closed,
};

pub const RecordHeader = struct {
    content_type: u8,
    version: u16,
    length: u16,
};

fn storeU16be(out: []u8, off: usize, v: u16) void {
    out[off] = @intCast(u8, v >> 8);
    out[off + 1] = @intCast(u8, v & 0xFF);
}

fn loadU16be(in: []const u8, off: usize) u16 {
    return (@intCast(u16, in[off]) << 8) | @intCast(u16, in[off + 1]);
}

fn storeU64be(out: []u8, off: usize, v: u64) void {
    var i: usize = 0;
    while (i < 8) : (i += 1) {
        out[off + i] = @intCast(u8, (v >> @intCast(u6, (7 - i) * 8)) & 0xFF);
    }
}

fn copyBytes(dst: []u8, src: []const u8) void {
    var i: usize = 0;
    while (i < src.len) : (i += 1) dst[i] = src[i];
}

fn zeroBytes(dst: []u8) void {
    var i: usize = 0;
    while (i < dst.len) : (i += 1) dst[i] = 0;
}

fn allZeroBytes(src: []const u8) bool {
    var z: u8 = 0;
    var i: usize = 0;
    while (i < src.len) : (i += 1) z |= src[i];
    return z == 0;
}

pub fn suiteIsAesGcm(suite: CipherSuite) bool {
    if (suite == CipherSuite.ecdsa_aes_128_gcm_sha256) return true;
    if (suite == CipherSuite.rsa_aes_128_gcm_sha256) return true;
    if (suite == CipherSuite.tls13_aes_128_gcm_sha256) return true;
    if (suite == CipherSuite.tls13_aes_256_gcm_sha384) return true;
    return false;
}

pub fn suiteIsTls13(suite: CipherSuite) bool {
    if (suite == CipherSuite.tls13_aes_128_gcm_sha256) return true;
    if (suite == CipherSuite.tls13_chacha20_poly1305_sha256) return true;
    if (suite == CipherSuite.tls13_aes_256_gcm_sha384) return true;
    return false;
}

pub fn suiteIsAes256Gcm(suite: CipherSuite) bool {
    return suite == CipherSuite.tls13_aes_256_gcm_sha384;
}

pub fn suiteKeyLen(suite: CipherSuite) usize {
    if (suiteIsAes256Gcm(suite)) return 32;
    if (suiteIsAesGcm(suite)) return 16;
    return 32;
}

// TLS 1.3 hashes the transcript with the suite hash (SHA-256 or SHA-384);
// every TLS 1.2 suite in this profile uses SHA-256.
pub fn suiteHashLen(suite: CipherSuite) usize {
    if (suite == CipherSuite.tls13_aes_256_gcm_sha384) return 48;
    return 32;
}

pub fn suiteFixedIvLen(suite: CipherSuite) usize {
    if (suiteIsTls13(suite)) return 12;
    if (suiteIsAesGcm(suite)) return 4;
    return 12;
}

// --- record codec -----------------------------------------------------------

pub fn encodeRecord(content_type: u8, version: u16, payload: []const u8, out: []u8) RecordError!usize {
    if (payload.len > TLS_MAX_WIRE_RECORD) return error.RecordTooLarge;
    const total = RECORD_HEADER_LEN + payload.len;
    if (out.len < total) return error.Corrupt;
    out[0] = content_type;
    storeU16be(out, 1, version);
    storeU16be(out, 3, @intCast(u16, payload.len));
    copyBytes(out[RECORD_HEADER_LEN..total], payload);
    return total;
}

pub fn parseRecordHeader(raw: []const u8) RecordError!RecordHeader {
    if (raw.len < RECORD_HEADER_LEN) return error.Corrupt;
    const length = loadU16be(raw, 3);
    if (@intCast(usize, length) > TLS_MAX_WIRE_RECORD) return error.RecordTooLarge;
    return RecordHeader{
        .content_type = raw[0],
        .version = loadU16be(raw, 1),
        .length = length,
    };
}

pub fn decodeRecord(raw: []const u8, header: *RecordHeader, fragment: *[]const u8) RecordError!void {
    const h = try parseRecordHeader(raw);
    const need = RECORD_HEADER_LEN + @intCast(usize, h.length);
    if (raw.len < need) return error.Corrupt;
    header.* = h;
    fragment.* = raw[RECORD_HEADER_LEN..need];
}

// Incremental input buffer. `start`/`len` delimit unconsumed bytes; appends
// compact with memmove before growing, so a returned fragment stays valid until
// the next append (callers consume it before feeding more input).
pub const RecordReader = struct {
    buf: [TLS_MAX_WIRE_RECORD + RECORD_HEADER_LEN]u8,
    start: usize,
    len: usize,
    closed: bool,
};

pub fn readerInit(r: *RecordReader) void {
    r.start = 0;
    r.len = 0;
    r.closed = false;
}

pub fn readerBuffered(r: *const RecordReader) usize {
    return r.len - r.start;
}

pub fn readerAppend(r: *RecordReader, data: []const u8) RecordError!void {
    if (r.start > 0) {
        const remaining = r.len - r.start;
        var i: usize = 0;
        while (i < remaining) : (i += 1) {
            r.buf[i] = r.buf[r.start + i];
        }
        r.start = 0;
        r.len = remaining;
    }
    if (r.len + data.len > r.buf.len) return error.RecordTooLarge;
    var i: usize = 0;
    while (i < data.len) : (i += 1) {
        r.buf[r.len + i] = data[i];
    }
    r.len += data.len;
}

pub fn readerMarkClosed(r: *RecordReader) void {
    r.closed = true;
}

// true: one complete record (header + fragment) is available. false: need more
// input. Errors: RecordTooLarge (declared length), Corrupt (truncated at close),
// Closed (clean close exactly at a record boundary).
pub fn readerNext(r: *RecordReader, header: *RecordHeader, fragment: *[]const u8) RecordError!bool {
    const avail = r.len - r.start;
    if (avail == 0) {
        if (r.closed) return error.Closed;
        return false;
    }
    if (avail < RECORD_HEADER_LEN) {
        if (r.closed) return error.Corrupt;
        return false;
    }
    const h = parseRecordHeader(r.buf[r.start..r.len]) catch |e| return e;
    const need = RECORD_HEADER_LEN + @intCast(usize, h.length);
    if (avail < need) {
        if (r.closed) return error.Corrupt;
        return false;
    }
    header.* = h;
    fragment.* = r.buf[r.start + RECORD_HEADER_LEN .. r.start + need];
    r.start += need;
    return true;
}

// --- AEAD seam --------------------------------------------------------------

pub fn recordAad(seq: u64, content_type: u8, version: u16, plaintext_len: usize, out: *[13]u8) RecordError!void {
    if (plaintext_len > TLS_MAX_PLAINTEXT_RECORD) return error.RecordTooLarge;
    storeU64be(out[0..], 0, seq);
    out[8] = content_type;
    storeU16be(out[0..], 9, version);
    storeU16be(out[0..], 11, @intCast(u16, plaintext_len));
}

pub fn recordNonce(suite: CipherSuite, fixed_iv: []const u8, seq: u64, out: *[12]u8) RecordError!void {
    if (suiteIsAesGcm(suite)) {
        if (fixed_iv.len != 4) return error.Corrupt;
        copyBytes(out[0..4], fixed_iv[0..4]);
        storeU64be(out[0..], 4, seq);
        return;
    }
    if (fixed_iv.len != 12) return error.Corrupt;
    var seq_be: [8]u8 = undefined;
    storeU64be(seq_be[0..], 0, seq);
    var i: usize = 0;
    while (i < 4) : (i += 1) out[i] = fixed_iv[i];
    i = 0;
    while (i < 8) : (i += 1) out[4 + i] = seq_be[i] ^ fixed_iv[4 + i];
}

// Raw AEAD edge (no record framing); exposes the AAD input for KATs.
pub fn sealFragment(suite: CipherSuite, key: []const u8, nonce: *const [12]u8, ad: []const u8, pt: []const u8, ct: []u8, tag: *[16]u8) RecordError!void {
    if (key.len != suiteKeyLen(suite)) return error.Corrupt;
    if (ct.len != pt.len) return error.Corrupt;
    if (suiteIsAes256Gcm(suite)) {
        cipher.aes256GcmSeal(@ptrCast(*const [32]u8, key.ptr), nonce, ad, pt, ct, tag) catch return error.Corrupt;
        return;
    }
    if (suiteIsAesGcm(suite)) {
        cipher.aes128GcmSeal(@ptrCast(*const [16]u8, key.ptr), nonce, ad, pt, ct, tag) catch return error.Corrupt;
        return;
    }
    cipher.chacha20Poly1305Seal(@ptrCast(*const [32]u8, key.ptr), nonce, ad, pt, ct, tag) catch return error.Corrupt;
}

pub fn openFragment(suite: CipherSuite, key: []const u8, nonce: *const [12]u8, ad: []const u8, ct: []const u8, tag: *const [16]u8, pt: []u8) RecordError!void {
    if (key.len != suiteKeyLen(suite)) return error.Corrupt;
    if (pt.len != ct.len) return error.Corrupt;
    if (suiteIsAes256Gcm(suite)) {
        cipher.aes256GcmOpen(@ptrCast(*const [32]u8, key.ptr), nonce, ad, ct, tag, pt) catch |e| {
            if (e == error.AuthenticationFailed) return error.AuthenticationFailed;
            return error.Corrupt;
        };
        return;
    }
    if (suiteIsAesGcm(suite)) {
        cipher.aes128GcmOpen(@ptrCast(*const [16]u8, key.ptr), nonce, ad, ct, tag, pt) catch |e| {
            if (e == error.AuthenticationFailed) return error.AuthenticationFailed;
            return error.Corrupt;
        };
        return;
    }
    cipher.chacha20Poly1305Open(@ptrCast(*const [32]u8, key.ptr), nonce, ad, ct, tag, pt) catch |e| {
        if (e == error.AuthenticationFailed) return error.AuthenticationFailed;
        return error.Corrupt;
    };
}

// --- record protection ------------------------------------------------------

// Returns the protected fragment length. AES-GCM includes the 8-byte explicit
// nonce; both suites include the 16-byte tag.
pub fn protectRecord(suite: CipherSuite, key: []const u8, fixed_iv: []const u8, seq: u64, content_type: u8, version: u16, pt: []const u8, out: []u8) RecordError!usize {
    if (pt.len > TLS_MAX_PLAINTEXT_RECORD) return error.RecordTooLarge;
    if (key.len != suiteKeyLen(suite)) return error.Corrupt;
    if (fixed_iv.len != suiteFixedIvLen(suite)) return error.Corrupt;

    var aad: [13]u8 = undefined;
    try recordAad(seq, content_type, version, pt.len, &aad);

    if (suiteIsAesGcm(suite)) {
        const total = 8 + pt.len + 16;
        if (out.len < total) return error.Corrupt;
        storeU64be(out, 0, seq);
        var nonce: [12]u8 = undefined;
        copyBytes(nonce[0..4], fixed_iv[0..4]);
        storeU64be(nonce[0..], 4, seq);
        var tag: *[16]u8 = @ptrCast(*[16]u8, &out[8 + pt.len]);
        try sealFragment(suite, key, &nonce, aad[0..], pt, out[8 .. 8 + pt.len], tag);
        return total;
    }

    const total = pt.len + 16;
    if (out.len < total) return error.Corrupt;
    var nonce: [12]u8 = undefined;
    try recordNonce(suite, fixed_iv, seq, &nonce);
    var tag: *[16]u8 = @ptrCast(*[16]u8, &out[pt.len]);
    try sealFragment(suite, key, &nonce, aad[0..], pt, out[0..pt.len], tag);
    return total;
}

// Returns the plaintext length in `out`.
pub fn unprotectRecord(suite: CipherSuite, key: []const u8, fixed_iv: []const u8, seq: u64, content_type: u8, version: u16, record: []const u8, out: []u8) RecordError!usize {
    if (key.len != suiteKeyLen(suite)) return error.Corrupt;
    if (fixed_iv.len != suiteFixedIvLen(suite)) return error.Corrupt;
    if (record.len > TLS_MAX_WIRE_RECORD) return error.RecordTooLarge;

    if (suiteIsAesGcm(suite)) {
        if (record.len < 8 + 16) return error.Corrupt;
        const pt_len = record.len - 8 - 16;
        if (pt_len > TLS_MAX_PLAINTEXT_RECORD) return error.RecordTooLarge;
        if (out.len < pt_len) return error.Corrupt;
        var aad: [13]u8 = undefined;
        try recordAad(seq, content_type, version, pt_len, &aad);
        var nonce: [12]u8 = undefined;
        copyBytes(nonce[0..4], fixed_iv[0..4]);
        copyBytes(nonce[4..12], record[0..8]);
        var tag: *const [16]u8 = @ptrCast(*const [16]u8, &record[8 + pt_len]);
        try openFragment(suite, key, &nonce, aad[0..], record[8 .. 8 + pt_len], tag, out[0..pt_len]);
        return pt_len;
    }

    if (record.len < 16) return error.Corrupt;
    const pt_len = record.len - 16;
    if (pt_len > TLS_MAX_PLAINTEXT_RECORD) return error.RecordTooLarge;
    if (out.len < pt_len) return error.Corrupt;
    var aad: [13]u8 = undefined;
    try recordAad(seq, content_type, version, pt_len, &aad);
    var nonce: [12]u8 = undefined;
    try recordNonce(suite, fixed_iv, seq, &nonce);
    var tag: *const [16]u8 = @ptrCast(*const [16]u8, &record[pt_len]);
    try openFragment(suite, key, &nonce, aad[0..], record[0..pt_len], tag, out[0..pt_len]);
    return pt_len;
}

// --- TLS 1.3 record protection ---------------------------------------------

// RFC 8446 §5.3: nonce = static_iv XOR (0-padded sequence number).
fn recordNonce13(fixed_iv: []const u8, seq: u64, out: *[12]u8) RecordError!void {
    if (fixed_iv.len != 12) return error.Corrupt;
    copyBytes(out[0..12], fixed_iv[0..12]);
    var seq_be: [8]u8 = undefined;
    storeU64be(seq_be[0..], 0, seq);
    var i: usize = 0;
    while (i < 8) : (i += 1) out[4 + i] = out[4 + i] ^ seq_be[i];
}

// RFC 8446 §5.2: additional_data is the 5-byte TLSCiphertext header.
fn recordAad13(ciphertext_len: usize, out: *[5]u8) RecordError!void {
    if (ciphertext_len > TLS_MAX_WIRE_RECORD) return error.RecordTooLarge;
    out[0] = content_application_data;
    out[1] = 0x03;
    out[2] = 0x03;
    storeU16be(out[0..], 3, @intCast(u16, ciphertext_len));
}

// RFC 8446 §5.2: the AEAD plaintext is the content followed by the inner
// content type; the outer record always carries application_data. Returns the
// protected fragment length (ciphertext + 16-byte tag).
pub fn protectRecord13(suite: CipherSuite, key: []const u8, fixed_iv: []const u8, seq: u64, inner_type: u8, pt: []const u8, out: []u8) RecordError!usize {
    if (pt.len > TLS_MAX_PLAINTEXT_RECORD) return error.RecordTooLarge;
    if (key.len != suiteKeyLen(suite)) return error.Corrupt;
    if (fixed_iv.len != 12) return error.Corrupt;
    const total = pt.len + 1 + 16;
    if (out.len < total) return error.Corrupt;

    var inner: [TLS_MAX_PLAINTEXT_RECORD + 1]u8 = undefined;
    copyBytes(inner[0..pt.len], pt);
    inner[pt.len] = inner_type;

    var aad: [5]u8 = undefined;
    try recordAad13(total, &aad);
    var nonce: [12]u8 = undefined;
    try recordNonce13(fixed_iv, seq, &nonce);
    var tag: *[16]u8 = @ptrCast(*[16]u8, &out[pt.len + 1]);
    try sealFragment(suite, key, &nonce, aad[0..], inner[0 .. pt.len + 1], out[0 .. pt.len + 1], tag);
    return total;
}

// Returns the plaintext length INCLUDING the trailing inner content type byte,
// with any RFC 8446 padding zeros stripped.
pub fn unprotectRecord13(suite: CipherSuite, key: []const u8, fixed_iv: []const u8, seq: u64, record: []const u8, out: []u8) RecordError!usize {
    if (key.len != suiteKeyLen(suite)) return error.Corrupt;
    if (fixed_iv.len != 12) return error.Corrupt;
    if (record.len > TLS_MAX_WIRE_RECORD) return error.RecordTooLarge;
    if (record.len < 1 + 16) return error.Corrupt;
    const pt_len = record.len - 16;
    if (pt_len > TLS_MAX_WIRE_RECORD - 16) return error.RecordTooLarge;
    if (out.len < pt_len) return error.Corrupt;

    var aad: [5]u8 = undefined;
    try recordAad13(record.len, &aad);
    var nonce: [12]u8 = undefined;
    try recordNonce13(fixed_iv, seq, &nonce);
    var tag: *const [16]u8 = @ptrCast(*const [16]u8, &record[pt_len]);
    try openFragment(suite, key, &nonce, aad[0..], record[0..pt_len], tag, out[0..pt_len]);
    var end = pt_len;
    while (end > 0 and out[end - 1] == 0) end -= 1;
    if (end == 0) return error.Corrupt;
    if (end > TLS_MAX_PLAINTEXT_RECORD + 1) return error.RecordTooLarge;
    return end;
}

// ---------------------------------------------------------------------------
// TLS 1.2 handshake (spec §5.6)
// ---------------------------------------------------------------------------

// Reassembly cap for one handshake message. A certificate chain larger than a
// single 16 KiB record arrives as several TLS record fragments; 64 KiB admits
// real multi-record chains while keeping TlsSession fixed-size.
pub const TLS_HANDSHAKE_MAX: usize = 65536;
pub const TLS_FINISHED_LEN: usize = 12;
const TLS_PENDING_MAX: usize = 8192;
const TLS_APP_MAX: usize = TLS_MAX_RECORD * 2;
const TLS_MAX_PLAINTEXT_PER_RECORD: usize = TLS_MAX_PLAINTEXT_RECORD;

const hs_hello_request: u8 = 0;
const hs_client_hello: u8 = 1;
const hs_server_hello: u8 = 2;
const hs_new_session_ticket: u8 = 4;
const hs_encrypted_extensions: u8 = 8;
const hs_certificate: u8 = 11;
const hs_certificate_request: u8 = 13;
const hs_server_key_exchange: u8 = 12;
const hs_server_hello_done: u8 = 14;
const hs_certificate_verify: u8 = 15;
const hs_client_key_exchange: u8 = 16;
const hs_finished: u8 = 20;
const hs_key_update: u8 = 24;

const group_secp256r1: u16 = 0x0017;
const group_secp384r1: u16 = 0x0018;
const group_secp521r1: u16 = 0x0019;
const group_x25519: u16 = 0x001D;
// RFC 10024 registered hybrid groups (handshake wiring lands in Task 11).
const group_x25519_mlkem768: u16 = 0x11EC;
const group_secp256r1_mlkem768: u16 = 0x11EB;

const sig_ecdsa_sha256: u16 = 0x0403;
const sig_ecdsa_sha384: u16 = 0x0503;
const sig_ecdsa_sha512: u16 = 0x0603;
const sig_rsa_pkcs1_sha256: u16 = 0x0401;
const sig_rsa_pkcs1_sha384: u16 = 0x0501;
const sig_rsa_pkcs1_sha512: u16 = 0x0601;
const sig_rsa_pss_rsae_sha256: u16 = 0x0804;
const sig_rsa_pss_rsae_sha384: u16 = 0x0805;
const sig_rsa_pss_rsae_sha512: u16 = 0x0806;
const sig_rsa_pkcs1_sha1: u16 = 0x0201;

// IANA TLS SignatureScheme values for the NIST CSOR PQ algorithms (preflight
// table): ML-DSA 0x0904..0x0906 and SLH-DSA 0x0911..0x091C.
const sig_mldsa44: u16 = 0x0904;
const sig_mldsa65: u16 = 0x0905;
const sig_mldsa87: u16 = 0x0906;
const sig_slh_sha2_128s: u16 = 0x0911;
const sig_slh_sha2_128f: u16 = 0x0912;
const sig_slh_sha2_192s: u16 = 0x0913;
const sig_slh_sha2_192f: u16 = 0x0914;
const sig_slh_sha2_256s: u16 = 0x0915;
const sig_slh_sha2_256f: u16 = 0x0916;
const sig_slh_shake_128s: u16 = 0x0917;
const sig_slh_shake_128f: u16 = 0x0918;
const sig_slh_shake_192s: u16 = 0x0919;
const sig_slh_shake_192f: u16 = 0x091A;
const sig_slh_shake_256s: u16 = 0x091B;
const sig_slh_shake_256f: u16 = 0x091C;

// RFC 8446 §4.1.3: a 1.3-capable server negotiating TLS 1.2 sets the last 8
// bytes of ServerHello.random to this value.
const downgrade_sentinel = [_]u8{ 0x44, 0x4F, 0x57, 0x4E, 0x47, 0x52, 0x44, 0x01 };

const suite_ecdsa_aes_128_gcm_sha256: u16 = 0xC02B;
const suite_rsa_aes_128_gcm_sha256: u16 = 0xC02F;
const suite_ecdsa_chacha20_poly1305_sha256: u16 = 0xCCA9;
const suite_rsa_chacha20_poly1305_sha256: u16 = 0xCCA8;
const suite_tls13_aes_128_gcm_sha256: u16 = 0x1301;
const suite_tls13_aes_256_gcm_sha384: u16 = 0x1302;
const suite_tls13_chacha20_poly1305_sha256: u16 = 0x1303;

const ext_server_name: u16 = 0x0000;
const ext_supported_groups: u16 = 0x000A;
const ext_ec_point_formats: u16 = 0x000B;
const ext_signature_algorithms: u16 = 0x000D;
const ext_extended_master_secret: u16 = 0x0017;
const ext_supported_versions: u16 = 0x002B;
const ext_key_share: u16 = 0x0033;
const ext_alpn: u16 = 0x0010;
const ext_cookie: u16 = 0x002C;
const suite_empty_renegotiation_info_scsv: u16 = 0x00FF;

const hs_message_hash: u8 = 254;

// RFC 8446 §4.1.3 HelloRetryRequest magic ServerHello.random.
const hrr_random = [_]u8{
    0xCF, 0x21, 0xAD, 0x74, 0xE5, 0x9A, 0x61, 0x11,
    0xBE, 0x1D, 0x8C, 0x02, 0x1E, 0x65, 0xB8, 0x91,
    0xC2, 0xA2, 0x11, 0x16, 0x7A, 0xBB, 0x8C, 0x5E,
    0x07, 0x9E, 0x09, 0xE2, 0xC8, 0xA8, 0x33, 0x9C,
};

const OID_EC_PUBLIC_KEY = [_]u8{ 0x2a, 0x86, 0x48, 0xce, 0x3d, 0x02, 0x01 };
const OID_PRIME256V1 = [_]u8{ 0x2a, 0x86, 0x48, 0xce, 0x3d, 0x03, 0x01, 0x07 };
const OID_SECP384R1 = [_]u8{ 0x2b, 0x81, 0x04, 0x00, 0x22 };
const OID_SECP521R1 = [_]u8{ 0x2b, 0x81, 0x04, 0x00, 0x23 };
const OID_RSA_ENCRYPTION = [_]u8{ 0x2a, 0x86, 0x48, 0x86, 0xf7, 0x0d, 0x01, 0x01, 0x01 };

// NIST CSOR PQ signature/SPKI OIDs (no parameters), matching std_x509.
const OID_MLDSA44 = [_]u8{ 0x60, 0x86, 0x48, 0x01, 0x65, 0x03, 0x04, 0x03, 0x11 };
const OID_MLDSA65 = [_]u8{ 0x60, 0x86, 0x48, 0x01, 0x65, 0x03, 0x04, 0x03, 0x12 };
const OID_MLDSA87 = [_]u8{ 0x60, 0x86, 0x48, 0x01, 0x65, 0x03, 0x04, 0x03, 0x13 };
const OID_SLH_SHA2_128S = [_]u8{ 0x60, 0x86, 0x48, 0x01, 0x65, 0x03, 0x04, 0x03, 0x14 };
const OID_SLH_SHA2_128F = [_]u8{ 0x60, 0x86, 0x48, 0x01, 0x65, 0x03, 0x04, 0x03, 0x15 };
const OID_SLH_SHA2_192S = [_]u8{ 0x60, 0x86, 0x48, 0x01, 0x65, 0x03, 0x04, 0x03, 0x16 };
const OID_SLH_SHA2_192F = [_]u8{ 0x60, 0x86, 0x48, 0x01, 0x65, 0x03, 0x04, 0x03, 0x17 };
const OID_SLH_SHA2_256S = [_]u8{ 0x60, 0x86, 0x48, 0x01, 0x65, 0x03, 0x04, 0x03, 0x18 };
const OID_SLH_SHA2_256F = [_]u8{ 0x60, 0x86, 0x48, 0x01, 0x65, 0x03, 0x04, 0x03, 0x19 };
const OID_SLH_SHAKE_128S = [_]u8{ 0x60, 0x86, 0x48, 0x01, 0x65, 0x03, 0x04, 0x03, 0x1a };
const OID_SLH_SHAKE_128F = [_]u8{ 0x60, 0x86, 0x48, 0x01, 0x65, 0x03, 0x04, 0x03, 0x1b };
const OID_SLH_SHAKE_192S = [_]u8{ 0x60, 0x86, 0x48, 0x01, 0x65, 0x03, 0x04, 0x03, 0x1c };
const OID_SLH_SHAKE_192F = [_]u8{ 0x60, 0x86, 0x48, 0x01, 0x65, 0x03, 0x04, 0x03, 0x1d };
const OID_SLH_SHAKE_256S = [_]u8{ 0x60, 0x86, 0x48, 0x01, 0x65, 0x03, 0x04, 0x03, 0x1e };
const OID_SLH_SHAKE_256F = [_]u8{ 0x60, 0x86, 0x48, 0x01, 0x65, 0x03, 0x04, 0x03, 0x1f };

pub const TlsError = error{
    BadAction,
    AppTooLarge,
    OutputTooSmall,
    BadConfig,
    HandshakeFailed,
    UnsupportedVersion,
    UnsupportedSuite,
    UnsupportedGroup,
    CertificateExpired,
    CertificateNotYetValid,
    UnknownIssuer,
    HostnameMismatch,
    BadSignature,
    ChainTooLong,
    UnsupportedAlgorithm,
    Corrupt,
    AuthenticationFailed,
    RecordTooLarge,
    Closed,
    WeakPublicKey,
    InvalidPrivateKey,
    InvalidPublicKey,
};

pub const TlsReason = enum(u8) {
    none,
    cr_after_certificate,
    duplicate_cr,
    post_handshake_cr,
    certificate_required,
};

pub const TlsAlert = struct {
    seen: bool,
    level: u8,
    code: u8,
    flight: u8,
};

pub const ALERT_FLIGHT_NONE: u8 = 0;
pub const ALERT_FLIGHT_PRE_KEY_PLAINTEXT: u8 = 1;
pub const ALERT_FLIGHT_TLS12_ENCRYPTED: u8 = 2;
pub const ALERT_FLIGHT_TLS13_INNER: u8 = 3;

const AlertNameEntry = struct {
    code: u8,
    name: []const u8,
};

const alert_name_table = [_]AlertNameEntry{
    .{ .code = 40, .name = "handshake_failure" },
    .{ .code = 42, .name = "bad_certificate" },
    .{ .code = 43, .name = "unsupported_certificate" },
    .{ .code = 45, .name = "certificate_expired" },
    .{ .code = 48, .name = "unknown_ca" },
    .{ .code = 49, .name = "access_denied" },
    .{ .code = 51, .name = "decrypt_error" },
    .{ .code = 70, .name = "protocol_version" },
    .{ .code = 116, .name = "certificate_required" },
};

pub const TlsAction = union(enum) {
    send: []const u8,
    recv: usize,
    wait: u32,
    established: void,
    closed: void,
};

pub const TrustMode = enum(u8) { ca = 0, tofu = 1 };

pub const TlsConfig = struct {
    hostname: []const u8,
    store: *x509.TrustStore,
    rng: *rand.Xoshiro256,
    now_unix: i64,
    min_version: u16,
    max_version: u16,
    // `.ca` verifies the chain/hostname/validity through `store`. `.tofu`
    // skips chain trust (the store may be empty) but still parses the leaf and
    // verifies CertificateVerify; the caller pins the reported fingerprint.
    trust_mode: TrustMode,
    // X.509 chain policy used in `.ca` mode. Initialized explicitly to the
    // strict policy; nameConstraints is explicitly unenforced.
    x509_policy: x509.X509Policy,
    // Offer ALPN `h2` then `http/1.1`. `false` emits no extension, keeping the
    // pre-ALPN ClientHello wire image byte-identical.
    alpn_h2: bool,
    // Offer ChaCha20-Poly1305 / x25519 first. `false` preserves the original
    // suite and supported-group order byte-for-byte.
    prefer_chacha20: bool,
    // Offer TLS_AES_256_GCM_SHA384 (0x1302). `false` keeps the pre-9B
    // ClientHello wire image byte-identical. (This dialect has no struct
    // field defaults; all initializers set it explicitly.)
    offer_aes256: bool,
    // Offer the RFC 10024 hybrid groups and PQ signature schemes. `false`
    // keeps every pre-11A ClientHello/handshake byte-identical. (No struct
    // field defaults in this dialect; all initializers set it explicitly.)
    offer_pq: bool,
};

pub const HandshakeState = enum {
    SendClientHello,
    RecvServerHello,
    RecvEncryptedExtensions,
    RecvCertificate,
    RecvServerKeyExchange,
    RecvServerHelloDone,
    SendClientKeyExchange,
    SendChangeCipherSpec,
    SendFinished,
    RecvChangeCipherSpec,
    RecvCertificateVerify,
    RecvFinished,
    Established,
    Error,
};

const PeerKey = struct {
    // 1 = ECDSA P-256, 2 = RSA, 3 = ECDSA P-384, 4 = ECDSA P-521,
    // 0x10..0x12 = ML-DSA-44/65/87, 0x20..0x2B = SLH-DSA
    // SHA2/SHAKE 128s/128f/192s/192f/256s/256f.
    kind: u8,
    ec_pub: [65]u8,
    p384_pub: [97]u8,
    p521_pub: [133]u8,
    rsa_n: [512]u8,
    rsa_n_len: usize,
    rsa_e: u32,
    mldsa_pub: [2592]u8,
    mldsa_pub_len: usize,
    slhdsa_pub: [64]u8,
    slhdsa_pub_len: usize,
};

pub const TlsSession = struct {
    cfg: TlsConfig,
    state: HandshakeState,
    reader: RecordReader,
    hs_buf: [TLS_HANDSHAKE_MAX]u8,
    hs_len: usize,
    transcript_sha256: crypto.Sha256,
    transcript_sha384: crypto.Sha384,
    client_random: [32]u8,
    server_random: [32]u8,
    version: u16,
    suite: CipherSuite,
    alpn: AlpnProtocol,
    peer_group: u16,
    peer_pub: [133]u8,
    peer_pub_len: usize,
    peer_key: PeerKey,
    peer_cert_verify_len: usize,
    // CertificateVerify scheme (TLS 1.3) or ServerKeyExchange scheme (1.2).
    peer_cert_sig_alg: u16,
    // Sha-256 of the peer leaf DER plus its notAfter; exposed through
    // `tlsPeerFingerprintSha256` and `tlsPeerNotAfter` without exposing DER.
    peer_fingerprint: [32]u8,
    peer_fingerprint_valid: bool,
    peer_not_after: i64,
    peer_cert_valid: bool,
    // True when `offer_pq` was set but the server selected a classical group.
    fallback_used: bool,
    // Client authentication request state (CertificateRequest, type 13).
    client_auth_requested: bool,
    cert_req_ctx: [256]u8,
    cert_req_ctx_len: u8,
    cr_seen_in_state: bool,
    last_reason: TlsReason,
    last_alert: TlsAlert,
    // RFC 7627 extended master secret (TLS 1.2). `ems_session_hash` holds the
    // SHA-256 transcript hash at master-secret derivation when negotiated.
    ems_offered: bool,
    ems_negotiated: bool,
    ems_session_hash: [32]u8,
    ems_session_hash_valid: bool,
    // RFC 8446 HelloRetryRequest state. `ch1_sha*` snapshot the transcript
    // after the first ClientHello so message_hash(ClientHello1) can be
    // recomputed under the HRR-selected hash. `hrr_cookie` holds the raw
    // cookie extension_data (including its 2-byte length prefix) to echo.
    hrr_done: bool,
    hrr_group: u16,
    hrr_cookie_len: usize,
    hrr_cookie: [1024]u8,
    hrr_p256_priv: [32]u8,
    hrr_p256_pub: [65]u8,
    hrr_p384_priv: [48]u8,
    hrr_p384_pub: [97]u8,
    hrr_p521_priv: [66]u8,
    hrr_p521_pub: [133]u8,
    client_p384_priv: [48]u8,
    client_p384_pub: [97]u8,
    client_p521_priv: [66]u8,
    client_p521_pub: [133]u8,
    ch1_sha256: crypto.Sha256,
    ch1_sha384: crypto.Sha384,
    // Client hybrid key-exchange state: one ML-KEM-768 decapsulation key and
    // one ECDHE private key per offered RFC 10024 group.
    pq_x_dk: [3168]u8,
    pq_x_dk_len: usize,
    pq_x_priv: [32]u8,
    pq_x_ready: bool,
    pq_p_dk: [3168]u8,
    pq_p_dk_len: usize,
    pq_p_priv: [32]u8,
    pq_p_ready: bool,
    client_priv: [32]u8,
    client_pub: [32]u8,
    early_secret: [48]u8,
    handshake_secret: [48]u8,
    master_secret: [48]u8,
    client_hs_secret: [48]u8,
    server_hs_secret: [48]u8,
    client_app_secret: [48]u8,
    server_app_secret: [48]u8,
    pre_master: [66]u8,
    pre_master_len: usize,
    master: [48]u8,
    client_key: [32]u8,
    server_key: [32]u8,
    client_iv: [12]u8,
    server_iv: [12]u8,
    write_seq: u64,
    read_seq: u64,
    write_cipher: bool,
    read_cipher: bool,
    closed: bool,
    pending: [TLS_PENDING_MAX]u8,
    pending_len: usize,
    app: [TLS_APP_MAX]u8,
    app_start: usize,
    app_end: usize,
};

fn putU16(out: []u8, off: usize, v: u16) void {
    storeU16be(out, off, v);
}

fn putU24(out: []u8, off: usize, v: usize) void {
    out[off] = @intCast(u8, (v >> 16) & 0xFF);
    out[off + 1] = @intCast(u8, (v >> 8) & 0xFF);
    out[off + 2] = @intCast(u8, v & 0xFF);
}

fn loadU24(in: []const u8, off: usize) usize {
    return (@intCast(usize, in[off]) << 16) |
        (@intCast(usize, in[off + 1]) << 8) |
        @intCast(usize, in[off + 2]);
}

fn eqSlice(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (a[i] != b[i]) return false;
    }
    return true;
}

fn fillRandom(rng: *rand.Xoshiro256, out: []u8) void {
    var i: usize = 0;
    while (i < out.len) {
        const v: u64 = rand.xoshiroNext(rng);
        var j: usize = 0;
        while (j < 8 and i < out.len) : (j += 1) {
            out[i] = @intCast(u8, (v >> @intCast(u6, (7 - j) * 8)) & 0xFF);
            i += 1;
        }
    }
}

fn prfSha256(secret: []const u8, label: []const u8, seed: []const u8, out: []u8) void {
    var a: [32]u8 = undefined;
    var h = crypto.hmacSha256Init(secret);
    crypto.hmacSha256Update(&h, label);
    crypto.hmacSha256Update(&h, seed);
    crypto.hmacSha256Final(&h, &a);

    var off: usize = 0;
    while (off < out.len) {
        var t: [32]u8 = undefined;
        var h2 = crypto.hmacSha256Init(secret);
        crypto.hmacSha256Update(&h2, a[0..]);
        crypto.hmacSha256Update(&h2, label);
        crypto.hmacSha256Update(&h2, seed);
        crypto.hmacSha256Final(&h2, &t);
        var take: usize = out.len - off;
        if (take > 32) take = 32;
        copyBytes(out[off .. off + take], t[0..take]);
        off += take;

        var na: [32]u8 = undefined;
        var ha = crypto.hmacSha256Init(secret);
        crypto.hmacSha256Update(&ha, a[0..]);
        crypto.hmacSha256Final(&ha, &na);
        a = na;
    }
}

fn transcriptUpdate(sess: *TlsSession, data: []const u8) void {
    crypto.sha256Update(&sess.transcript_sha256, data);
    crypto.sha384Update(&sess.transcript_sha384, data);
}

// Hash the running transcript with the negotiated suite hash. The returned
// slice aliases `out` and is 32 (SHA-256) or 48 (SHA-384) bytes.
fn transcriptHash(sess: *const TlsSession, suite: CipherSuite, out: *[48]u8) []const u8 {
    if (suiteHashLen(suite) == 48) {
        var h = sess.transcript_sha384;
        crypto.sha384Final(&h, out);
        return out[0..48];
    }
    var h = sess.transcript_sha256;
    var d: [32]u8 = undefined;
    crypto.sha256Final(&h, &d);
    copyBytes(out[0..32], d[0..]);
    return out[0..32];
}

// RFC 8446 §7.1 HKDF-Expand-Label; the label is prefixed with "tls13 ".
// The secret (PRK) length selects the HKDF hash: 32 = SHA-256, 48 = SHA-384.
fn hkdfExpandLabel(secret: []const u8, label: []const u8, context: []const u8, out: []u8) TlsError!void {
    if (secret.len != 32 and secret.len != 48) return error.Corrupt;
    if (label.len + 6 > 255) return error.Corrupt;
    if (context.len > 255) return error.Corrupt;
    if (out.len > 65535) return error.Corrupt;
    var info: [128]u8 = undefined;
    var n: usize = 0;
    if (2 + 1 + 6 + label.len + 1 + context.len > info.len) return error.Corrupt;
    info[n] = @intCast(u8, out.len >> 8);
    n += 1;
    info[n] = @intCast(u8, out.len & 0xFF);
    n += 1;
    info[n] = @intCast(u8, 6 + label.len);
    n += 1;
    copyBytes(info[n .. n + 6], "tls13 ");
    n += 6;
    copyBytes(info[n .. n + label.len], label);
    n += label.len;
    info[n] = @intCast(u8, context.len);
    n += 1;
    copyBytes(info[n .. n + context.len], context);
    n += context.len;
    if (secret.len == 48) {
        const prk: *const [48]u8 = @ptrCast(*const [48]u8, secret.ptr);
        crypto.hkdfExpandSha384(prk, info[0..n], out) catch return error.Corrupt;
    } else {
        const prk: *const [32]u8 = @ptrCast(*const [32]u8, secret.ptr);
        crypto.hkdfExpand(prk, info[0..n], out) catch return error.Corrupt;
    }
}

fn deriveSecret(secret: []const u8, label: []const u8, sess: *const TlsSession, suite: CipherSuite, out: []u8) TlsError!void {
    var th: [48]u8 = undefined;
    const h = transcriptHash(sess, suite, &th);
    try hkdfExpandLabel(secret, label, h, out[0..h.len]);
}

fn deriveKeyIv(secret: []const u8, suite: CipherSuite, key_out: []u8, iv_out: []u8) TlsError!void {
    const klen = suiteKeyLen(suite);
    if (key_out.len < klen) return error.Corrupt;
    if (iv_out.len < 12) return error.Corrupt;
    try hkdfExpandLabel(secret, "key", "", key_out[0..klen]);
    if (klen < key_out.len) {
        var i: usize = klen;
        while (i < key_out.len) : (i += 1) key_out[i] = 0;
    }
    try hkdfExpandLabel(secret, "iv", "", iv_out[0..12]);
}

// RFC 8446 §5.3: application_traffic_secret_N+1 =
// HKDF-Expand-Label(application_traffic_secret_N, "traffic upd", "", Hash.length).
fn rekeyRead13(sess: *TlsSession) TlsError!void {
    const hlen = suiteHashLen(sess.suite);
    var next: [48]u8 = undefined;
    zeroBytes(next[0..]);
    try hkdfExpandLabel(sess.server_app_secret[0..hlen], "traffic upd", "", next[0..hlen]);
    copyBytes(sess.server_app_secret[0..hlen], next[0..hlen]);
    try deriveKeyIv(sess.server_app_secret[0..hlen], sess.suite,
        sess.server_key[0..], sess.server_iv[0..]);
    sess.read_seq = 0;
}

fn rekeyWrite13(sess: *TlsSession) TlsError!void {
    const hlen = suiteHashLen(sess.suite);
    var next: [48]u8 = undefined;
    zeroBytes(next[0..]);
    try hkdfExpandLabel(sess.client_app_secret[0..hlen], "traffic upd", "", next[0..hlen]);
    copyBytes(sess.client_app_secret[0..hlen], next[0..hlen]);
    try deriveKeyIv(sess.client_app_secret[0..hlen], sess.suite,
        sess.client_key[0..], sess.client_iv[0..]);
    sess.write_seq = 0;
}

fn finishedVerify13(secret: []const u8, sess: *const TlsSession, suite: CipherSuite, out: []u8) TlsError!void {
    const hlen = suiteHashLen(suite);
    var fk: [48]u8 = undefined;
    try hkdfExpandLabel(secret, "finished", "", fk[0..hlen]);
    var th: [48]u8 = undefined;
    const h = transcriptHash(sess, suite, &th);
    if (hlen == 48) {
        var d: [48]u8 = undefined;
        crypto.hmacSha384(fk[0..48], h, &d);
        copyBytes(out[0..48], d[0..]);
    } else {
        var d: [32]u8 = undefined;
        crypto.hmacSha256(fk[0..32], h, &d);
        copyBytes(out[0..32], d[0..]);
    }
}

fn suiteFromId(id: u16) TlsError!CipherSuite {
    if (id == suite_ecdsa_aes_128_gcm_sha256) return CipherSuite.ecdsa_aes_128_gcm_sha256;
    if (id == suite_rsa_aes_128_gcm_sha256) return CipherSuite.rsa_aes_128_gcm_sha256;
    if (id == suite_ecdsa_chacha20_poly1305_sha256) return CipherSuite.ecdsa_chacha20_poly1305_sha256;
    if (id == suite_rsa_chacha20_poly1305_sha256) return CipherSuite.rsa_chacha20_poly1305_sha256;
    if (id == suite_tls13_aes_128_gcm_sha256) return CipherSuite.tls13_aes_128_gcm_sha256;
    if (id == suite_tls13_chacha20_poly1305_sha256) return CipherSuite.tls13_chacha20_poly1305_sha256;
    if (id == suite_tls13_aes_256_gcm_sha384) return CipherSuite.tls13_aes_256_gcm_sha384;
    return error.UnsupportedSuite;
}

// Append the ALPN ClientHello extension (RFC 7301): ProtocolNameList with
// `h2` then `http/1.1`. Returns the new write offset.
fn writeAlpnExtension(msg: []u8, off_in: usize) usize {
    var off = off_in;
    putU16(msg, off, ext_alpn);
    off += 2;
    putU16(msg, off, 14); // extension_data length: 2 + 12
    off += 2;
    putU16(msg, off, 12); // ProtocolNameList content length
    off += 2;
    msg[off] = 2;
    off += 1;
    msg[off] = 'h';
    off += 1;
    msg[off] = '2';
    off += 1;
    msg[off] = 8;
    off += 1;
    copyBytes(msg[off .. off + 8], "http/1.1");
    off += 8;
    return off;
}

// Parse the server's ALPN extension (ServerHello for TLS 1.2, EncryptedExtensions
// for TLS 1.3). The wire encoding is a ProtocolNameList carrying exactly one
// selected name. Fail closed when the selection was not offered.
fn parseAlpnExtension(sess: *TlsSession, data: []const u8) TlsError!void {
    if (!sess.cfg.alpn_h2) return error.HandshakeFailed;
    if (data.len < 2) return error.Corrupt;
    const list_len = @intCast(usize, loadU16be(data, 0));
    if (list_len == 0 or 2 + list_len != data.len) return error.Corrupt;
    const end = 2 + list_len;
    var pos: usize = 2;
    var count: usize = 0;
    while (pos < end) {
        const n = @intCast(usize, data[pos]);
        pos += 1;
        if (n == 0 or n > end - pos) return error.Corrupt;
        if (eqSlice(data[pos .. pos + n], "h2")) {
            sess.alpn = .h2;
        } else if (eqSlice(data[pos .. pos + n], "http/1.1")) {
            sess.alpn = .http11;
        } else {
            return error.HandshakeFailed;
        }
        pos += n;
        count += 1;
    }
    if (count != 1) return error.HandshakeFailed;
}

fn derIntFixed(data: []const u8, out: []u8) TlsError!void {
    if (data.len == 0) return error.BadSignature;
    if ((data[0] & 0x80) != 0) return error.BadSignature;
    var start: usize = 0;
    while (start < data.len and data[start] == 0) : (start += 1) {}
    if (start >= data.len) return error.BadSignature;
    const n = data.len - start;
    if (n > out.len) return error.BadSignature;
    var i: usize = 0;
    while (i < out.len) : (i += 1) out[i] = 0;
    i = 0;
    while (i < n) : (i += 1) out[out.len - n + i] = data[start + i];
}

fn parseEcdsaSigInto(sig: []const u8, r_out: []u8, s_out: []u8) TlsError!void {
    var r = asn1.asn1Init(sig);
    const seq = asn1.asn1ReadTlv(&r) catch return error.BadSignature;
    if (seq.cls != asn1.TagClass.universal or seq.tag != 16 or !seq.constructed) return error.BadSignature;
    if (asn1.asn1Remaining(&r) != 0) return error.BadSignature;
    var sr = asn1.asn1Init(seq.data);
    const ri = asn1.asn1ReadTlv(&sr) catch return error.BadSignature;
    const si = asn1.asn1ReadTlv(&sr) catch return error.BadSignature;
    if (asn1.asn1Remaining(&sr) != 0) return error.BadSignature;
    if (ri.cls != asn1.TagClass.universal or ri.tag != 2 or ri.constructed) return error.BadSignature;
    if (si.cls != asn1.TagClass.universal or si.tag != 2 or si.constructed) return error.BadSignature;
    try derIntFixed(ri.data, r_out);
    try derIntFixed(si.data, s_out);
}

fn parseEcdsaSig(sig: []const u8, r_out: *[32]u8, s_out: *[32]u8) TlsError!void {
    try parseEcdsaSigInto(sig, r_out[0..], s_out[0..]);
}

fn parsePeerKey(spki: []const u8, out: *PeerKey) TlsError!void {
    var r = asn1.asn1Init(spki);
    const seq = asn1.asn1ReadTlv(&r) catch return error.Corrupt;
    if (seq.cls != asn1.TagClass.universal or seq.tag != 16 or !seq.constructed) return error.Corrupt;
    if (asn1.asn1Remaining(&r) != 0) return error.Corrupt;
    var sr = asn1.asn1Init(seq.data);
    const alg = asn1.asn1ReadTlv(&sr) catch return error.Corrupt;
    const bits = asn1.asn1ReadTlv(&sr) catch return error.Corrupt;
    if (asn1.asn1Remaining(&sr) != 0) return error.Corrupt;
    if (alg.cls != asn1.TagClass.universal or alg.tag != 16 or !alg.constructed) return error.Corrupt;
    if (bits.cls != asn1.TagClass.universal or bits.tag != 3 or bits.constructed) return error.Corrupt;
    if (bits.data.len < 2 or bits.data[0] != 0) return error.Corrupt;

    var ar = asn1.asn1Init(alg.data);
    const oid = asn1.asn1ReadTlv(&ar) catch return error.Corrupt;
    if (oid.cls != asn1.TagClass.universal or oid.tag != 6 or oid.constructed) return error.Corrupt;

    const key = bits.data[1..];
    if (eqSlice(oid.data, OID_EC_PUBLIC_KEY[0..])) {
        if (asn1.asn1Remaining(&ar) == 0) return error.UnsupportedAlgorithm;
        const curve = asn1.asn1ReadTlv(&ar) catch return error.Corrupt;
        if (curve.cls != asn1.TagClass.universal or curve.tag != 6 or curve.constructed) return error.Corrupt;
        if (eqSlice(curve.data, OID_PRIME256V1[0..])) {
            if (key.len != 65 or key[0] != 0x04) return error.UnsupportedAlgorithm;
            out.kind = 1;
            copyBytes(out.ec_pub[0..65], key);
            return;
        }
        if (eqSlice(curve.data, OID_SECP384R1[0..])) {
            if (key.len != 97 or key[0] != 0x04) return error.UnsupportedAlgorithm;
            out.kind = 3;
            copyBytes(out.p384_pub[0..97], key);
            return;
        }
        if (eqSlice(curve.data, OID_SECP521R1[0..])) {
            if (key.len != 133 or key[0] != 0x04) return error.UnsupportedAlgorithm;
            out.kind = 4;
            copyBytes(out.p521_pub[0..133], key);
            return;
        }
        return error.UnsupportedAlgorithm;
    }
    if (eqSlice(oid.data, OID_RSA_ENCRYPTION[0..])) {
        var kr = asn1.asn1Init(key);
        const kseq = asn1.asn1ReadTlv(&kr) catch return error.Corrupt;
        if (kseq.cls != asn1.TagClass.universal or kseq.tag != 16 or !kseq.constructed) return error.Corrupt;
        if (asn1.asn1Remaining(&kr) != 0) return error.Corrupt;
        var ksr = asn1.asn1Init(kseq.data);
        const mod = asn1.asn1ReadTlv(&ksr) catch return error.Corrupt;
        const exp = asn1.asn1ReadTlv(&ksr) catch return error.Corrupt;
        if (asn1.asn1Remaining(&ksr) != 0) return error.Corrupt;
        if (mod.cls != asn1.TagClass.universal or mod.tag != 2 or mod.constructed) return error.Corrupt;
        if (exp.cls != asn1.TagClass.universal or exp.tag != 2 or exp.constructed) return error.Corrupt;
        if (mod.data.len == 0 or (mod.data[0] & 0x80) != 0) return error.BadSignature;
        var ms: usize = 0;
        while (ms < mod.data.len and mod.data[ms] == 0) : (ms += 1) {}
        if (ms >= mod.data.len) return error.BadSignature;
        const n = mod.data[ms..];
        if (n.len > out.rsa_n.len) return error.BadSignature;
        copyBytes(out.rsa_n[0..n.len], n);
        out.rsa_n_len = n.len;
        if (exp.data.len == 0 or (exp.data[0] & 0x80) != 0) return error.BadSignature;
        var es: usize = 0;
        while (es < exp.data.len and exp.data[es] == 0) : (es += 1) {}
        if (es >= exp.data.len or exp.data.len - es > 4) return error.UnsupportedAlgorithm;
        var e: u32 = 0;
        var i: usize = es;
        while (i < exp.data.len) : (i += 1) e = (e << 8) | @intCast(u32, exp.data[i]);
        if (e == 0) return error.BadSignature;
        out.rsa_e = e;
        out.kind = 2;
        return;
    }
    if (eqSlice(oid.data, OID_MLDSA44[0..])) {
        if (key.len != mldsa.mldsa44.pk_bytes) return error.UnsupportedAlgorithm;
        out.kind = 0x10;
        copyBytes(out.mldsa_pub[0..key.len], key);
        out.mldsa_pub_len = key.len;
        return;
    }
    if (eqSlice(oid.data, OID_MLDSA65[0..])) {
        if (key.len != mldsa.mldsa65.pk_bytes) return error.UnsupportedAlgorithm;
        out.kind = 0x11;
        copyBytes(out.mldsa_pub[0..key.len], key);
        out.mldsa_pub_len = key.len;
        return;
    }
    if (eqSlice(oid.data, OID_MLDSA87[0..])) {
        if (key.len != mldsa.mldsa87.pk_bytes) return error.UnsupportedAlgorithm;
        out.kind = 0x12;
        copyBytes(out.mldsa_pub[0..key.len], key);
        out.mldsa_pub_len = key.len;
        return;
    }
    if (eqSlice(oid.data, OID_SLH_SHA2_128S[0..])) {
        if (key.len != slhdsa.slh_sha2_128s.pk_bytes) return error.UnsupportedAlgorithm;
        out.kind = 0x20;
        copyBytes(out.slhdsa_pub[0..key.len], key);
        out.slhdsa_pub_len = key.len;
        return;
    }
    if (eqSlice(oid.data, OID_SLH_SHA2_128F[0..])) {
        if (key.len != slhdsa.slh_sha2_128f.pk_bytes) return error.UnsupportedAlgorithm;
        out.kind = 0x21;
        copyBytes(out.slhdsa_pub[0..key.len], key);
        out.slhdsa_pub_len = key.len;
        return;
    }
    if (eqSlice(oid.data, OID_SLH_SHA2_192S[0..])) {
        if (key.len != slhdsa.slh_sha2_192s.pk_bytes) return error.UnsupportedAlgorithm;
        out.kind = 0x22;
        copyBytes(out.slhdsa_pub[0..key.len], key);
        out.slhdsa_pub_len = key.len;
        return;
    }
    if (eqSlice(oid.data, OID_SLH_SHA2_192F[0..])) {
        if (key.len != slhdsa.slh_sha2_192f.pk_bytes) return error.UnsupportedAlgorithm;
        out.kind = 0x23;
        copyBytes(out.slhdsa_pub[0..key.len], key);
        out.slhdsa_pub_len = key.len;
        return;
    }
    if (eqSlice(oid.data, OID_SLH_SHA2_256S[0..])) {
        if (key.len != slhdsa.slh_sha2_256s.pk_bytes) return error.UnsupportedAlgorithm;
        out.kind = 0x24;
        copyBytes(out.slhdsa_pub[0..key.len], key);
        out.slhdsa_pub_len = key.len;
        return;
    }
    if (eqSlice(oid.data, OID_SLH_SHA2_256F[0..])) {
        if (key.len != slhdsa.slh_sha2_256f.pk_bytes) return error.UnsupportedAlgorithm;
        out.kind = 0x25;
        copyBytes(out.slhdsa_pub[0..key.len], key);
        out.slhdsa_pub_len = key.len;
        return;
    }
    if (eqSlice(oid.data, OID_SLH_SHAKE_128S[0..])) {
        if (key.len != slhdsa.slh_shake_128s.pk_bytes) return error.UnsupportedAlgorithm;
        out.kind = 0x26;
        copyBytes(out.slhdsa_pub[0..key.len], key);
        out.slhdsa_pub_len = key.len;
        return;
    }
    if (eqSlice(oid.data, OID_SLH_SHAKE_128F[0..])) {
        if (key.len != slhdsa.slh_shake_128f.pk_bytes) return error.UnsupportedAlgorithm;
        out.kind = 0x27;
        copyBytes(out.slhdsa_pub[0..key.len], key);
        out.slhdsa_pub_len = key.len;
        return;
    }
    if (eqSlice(oid.data, OID_SLH_SHAKE_192S[0..])) {
        if (key.len != slhdsa.slh_shake_192s.pk_bytes) return error.UnsupportedAlgorithm;
        out.kind = 0x28;
        copyBytes(out.slhdsa_pub[0..key.len], key);
        out.slhdsa_pub_len = key.len;
        return;
    }
    if (eqSlice(oid.data, OID_SLH_SHAKE_192F[0..])) {
        if (key.len != slhdsa.slh_shake_192f.pk_bytes) return error.UnsupportedAlgorithm;
        out.kind = 0x29;
        copyBytes(out.slhdsa_pub[0..key.len], key);
        out.slhdsa_pub_len = key.len;
        return;
    }
    if (eqSlice(oid.data, OID_SLH_SHAKE_256S[0..])) {
        if (key.len != slhdsa.slh_shake_256s.pk_bytes) return error.UnsupportedAlgorithm;
        out.kind = 0x2A;
        copyBytes(out.slhdsa_pub[0..key.len], key);
        out.slhdsa_pub_len = key.len;
        return;
    }
    if (eqSlice(oid.data, OID_SLH_SHAKE_256F[0..])) {
        if (key.len != slhdsa.slh_shake_256f.pk_bytes) return error.UnsupportedAlgorithm;
        out.kind = 0x2B;
        copyBytes(out.slhdsa_pub[0..key.len], key);
        out.slhdsa_pub_len = key.len;
        return;
    }
    return error.UnsupportedAlgorithm;
}

fn verifyServerKeyExchange(sess: *TlsSession, params: []const u8, sig_alg: u16, sig: []const u8) TlsError!void {
    sess.peer_cert_sig_alg = sig_alg;
    if (sig_alg == sig_ecdsa_sha256) {
        if (sess.peer_key.kind != 1 and sess.peer_key.kind != 3) return error.UnsupportedAlgorithm;
        var hash: [32]u8 = undefined;
        var h = crypto.sha256Init();
        crypto.sha256Update(&h, sess.client_random[0..]);
        crypto.sha256Update(&h, sess.server_random[0..]);
        crypto.sha256Update(&h, params);
        crypto.sha256Final(&h, &hash);
        if (sess.peer_key.kind == 1) {
            var r: [32]u8 = undefined;
            var s: [32]u8 = undefined;
            try parseEcdsaSig(sig, &r, &s);
            if (!ecc.p256EcdsaVerify(&sess.peer_key.ec_pub, &hash, &r, &s)) return error.BadSignature;
            return;
        }
        var h48: [48]u8 = undefined;
        var i: usize = 0;
        while (i < 16) : (i += 1) h48[i] = 0;
        copyBytes(h48[16..48], hash[0..32]);
        var r: [48]u8 = undefined;
        var s: [48]u8 = undefined;
        try parseEcdsaSigInto(sig, r[0..], s[0..]);
        if (!ecc.p384EcdsaVerify(&sess.peer_key.p384_pub, &h48, &r, &s)) return error.BadSignature;
        return;
    }
    if (sig_alg == sig_ecdsa_sha384) {
        if (sess.peer_key.kind != 1 and sess.peer_key.kind != 3) return error.UnsupportedAlgorithm;
        var hash: [48]u8 = undefined;
        var h = crypto.sha384Init();
        crypto.sha384Update(&h, sess.client_random[0..]);
        crypto.sha384Update(&h, sess.server_random[0..]);
        crypto.sha384Update(&h, params);
        crypto.sha384Final(&h, &hash);
        if (sess.peer_key.kind == 3) {
            var r: [48]u8 = undefined;
            var s: [48]u8 = undefined;
            try parseEcdsaSigInto(sig, r[0..], s[0..]);
            if (!ecc.p384EcdsaVerify(&sess.peer_key.p384_pub, &hash, &r, &s)) return error.BadSignature;
            return;
        }
        var h32: [32]u8 = undefined;
        copyBytes(h32[0..32], hash[0..32]);
        var r: [32]u8 = undefined;
        var s: [32]u8 = undefined;
        try parseEcdsaSig(sig, &r, &s);
        if (!ecc.p256EcdsaVerify(&sess.peer_key.ec_pub, &h32, &r, &s)) return error.BadSignature;
        return;
    }
    if (sig_alg == sig_ecdsa_sha512) {
        if (sess.peer_key.kind != 1 and sess.peer_key.kind != 3 and sess.peer_key.kind != 4) {
            return error.UnsupportedAlgorithm;
        }
        var hash: [64]u8 = undefined;
        var h = crypto.sha512Init();
        crypto.sha512Update(&h, sess.client_random[0..]);
        crypto.sha512Update(&h, sess.server_random[0..]);
        crypto.sha512Update(&h, params);
        crypto.sha512Final(&h, &hash);
        if (sess.peer_key.kind == 4) {
            var r: [66]u8 = undefined;
            var s: [66]u8 = undefined;
            try parseEcdsaSigInto(sig, r[0..], s[0..]);
            if (!ecc.p521EcdsaVerify(&sess.peer_key.p521_pub, &hash, &r, &s)) return error.BadSignature;
            return;
        }
        if (sess.peer_key.kind == 3) {
            var h48: [48]u8 = undefined;
            copyBytes(h48[0..48], hash[0..48]);
            var r: [48]u8 = undefined;
            var s: [48]u8 = undefined;
            try parseEcdsaSigInto(sig, r[0..], s[0..]);
            if (!ecc.p384EcdsaVerify(&sess.peer_key.p384_pub, &h48, &r, &s)) return error.BadSignature;
            return;
        }
        var h32: [32]u8 = undefined;
        copyBytes(h32[0..32], hash[0..32]);
        var r: [32]u8 = undefined;
        var s: [32]u8 = undefined;
        try parseEcdsaSig(sig, &r, &s);
        if (!ecc.p256EcdsaVerify(&sess.peer_key.ec_pub, &h32, &r, &s)) return error.BadSignature;
        return;
    }
    if (sig_alg == sig_rsa_pkcs1_sha256) {
        if (sess.peer_key.kind != 2) return error.UnsupportedAlgorithm;
        var hash: [32]u8 = undefined;
        var h = crypto.sha256Init();
        crypto.sha256Update(&h, sess.client_random[0..]);
        crypto.sha256Update(&h, sess.server_random[0..]);
        crypto.sha256Update(&h, params);
        crypto.sha256Final(&h, &hash);
        crypto.rsaVerifyPkcs1v15(sess.peer_key.rsa_n[0..sess.peer_key.rsa_n_len],
            sess.peer_key.rsa_e, crypto.HashAlg.sha256, hash[0..], sig) catch return error.BadSignature;
        return;
    }
    if (sig_alg == sig_rsa_pkcs1_sha384) {
        if (sess.peer_key.kind != 2) return error.UnsupportedAlgorithm;
        var hash: [48]u8 = undefined;
        var h = crypto.sha384Init();
        crypto.sha384Update(&h, sess.client_random[0..]);
        crypto.sha384Update(&h, sess.server_random[0..]);
        crypto.sha384Update(&h, params);
        crypto.sha384Final(&h, &hash);
        crypto.rsaVerifyPkcs1v15(sess.peer_key.rsa_n[0..sess.peer_key.rsa_n_len],
            sess.peer_key.rsa_e, crypto.HashAlg.sha384, hash[0..], sig) catch return error.BadSignature;
        return;
    }
    if (sig_alg == sig_rsa_pkcs1_sha512) {
        if (sess.peer_key.kind != 2) return error.UnsupportedAlgorithm;
        var hash: [64]u8 = undefined;
        var h = crypto.sha512Init();
        crypto.sha512Update(&h, sess.client_random[0..]);
        crypto.sha512Update(&h, sess.server_random[0..]);
        crypto.sha512Update(&h, params);
        crypto.sha512Final(&h, &hash);
        crypto.rsaVerifyPkcs1v15(sess.peer_key.rsa_n[0..sess.peer_key.rsa_n_len],
            sess.peer_key.rsa_e, crypto.HashAlg.sha512, hash[0..], sig) catch return error.BadSignature;
        return;
    }
    if (sig_alg == sig_rsa_pss_rsae_sha256) {
        if (sess.peer_key.kind != 2) return error.UnsupportedAlgorithm;
        var hash: [32]u8 = undefined;
        var h = crypto.sha256Init();
        crypto.sha256Update(&h, sess.client_random[0..]);
        crypto.sha256Update(&h, sess.server_random[0..]);
        crypto.sha256Update(&h, params);
        crypto.sha256Final(&h, &hash);
        crypto.rsaVerifyPss(sess.peer_key.rsa_n[0..sess.peer_key.rsa_n_len],
            sess.peer_key.rsa_e, crypto.HashAlg.sha256, hash[0..], 32, sig) catch return error.BadSignature;
        return;
    }
    if (sig_alg == sig_rsa_pss_rsae_sha384) {
        if (sess.peer_key.kind != 2) return error.UnsupportedAlgorithm;
        var hash: [48]u8 = undefined;
        var h = crypto.sha384Init();
        crypto.sha384Update(&h, sess.client_random[0..]);
        crypto.sha384Update(&h, sess.server_random[0..]);
        crypto.sha384Update(&h, params);
        crypto.sha384Final(&h, &hash);
        crypto.rsaVerifyPss(sess.peer_key.rsa_n[0..sess.peer_key.rsa_n_len],
            sess.peer_key.rsa_e, crypto.HashAlg.sha384, hash[0..], 48, sig) catch return error.BadSignature;
        return;
    }
    if (sig_alg == sig_rsa_pss_rsae_sha512) {
        if (sess.peer_key.kind != 2) return error.UnsupportedAlgorithm;
        var hash: [64]u8 = undefined;
        var h = crypto.sha512Init();
        crypto.sha512Update(&h, sess.client_random[0..]);
        crypto.sha512Update(&h, sess.server_random[0..]);
        crypto.sha512Update(&h, params);
        crypto.sha512Final(&h, &hash);
        crypto.rsaVerifyPss(sess.peer_key.rsa_n[0..sess.peer_key.rsa_n_len],
            sess.peer_key.rsa_e, crypto.HashAlg.sha512, hash[0..], 64, sig) catch return error.BadSignature;
        return;
    }
    return error.UnsupportedAlgorithm;
}

fn queueRecord(sess: *TlsSession, content_type: u8, payload: []const u8) TlsError!void {
    var protected: [TLS_MAX_WIRE_RECORD]u8 = undefined;
    var frag: []const u8 = payload;
    var wire_type = content_type;
    if (sess.write_cipher) {
        if (sess.version == TLS_VERSION_13) {
            const n = try protectRecord13(sess.suite, sess.client_key[0..suiteKeyLen(sess.suite)],
                sess.client_iv[0..12], sess.write_seq, content_type, payload, protected[0..]);
            sess.write_seq += 1;
            frag = protected[0..n];
            wire_type = content_application_data;
        } else {
            const n = try protectRecord(sess.suite, sess.client_key[0..suiteKeyLen(sess.suite)],
                sess.client_iv[0..suiteFixedIvLen(sess.suite)],
                sess.write_seq, content_type, TLS_VERSION_12, payload, protected[0..]);
            sess.write_seq += 1;
            frag = protected[0..n];
        }
    }
    const total = RECORD_HEADER_LEN + frag.len;
    if (sess.pending_len + total > sess.pending.len) return error.OutputTooSmall;
    _ = try encodeRecord(wire_type, TLS_VERSION_12, frag, sess.pending[sess.pending_len..]);
    sess.pending_len += total;
}

fn deriveKeys(sess: *TlsSession) void {
    var seed: [64]u8 = undefined;
    if (sess.ems_negotiated) {
        var h = sess.transcript_sha256;
        var sh: [32]u8 = undefined;
        crypto.sha256Final(&h, &sh);
        copyBytes(sess.ems_session_hash[0..], sh[0..]);
        sess.ems_session_hash_valid = true;
        prfSha256(sess.pre_master[0..sess.pre_master_len], "extended master secret", sh[0..], sess.master[0..]);
    } else {
        zeroBytes(sess.ems_session_hash[0..]);
        sess.ems_session_hash_valid = false;
        copyBytes(seed[0..32], sess.client_random[0..]);
        copyBytes(seed[32..64], sess.server_random[0..]);
        prfSha256(sess.pre_master[0..sess.pre_master_len], "master secret", seed[0..], sess.master[0..]);
    }

    copyBytes(seed[0..32], sess.server_random[0..]);
    copyBytes(seed[32..64], sess.client_random[0..]);
    const klen = suiteKeyLen(sess.suite);
    const ivlen = suiteFixedIvLen(sess.suite);
    const need = 2 * klen + 2 * ivlen;
    var kb: [2 * 32 + 2 * 12]u8 = undefined;
    prfSha256(sess.master[0..], "key expansion", seed[0..], kb[0..need]);

    var off: usize = 0;
    copyBytes(sess.client_key[0..klen], kb[off .. off + klen]);
    off += klen;
    copyBytes(sess.server_key[0..klen], kb[off .. off + klen]);
    off += klen;
    copyBytes(sess.client_iv[0..ivlen], kb[off .. off + ivlen]);
    off += ivlen;
    copyBytes(sess.server_iv[0..ivlen], kb[off .. off + ivlen]);
}

fn computeFinished(sess: *TlsSession, label: []const u8, out: *[TLS_FINISHED_LEN]u8) void {
    var hash: [32]u8 = undefined;
    var h = sess.transcript_sha256;
    crypto.sha256Final(&h, &hash);
    prfSha256(sess.master[0..], label, hash[0..], out[0..]);
}

fn deriveTls13Handshake(sess: *TlsSession, shared: []const u8) TlsError!void {
    const hlen = suiteHashLen(sess.suite);
    var zeros: [48]u8 = undefined;
    zeroBytes(zeros[0..]);
    zeroBytes(sess.early_secret[0..]);
    zeroBytes(sess.handshake_secret[0..]);
    zeroBytes(sess.master_secret[0..]);
    zeroBytes(sess.client_hs_secret[0..]);
    zeroBytes(sess.server_hs_secret[0..]);

    if (hlen == 48) {
        // No PSK: Early Secret = HKDF-Extract(0^48, 0^48).
        crypto.hkdfExtractSha384(zeros[0..48], zeros[0..48], &sess.early_secret);
        var empty_hash: [48]u8 = undefined;
        var eh = crypto.sha384Init();
        crypto.sha384Final(&eh, &empty_hash);

        var derived: [48]u8 = undefined;
        try hkdfExpandLabel(sess.early_secret[0..48], "derived", empty_hash[0..48], derived[0..]);
        crypto.hkdfExtractSha384(derived[0..], shared, &sess.handshake_secret);

        try deriveSecret(sess.handshake_secret[0..48], "c hs traffic", sess, sess.suite, sess.client_hs_secret[0..48]);
        try deriveSecret(sess.handshake_secret[0..48], "s hs traffic", sess, sess.suite, sess.server_hs_secret[0..48]);
        try deriveKeyIv(sess.client_hs_secret[0..48], sess.suite, sess.client_key[0..], sess.client_iv[0..]);
        try deriveKeyIv(sess.server_hs_secret[0..48], sess.suite, sess.server_key[0..], sess.server_iv[0..]);

        var derived2: [48]u8 = undefined;
        try hkdfExpandLabel(sess.handshake_secret[0..48], "derived", empty_hash[0..48], derived2[0..]);
        crypto.hkdfExtractSha384(derived2[0..], zeros[0..48], &sess.master_secret);
    } else {
        // No PSK: Early Secret = HKDF-Extract(0^32, 0^32).
        var es: [32]u8 = undefined;
        crypto.hkdfExtract(zeros[0..32], zeros[0..32], &es);
        copyBytes(sess.early_secret[0..32], es[0..]);
        var empty_hash: [32]u8 = undefined;
        var eh = crypto.sha256Init();
        crypto.sha256Final(&eh, &empty_hash);

        var derived: [32]u8 = undefined;
        try hkdfExpandLabel(es[0..], "derived", empty_hash[0..], derived[0..]);
        var hs: [32]u8 = undefined;
        crypto.hkdfExtract(derived[0..], shared, &hs);
        copyBytes(sess.handshake_secret[0..32], hs[0..]);

        try deriveSecret(hs[0..], "c hs traffic", sess, sess.suite, sess.client_hs_secret[0..32]);
        try deriveSecret(hs[0..], "s hs traffic", sess, sess.suite, sess.server_hs_secret[0..32]);
        try deriveKeyIv(sess.client_hs_secret[0..32], sess.suite, sess.client_key[0..], sess.client_iv[0..]);
        try deriveKeyIv(sess.server_hs_secret[0..32], sess.suite, sess.server_key[0..], sess.server_iv[0..]);

        var derived2: [32]u8 = undefined;
        try hkdfExpandLabel(hs[0..], "derived", empty_hash[0..], derived2[0..]);
        var ms: [32]u8 = undefined;
        crypto.hkdfExtract(derived2[0..], zeros[0..32], &ms);
        copyBytes(sess.master_secret[0..32], ms[0..]);
    }

    sess.read_seq = 0;
    sess.write_seq = 0;
}

fn deriveTls13Application(sess: *TlsSession) TlsError!void {
    const hlen = suiteHashLen(sess.suite);
    zeroBytes(sess.client_app_secret[0..]);
    zeroBytes(sess.server_app_secret[0..]);
    try deriveSecret(sess.master_secret[0..hlen], "c ap traffic", sess, sess.suite, sess.client_app_secret[0..hlen]);
    try deriveSecret(sess.master_secret[0..hlen], "s ap traffic", sess, sess.suite, sess.server_app_secret[0..hlen]);
}

fn finishServerFlight13(sess: *TlsSession) TlsError!void {
    try deriveTls13Application(sess);

    if (sess.client_auth_requested) {
        var cert_msg: [4 + 1 + 256 + 3]u8 = undefined;
        const ctx_len = @intCast(usize, sess.cert_req_ctx_len);
        cert_msg[0] = hs_certificate;
        putU24(cert_msg[0..], 1, 1 + ctx_len + 3);
        cert_msg[4] = @intCast(u8, ctx_len);
        copyBytes(cert_msg[5 .. 5 + ctx_len], sess.cert_req_ctx[0..ctx_len]);
        cert_msg[5 + ctx_len] = 0;
        cert_msg[6 + ctx_len] = 0;
        cert_msg[7 + ctx_len] = 0;
        const cert_len = 4 + 1 + ctx_len + 3;
        transcriptUpdate(sess, cert_msg[0..cert_len]);
        try queueRecord(sess, content_handshake, cert_msg[0..cert_len]);
    }

    const hlen = suiteHashLen(sess.suite);
    var verify: [48]u8 = undefined;
    try finishedVerify13(sess.client_hs_secret[0..hlen], sess, sess.suite, verify[0..hlen]);
    var fin: [4 + 48]u8 = undefined;
    fin[0] = hs_finished;
    putU24(fin[0..], 1, hlen);
    copyBytes(fin[4 .. 4 + hlen], verify[0..hlen]);
    transcriptUpdate(sess, fin[0 .. 4 + hlen]);
    try queueRecord(sess, content_handshake, fin[0 .. 4 + hlen]);

    try deriveKeyIv(sess.client_app_secret[0..hlen], sess.suite, sess.client_key[0..], sess.client_iv[0..]);
    try deriveKeyIv(sess.server_app_secret[0..hlen], sess.suite, sess.server_key[0..], sess.server_iv[0..]);
    sess.read_seq = 0;
    sess.write_seq = 0;
    sess.state = .Established;
}

fn sendClientHello(sess: *TlsSession) TlsError!void {
    if (sess.cfg.min_version > sess.cfg.max_version) return error.BadConfig;
    if (sess.cfg.max_version < TLS_VERSION_12 or sess.cfg.min_version > TLS_VERSION_13) {
        return error.UnsupportedVersion;
    }
    if (sess.cfg.hostname.len == 0 or sess.cfg.hostname.len > 255) return error.BadConfig;
    sess.ems_offered = sess.cfg.min_version <= TLS_VERSION_12;

    // TLS 1.2-only keeps the exact M4 wire image (pinned by the M4 fixture).
    if (sess.cfg.max_version == TLS_VERSION_12) {
        var msg2: [1024]u8 = undefined;
        var off2: usize = 4;
        putU16(msg2[0..], off2, TLS_VERSION_12);
        off2 += 2;
        fillRandom(sess.cfg.rng, sess.client_random[0..]);
        copyBytes(msg2[off2 .. off2 + 32], sess.client_random[0..]);
        off2 += 32;

        msg2[off2] = 0;
        off2 += 1;

        putU16(msg2[0..], off2, 10);
        off2 += 2;
        if (sess.cfg.prefer_chacha20) {
            putU16(msg2[0..], off2, suite_ecdsa_chacha20_poly1305_sha256);
            off2 += 2;
            putU16(msg2[0..], off2, suite_rsa_chacha20_poly1305_sha256);
            off2 += 2;
            putU16(msg2[0..], off2, suite_ecdsa_aes_128_gcm_sha256);
            off2 += 2;
            putU16(msg2[0..], off2, suite_rsa_aes_128_gcm_sha256);
            off2 += 2;
        } else {
            putU16(msg2[0..], off2, suite_ecdsa_aes_128_gcm_sha256);
            off2 += 2;
            putU16(msg2[0..], off2, suite_rsa_aes_128_gcm_sha256);
            off2 += 2;
            putU16(msg2[0..], off2, suite_ecdsa_chacha20_poly1305_sha256);
            off2 += 2;
            putU16(msg2[0..], off2, suite_rsa_chacha20_poly1305_sha256);
            off2 += 2;
        }
        putU16(msg2[0..], off2, suite_empty_renegotiation_info_scsv);
        off2 += 2;

        msg2[off2] = 1;
        off2 += 1;
        msg2[off2] = 0;
        off2 += 1;

        const ext_len_off2 = off2;
        off2 += 2;
        const ext_start2 = off2;

        if (!x509.isIpLiteral(sess.cfg.hostname)) {
            putU16(msg2[0..], off2, ext_server_name);
            off2 += 2;
            putU16(msg2[0..], off2, @intCast(u16, 5 + sess.cfg.hostname.len));
            off2 += 2;
            putU16(msg2[0..], off2, @intCast(u16, 3 + sess.cfg.hostname.len));
            off2 += 2;
            msg2[off2] = 0;
            off2 += 1;
            putU16(msg2[0..], off2, @intCast(u16, sess.cfg.hostname.len));
            off2 += 2;
            copyBytes(msg2[off2 .. off2 + sess.cfg.hostname.len], sess.cfg.hostname);
            off2 += sess.cfg.hostname.len;
        }

        putU16(msg2[0..], off2, ext_supported_groups);
        off2 += 2;
        putU16(msg2[0..], off2, 10);
        off2 += 2;
        putU16(msg2[0..], off2, 8);
        off2 += 2;
        if (sess.cfg.prefer_chacha20) {
            putU16(msg2[0..], off2, group_x25519);
            off2 += 2;
            putU16(msg2[0..], off2, group_secp256r1);
            off2 += 2;
        } else {
            putU16(msg2[0..], off2, group_secp256r1);
            off2 += 2;
            putU16(msg2[0..], off2, group_x25519);
            off2 += 2;
        }
        putU16(msg2[0..], off2, group_secp384r1);
        off2 += 2;
        putU16(msg2[0..], off2, group_secp521r1);
        off2 += 2;

        putU16(msg2[0..], off2, ext_ec_point_formats);
        off2 += 2;
        putU16(msg2[0..], off2, 2);
        off2 += 2;
        msg2[off2] = 1;
        off2 += 1;
        msg2[off2] = 0;
        off2 += 1;

        putU16(msg2[0..], off2, ext_signature_algorithms);
        off2 += 2;
        putU16(msg2[0..], off2, 20);
        off2 += 2;
        putU16(msg2[0..], off2, 18);
        off2 += 2;
        putU16(msg2[0..], off2, sig_ecdsa_sha256);
        off2 += 2;
        putU16(msg2[0..], off2, sig_ecdsa_sha384);
        off2 += 2;
        putU16(msg2[0..], off2, sig_ecdsa_sha512);
        off2 += 2;
        putU16(msg2[0..], off2, sig_rsa_pss_rsae_sha256);
        off2 += 2;
        putU16(msg2[0..], off2, sig_rsa_pss_rsae_sha384);
        off2 += 2;
        putU16(msg2[0..], off2, sig_rsa_pss_rsae_sha512);
        off2 += 2;
        putU16(msg2[0..], off2, sig_rsa_pkcs1_sha256);
        off2 += 2;
        putU16(msg2[0..], off2, sig_rsa_pkcs1_sha384);
        off2 += 2;
        putU16(msg2[0..], off2, sig_rsa_pkcs1_sha512);
        off2 += 2;

        putU16(msg2[0..], off2, ext_extended_master_secret);
        off2 += 2;
        putU16(msg2[0..], off2, 0);
        off2 += 2;

        if (sess.cfg.alpn_h2) off2 = writeAlpnExtension(msg2[0..], off2);

        putU16(msg2[0..], ext_len_off2, @intCast(u16, off2 - ext_start2));
        msg2[0] = hs_client_hello;
        putU24(msg2[0..], 1, off2 - 4);
        transcriptUpdate(sess, msg2[0..off2]);
        try queueRecord(sess, content_handshake, msg2[0..off2]);
        sess.state = .RecvServerHello;
        return;
    }

    var msg: [8192]u8 = undefined;
    const off = try buildClientHello13(sess, false, msg[0..]);
    transcriptUpdate(sess, msg[0..off]);
    sess.ch1_sha256 = sess.transcript_sha256;
    sess.ch1_sha384 = sess.transcript_sha384;
    try queueRecord(sess, content_handshake, msg[0..off]);
    sess.state = .RecvServerHello;
}

// Build a TLS 1.3-capable ClientHello. `hrr` selects the second ClientHello
// form: a single key share for the group named by the HelloRetryRequest plus
// the echoed cookie extension.
fn buildClientHello13(sess: *TlsSession, hrr: bool, msg: []u8) TlsError!usize {
    const offer_12 = sess.cfg.min_version <= TLS_VERSION_12;
    var off: usize = 4;
    putU16(msg[0..], off, TLS_VERSION_12);
    off += 2;
    fillRandom(sess.cfg.rng, sess.client_random[0..]);
    copyBytes(msg[off .. off + 32], sess.client_random[0..]);
    off += 32;

    msg[off] = 0; // legacy_session_id (no resumption)
    off += 1;

    var suite_count: usize = 2;
    if (sess.cfg.offer_aes256) suite_count += 1;
    if (offer_12) suite_count += 5;
    putU16(msg[0..], off, @intCast(u16, 2 * suite_count));
    off += 2;
    if (sess.cfg.prefer_chacha20) {
        putU16(msg[0..], off, suite_tls13_chacha20_poly1305_sha256);
        off += 2;
        putU16(msg[0..], off, suite_tls13_aes_128_gcm_sha256);
        off += 2;
    } else {
        putU16(msg[0..], off, suite_tls13_aes_128_gcm_sha256);
        off += 2;
        putU16(msg[0..], off, suite_tls13_chacha20_poly1305_sha256);
        off += 2;
    }
    if (sess.cfg.offer_aes256) {
        putU16(msg[0..], off, suite_tls13_aes_256_gcm_sha384);
        off += 2;
    }
    if (offer_12) {
        if (sess.cfg.prefer_chacha20) {
            putU16(msg[0..], off, suite_ecdsa_chacha20_poly1305_sha256);
            off += 2;
            putU16(msg[0..], off, suite_rsa_chacha20_poly1305_sha256);
            off += 2;
            putU16(msg[0..], off, suite_ecdsa_aes_128_gcm_sha256);
            off += 2;
            putU16(msg[0..], off, suite_rsa_aes_128_gcm_sha256);
            off += 2;
        } else {
            putU16(msg[0..], off, suite_ecdsa_aes_128_gcm_sha256);
            off += 2;
            putU16(msg[0..], off, suite_rsa_aes_128_gcm_sha256);
            off += 2;
            putU16(msg[0..], off, suite_ecdsa_chacha20_poly1305_sha256);
            off += 2;
            putU16(msg[0..], off, suite_rsa_chacha20_poly1305_sha256);
            off += 2;
        }
        putU16(msg[0..], off, suite_empty_renegotiation_info_scsv);
        off += 2;
    }

    msg[off] = 1; // compression methods
    off += 1;
    msg[off] = 0; // null
    off += 1;

    const ext_len_off = off;
    off += 2;
    const ext_start = off;

    if (!x509.isIpLiteral(sess.cfg.hostname)) {
        putU16(msg[0..], off, ext_server_name);
        off += 2;
        putU16(msg[0..], off, @intCast(u16, 5 + sess.cfg.hostname.len));
        off += 2;
        putU16(msg[0..], off, @intCast(u16, 3 + sess.cfg.hostname.len));
        off += 2;
        msg[off] = 0; // host_name
        off += 1;
        putU16(msg[0..], off, @intCast(u16, sess.cfg.hostname.len));
        off += 2;
        copyBytes(msg[off .. off + sess.cfg.hostname.len], sess.cfg.hostname);
        off += sess.cfg.hostname.len;
    }

    putU16(msg[0..], off, ext_supported_groups);
    off += 2;
    var groups_len: usize = if (offer_12) 8 else 6;
    if (sess.cfg.offer_pq) groups_len += 4;
    putU16(msg[0..], off, @intCast(u16, 2 + groups_len));
    off += 2;
    putU16(msg[0..], off, @intCast(u16, groups_len));
    off += 2;
    if (sess.cfg.offer_pq) {
        putU16(msg[0..], off, group_x25519_mlkem768);
        off += 2;
        putU16(msg[0..], off, group_secp256r1_mlkem768);
        off += 2;
    }
    if (sess.cfg.prefer_chacha20) {
        putU16(msg[0..], off, group_x25519);
        off += 2;
        if (offer_12) {
            putU16(msg[0..], off, group_secp256r1);
            off += 2;
        }
    } else {
        if (offer_12) {
            putU16(msg[0..], off, group_secp256r1);
            off += 2;
        }
        putU16(msg[0..], off, group_x25519);
        off += 2;
    }
    putU16(msg[0..], off, group_secp384r1);
    off += 2;
    putU16(msg[0..], off, group_secp521r1);
    off += 2;

    if (offer_12) {
        putU16(msg[0..], off, ext_ec_point_formats);
        off += 2;
        putU16(msg[0..], off, 2);
        off += 2;
        msg[off] = 1;
        off += 1;
        msg[off] = 0;
        off += 1;
    }

    var sig_count: usize = 6;
    if (offer_12) sig_count += 3;
    if (sess.cfg.offer_pq) sig_count += 15;
    putU16(msg[0..], off, ext_signature_algorithms);
    off += 2;
    putU16(msg[0..], off, @intCast(u16, 2 + 2 * sig_count));
    off += 2;
    putU16(msg[0..], off, @intCast(u16, 2 * sig_count));
    off += 2;
    putU16(msg[0..], off, sig_ecdsa_sha256);
    off += 2;
    putU16(msg[0..], off, sig_ecdsa_sha384);
    off += 2;
    putU16(msg[0..], off, sig_ecdsa_sha512);
    off += 2;
    putU16(msg[0..], off, sig_rsa_pss_rsae_sha256);
    off += 2;
    putU16(msg[0..], off, sig_rsa_pss_rsae_sha384);
    off += 2;
    putU16(msg[0..], off, sig_rsa_pss_rsae_sha512);
    off += 2;
    if (offer_12) {
        putU16(msg[0..], off, sig_rsa_pkcs1_sha256);
        off += 2;
        putU16(msg[0..], off, sig_rsa_pkcs1_sha384);
        off += 2;
        putU16(msg[0..], off, sig_rsa_pkcs1_sha512);
        off += 2;
    }
    if (sess.cfg.offer_pq) {
        putU16(msg[0..], off, sig_mldsa44);
        off += 2;
        putU16(msg[0..], off, sig_mldsa65);
        off += 2;
        putU16(msg[0..], off, sig_mldsa87);
        off += 2;
        putU16(msg[0..], off, sig_slh_sha2_128s);
        off += 2;
        putU16(msg[0..], off, sig_slh_sha2_128f);
        off += 2;
        putU16(msg[0..], off, sig_slh_sha2_192s);
        off += 2;
        putU16(msg[0..], off, sig_slh_sha2_192f);
        off += 2;
        putU16(msg[0..], off, sig_slh_sha2_256s);
        off += 2;
        putU16(msg[0..], off, sig_slh_sha2_256f);
        off += 2;
        putU16(msg[0..], off, sig_slh_shake_128s);
        off += 2;
        putU16(msg[0..], off, sig_slh_shake_128f);
        off += 2;
        putU16(msg[0..], off, sig_slh_shake_192s);
        off += 2;
        putU16(msg[0..], off, sig_slh_shake_192f);
        off += 2;
        putU16(msg[0..], off, sig_slh_shake_256s);
        off += 2;
        putU16(msg[0..], off, sig_slh_shake_256f);
        off += 2;
    }

    if (offer_12) {
        putU16(msg[0..], off, ext_extended_master_secret);
        off += 2;
        putU16(msg[0..], off, 0);
        off += 2;
    }

    putU16(msg[0..], off, ext_supported_versions);
    off += 2;
    const versions_len: usize = if (offer_12) 4 else 2;
    putU16(msg[0..], off, @intCast(u16, 1 + versions_len));
    off += 2;
    msg[off] = @intCast(u8, versions_len);
    off += 1;
    putU16(msg[0..], off, TLS_VERSION_13);
    off += 2;
    if (offer_12) {
        putU16(msg[0..], off, TLS_VERSION_12);
        off += 2;
    }

    var share_x: [1216]u8 = undefined;
    var share_p: [1249]u8 = undefined;
    if (!hrr) {
        fillRandom(sess.cfg.rng, sess.client_priv[0..]);
        sess.client_priv[0] = sess.client_priv[0] & 248;
        sess.client_priv[31] = (sess.client_priv[31] & 127) | 64;
        ecc.x25519Base(&sess.client_priv, &sess.client_pub) catch return error.HandshakeFailed;

        if (sess.cfg.offer_pq) {
            var ek: [1184]u8 = undefined;
            var dk: [2400]u8 = undefined;
            var xpub: [32]u8 = undefined;
            mlkem.mlkemKeygen(mlkem.mlkem768, sess.cfg.rng, ek[0..], dk[0..]) catch return error.HandshakeFailed;
            copyBytes(sess.pq_x_dk[0..2400], dk[0..]);
            sess.pq_x_dk_len = 2400;
            fillRandom(sess.cfg.rng, sess.pq_x_priv[0..]);
            sess.pq_x_priv[0] = sess.pq_x_priv[0] & 248;
            sess.pq_x_priv[31] = (sess.pq_x_priv[31] & 127) | 64;
            ecc.x25519Base(&sess.pq_x_priv, &xpub) catch return error.HandshakeFailed;
            pqhybrid.x25519MlKem768ClientShare(&share_x, &ek, &xpub);
            sess.pq_x_ready = true;

            var ppub: [65]u8 = undefined;
            mlkem.mlkemKeygen(mlkem.mlkem768, sess.cfg.rng, ek[0..], dk[0..]) catch return error.HandshakeFailed;
            copyBytes(sess.pq_p_dk[0..2400], dk[0..]);
            sess.pq_p_dk_len = 2400;
            ecc.p256Generate(sess.cfg.rng, &sess.pq_p_priv, &ppub);
            pqhybrid.secp256r1MlKem768ClientShare(&share_p, &ppub, &ek);
            sess.pq_p_ready = true;
        }
        ecc.p384Generate(sess.cfg.rng, &sess.client_p384_priv, &sess.client_p384_pub);
        ecc.p521Generate(sess.cfg.rng, &sess.client_p521_priv, &sess.client_p521_pub);
    } else {
        if (sess.hrr_group == group_secp256r1) {
            ecc.p256Generate(sess.cfg.rng, &sess.hrr_p256_priv, &sess.hrr_p256_pub);
        } else if (sess.hrr_group == group_secp384r1) {
            ecc.p384Generate(sess.cfg.rng, &sess.hrr_p384_priv, &sess.hrr_p384_pub);
        } else if (sess.hrr_group == group_secp521r1) {
            ecc.p521Generate(sess.cfg.rng, &sess.hrr_p521_priv, &sess.hrr_p521_pub);
        } else {
            return error.UnsupportedGroup;
        }
    }

    putU16(msg[0..], off, ext_key_share);
    off += 2;
    if (hrr) {
        if (sess.hrr_group == group_secp256r1) {
            putU16(msg[0..], off, 2 + 4 + 65);
            off += 2;
            putU16(msg[0..], off, 4 + 65);
            off += 2;
            putU16(msg[0..], off, group_secp256r1);
            off += 2;
            putU16(msg[0..], off, 65);
            off += 2;
            copyBytes(msg[off .. off + 65], sess.hrr_p256_pub[0..]);
            off += 65;
        } else if (sess.hrr_group == group_secp384r1) {
            putU16(msg[0..], off, 2 + 4 + 97);
            off += 2;
            putU16(msg[0..], off, 4 + 97);
            off += 2;
            putU16(msg[0..], off, group_secp384r1);
            off += 2;
            putU16(msg[0..], off, 97);
            off += 2;
            copyBytes(msg[off .. off + 97], sess.hrr_p384_pub[0..]);
            off += 97;
        } else {
            putU16(msg[0..], off, 2 + 4 + 133);
            off += 2;
            putU16(msg[0..], off, 4 + 133);
            off += 2;
            putU16(msg[0..], off, group_secp521r1);
            off += 2;
            putU16(msg[0..], off, 133);
            off += 2;
            copyBytes(msg[off .. off + 133], sess.hrr_p521_pub[0..]);
            off += 133;
        }
    } else if (sess.cfg.offer_pq) {
        const shares_len: usize = 2 + (4 + 1216) + (4 + 1249) + (4 + 32) + (4 + 97) + (4 + 133);
        putU16(msg[0..], off, @intCast(u16, shares_len));
        off += 2;
        putU16(msg[0..], off, @intCast(u16, shares_len - 2));
        off += 2;
        putU16(msg[0..], off, group_x25519_mlkem768);
        off += 2;
        putU16(msg[0..], off, 1216);
        off += 2;
        copyBytes(msg[off .. off + 1216], share_x[0..]);
        off += 1216;
        putU16(msg[0..], off, group_secp256r1_mlkem768);
        off += 2;
        putU16(msg[0..], off, 1249);
        off += 2;
        copyBytes(msg[off .. off + 1249], share_p[0..]);
        off += 1249;
        putU16(msg[0..], off, group_x25519);
        off += 2;
        putU16(msg[0..], off, 32);
        off += 2;
        copyBytes(msg[off .. off + 32], sess.client_pub[0..]);
        off += 32;
        putU16(msg[0..], off, group_secp384r1);
        off += 2;
        putU16(msg[0..], off, 97);
        off += 2;
        copyBytes(msg[off .. off + 97], sess.client_p384_pub[0..]);
        off += 97;
        putU16(msg[0..], off, group_secp521r1);
        off += 2;
        putU16(msg[0..], off, 133);
        off += 2;
        copyBytes(msg[off .. off + 133], sess.client_p521_pub[0..]);
        off += 133;
    } else {
        const shares_len: usize = 2 + (4 + 32) + (4 + 97) + (4 + 133);
        putU16(msg[0..], off, @intCast(u16, shares_len));
        off += 2;
        putU16(msg[0..], off, @intCast(u16, shares_len - 2));
        off += 2;
        putU16(msg[0..], off, group_x25519);
        off += 2;
        putU16(msg[0..], off, 32);
        off += 2;
        copyBytes(msg[off .. off + 32], sess.client_pub[0..]);
        off += 32;
        putU16(msg[0..], off, group_secp384r1);
        off += 2;
        putU16(msg[0..], off, 97);
        off += 2;
        copyBytes(msg[off .. off + 97], sess.client_p384_pub[0..]);
        off += 97;
        putU16(msg[0..], off, group_secp521r1);
        off += 2;
        putU16(msg[0..], off, 133);
        off += 2;
        copyBytes(msg[off .. off + 133], sess.client_p521_pub[0..]);
        off += 133;
    }

    if (hrr and sess.hrr_cookie_len > 0) {
        putU16(msg[0..], off, ext_cookie);
        off += 2;
        putU16(msg[0..], off, @intCast(u16, sess.hrr_cookie_len));
        off += 2;
        copyBytes(msg[off .. off + sess.hrr_cookie_len], sess.hrr_cookie[0..sess.hrr_cookie_len]);
        off += sess.hrr_cookie_len;
    }

    if (sess.cfg.alpn_h2) off = writeAlpnExtension(msg[0..], off);

    putU16(msg[0..], ext_len_off, @intCast(u16, off - ext_start));
    msg[0] = hs_client_hello;
    putU24(msg[0..], 1, off - 4);
    return off;
}

fn sendClientHello2(sess: *TlsSession) TlsError!void {
    var msg: [8192]u8 = undefined;
    const off = try buildClientHello13(sess, true, msg[0..]);
    transcriptUpdate(sess, msg[0..off]);
    try queueRecord(sess, content_handshake, msg[0..off]);
    sess.state = .RecvServerHello;
}

fn isHelloRetryRequest(body: []const u8) bool {
    if (body.len < 2 + 32) return false;
    var i: usize = 0;
    while (i < 32) : (i += 1) {
        if (body[2 + i] != hrr_random[i]) return false;
    }
    return true;
}

// Mirror of the cipher-suite vector written by buildClientHello13.
fn clientOffersSuite(sess: *const TlsSession, suite_id: u16) bool {
    const offer_12 = sess.cfg.min_version <= TLS_VERSION_12;
    if (suite_id == suite_tls13_aes_128_gcm_sha256) return true;
    if (suite_id == suite_tls13_chacha20_poly1305_sha256) return true;
    if (suite_id == suite_tls13_aes_256_gcm_sha384) return sess.cfg.offer_aes256;
    if (offer_12) {
        if (suite_id == suite_ecdsa_aes_128_gcm_sha256) return true;
        if (suite_id == suite_rsa_aes_128_gcm_sha256) return true;
        if (suite_id == suite_ecdsa_chacha20_poly1305_sha256) return true;
        if (suite_id == suite_rsa_chacha20_poly1305_sha256) return true;
    }
    return false;
}

fn clientOffersGroup(sess: *const TlsSession, group: u16) bool {
    const offer_12 = sess.cfg.min_version <= TLS_VERSION_12;
    if (group == group_x25519) return true;
    if (group == group_secp256r1) return offer_12;
    if (group == group_secp384r1) return true;
    if (group == group_secp521r1) return true;
    if (group == group_x25519_mlkem768 or group == group_secp256r1_mlkem768) {
        return sess.cfg.offer_pq;
    }
    return false;
}

fn clientOfferedKeyShare(sess: *const TlsSession, group: u16) bool {
    if (group == group_x25519) return true;
    if (group == group_secp384r1) return true;
    if (group == group_secp521r1) return true;
    if (group == group_x25519_mlkem768 or group == group_secp256r1_mlkem768) {
        return sess.cfg.offer_pq;
    }
    return false;
}

fn helloRetryCh1Hash(sess: *const TlsSession, suite: CipherSuite, out: *[48]u8) []const u8 {
    if (suiteHashLen(suite) == 48) {
        var h = sess.ch1_sha384;
        crypto.sha384Final(&h, out);
        return out[0..48];
    }
    var h = sess.ch1_sha256;
    var d: [32]u8 = undefined;
    crypto.sha256Final(&h, &d);
    copyBytes(out[0..32], d[0..]);
    return out[0..32];
}

// RFC 8446 §4.1.4 HelloRetryRequest: validate the retry, replace the
// transcript with message_hash(ClientHello1), append the HRR, and emit
// ClientHello2. A second HRR, a group already present in the first key_share,
// or an unsupported group fails closed.
fn handleHelloRetryRequest(sess: *TlsSession, msg: []const u8, body: []const u8) TlsError!void {
    if (sess.hrr_done) return error.HandshakeFailed;
    if (sess.state != .RecvServerHello) return error.HandshakeFailed;
    if (body.len < 2 + 32 + 1 + 2 + 1) return error.Corrupt;
    if (loadU16be(body, 0) != TLS_VERSION_12) return error.HandshakeFailed;

    var pos: usize = 34;
    const sid_len = @intCast(usize, body[pos]);
    pos += 1;
    if (pos + sid_len + 3 > body.len) return error.Corrupt;
    if (sid_len != 0) return error.HandshakeFailed;
    pos += sid_len;
    const suite_id = loadU16be(body, pos);
    pos += 2;
    const suite = try suiteFromId(suite_id);
    if (!suiteIsTls13(suite)) return error.UnsupportedSuite;
    if (!clientOffersSuite(sess, suite_id)) return error.UnsupportedSuite;
    if (body[pos] != 0) return error.HandshakeFailed;
    pos += 1;

    if (pos + 2 > body.len) return error.Corrupt;
    const ext_total = @intCast(usize, loadU16be(body, pos));
    pos += 2;
    if (pos + ext_total != body.len) return error.Corrupt;
    const ext_end = pos + ext_total;

    var selected_group: u16 = 0;
    var have_group = false;
    var have_versions = false;
    var have_cookie = false;
    var cookie_start: usize = 0;
    var cookie_len: usize = 0;
    while (pos < ext_end) {
        if (ext_end - pos < 4) return error.Corrupt;
        const ext_type = loadU16be(body, pos);
        const ext_len = @intCast(usize, loadU16be(body, pos + 2));
        pos += 4;
        if (ext_len > ext_end - pos) return error.Corrupt;
        if (ext_type == ext_supported_versions) {
            if (have_versions) return error.HandshakeFailed;
            if (ext_len != 2) return error.Corrupt;
            if (loadU16be(body, pos) != TLS_VERSION_13) return error.HandshakeFailed;
            have_versions = true;
        } else if (ext_type == ext_key_share) {
            if (have_group) return error.HandshakeFailed;
            if (ext_len != 2) return error.Corrupt;
            selected_group = loadU16be(body, pos);
            have_group = true;
        } else if (ext_type == ext_cookie) {
            if (have_cookie) return error.HandshakeFailed;
            cookie_start = pos;
            cookie_len = ext_len;
            have_cookie = true;
        } else {
            // An HRR may only carry supported_versions, key_share and cookie.
            return error.HandshakeFailed;
        }
        pos += ext_len;
    }
    if (!have_versions or !have_group) return error.HandshakeFailed;
    if (!clientOffersGroup(sess, selected_group)) return error.UnsupportedGroup;
    if (clientOfferedKeyShare(sess, selected_group)) return error.HandshakeFailed;
    if (selected_group != group_secp256r1 and selected_group != group_secp384r1 and
        selected_group != group_secp521r1) return error.UnsupportedGroup;

    if (have_cookie) {
        if (cookie_len < 2) return error.Corrupt;
        const inner = @intCast(usize, loadU16be(body, cookie_start));
        if (2 + inner != cookie_len or inner == 0) return error.Corrupt;
        if (cookie_len > sess.hrr_cookie.len) return error.RecordTooLarge;
        copyBytes(sess.hrr_cookie[0..cookie_len], body[cookie_start .. cookie_start + cookie_len]);
        sess.hrr_cookie_len = cookie_len;
    } else {
        sess.hrr_cookie_len = 0;
    }

    sess.suite = suite;
    sess.hrr_done = true;
    sess.hrr_group = selected_group;

    var ch1_hash: [48]u8 = undefined;
    const h = helloRetryCh1Hash(sess, suite, &ch1_hash);
    const hlen = suiteHashLen(suite);
    sess.transcript_sha256 = crypto.sha256Init();
    sess.transcript_sha384 = crypto.sha384Init();
    var mh: [4 + 48]u8 = undefined;
    mh[0] = hs_message_hash;
    putU24(mh[0..], 1, hlen);
    copyBytes(mh[4 .. 4 + hlen], h);
    transcriptUpdate(sess, mh[0 .. 4 + hlen]);
    transcriptUpdate(sess, msg);

    try sendClientHello2(sess);
}


// RFC 8446 §4.1.3 downgrade sentinel (last 8 bytes of ServerHello.random).
pub fn hasDowngradeSentinel(random: []const u8) bool {
    if (random.len < 32) return false;
    var i: usize = 0;
    while (i < 8) : (i += 1) {
        if (random[24 + i] != downgrade_sentinel[i]) return false;
    }
    return true;
}

fn handleServerHello(sess: *TlsSession, body: []const u8) TlsError!void {
    if (body.len < 2 + 32 + 1 + 2 + 1) return error.Corrupt;
    const legacy_version = loadU16be(body, 0);
    copyBytes(sess.server_random[0..], body[2..34]);
    var pos: usize = 34;
    const sid_len = @intCast(usize, body[pos]);
    pos += 1;
    if (pos + sid_len + 3 > body.len) return error.Corrupt;
    pos += sid_len;
    const suite_id = loadU16be(body, pos);
    pos += 2;
    if (body[pos] != 0) return error.HandshakeFailed;
    pos += 1;

    var selected_version = legacy_version;
    var have_supported_versions = false;
    var have_key_share = false;
    var have_alpn = false;
    var have_ems = false;
    var alpn_start: usize = 0;
    var alpn_len: usize = 0;
    var peer_group: u16 = 0;
    var peer_len: usize = 0;
    var peer_start: usize = 0;

    if (pos < body.len) {
        if (pos + 2 > body.len) return error.Corrupt;
        const ext_total = @intCast(usize, loadU16be(body, pos));
        pos += 2;
        if (pos + ext_total != body.len) return error.Corrupt;
        const ext_end = pos + ext_total;
        while (pos < ext_end) {
            if (ext_end - pos < 4) return error.Corrupt;
            const ext_type = loadU16be(body, pos);
            const ext_len = @intCast(usize, loadU16be(body, pos + 2));
            pos += 4;
            if (ext_len > ext_end - pos) return error.Corrupt;
            if (ext_type == ext_supported_versions) {
                if (ext_len != 2) return error.Corrupt;
                selected_version = loadU16be(body, pos);
                have_supported_versions = true;
            } else if (ext_type == ext_key_share) {
                if (ext_len < 4) return error.Corrupt;
                peer_group = loadU16be(body, pos);
                peer_len = @intCast(usize, loadU16be(body, pos + 2));
                if (peer_len + 4 > ext_len) return error.Corrupt;
                peer_start = pos + 4;
                have_key_share = true;
            } else if (ext_type == ext_alpn) {
                alpn_start = pos;
                alpn_len = ext_len;
                have_alpn = true;
            } else if (ext_type == ext_extended_master_secret) {
                if (ext_len != 0) return error.Corrupt;
                have_ems = true;
            }
            pos += ext_len;
        }
        if (pos != ext_end) return error.Corrupt;
    }

    if (have_supported_versions and selected_version == TLS_VERSION_13) {
        if (sess.cfg.max_version < TLS_VERSION_13) return error.UnsupportedVersion;
        sess.version = TLS_VERSION_13;
        const suite = try suiteFromId(suite_id);
        if (!suiteIsTls13(suite)) return error.UnsupportedSuite;
        if (!clientOffersSuite(sess, suite_id)) return error.UnsupportedSuite;
        if (sess.hrr_done and suite != sess.suite) return error.HandshakeFailed;
        sess.suite = suite;
        if (!have_key_share) return error.HandshakeFailed;

        const peer_share = body[peer_start .. peer_start + peer_len];
        sess.peer_group = peer_group;
        sess.peer_pub_len = peer_len;
        if (sess.hrr_done and peer_group != sess.hrr_group) return error.HandshakeFailed;
        if (peer_group == group_x25519) {
            if (peer_len != 32) return error.HandshakeFailed;
            copyBytes(sess.peer_pub[0..32], peer_share[0..32]);
            var peer: [32]u8 = undefined;
            copyBytes(peer[0..], sess.peer_pub[0..32]);
            var shared: [32]u8 = undefined;
            ecc.x25519(&sess.client_priv, &peer, &shared) catch return error.HandshakeFailed;
            try deriveTls13Handshake(sess, shared[0..]);
            sess.fallback_used = sess.cfg.offer_pq;
        } else if (peer_group == group_x25519_mlkem768) {
            if (peer_len != 1120) return error.HandshakeFailed;
            if (!sess.pq_x_ready) return error.HandshakeFailed;
            var share: [1120]u8 = undefined;
            copyBytes(share[0..], peer_share[0..1120]);
            var ct: [1088]u8 = undefined;
            var peer_x: [32]u8 = undefined;
            pqhybrid.x25519MlKem768ParseServerShare(&share, &ct, &peer_x);
            var mlss: [32]u8 = undefined;
            mlkem.mlkemDecaps(mlkem.mlkem768, sess.pq_x_dk[0..sess.pq_x_dk_len], ct[0..], &mlss) catch return error.HandshakeFailed;
            var xss: [32]u8 = undefined;
            ecc.x25519(&sess.pq_x_priv, &peer_x, &xss) catch return error.HandshakeFailed;
            var combined: [64]u8 = undefined;
            pqhybrid.hybridX25519MlKem768(&combined, &mlss, &xss);
            try deriveTls13Handshake(sess, combined[0..]);
            sess.fallback_used = false;
        } else if (peer_group == group_secp256r1_mlkem768) {
            if (peer_len != 1153) return error.HandshakeFailed;
            if (!sess.pq_p_ready) return error.HandshakeFailed;
            var share: [1153]u8 = undefined;
            copyBytes(share[0..], peer_share[0..1153]);
            var peer_pub: [65]u8 = undefined;
            var ct: [1088]u8 = undefined;
            pqhybrid.secp256r1MlKem768ParseServerShare(&share, &peer_pub, &ct);
            if (peer_pub[0] != 0x04) return error.HandshakeFailed;
            var pss: [32]u8 = undefined;
            ecc.p256Ecdh(&sess.pq_p_priv, &peer_pub, &pss) catch return error.HandshakeFailed;
            if (allZeroBytes(pss[0..])) return error.HandshakeFailed;
            var mlss: [32]u8 = undefined;
            mlkem.mlkemDecaps(mlkem.mlkem768, sess.pq_p_dk[0..sess.pq_p_dk_len], ct[0..], &mlss) catch return error.HandshakeFailed;
            var combined: [64]u8 = undefined;
            pqhybrid.hybridP256MlKem768(&combined, &pss, &mlss);
            try deriveTls13Handshake(sess, combined[0..]);
            sess.fallback_used = false;
        } else if (peer_group == group_secp256r1) {
            if (!sess.hrr_done) return error.UnsupportedGroup;
            if (sess.hrr_group != group_secp256r1) return error.HandshakeFailed;
            if (peer_len != 65 or peer_share[0] != 0x04) return error.HandshakeFailed;
            var peer_pub: [65]u8 = undefined;
            copyBytes(peer_pub[0..], peer_share[0..65]);
            var pss: [32]u8 = undefined;
            ecc.p256Ecdh(&sess.hrr_p256_priv, &peer_pub, &pss) catch return error.HandshakeFailed;
            if (allZeroBytes(pss[0..])) return error.HandshakeFailed;
            try deriveTls13Handshake(sess, pss[0..]);
            sess.fallback_used = sess.cfg.offer_pq;
        } else if (peer_group == group_secp384r1) {
            if (peer_len != 97 or peer_share[0] != 0x04) return error.HandshakeFailed;
            copyBytes(sess.peer_pub[0..97], peer_share[0..97]);
            var peer_pub: [97]u8 = undefined;
            copyBytes(peer_pub[0..], peer_share[0..97]);
            var pss: [48]u8 = undefined;
            if (sess.hrr_done) {
                if (sess.hrr_group != group_secp384r1) return error.HandshakeFailed;
                ecc.p384Ecdh(&sess.hrr_p384_priv, &peer_pub, &pss) catch return error.HandshakeFailed;
            } else {
                ecc.p384Ecdh(&sess.client_p384_priv, &peer_pub, &pss) catch return error.HandshakeFailed;
            }
            if (allZeroBytes(pss[0..])) return error.HandshakeFailed;
            try deriveTls13Handshake(sess, pss[0..]);
            sess.fallback_used = sess.cfg.offer_pq;
        } else if (peer_group == group_secp521r1) {
            if (peer_len != 133 or peer_share[0] != 0x04) return error.HandshakeFailed;
            copyBytes(sess.peer_pub[0..133], peer_share[0..133]);
            var peer_pub: [133]u8 = undefined;
            copyBytes(peer_pub[0..], peer_share[0..133]);
            var pss: [66]u8 = undefined;
            if (sess.hrr_done) {
                if (sess.hrr_group != group_secp521r1) return error.HandshakeFailed;
                ecc.p521Ecdh(&sess.hrr_p521_priv, &peer_pub, &pss) catch return error.HandshakeFailed;
            } else {
                ecc.p521Ecdh(&sess.client_p521_priv, &peer_pub, &pss) catch return error.HandshakeFailed;
            }
            if (allZeroBytes(pss[0..])) return error.HandshakeFailed;
            try deriveTls13Handshake(sess, pss[0..]);
            sess.fallback_used = sess.cfg.offer_pq;
        } else {
            return error.UnsupportedGroup;
        }
        sess.read_cipher = true;
        sess.write_cipher = true;
        sess.state = .RecvEncryptedExtensions;
        return;
    }

    // TLS 1.2 fallback.
    if (legacy_version != TLS_VERSION_12) return error.UnsupportedVersion;
    if (sess.cfg.min_version > TLS_VERSION_12) return error.UnsupportedVersion;
    if (sess.cfg.max_version >= TLS_VERSION_13) {
        // RFC 8446 §4.1.3: abort only if the sentinel IS present; a real
        // TLS 1.2-only server legitimately sends random bytes here.
        if (hasDowngradeSentinel(sess.server_random[0..])) return error.HandshakeFailed;
    }
    sess.version = TLS_VERSION_12;
    sess.suite = try suiteFromId(suite_id);
    if (!clientOffersSuite(sess, suite_id)) return error.UnsupportedSuite;
    sess.fallback_used = sess.cfg.offer_pq;
    if (suiteIsTls13(sess.suite)) return error.UnsupportedSuite;
    sess.ems_negotiated = have_ems and sess.ems_offered;
    if (have_alpn) try parseAlpnExtension(sess, body[alpn_start .. alpn_start + alpn_len]);
}

fn parseCertificateRequest13(sess: *TlsSession, body: []const u8) TlsError!void {
    if (body.len < 1) return error.Corrupt;
    const ctx_len = @intCast(usize, body[0]);
    var pos: usize = 1;
    if (ctx_len > body.len - pos) return error.Corrupt;
    copyBytes(sess.cert_req_ctx[0..ctx_len], body[pos .. pos + ctx_len]);
    sess.cert_req_ctx_len = @intCast(u8, ctx_len);
    pos += ctx_len;
    if (pos + 2 > body.len) return error.Corrupt;
    const ext_len = @intCast(usize, loadU16be(body, pos));
    pos += 2;
    if (pos + ext_len != body.len) return error.Corrupt;
    const end = pos + ext_len;
    while (pos < end) {
        if (end - pos < 4) return error.Corrupt;
        const elen = @intCast(usize, loadU16be(body, pos + 2));
        pos += 4;
        if (elen > end - pos) return error.Corrupt;
        pos += elen;
    }
    if (pos != end) return error.Corrupt;
    sess.client_auth_requested = true;
}

fn parseCertificateRequest12(sess: *TlsSession, body: []const u8) TlsError!void {
    if (body.len < 1) return error.Corrupt;
    const ct_len = @intCast(usize, body[0]);
    if (ct_len == 0) return error.Corrupt;
    var pos: usize = 1;
    if (ct_len > body.len - pos) return error.Corrupt;
    pos += ct_len;
    if (pos + 2 > body.len) return error.Corrupt;
    const sig_len = @intCast(usize, loadU16be(body, pos));
    if (sig_len < 2 or (sig_len & 1) != 0) return error.Corrupt;
    pos += 2;
    if (sig_len > body.len - pos) return error.Corrupt;
    pos += sig_len;
    if (pos + 2 > body.len) return error.Corrupt;
    const ca_len = @intCast(usize, loadU16be(body, pos));
    pos += 2;
    if (ca_len != body.len - pos) return error.Corrupt;
    sess.client_auth_requested = true;
}

fn handleCertificate(sess: *TlsSession, body: []const u8, tls13: bool) TlsError!void {
    var pos: usize = 0;
    if (tls13) {
        if (body.len < 1) return error.Corrupt;
        const ctx_len = @intCast(usize, body[0]);
        if (ctx_len != 0) return error.HandshakeFailed; // client auth requested; empty certificate sent; no client key available
        pos = 1;
        if (pos + ctx_len + 3 > body.len) return error.Corrupt;
        pos += ctx_len;
        const list_len = loadU24(body, pos);
        pos += 3;
        if (pos + list_len != body.len) return error.Corrupt;
    } else {
        if (body.len < 3) return error.Corrupt;
        const list_len = loadU24(body, 0);
        if (list_len != body.len - 3) return error.Corrupt;
        pos = 3;
    }

    var certs: [x509.MAX_CHAIN + 1][]const u8 = undefined;
    var count: usize = 0;
    while (pos < body.len) {
        if (body.len - pos < 3) return error.Corrupt;
        const n = loadU24(body, pos);
        pos += 3;
        if (n == 0 or n > body.len - pos) return error.Corrupt;
        if (count >= certs.len) return error.ChainTooLong;
        certs[count] = body[pos .. pos + n];
        count += 1;
        pos += n;
        if (tls13) {
            if (body.len - pos < 2) return error.Corrupt;
            const ext_len = @intCast(usize, loadU16be(body, pos));
            pos += 2;
            if (ext_len > body.len - pos) return error.Corrupt;
            pos += ext_len;
        }
    }
    if (count == 0) return error.Corrupt;
    if (count - 1 > x509.MAX_CHAIN) return error.ChainTooLong;

    var inters: [x509.MAX_CHAIN][]const u8 = undefined;
    var i: usize = 0;
    while (i < count - 1) : (i += 1) inters[i] = certs[i + 1];

    if (sess.cfg.trust_mode == .ca) {
        var arena_buf: [1]u8 = undefined;
        var ar = arena_mod.init(arena_buf[0..]);
        x509.x509VerifyChainPolicy(&ar, certs[0], inters[0 .. count - 1], sess.cfg.store,
            sess.cfg.hostname, sess.cfg.now_unix, sess.cfg.x509_policy) catch |e| return e;
    }

    var leaf: x509.Cert = undefined;
    x509.x509Parse(certs[0], &leaf) catch return error.Corrupt;

    var h = crypto.sha256Init();
    crypto.sha256Update(&h, certs[0]);
    crypto.sha256Final(&h, &sess.peer_fingerprint);
    sess.peer_fingerprint_valid = true;
    sess.peer_not_after = leaf.not_after;
    sess.peer_cert_valid = true;

    try parsePeerKey(leaf.spki, &sess.peer_key);
}

fn handleCertificateVerify(sess: *TlsSession, body: []const u8) TlsError!void {
    if (body.len < 4) return error.Corrupt;
    const scheme = loadU16be(body, 0);
    const sig_len = @intCast(usize, loadU16be(body, 2));
    if (4 + sig_len != body.len) return error.Corrupt;
    const sig = body[4..];

    if (scheme == sig_rsa_pkcs1_sha1 or scheme == sig_rsa_pkcs1_sha256 or
        scheme == sig_rsa_pkcs1_sha384 or scheme == sig_rsa_pkcs1_sha512) {
        return error.HandshakeFailed; // RFC 8446 §4.4.3 forbids PKCS#1 v1.5
    }

    const context = "TLS 1.3, server CertificateVerify";
    var content: [64 + 33 + 1 + 64]u8 = undefined;
    var i: usize = 0;
    while (i < 64) : (i += 1) content[i] = 0x20;
    copyBytes(content[64 .. 64 + context.len], context);
    content[64 + context.len] = 0;
    var th: [48]u8 = undefined;
    const transcript = transcriptHash(sess, sess.suite, &th);
    copyBytes(content[64 + context.len + 1 .. 64 + context.len + 1 + transcript.len], transcript);
    const content_len = 64 + context.len + 1 + transcript.len;
    sess.peer_cert_verify_len = body.len;
    sess.peer_cert_sig_alg = scheme;

    if (scheme == sig_ecdsa_sha256) {
        if (sess.peer_key.kind != 1) return error.UnsupportedAlgorithm;
        var hash: [32]u8 = undefined;
        var h = crypto.sha256Init();
        crypto.sha256Update(&h, content[0..content_len]);
        crypto.sha256Final(&h, &hash);
        var r: [32]u8 = undefined;
        var s: [32]u8 = undefined;
        parseEcdsaSigInto(sig, r[0..], s[0..]) catch return error.HandshakeFailed;
        if (!ecc.p256EcdsaVerify(&sess.peer_key.ec_pub, &hash, &r, &s)) return error.HandshakeFailed;
        return;
    }
    if (scheme == sig_ecdsa_sha384) {
        if (sess.peer_key.kind != 3) return error.UnsupportedAlgorithm;
        var hash: [48]u8 = undefined;
        var h = crypto.sha384Init();
        crypto.sha384Update(&h, content[0..content_len]);
        crypto.sha384Final(&h, &hash);
        var r: [48]u8 = undefined;
        var s: [48]u8 = undefined;
        parseEcdsaSigInto(sig, r[0..], s[0..]) catch return error.HandshakeFailed;
        if (!ecc.p384EcdsaVerify(&sess.peer_key.p384_pub, &hash, &r, &s)) return error.HandshakeFailed;
        return;
    }
    if (scheme == sig_ecdsa_sha512) {
        if (sess.peer_key.kind != 1 and sess.peer_key.kind != 3 and sess.peer_key.kind != 4) {
            return error.UnsupportedAlgorithm;
        }
        var hash: [64]u8 = undefined;
        var h = crypto.sha512Init();
        crypto.sha512Update(&h, content[0..content_len]);
        crypto.sha512Final(&h, &hash);
        if (sess.peer_key.kind == 4) {
            var r: [66]u8 = undefined;
            var s: [66]u8 = undefined;
            parseEcdsaSigInto(sig, r[0..], s[0..]) catch return error.HandshakeFailed;
            if (!ecc.p521EcdsaVerify(&sess.peer_key.p521_pub, &hash, &r, &s)) return error.HandshakeFailed;
            return;
        }
        if (sess.peer_key.kind == 3) {
            var h48: [48]u8 = undefined;
            copyBytes(h48[0..48], hash[0..48]);
            var r: [48]u8 = undefined;
            var s: [48]u8 = undefined;
            parseEcdsaSigInto(sig, r[0..], s[0..]) catch return error.HandshakeFailed;
            if (!ecc.p384EcdsaVerify(&sess.peer_key.p384_pub, &h48, &r, &s)) return error.HandshakeFailed;
            return;
        }
        var h32: [32]u8 = undefined;
        copyBytes(h32[0..32], hash[0..32]);
        var r: [32]u8 = undefined;
        var s: [32]u8 = undefined;
        parseEcdsaSigInto(sig, r[0..], s[0..]) catch return error.HandshakeFailed;
        if (!ecc.p256EcdsaVerify(&sess.peer_key.ec_pub, &h32, &r, &s)) return error.HandshakeFailed;
        return;
    }
    if (scheme == sig_rsa_pss_rsae_sha256) {
        if (sess.peer_key.kind != 2) return error.UnsupportedAlgorithm;
        var hash: [32]u8 = undefined;
        var h = crypto.sha256Init();
        crypto.sha256Update(&h, content[0..content_len]);
        crypto.sha256Final(&h, &hash);
        crypto.rsaVerifyPss(sess.peer_key.rsa_n[0..sess.peer_key.rsa_n_len],
            sess.peer_key.rsa_e, crypto.HashAlg.sha256, hash[0..], 32, sig) catch return error.HandshakeFailed;
        return;
    }
    if (scheme == sig_rsa_pss_rsae_sha384) {
        if (sess.peer_key.kind != 2) return error.UnsupportedAlgorithm;
        var hash: [48]u8 = undefined;
        var h = crypto.sha384Init();
        crypto.sha384Update(&h, content[0..content_len]);
        crypto.sha384Final(&h, &hash);
        crypto.rsaVerifyPss(sess.peer_key.rsa_n[0..sess.peer_key.rsa_n_len],
            sess.peer_key.rsa_e, crypto.HashAlg.sha384, hash[0..], 48, sig) catch return error.HandshakeFailed;
        return;
    }
    if (scheme == sig_rsa_pss_rsae_sha512) {
        if (sess.peer_key.kind != 2) return error.UnsupportedAlgorithm;
        var hash: [64]u8 = undefined;
        var h = crypto.sha512Init();
        crypto.sha512Update(&h, content[0..content_len]);
        crypto.sha512Final(&h, &hash);
        crypto.rsaVerifyPss(sess.peer_key.rsa_n[0..sess.peer_key.rsa_n_len],
            sess.peer_key.rsa_e, crypto.HashAlg.sha512, hash[0..], 64, sig) catch return error.HandshakeFailed;
        return;
    }
    if (scheme == sig_mldsa44) {
        if (sess.peer_key.kind != 0x10) return error.UnsupportedAlgorithm;
        mldsa.mldsaVerify(mldsa.mldsa44, sess.peer_key.mldsa_pub[0..sess.peer_key.mldsa_pub_len], content[0..content_len], sig) catch return error.HandshakeFailed;
        return;
    }
    if (scheme == sig_mldsa65) {
        if (sess.peer_key.kind != 0x11) return error.UnsupportedAlgorithm;
        mldsa.mldsaVerify(mldsa.mldsa65, sess.peer_key.mldsa_pub[0..sess.peer_key.mldsa_pub_len], content[0..content_len], sig) catch return error.HandshakeFailed;
        return;
    }
    if (scheme == sig_mldsa87) {
        if (sess.peer_key.kind != 0x12) return error.UnsupportedAlgorithm;
        mldsa.mldsaVerify(mldsa.mldsa87, sess.peer_key.mldsa_pub[0..sess.peer_key.mldsa_pub_len], content[0..content_len], sig) catch return error.HandshakeFailed;
        return;
    }
    if (scheme == sig_slh_sha2_128s) {
        if (sess.peer_key.kind != 0x20) return error.UnsupportedAlgorithm;
        slhdsa.slhdsaVerify(slhdsa.slh_sha2_128s, sess.peer_key.slhdsa_pub[0..sess.peer_key.slhdsa_pub_len], content[0..content_len], sig) catch return error.HandshakeFailed;
        return;
    }
    if (scheme == sig_slh_sha2_128f) {
        if (sess.peer_key.kind != 0x21) return error.UnsupportedAlgorithm;
        slhdsa.slhdsaVerify(slhdsa.slh_sha2_128f, sess.peer_key.slhdsa_pub[0..sess.peer_key.slhdsa_pub_len], content[0..content_len], sig) catch return error.HandshakeFailed;
        return;
    }
    if (scheme == sig_slh_sha2_192s) {
        if (sess.peer_key.kind != 0x22) return error.UnsupportedAlgorithm;
        slhdsa.slhdsaVerify(slhdsa.slh_sha2_192s, sess.peer_key.slhdsa_pub[0..sess.peer_key.slhdsa_pub_len], content[0..content_len], sig) catch return error.HandshakeFailed;
        return;
    }
    if (scheme == sig_slh_sha2_192f) {
        if (sess.peer_key.kind != 0x23) return error.UnsupportedAlgorithm;
        slhdsa.slhdsaVerify(slhdsa.slh_sha2_192f, sess.peer_key.slhdsa_pub[0..sess.peer_key.slhdsa_pub_len], content[0..content_len], sig) catch return error.HandshakeFailed;
        return;
    }
    if (scheme == sig_slh_sha2_256s) {
        if (sess.peer_key.kind != 0x24) return error.UnsupportedAlgorithm;
        slhdsa.slhdsaVerify(slhdsa.slh_sha2_256s, sess.peer_key.slhdsa_pub[0..sess.peer_key.slhdsa_pub_len], content[0..content_len], sig) catch return error.HandshakeFailed;
        return;
    }
    if (scheme == sig_slh_sha2_256f) {
        if (sess.peer_key.kind != 0x25) return error.UnsupportedAlgorithm;
        slhdsa.slhdsaVerify(slhdsa.slh_sha2_256f, sess.peer_key.slhdsa_pub[0..sess.peer_key.slhdsa_pub_len], content[0..content_len], sig) catch return error.HandshakeFailed;
        return;
    }
    if (scheme == sig_slh_shake_128s) {
        if (sess.peer_key.kind != 0x26) return error.UnsupportedAlgorithm;
        slhdsa.slhdsaVerify(slhdsa.slh_shake_128s, sess.peer_key.slhdsa_pub[0..sess.peer_key.slhdsa_pub_len], content[0..content_len], sig) catch return error.HandshakeFailed;
        return;
    }
    if (scheme == sig_slh_shake_128f) {
        if (sess.peer_key.kind != 0x27) return error.UnsupportedAlgorithm;
        slhdsa.slhdsaVerify(slhdsa.slh_shake_128f, sess.peer_key.slhdsa_pub[0..sess.peer_key.slhdsa_pub_len], content[0..content_len], sig) catch return error.HandshakeFailed;
        return;
    }
    if (scheme == sig_slh_shake_192s) {
        if (sess.peer_key.kind != 0x28) return error.UnsupportedAlgorithm;
        slhdsa.slhdsaVerify(slhdsa.slh_shake_192s, sess.peer_key.slhdsa_pub[0..sess.peer_key.slhdsa_pub_len], content[0..content_len], sig) catch return error.HandshakeFailed;
        return;
    }
    if (scheme == sig_slh_shake_192f) {
        if (sess.peer_key.kind != 0x29) return error.UnsupportedAlgorithm;
        slhdsa.slhdsaVerify(slhdsa.slh_shake_192f, sess.peer_key.slhdsa_pub[0..sess.peer_key.slhdsa_pub_len], content[0..content_len], sig) catch return error.HandshakeFailed;
        return;
    }
    if (scheme == sig_slh_shake_256s) {
        if (sess.peer_key.kind != 0x2A) return error.UnsupportedAlgorithm;
        slhdsa.slhdsaVerify(slhdsa.slh_shake_256s, sess.peer_key.slhdsa_pub[0..sess.peer_key.slhdsa_pub_len], content[0..content_len], sig) catch return error.HandshakeFailed;
        return;
    }
    if (scheme == sig_slh_shake_256f) {
        if (sess.peer_key.kind != 0x2B) return error.UnsupportedAlgorithm;
        slhdsa.slhdsaVerify(slhdsa.slh_shake_256f, sess.peer_key.slhdsa_pub[0..sess.peer_key.slhdsa_pub_len], content[0..content_len], sig) catch return error.HandshakeFailed;
        return;
    }
    return error.UnsupportedAlgorithm;
}

fn handleServerKeyExchange(sess: *TlsSession, body: []const u8) TlsError!void {
    if (body.len < 5) return error.Corrupt;
    if (body[0] != 3) return error.HandshakeFailed; // named_curve
    const group = loadU16be(body, 1);
    const pub_len = @intCast(usize, body[3]);
    if (4 + pub_len + 4 > body.len) return error.Corrupt;
    const params = body[0 .. 4 + pub_len];
    const sig_alg = loadU16be(body, 4 + pub_len);
    const sig_len = @intCast(usize, loadU16be(body, 6 + pub_len));
    if (8 + pub_len + sig_len != body.len) return error.Corrupt;
    const sig = body[8 + pub_len .. body.len];

    if (group == group_secp256r1) {
        if (pub_len != 65 or body[4] != 0x04) return error.HandshakeFailed;
    } else if (group == group_secp384r1) {
        if (pub_len != 97 or body[4] != 0x04) return error.HandshakeFailed;
    } else if (group == group_secp521r1) {
        if (pub_len != 133 or body[4] != 0x04) return error.HandshakeFailed;
    } else if (group == group_x25519) {
        if (pub_len != 32) return error.HandshakeFailed;
    } else {
        return error.UnsupportedGroup;
    }
    sess.peer_group = group;
    sess.peer_pub_len = pub_len;
    copyBytes(sess.peer_pub[0..pub_len], body[4 .. 4 + pub_len]);

    verifyServerKeyExchange(sess, params, sig_alg, sig) catch |e| {
        if (e == error.BadSignature) return error.HandshakeFailed;
        return e;
    };
}

fn sendClientFlight(sess: *TlsSession) TlsError!void {
    if (sess.client_auth_requested) {
        const cert_msg = [_]u8{ hs_certificate, 0, 0, 3, 0, 0, 0 };
        transcriptUpdate(sess, cert_msg[0..]);
        try queueRecord(sess, content_handshake, cert_msg[0..]);
    }

    var shared: [66]u8 = undefined;
    var shared_len: usize = 0;
    var cke: [134]u8 = undefined;
    var pub_len: usize = 0;

    if (sess.peer_group == group_secp256r1) {
        var priv: [32]u8 = undefined;
        var pub_bytes: [65]u8 = undefined;
        var peer: [65]u8 = undefined;
        copyBytes(peer[0..], sess.peer_pub[0..65]);
        ecc.p256Generate(sess.cfg.rng, &priv, &pub_bytes);
        var pss: [32]u8 = undefined;
        ecc.p256Ecdh(&priv, &peer, &pss) catch return error.HandshakeFailed;
        if (allZeroBytes(pss[0..])) return error.HandshakeFailed;
        copyBytes(shared[0..32], pss[0..]);
        shared_len = 32;
        pub_len = 65;
        cke[0] = 65;
        copyBytes(cke[1..66], pub_bytes[0..]);
    } else if (sess.peer_group == group_secp384r1) {
        var priv: [48]u8 = undefined;
        var pub_bytes: [97]u8 = undefined;
        var peer: [97]u8 = undefined;
        copyBytes(peer[0..], sess.peer_pub[0..97]);
        ecc.p384Generate(sess.cfg.rng, &priv, &pub_bytes);
        var sss: [48]u8 = undefined;
        ecc.p384Ecdh(&priv, &peer, &sss) catch return error.HandshakeFailed;
        if (allZeroBytes(sss[0..])) return error.HandshakeFailed;
        copyBytes(shared[0..48], sss[0..]);
        shared_len = 48;
        pub_len = 97;
        cke[0] = 97;
        copyBytes(cke[1..98], pub_bytes[0..]);
    } else if (sess.peer_group == group_secp521r1) {
        var priv: [66]u8 = undefined;
        var pub_bytes: [133]u8 = undefined;
        var peer: [133]u8 = undefined;
        copyBytes(peer[0..], sess.peer_pub[0..133]);
        ecc.p521Generate(sess.cfg.rng, &priv, &pub_bytes);
        var sss: [66]u8 = undefined;
        ecc.p521Ecdh(&priv, &peer, &sss) catch return error.HandshakeFailed;
        if (allZeroBytes(sss[0..])) return error.HandshakeFailed;
        copyBytes(shared[0..66], sss[0..]);
        shared_len = 66;
        pub_len = 133;
        cke[0] = 133;
        copyBytes(cke[1..134], pub_bytes[0..]);
    } else if (sess.peer_group == group_x25519) {
        var priv: [32]u8 = undefined;
        fillRandom(sess.cfg.rng, priv[0..]);
        priv[0] = priv[0] & 248;
        priv[31] = (priv[31] & 127) | 64;
        var pub_bytes: [32]u8 = undefined;
        try ecc.x25519Base(&priv, &pub_bytes);
        var peer: [32]u8 = undefined;
        copyBytes(peer[0..], sess.peer_pub[0..32]);
        var xss: [32]u8 = undefined;
        try ecc.x25519(&priv, &peer, &xss);
        copyBytes(shared[0..32], xss[0..]);
        shared_len = 32;
        pub_len = 32;
        cke[0] = 32;
        copyBytes(cke[1..33], pub_bytes[0..]);
    } else {
        return error.UnsupportedGroup;
    }
    copyBytes(sess.pre_master[0..shared_len], shared[0..shared_len]);
    sess.pre_master_len = shared_len;

    var msg: [138]u8 = undefined;
    msg[0] = hs_client_key_exchange;
    putU24(msg[0..], 1, 1 + pub_len);
    copyBytes(msg[4 .. 4 + 1 + pub_len], cke[0 .. 1 + pub_len]);
    const msg_len = 4 + 1 + pub_len;
    transcriptUpdate(sess, msg[0..msg_len]);
    try queueRecord(sess, content_handshake, msg[0..msg_len]);

    deriveKeys(sess);

    var ccs = [_]u8{1};
    try queueRecord(sess, content_change_cipher_spec, ccs[0..1]);
    sess.write_cipher = true;

    var verify: [TLS_FINISHED_LEN]u8 = undefined;
    computeFinished(sess, "client finished", &verify);
    var fin: [16]u8 = undefined;
    fin[0] = hs_finished;
    putU24(fin[0..], 1, TLS_FINISHED_LEN);
    copyBytes(fin[4..16], verify[0..]);
    transcriptUpdate(sess, fin[0..16]);
    try queueRecord(sess, content_handshake, fin[0..16]);

    sess.state = .RecvChangeCipherSpec;
}

fn verifyFinished13(sess: *TlsSession, body: []const u8) TlsError!void {
    const hlen = suiteHashLen(sess.suite);
    if (body.len != hlen) return error.HandshakeFailed;
    var want: [48]u8 = undefined;
    try finishedVerify13(sess.server_hs_secret[0..hlen], sess, sess.suite, want[0..hlen]);
    if (!eqSlice(body, want[0..hlen])) return error.HandshakeFailed;
}

fn handleFinished(sess: *TlsSession, body: []const u8) TlsError!void {
    if (body.len != TLS_FINISHED_LEN) return error.HandshakeFailed;
    var want: [TLS_FINISHED_LEN]u8 = undefined;
    computeFinished(sess, "server finished", &want);
    if (!eqSlice(body, want[0..])) return error.HandshakeFailed;
    sess.state = .Established;
}

fn handleHandshakeMessage(sess: *TlsSession, msg_type: u8, body: []const u8) TlsError!void {
    if (msg_type == hs_hello_request) return error.HandshakeFailed;
    if (msg_type == hs_server_hello) {
        if (sess.state != .RecvServerHello) return error.HandshakeFailed;
        try handleServerHello(sess, body);
        if (sess.version == TLS_VERSION_13) return;
        sess.state = .RecvCertificate;
        return;
    }
    if (msg_type == hs_encrypted_extensions) {
        if (sess.version != TLS_VERSION_13 or sess.state != .RecvEncryptedExtensions) return error.HandshakeFailed;
        if (body.len < 2) return error.Corrupt;
        const ext_len = @intCast(usize, loadU16be(body, 0));
        if (2 + ext_len != body.len) return error.Corrupt;
        const end = 2 + ext_len;
        var pos: usize = 2;
        while (pos < end) {
            if (end - pos < 4) return error.Corrupt;
            const ext_type = loadU16be(body, pos);
            const elen = @intCast(usize, loadU16be(body, pos + 2));
            pos += 4;
            if (elen > end - pos) return error.Corrupt;
            if (ext_type == ext_alpn) try parseAlpnExtension(sess, body[pos .. pos + elen]);
            pos += elen;
        }
        if (pos != end) return error.Corrupt;
        sess.state = .RecvCertificate;
        return;
    }
    if (msg_type == hs_certificate_request) {
        if (sess.version == TLS_VERSION_13) {
            if (sess.state != .RecvCertificate) {
                if (sess.peer_cert_valid) sess.last_reason = .cr_after_certificate;
                return error.HandshakeFailed;
            }
            if (sess.cr_seen_in_state) {
                sess.last_reason = .duplicate_cr;
                return error.HandshakeFailed;
            }
            try parseCertificateRequest13(sess, body);
            sess.cr_seen_in_state = true;
            return;
        }
        if (sess.state != .RecvServerHelloDone) {
            if (sess.peer_cert_valid) sess.last_reason = .cr_after_certificate;
            return error.HandshakeFailed;
        }
        if (sess.cr_seen_in_state) {
            sess.last_reason = .duplicate_cr;
            return error.HandshakeFailed;
        }
        try parseCertificateRequest12(sess, body);
        sess.cr_seen_in_state = true;
        return;
    }
    if (msg_type == hs_certificate) {
        if (sess.state != .RecvCertificate) return error.HandshakeFailed;
        const tls13 = sess.version == TLS_VERSION_13;
        try handleCertificate(sess, body, tls13);
        sess.cr_seen_in_state = false;
        if (tls13) {
            sess.state = .RecvCertificateVerify;
        } else {
            sess.state = .RecvServerKeyExchange;
        }
        return;
    }
    if (msg_type == hs_server_key_exchange) {
        if (sess.state != .RecvServerKeyExchange) return error.HandshakeFailed;
        try handleServerKeyExchange(sess, body);
        sess.state = .RecvServerHelloDone;
        return;
    }
    if (msg_type == hs_server_hello_done) {
        if (sess.state != .RecvServerHelloDone) return error.HandshakeFailed;
        if (body.len != 0) return error.HandshakeFailed;
        try sendClientFlight(sess);
        return;
    }
    if (msg_type == hs_new_session_ticket) {
        if (sess.state != .Established) return error.HandshakeFailed;
        return;
    }
    if (msg_type == hs_key_update) {
        try handleKeyUpdate(sess, body);
        return;
    }
    return error.HandshakeFailed;
}

fn handleKeyUpdate(sess: *TlsSession, body: []const u8) TlsError!void {
    if (sess.version != TLS_VERSION_13 or sess.state != .Established) {
        return error.HandshakeFailed;
    }
    if (body.len != 1) return error.HandshakeFailed;
    const req = body[0];
    if (req != 0 and req != 1) return error.HandshakeFailed;
    try rekeyRead13(sess);
    if (req == 1) {
        const ku = [_]u8{ hs_key_update, 0, 0, 1, 0 };
        try queueRecord(sess, content_handshake, ku[0..]);
        try rekeyWrite13(sess);
    }
}

fn drainHandshake(sess: *TlsSession) TlsError!void {
    while (sess.hs_len >= 4) {
        const mlen = loadU24(sess.hs_buf[0..], 1);
        if (mlen > TLS_HANDSHAKE_MAX - 4) return error.RecordTooLarge;
        const total = 4 + mlen;
        if (sess.hs_len < total) return;
        const msg_type = sess.hs_buf[0];
        if (msg_type == hs_hello_request) return error.HandshakeFailed;
        if (msg_type == hs_server_hello and sess.cfg.max_version >= TLS_VERSION_13 and
            sess.state == .RecvServerHello and
            isHelloRetryRequest(sess.hs_buf[4..total]))
        {
            try handleHelloRetryRequest(sess, sess.hs_buf[0..total], sess.hs_buf[4..total]);
        } else if (sess.version == TLS_VERSION_13) {
            if (sess.state == .Established) {
                if (msg_type == hs_new_session_ticket) {
                    // ignored: no resumption support
                } else if (msg_type == hs_key_update) {
                    try handleKeyUpdate(sess, sess.hs_buf[4..total]);
                } else if (msg_type == hs_certificate_request) {
                    sess.last_reason = .post_handshake_cr;
                    return error.HandshakeFailed;
                } else {
                    return error.HandshakeFailed;
                }
            } else if (msg_type == hs_certificate_verify) {
                if (sess.state != .RecvCertificateVerify) return error.HandshakeFailed;
                try handleCertificateVerify(sess, sess.hs_buf[4..total]);
                transcriptUpdate(sess, sess.hs_buf[0..total]);
                sess.state = .RecvFinished;
            } else if (msg_type == hs_finished and sess.state == .RecvFinished) {
                try verifyFinished13(sess, sess.hs_buf[4..total]);
                transcriptUpdate(sess, sess.hs_buf[0..total]);
                try finishServerFlight13(sess);
            } else {
                transcriptUpdate(sess, sess.hs_buf[0..total]);
                try handleHandshakeMessage(sess, msg_type, sess.hs_buf[4..total]);
            }
        } else if (msg_type == hs_finished and sess.state == .RecvFinished) {
            try handleFinished(sess, sess.hs_buf[4..total]);
            transcriptUpdate(sess, sess.hs_buf[0..total]);
        } else {
            transcriptUpdate(sess, sess.hs_buf[0..total]);
            try handleHandshakeMessage(sess, msg_type, sess.hs_buf[4..total]);
        }
        var i: usize = 0;
        while (total + i < sess.hs_len) : (i += 1) {
            sess.hs_buf[i] = sess.hs_buf[total + i];
        }
        sess.hs_len -= total;
        if (sess.pending_len > 0) return;
    }
}

fn decryptRecord(sess: *TlsSession, content_type: u8, frag: []const u8, pt: []u8) TlsError![]const u8 {
    if (!sess.read_cipher) return frag;
    const n = unprotectRecord(sess.suite, sess.server_key[0..suiteKeyLen(sess.suite)],
        sess.server_iv[0..suiteFixedIvLen(sess.suite)],
        sess.read_seq, content_type, TLS_VERSION_12, frag, pt) catch |e| {
        if (sess.state != .Established) return error.HandshakeFailed;
        return e;
    };
    sess.read_seq += 1;
    return pt[0..n];
}

fn bufferApplication(sess: *TlsSession, data: []const u8) TlsError!void {
    if (sess.app_end + data.len > sess.app.len) return error.AppTooLarge;
    copyBytes(sess.app[sess.app_end .. sess.app_end + data.len], data);
    sess.app_end += data.len;
}

fn recordAlert(sess: *TlsSession, level: u8, code: u8, flight: u8) void {
    sess.last_alert = TlsAlert{
        .seen = true,
        .level = level,
        .code = code,
        .flight = flight,
    };
    if (code == 116) sess.last_reason = .certificate_required;
}

fn handleRecord(sess: *TlsSession, hdr: *const RecordHeader, frag: []const u8) TlsError!void {
    var pt: [TLS_MAX_RECORD]u8 = undefined;

    if (hdr.content_type == content_change_cipher_spec and sess.version != TLS_VERSION_13 and sess.hrr_done) {
        // Middlebox-compat CCS after an HRR carries no 1.3 security meaning.
        if (frag.len != 1 or frag[0] != 1) return error.HandshakeFailed;
        return;
    }

    if (sess.version == TLS_VERSION_13) {
        if (hdr.content_type == content_change_cipher_spec) {
            // Middlebox-compat CCS carries no 1.3 security meaning.
            if (frag.len != 1 or frag[0] != 1) return error.HandshakeFailed;
            return;
        }
        if (hdr.content_type != content_application_data) return error.HandshakeFailed;

        var pt13: [TLS_MAX_WIRE_RECORD]u8 = undefined;
        const n = unprotectRecord13(sess.suite, sess.server_key[0..suiteKeyLen(sess.suite)],
            sess.server_iv[0..12], sess.read_seq, frag, pt13[0..]) catch |e| {
            if (sess.state != .Established) return error.HandshakeFailed;
            return e;
        };
        sess.read_seq += 1;
        if (n == 0) return error.Corrupt;
        const inner = pt13[n - 1];
        const plain_len = n - 1;
        if (inner == content_handshake) {
            if (sess.hs_len + plain_len > sess.hs_buf.len) return error.RecordTooLarge;
            copyBytes(sess.hs_buf[sess.hs_len .. sess.hs_len + plain_len], pt13[0..plain_len]);
            sess.hs_len += plain_len;
            try drainHandshake(sess);
            return;
        }
        if (inner == content_application_data) {
            if (sess.state != .Established) return error.HandshakeFailed;
            try bufferApplication(sess, pt13[0..plain_len]);
            return;
        }
        if (inner == content_alert) {
            if (plain_len < 2) return error.Corrupt;
            recordAlert(sess, pt13[0], pt13[1], ALERT_FLIGHT_TLS13_INNER);
            if (pt13[1] == 0) {
                sess.closed = true;
                return;
            }
            return error.HandshakeFailed;
        }
        return error.HandshakeFailed;
    }

    if (!sess.read_cipher and frag.len > TLS_MAX_PLAINTEXT_RECORD) return error.RecordTooLarge;

    if (hdr.content_type == content_handshake) {
        const plain = try decryptRecord(sess, content_handshake, frag, pt[0..]);
        if (sess.hs_len + plain.len > sess.hs_buf.len) return error.RecordTooLarge;
        copyBytes(sess.hs_buf[sess.hs_len .. sess.hs_len + plain.len], plain);
        sess.hs_len += plain.len;
        try drainHandshake(sess);
        return;
    }
    if (hdr.content_type == content_change_cipher_spec) {
        if (sess.state != .RecvChangeCipherSpec) return error.HandshakeFailed;
        if (frag.len != 1 or frag[0] != 1) return error.HandshakeFailed;
        sess.read_cipher = true;
        sess.read_seq = 0;
        sess.state = .RecvFinished;
        return;
    }
    if (hdr.content_type == content_application_data) {
        if (sess.state != .Established) return error.HandshakeFailed;
        const plain = try decryptRecord(sess, content_application_data, frag, pt[0..]);
        try bufferApplication(sess, plain);
        return;
    }
    if (hdr.content_type == content_alert) {
        const plain = try decryptRecord(sess, content_alert, frag, pt[0..]);
        if (plain.len < 2) return error.Corrupt;
        const flight: u8 = if (sess.read_cipher) ALERT_FLIGHT_TLS12_ENCRYPTED else ALERT_FLIGHT_PRE_KEY_PLAINTEXT;
        recordAlert(sess, plain[0], plain[1], flight);
        if (plain[1] == 0) {
            sess.closed = true;
            return;
        }
        return error.HandshakeFailed;
    }
    return error.HandshakeFailed;
}

fn flushPending(sess: *TlsSession, output: []u8) TlsError!TlsAction {
    const n = sess.pending_len;
    if (output.len < n) return error.OutputTooSmall;
    copyBytes(output[0..n], sess.pending[0..n]);
    sess.pending_len = 0;
    const sent: []const u8 = output[0..n];
    var action: TlsAction = TlsAction{ .send = sent };
    return action;
}

pub fn tlsInit(sess: *TlsSession, cfg: *TlsConfig) void {
    sess.cfg = cfg.*;
    sess.state = .SendClientHello;
    readerInit(&sess.reader);
    sess.hs_len = 0;
    sess.transcript_sha256 = crypto.sha256Init();
    sess.transcript_sha384 = crypto.sha384Init();
    sess.version = 0;
    sess.suite = CipherSuite.ecdsa_aes_128_gcm_sha256;
    sess.alpn = AlpnProtocol.none;
    sess.peer_group = 0;
    sess.peer_pub_len = 0;
    sess.peer_key.kind = 0;
    sess.peer_key.rsa_n_len = 0;
    sess.peer_key.rsa_e = 0;
    sess.peer_cert_verify_len = 0;
    sess.peer_cert_sig_alg = 0;
    zeroBytes(sess.peer_fingerprint[0..]);
    sess.peer_fingerprint_valid = false;
    sess.peer_not_after = 0;
    sess.peer_cert_valid = false;
    sess.fallback_used = false;
    sess.client_auth_requested = false;
    zeroBytes(sess.cert_req_ctx[0..]);
    sess.cert_req_ctx_len = 0;
    sess.cr_seen_in_state = false;
    sess.last_reason = TlsReason.none;
    sess.last_alert = TlsAlert{ .seen = false, .level = 0, .code = 0, .flight = ALERT_FLIGHT_NONE };
    sess.ems_offered = false;
    sess.ems_negotiated = false;
    zeroBytes(sess.ems_session_hash[0..]);
    sess.ems_session_hash_valid = false;
    sess.hrr_done = false;
    sess.hrr_group = 0;
    sess.hrr_cookie_len = 0;
    sess.ch1_sha256 = crypto.sha256Init();
    sess.ch1_sha384 = crypto.sha384Init();
    sess.pq_x_dk_len = 0;
    sess.pq_x_ready = false;
    sess.pq_p_dk_len = 0;
    sess.pq_p_ready = false;
    sess.client_priv[0] = 0;
    sess.client_pub[0] = 0;
    zeroBytes(sess.pre_master[0..]);
    sess.pre_master_len = 0;
    zeroBytes(sess.early_secret[0..]);
    zeroBytes(sess.handshake_secret[0..]);
    zeroBytes(sess.master_secret[0..]);
    zeroBytes(sess.client_hs_secret[0..]);
    zeroBytes(sess.server_hs_secret[0..]);
    zeroBytes(sess.client_app_secret[0..]);
    zeroBytes(sess.server_app_secret[0..]);
    sess.write_seq = 0;
    sess.read_seq = 0;
    sess.write_cipher = false;
    sess.read_cipher = false;
    sess.closed = false;
    sess.pending_len = 0;
    sess.app_start = 0;
    sess.app_end = 0;
}

pub fn tlsAlpnSelected(sess: *const TlsSession) AlpnProtocol {
    return sess.alpn;
}

pub fn tlsLastReason(sess: *const TlsSession) TlsReason {
    return sess.last_reason;
}

pub fn tlsLastAlert(sess: *const TlsSession) TlsAlert {
    return sess.last_alert;
}

pub fn tlsAlertText(a: TlsAlert, out: []u8) usize {
    var name: []const u8 = "unknown";
    if (!a.seen) {
        name = "none";
    } else {
        var i: usize = 0;
        while (i < alert_name_table.len) : (i += 1) {
            if (alert_name_table[i].code == a.code) {
                name = alert_name_table[i].name;
                break;
            }
        }
    }
    var n = name.len;
    if (n > out.len) n = out.len;
    copyBytes(out[0..n], name[0..n]);
    return n;
}

// The peer authentication signature scheme (TLS 1.3 CertificateVerify or
// TLS 1.2 ServerKeyExchange): 0 until one is verified.
pub fn peerCertSigAlg(sess: *const TlsSession) u16 {
    return sess.peer_cert_sig_alg;
}

// SHA-256 of the peer leaf DER. Returns false until a leaf certificate has
// been parsed; TOFU uses this as its pin without exposing the DER.
pub fn tlsPeerFingerprintSha256(sess: *const TlsSession, out: *[32]u8) bool {
    if (!sess.peer_fingerprint_valid) return false;
    copyBytes(out[0..], sess.peer_fingerprint[0..]);
    return true;
}

// Leaf notAfter in Unix seconds, or 0 when no leaf was parsed.
pub fn tlsPeerNotAfter(sess: *const TlsSession) i64 {
    return sess.peer_not_after;
}

// True when `offer_pq` was enabled but the negotiated group was classical.
pub fn fallbackUsed(sess: *const TlsSession) bool {
    return sess.fallback_used;
}

fn drainRecords(sess: *TlsSession) TlsError!void {
    while (true) {
        var hdr: RecordHeader = undefined;
        var frag: []const u8 = undefined;
        const more = readerNext(&sess.reader, &hdr, &frag) catch |e| {
            if (e == error.Closed) {
                if (sess.state == .Established) return;
                return error.HandshakeFailed;
            }
            return e;
        };
        if (!more) return;
        try handleRecord(sess, &hdr, frag);
        if (sess.closed) return;
    }
}

// Feed caller input incrementally: append only what fits the fixed record
// buffer, then drain every complete record before appending more. This admits
// an arbitrary-size input slice (including a whole captured server flight)
// with bounded memory.
fn feedInput(sess: *TlsSession, input: []const u8) TlsError!void {
    var off: usize = 0;
    while (off < input.len) {
        const buffered = readerBuffered(&sess.reader);
        if (buffered > sess.reader.buf.len) return error.Corrupt;
        const room = sess.reader.buf.len - buffered;
        if (room == 0) return error.RecordTooLarge;
        var take = input.len - off;
        if (take > room) take = room;
        try readerAppend(&sess.reader, input[off .. off + take]);
        off += take;
        try drainRecords(sess);
        if (sess.closed) return;
    }
}

pub fn tlsStep(sess: *TlsSession, input: []const u8, output: []u8) TlsError!TlsAction {
    if (sess.state == .Error) return error.HandshakeFailed;
    if (sess.closed) return TlsAction{ .closed = {} };

    if (sess.state == .SendClientHello) try sendClientHello(sess);
    if (input.len > 0) try feedInput(sess, input);
    try drainRecords(sess);

    if (sess.closed) return TlsAction{ .closed = {} };
    if (sess.pending_len > 0) return flushPending(sess, output);
    if (sess.state == .Established) return TlsAction{ .established = {} };
    return TlsAction{ .recv = 1 };
}

pub fn tlsRead(sess: *TlsSession, out: []u8) TlsError!usize {
    const avail = sess.app_end - sess.app_start;
    if (avail == 0 or out.len == 0) return 0;
    var n = out.len;
    if (n > avail) n = avail;
    copyBytes(out[0..n], sess.app[sess.app_start .. sess.app_start + n]);
    sess.app_start += n;
    if (sess.app_start == sess.app_end) {
        sess.app_start = 0;
        sess.app_end = 0;
    }
    return n;
}

pub fn tlsWrite(sess: *TlsSession, data: []const u8, output: []u8) TlsError!usize {
    if (sess.state != .Established) return error.HandshakeFailed;
    if (data.len == 0) return 0;

    var chunks: usize = data.len / TLS_MAX_PLAINTEXT_PER_RECORD;
    if (data.len % TLS_MAX_PLAINTEXT_PER_RECORD != 0) chunks += 1;
    var overhead: usize = 16;
    if (sess.version == TLS_VERSION_13) {
        overhead = 17;
    } else if (suiteIsAesGcm(sess.suite)) {
        overhead = 24;
    }
    const needed = chunks * RECORD_HEADER_LEN + data.len + chunks * overhead;
    if (output.len < needed) return error.OutputTooSmall;

    var out_off: usize = 0;
    var pos: usize = 0;
    while (pos < data.len) {
        var take: usize = data.len - pos;
        if (take > TLS_MAX_PLAINTEXT_PER_RECORD) take = TLS_MAX_PLAINTEXT_PER_RECORD;

        var protected: [TLS_MAX_WIRE_RECORD]u8 = undefined;
        var n: usize = 0;
        if (sess.version == TLS_VERSION_13) {
            n = try protectRecord13(sess.suite, sess.client_key[0..suiteKeyLen(sess.suite)],
                sess.client_iv[0..12],
                sess.write_seq, content_application_data, data[pos .. pos + take], protected[0..]);
        } else {
            n = try protectRecord(sess.suite, sess.client_key[0..suiteKeyLen(sess.suite)],
                sess.client_iv[0..suiteFixedIvLen(sess.suite)],
                sess.write_seq, content_application_data, TLS_VERSION_12, data[pos .. pos + take], protected[0..]);
        }
        sess.write_seq += 1;

        const total = RECORD_HEADER_LEN + n;
        if (output.len < out_off + total) return error.OutputTooSmall;
        _ = try encodeRecord(content_application_data, TLS_VERSION_12, protected[0..n], output[out_off..]);
        out_off += total;
        pos += take;
    }
    return out_off;
}
