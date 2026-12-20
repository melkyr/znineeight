// std_x509.zig — Z98 std lib: X.509 certificate parsing.
//
// Contract (spec §5.4): alloc no | errors Corrupt only at parse time |
// coroutine no. Pure except the caller-supplied `Cert` output. Every returned
// slice (subject, issuer, spki, sig, san_dns entries) points into the caller's
// DER buffer; nothing is copied and the DER must outlive the `Cert`.
//
// `Cert` owns fixed arrays of SAN entries: `SAN_MAX` (128) total across
// dNSName and iPAddress GeneralNames. A certificate with more entries returns
// the distinct `error.TooManySans` (never truncates).
// `san_dns`/`san_ip` point into `san_storage`/`san_ip_storage`; entries are in
// DER order.
//
// Fields:
//   subject/issuer  full DER Name TLV (header included)
//   subject_cn      subject CN value bytes (empty when absent)
//   spki            full DER SubjectPublicKeyInfo TLV
//   sig             signature BIT STRING octets (unused-bits byte stripped)
//   sig_alg/pk_alg  OID classification; unknown but well-formed OIDs are kept
//                   as `.unknown` (chain verification decides support)
//   not_before/after  UTC/GeneralizedTime -> i64 seconds since the Unix epoch
//   is_ca           basicConstraints cA (default false)
//   has_san         a subjectAltName extension was present
//   san_dns         dNSName GeneralNames (email/URI ignored)
//   san_ip          iPAddress GeneralNames (4 or 16 octets each)
//
// Time parsing accepts only the RFC 5280 DER forms: UTCTime
// "YYMMDDHHMMSSZ" (1950..2049) and GeneralizedTime "YYYYMMDDHHMMSSZ".

const asn1 = @import("std_asn1.zig");
const crypto = @import("std_crypto.zig");
const rsa = @import("std_rsa.zig");
const ecc = @import("std_ecc.zig");
const mldsa = @import("std_mldsa.zig");
const slhdsa = @import("std_slhdsa.zig");
const arena_mod = @import("std_arena.zig");

pub const X509Error = error{ Corrupt, TooManySans };

pub const SAN_MAX: usize = 128;

pub const SigAlg = enum {
    ecdsa_sha256,
    ecdsa_sha384,
    ecdsa_sha512,
    rsa_pkcs1_sha256,
    rsa_pkcs1_sha384,
    rsa_pkcs1_sha512,
    rsa_pss,
    mldsa44,
    mldsa65,
    mldsa87,
    slhdsa_sha2_128s,
    slhdsa_sha2_128f,
    slhdsa_sha2_192s,
    slhdsa_sha2_192f,
    slhdsa_sha2_256s,
    slhdsa_sha2_256f,
    slhdsa_shake_128s,
    slhdsa_shake_128f,
    slhdsa_shake_192s,
    slhdsa_shake_192f,
    slhdsa_shake_256s,
    slhdsa_shake_256f,
    unknown,
};

pub const PkAlg = enum {
    ec_p256,
    ec_p384,
    ec_p521,
    rsa,
    mldsa44,
    mldsa65,
    mldsa87,
    slhdsa_sha2_128s,
    slhdsa_sha2_128f,
    slhdsa_sha2_192s,
    slhdsa_sha2_192f,
    slhdsa_sha2_256s,
    slhdsa_sha2_256f,
    slhdsa_shake_128s,
    slhdsa_shake_128f,
    slhdsa_shake_192s,
    slhdsa_shake_192f,
    slhdsa_shake_256s,
    slhdsa_shake_256f,
    unknown,
};

// RSA-PSS hash selection. `.unsupported` records a well-formed but
// out-of-policy hash (notably SHA-1, which is the RFC 4055 default when the
// field is absent) so verification can reject it explicitly.
pub const PssHash = enum {
    sha256,
    sha384,
    sha512,
    unsupported,
};

pub const PssParams = struct {
    hash: PssHash,
    mgf_hash: PssHash,
    salt_len: u32,
    trailer_field: u32,
};

pub const Cert = struct {
    subject: []const u8,
    issuer: []const u8,
    subject_cn: []const u8,
    spki: []const u8,
    tbs: []const u8,
    sig: []const u8,
    sig_alg: SigAlg,
    pk_alg: PkAlg,
    pss: PssParams,
    not_before: i64,
    not_after: i64,
    is_ca: bool,
    has_path_len: bool,
    path_len: u32,
    has_key_usage: bool,
    ku_digital_signature: bool,
    ku_key_cert_sign: bool,
    has_eku: bool,
    eku_server_auth: bool,
    eku_any: bool,
    has_san: bool,
    san_dns: []const []const u8,
    san_storage: [SAN_MAX][]const u8,
    san_count: usize,
    san_ip: []const []const u8,
    san_ip_storage: [SAN_MAX][]const u8,
    san_ip_count: usize,
};

const OID_ECDSA_SHA256 = [_]u8{ 0x2a, 0x86, 0x48, 0xce, 0x3d, 0x04, 0x03, 0x02 };
const OID_ECDSA_SHA384 = [_]u8{ 0x2a, 0x86, 0x48, 0xce, 0x3d, 0x04, 0x03, 0x03 };
const OID_ECDSA_SHA512 = [_]u8{ 0x2a, 0x86, 0x48, 0xce, 0x3d, 0x04, 0x03, 0x04 };
const OID_RSA_SHA256 = [_]u8{ 0x2a, 0x86, 0x48, 0x86, 0xf7, 0x0d, 0x01, 0x01, 0x0b };
const OID_RSA_SHA384 = [_]u8{ 0x2a, 0x86, 0x48, 0x86, 0xf7, 0x0d, 0x01, 0x01, 0x0c };
const OID_RSA_SHA512 = [_]u8{ 0x2a, 0x86, 0x48, 0x86, 0xf7, 0x0d, 0x01, 0x01, 0x0d };
const OID_RSA_PSS = [_]u8{ 0x2a, 0x86, 0x48, 0x86, 0xf7, 0x0d, 0x01, 0x01, 0x0a };
pub const OID_EC_PUBLIC_KEY = [_]u8{ 0x2a, 0x86, 0x48, 0xce, 0x3d, 0x02, 0x01 };
pub const OID_PRIME256V1 = [_]u8{ 0x2a, 0x86, 0x48, 0xce, 0x3d, 0x03, 0x01, 0x07 };
pub const OID_SECP384R1 = [_]u8{ 0x2b, 0x81, 0x04, 0x00, 0x22 };
pub const OID_SECP521R1 = [_]u8{ 0x2b, 0x81, 0x04, 0x00, 0x23 };
pub const OID_RSA_ENCRYPTION = [_]u8{ 0x2a, 0x86, 0x48, 0x86, 0xf7, 0x0d, 0x01, 0x01, 0x01 };
const OID_BASIC_CONSTRAINTS = [_]u8{ 0x55, 0x1d, 0x13 };
const OID_SUBJECT_ALT_NAME = [_]u8{ 0x55, 0x1d, 0x11 };
const OID_KEY_USAGE = [_]u8{ 0x55, 0x1d, 0x0f };
const OID_EXT_KEY_USAGE = [_]u8{ 0x55, 0x1d, 0x25 };
const OID_EXT_SERVER_AUTH = [_]u8{ 0x2b, 0x06, 0x01, 0x05, 0x05, 0x07, 0x03, 0x01 };
const OID_EXT_ANY = [_]u8{ 0x55, 0x1d, 0x25, 0x00 };

// RFC 4055 RSA-PSS parameter OIDs and the SHA-2 hash OIDs.
const OID_MGF1 = [_]u8{ 0x2a, 0x86, 0x48, 0x86, 0xf7, 0x0d, 0x01, 0x01, 0x08 };
const OID_SHA256 = [_]u8{ 0x60, 0x86, 0x48, 0x01, 0x65, 0x03, 0x04, 0x02, 0x01 };
const OID_SHA384 = [_]u8{ 0x60, 0x86, 0x48, 0x01, 0x65, 0x03, 0x04, 0x02, 0x02 };
const OID_SHA512 = [_]u8{ 0x60, 0x86, 0x48, 0x01, 0x65, 0x03, 0x04, 0x02, 0x03 };

// NIST CSOR sigAlgs arc 2.16.840.1.101.3.4.3 (see the M4B preflight §4.5).
pub const OID_MLDSA44 = [_]u8{ 0x60, 0x86, 0x48, 0x01, 0x65, 0x03, 0x04, 0x03, 0x11 };
pub const OID_MLDSA65 = [_]u8{ 0x60, 0x86, 0x48, 0x01, 0x65, 0x03, 0x04, 0x03, 0x12 };
pub const OID_MLDSA87 = [_]u8{ 0x60, 0x86, 0x48, 0x01, 0x65, 0x03, 0x04, 0x03, 0x13 };
pub const OID_SLH_SHA2_128S = [_]u8{ 0x60, 0x86, 0x48, 0x01, 0x65, 0x03, 0x04, 0x03, 0x14 };
pub const OID_SLH_SHA2_128F = [_]u8{ 0x60, 0x86, 0x48, 0x01, 0x65, 0x03, 0x04, 0x03, 0x15 };
pub const OID_SLH_SHA2_192S = [_]u8{ 0x60, 0x86, 0x48, 0x01, 0x65, 0x03, 0x04, 0x03, 0x16 };
pub const OID_SLH_SHA2_192F = [_]u8{ 0x60, 0x86, 0x48, 0x01, 0x65, 0x03, 0x04, 0x03, 0x17 };
pub const OID_SLH_SHA2_256S = [_]u8{ 0x60, 0x86, 0x48, 0x01, 0x65, 0x03, 0x04, 0x03, 0x18 };
pub const OID_SLH_SHA2_256F = [_]u8{ 0x60, 0x86, 0x48, 0x01, 0x65, 0x03, 0x04, 0x03, 0x19 };
pub const OID_SLH_SHAKE_128S = [_]u8{ 0x60, 0x86, 0x48, 0x01, 0x65, 0x03, 0x04, 0x03, 0x1a };
pub const OID_SLH_SHAKE_128F = [_]u8{ 0x60, 0x86, 0x48, 0x01, 0x65, 0x03, 0x04, 0x03, 0x1b };
pub const OID_SLH_SHAKE_192S = [_]u8{ 0x60, 0x86, 0x48, 0x01, 0x65, 0x03, 0x04, 0x03, 0x1c };
pub const OID_SLH_SHAKE_192F = [_]u8{ 0x60, 0x86, 0x48, 0x01, 0x65, 0x03, 0x04, 0x03, 0x1d };
pub const OID_SLH_SHAKE_256S = [_]u8{ 0x60, 0x86, 0x48, 0x01, 0x65, 0x03, 0x04, 0x03, 0x1e };
pub const OID_SLH_SHAKE_256F = [_]u8{ 0x60, 0x86, 0x48, 0x01, 0x65, 0x03, 0x04, 0x03, 0x1f };

