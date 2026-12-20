# TLS Handshake Remediation Specification

**Source audit:** `tls_issue.md`, 2026-12-14, branch `p5/p0-safety`, HEAD `80c1d69e`, seed v178
**Blocker:** `std_tls` has no `CertificateRequest` (handshake type 13) handler
**Scope of this document:** what to change, where it lives, and the stdlib/app boundary

---

## 0. Verdict and framing

The audit's root-cause analysis is correct and complete. This is a **shared `std_tls` defect**, not an app, CA-store, DNS, PQ, or rendering defect. The evidence chain is conclusive:

- HTTPS servers that do not send `CertificateRequest` → **pass**
- Local TLS 1.3 server with `-Verify 0` (sends `CertificateRequest`) → **fail**, OpenSSL passes
- `openssl s_client -tls1_3 -msg` confirms Libera and `geminiprotocol.net` both send type 13 before `Certificate`

Two items in the audit need correction or re-prioritisation before work starts:

| Item | Audit says | Correction |
| :--- | :--- | :--- |
| Empty `Certificate` context | `certificate_request_context = empty` | **Only if the server's request context was empty.** RFC 8446 §4.4.2 requires the client to *echo* the server's context. Store and echo it. |
| Chain constraints | Phase 2 | **Move to P1-security.** `CA=false` accepted (`std_x509.zig:1288-1322`) means any leaf can sign another leaf. That is a security hole, not an interop nicety. |

**Out of scope:** `irc.quakenet.org:6697` Timeout is egress filtering on non-443 ports, not TLS. Do not chase it.

**Operator corrections (2026-12-14, supersede conflicting details below):**
- EMS means full RFC 7627 session-hash master-secret derivation, not merely advertising the extension.
- P-521 is not deferred: P2 Task 32Bb implements full P-521 (P-521 keygen/ECDH group, X.509 SPKI/signature, TLS ECDSA-SHA512); Task 32Ba carries the rest of the interop batch including P-384 keygen/ECDH and EMS.
- Existing TLS replay fixtures/captured flights/goldens may be re-recorded for protocol-correct wire changes; preserve KAT/secret invariants where algorithms are unchanged.
- Root-store refresh is verification-first: update anchors/fixtures only if the post-fix live chain proves the terminating root is missing; otherwise record evidence and leave pinned bundle/fixtures unchanged.
- X.509 strict policy semantics: trusted roots exempt from CA check; intermediates require `CA=true`; enforce `pathLenConstraint`; if KU is present intermediate needs `keyCertSign` and leaf needs `digitalSignature`; if EKU is present leaf needs `serverAuth` or anyExtendedKeyUsage; absent KU/EKU means unconstrained; `nameConstraints` is explicitly documented unenforced (`false` in policy). Update synthetic fixtures to valid extensions rather than disabling checks.

---

## 1. Ownership boundary

| Concern | Owner | File |
| :--- | :--- | :--- |
| `CertificateRequest` parse, state, transcript | **stdlib** | `std_tls.zig` |
| Empty client `Certificate` emit (1.3 + 1.2) | **stdlib** | `std_tls.zig` |
| Alert parse + diagnostic surface | **stdlib** | `std_tls.zig` |
| Plaintext alert acceptance before keys | **stdlib** | `std_tls.zig` |
| Record max 16640 + padding strip | **stdlib** | `std_tls.zig` |
| Signature schemes (SHA-512, PKCS1) | **stdlib** | `std_tls.zig` + `std_x509.zig` |
| Groups (P-384), ciphers (AES-256) | **stdlib** | `std_tls.zig` |
| SNI IP-literal omission | **stdlib** | `std_tls.zig` |
| EMS / SCSV (TLS 1.2) | **stdlib** | `std_tls.zig` |
| `KeyUpdate`, post-handshake policy | **stdlib** | `std_tls.zig` |
| Hostname CN fallback, IP SAN, SAN cap | **stdlib** | `std_x509.zig` |
| BasicConstraints / KeyUsage / EKU / pathLen | **stdlib** | `std_x509.zig` |
| Root anchors | **stdlib** | `std_rootca` data |
| TOFU mode + fingerprint accessor | **stdlib** | already present (`std_tls.zig:614-617, 2161`) |
| **`offer_aes256` policy** | **app** | `z98gem`, `z98irc` config |
| TOFU first-contact modal, pin store | **app** | `z98gem` |
| Gemini status 60 handling | **app** | `z98gem` |
| CAP LS / SASL / nick / channel | **app** | `z98irc` |
| `--trust=ca\|tofu`, alert display | **app** | `z98tls --probe` |
| Rendering validation | **app** | Wine/Xvfb live run |

