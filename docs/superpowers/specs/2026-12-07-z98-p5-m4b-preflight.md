# Z98 P5-M4B — PQ TLS Preflight and KAT Audit

- **Date:** 2026-12-09 (Task 0 of `docs/superpowers/plans/2026-12-07-z98-p5-m4b-pq-tls-plan.md`)
- **Worktree/branch:** `/workspace/znineeight/.worktrees/p5-m4b-pq-tls`, `p5/m4b-pq-tls`
- **Base commit:** `1271974e` (`docs(p5m4b): clarify pq_test registry rulings`)
- **Baseline seed:** v168 (`release/seed/zig1-seed.tgz`), fixed point `1a42993a219f5f402bd906503ba814d5`
- **Work compiler:** `/tmp/p5m4b_work/zig1_5_clean`
- **Probes/logs:** `/tmp/p5m4b_preflight/` (not committed)
- **Mode:** docs/probe preflight only; no product code or seed artifact changed.

**Verdict: GO**, with two tracked preflight concerns that do not block
implementation:

1. The plan's tentative TLS `signature_algorithms` range for SLH-DSA
   (`0x0907..0x0912`, plan Task 11A) is stale. The current IANA registry
   assigns `0x0911..0x091C`; Tasks 10A/11A must use the pinned values in
   Step 4. **This is a plan-text correction, not a compiler blocker.**
2. `-fsafe` traps on unmasked left shifts and the emitter mis-handles direct
   indexing of `*const [N]u8` parameters. Both are known and already have
   in-tree idioms (masked rotates; slice-then-index). See Step 5.

No STOP condition was reached: the seed matches v168 exactly, every listed
fixture passes in `-ffast` and the server-backed TLS gates pass, and every
required PQ construct is expressible with the recorded idioms.

---

## Step 1 — Build the work compiler (v168 gate)

Command (exact):

```sh
rm -rf /tmp/p5m4b_work && bash scripts/seed/build_from_seed.sh release/seed/zig1-seed.tgz /tmp/p5m4b_work
```

Log: `/tmp/p5m4b_preflight/step1_build.log`. Exit 0.

| Field | Required | Observed |
|---|---|---|
| hop1 binary md5 | `1a42993a219f5f402bd906503ba814d5` | `1a42993a219f5f402bd906503ba814d5` |
| hop2 binary md5 | `1a42993a219f5f402bd906503ba814d5` | `1a42993a219f5f402bd906503ba814d5` |
| two-hop closure | hop1 == hop2 | `two-hop closure OK` |
| `lib/` files | 97 | 97 |
| `lib/std_*.zig` | 96 | 96 |
| `lib/std.zig` present | yes | yes |
| by-path modules | 79 | 79 |
| fixture dirs (expected pin, non-comment) | 409 | 409 |
| `lib/` byte-identity to `sf/src` | exact | exact (cmp over all `std*.zig`) |

Evidence: `/tmp/p5m4b_preflight/step1_counts.log` and
`/tmp/p5m4b_preflight/step1_bindings.log`. Binding gate output:

```
BINDING GATE OK (97 std files; 79 by-path = 67 public/core + 11 PAL + 1 data)
```

`scripts/stdlib/expected_dirs.txt` has 5 comment lines + 409 repo-relative
dirs (404 baseline + 5 M4A). Direct count of the pin:
`grep -vE '^[[:space:]]*(#|$)' | wc -l` = 409. **v168 confirmed; not a STOP.**

---

## Step 2 — Existing crypto/TLS/X.509 fixtures

Standard focused command:

```sh
ZIG=/tmp/p5m4b_work/zig1_5_clean
cp sf/src/std*.zig /tmp/p5m4b_work/lib/
bash scripts/stdlib/run_fixtures.sh "$ZIG" <14 dirs>
```

Log: `/tmp/p5m4b_preflight/step2_fixtures.log`
(`run_fixtures: 14 PASS / 0 FAIL over 14 dirs`).