pub const SigOidEntry = struct {
    oid: []const u8,
    sig: SigAlg,
    pk: PkAlg,
};

pub const sig_oid_table = [_]SigOidEntry{
    .{ .oid = OID_ECDSA_SHA256[0..], .sig = SigAlg.ecdsa_sha256, .pk = PkAlg.unknown },
    .{ .oid = OID_ECDSA_SHA384[0..], .sig = SigAlg.ecdsa_sha384, .pk = PkAlg.unknown },
    .{ .oid = OID_ECDSA_SHA512[0..], .sig = SigAlg.ecdsa_sha512, .pk = PkAlg.unknown },
    .{ .oid = OID_RSA_SHA256[0..], .sig = SigAlg.rsa_pkcs1_sha256, .pk = PkAlg.unknown },
    .{ .oid = OID_RSA_SHA384[0..], .sig = SigAlg.rsa_pkcs1_sha384, .pk = PkAlg.unknown },
    .{ .oid = OID_RSA_SHA512[0..], .sig = SigAlg.rsa_pkcs1_sha512, .pk = PkAlg.unknown },
    .{ .oid = OID_RSA_PSS[0..], .sig = SigAlg.rsa_pss, .pk = PkAlg.unknown },
    .{ .oid = OID_MLDSA44[0..], .sig = SigAlg.mldsa44, .pk = PkAlg.mldsa44 },
    .{ .oid = OID_MLDSA65[0..], .sig = SigAlg.mldsa65, .pk = PkAlg.mldsa65 },
    .{ .oid = OID_MLDSA87[0..], .sig = SigAlg.mldsa87, .pk = PkAlg.mldsa87 },
    .{ .oid = OID_SLH_SHA2_128S[0..], .sig = SigAlg.slhdsa_sha2_128s, .pk = PkAlg.slhdsa_sha2_128s },
    .{ .oid = OID_SLH_SHA2_128F[0..], .sig = SigAlg.slhdsa_sha2_128f, .pk = PkAlg.slhdsa_sha2_128f },
    .{ .oid = OID_SLH_SHA2_192S[0..], .sig = SigAlg.slhdsa_sha2_192s, .pk = PkAlg.slhdsa_sha2_192s },
    .{ .oid = OID_SLH_SHA2_192F[0..], .sig = SigAlg.slhdsa_sha2_192f, .pk = PkAlg.slhdsa_sha2_192f },
    .{ .oid = OID_SLH_SHA2_256S[0..], .sig = SigAlg.slhdsa_sha2_256s, .pk = PkAlg.slhdsa_sha2_256s },
    .{ .oid = OID_SLH_SHA2_256F[0..], .sig = SigAlg.slhdsa_sha2_256f, .pk = PkAlg.slhdsa_sha2_256f },
    .{ .oid = OID_SLH_SHAKE_128S[0..], .sig = SigAlg.slhdsa_shake_128s, .pk = PkAlg.slhdsa_shake_128s },
    .{ .oid = OID_SLH_SHAKE_128F[0..], .sig = SigAlg.slhdsa_shake_128f, .pk = PkAlg.slhdsa_shake_128f },
    .{ .oid = OID_SLH_SHAKE_192S[0..], .sig = SigAlg.slhdsa_shake_192s, .pk = PkAlg.slhdsa_shake_192s },
    .{ .oid = OID_SLH_SHAKE_192F[0..], .sig = SigAlg.slhdsa_shake_192f, .pk = PkAlg.slhdsa_shake_192f },
    .{ .oid = OID_SLH_SHAKE_256S[0..], .sig = SigAlg.slhdsa_shake_256s, .pk = PkAlg.slhdsa_shake_256s },
    .{ .oid = OID_SLH_SHAKE_256F[0..], .sig = SigAlg.slhdsa_shake_256f, .pk = PkAlg.slhdsa_shake_256f },
};

pub const CurveOidEntry = struct {
    oid: []const u8,
    pk: PkAlg,
};

pub const curve_oid_table = [_]CurveOidEntry{
    .{ .oid = OID_PRIME256V1[0..], .pk = PkAlg.ec_p256 },
    .{ .oid = OID_SECP384R1[0..], .pk = PkAlg.ec_p384 },
    .{ .oid = OID_SECP521R1[0..], .pk = PkAlg.ec_p521 },
};

fn eqBytes(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (a[i] != b[i]) return false;
    }
    return true;
}

pub const SpkiStatus = enum { ok, malformed };

pub const SpkiView = struct {
    alg: []const u8,
    has_param: bool,
    first_param_ok: bool,
    first_param_is_oid: bool,
    first_param: []const u8,
    params_all_ok: bool,
    has_last_curve: bool,
    last_curve: []const u8,
    bits: []const u8,
};

fn readTlvOk(r: *asn1.Asn1Reader, t: *asn1.Tlv) bool {
    const x = asn1.asn1ReadTlv(r) catch return false;
    t.* = x;
    return true;
}

pub fn parseSpkiView(spki_der: []const u8, out: *SpkiView) SpkiStatus {
    var r = asn1.asn1Init(spki_der);
    var seq: asn1.Tlv = undefined;
    if (!readTlvOk(&r, &seq)) return .malformed;
    if (seq.cls != asn1.TagClass.universal or seq.tag != 16 or !seq.constructed) return .malformed;
    if (asn1.asn1Remaining(&r) != 0) return .malformed;
    var sr = asn1.asn1Init(seq.data);
    var alg: asn1.Tlv = undefined;
    var bits: asn1.Tlv = undefined;
    if (!readTlvOk(&sr, &alg)) return .malformed;
    if (alg.cls != asn1.TagClass.universal or alg.tag != 16 or !alg.constructed) return .malformed;
    if (!readTlvOk(&sr, &bits)) return .malformed;
    if (bits.cls != asn1.TagClass.universal or bits.tag != 3 or bits.constructed) return .malformed;
    if (asn1.asn1Remaining(&sr) != 0) return .malformed;
    var ar = asn1.asn1Init(alg.data);
    var oid: asn1.Tlv = undefined;
    if (!readTlvOk(&ar, &oid)) return .malformed;
    if (oid.cls != asn1.TagClass.universal or oid.tag != 6 or oid.constructed) return .malformed;

    out.alg = oid.data;
    out.bits = bits.data;
    out.has_param = asn1.asn1Remaining(&ar) != 0;
    out.first_param_ok = true;
    out.first_param_is_oid = false;
    out.first_param = oid.data[0..0];
    out.params_all_ok = true;
    out.has_last_curve = false;
    out.last_curve = oid.data[0..0];
    var first = true;
    while (asn1.asn1Remaining(&ar) != 0) {
        var p: asn1.Tlv = undefined;
        if (!readTlvOk(&ar, &p)) {
            out.params_all_ok = false;
            if (first) out.first_param_ok = false;
            break;
        }
        if (first) {
            first = false;
            out.first_param = p.data;
            out.first_param_is_oid = p.cls == asn1.TagClass.universal and p.tag == 6 and !p.constructed;
        }
        if (p.cls == asn1.TagClass.universal and p.tag == 6 and !p.constructed) {
            out.has_last_curve = true;
            out.last_curve = p.data;
        }
    }
    return .ok;
}

fn atEnd(r: *const asn1.Asn1Reader) bool {
    return asn1.asn1Remaining(r) == 0;
}

fn expectUniversal(r: *asn1.Asn1Reader, tag: u32, constructed: bool) X509Error!asn1.Tlv {
    var t = asn1.asn1ReadTlv(r) catch return error.Corrupt;
    if (t.cls != asn1.TagClass.universal) return error.Corrupt;
    if (t.tag != tag) return error.Corrupt;
    if (t.constructed != constructed) return error.Corrupt;
    return t;
}

fn expectContext(r: *asn1.Asn1Reader, tag: u32) X509Error!asn1.Tlv {
    var t = asn1.asn1ReadTlv(r) catch return error.Corrupt;
    if (t.cls != asn1.TagClass.context) return error.Corrupt;
    if (t.tag != tag) return error.Corrupt;
    return t;
}

fn sigAlgFromOid(oid: []const u8) SigAlg {
    var i: usize = 0;
    while (i < sig_oid_table.len) : (i += 1) {
        if (eqBytes(oid, sig_oid_table[i].oid)) return sig_oid_table[i].sig;
    }
    return SigAlg.unknown;
}

fn pkAlgFromOid(oid: []const u8) PkAlg {
    var i: usize = 0;
    while (i < sig_oid_table.len) : (i += 1) {
        if (eqBytes(oid, sig_oid_table[i].oid)) return sig_oid_table[i].pk;
    }
    return PkAlg.unknown;
}

pub fn curveAlgFromOid(oid: []const u8) PkAlg {
    var i: usize = 0;
    while (i < curve_oid_table.len) : (i += 1) {
        if (eqBytes(oid, curve_oid_table[i].oid)) return curve_oid_table[i].pk;
    }
    return PkAlg.unknown;
}

fn isPqSigAlg(a: SigAlg) bool {
    if (a == SigAlg.mldsa44 or a == SigAlg.mldsa65 or a == SigAlg.mldsa87) return true;
    if (a == SigAlg.slhdsa_sha2_128s or a == SigAlg.slhdsa_sha2_128f) return true;
    if (a == SigAlg.slhdsa_sha2_192s or a == SigAlg.slhdsa_sha2_192f) return true;
    if (a == SigAlg.slhdsa_sha2_256s or a == SigAlg.slhdsa_sha2_256f) return true;
    if (a == SigAlg.slhdsa_shake_128s or a == SigAlg.slhdsa_shake_128f) return true;
    if (a == SigAlg.slhdsa_shake_192s or a == SigAlg.slhdsa_shake_192f) return true;
    if (a == SigAlg.slhdsa_shake_256s or a == SigAlg.slhdsa_shake_256f) return true;
    return false;
}