**Rule:** the apps must not learn any TLS wire detail. They choose *policy* (trust mode, cipher offering) and render *diagnostics*. Everything structural is stdlib.

---

## 2. P0 — `CertificateRequest` handling

### 2.1 New handshake state

Add to the handshake state struct (keep it `u8`/`bool`/slice — no `i64`, so no align-8 perturbation):

```zig
// std_tls.zig — handshake state additions
client_auth_requested: bool,          // server sent CertificateRequest
cert_req_ctx: [256]u8,                // echoed verbatim in client Certificate
cert_req_ctx_len: u8,                 // 0..255 per RFC 8446
cr_seen_in_state: bool,               // reject duplicate CR
```

`certificate_request_context` is `opaque<0..2^8-1>`, so a fixed 256-byte buffer is exact, not a guess.

### 2.2 Parse and dispatch

**New handler** `hs_certificate_request` (the missing symbol at `std_tls.zig:476-487`).

**Dispatch:** add case 13 to `handleHandshakeMessage` (`std_tls.zig:2431-2544`).

**Critical:** the state machine must **not advance**. During `RecvCertificate`, accept either `CertificateRequest` or `Certificate`. On CR: record, hash, stay in `RecvCertificate`.

```
RecvCertificate:
    type 13 (CertificateRequest) -> record + transcript + STAY
    type 11 (Certificate)        -> handleCertificate + advance
    anything else                -> error.HandshakeFailed
```

### 2.3 Transcript — the part that will silently break the fix

The received `CertificateRequest` **must be hashed into the transcript at the position received**, between `EncryptedExtensions` and `Certificate`.

If you add the handler but skip the transcript update, the server's `Finished` verification will fail with `decrypt_error` and you will have traded one `HandshakeFailed` for another that looks identical. Hash it in receive order, exactly like every other handshake message.

### 2.4 Client flight — TLS 1.3

Modify `finishServerFlight13` (`std_tls.zig:1359-1377`):

```
if client_auth_requested:
    emit Certificate (echoing cert_req_ctx, empty certificate_list)
    transcript.update(certificate_message)
    // NO CertificateVerify — we have no client key
emit Finished
```

**Exact wire bytes, empty context:**

```
0B 00 00 04   handshake type 11, length 4
00            certificate_request_context length = 0
00 00 00      certificate_list length = 0
```

**With a 4-byte server context `abcd`:**

```
0B 00 00 08   length 8
04 61 62 63 64   context length 4 + "abcd"
00 00 00      certificate_list length = 0
```

This is why hardcoding empty is wrong. Libera and most servers send an empty context, but a server that sends a non-empty one will reject an empty echo.

### 2.5 Client flight — TLS 1.2

Modify `sendClientFlight` (`std_tls.zig:2357-2410`). Order is:

```
Certificate (empty)  ← BEFORE ClientKeyExchange
ClientKeyExchange
[CertificateVerify]  ← omitted, no client key
ChangeCipherSpec
Finished
```

**Exact wire bytes:**

```
0B 00 00 03   handshake type 11, length 3
00 00 00      certificate_list length = 0
```

TLS 1.2 `Certificate` has no context field. Do not emit the 1.3 shape.

Also: `handleCertificate`'s comment `no client auth in this profile` (`std_tls.zig:2121`) becomes stale — update it to "client auth requested; empty certificate sent; no client key available."

### 2.6 Rejection cases

| Case | Behaviour |
| :--- | :--- |
| CR after `Certificate` | `error.HandshakeFailed`, distinct reason code |
| Duplicate CR in same flight | `error.HandshakeFailed` |
| CR in `Established` (post-handshake auth) | **Reject clearly**, not generic failure. Post-handshake auth is not offered; see §5.2 |
| Server rejects empty cert (`certificate_required` alert) | Map to a named diagnostic, not bare `HandshakeFailed` |

---

## 3. P0 companion — alert diagnostics

Ship this **with** the CR fix, not after. Without it, the next failure is undiagnosable.

### 3.1 Diagnostic surface

Do **not** add fifteen named errors to `TlsError` — that pollutes every caller's `try` under name-subset checking. Add a side-channel instead:

```zig
pub const TlsAlert = struct {
    seen: bool,
    level: u8,        // 1 warning, 2 fatal
    code: u8,         // RFC 8446 §6 / RFC 5246 §7.2.2
    flight: u8,       // where it arrived
};

pub fn tlsLastAlert(s: *const Session) TlsAlert;
pub fn tlsAlertText(a: TlsAlert, out: []u8) usize;   // switch + module-level const table
```

`tlsAlertText` needs a module-level name table — a function-local `const` is not resolved in `switch` case items. No `@errorName` available, so the table is mandatory.

Codes worth naming: `unknown_ca(48)`, `certificate_expired(45)`, `handshake_failure(40)`, `protocol_version(70)`, `decrypt_error(51)`, `certificate_required(116)`, `access_denied(49)`, `bad_certificate(42)`, `unsupported_certificate(43)`.

### 3.2 Plaintext alerts before keys

`std_tls.zig:2563-2604` currently accepts only app-data/CCS before keys. A server that rejects your `ClientHello` sends a **plaintext alert** (content type 21), which currently becomes generic `HandshakeFailed`.

Accept content type 21 in the pre-key plaintext path, parse the two bytes, record into `TlsAlert`, then fail. This single change turns "TLS doesn't work against server X" into "server X said `protocol_version`."

---

## 4. P1 — interop batch (same seed rotation)

These are cheap and belong in the same `std_tls`/`std_x509` change set.

| Fix | Location | Change |
| :--- | :--- | :--- |
| **Record max** | `std_tls.zig:55-57` | `TLS_MAX_WIRE_RECORD` 16408 → **16640** (`2^14 + 256`, RFC 8446 §5.4) |
| **Padding strip** | record decrypt path | After AEAD open, scan trailing zeros backward to the real content-type byte. Without this, padded records decrypt to garbage even at the correct size. |
| **P-384 group** | `std_tls.zig:1578-1600`, `std_ecc.zig` | Offer P-384 with real P-384 client keygen/ECDH and key-share/HRR support; `std_x509` already parses/verifies P-384 keys/signatures. (Task 32Ba) |
| **P-521 / ECDSA-SHA512** | `std_ecc.zig`, `std_x509.zig`, `std_tls.zig` | Full P-521: keygen/ECDH group secp521r1, SPKI/X.509 verification, TLS `0x0603` ECDSA-SHA512 signature scheme and key-share/HRR; generalize fixed buffers. (Task 32Bb) |
| **AES-256-GCM** | `std_tls.zig` cipher list | Already gated on `offer_aes256`; **apps must set it true** (§6.1) |
| **SHA-512 sigs** | `std_tls.zig:1166-1230, 1624-1638, 2206-2246` | Add RSA-PSS SHA-512, RSA-PKCS1 SHA-384/512, and ECDSA-SHA512 (with full P-521 support). `std_x509` already parses SHA-512 signatures; extend it for P-521/ECDSA-SHA512. |
| **SNI for IP literals** | `std_tls.zig:1564-1574` | Omit SNI when hostname is an IP literal. Consider trailing-dot normalisation. |
| **SAN cap** | `std_x509.zig:34, 572` | `SAN_MAX` 32 → 128, and fail with a distinct `TooManySans`, not `Corrupt`. **Do not silently truncate** — the matching SAN could be past the cap. |
| **CN fallback** | `std_x509.zig:1132-1167` | When no SAN present, fall back to CN. Legacy CA certs need it. |
| **IP SAN** | `std_x509.zig` | Match `iPAddress` SAN when connecting by IP. |
| **EMS (RFC 7627)** | TLS 1.2 ClientHello/derivation | Full RFC 7627 support: offer `extended_master_secret` and implement session-hash master-secret derivation when the server echoes it; tests for negotiated EMS and fallback. Older strict servers require it. |
| **SCSV / renegotiation_info** | TLS 1.2 ClientHello | Offer secure-renegotiation signalling. |
| **HelloRequest** | TLS 1.2 Established | Reject cleanly. Currently unsupported → must not hang. |
| **Root store** | `std_rootca` | 118 anchors vs system 142. After the CR fix, dump Libera's chain and identify the terminating root. Verification-first: if the terminating root is already present, record evidence and leave pinned bundle/fixtures unchanged; only if missing, update `ca_store.bin`, regenerate `std_rootca_data.zig`, update `anchorCount`, and re-baseline rootca/truststore/pq fixture outputs. |

---

## 5. P1-security and P2 — correctness and robustness

### 5.1 Chain constraints — **promote from Phase 2 to P1-security**

`std_x509.zig:1288-1322` validates path signatures, validity, and hostname only. `CA=false` is accepted. That means a leaf certificate can act as an intermediate. This is not an interop gap; it is a broken trust model.