| Area | Fixture dir | Golden (bytes/rc) | Result |
|---|---|---|---|
| TLS 1.2 | `stdlib_tls12_handshake_xmod` | `tls handshake ok` / 0 | PASS |
| TLS 1.3 | `stdlib_tls13_handshake_xmod` | `tls 1.3 handshake ok` / 0 | PASS |
| TLS auth | `stdlib_tls13_auth_xmod` | `tls 1.3 auth ok` / 0 | PASS |
| TLS fallback | `stdlib_tls13_fallback_xmod` | `tls 1.3 fallback ok` / 0 | PASS |
| ALPN | `stdlib_tls_alpn_xmod` | usage / 2 (argless golden) | PASS |
| TLS IO | `stdlib_tls_io_xmod` | usage / 2 (argless golden) | PASS |
| HTTP/2 TLS | `stdlib_http2_tls_xmod` | usage / 2 (argless golden) | PASS |
| X.509 parse | `stdlib_x509_parse_xmod` | `x509 parse ok` / 0 | PASS |
| X.509 verify | `stdlib_x509_verify_xmod` | `x509 verify ok` / 0 | PASS |
| SHA-1 | `stdlib_crypto_sha1_xmod` | `crypto sha1 ok` / 0 | PASS |
| SHA-256 | `stdlib_crypto_sha256_xmod` | `crypto sha256 ok` / 0 | PASS |
| SHA-384/512 | `stdlib_hash_sha384_512_xmod` | `crypto sha384 sha512 ok` / 0 | PASS |
| ECC | `stdlib_ecc_verify_xmod` | `ecc verify ok` / 0 | PASS |
| RSA | `stdlib_rsa_verify_xmod` | `crypto rsa verify ok` / 0 | PASS |

ALPN, TLS IO, and HTTP/2 TLS are server-dependent; the harness replays their
argless usage goldens. Their real server modes were also run (tools present:
OpenSSL 3.0.22, Node v20.20.2), all PASS:

- `scripts/stdlib/run_tls_alpn.sh` — 7 PASS / 0 FAIL
  (`1.2h2 -> h2`, `1.3h2 -> h2`, `1.3http11 -> http11`, `1.3none -> none`,
  `1.3chacha -> h2`, `1.3badalpn -> none`). Log:
  `/tmp/p5m4b_preflight/step2_alpn_server.log`.
- `scripts/stdlib/run_async_io.sh <zig> tlsio` — 7 PASS / 0 FAIL
  (fast + safe: `tlsio=ping / wb>=1 / sock_closed=1`; coalesce and
  close-pending paths). Log: `/tmp/p5m4b_preflight/step2_tlsio_server.log`.
- `scripts/stdlib/run_http2.sh` — 6 PASS / 0 FAIL
  (TLS, H2C, FLOW, GOAWAY, RST, FALLBACK). Log:
  `/tmp/p5m4b_preflight/step2_http2_server.log`.

Baseline wire facts already pinned by the canned-transcript fixtures (must stay
byte-identical while `offer_aes256=false` / `offer_pq=false`): exact
ClientHello/Finished bytes, early/handshake/master and per-direction traffic
secrets, two-send action sequence, TLS 1.3 CertificateVerify, and the TLS 1.2
ServerKeyExchange signature paths. Summary log:
`/tmp/p5m4b_preflight/step2_baselines.log`.

---

## Step 3 — Current TLS surface inventory

Read from `sf/src/std_tls.zig` and `sf/src/std_x509.zig` at base `1271974e`.

### 3.1 `TlsConfig` (8 fields, no defaults)

`sf/src/std_tls.zig:513`:

```zig
pub const TlsConfig = struct {
    hostname: []const u8,
    store: *x509.TrustStore,
    rng: *rand.Xoshiro256,
    now_unix: i64,
    min_version: u16,
    max_version: u16,
    alpn_h2: bool,
    prefer_chacha20: bool,
};
```

All fields are required; there are no field defaults. M4B adds
`offer_aes256: bool = false` (Task 9B) and `offer_pq: bool = false`
(Task 11A); every initializer below must be updated in the same commit as the
field addition.

### 3.2 Every `TlsConfig` call site (source vs plan)

Source has exactly **10** initializers, matching plan lines 287, 294, 343-344.
No other `.zig` file constructs a `TlsConfig`.