fn pqPkAlgForSig(a: SigAlg) PkAlg {
    if (a == SigAlg.mldsa44) return PkAlg.mldsa44;
    if (a == SigAlg.mldsa65) return PkAlg.mldsa65;
    if (a == SigAlg.mldsa87) return PkAlg.mldsa87;
    if (a == SigAlg.slhdsa_sha2_128s) return PkAlg.slhdsa_sha2_128s;
    if (a == SigAlg.slhdsa_sha2_128f) return PkAlg.slhdsa_sha2_128f;
    if (a == SigAlg.slhdsa_sha2_192s) return PkAlg.slhdsa_sha2_192s;
    if (a == SigAlg.slhdsa_sha2_192f) return PkAlg.slhdsa_sha2_192f;
    if (a == SigAlg.slhdsa_sha2_256s) return PkAlg.slhdsa_sha2_256s;
    if (a == SigAlg.slhdsa_sha2_256f) return PkAlg.slhdsa_sha2_256f;
    if (a == SigAlg.slhdsa_shake_128s) return PkAlg.slhdsa_shake_128s;
    if (a == SigAlg.slhdsa_shake_128f) return PkAlg.slhdsa_shake_128f;
    if (a == SigAlg.slhdsa_shake_192s) return PkAlg.slhdsa_shake_192s;
    if (a == SigAlg.slhdsa_shake_192f) return PkAlg.slhdsa_shake_192f;
    if (a == SigAlg.slhdsa_shake_256s) return PkAlg.slhdsa_shake_256s;
    if (a == SigAlg.slhdsa_shake_256f) return PkAlg.slhdsa_shake_256f;
    return PkAlg.unknown;
}

const AlgId = struct {
    oid: asn1.Tlv,
    pss: PssParams,
};

// RFC 4055 defaults are SHA-1/MGF1-SHA1/salt 20/trailer 1. The SHA-1 defaults
// are recorded as `.unsupported` for an explicit verification reject.
const PSS_DEFAULTS = PssParams{
    .hash = PssHash.unsupported,
    .mgf_hash = PssHash.unsupported,
    .salt_len = 20,
    .trailer_field = 1,
};

fn hashFromOid(oid: []const u8) PssHash {
    if (eqBytes(oid, OID_SHA256[0..])) return PssHash.sha256;
    if (eqBytes(oid, OID_SHA384[0..])) return PssHash.sha384;
    if (eqBytes(oid, OID_SHA512[0..])) return PssHash.sha512;
    return PssHash.unsupported;
}

fn parseHashAlg(t: *const asn1.Tlv) X509Error!PssHash {
    if (t.cls != asn1.TagClass.universal or t.tag != 16 or !t.constructed) return error.Corrupt;
    var r = asn1.asn1Init(t.data);
    const oid = try expectUniversal(&r, 6, false);
    if (!atEnd(&r)) {
        const param = try expectUniversal(&r, 5, false);
        if (param.data.len != 0) return error.Corrupt;
        if (!atEnd(&r)) return error.Corrupt;
    }
    return hashFromOid(oid.data);
}

fn parseMgfHash(t: *const asn1.Tlv) X509Error!PssHash {
    if (t.cls != asn1.TagClass.universal or t.tag != 16 or !t.constructed) return error.Corrupt;
    var r = asn1.asn1Init(t.data);
    const oid = try expectUniversal(&r, 6, false);
    if (!eqBytes(oid.data, OID_MGF1[0..])) {
        // Well-formed but unsupported mask generator.
        while (!atEnd(&r)) {
            _ = asn1.asn1ReadTlv(&r) catch return error.Corrupt;
        }
        return PssHash.unsupported;
    }
    var mgf_hash = PssHash.unsupported;
    if (!atEnd(&r)) {
        const param = try expectUniversal(&r, 16, true);
        mgf_hash = try parseHashAlg(&param);
    }
    if (!atEnd(&r)) return error.Corrupt;
    return mgf_hash;
}

fn parseU32Int(t: *const asn1.Tlv) X509Error!u32 {
    if (t.cls != asn1.TagClass.universal or t.tag != 2 or t.constructed) return error.Corrupt;
    if (t.data.len == 0) return error.Corrupt;
    if ((t.data[0] & 0x80) != 0) return error.Corrupt;
    var i: usize = 0;
    while (i < t.data.len and t.data[i] == 0) : (i += 1) {}
    if (t.data.len - i > 4) return error.Corrupt;
    var v: u32 = 0;
    while (i < t.data.len) : (i += 1) v = (v << 8) | @intCast(u32, t.data[i]);
    return v;
}

fn parsePssParams(seq: *const asn1.Tlv) X509Error!PssParams {
    if (seq.cls != asn1.TagClass.universal or seq.tag != 16 or !seq.constructed) return error.Corrupt;
    var r = asn1.asn1Init(seq.data);
    var out = PSS_DEFAULTS;
    var seen_hash: bool = false;
    var seen_mgf: bool = false;
    var seen_salt: bool = false;
    var seen_trailer: bool = false;
    while (!atEnd(&r)) {
        const t = asn1.asn1ReadTlv(&r) catch return error.Corrupt;
        if (t.cls != asn1.TagClass.context or !t.constructed) return error.Corrupt;
        var cr = asn1.asn1Init(t.data);
        if (t.tag == 0) {
            if (seen_hash) return error.Corrupt;
            const alg = asn1.asn1ReadTlv(&cr) catch return error.Corrupt;
            if (!atEnd(&cr)) return error.Corrupt;
            out.hash = try parseHashAlg(&alg);
            seen_hash = true;
        } else if (t.tag == 1) {
            if (seen_mgf) return error.Corrupt;
            const alg = asn1.asn1ReadTlv(&cr) catch return error.Corrupt;
            if (!atEnd(&cr)) return error.Corrupt;
            out.mgf_hash = try parseMgfHash(&alg);
            seen_mgf = true;
        } else if (t.tag == 2) {
            if (seen_salt) return error.Corrupt;
            const i = asn1.asn1ReadTlv(&cr) catch return error.Corrupt;
            if (!atEnd(&cr)) return error.Corrupt;
            out.salt_len = try parseU32Int(&i);
            seen_salt = true;
        } else if (t.tag == 3) {
            if (seen_trailer) return error.Corrupt;
            const i = asn1.asn1ReadTlv(&cr) catch return error.Corrupt;
            if (!atEnd(&cr)) return error.Corrupt;
            out.trailer_field = try parseU32Int(&i);
            seen_trailer = true;
        } else {
            return error.Corrupt;
        }
    }
    return out;
}

fn pssEqual(a: PssParams, b: PssParams) bool {
    if (a.hash != b.hash) return false;
    if (a.mgf_hash != b.mgf_hash) return false;
    if (a.salt_len != b.salt_len) return false;
    if (a.trailer_field != b.trailer_field) return false;
    return true;
}

fn parseAlgId(r: *asn1.Asn1Reader) X509Error!AlgId {
    const seq = try expectUniversal(r, 16, true);
    var sr = asn1.asn1Init(seq.data);
    const oid = try expectUniversal(&sr, 6, false);
    var out = AlgId{ .oid = oid, .pss = PSS_DEFAULTS };
    if (eqBytes(oid.data, OID_RSA_PSS[0..])) {
        // RSASSA-PSS requires an explicit params SEQUENCE. Per RFC 4055 an
        // omitted SEQUENCE means SHA-1 defaults, which this policy rejects.
        if (atEnd(&sr)) return error.Corrupt;
        const params = try expectUniversal(&sr, 16, true);
        if (!atEnd(&sr)) return error.Corrupt;
        out.pss = try parsePssParams(&params);
        return out;
    }
    var has_params: bool = false;
    while (!atEnd(&sr)) {
        _ = asn1.asn1ReadTlv(&sr) catch return error.Corrupt;
        has_params = true;
    }
    // CSOR PQ algorithm identifiers carry no parameters; reject any deliberately.
    if (has_params and isPqSigAlg(sigAlgFromOid(oid.data))) return error.Corrupt;
    return out;
}

fn bitStringOctets(t: *const asn1.Tlv) X509Error![]const u8 {
    if (t.data.len < 1) return error.Corrupt;
    const unused: u8 = t.data[0];
    if (unused > 7) return error.Corrupt;
    if (unused != 0) return error.Corrupt;
    return t.data[1..];
}

fn digit(d: []const u8, off: usize) X509Error!i64 {
    const c: u8 = d[off];
    if (c < '0' or c > '9') return error.Corrupt;
    return @intCast(i64, c - '0');
}

fn two(d: []const u8, off: usize) X509Error!i64 {
    const hi = try digit(d, off);
    const lo = try digit(d, off + 1);
    return hi * 10 + lo;
}

fn four(d: []const u8, off: usize) X509Error!i64 {
    const a = try digit(d, off);
    const b = try digit(d, off + 1);
    const c = try digit(d, off + 2);
    const e = try digit(d, off + 3);
    return ((a * 10 + b) * 10 + c) * 10 + e;
}

fn isLeap(y: i64) bool {
    if (y % 400 == 0) return true;
    if (y % 100 == 0) return false;
    return y % 4 == 0;
}

fn daysInMonth(y: i64, m: i64) i64 {
    if (m == 1 or m == 3 or m == 5 or m == 7 or m == 8 or m == 10 or m == 12) return 31;
    if (m == 4 or m == 6 or m == 9 or m == 11) return 30;
    if (m == 2) {
        if (isLeap(y)) return 29;
        return 28;
    }
    return 0;
}

fn daysFromCivil(y_in: i64, m: i64, d: i64) i64 {
    var y = y_in;
    if (m <= 2) y -= 1;
    const era = y / 400;
    const yoe = y - era * 400;
    var mp = m - 3;
    if (m <= 2) mp = m + 9;
    const doy = (153 * mp + 2) / 5 + d - 1;
    const doe = yoe * 365 + yoe / 4 - yoe / 100 + doy;
    return era * 146097 + doe - 719468;
}

fn parseTime(t: *const asn1.Tlv) X509Error!i64 {
    if (t.cls != asn1.TagClass.universal) return error.Corrupt;
    var year: i64 = 0;
    var month: i64 = 0;
    var day: i64 = 0;
    var hour: i64 = 0;
    var minute: i64 = 0;
    var sec: i64 = 0;
    if (t.tag == 23) {
        if (t.data.len != 13) return error.Corrupt;
        if (t.data[12] != 'Z') return error.Corrupt;
        const yy = try two(t.data, 0);
        if (yy >= 50) {
            year = 1900 + yy;
        } else {
            year = 2000 + yy;
        }
        month = try two(t.data, 2);
        day = try two(t.data, 4);
        hour = try two(t.data, 6);
        minute = try two(t.data, 8);
        sec = try two(t.data, 10);
    } else if (t.tag == 24) {
        if (t.data.len != 15) return error.Corrupt;
        if (t.data[14] != 'Z') return error.Corrupt;
        year = try four(t.data, 0);
        month = try two(t.data, 4);
        day = try two(t.data, 6);
        hour = try two(t.data, 8);
        minute = try two(t.data, 10);
        sec = try two(t.data, 12);
    } else {
        return error.Corrupt;
    }
    if (year < 1) return error.Corrupt;
    if (month < 1 or month > 12) return error.Corrupt;
    if (day < 1 or day > daysInMonth(year, month)) return error.Corrupt;
    if (hour > 23 or minute > 59 or sec > 59) return error.Corrupt;
    const days = daysFromCivil(year, month, day);
    return days * 86400 + hour * 3600 + minute * 60 + sec;
}