Minimum enforcement:

| Constraint | Rule |
| :--- | :--- |
| `BasicConstraints` | Intermediate must have `CA=true` |
| `pathLenConstraint` | Enforce depth limit |
| `KeyUsage` | Intermediate needs `keyCertSign`; leaf needs `digitalSignature` for ECDHE |
| `EKU` | Leaf must permit `serverAuth` (or be unconstrained) |
| `nameConstraints` | **Document as unenforced** if deferred — do not leave it silently absent |

Make the policy explicit in a config field so the boundary is declared, not discovered. Note: current `findPath` already skips non-CA intermediates in practice; keep that rejection and add explicit failure mapping/tests for `pathLenConstraint`, KeyUsage, EKU, and absent-extension semantics (trusted roots exempt; absent KU/EKU unconstrained; policy errors map to existing `X509VerifyError.BadSignature` unless operator approves a new error; `nameConstraints` stays explicit `false`).

### 5.2 Post-handshake `CertificateRequest`

Not offered, and the `Established` path currently rejects it as a generic handshake failure. Keep rejecting — but with a distinct reason so a server requesting post-handshake auth produces a legible diagnostic.

### 5.3 `KeyUpdate`

`std_tls.zig:2486-2489, 2510-2513` closes the connection on `KeyUpdate`. For long-lived IRC this is a real durability gap.

```
application_traffic_secret_N+1 =
    HKDF-Expand-Label(application_traffic_secret_N, "traffic upd", "", Hash.length)
```

On receiving `update_requested`, rekey read side, send own `KeyUpdate(update_not_requested)`, rekey write side. If you defer this, make the close policy explicit and document that long-lived connections will drop on rekey.

### 5.4 Deferred, documented

Resumption/PSK/0-RTT, ALPN for non-h2, OCSP/SCT, Ed25519/Ed448/RSA-PSS SPKI, DHE, CBC. All acceptable to omit. P-521 is **not** deferred (operator ruling 2026-12-14; Task 32Bb). **Skip server `CertificateEntry` extensions safely** — that one is not optional, it must not fail on unknown extensions.

---

## 6. App-side work

### 6.1 `z98gem` / `z98irc` — config policy

Both currently set **`offer_aes256 = false`**. A server mandating AES-256-GCM will fail even after the CR fix. Flip to `true`. This is a one-line app change and it belongs in the same commit as the stdlib batch so the live test is meaningful.

### 6.2 `z98tls --probe` — validation tool

The probe used CA trust against `geminiprotocol.net`, which is self-signed. **Even after the CR fix, a CA-mode probe will reject it.** Add:

```
z98tls --probe --trust=tofu <host:port>
z98tls --probe --trust=ca   <host:port>     # default
```

And print `tlsLastAlert` on failure. Without these two, Phase 0 cannot be validated on Gemini.

### 6.3 `z98gem` — after TLS succeeds

- TOFU first-contact modal must render and be acceptable; the body will not load until it is
- Pin store keyed on **(host, port)** — 1965, not host alone
- Fingerprint mismatch is a **hard block**, never a silent accept
- Gemini **status 60** (client cert required) is an application-level response, distinct from the TLS empty-`Certificate` path. Handle both.

### 6.4 `z98irc` — after TLS succeeds

TLS success is not connection success. Libera still needs:

- `CAP LS 302` accumulation before `CAP END`
- SASL PLAIN, or a free nick
- `--set-password` for registered nicks; a taken nick fails without it
- A default channel that exists — **`#z98` may not**. Pick a real one or require `--join`.

### 6.5 Rendering isolation

UI tiers currently use recorded events. A live Wine/Xvfb run is required to **separate TLS failure from DDraw/GDI rendering failure**. Do not conclude "the app works" from a successful handshake alone.

---

## 7. Testing gates