| # | Source path:line | Fields used | Plan list |
|---|---|---|---|
| 1 | `examples/z98/z98wall/fetch.zig:1578` | all 8; min 1.2 / max 1.3; `alpn_h2=false`; `prefer_chacha20=false` | yes |
| 2 | `examples/z98/z9git/httpgit.zig:479` | all 8; min 1.2 / max 1.3; false/false | yes |
| 3 | `examples/z98/demo/tls_demo/main.zig:406` | all 8; min 1.2 / max 1.3; false/false | yes |
| 4 | `repro/mi_matrix/stdlib_tls12_handshake_xmod/main.zig:168` | all 8; 1.2/1.2; false/false | yes |
| 5 | `repro/mi_matrix/stdlib_tls13_handshake_xmod/main.zig:85` | all 8; 1.3/1.3; false/false | yes |
| 6 | `repro/mi_matrix/stdlib_tls13_auth_xmod/main.zig:80` | all 8; 1.3/1.3; false/false | yes |
| 7 | `repro/mi_matrix/stdlib_tls13_fallback_xmod/main.zig:107` | all 8; 1.2/1.3; false/false | yes |
| 8 | `repro/mi_matrix/stdlib_tls_alpn_xmod/main.zig:233` | all 8; caller `min/max`, `alpn_h2`, `prefer_chacha20` | yes |
| 9 | `repro/mi_matrix/stdlib_tls_io_xmod/main.zig:365` | all 8; 1.3/1.3; false/false | yes |
| 10 | `repro/mi_matrix/stdlib_http2_tls_xmod/main.zig:472` | all 8; 1.3/1.3; `alpn_h2=true`; `prefer_chacha20=true` | yes |

Initializer dump: `/tmp/p5m4b_preflight/step3_tlsconfig_initializers.log`.

### 3.3 `TlsSession` and transcript/key-schedule state

`sf/src/std_tls.zig:554`. Relevant fields (current sizes):

- `cfg: TlsConfig`
- `hs_buf: [TLS_HANDSHAKE_MAX]u8`, `hs_len: usize`
- `transcript: crypto.Sha256` (single 32-byte hash — Task 9B replaces it with
  dual/buffer-until-suite state)
- `version: u16`, `suite: CipherSuite`, `alpn: AlpnProtocol`
- `peer_group: u16`, `peer_pub: [65]u8`, `peer_pub_len: usize`,
  `peer_key: PeerKey`
- `client_priv/client_pub: [32]u8`
- `early_secret`, `handshake_secret`, `master_secret`, `client_hs_secret`,
  `server_hs_secret`, `client_app_secret`, `server_app_secret: [32]u8`
  (Task 9B resizes to `[48]u8`)
- `pre_master: [32]u8`, `master: [48]u8`
- `client_key/server_key: [32]u8`, `client_iv/server_iv: [12]u8`
- `write_seq/read_seq: u64`, `write_cipher/read_cipher/closed: bool`
- `pending: [8192]u8`, `pending_len: usize`
- `app: [2*TLS_MAX_RECORD]u8`, `app_start/app_end: usize`

### 3.4 Group/suite/signature constants are raw `u16`

There is no `SignatureScheme` type. Wire constants are module-level `u16`
(`sf/src/std_tls.zig:446-465`):

| Constant | Value | Meaning |
|---|---|---|
| `group_secp256r1` | `0x0017` | P-256 ECDHE |
| `group_x25519` | `0x001D` | X25519 ECDHE |
| `sig_ecdsa_sha256` | `0x0403` | ECDSA P-256 |
| `sig_ecdsa_sha384` | `0x0503` | ECDSA P-384 |
| `sig_rsa_pkcs1_sha256` | `0x0401` | RSA PKCS#1 v1.5 |
| `sig_rsa_pss_rsae_sha256` | `0x0804` | RSA-PSS SHA-256 |
| `sig_rsa_pss_rsae_sha384` | `0x0805` | RSA-PSS SHA-384 |
| `suite_ecdsa_aes_128_gcm_sha256` | `0xC02B` | TLS 1.2 |
| `suite_rsa_aes_128_gcm_sha256` | `0xC02F` | TLS 1.2 |
| `suite_ecdsa_chacha20_poly1305_sha256` | `0xCCA9` | TLS 1.2 |
| `suite_rsa_chacha20_poly1305_sha256` | `0xCCA8` | TLS 1.2 |
| `suite_tls13_aes_128_gcm_sha256` | `0x1301` | TLS 1.3 |
| `suite_tls13_chacha20_poly1305_sha256` | `0x1303` | TLS 1.3 |

`CipherSuite` (`:63`) is a 6-value enum; `suiteFromId` (`:720`) maps raw `u16`
to it. `suiteIsAesGcm` `:115`, `suiteIsTls13` `:122`, `suiteKeyLen` `:128`,
`suiteFixedIvLen` `:133` must all learn `0x1302` in Task 9B.