fn parseValidity(t: *const asn1.Tlv, out: *Cert) X509Error!void {
    var r = asn1.asn1Init(t.data);
    const nb = asn1.asn1ReadTlv(&r) catch return error.Corrupt;
    const na = asn1.asn1ReadTlv(&r) catch return error.Corrupt;
    if (!atEnd(&r)) return error.Corrupt;
    out.not_before = try parseTime(&nb);
    out.not_after = try parseTime(&na);
}

const OID_CN_ATV = [_]u8{ 0x55, 0x04, 0x03 };

fn isCnStringTag(tag: u32) bool {
    if (tag == 12 or tag == 19 or tag == 20 or tag == 22 or tag == 30) return true;
    return false;
}

fn recordCn(oid: []const u8, value: *const asn1.Tlv, out: *Cert) void {
    if (eqBytes(oid, OID_CN_ATV[0..]) and
        value.cls == asn1.TagClass.universal and
        isCnStringTag(value.tag) and !value.constructed)
    {
        if (out.subject_cn.len == 0) out.subject_cn = value.data;
    }
}

// Extract the first commonName value from a subject Name DER TLV. The slice
// points into the caller's DER buffer (same lifetime contract as subject).
// Best-effort: unknown/malformed Name shapes leave subject_cn empty (existing
// synthetic certificates use a flattened SET { OID, value } encoding).
fn parseSubjectCn(subject: *const asn1.Tlv, out: *Cert) X509Error!void {
    out.subject_cn = subject.data[0..0];
    var r = asn1.asn1Init(subject.data);
    while (!atEnd(&r)) {
        const rdn = asn1.asn1ReadTlv(&r) catch return;
        if (rdn.cls != asn1.TagClass.universal or rdn.tag != 17 or !rdn.constructed) {
            return;
        }
        var rr = asn1.asn1Init(rdn.data);
        while (!atEnd(&rr)) {
            const first = asn1.asn1ReadTlv(&rr) catch return;
            if (first.cls != asn1.TagClass.universal) return;
            if (first.tag == 16 and first.constructed) {
                var ar = asn1.asn1Init(first.data);
                const oid = asn1.asn1ReadTlv(&ar) catch return;
                if (oid.cls != asn1.TagClass.universal or oid.tag != 6 or oid.constructed) return;
                if (atEnd(&ar)) return;
                const value = asn1.asn1ReadTlv(&ar) catch return;
                if (!atEnd(&ar)) return;
                recordCn(oid.data, &value, out);
            } else if (first.tag == 6 and !first.constructed) {
                if (atEnd(&rr)) return;
                const value = asn1.asn1ReadTlv(&rr) catch return;
                recordCn(first.data, &value, out);
            } else {
                return;
            }
        }
    }
}

fn parseSpki(t: *const asn1.Tlv, out: *Cert) X509Error!void {
    var v: SpkiView = undefined;
    if (parseSpkiView(t.full, &v) != .ok) return error.Corrupt;
    if (eqBytes(v.alg, OID_RSA_ENCRYPTION[0..]) or
        eqBytes(v.alg, OID_RSA_PSS[0..]))
    {
        out.pk_alg = PkAlg.rsa;
    } else if (eqBytes(v.alg, OID_EC_PUBLIC_KEY[0..])) {
        if (!v.has_param or !v.first_param_ok or !v.first_param_is_oid) return error.Corrupt;
        out.pk_alg = curveAlgFromOid(v.first_param);
    } else {
        const pq = pkAlgFromOid(v.alg);
        if (pq != PkAlg.unknown) {
            if (v.has_param) return error.Corrupt;
            out.pk_alg = pq;
        } else {
            out.pk_alg = PkAlg.unknown;
        }
    }
    if (v.bits.len < 1) return error.Corrupt;
    if (v.bits[0] != 0) return error.Corrupt;
}

fn parseBasicConstraints(data: []const u8, out: *Cert) X509Error!void {
    var r = asn1.asn1Init(data);
    const seq = try expectUniversal(&r, 16, true);
    if (!atEnd(&r)) return error.Corrupt;
    var sr = asn1.asn1Init(seq.data);
    var is_ca: bool = false;
    out.has_path_len = false;
    out.path_len = 0;
    if (!atEnd(&sr)) {
        const first = asn1.asn1ReadTlv(&sr) catch return error.Corrupt;
        if (first.cls == asn1.TagClass.universal and first.tag == 1) {
            if (first.data.len != 1) return error.Corrupt;
            is_ca = first.data[0] != 0;
            if (!atEnd(&sr)) {
                const pl = asn1.asn1ReadTlv(&sr) catch return error.Corrupt;
                out.path_len = try parseU32Int(&pl);
                out.has_path_len = true;
            }
        } else if (first.cls == asn1.TagClass.universal and first.tag == 2) {
            // pathLen without an explicit cA BOOLEAN; cA stays default false.
            out.path_len = try parseU32Int(&first);
            out.has_path_len = true;
        } else {
            return error.Corrupt;
        }
    }
    if (!atEnd(&sr)) return error.Corrupt;
    out.is_ca = is_ca;
}

fn parseKeyUsage(data: []const u8, out: *Cert) X509Error!void {
    var r = asn1.asn1Init(data);
    const bits = try expectUniversal(&r, 3, false);
    if (!atEnd(&r)) return error.Corrupt;
    if (bits.data.len < 1) return error.Corrupt;
    const unused: u8 = bits.data[0];
    if (unused > 7) return error.Corrupt;
    const octets = bits.data[1..];
    if (octets.len == 0 and unused != 0) return error.Corrupt;
    if (octets.len > 0 and unused > 0) {
        const mask: u8 = @intCast(u8, (@as(u16, 1) << @intCast(u16, unused)) - 1);
        if ((octets[octets.len - 1] & mask) != 0) return error.Corrupt;
    }
    out.has_key_usage = true;
    out.ku_digital_signature = false;
    out.ku_key_cert_sign = false;
    if (octets.len > 0) {
        // KeyUsage bit 0 = digitalSignature (0x80), bit 5 = keyCertSign (0x04).
        out.ku_digital_signature = (octets[0] & 0x80) != 0;
        out.ku_key_cert_sign = (octets[0] & 0x04) != 0;
    }
}

fn parseExtKeyUsage(data: []const u8, out: *Cert) X509Error!void {
    var r = asn1.asn1Init(data);
    const seq = try expectUniversal(&r, 16, true);
    if (!atEnd(&r)) return error.Corrupt;
    var sr = asn1.asn1Init(seq.data);
    out.has_eku = true;
    out.eku_server_auth = false;
    out.eku_any = false;
    while (!atEnd(&sr)) {
        const oid = try expectUniversal(&sr, 6, false);
        if (eqBytes(oid.data, OID_EXT_SERVER_AUTH[0..])) out.eku_server_auth = true;
        if (eqBytes(oid.data, OID_EXT_ANY[0..])) out.eku_any = true;
    }
}

fn parseSan(data: []const u8, out: *Cert) X509Error!void {
    var r = asn1.asn1Init(data);
    const seq = try expectUniversal(&r, 16, true);
    if (!atEnd(&r)) return error.Corrupt;
    out.has_san = true;
    var sr = asn1.asn1Init(seq.data);
    while (!atEnd(&sr)) {
        const gn = asn1.asn1ReadTlv(&sr) catch return error.Corrupt;
        if (gn.cls == asn1.TagClass.context and (gn.tag == 2 or gn.tag == 7)) {
            if (gn.constructed) return error.Corrupt;
            if (out.san_count + out.san_ip_count >= SAN_MAX) return error.TooManySans;
            if (gn.tag == 2) {
                out.san_storage[out.san_count] = gn.data;
                out.san_count += 1;
            } else {
                if (gn.data.len != 4 and gn.data.len != 16) return error.Corrupt;
                out.san_ip_storage[out.san_ip_count] = gn.data;
                out.san_ip_count += 1;
            }
        }
    }
}

fn parseExtensions(data: []const u8, out: *Cert) X509Error!void {
    var r = asn1.asn1Init(data);
    const seq = try expectUniversal(&r, 16, true);
    if (!atEnd(&r)) return error.Corrupt;
    var sr = asn1.asn1Init(seq.data);
    while (!atEnd(&sr)) {
        const ext = try expectUniversal(&sr, 16, true);
        var xr = asn1.asn1Init(ext.data);
        const oid = try expectUniversal(&xr, 6, false);
        if (atEnd(&xr)) return error.Corrupt;
        var value = asn1.asn1ReadTlv(&xr) catch return error.Corrupt;
        if (value.cls == asn1.TagClass.universal and value.tag == 1) {
            if (value.data.len != 1) return error.Corrupt;
            value = asn1.asn1ReadTlv(&xr) catch return error.Corrupt;
        }
        if (value.cls != asn1.TagClass.universal) return error.Corrupt;
        if (value.tag != 4 or value.constructed) return error.Corrupt;
        if (!atEnd(&xr)) return error.Corrupt;
        if (eqBytes(oid.data, OID_BASIC_CONSTRAINTS[0..])) {
            try parseBasicConstraints(value.data, out);
        } else if (eqBytes(oid.data, OID_SUBJECT_ALT_NAME[0..])) {
            try parseSan(value.data, out);
        } else if (eqBytes(oid.data, OID_KEY_USAGE[0..])) {
            try parseKeyUsage(value.data, out);
        } else if (eqBytes(oid.data, OID_EXT_KEY_USAGE[0..])) {
            try parseExtKeyUsage(value.data, out);
        }
    }
}