| Gate | Mechanism | Tier |
| :--- | :--- | :--- |
| CR replay, empty context | Recorded TLS 1.3 transcript fixture | CI |
| CR replay, **non-empty context** | Fixture asserting the echo | CI |
| Transcript includes CR | Assert hash state after CR | CI |
| Empty `Certificate` bytes | Byte golden: `0B 00 00 04 00 00 00 00` | CI |
| TLS 1.2 empty `Certificate` | Byte golden: `0B 00 00 03 00 00 00`, before CKE | CI |
| CR out of order / duplicate | Reject with distinct reason | CI |
| Post-handshake CR | Reject clearly, not generic | CI |
| Plaintext alert | Fixture → `TlsAlert` populated | CI |
| Padded record | 16640-byte record, padding stripped | CI |
| Split/coalesced records | Existing reassembly + new fixtures | CI |
| HRR cookie / P-256 / CCS | Explicit fixtures | CI |
| Chain: `CA=false` intermediate | **Must reject** | CI |
| SAN > 32 | Distinct error, no silent truncation | CI |
| `openssl s_server -Verify 0` | Local, optional client cert | Operator |
| `openssl s_server -Verify 1` | Local, required → `certificate_required` mapped | Operator |
| Live Libera / Gemini | Real hardware | **Operator, evidence only** |

The `-Verify 1` case matters: it proves the empty-`Certificate` path is *correct*, not merely accepted by a permissive server.

---

## 8. Seed rotation

Phase 0 touches `std_tls`, so a rotation is required. **Batch it** — one freeze, not one per fix:

```
v178 (current)
  → P0: CertificateRequest + alert diagnostics
  → P1: interop batch (§4)
  → P1-security: chain constraints (§5.1)
  → freeze v179
  → app config + probe flags + live validation
  → contingency v180 only if a compiler defect surfaces
```

Freezing before app work means an app bug cannot be confused with a compiler bug. That isolation is worth more than the ceremony cost.

---

## 9. Risk register

| Risk | Severity | Mitigation |
| :--- | :--- | :--- |
| CR handled but **not transcribed** | **High** | Assert transcript hash in CI; symptom is `decrypt_error`, identical-looking to the original bug |
| Hardcoded empty context | **High** | Store and echo; non-empty-context fixture |
| State advances on CR | **High** | Stay in `RecvCertificate`; fixture with CR then Certificate |
| TLS 1.2 `Certificate` after CKE | Medium | Byte-order golden |
| Record raised but padding not stripped | Medium | Both changes together; padded-record fixture |
| Chain constraints deferred again | **High** | It is a security hole; promote to P1 |
| Gemini probe still fails after fix | Medium | Expected — self-signed. Needs `--trust=tofu` |
| IRC "fails" after TLS success | Medium | CAP/SASL/nick/channel are separate; do not attribute to TLS |
| Root store still missing Libera's root | Medium | Dump chain post-fix, then refresh |
| Quakenet timeout chased as TLS | Low | Explicitly out of scope — egress filter |

---

## 10. Verification checklist

- [ ] `hs_certificate_request` defined; case 13 dispatched
- [ ] CR does **not** advance state
- [ ] CR hashed into transcript at receive position
- [ ] `cert_req_ctx` stored and echoed
- [ ] TLS 1.3 empty `Certificate` before `Finished`, no `CertificateVerify`
- [ ] TLS 1.2 empty `Certificate` before `ClientKeyExchange`
- [ ] `handleCertificate` stale comment updated
- [ ] `tlsLastAlert` / `tlsAlertText` implemented, module-level name table
- [ ] Plaintext alerts accepted and parsed pre-keys
- [ ] `TLS_MAX_WIRE_RECORD` = 16640 **and** padding stripped
- [ ] P-384 offered; SHA-512 schemes offered and verified
- [ ] SNI omitted for IP literals
- [ ] `SAN_MAX` raised, distinct error, no truncation
- [ ] CN fallback + IP SAN matching
- [ ] EMS + SCSV offered; `HelloRequest` rejected cleanly
- [ ] BasicConstraints / pathLen / KeyUsage / EKU enforced
- [ ] `nameConstraints` policy declared (enforced or documented)
- [ ] Server `CertificateEntry` unknown extensions skipped safely
- [ ] Root store verified against Libera's actual chain
- [ ] `offer_aes256 = true` in both apps
- [ ] `z98tls --trust=tofu` implemented
- [ ] Seed v179 frozen, MD5 gates green
- [ ] Live Libera + Gemini handshake, then **separate** rendering validation

---

## 11. Summary

One missing handshake message is the entire blocker. The fix is small — a handler, two state fields, a transcript update, and an empty `Certificate` in each version's flight.

Three things will determine whether it actually works:

1. **Transcribe the CR.** Omit this and you get an identical-looking failure.
2. **Echo the context, don't hardcode empty.** The audit's wording is a trap.
3. **Ship alert diagnostics with it.** Otherwise the next server that fails is as opaque as this one was.

And one thing should move: **chain constraints are a security fix, not Phase 2 polish.** `CA=false` accepted means the trust model is not currently enforcing what it claims to enforce.