### 3.5 `PeerKey` kinds

`sf/src/std_tls.zig:545`:

```zig
const PeerKey = struct {
    kind: u8, // 1 = ECDSA P-256, 2 = RSA, 3 = ECDSA P-384
    ec_pub: [65]u8,
    p384_pub: [97]u8,
    rsa_n: [512]u8,
    rsa_n_len: usize,
    rsa_e: u32,
};
```

`parsePeerKey` (`:814`) only accepts SPKI algorithms `id-ecPublicKey` + P-256 /
P-384, and `rsaEncryption` with an RSA modulus/exponent. Task 11A adds PQ SPKI
kinds and fixed max-size fields (ML-KEM dk 3168, ML-DSA pk 2592, SLH-DSA pk 64).

### 3.6 `TLS_HANDSHAKE_MAX`

`sf/src/std_tls.zig:428`: `pub const TLS_HANDSHAKE_MAX: usize = 65536;` — one
reassembled handshake message, used to size `TlsSession.hs_buf`. Task 11B keeps
this value and makes a >64 KiB SLH-DSA chain an explicit
`RecordTooLarge`/`Unsupported`.

### 3.7 `parseAlgId` parameter handling

`sf/src/std_x509.zig:118` parses an `AlgorithmIdentifier` SEQUENCE, returns
**only** the OID TLV, and consumes (well-formedness-checks) every trailing
parameter TLV without interpreting it:

```zig
fn parseAlgId(r: *asn1.Asn1Reader) X509Error!asn1.Tlv {
    const seq = try expectUniversal(r, 16, true);
    var sr = asn1.asn1Init(seq.data);
    const oid = try expectUniversal(&sr, 6, false);
    while (!atEnd(&sr)) { _ = asn1.asn1ReadTlv(&sr) catch return error.Corrupt; }
    return oid;
}
```

Consequences for M4B:

- PQ OIDs (Step 4) carry **no parameters**; absent parameters are fine, but
  Task 10A must make sure a present unexpected parameter is rejected or ignored
  deliberately, not accidentally.
- RSA-PSS parameters are currently **discarded**. Task 10B cannot reuse
  `parseAlgId` as-is; it must parse and retain `hashAlgorithm`,
  `maskGenAlgorithm`, `saltLength`, `trailerField`, and enforce MGF hash ==
  message hash plus inner/outer equality.

### 3.8 Certificate verification policy (current)

`sf/src/std_x509.zig`:

- `SigAlg` (`:34`): `ecdsa_sha256`, `ecdsa_sha384`, `rsa_pkcs1_sha256/384/512`,
  `rsa_pss`, `unknown`. `PkAlg` (`:44`): `ec_p256`, `ec_p384`, `rsa`,
  `unknown`.
- `sigAlgFromOid` (`:108`) maps only ECDSA SHA-256/384 and RSA PKCS#1
  SHA-256/384/512 and `id-RSASSA-PSS`; SHA-1 and unknown OIDs become
  `.unknown`.
- Chain depth `MAX_CHAIN = 8` (`:407`); validity is checked for every path node
  and the anchor (`checkValidity` `:484`, `x509VerifyChain` `:864`).
- `verifySignature` (`:616`): ECDSA P-256/SHA-256, ECDSA P-384/SHA-384, and RSA
  PKCS#1 v1.5 SHA-256/384/512. RSA modulus must be >= 2048 bits.
  **RSA-PSS is explicitly rejected** (`return error.UnsupportedAlgorithm`),
  and unknown/SHA-1 algorithms are rejected.
- Hostname/SAN match (`matchHostname` `:738`) supports DNS names and a single
  leading `*.` wildcard; case-insensitive.
- TLS uses this policy in `handleCertificate` (`std_tls.zig:1445`):
  `x509VerifyChain(..., store, hostname, now_unix)` then `parsePeerKey(leaf.spki)`.

No HRR, no session resumption/PSK, no client certificates, and no PQ
algorithms exist today. `hs_new_session_ticket` / `hs_key_update` are tolerated
as wire messages (`std_tls.zig:436,444,1722-1745`) but not driven. Task 11B
adds HRR.

---

## Step 4 — KAT, OID, and codepoint sources (pinned)

### 4.1 FIPS publications (algorithm definitions; KAT format source)