fn parseTbs(data: []const u8, out: *Cert, inner_alg: *AlgId) X509Error!void {
    var r = asn1.asn1Init(data);
    var first = asn1.asn1ReadTlv(&r) catch return error.Corrupt;
    if (first.cls == asn1.TagClass.context and first.tag == 0 and first.constructed) {
        var vr = asn1.asn1Init(first.data);
        const ver = try expectUniversal(&vr, 2, false);
        if (ver.data.len == 0) return error.Corrupt;
        if (!atEnd(&vr)) return error.Corrupt;
        const serial = try expectUniversal(&r, 2, false);
        if (serial.data.len == 0) return error.Corrupt;
    } else {
        if (first.cls != asn1.TagClass.universal) return error.Corrupt;
        if (first.tag != 2 or first.constructed) return error.Corrupt;
        if (first.data.len == 0) return error.Corrupt;
    }

    const inner_sig_alg = try parseAlgId(&r);
    inner_alg.* = inner_sig_alg;
    const issuer = try expectUniversal(&r, 16, true);
    const validity = try expectUniversal(&r, 16, true);
    const subject = try expectUniversal(&r, 16, true);
    const spki = try expectUniversal(&r, 16, true);

    out.issuer = issuer.full;
    out.subject = subject.full;
    out.spki = spki.full;
    try parseValidity(&validity, out);
    try parseSpki(&spki, out);

    out.is_ca = false;
    out.has_path_len = false;
    out.path_len = 0;
    out.has_key_usage = false;
    out.ku_digital_signature = false;
    out.ku_key_cert_sign = false;
    out.has_eku = false;
    out.eku_server_auth = false;
    out.eku_any = false;
    out.has_san = false;
    out.san_count = 0;
    out.san_ip_count = 0;
    try parseSubjectCn(&subject, out);
    while (!atEnd(&r)) {
        const extra = asn1.asn1ReadTlv(&r) catch return error.Corrupt;
        if (extra.cls != asn1.TagClass.context) return error.Corrupt;
        if (extra.tag == 3) {
            if (!extra.constructed) return error.Corrupt;
            try parseExtensions(extra.data, out);
        } else if (extra.tag != 1 and extra.tag != 2) {
            return error.Corrupt;
        }
    }
    out.san_dns = out.san_storage[0..out.san_count];
    out.san_ip = out.san_ip_storage[0..out.san_ip_count];
}

pub fn x509Parse(der: []const u8, out: *Cert) X509Error!void {
    var r = asn1.asn1Init(der);
    const cert = try expectUniversal(&r, 16, true);
    if (!atEnd(&r)) return error.Corrupt;
    var cr = asn1.asn1Init(cert.data);
    const tbs = try expectUniversal(&cr, 16, true);
    const alg = try parseAlgId(&cr);
    const sig_bits = try expectUniversal(&cr, 3, false);
    if (!atEnd(&cr)) return error.Corrupt;

    const sig = try bitStringOctets(&sig_bits);
    out.sig = sig;
    out.sig_alg = sigAlgFromOid(alg.oid.data);
    out.pss = alg.pss;
    out.tbs = tbs.full;
    var inner_alg: AlgId = undefined;
    try parseTbs(tbs.data, out, &inner_alg);
    if (!eqBytes(inner_alg.oid.data, alg.oid.data)) return error.Corrupt;
    if (out.sig_alg == SigAlg.rsa_pss and !pssEqual(inner_alg.pss, alg.pss)) return error.Corrupt;
}

// ---------------------------------------------------------------------------
// Chain verification + pinned trust store (spec §5.4 / §5.5).
// ---------------------------------------------------------------------------

pub const X509VerifyError = error{
    CertificateExpired,
    CertificateNotYetValid,
    UnknownIssuer,
    HostnameMismatch,
    BadSignature,
    ChainTooLong,
    Corrupt,
    UnsupportedAlgorithm,
};

// Explicit X.509 chain-verification policy. Trusted roots are exempt from the
// CA check. When KU/EKU extensions are absent they are unconstrained; when
// present they are enforced according to these flags. nameConstraints is
// explicitly unenforced: `enforce_name_constraints` must stay false and the
// extension is parsed only as an unknown extension (never applied).
pub const X509Policy = struct {
    require_ca: bool,
    enforce_path_len: bool,
    enforce_key_usage: bool,
    enforce_eku: bool,
    enforce_name_constraints: bool,
};

pub const strict_policy = X509Policy{
    .require_ca = true,
    .enforce_path_len = true,
    .enforce_key_usage = true,
    .enforce_eku = true,
    .enforce_name_constraints = false,
};

pub const TrustStoreError = error{ Corrupt, OutOfMemory };

pub const MAX_CHAIN: usize = 8;

pub const TrustAnchor = struct {
    subject: []const u8,
    spki: []const u8,
    not_before: i64,
    not_after: i64,
};

pub const TrustStore = struct {
    anchors: []TrustAnchor,
};

fn readU16Le(bytes: []const u8, off: usize) u16 {
    return @intCast(u16, bytes[off]) | (@intCast(u16, bytes[off + 1]) << 8);
}

fn readU32Le(bytes: []const u8, off: usize) u32 {
    return @intCast(u32, bytes[off]) |
        (@intCast(u32, bytes[off + 1]) << 8) |
        (@intCast(u32, bytes[off + 2]) << 16) |
        (@intCast(u32, bytes[off + 3]) << 24);
}

fn copyTo(dst: [*]u8, src: []const u8) void {
    var i: usize = 0;
    while (i < src.len) : (i += 1) dst[i] = src[i];
}

// Pinned little-endian store (spec §5.5):
//   "Z98CA100" | u32 count | u32 total_len | entries
//   entry = u16 subject_len, u16 spki_len, u32 not_before, u32 not_after,
//           subject_der, spki_der
pub fn trustStoreLoad(arena: *arena_mod.Arena, bytes: []const u8, out: *TrustStore) TrustStoreError!void {
    if (bytes.len < 16) return error.Corrupt;
    if (bytes[0] != 'Z' or bytes[1] != '9' or bytes[2] != '8' or bytes[3] != 'C' or
        bytes[4] != 'A' or bytes[5] != '1' or bytes[6] != '0' or bytes[7] != '0')
        return error.Corrupt;
    const count = readU32Le(bytes, 8);
    const total_len = readU32Le(bytes, 12);
    if (@intCast(usize, total_len) != bytes.len) return error.Corrupt;
    // Each entry needs at least its 12-byte header; reject absurd counts before
    // sizing the anchor array.
    if (@intCast(usize, count) > (bytes.len - 16) / 12) return error.Corrupt;

    const n = @intCast(usize, count);
    const raw = arena_mod.alloc(arena, n * @sizeOf(TrustAnchor)) catch return error.OutOfMemory;
    var anchors: [*]TrustAnchor = @ptrCast([*]TrustAnchor, raw);

    var off: usize = 16;
    var idx: usize = 0;
    while (idx < n) : (idx += 1) {
        if (bytes.len - off < 12) return error.Corrupt;
        const subject_len = @intCast(usize, readU16Le(bytes, off));
        const spki_len = @intCast(usize, readU16Le(bytes, off + 2));
        const not_before = @intCast(i64, readU32Le(bytes, off + 4));
        const not_after = @intCast(i64, readU32Le(bytes, off + 8));
        off += 12;
        if (subject_len == 0 or spki_len == 0) return error.Corrupt;
        if (subject_len + spki_len > bytes.len - off) return error.Corrupt;

        const sraw = arena_mod.alloc(arena, subject_len) catch return error.OutOfMemory;
        copyTo(sraw, bytes[off .. off + subject_len]);
        const kraw = arena_mod.alloc(arena, spki_len) catch return error.OutOfMemory;
        copyTo(kraw, bytes[off + subject_len .. off + subject_len + spki_len]);
        anchors[idx] = TrustAnchor{
            .subject = sraw[0..subject_len],
            .spki = kraw[0..spki_len],
            .not_before = not_before,
            .not_after = not_after,
        };
        off += subject_len + spki_len;
    }
    if (off != bytes.len) return error.Corrupt;
    out.anchors = anchors[0..n];
}

fn checkValidity(not_before: i64, not_after: i64, now_unix: i64) X509VerifyError!void {
    if (now_unix < not_before) return error.CertificateNotYetValid;
    if (now_unix > not_after) return error.CertificateExpired;
}

// Split an SPKI into (algorithm OID, curve OID or empty, key octets).
fn spkiParts(spki_der: []const u8, alg: *[]const u8, curve: *[]const u8, key: *[]const u8) X509VerifyError!void {
    var v: SpkiView = undefined;
    if (parseSpkiView(spki_der, &v) != .ok) return error.BadSignature;
    if (!v.params_all_ok) return error.BadSignature;
    alg.* = v.alg;
    curve.* = v.last_curve;
    if (v.bits.len < 2 or v.bits[0] != 0) return error.BadSignature;
    key.* = v.bits[1..];
}

// DER INTEGER -> fixed-width big-endian (left padded with zeros).
fn derIntToFixed(data: []const u8, out: []u8) X509VerifyError!void {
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

pub fn ecdsaSigParts(sig: []const u8, r_out: []u8, s_out: []u8) X509VerifyError!void {
    var r = asn1.asn1Init(sig);
    const seq = asn1.asn1ReadTlv(&r) catch return error.BadSignature;
    if (seq.cls != asn1.TagClass.universal or seq.tag != 16 or !seq.constructed) return error.BadSignature;
    if (!atEnd(&r)) return error.BadSignature;
    var sr = asn1.asn1Init(seq.data);
    const ri = asn1.asn1ReadTlv(&sr) catch return error.BadSignature;
    const si = asn1.asn1ReadTlv(&sr) catch return error.BadSignature;
    if (!atEnd(&sr)) return error.BadSignature;
    if (ri.cls != asn1.TagClass.universal or ri.tag != 2 or ri.constructed) return error.BadSignature;
    if (si.cls != asn1.TagClass.universal or si.tag != 2 or si.constructed) return error.BadSignature;
    try derIntToFixed(ri.data, r_out);
    try derIntToFixed(si.data, s_out);
}

fn effectiveBitLen(bytes: []const u8) usize {
    var i: usize = 0;
    while (i < bytes.len and bytes[i] == 0) : (i += 1) {}
    if (i >= bytes.len) return 0;
    var bits: usize = (bytes.len - i - 1) * 8;
    var v: u8 = bytes[i];
    while (v != 0) {
        bits += 1;
        v = v >> 1;
    }
    return bits;
}

pub const RsaKeyStatus = enum { ok, malformed, bad, exp_zero, unsupported };

pub fn parseRsaPublicKey(key_der: []const u8, n_out: *[]const u8, e_out: *u32) RsaKeyStatus {
    var r = asn1.asn1Init(key_der);
    var seq: asn1.Tlv = undefined;
    if (!readTlvOk(&r, &seq)) return .malformed;
    if (seq.cls != asn1.TagClass.universal or seq.tag != 16 or !seq.constructed) return .malformed;
    if (asn1.asn1Remaining(&r) != 0) return .malformed;
    var sr = asn1.asn1Init(seq.data);
    var mod: asn1.Tlv = undefined;
    var exp: asn1.Tlv = undefined;
    if (!readTlvOk(&sr, &mod)) return .malformed;
    if (!readTlvOk(&sr, &exp)) return .malformed;
    if (asn1.asn1Remaining(&sr) != 0) return .malformed;
    if (mod.cls != asn1.TagClass.universal or mod.tag != 2 or mod.constructed) return .malformed;
    if (exp.cls != asn1.TagClass.universal or exp.tag != 2 or exp.constructed) return .malformed;

    if (mod.data.len == 0) return .bad;
    if ((mod.data[0] & 0x80) != 0) return .bad;
    var ms: usize = 0;
    while (ms < mod.data.len and mod.data[ms] == 0) : (ms += 1) {}
    if (ms >= mod.data.len) return .bad;
    n_out.* = mod.data[ms..];

    if (exp.data.len == 0) return .bad;
    if ((exp.data[0] & 0x80) != 0) return .bad;
    var es: usize = 0;
    while (es < exp.data.len and exp.data[es] == 0) : (es += 1) {}
    if (es >= exp.data.len) return .exp_zero;
    if (exp.data.len - es > 4) return .unsupported;

    var e: u32 = 0;
    var i: usize = es;
    while (i < exp.data.len) : (i += 1) e = (e << 8) | @intCast(u32, exp.data[i]);
    if (e == 0) return .bad;
    e_out.* = e;
    return .ok;
}

fn rsaKeyParams(key_der: []const u8, n_out: *[]const u8, e_out: *u32) X509VerifyError!void {
    const st = parseRsaPublicKey(key_der, n_out, e_out);
    if (st == .ok) return;
    if (st == .unsupported) return error.UnsupportedAlgorithm;
    return error.BadSignature;
}

const PathNode = struct {
    subject: []const u8,
    issuer: []const u8,
    spki: []const u8,
    tbs: []const u8,
    sig: []const u8,
    sig_alg: SigAlg,
    // Kept as scalar fields (not a nested struct): the compiler's array
    // zero-init emits `field = 0`, which only works for scalar fields.
    pss_hash: PssHash,
    pss_mgf_hash: PssHash,
    pss_salt_len: u32,
    pss_trailer_field: u32,
    not_before: i64,
    not_after: i64,
    is_ca: bool,
    has_path_len: bool,
    path_len: u32,
    has_key_usage: bool,
    ku_digital_signature: bool,
    ku_key_cert_sign: bool,
    has_eku: bool,
    eku_server_auth: bool,
    eku_any: bool,
};

fn pathCopy(dst: *PathNode, cert: *const Cert) void {
    dst.* = PathNode{
        .subject = cert.subject,
        .issuer = cert.issuer,
        .spki = cert.spki,
        .tbs = cert.tbs,
        .sig = cert.sig,
        .sig_alg = cert.sig_alg,
        .pss_hash = cert.pss.hash,
        .pss_mgf_hash = cert.pss.mgf_hash,
        .pss_salt_len = cert.pss.salt_len,
        .pss_trailer_field = cert.pss.trailer_field,
        .not_before = cert.not_before,
        .not_after = cert.not_after,
        .is_ca = cert.is_ca,
        .has_path_len = cert.has_path_len,
        .path_len = cert.path_len,
        .has_key_usage = cert.has_key_usage,
        .ku_digital_signature = cert.ku_digital_signature,
        .ku_key_cert_sign = cert.ku_key_cert_sign,
        .has_eku = cert.has_eku,
        .eku_server_auth = cert.eku_server_auth,
        .eku_any = cert.eku_any,
    };
}

fn pqPkLen(pk: PkAlg) usize {
    if (pk == PkAlg.mldsa44) return mldsa.mldsa44.pk_bytes;
    if (pk == PkAlg.mldsa65) return mldsa.mldsa65.pk_bytes;
    if (pk == PkAlg.mldsa87) return mldsa.mldsa87.pk_bytes;
    if (pk == PkAlg.slhdsa_sha2_128s) return slhdsa.slh_sha2_128s.pk_bytes;
    if (pk == PkAlg.slhdsa_sha2_128f) return slhdsa.slh_sha2_128f.pk_bytes;
    if (pk == PkAlg.slhdsa_sha2_192s) return slhdsa.slh_sha2_192s.pk_bytes;
    if (pk == PkAlg.slhdsa_sha2_192f) return slhdsa.slh_sha2_192f.pk_bytes;
    if (pk == PkAlg.slhdsa_sha2_256s) return slhdsa.slh_sha2_256s.pk_bytes;
    if (pk == PkAlg.slhdsa_sha2_256f) return slhdsa.slh_sha2_256f.pk_bytes;
    if (pk == PkAlg.slhdsa_shake_128s) return slhdsa.slh_shake_128s.pk_bytes;
    if (pk == PkAlg.slhdsa_shake_128f) return slhdsa.slh_shake_128f.pk_bytes;
    if (pk == PkAlg.slhdsa_shake_192s) return slhdsa.slh_shake_192s.pk_bytes;
    if (pk == PkAlg.slhdsa_shake_192f) return slhdsa.slh_shake_192f.pk_bytes;
    if (pk == PkAlg.slhdsa_shake_256s) return slhdsa.slh_shake_256s.pk_bytes;
    if (pk == PkAlg.slhdsa_shake_256f) return slhdsa.slh_shake_256f.pk_bytes;
    return 0;
}

fn verifyPqSig(cert: *const PathNode, pk: PkAlg, key: []const u8) X509VerifyError!void {
    if (key.len != pqPkLen(pk)) return error.BadSignature;
    if (pk == PkAlg.mldsa44) {
        mldsa.mldsaVerify(mldsa.mldsa44, key, cert.tbs, cert.sig) catch return error.BadSignature;
        return;
    }
    if (pk == PkAlg.mldsa65) {
        mldsa.mldsaVerify(mldsa.mldsa65, key, cert.tbs, cert.sig) catch return error.BadSignature;
        return;
    }
    if (pk == PkAlg.mldsa87) {
        mldsa.mldsaVerify(mldsa.mldsa87, key, cert.tbs, cert.sig) catch return error.BadSignature;
        return;
    }
    if (pk == PkAlg.slhdsa_sha2_128s) {
        slhdsa.slhdsaVerify(slhdsa.slh_sha2_128s, key, cert.tbs, cert.sig) catch return error.BadSignature;
        return;
    }
    if (pk == PkAlg.slhdsa_sha2_128f) {
        slhdsa.slhdsaVerify(slhdsa.slh_sha2_128f, key, cert.tbs, cert.sig) catch return error.BadSignature;
        return;
    }
    if (pk == PkAlg.slhdsa_sha2_192s) {
        slhdsa.slhdsaVerify(slhdsa.slh_sha2_192s, key, cert.tbs, cert.sig) catch return error.BadSignature;
        return;
    }
    if (pk == PkAlg.slhdsa_sha2_192f) {
        slhdsa.slhdsaVerify(slhdsa.slh_sha2_192f, key, cert.tbs, cert.sig) catch return error.BadSignature;
        return;
    }
    if (pk == PkAlg.slhdsa_sha2_256s) {
        slhdsa.slhdsaVerify(slhdsa.slh_sha2_256s, key, cert.tbs, cert.sig) catch return error.BadSignature;
        return;
    }
    if (pk == PkAlg.slhdsa_sha2_256f) {
        slhdsa.slhdsaVerify(slhdsa.slh_sha2_256f, key, cert.tbs, cert.sig) catch return error.BadSignature;
        return;
    }
    if (pk == PkAlg.slhdsa_shake_128s) {
        slhdsa.slhdsaVerify(slhdsa.slh_shake_128s, key, cert.tbs, cert.sig) catch return error.BadSignature;
        return;
    }
    if (pk == PkAlg.slhdsa_shake_128f) {
        slhdsa.slhdsaVerify(slhdsa.slh_shake_128f, key, cert.tbs, cert.sig) catch return error.BadSignature;
        return;
    }
    if (pk == PkAlg.slhdsa_shake_192s) {
        slhdsa.slhdsaVerify(slhdsa.slh_shake_192s, key, cert.tbs, cert.sig) catch return error.BadSignature;
        return;
    }
    if (pk == PkAlg.slhdsa_shake_192f) {
        slhdsa.slhdsaVerify(slhdsa.slh_shake_192f, key, cert.tbs, cert.sig) catch return error.BadSignature;
        return;
    }
    if (pk == PkAlg.slhdsa_shake_256s) {
        slhdsa.slhdsaVerify(slhdsa.slh_shake_256s, key, cert.tbs, cert.sig) catch return error.BadSignature;
        return;
    }
    if (pk == PkAlg.slhdsa_shake_256f) {
        slhdsa.slhdsaVerify(slhdsa.slh_shake_256f, key, cert.tbs, cert.sig) catch return error.BadSignature;
        return;
    }
    return error.UnsupportedAlgorithm;
}

fn verifySignature(cert: *const PathNode, issuer_spki: []const u8) X509VerifyError!void {
    var alg: []const u8 = undefined;
    var curve: []const u8 = undefined;
    var key: []const u8 = undefined;
    try spkiParts(issuer_spki, &alg, &curve, &key);

    const want_pk = pqPkAlgForSig(cert.sig_alg);
    if (want_pk != PkAlg.unknown) {
        if (pkAlgFromOid(alg) != want_pk) return error.UnsupportedAlgorithm;
        if (curve.len != 0) return error.UnsupportedAlgorithm;
        try verifyPqSig(cert, want_pk, key);
        return;
    }

    if (cert.sig_alg == SigAlg.ecdsa_sha256) {
        if (!eqBytes(alg, OID_EC_PUBLIC_KEY[0..])) return error.UnsupportedAlgorithm;
        if (!eqBytes(curve, OID_PRIME256V1[0..])) return error.UnsupportedAlgorithm;
        if (key.len != 65 or key[0] != 0x04) return error.UnsupportedAlgorithm;
        var pub_key: [65]u8 = undefined;
        copyTo(pub_key[0..], key);
        var hash: [32]u8 = undefined;
        var h = crypto.sha256Init();
        crypto.sha256Update(&h, cert.tbs);
        crypto.sha256Final(&h, &hash);
        var r: [32]u8 = undefined;
        var s: [32]u8 = undefined;
        try ecdsaSigParts(cert.sig, r[0..], s[0..]);
        if (!ecc.p256EcdsaVerify(&pub_key, &hash, &r, &s)) return error.BadSignature;
        return;
    }
    if (cert.sig_alg == SigAlg.ecdsa_sha384) {
        if (!eqBytes(alg, OID_EC_PUBLIC_KEY[0..])) return error.UnsupportedAlgorithm;
        if (!eqBytes(curve, OID_SECP384R1[0..])) return error.UnsupportedAlgorithm;
        if (key.len != 97 or key[0] != 0x04) return error.UnsupportedAlgorithm;
        var pub_key: [97]u8 = undefined;
        copyTo(pub_key[0..], key);
        var hash: [48]u8 = undefined;
        var h = crypto.sha384Init();
        crypto.sha384Update(&h, cert.tbs);
        crypto.sha384Final(&h, &hash);
        var r: [48]u8 = undefined;
        var s: [48]u8 = undefined;
        try ecdsaSigParts(cert.sig, r[0..], s[0..]);
        if (!ecc.p384EcdsaVerify(&pub_key, &hash, &r, &s)) return error.BadSignature;
        return;
    }
    if (cert.sig_alg == SigAlg.ecdsa_sha512) {
        if (!eqBytes(alg, OID_EC_PUBLIC_KEY[0..])) return error.UnsupportedAlgorithm;
        var hash: [64]u8 = undefined;
        var h = crypto.sha512Init();
        crypto.sha512Update(&h, cert.tbs);
        crypto.sha512Final(&h, &hash);
        if (eqBytes(curve, OID_PRIME256V1[0..])) {
            if (key.len != 65 or key[0] != 0x04) return error.UnsupportedAlgorithm;
            var pub_key: [65]u8 = undefined;
            copyTo(pub_key[0..], key);
            var h32: [32]u8 = undefined;
            copyTo(h32[0..], hash[0..32]);
            var r: [32]u8 = undefined;
            var s: [32]u8 = undefined;
            try ecdsaSigParts(cert.sig, r[0..], s[0..]);
            if (!ecc.p256EcdsaVerify(&pub_key, &h32, &r, &s)) return error.BadSignature;
            return;
        }
        if (eqBytes(curve, OID_SECP384R1[0..])) {
            if (key.len != 97 or key[0] != 0x04) return error.UnsupportedAlgorithm;
            var pub_key: [97]u8 = undefined;
            copyTo(pub_key[0..], key);
            var h48: [48]u8 = undefined;
            copyTo(h48[0..], hash[0..48]);
            var r: [48]u8 = undefined;
            var s: [48]u8 = undefined;
            try ecdsaSigParts(cert.sig, r[0..], s[0..]);
            if (!ecc.p384EcdsaVerify(&pub_key, &h48, &r, &s)) return error.BadSignature;
            return;
        }
        if (eqBytes(curve, OID_SECP521R1[0..])) {
            if (key.len != 133 or key[0] != 0x04) return error.UnsupportedAlgorithm;
            var pub_key: [133]u8 = undefined;
            copyTo(pub_key[0..], key);
            var r: [66]u8 = undefined;
            var s: [66]u8 = undefined;
            try ecdsaSigParts(cert.sig, r[0..], s[0..]);
            if (!ecc.p521EcdsaVerify(&pub_key, &hash, &r, &s)) return error.BadSignature;
            return;
        }
        return error.UnsupportedAlgorithm;
    }
    if (cert.sig_alg == SigAlg.rsa_pkcs1_sha256 or
        cert.sig_alg == SigAlg.rsa_pkcs1_sha384 or
        cert.sig_alg == SigAlg.rsa_pkcs1_sha512)
    {
        if (!eqBytes(alg, OID_RSA_ENCRYPTION[0..])) return error.UnsupportedAlgorithm;
        var n: []const u8 = undefined;
        var e: u32 = 0;
        try rsaKeyParams(key, &n, &e);
        if (effectiveBitLen(n) < 2048) return error.UnsupportedAlgorithm;
        if (cert.sig_alg == SigAlg.rsa_pkcs1_sha256) {
            var hash: [32]u8 = undefined;
            var h = crypto.sha256Init();
            crypto.sha256Update(&h, cert.tbs);
            crypto.sha256Final(&h, &hash);
            rsa.rsaVerifyPkcs1v15(n, e, rsa.HashAlg.sha256, hash[0..], cert.sig) catch return error.BadSignature;
        } else if (cert.sig_alg == SigAlg.rsa_pkcs1_sha384) {
            var hash: [48]u8 = undefined;
            var h = crypto.sha384Init();
            crypto.sha384Update(&h, cert.tbs);
            crypto.sha384Final(&h, &hash);
            rsa.rsaVerifyPkcs1v15(n, e, rsa.HashAlg.sha384, hash[0..], cert.sig) catch return error.BadSignature;
        } else {
            var hash: [64]u8 = undefined;
            var h = crypto.sha512Init();
            crypto.sha512Update(&h, cert.tbs);
            crypto.sha512Final(&h, &hash);
            rsa.rsaVerifyPkcs1v15(n, e, rsa.HashAlg.sha512, hash[0..], cert.sig) catch return error.BadSignature;
        }
        return;
    }
    if (cert.sig_alg == SigAlg.rsa_pss) {
        if (!eqBytes(alg, OID_RSA_ENCRYPTION[0..]) and
            !eqBytes(alg, OID_RSA_PSS[0..])) return error.UnsupportedAlgorithm;
        const p = PssParams{
            .hash = cert.pss_hash,
            .mgf_hash = cert.pss_mgf_hash,
            .salt_len = cert.pss_salt_len,
            .trailer_field = cert.pss_trailer_field,
        };
        if (p.hash == PssHash.unsupported) return error.UnsupportedAlgorithm;
        if (p.mgf_hash != p.hash) return error.UnsupportedAlgorithm;
        if (p.trailer_field != 1) return error.UnsupportedAlgorithm;
        var hlen: usize = 32;
        if (p.hash == PssHash.sha384) hlen = 48;
        if (p.hash == PssHash.sha512) hlen = 64;
        // RFC 4055 baseline: the salt length matches the message digest.
        if (p.salt_len != @intCast(u32, hlen)) return error.UnsupportedAlgorithm;
        var n: []const u8 = undefined;
        var e: u32 = 0;
        try rsaKeyParams(key, &n, &e);
        if (effectiveBitLen(n) < 2048) return error.UnsupportedAlgorithm;
        if (p.hash == PssHash.sha256) {
            var hash: [32]u8 = undefined;
            var h = crypto.sha256Init();
            crypto.sha256Update(&h, cert.tbs);
            crypto.sha256Final(&h, &hash);
            rsa.rsaVerifyPss(n, e, rsa.HashAlg.sha256, hash[0..], p.salt_len, cert.sig) catch return error.BadSignature;
        } else if (p.hash == PssHash.sha384) {
            var hash: [48]u8 = undefined;
            var h = crypto.sha384Init();
            crypto.sha384Update(&h, cert.tbs);
            crypto.sha384Final(&h, &hash);
            rsa.rsaVerifyPss(n, e, rsa.HashAlg.sha384, hash[0..], p.salt_len, cert.sig) catch return error.BadSignature;
        } else {
            var hash: [64]u8 = undefined;
            var h = crypto.sha512Init();
            crypto.sha512Update(&h, cert.tbs);
            crypto.sha512Final(&h, &hash);
            rsa.rsaVerifyPss(n, e, rsa.HashAlg.sha512, hash[0..], p.salt_len, cert.sig) catch return error.BadSignature;
        }
        return;
    }
    // SHA-1 OIDs parse as unknown, and every other sig alg is outside the
    // validation policy.
    return error.UnsupportedAlgorithm;
}

fn asciiLower(c: u8) u8 {
    if (c >= 'A' and c <= 'Z') return c + 32;
    return c;
}

fn eqCharsCi(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (asciiLower(a[i]) != asciiLower(b[i])) return false;
    }
    return true;
}