| Document | URL | SHA-256 |
|---|---|---|
| FIPS 203 (ML-KEM) | `https://nvlpubs.nist.gov/nistpubs/FIPS/NIST.FIPS.203.pdf` | `fe1f12f32a7e44ec9fdebbf400cda843a40b506dee676725234dc6f7923b6cac` |
| FIPS 204 (ML-DSA) | `https://nvlpubs.nist.gov/nistpubs/FIPS/NIST.FIPS.204.pdf` | `57239b9f84c03227eda3ca0991204dc7764c79af9ce2e6824eda774918d46b6b` |
| FIPS 205 (SLH-DSA) | `https://nvlpubs.nist.gov/nistpubs/FIPS/NIST.FIPS.205.pdf` | `8ef34228276f3386d23cb0da8c14592b8cfb0db3358016bba64df7a004f8d13d` |

License: NIST publications are U.S. Government works and are not subject to
copyright protection in the United States. SHA-256 log:
`/tmp/p5m4b_preflight/step4_fips_sha.log`.

### 4.2 NIST ACVP-Server (committed-vector source)

- Repository: `https://github.com/usnistgov/ACVP-Server`
- Latest published release: `RELEASE/v1.1.0.43`, 2026-08-12,
  commit `975de31eb83d87039ec88934fdc47d8c312b892d`.
- Current `master` / `v1.1.0.44`:
  `c719d09ba78c58c8a2083f0967c23fafb2e088bc`.
- No `LICENSE` file; the README §License states NIST-developed software is
  provided as a public service, may be used/copied/modified with the notice
  retained, is provided AS IS, and (for NIST employees) is not subject to
  copyright protection in the U.S.
- `README.md` SHA-256: `46e2f346d7ba4755427bd34dac35b091567ebc6778838ab839565d5724525e39`.

Vector plan: small ML-KEM ACVP keygen/encaps/decaps vectors (with `d,z,m`
injection) and ML-DSA / SLH-DSA ACVP verify vectors, all three ML-KEM sets and
all 3 ML-DSA + 12 SLH-DSA sets. They are committed in `std_pq_test` together
with their fixtures. Exact per-vector SHA-256 is recorded in the fixture
`NOTES.md` when the small subset is extracted (Tasks 3, 6, 8). The full ACVP
corpus is **not** committed.

### 4.3 RFC 10024 (hybrid groups)

- URL: `https://www.rfc-editor.org/rfc/rfc10024.txt`
- "Post-Quantum Traditional (PQ/T) Hybrid Key Agreement Mechanisms for TLS
  1.3", August 2026, ISSN 2070-1721, Standards Track.
- SHA-256: `5efcfacef53549ec4ff57450dfec28085b34cf3f34d829c541c0ddbe19230dfe`
- License: IETF Trust Revised BSD License (BCP 78 terms).
- **There are no published RFC 10024 transcript test vectors.** The document
  has no test-vector appendix; its only `Appendix` references are to RFC 9846.
  M4B therefore derives local, deterministic transcript/key-share vectors from
  a fixed local test server and labels them **derived, not RFC-published**.

Pinned RFC 10024 group values (verified against text):

| Group | Codepoint | Client share | Server share | Shared secret |
|---|---|---|---|---|
| `X25519MLKEM768` | `4588` (`0x11EC`) | `1216` = ML-KEM ek `1184` \|\| X25519 `32` | `1120` = ML-KEM ct `1088` \|\| X25519 `32` | `64` = ML-KEM ss `32` \|\| X25519 ss `32` |
| `SecP256r1MLKEM768` | `4587` (`0x11EB`) | `1249` = P-256 `65` \|\| ML-KEM ek `1184` | `1153` = P-256 `65` \|\| ML-KEM ct `1088` | `64` = P-256 ss `32` \|\| ML-KEM ss `32` |

This matches plan Task 4 (X25519MLKEM768 is ML-KEM-first; SecP256r1MLKEM768 is
ECDHE-first).

### 4.4 IANA TLS codepoints

Sources (retrieved 2026-12-09):

- `https://www.iana.org/assignments/tls-parameters/tls-parameters.xml`
  SHA-256 `aa977bbbf31983f5e91bf6f84d5d318d316382722ee362842cc6461b20969c3f`.
- `https://www.iana.org/assignments/tls-parameters/tls-parameters-8.csv`
  SHA-256 `d35959b23d588f8b4daa038788f168227cc1e909500a8a4d8412b0f6aeffbc17`.

Supported groups (from the CSV registry): `4587 = 0x11EB`
`SecP256r1MLKEM768`, `4588 = 0x11EC` `X25519MLKEM768` — both reference
RFC 10024.

TLS SignatureScheme values (from the IANA XML registry):

| Scheme | Codepoint |
|---|---|
| `mldsa44` | `0x0904` |
| `mldsa65` | `0x0905` |
| `mldsa87` | `0x0906` |
| `slhdsa_sha2_128s` | `0x0911` |
| `slhdsa_sha2_128f` | `0x0912` |
| `slhdsa_sha2_192s` | `0x0913` |
| `slhdsa_sha2_192f` | `0x0914` |
| `slhdsa_sha2_256s` | `0x0915` |
| `slhdsa_sha2_256f` | `0x0916` |
| `slhdsa_shake_128s` | `0x0917` |
| `slhdsa_shake_128f` | `0x0918` |
| `slhdsa_shake_192s` | `0x0919` |
| `slhdsa_shake_192f` | `0x091A` |
| `slhdsa_shake_256s` | `0x091B` |
| `slhdsa_shake_256f` | `0x091C` |

**Concern / required plan correction.** Plan Task 11A currently says
`SLH-DSA-SHA2/SHAKE sets (0x0907..0x0912)`. That range is stale: IANA marks
`0x0907-0x0910` unassigned and assigns the 12 SLH-DSA schemes `0x0911-0x091C`
(registry records dated 2025-11-13, `draft-reddy-tls-slhdsa-01`). Task 11A must
use the table above. ML-DSA `0x0904/0x0905/0x0906` is unchanged.

### 4.5 NIST CSOR OIDs (PQ X.509)

Source: `https://csrc.nist.gov/projects/computer-security-objects-register/algorithm-registration`
(retrieved 2026-12-09; page SHA-256
`c6a170d27d5e0a503a4a3a979f82f34fdfe201fc843b4bc9727fd5a2a7814646`).
CSOR arc: `nistAlgorithms = 2.16.840.1.101.3.4`; `sigAlgs = { nistAlgorithms 3 }`
(`2.16.840.1.101.3.4.3`). PQ algorithm identifiers carry **no parameters**.

| Algorithm | Dotted OID | DER content octets |
|---|---|---|
| ML-DSA-44 (`id-ml-dsa-44`) | `2.16.840.1.101.3.4.3.17` | `60 86 48 01 65 03 04 03 11` |
| ML-DSA-65 (`id-ml-dsa-65`) | `2.16.840.1.101.3.4.3.18` | `60 86 48 01 65 03 04 03 12` |
| ML-DSA-87 (`id-ml-dsa-87`) | `2.16.840.1.101.3.4.3.19` | `60 86 48 01 65 03 04 03 13` |
| SLH-DSA-SHA2-128s | `2.16.840.1.101.3.4.3.20` | `60 86 48 01 65 03 04 03 14` |
| SLH-DSA-SHA2-128f | `2.16.840.1.101.3.4.3.21` | `60 86 48 01 65 03 04 03 15` |
| SLH-DSA-SHA2-192s | `2.16.840.1.101.3.4.3.22` | `60 86 48 01 65 03 04 03 16` |
| SLH-DSA-SHA2-192f | `2.16.840.1.101.3.4.3.23` | `60 86 48 01 65 03 04 03 17` |
| SLH-DSA-SHA2-256s | `2.16.840.1.101.3.4.3.24` | `60 86 48 01 65 03 04 03 18` |
| SLH-DSA-SHA2-256f | `2.16.840.1.101.3.4.3.25` | `60 86 48 01 65 03 04 03 19` |
| SLH-DSA-SHAKE-128s | `2.16.840.1.101.3.4.3.26` | `60 86 48 01 65 03 04 03 1a` |
| SLH-DSA-SHAKE-128f | `2.16.840.1.101.3.4.3.27` | `60 86 48 01 65 03 04 03 1b` |
| SLH-DSA-SHAKE-192s | `2.16.840.1.101.3.4.3.28` | `60 86 48 01 65 03 04 03 1c` |
| SLH-DSA-SHAKE-192f | `2.16.840.1.101.3.4.3.29` | `60 86 48 01 65 03 04 03 1d` |
| SLH-DSA-SHAKE-256s | `2.16.840.1.101.3.4.3.30` | `60 86 48 01 65 03 04 03 1e` |
| SLH-DSA-SHAKE-256f | `2.16.840.1.101.3.4.3.31` | `60 86 48 01 65 03 04 03 1f` |