fn endsWithCi(host: []const u8, suffix: []const u8) bool {
    if (host.len < suffix.len) return false;
    return eqCharsCi(host[host.len - suffix.len ..], suffix);
}

fn hostnameMatches(pattern: []const u8, host: []const u8) bool {
    if (pattern.len == 0 or host.len == 0) return false;

    if (pattern.len >= 2 and pattern[0] == '*' and pattern[1] == '.') {
        const suffix = pattern[2..];
        if (suffix.len == 0) return false;
        var i: usize = 0;
        while (i < suffix.len) : (i += 1) {
            if (suffix[i] == '*') return false;
        }
        if (!endsWithCi(host, suffix)) return false;
        const prefix_len = host.len - suffix.len;
        if (prefix_len == 0) return false;
        if (host[prefix_len - 1] != '.') return false;
        const label = host[0 .. prefix_len - 1];
        if (label.len == 0) return false;
        i = 0;
        while (i < label.len) : (i += 1) {
            if (label[i] == '.') return false;
        }
        return true;
    }

    var i: usize = 0;
    while (i < pattern.len) : (i += 1) {
        if (pattern[i] == '*') return false;
    }
    return eqCharsCi(pattern, host);
}

fn parseIpv4(host: []const u8, out: *[4]u8) bool {
    if (host.len == 0) return false;
    var part: usize = 0;
    var val: u32 = 0;
    var digits: usize = 0;
    var i: usize = 0;
    while (i <= host.len) : (i += 1) {
        if (i == host.len or host[i] == '.') {
            if (digits == 0 or part >= 4) return false;
            out[part] = @intCast(u8, val);
            part += 1;
            val = 0;
            digits = 0;
            if (i == host.len) break;
            continue;
        }
        const c = host[i];
        if (c < '0' or c > '9') return false;
        digits += 1;
        if (digits > 3) return false;
        val = val * 10 + @intCast(u32, c - '0');
        if (val > 255) return false;
    }
    if (part != 4) return false;
    return true;
}

fn hexVal(c: u8) i32 {
    if (c >= '0' and c <= '9') return @intCast(i32, c - '0');
    if (c >= 'a' and c <= 'f') return @intCast(i32, c - 'a' + 10);
    if (c >= 'A' and c <= 'F') return @intCast(i32, c - 'A' + 10);
    return -1;
}