### 4.6 Size constants used by KAT/probe checks (from FIPS 203/204/205)

- ML-KEM: ek 800/1184/1568, dk 1632/2400/3168, ct 768/1088/1568, ss 32.
- ML-DSA: pk 1312/1952/2592, sig 2420/3309/4627.
- SLH-DSA: sig 7,856-49,856 (both SHA2 and SHAKE families, 128/192/256, s/f).

---

## Step 5 — Z98 expressiveness probes

All probes compile (emit + gcc + link) and run on Linux with the seed work
compiler in default `-fsafe` mode. Sources:
`/tmp/p5m4b_preflight/probes/`; runner `run_probe.sh`; log
`/tmp/p5m4b_preflight/step5_probes.log`.

| Probe | Construct | Observed |
|---|---|---|
| `keccak32` | 25 lanes as `[50]u32` (lo/hi), 200 B, masked 32-bit rotates | `keccak32 ok` |
| `mlkem_poly` | `[256]i16`, `[2][256]i16`, q=3329 modular add/mul | `mlkem_poly ok` |
| `mldsa_hint` | `[256]u8` hint + `[256]i32` z/out, q=8380417, 64-bit product | `mldsa_hint ok` |
| `slhdsa_big` | `[49856]u8`, `[7856]u8`, `[3][7856]u8`, `[64]u8` | `slhdsa_big ok` |
| `pq_oid` | 15 DER OID byte constants, length/prefix/tail checks | `pq_oid ok` |
| `transcript48` | enum-selected SHA-256/SHA-384 into `*[48]u8`, len 32/48 | `transcript48 ok` |

Result: **6 PASS / 0 FAIL over 6 probes**.

Two language/emitter facts the algorithm tasks must honour:

1. **`-fsafe` traps on unmasked left shifts.** `x << s` traps if any set bit
   is shifted out. Rotations must use the in-tree idiom from
   `sf/src/std_crypto.zig:27-36`: mask the half being shifted up
   (`keep = x & mask(32 - s); (keep << s) | (x >> (32 - s))`). Task 1's Keccak
   rotate must do the same. Initial `x << s` probe trapped (`RUN-RC133`) until
   rewritten with the masked idiom.
2. **Direct indexing of a `*const [N]u8` parameter is mis-emitted.** The C
   emitter declares such a parameter as `unsigned char*` but indexes it as
   `(*a)[i]`, producing invalid C. The existing workaround is to slice first
   (`const s = a[0..N]; s[i]`), exactly as `sf/src/std_ecc.zig` does with
   `scalar[0..32]`. Pointers to `[N]i16` / `[N]i32` index directly and are
   fine. Task 5/6 (hint arrays) and any `[N]u8` parameter must slice first.
   This is a codegen defect, but the required ML-DSA construct is expressible
   with the established idiom, so it is not a NO-GO.

---

## Step 6 — Constant-time audit checklist

Task 3 (ML-KEM decapsulation/FO) must attach evidence against Section A; Task 6
(ML-DSA verify) against Section B; Task 1 (Keccak/SHAKE) against Section C; and
Task 13 Step 8 must re-run all three against the frozen seed. Evidence format:
function list + grep lines + `-fsafe` fixture run + reviewer note per item.

### A. ML-KEM decapsulation / FO transform

- **A1 — no secret branch.** Every `if`/`while` condition in `mlkemDecaps` and
  the FO path depends only on public parameters/lengths (`params`, `ct.len`,
  loop counters), never on `dk`, `m`, `z`, or the shared secret. Grep the
  function bodies and cite each condition.
- **A2 — no secret index.** Every array subscript into secret data
  (`dk`, decoded polynomials, `m`, `J(z||ct)`, shared secret) is a loop counter,
  not a secret byte. Grep all `[...]` expressions.
- **A3 — constant-time compare.** Re-encryption equality uses a full-length XOR/
  OR accumulation with no early exit (`ctEq16`-style at
  `sf/src/std_cipher.zig:414`). **`std_mem.eqlU8`
  (`sf/src/std_mem.zig:29`) is early-exit and must not be used.**
- **A4 — implicit rejection.** Malformed/non-equal ciphertext selects the
  pseudorandom fallback key with a constant-time mask/select; there is no early
  `return` before the compare. Length mismatch is the only public early reject.
- **A5 — full work on bad input.** Decapsulation always performs the complete
  decrypt/compress/re-encrypt/compare; no abort between decode and compare.
- **A6 — decompress/compress/parse/rejection-sampling.** Fixed loop bounds; the
  rejection loop is driven by public PRF output; the final `parse` validates
  coefficients with a constant-time reject flag rather than a secret branch.
- **A7 — arithmetic.** NTT/inverse NTT and base multiplication have fixed loop
  bounds (no early exit), correct Montgomery/Barrett constants, and no
  division/`%` by a secret. No `-fsafe` overflow trap depends on a secret.
- **A8 — no secret logging/serialization.** No `std.io`, `@panic` payload, or
  debug print of `dk`/`m`/shared secret on any path.

### B. ML-DSA verification

- **B1 — public-only inputs.** Verify consumes only public `pk`/`sig`/`msg`;
  no secret-key path is added. Deterministic verify only (no rejection loop).
- **B2 — length before parse.** Parameter-set sizes (pk 1312/1952/2592, sig
  2420/3309/4627) are checked before any parsing/indexing.
- **B3 — hint validation.** Hint decode validates count, monotonic indices, and
  bounds before indexing z; malformed hints return an error without over-read.
- **B4 — fixed loops / no early exit on unattested data.** NTT, rounding, and
  matrix expansion use fixed bounds; failure decisions are deterministic.
- **B5 — arithmetic safety.** 64-bit products only at the mandated boundary
  (q=8380417), cast explicitly back to `i32`; `-fsafe` clean on good and bad
  vectors.
- **B6 — safe reject.** Wrong message/key/signature/length all reject via
  `error.BadSignature`/`error.Corrupt` with no panic and no partial accept.

### C. Keccak / SHAKE

- **C1 — fixed rounds.** Keccak-f[1600] always runs 24 rounds; no early exit on
  state/input.
- **C2 — 32-bit interleaved.** State is `[50]u32`; no 64-bit hot loop.
- **C3 — safe rotates.** All lane rotations use the masked-shift idiom
  (Step 5.1); `-fsafe` runs clean.
- **C4 — caller-driven XOF.** Output length controls only loop bounds; no
  data-dependent branch beyond requested length and domain separation.
- **C5 — padding/domain separation** are fixed by algorithm and output length,
  not by data bytes.
- **C6 — no secret logging.** SHAKE/Keccak never print state/input.

Global: any new constant-time compare helper lives in the module that needs it
(no compiler change); reuse the `ctEq16` pattern, not `std_mem.eqlU8`.

---

## Step 7 — GO/NO-GO

**GO.**

- v168 seed fixed point, counts 97/96/79, 409 pinned fixture dirs, and
  `lib/`-to-`sf/src` byte-identity all match. No fallback to v166/v167.
- All 14 listed crypto/TLS/X.509 fixtures pass; the server-backed ALPN,
  TLS-IO, and HTTP/2-TLS gates pass in real local server runs.
- The current TLS surface and all 10 `TlsConfig` call sites match the plan.
- Exact group codepoints (`0x11EC`/`0x11EB`), ML-DSA TLS codepoints
  (`0x0904/05/06`), and CSOR PQ OIDs are pinned; sizes and hybrid orders match
  RFC 10024.
- Every required construct is expressible (`-fsafe` probes 6/6), using the
  documented masked-rotate and slice-before-index idioms.
- No published RFC 10024 transcript vectors exist; local derived vectors are
  planned and labelled.

Two non-blocking follow-ups are recorded rather than guessed:

1. **Plan correction:** Task 11A's SLH-DSA codepoint range must change from
   `0x0907..0x0912` to the IANA `0x0911..0x091C` table in Step 4.4 before
   Task 11A is executed.
2. **Emitter idiom:** algorithm tasks must use masked shifts and must slice
   `*const [N]u8` parameters before indexing (Step 5). No compiler change is
   requested; both idioms already exist in-tree.

No required construct is inexpressible, so Step 7's STOP condition does not
apply.

---

## Step 8 — Commit

Docs only:

```sh
git add docs/superpowers/specs/2026-12-07-z98-p5-m4b-preflight.md
git commit -m "docs(p5m4b): preflight PQ TLS"
```