fn parseIpv6(host: []const u8, out: *[16]u8) bool {
    if (host.len < 2) return false;
    var saw_colon = false;
    var i: usize = 0;
    while (i < host.len) : (i += 1) {
        if (host[i] == ':') saw_colon = true;
    }
    if (!saw_colon) return false;

    var words: [8]u16 = undefined;
    var count: usize = 0;
    var compress_at: usize = 8;
    var pos: usize = 0;
    if (host[0] == ':') {
        if (host.len < 2 or host[1] != ':') return false;
        compress_at = 0;
        pos = 2;
        if (pos == host.len) {
            // "::"
            var z: usize = 0;
            while (z < 16) : (z += 1) out[z] = 0;
            return true;
        }
    }
    while (pos < host.len) {
        if (count >= 8) return false;
        if (host[pos] == ':') return false;
        var val: u32 = 0;
        var digits: usize = 0;
        while (pos < host.len and host[pos] != ':') {
            const hv = hexVal(host[pos]);
            if (hv < 0) return false;
            val = (val << 4) | @intCast(u32, hv);
            digits += 1;
            if (digits > 4) return false;
            pos += 1;
        }
        if (digits == 0) return false;
        words[count] = @intCast(u16, val);
        count += 1;
        if (pos == host.len) break;
        // consume ':'
        pos += 1;
        if (pos < host.len and host[pos] == ':') {
            if (compress_at != 8) return false;
            compress_at = count;
            pos += 1;
            if (pos == host.len) break;
        } else if (pos == host.len) {
            return false;
        }
    }
    if (compress_at == 8) {
        if (count != 8) return false;
    } else {
        if (count > 7) return false;
    }

    var full: [8]u16 = undefined;
    var j: usize = 0;
    while (j < 8) : (j += 1) full[j] = 0;
    j = 0;
    while (j < compress_at) : (j += 1) full[j] = words[j];
    const tail_count = count - compress_at;
    const tail_start = 8 - tail_count;
    j = 0;
    while (j < tail_count) : (j += 1) full[tail_start + j] = words[compress_at + j];
    j = 0;
    while (j < 8) : (j += 1) {
        out[j * 2] = @intCast(u8, full[j] >> 8);
        out[j * 2 + 1] = @intCast(u8, full[j] & 0xFF);
    }
    return true;
}

pub fn isIpLiteral(host: []const u8) bool {
    var v4: [4]u8 = undefined;
    if (parseIpv4(host, &v4)) return true;
    var v6: [16]u8 = undefined;
    return parseIpv6(host, &v6);
}

fn matchHostname(cert: *const Cert, hostname: []const u8) X509VerifyError!void {
    var v4: [4]u8 = undefined;
    if (parseIpv4(hostname, &v4)) {
        var i: usize = 0;
        while (i < cert.san_ip.len) : (i += 1) {
            if (eqBytes(cert.san_ip[i], v4[0..])) return;
        }
        if (cert.has_san) return error.HostnameMismatch;
        if (cert.subject_cn.len > 0 and eqCharsCi(cert.subject_cn, hostname)) return;
        return error.HostnameMismatch;
    }
    var v6: [16]u8 = undefined;
    if (parseIpv6(hostname, &v6)) {
        var i: usize = 0;
        while (i < cert.san_ip.len) : (i += 1) {
            if (eqBytes(cert.san_ip[i], v6[0..])) return;
        }
        if (cert.has_san) return error.HostnameMismatch;
        if (cert.subject_cn.len > 0 and eqCharsCi(cert.subject_cn, hostname)) return;
        return error.HostnameMismatch;
    }
    var i: usize = 0;
    while (i < cert.san_dns.len) : (i += 1) {
        if (hostnameMatches(cert.san_dns[i], hostname)) return;
    }
    if (cert.has_san) return error.HostnameMismatch;
    if (cert.subject_cn.len > 0 and hostnameMatches(cert.subject_cn, hostname)) return;
    return error.HostnameMismatch;
}

const PathFailure = enum {
    none,
    unknown_issuer,
    bad_signature,
    unsupported_algorithm,
    chain_too_long,
};

fn pathContains(path: *const [MAX_CHAIN]PathNode, depth: usize, tbs: []const u8) bool {
    var i: usize = 0;
    while (i < depth) : (i += 1) {
        if (eqBytes(path[i].tbs, tbs)) return true;
    }
    return false;
}

fn usedContains(used: *const [MAX_CHAIN]usize, used_len: usize, idx: usize) bool {
    var i: usize = 0;
    while (i < used_len) : (i += 1) {
        if (used[i] == idx) return true;
    }
    return false;
}

fn verifyPathSignatures(path: *const [MAX_CHAIN]PathNode, depth: usize,
    anchor_spki: []const u8, failure: *PathFailure) X509VerifyError!bool
{
    var i: usize = 0;
    while (i < depth) : (i += 1) {
        var issuer_spki: []const u8 = undefined;
        if (i + 1 < depth) {
            issuer_spki = path[i + 1].spki;
        } else {
            issuer_spki = anchor_spki;
        }
        verifySignature(&path[i], issuer_spki) catch |e| {
            if (e == error.UnsupportedAlgorithm) {
                failure.* = .unsupported_algorithm;
            } else {
                failure.* = .bad_signature;
            }
            return false;
        };
    }
    return true;
}

fn checkPathPolicy(path: *const [MAX_CHAIN]PathNode, depth: usize,
    policy: X509Policy) X509VerifyError!void
{
    const leaf = &path[0];
    if (policy.enforce_key_usage and leaf.has_key_usage and !leaf.ku_digital_signature) {
        return error.BadSignature;
    }
    if (policy.enforce_eku and leaf.has_eku and
        !leaf.eku_server_auth and !leaf.eku_any)
    {
        return error.BadSignature;
    }
    var i: usize = 1;
    while (i < depth) : (i += 1) {
        const node = &path[i];
        if (policy.require_ca and !node.is_ca) return error.BadSignature;
        if (policy.enforce_path_len and node.has_path_len) {
            const below: u32 = @intCast(u32, i - 1);
            if (node.path_len < below) return error.BadSignature;
        }
        if (policy.enforce_key_usage and node.has_key_usage and !node.ku_key_cert_sign) {
            return error.BadSignature;
        }
    }
}

fn findPath(path: *[MAX_CHAIN]PathNode, used: *[MAX_CHAIN]usize, used_len: usize,
    depth: usize, intermediates: []const []const u8, store: *TrustStore,
    policy: X509Policy, failure: *PathFailure, anchor_index: *usize,
    found_depth: *usize) X509VerifyError!bool
{
    const cur_issuer = path[depth - 1].issuer;
    var saw_candidate: bool = false;
    var saw_bad_sig: bool = false;
    var saw_unsupported: bool = false;
    var saw_chain_too_long: bool = false;

    var ai: usize = 0;
    while (ai < store.anchors.len) : (ai += 1) {
        if (!eqBytes(store.anchors[ai].subject, cur_issuer)) continue;
        saw_candidate = true;
        var vf: PathFailure = .none;
        const ok = try verifyPathSignatures(path, depth, store.anchors[ai].spki, &vf);
        if (ok) {
            var policy_ok = true;
            checkPathPolicy(path, depth, policy) catch |pe| {
                policy_ok = false;
                if (pe == error.BadSignature) {
                    saw_bad_sig = true;
                } else {
                    return pe;
                }
            };
            if (policy_ok) {
                anchor_index.* = ai;
                found_depth.* = depth;
                return true;
            }
        } else if (vf == .unsupported_algorithm) {
            saw_unsupported = true;
        } else if (vf == .bad_signature) {
            saw_bad_sig = true;
        }
    }

    var j: usize = 0;
    while (j < intermediates.len) : (j += 1) {
        var ic: Cert = undefined;
        x509Parse(intermediates[j], &ic) catch return error.Corrupt;
        if (!eqBytes(ic.subject, cur_issuer)) continue;
        if (usedContains(used, used_len, j)) continue;
        if (pathContains(path, depth, ic.tbs)) continue;
        saw_candidate = true;
        if (depth >= MAX_CHAIN) {
            saw_chain_too_long = true;
            continue;
        }
        pathCopy(&path[depth], &ic);
        used[used_len] = j;
        var child_failure: PathFailure = .none;
        const child_ok = try findPath(path, used, used_len + 1, depth + 1,
            intermediates, store, policy, &child_failure, anchor_index, found_depth);
        if (child_ok) return true;
        if (child_failure == .unsupported_algorithm) {
            saw_unsupported = true;
        } else if (child_failure == .bad_signature) {
            saw_bad_sig = true;
        } else if (child_failure == .chain_too_long) {
            saw_chain_too_long = true;
        }
    }

    if (saw_bad_sig) {
        failure.* = .bad_signature;
    } else if (saw_unsupported) {
        failure.* = .unsupported_algorithm;
    } else if (saw_chain_too_long) {
        failure.* = .chain_too_long;
    } else if (saw_candidate) {
        failure.* = .unknown_issuer;
    } else {
        failure.* = .unknown_issuer;
    }
    return false;
}

pub fn x509VerifyChain(arena: *arena_mod.Arena, leaf_der: []const u8,
    intermediates: []const []const u8, store: *TrustStore,
    hostname: []const u8, now_unix: i64) X509VerifyError!void
{
    return x509VerifyChainPolicy(arena, leaf_der, intermediates, store,
        hostname, now_unix, strict_policy);
}

pub fn x509VerifyChainPolicy(arena: *arena_mod.Arena, leaf_der: []const u8,
    intermediates: []const []const u8, store: *TrustStore,
    hostname: []const u8, now_unix: i64,
    policy: X509Policy) X509VerifyError!void
{
    _ = arena;
    var leaf: Cert = undefined;
    x509Parse(leaf_der, &leaf) catch return error.Corrupt;

    if (leaf.pk_alg == PkAlg.rsa) {
        var alg: []const u8 = undefined;
        var curve: []const u8 = undefined;
        var key: []const u8 = undefined;
        try spkiParts(leaf.spki, &alg, &curve, &key);
        if (!eqBytes(alg, OID_RSA_ENCRYPTION[0..]) and
            !eqBytes(alg, OID_RSA_PSS[0..])) return error.UnsupportedAlgorithm;
        var n: []const u8 = undefined;
        var e: u32 = 0;
        try rsaKeyParams(key, &n, &e);
        if (effectiveBitLen(n) < 2048) return error.UnsupportedAlgorithm;
    }

    var path: [MAX_CHAIN]PathNode = undefined;
    pathCopy(&path[0], &leaf);
    var used: [MAX_CHAIN]usize = undefined;
    var failure: PathFailure = .none;
    var anchor_idx: usize = 0;
    var depth: usize = 1;
    const found = try findPath(&path, &used, 0, 1, intermediates, store,
        policy, &failure, &anchor_idx, &depth);
    if (!found) {
        if (failure == .bad_signature) return error.BadSignature;
        if (failure == .unsupported_algorithm) return error.UnsupportedAlgorithm;
        if (failure == .chain_too_long) return error.ChainTooLong;
        return error.UnknownIssuer;
    }

    var i: usize = 0;
    while (i < depth) : (i += 1) {
        try checkValidity(path[i].not_before, path[i].not_after, now_unix);
    }
    try checkValidity(store.anchors[anchor_idx].not_before, store.anchors[anchor_idx].not_after, now_unix);
    try matchHostname(&leaf, hostname);
}
