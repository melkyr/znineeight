# Z98 P5-M4B — Full Post-Quantum TLS Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Complete the Z98 TLS library: SHAKE/Keccak, all FIPS 203 ML-KEM parameter sets, registered X25519/P-256 hybrids, all FIPS 204 ML-DSA verification parameter sets, all FIPS 205 SLH-DSA verification parameter sets, PQ X.509, PQ TLS negotiation, classical fallback, the approved classical gaps, and a minimal `z98tls --probe` app.

**Architecture:** Add pure algorithm modules (`std_shake`, `std_mlkem`, `std_pq_hybrid`, `std_mldsa`, `std_slhdsa`) plus `std_pq_test` for committed KAT/downgrade helpers, extend `std_cipher`/`std_crypto`/`std_x509`/`std_tls`/`std_rootca`, and keep all existing classical wire fixtures byte-identical when PQ is disabled. Freeze once and rotate seed v169, then add only the `z98tls --probe` app.

**Tech Stack:** Z98 -> C89, seed-built `zig1_5_clean`, NIST ACVP/FIPS vectors, existing stdlib fixture harness, Win9x PE32 no-CRT for import evidence.

**Spec:** `examples/P5-M4.txt` (Part 3, P7) with the current-reality amendments in this plan.

## Current-Reality Amendments

- Current TLS is classical TLS 1.2/1.3: six suites, SNI, ALPN, X25519/P-256 ECDHE, ECDSA P-256/P-384, RSA PKCS#1/PSS CertificateVerify, and X.509 chain validation.
- Current TLS 1.3 sends only an X25519 key share and has no HelloRetryRequest, no session resumption/PSK, no KeyUpdate, and no client certificates.
- Current X.509 does not verify RSA-PSS chains even though `std_crypto.rsaVerifyPss` exists.
- Current `std_cipher` has AES-128-GCM only; `std_crypto` has HMAC-SHA256/HKDF-SHA256 only.
- There are no `std_shake`, `std_mlkem`, `std_mldsa`, `std_slhdsa`, or `std_pq_hybrid` modules and no PQ OIDs.
- “Full P7” means all FIPS 203/204/205 parameter sets, including optional SLH-DSA and P-256 hybrid. Compile-time switches may exist for footprint, but not for omission.
- Do not add `std_md5`; MD5 stays in `std_crypto`. Do not add `std_file64`.

## Global Constraints

- Start from seed **v168 (M4A)**. If v168 is not committed and available, STOP; do not fall back to v166 or any earlier M4 seed. Task 0 pins the exact fixed point/counts.
- No compiler feature change. D36 blocks real `-ffast`; use the default `-fsafe` harness for tests and release unless D36 is separately fixed. `run_fixtures.sh` is the `-ffast` regression harness; use `run_crypto_safe.sh`/`run_ecc_safe.sh` (or an equivalent default-mode harness) for every KAT/safety gate.
- One full stdlib gate at Task 13; focused fixtures during algorithm tasks.
- Standard focused command: `ZIG=/tmp/p5m4b_work/zig1_5_clean; cp sf/src/std*.zig /tmp/p5m4b_work/lib/; bash scripts/stdlib/run_fixtures.sh "$ZIG" <task fixture dirs>`.
- All existing classical TLS/X.509 fixtures must stay byte-identical unless a task explicitly changes a pinned defect.
- No secret-dependent branches or table indices in KEM/decapsulation paths; constant-time comparison for FO/JWK-style checks. Every KEM/decapsulation task records a source audit.
- No 64-bit hot loops on 32-bit targets where a 32-bit representation is required; Keccak uses the 32-bit interleaved form. ML-DSA uses 64-bit locals only at the mandated product boundaries.
- KAT vectors: commit only small, deterministic vectors required by fixtures; record source URL, version, and checksum in the tech doc. Do not commit the full ACVP corpus. Deterministic ML-KEM KAT entry points must expose `d,z,m` injection.
- The `std_pq_test` module is required: it owns the committed KAT/downgrade/hybrid test helpers. Do not substitute private fixtures without an explicit operator waiver.
- No app work except the post-seed `z98tls --probe` capability proof. Mechanical `TlsConfig` initializer updates in existing examples/fixtures are allowed and required. No new Win9x DLL without an approved owner.
- Every public crypto entry point validates its parameter set before indexing or writing; TLS accepts only offered suites/groups. Task 11C/11D extend existing fixtures only; expected_dirs remains 427.
- No destructive git; no push; local merge only after review and operator approval; hardware remains PENDING.

## Review Focus

- **NTT correctness:** incomplete ML-KEM NTT and ML-DSA NTT are the highest-risk kernels; KATs before any TLS integration.
- **Secret handling:** implicit rejection, constant-time compare, no secret-dependent branch/index.
- **Hybrid combiner:** registered construction only; exact concatenation order and group codepoint.
- **X.509:** PQ OIDs/SPKI/parameters and RSA-PSS; malformed DER must not over-read.
- **TLS fallback:** PQ offered, classical selected, downgrade must not fail; ClientHello fragmentation and buffer bounds.
- **Classical closure:** AES-256-GCM/SHA-384, X.509 RSA-PSS, TLS 1.3 HelloRetryRequest; existing suites unchanged.

---

### Task 0: PQ TLS preflight and KAT audit

**Files:**
- Create: `docs/superpowers/specs/2026-12-07-z98-p5-m4b-preflight.md`
- Create: `/tmp/p5m4b_preflight/` probes (not committed)

**Interfaces:**
- Consumes: committed M4A seed v168.
- Produces: GO/NO-GO, KAT provenance, exact OIDs/codepoints, and baseline TLS traces.

- [ ] **Step 1: Build the work compiler.** `rm -rf /tmp/p5m4b_work && bash scripts/seed/build_from_seed.sh release/seed/zig1-seed.tgz /tmp/p5m4b_work`; require the exact M4A v168 fixed point `1a42993a219f5f402bd906503ba814d5`, counts 97/96/79, 409 fixture dirs (404 baseline + 5 M4A), and lib byte-identity to `sf/src`. If v168 is absent or mismatched, STOP.
- [ ] **Step 2: Run the existing crypto/TLS/X.509 fixtures.** Record TLS 1.2, TLS 1.3, TLS auth, TLS fallback, ALPN, TLS IO, HTTP/2 TLS, X.509 parse/verify, SHA/ECC/RSA fixtures.
- [ ] **Step 3: Inventory the exact current TLS surface.** Record `TlsConfig` (all initializers), `TlsSession`, group/suite constants (raw `u16`, not a `SignatureScheme` type), `PeerKey` kinds, `TLS_HANDSHAKE_MAX`, `parseAlgId` parameter handling, and certificate verification policy. List every `TlsConfig` call site in the plan.
- [ ] **Step 4: Record KAT and OID sources.** FIPS 203/204/205, NIST ACVP-Server, RFC 10024, NIST CSOR for every ML-DSA/SLH-DSA OID, IANA codepoints `X25519MLKEM768=0x11EC` and `SecP256r1MLKEM768=0x11EB`; record licenses/checksums in the preflight doc. There are no published RFC 10024 transcript vectors; derive local transcript vectors from a fixed test server and label them as such.
- [ ] **Step 5: Verify Z98 expressiveness.** Compile `/tmp` probes for 32-bit Keccak lanes, ML-KEM polynomial arrays, ML-DSA hint arrays, SLH-DSA large buffers, PQ OID constants, and an abstract transcript hash (`[48]u8` output).
- [ ] **Step 6: Plan the constant-time audit.** Record the exact source-audit checklist for ML-KEM decapsulation/FO, ML-DSA verify, and Keccak; Task 3 and Task 13 must produce evidence against it.
- [ ] **Step 7: Write GO/NO-GO.** If a required construct is not expressible, STOP and reopen a compiler plan.
- [ ] **Step 8: Commit docs only.** `git add docs/superpowers/specs/2026-12-07-z98-p5-m4b-preflight.md`; `git commit -m "docs(p5m4b): preflight PQ TLS"`.

---

### Task 0A: std_pq_test vector registry

**Files:**
- Create: `sf/src/std_pq_test.zig`
- Create: `repro/mi_matrix/stdlib_pq_test_registry_xmod/main.zig`, `expected.txt`, `expected.rc`, `NOTES.md`
- Modify: `scripts/stdlib/expected_dirs.txt`

**Interfaces:**
- Consumes: none; stores byte vectors only.
- Produces: `PqKat = struct { name: []const u8, input: []const u8, expected: []const u8 }`; `shakeKats()`, `mlkemKats()`, `mldsaKats()`, `slhdsaKats()`, `hybridKats()` returning `[]const PqKat`; this task creates the registry with empty slices; each later KAT task appends its vectors in the same commit as its fixture, and the final gate asserts non-empty coverage. No algorithm code, no allocation. Later KAT tasks add their vectors to this module in the same commit as their fixture; no private fixture-only ownership. Do not add `std_pq_test` to `sf/src/std.zig`: the baseline 17 re-exports stay unchanged, so by-path 85 = 73 + 11 + 1 remains correct.

- [ ] **Step 1: Add the fixture dir to `expected_dirs.txt` before RED.**
- [ ] **Step 2: Write the failing registry fixture.** Assert the five accessors exist and return deterministic slices; empty slices are allowed at this stage because later KAT tasks populate them, and the final gate asserts non-empty coverage. Assert no duplicate names among whatever is present.
- [ ] **Step 3: Run RED.** Expect missing module.
- [ ] **Step 4: Implement the registry.** Keep all vectors as `const` byte arrays; no `std.zig` re-export.
- [ ] **Step 5: Run GREEN.** Run the registry fixture.
- [ ] **Step 6: Commit.** `git add sf/src/std_pq_test.zig repro/mi_matrix/stdlib_pq_test_registry_xmod scripts/stdlib/expected_dirs.txt`; `git commit -m "feat(std): add PQ test vector registry"`.

---

### Task 1: SHAKE and Keccak

**Files:**
- Create: `sf/src/std_shake.zig`
- Modify: `sf/src/std_pq_test.zig` (add SHAKE vectors)
- Create: `repro/mi_matrix/stdlib_shake_kat_xmod/main.zig`, `expected.txt`, `expected.rc`, `NOTES.md`
- Modify: `scripts/stdlib/expected_dirs.txt`

**Interfaces:**
- Consumes: none beyond core language.
- Produces: `Shake128`, `Shake256`, `Sha3_256`, `Sha3_512`, streaming init/update/final, and one-shot helpers. State is `[50]u32` (32-bit interleaved), align 4.

- [ ] **Step 1: Add the fixture dir to `expected_dirs.txt` before RED.**
- [ ] **Step 2: Write the failing KAT fixture.** Add the SHAKE/SHA3 vectors to `std_pq_test.shakeKats()`; cover empty input, one-byte, block boundaries, long XOF output, SHA3-256/512, and the 32-bit interleaved state layout.
- [ ] **Step 3: Run RED.** Run the focused SHAKE fixture; expect missing module.
- [ ] **Step 4: Implement Keccak-f[1600].** Use 24 rounds, 32-bit interleaved lanes, no 64-bit hot loop, no secret branches.
- [ ] **Step 5: Implement SHAKE/SHA3.** Add streaming and one-shot APIs with domain separation for SHA3 vs SHAKE.
- [ ] **Step 6: Run GREEN.** Run the fixture and a repeated-run determinism check; run `bash scripts/stdlib/run_crypto_safe.sh "$ZIG" repro/mi_matrix/stdlib_shake_kat_xmod`.
- [ ] **Step 7: Commit.** `git add sf/src/std_shake.zig sf/src/std_pq_test.zig repro/mi_matrix/stdlib_shake_kat_xmod scripts/stdlib/expected_dirs.txt`; `git commit -m "feat(std): add SHAKE and Keccak"`.

---

### Task 2: ML-KEM core

**Files:**
- Create: `sf/src/std_mlkem.zig`
- Create: `repro/mi_matrix/stdlib_mlkem_core_xmod/main.zig`, `expected.txt`, `expected.rc`, `NOTES.md`
- Modify: `scripts/stdlib/expected_dirs.txt`

**Interfaces:**
- Consumes: `std_shake`.
- Produces: `MlKemParams` (`mlkem512`, `mlkem768`, `mlkem1024`), polynomial types, incomplete NTT, CBD sampling, rejection sampling (`parse`), compress/decompress, and Montgomery/Barrett constants.

- [ ] **Step 1: Add the fixture dir to `expected_dirs.txt` before RED.**
- [ ] **Step 2: Write the failing core fixture.** Cover NTT round-trip, CBD boundaries, uniform sampling rejection, compress/decompress fixed points, and all three parameter sets.
- [ ] **Step 3: Run RED.** Run the focused core fixture; expect missing module.
- [ ] **Step 4: Implement the core.** Use q=3329, n=256, incomplete 7-layer NTT, published Montgomery/Barrett constants, and 32-bit modular arithmetic with explicit casts.
- [ ] **Step 5: Run GREEN.** Run the core fixture; expect PASS; run `bash scripts/stdlib/run_crypto_safe.sh "$ZIG" repro/mi_matrix/stdlib_mlkem_core_xmod`.
- [ ] **Step 6: Commit.** `git add sf/src/std_mlkem.zig repro/mi_matrix/stdlib_mlkem_core_xmod scripts/stdlib/expected_dirs.txt`; `git commit -m "feat(std): add ML-KEM core"`.

---

### Task 3: ML-KEM keygen, encapsulation, decapsulation

**Files:**
- Modify: `sf/src/std_mlkem.zig`
- Modify: `sf/src/std_pq_test.zig` (add ML-KEM vectors)
- Create: `repro/mi_matrix/stdlib_mlkem_kat_xmod/main.zig`, `expected.txt`, `expected.rc`, `NOTES.md`
- Modify: `scripts/stdlib/expected_dirs.txt`

**Interfaces:**
- Consumes: Task 2 core.
- Produces: `mlkemKeygen`, `mlkemEncaps`, `mlkemDecaps` for 512/768/1024; exact sizes: ek 800/1184/1568, dk 1632/2400/3168, ct 768/1088/1568, shared secret 32 bytes. Also produces deterministic KAT entry points `mlkemKeygenInternal(params, d, z)`, `mlkemEncapsInternal(ek, m)`, and `mlkemDecapsInternal(dk, ct)` so ACVP vectors can inject `d,z,m`.

- [ ] **Step 1: Add the fixture dir to `expected_dirs.txt` before RED.**
- [ ] **Step 2: Write the failing KAT fixture.** Add the ML-KEM vectors to `std_pq_test.mlkemKats()` and use small NIST ACVP keygen/encaps/decaps vectors for all parameter sets; assert shared secrets and exact byte sizes. Use the deterministic entry points for every KAT; no randomized-only path is accepted as KAT evidence.
- [ ] **Step 3: Run RED.** Run the focused KEM fixture; expect missing symbols.
- [ ] **Step 4: Implement the FO transform.** Re-encrypt, constant-time compare, implicit rejection on malformed ciphertext; no crash and no secret-dependent branch. Record the constant-time audit checklist result in the task report.
- [ ] **Step 5: Run GREEN.** Run KATs, 1000 round-trips, malformed-ciphertext implicit rejection, size checks, and the default `-fsafe` harness. Do not use only `run_fixtures.sh`.
- [ ] **Step 6: Commit.** `git add sf/src/std_mlkem.zig sf/src/std_pq_test.zig repro/mi_matrix/stdlib_mlkem_kat_xmod scripts/stdlib/expected_dirs.txt`; `git commit -m "feat(std): add ML-KEM encapsulation"`.

---

### Task 4: PQ hybrid combiner

**Files:**
- Create: `sf/src/std_pq_hybrid.zig`
- Create: `repro/mi_matrix/stdlib_pq_hybrid_xmod/main.zig`, `expected.txt`, `expected.rc`, `NOTES.md`
- Modify: `scripts/stdlib/expected_dirs.txt`
- Modify: `sf/src/std_tls.zig` only for group constants/interface hooks; handshake integration is Task 11.

**Interfaces:**
- Consumes: `std_ecc.x25519`, `std_ecc.p256Ecdh`, `std_mlkem`.
- Produces: `hybridX25519MlKem768` and `hybridP256MlKem768` exactly per RFC 10024.
  - `X25519MLKEM768` codepoint `0x11EC`; client share `ML-KEM ek(1184) || X25519(32)` = 1216 bytes; server share `ML-KEM ct(1088) || X25519(32)` = 1120 bytes; shared secret `ML-KEM ss(32) || X25519 ss(32)` = 64 bytes.
  - `SecP256r1MLKEM768` codepoint `0x11EB`; client share `P-256(65) || ML-KEM ek(1184)` = 1249 bytes; server share `P-256(65) || ML-KEM ct(1088)` = 1153 bytes; shared secret `P-256 ss(32) || ML-KEM ss(32)` = 64 bytes. This is ECDHE-first, unlike X25519MLKEM768.
- Do not use the reversed X25519-first order for X25519MLKEM768; do not use ML-KEM-first for SecP256r1MLKEM768.

- [ ] **Step 1: Add the fixture dir to `expected_dirs.txt` before RED.**
- [ ] **Step 2: Write the failing fixture.** Assert both group codepoints, both share lengths, both concatenation orders, both shared-secret orders, and the TLS key-schedule input. Add the hybrid vectors to `std_pq_test.hybridKats()`; use a fixed local transcript vector; label it as derived, not as an RFC-published transcript vector.
- [ ] **Step 3: Run RED.** Run the focused hybrid fixture; expect missing module.
- [ ] **Step 4: Implement the registered combiners.** Do not invent a custom combiner; pin `0x11EC`/`0x11EB` in module-level constants.
- [ ] **Step 5: Run GREEN.** Run the fixture, a classical/X25519 fallback vector, and the default `-fsafe` harness.
- [ ] **Step 6: Commit.** `git add sf/src/std_pq_hybrid.zig sf/src/std_tls.zig sf/src/std_pq_test.zig repro/mi_matrix/stdlib_pq_hybrid_xmod scripts/stdlib/expected_dirs.txt`; `git commit -m "feat(std): add PQ hybrid combiner"`.

---

### Task 5: ML-DSA core

**Files:**
- Create: `sf/src/std_mldsa.zig`
- Create: `repro/mi_matrix/stdlib_mldsa_core_xmod/main.zig`, `expected.txt`, `expected.rc`, `NOTES.md`
- Modify: `scripts/stdlib/expected_dirs.txt`

**Interfaces:**
- Consumes: `std_shake`.
- Produces: `MlDsaParams` (`mldsa44`, `mldsa65`, `mldsa87`), NTT over **q=8380417** (2^23 - 2^13 + 1), power-of-two rounding, hint decoding, and verification core. The source spec typo `8380928` must not be copied.

- [ ] **Step 1: Add the fixture dir to `expected_dirs.txt` before RED.**
- [ ] **Step 2: Write the failing core fixture.** Cover NTT round-trip, rounding boundaries, hint decoding, malformed hint, and all three parameter sets. Include a q constant assertion `8380417`.
- [ ] **Step 3: Run RED.** Run the focused core fixture; expect missing module.
- [ ] **Step 4: Implement the core.** Use q=8380417; 64-bit intermediates only at product boundaries, kept in locals, cast explicitly back to `i32`.
- [ ] **Step 5: Run GREEN.** Run the core fixture and the default `-fsafe` overflow check.
- [ ] **Step 6: Commit.** `git add sf/src/std_mldsa.zig repro/mi_matrix/stdlib_mldsa_core_xmod scripts/stdlib/expected_dirs.txt`; `git commit -m "feat(std): add ML-DSA core"`.

---

### Task 6: ML-DSA verification

**Files:**
- Modify: `sf/src/std_mldsa.zig`
- Modify: `sf/src/std_pq_test.zig` (add ML-DSA vectors)
- Create: `repro/mi_matrix/stdlib_mldsa_kat_xmod/main.zig`, `expected.txt`, `expected.rc`, `NOTES.md`
- Modify: `scripts/stdlib/expected_dirs.txt`

**Interfaces:**
- Consumes: Task 5 core.
- Produces: `mldsaVerify(params, pk, msg, sig) !void` for 44/65/87; public-key sizes 1312/1952/2592; signature sizes 2420/3309/4627.

- [ ] **Step 1: Add the fixture dir to `expected_dirs.txt` before RED.**
- [ ] **Step 2: Write the failing KAT fixture.** Add the ML-DSA vectors to `std_pq_test.mldsaKats()` and use NIST ACVP verify vectors all sets; cover wrong message, wrong key, malformed signature, and length rejection.
- [ ] **Step 3: Run RED.** Run the focused verify fixture; expect missing symbols.
- [ ] **Step 4: Implement verification.** Deterministic verify only; no rejection loop; check parameter-set sizes before parsing.
- [ ] **Step 5: Run GREEN.** Run KAT good/bad vectors and existing SHAKE/ML-KEM regressions; run `bash scripts/stdlib/run_crypto_safe.sh "$ZIG" repro/mi_matrix/stdlib_mldsa_kat_xmod`.
- [ ] **Step 6: Commit.** `git add sf/src/std_mldsa.zig sf/src/std_pq_test.zig repro/mi_matrix/stdlib_mldsa_kat_xmod scripts/stdlib/expected_dirs.txt`; `git commit -m "feat(std): add ML-DSA verify"`.

---

### Task 7: SLH-DSA core

**Files:**
- Create: `sf/src/std_slhdsa.zig`
- Create: `repro/mi_matrix/stdlib_slhdsa_core_xmod/main.zig`, `expected.txt`, `expected.rc`, `NOTES.md`
- Modify: `scripts/stdlib/expected_dirs.txt`

**Interfaces:**
- Consumes: `std_shake`, `std_crypto` SHA-256/SHA-512.
- Produces: parameter table for FIPS 205 SHA2 and SHAKE families, 128/192/256, `s`/`f`; WOTS+, FORS, hypertree primitives.

- [ ] **Step 1: Add the fixture dir to `expected_dirs.txt` before RED.**
- [ ] **Step 2: Write the failing core fixture.** Cover WOTS+ chain, FORS tree, hypertree root, parameter sizes, and a compile-time table for every FIPS 205 set.
- [ ] **Step 3: Run RED.** Run the focused core fixture; expect missing module.
- [ ] **Step 4: Implement the core.** Use fixed-size arrays and caller buffers; no hidden heap; keep large signature buffers bounded.
- [ ] **Step 5: Run GREEN.** Run the core fixture; expect PASS; run `bash scripts/stdlib/run_crypto_safe.sh "$ZIG" repro/mi_matrix/stdlib_slhdsa_core_xmod`.
- [ ] **Step 6: Commit.** `git add sf/src/std_slhdsa.zig repro/mi_matrix/stdlib_slhdsa_core_xmod scripts/stdlib/expected_dirs.txt`; `git commit -m "feat(std): add SLH-DSA core"`.

---

### Task 8: SLH-DSA verification

**Files:**
- Modify: `sf/src/std_slhdsa.zig`
- Modify: `sf/src/std_pq_test.zig` (add SLH-DSA vectors)
- Create: `repro/mi_matrix/stdlib_slhdsa_kat_xmod/main.zig`, `expected.txt`, `expected.rc`, `NOTES.md`
- Modify: `scripts/stdlib/expected_dirs.txt`

**Interfaces:**
- Consumes: Task 7 core.
- Produces: `slhdsaVerify(params, pk, msg, sig) !void` for all FIPS 205 parameter sets; signatures 7,856–49,856 bytes.

- [ ] **Step 1: Add the fixture dir to `expected_dirs.txt` before RED.**
- [ ] **Step 2: Write the failing KAT fixture.** Add the SLH-DSA vectors to `std_pq_test.slhdsaKats()` and use FIPS 205 verify vectors across SHA2/SHAKE, 128/192/256, `s`/`f`; cover wrong message/key/signature and malformed lengths.
- [ ] **Step 3: Run RED.** Run the focused verify fixture; expect missing symbols.
- [ ] **Step 4: Implement verification.** Deterministic verify only; check parameter-set sizes before parsing; no signing.
- [ ] **Step 5: Run GREEN.** Run KAT good/bad vectors, a memory-high-water report, and `bash scripts/stdlib/run_crypto_safe.sh "$ZIG" repro/mi_matrix/stdlib_slhdsa_kat_xmod`.
- [ ] **Step 6: Commit.** `git add sf/src/std_slhdsa.zig sf/src/std_pq_test.zig repro/mi_matrix/stdlib_slhdsa_kat_xmod scripts/stdlib/expected_dirs.txt`; `git commit -m "feat(std): add SLH-DSA verify"`.

---

### Task 9A: AES-256-GCM and SHA-384 primitives

**Files:**
- Modify: `sf/src/std_cipher.zig`
- Modify: `sf/src/std_crypto.zig`
- Create: `repro/mi_matrix/stdlib_aes256gcm_xmod/main.zig`, `expected.txt`, `expected.rc`, `NOTES.md`
- Modify: `scripts/stdlib/expected_dirs.txt`

**Interfaces:**
- Produces: `Aes256`, `aes256GcmSeal`, `aes256GcmOpen`; `HmacSha384`, `hkdfExtractSha384`, `hkdfExpandSha384`. No TLS suite change in this task. Existing AES-128/ChaCha primitives remain byte-identical.

- [ ] **Step 1: Add the fixture dir to `expected_dirs.txt` before RED.**
- [ ] **Step 2: Write the failing fixture.** NIST AES-256-GCM vectors; HMAC/HKDF-SHA384 vectors; exact tag/secret sizes; negative tests.
- [ ] **Step 3: Run RED.** Run the focused fixture; expect missing symbols.
- [ ] **Step 4: Implement the primitives.** Reuse the existing AES/GCM structure; keep existing primitives untouched.
- [ ] **Step 5: Run GREEN.** Run the new fixture, existing cipher/crypto fixtures, and the default `-fsafe` harness.
- [ ] **Step 6: Commit.** `git add sf/src/std_cipher.zig sf/src/std_crypto.zig repro/mi_matrix/stdlib_aes256gcm_xmod scripts/stdlib/expected_dirs.txt`; `git commit -m "feat(std): add AES-256-GCM and SHA-384 primitives"`.

---

### Task 9B: TLS 1.3 SHA-384 key schedule and AES-256 suite

**Files:**
- Modify: `sf/src/std_tls.zig`
- Create: `repro/mi_matrix/stdlib_tls13_aes256_xmod/main.zig`, `expected.txt`, `expected.rc`, `NOTES.md`
- Modify: `scripts/stdlib/expected_dirs.txt`

**Interfaces:**
- Produces: `TlsConfig.offer_aes256: bool = false` (new field; update every initializer listed in Task 0 Step 3); `CipherSuite.tls13_aes_256_gcm_sha384 = 0x1302`; suite-generic transcript hashing (`Sha256` or `Sha384`, output 32/48), HKDF/finished with SHA-384, secret lengths 32/48, AES-256-GCM record protection, and CertificateVerify content sized to the negotiated transcript hash. When `offer_aes256=false`, existing classical ClientHello/ServerHello bytes and fixtures remain byte-identical.
- `TlsSession` changes: replace `transcript: crypto.Sha256` with `transcript_sha256` + `transcript_sha384` (dual hash) or one bounded raw transcript buffer plus a post-suite hash; `transcriptHash(suite)` returns 32 or 48 bytes. Resize `early_secret`, `handshake_secret`, `master_secret`, `client_hs_secret`, `server_hs_secret`, `client_app_secret`, and `server_app_secret` to `[48]u8`. `suiteKeyLen` must return 32 for 0x1302; `suiteIsAesGcm`/`suiteIsTls13`/`suiteFromId` must recognize 0x1302; `sealFragment`/`openFragment` must dispatch AES-256-GCM. Update all direct transcript update sites (`sendClientHello`, `handleServerHello`, `handleCertificate`, `handleCertificateVerify`, and the handshake-13 paths), `verifyFinished13`, `suiteFixedIvLen` (TLS 1.3 AES-GCM IV length 12, not 4), `deriveKeyIv`, `deriveTls13Handshake` (the `zeros:[32]`/`empty_hash:[32]` and 32-byte HKDF outs must become 48), `finishServerFlight13`, and CertificateVerify content buffers. Affected symbols: `transcriptHash`, `hkdfExpandLabel`, `deriveSecret`, `finishedVerify13`, `verifyFinished13`, `suiteFixedIvLen`, `deriveKeyIv`, `deriveTls13Handshake`, `finishServerFlight13`, `handleCertificate`/`x509Parse`/`CertificateVerify`, `sendClientHello`/`handleServerHello`, `TlsConfig` initializers in `examples/z98/z98wall/fetch.zig`, `examples/z98/z9git/httpgit.zig`, `examples/z98/demo/tls_demo/main.zig`, and `stdlib_tls12_handshake_xmod`, `stdlib_tls13_handshake_xmod`, `stdlib_tls13_auth_xmod`, `stdlib_tls13_fallback_xmod`, `stdlib_tls_alpn_xmod`, `stdlib_tls_io_xmod`, `stdlib_http2_tls_xmod`.

- [ ] **Step 1: Add the fixture dir to `expected_dirs.txt` before RED.**
- [ ] **Step 2: Write the failing fixture.** A TLS 1.3 AES-256-GCM-SHA384 handshake against a local fixture server with `offer_aes256=true`; assert suite 0x1302, transcript hash length 48, HKDF/finished bytes, secret/key lengths, record keys, CertificateVerify length, and suite selection. Add a `offer_aes256=false` regression asserting all existing classical fixtures are byte-identical and do not offer 0x1302.
- [ ] **Step 3: Run RED.** Run the focused fixture; expect unsupported suite/hash.
- [ ] **Step 4: Implement the suite-generic key schedule.** Add the dual/buffer-until-suite transcript design; make `transcriptHash`, `hkdfExpandLabel`, `deriveSecret`, `finishedVerify13`, and CertificateVerify accept 32/48; fix `suiteFixedIvLen` for TLS 1.3 AES-GCM; add AES-256 dispatch; add 0x1302 only when `offer_aes256=true`. Update every `TlsConfig` initializer.
- [ ] **Step 5: Run GREEN.** Run the new fixture plus all existing TLS 1.2/1.3/ALPN/auth/fallback/IO fixtures with `offer_aes256=false`; assert byte-identical existing fixtures.
- [ ] **Step 6: Commit.** `git add sf/src/std_tls.zig repro/mi_matrix/stdlib_tls13_aes256_xmod scripts/stdlib/expected_dirs.txt examples/z98/z98wall/fetch.zig examples/z98/z9git/httpgit.zig examples/z98/demo/tls_demo/main.zig repro/mi_matrix/stdlib_tls12_handshake_xmod repro/mi_matrix/stdlib_tls13_handshake_xmod repro/mi_matrix/stdlib_tls13_auth_xmod repro/mi_matrix/stdlib_tls13_fallback_xmod repro/mi_matrix/stdlib_tls_alpn_xmod repro/mi_matrix/stdlib_tls_io_xmod repro/mi_matrix/stdlib_http2_tls_xmod`; `git commit -m "feat(std): add TLS 1.3 SHA-384 suite"`.

---

### Task 10A: PQ X.509 OIDs and SPKI

**Files:**
- Modify: `sf/src/std_asn1.zig` only if the generic DER reader is insufficient; otherwise remove it from the change set.
- Modify: `sf/src/std_x509.zig`
- Create: `repro/mi_matrix/stdlib_x509_pq_xmod/main.zig`, `expected.txt`, `expected.rc`, `NOTES.md`
- Modify: `scripts/stdlib/expected_dirs.txt`

**Interfaces:**
- Consumes: `std_mldsa`, `std_slhdsa`.
- Produces: `SigAlg` and `PkAlg` values for ML-DSA-44/65/87 and all 12 SLH-DSA sets; PQ SPKI parsing and algorithm parameters. Exact dotted OIDs are pinned in the preflight doc and fixture NOTES; SHA-1 and unknown OIDs remain explicit rejects.

- [ ] **Step 1: Add the fixture dir to `expected_dirs.txt` before RED.**
- [ ] **Step 2: Write the failing fixture.** For every ML-DSA/SLH-DSA OID, assert classification, SPKI parse, and verify dispatch. Cover malformed PQ SPKI/OID and existing classical chains unchanged.
- [ ] **Step 3: Run RED.** Run the focused fixture; expect unsupported algorithm.
- [ ] **Step 4: Implement OIDs/SPKI/verify.** Add DER parsing for the pinned PQ OIDs and parameters. Do not change `std_asn1` unless the generic reader cannot represent the needed TLVs.
- [ ] **Step 5: Run GREEN.** Run the new fixture plus existing X.509 parse/verify fixtures.
- [ ] **Step 6: Commit.** `git add sf/src/std_x509.zig sf/src/std_asn1.zig repro/mi_matrix/stdlib_x509_pq_xmod scripts/stdlib/expected_dirs.txt`; `git commit -m "feat(std): add PQ X.509"`.

---

### Task 10B: RSA-PSS certificate parameters

**Files:**
- Modify: `sf/src/std_x509.zig`
- Create: `repro/mi_matrix/stdlib_x509_pss_xmod/main.zig`, `expected.txt`, `expected.rc`, `NOTES.md`
- Modify: `scripts/stdlib/expected_dirs.txt`

**Interfaces:**
- Consumes: `std_crypto.rsaVerifyPss`.
- Produces: RSA-PSS AlgorithmIdentifier parsing: hashAlgorithm, maskGenAlgorithm, saltLength, trailerField; `Cert` stores the parsed PSS parameters; verification routes to `rsaVerifyPss`. Unsupported hash/MGF/salt is an explicit reject. `id-RSASSA-PSS` SPKI is accepted; MGF1 hash must equal the message hash (the `rsaVerifyPss` API takes one `HashAlg`); inner/outer PSS parameters must be equal.

- [ ] **Step 1: Add the fixture dir to `expected_dirs.txt` before RED.**
- [ ] **Step 2: Write the failing fixture.** Good/bad PSS chains for SHA-256/384/512; wrong salt length; wrong MGF hash; missing parameters -> reject; `id-RSASSA-PSS` SPKI; inner/outer mismatch; existing PKCS#1 chains unchanged.
- [ ] **Step 3: Run RED.** Run the focused fixture; expect PSS rejection.
- [ ] **Step 4: Implement PSS parameter parsing and verification.** Parse and store the four PSS fields; reject MGF hash != message hash and inner/outer mismatch; route only the supported combinations.
- [ ] **Step 5: Run GREEN.** Run the new fixture plus existing X.509 parse/verify and TLS chain tests.
- [ ] **Step 6: Commit.** `git add sf/src/std_x509.zig repro/mi_matrix/stdlib_x509_pss_xmod scripts/stdlib/expected_dirs.txt`; `git commit -m "feat(std): add RSA-PSS certificate parameters"`.

---

### Task 11A: PQ TLS state, key shares, and negotiation

**Files:**
- Modify: `sf/src/std_tls.zig`
- Modify: `examples/z98/z98wall/fetch.zig`, `examples/z98/z9git/httpgit.zig`, `examples/z98/demo/tls_demo/main.zig` for `TlsConfig` initializers.
- Modify: `repro/mi_matrix/stdlib_tls12_handshake_xmod/main.zig`, `stdlib_tls13_handshake_xmod/main.zig`, `stdlib_tls13_auth_xmod/main.zig`, `stdlib_tls13_fallback_xmod/main.zig`, `stdlib_tls_alpn_xmod/main.zig`, `stdlib_tls_io_xmod/main.zig`, `stdlib_http2_tls_xmod/main.zig` for `TlsConfig` initializers.
- Create: `repro/mi_matrix/stdlib_tls_pq_handshake_xmod/main.zig`, `expected.txt`, `expected.rc`, `NOTES.md`
- Create: `repro/mi_matrix/stdlib_tls_pq_fallback_xmod/main.zig`, `expected.txt`, `expected.rc`, `NOTES.md`
- Modify: `scripts/stdlib/expected_dirs.txt`

**Interfaces:**
- Produces: `TlsConfig.offer_pq` (default `false`, preserving current wire fixtures); hybrid `supported_groups` and `key_share`; PQ `signature_algorithms` using IANA codepoints for ML-DSA-44/65/87 (`0x0904/0x0905/0x0906`) and SLH-DSA-SHA2/SHAKE sets (`0x0911..0x091C` per the preflight IANA table); PQ `PeerKey`/SPKI state; ML-KEM decapsulation-key storage (max 3168 bytes); ML-DSA public keys (max 2592), SLH-DSA public keys (max 64), peer-share 1120/1153; PQ CertificateVerify; classical fallback; `peerCertSigAlg() u16`; `fallbackUsed() bool`. Existing TLS fixture bytes remain unchanged when `offer_pq=false`.

- [ ] **Step 1: Add both fixture dirs to `expected_dirs.txt` before RED.**
- [ ] **Step 2: Write the failing fixtures.** PQ ClientHello/ServerHello with X25519MLKEM768 and SecP256r1MLKEM768; 1216/1120 and 1249/1153-byte key shares and fragmentation; server selects classical; downgrade safety; PQ CertificateVerify with each signature codepoint; cert-chain bounds; zero/invalid ML-KEM ct length; all-zero ECDHE reject. Assert `cert_sig`/`fallback` getters.
- [ ] **Step 3: Run RED.** Run the focused fixtures; expect unsupported group/extension.
- [ ] **Step 4: Implement negotiation and state.** Extend `PeerKey`, `TlsSession`, and `parsePeerKey` for PQ SPKI with fixed max-size fields; store the ML-KEM dk; parse 1120/1153-byte shares; validate P-256 point length 65/`0x04`/on-curve and reject all-zero P-256/X25519 shared secrets; check ML-KEM ciphertext length; add PQ signature codepoints and CertificateVerify; size ClientHello/handshake buffers for 1249-byte shares; add the getters. Update every `TlsConfig` initializer in the file list.
- [ ] **Step 5: Run GREEN.** Run new fixtures plus all existing TLS 1.2/1.3/ALPN/auth/fallback/IO fixtures; existing bytes unchanged when `offer_pq=false`.
- [ ] **Step 6: Commit.** `git add sf/src/std_tls.zig examples/z98 repro/mi_matrix scripts/stdlib/expected_dirs.txt`; `git commit -m "feat(std): add PQ TLS negotiation"`.

---

### Task 11B: HelloRetryRequest and large-handshake bounds

**Files:**
- Modify: `sf/src/std_tls.zig`
- Create: `repro/mi_matrix/stdlib_tls_hrr_xmod/main.zig`, `expected.txt`, `expected.rc`, `NOTES.md`
- Create: `repro/mi_matrix/stdlib_tls_large_chain_xmod/main.zig`, `expected.txt`, `expected.rc`, `NOTES.md`
- Modify: `scripts/stdlib/expected_dirs.txt`

**Interfaces:**
- Produces: full RFC 8446 HRR handling: HRR magic-random detection, transcript replacement with `message_hash(ClientHello1)` using the negotiated hash (SHA-256 or SHA-384), selected-group/cookie state, second ClientHello, second-HRR abort. Keeps `TLS_HANDSHAKE_MAX = 65536`; an SLH-DSA chain larger than 64 KiB is an explicit `RecordTooLarge`/`Unsupported`, documented and tested.

- [ ] **Step 1: Add both fixture dirs to `expected_dirs.txt` before RED.**
- [ ] **Step 2: Write the failing fixtures.** HRR for a group not in the first key share; transcript hash replacement under both SHA-256 and SHA-384; cookie handling; second HRR abort; ClientHello fragmentation; a >64 KiB SLH-DSA chain reject; a near-64 KiB chain accept.
- [ ] **Step 3: Run RED.** Run the focused fixtures; expect missing HRR/bounds.
- [ ] **Step 4: Implement HRR and bounds.** Add magic-random detection, `message_hash` transcript replacement, state reset, cookie echo, second-HRR abort, and explicit over-size rejection.
- [ ] **Step 5: Run GREEN.** Run both fixtures plus all existing TLS fixtures.
- [ ] **Step 6: Commit.** `git add sf/src/std_tls.zig repro/mi_matrix/stdlib_tls_hrr_xmod repro/mi_matrix/stdlib_tls_large_chain_xmod scripts/stdlib/expected_dirs.txt`; `git commit -m "feat(std): add TLS HRR and bounds"`.

---

### Task 11C: Public crypto parameter validation

**Files:**
- Modify: `sf/src/std_mlkem.zig`, `sf/src/std_mldsa.zig`, `sf/src/std_slhdsa.zig`
- Modify: `repro/mi_matrix/stdlib_mlkem_core_xmod/main.zig`, `expected.txt`
- Modify: `repro/mi_matrix/stdlib_mldsa_kat_xmod/main.zig`, `expected.txt`
- Modify: `repro/mi_matrix/stdlib_slhdsa_kat_xmod/main.zig`, `expected.txt`
- Modify: `repro/mi_matrix/stdlib_mlkem_kat_xmod/main.zig` and `repro/mi_matrix/stdlib_pq_hybrid_xmod/main.zig` for the `mlkemKeygenInternal` signature change.
- Do not modify `scripts/stdlib/expected_dirs.txt`; extend existing fixtures only.

**Interfaces:**
- Produces: exact known-set validation at every public entry point. No public entry may index or write from an unvalidated parameter struct.
- `std_mlkem`: add `fn isKnownMlKemParams(p: MlKemParams) bool` (exact match against `mlkem512`/`mlkem768`/`mlkem1024`); change `mlkemKeygenInternal` to return `!void` and reject invalid params with `error.Corrupt`; `mlkemKeygen`, `mlkemEncaps`, and `mlkemDecaps` validate before any work. Update all in-tree call sites, including Task 3 KATs.
- `std_mldsa`: add `fn isKnownMlDsaParams(p: MlDsaParams) bool` (exact match against `mldsa44`/`mldsa65`/`mldsa87`); both verify entry points reject invalid params with `VerifyError.BadSignature` before any slicing.
- `std_slhdsa`: add `fn isKnownSlhParams(p: SlhParams) bool` (exact match against all 12 FIPS 205 parameter constants); both verify entry points reject invalid params with `VerifyError.BadSignature` before any slicing.

- [ ] **Step 1: Extend the three existing fixtures with invalid-parameter cases before implementation.** Add a case that builds a deliberately inconsistent parameter struct (for ML-KEM: `k=5`, `eta1=99`, and a byte-length mismatch; for ML-DSA: `pk_bytes=1` with `k=8` and a `sig_bytes` mismatch; for SLH-DSA: `pk_bytes<n`, `h<hm`, and a `len` mismatch) and asserts the public entry rejects it without trap/panic.
- [ ] **Step 2: Run RED.** Run the three existing fixtures and confirm the new invalid-parameter cases fail or trap before the guards exist.
- [ ] **Step 3: Implement the known-set guards and move all length/identity checks before the first slice or write.**
- [ ] **Step 4: Run GREEN.** Run the three existing fixtures plus the ML-KEM/ML-DSA/SLH-DSA KATs and safe harnesses; no traps or panics.
- [ ] **Step 5: Commit.** `git add sf/src/std_mlkem.zig sf/src/std_mldsa.zig sf/src/std_slhdsa.zig repro/mi_matrix/stdlib_mlkem_core_xmod repro/mi_matrix/stdlib_mldsa_kat_xmod repro/mi_matrix/stdlib_slhdsa_kat_xmod repro/mi_matrix/stdlib_mlkem_kat_xmod repro/mi_matrix/stdlib_pq_hybrid_xmod`; `git commit -m "fix(std): validate crypto parameter sets"`.

---

### Task 11D: TLS offer and selected-value validation

**Files:**
- Modify: `sf/src/std_tls.zig`
- Modify: `repro/mi_matrix/stdlib_tls_hrr_xmod/main.zig`, `expected.txt`
- Modify: `repro/mi_matrix/stdlib_tls_pq_handshake_xmod/main.zig`, `expected.txt`
- Modify: `repro/mi_matrix/stdlib_tls13_aes256_xmod/main.zig`, `expected.txt`
- Do not modify `scripts/stdlib/expected_dirs.txt`; extend existing fixtures only.

**Interfaces:**
- Produces: server selections must be values the client actually advertised. Add `fn clientOffersSuite(sess: *const TlsSession, suite_id: u16) bool` and use it in ServerHello and HRR handling; an unoffered suite fails closed (`UnsupportedSuite`).
- Make `clientOffersGroup` exactly mirror the groups written by `buildClientHello13`/`buildClientHello12`; secp256r1 is offered only when `offer_12`, not merely when `offer_pq`.
- HRR must reject a selected group or cipher suite not offered, require the retry cipher suite to be TLS 1.3 and offered, and require the subsequent ServerHello to use the same suite. Reject unexpected or duplicate HRR extensions.
- Existing classical TLS fixtures remain byte-identical when `offer_aes256=false` and `offer_pq=false`.

- [ ] **Step 1: Extend the three existing TLS fixtures with the failing cases before implementation:** `min_version=TLS1.3, offer_pq=true` HRR selecting secp256r1; `offer_aes256=false` server selecting `0x1302`; HRR with an unexpected extension; HRR/ServerHello suite mismatch.
- [ ] **Step 2: Run RED.** Run the three fixtures and confirm the new cases are wrongly accepted or fail for the wrong reason before the guards exist.
- [ ] **Step 3: Implement offer tracking and selection validation.** Match the wire advertisement exactly; check selected suite/group before using it; keep the existing classical bytes.
- [ ] **Step 4: Run GREEN.** Run the three fixtures plus all existing TLS fixtures and the safe harnesses; assert classical byte identity.
- [ ] **Step 5: Commit.** `git add sf/src/std_tls.zig repro/mi_matrix/stdlib_tls_hrr_xmod repro/mi_matrix/stdlib_tls_pq_handshake_xmod repro/mi_matrix/stdlib_tls13_aes256_xmod`; `git commit -m "fix(std): validate TLS offer selection"`.

---

### Task 12: PQ test roots

**Files:**
- Modify: `sf/src/std_rootca.zig`
- Modify: `sf/src/std_pq_test.zig` (add PQ test root bytes)
- Create: `repro/mi_matrix/stdlib_pq_roots_xmod/main.zig`, `expected.txt`, `expected.rc`, `NOTES.md`
- Modify: `scripts/stdlib/expected_dirs.txt`

**Interfaces:**
- Consumes: `std_pq_test` from Task 0A.
- Produces: separate PQ test roots/chains for local verification through `std_rootca.pqTestBundle()`/`pqTestAnchorCount()`. The 118 classical anchors and `anchorCount()` remain unchanged; `std_rootca_data.zig` is generated and is not edited by hand. PQ root bytes live in `std_pq_test` (already counted), and `std_rootca` forwards them; no new module and no count change. No claim that production PQ roots are shipped.

- [ ] **Step 1: Add the fixture dir to `expected_dirs.txt` before RED.**
- [ ] **Step 2: Write the failing fixture.** Verify a PQ test chain, a hybrid local handshake, and a classical chain; reject a bad PQ signature and a wrong root. Exercise `std_pq_test` KAT/downgrade helpers.
- [ ] **Step 3: Run RED.** Run the focused fixture; expect missing PQ root data.
- [ ] **Step 4: Add test roots.** Keep `anchorCount` and classical bundle stable. Add the PQ root bytes to `std_pq_test`, add `std_rootca.pqTestBundle()`/`pqTestAnchorCount()` forwarding, and document external signer/provenance for PQ test chains.
- [ ] **Step 5: Run GREEN.** Run the roots fixture and existing rootca/x509/TLS fixtures.
- [ ] **Step 6: Commit.** `git add sf/src/std_rootca.zig sf/src/std_pq_test.zig repro/mi_matrix/stdlib_pq_roots_xmod scripts/stdlib/expected_dirs.txt`; `git commit -m "feat(std): add PQ test roots"`.

---

### Task 13: Full gate, seed v169, docs, and review

**Files:**
- Modify: `README.md`, `STD_README.MD`, `docs/sf/QUICK_REF.md`, `release/seed/CHANGELOG.md`
- Modify: `scripts/seed/archive_seed.sh`, `scripts/seed/build_from_seed.sh` seed comments
- Modify: `scripts/stdlib/check_win32_bindings.sh`
- Modify: `sf/docs/tech_docs/14_p5_tool_suite.md`
- Create: `/tmp/p5m4b_gate/` logs (not committed)

**Interfaces:**
- Consumes: Tasks 1-12.
- Produces: frozen seed v169 and full evidence.

- [ ] **Step 1: Update the binding contract before any gate.** Change `scripts/stdlib/check_win32_bindings.sh` to expect **103 std files / 102 `std_*.zig` / 17 re-exports / by-path 85 = 73 + 11 + 1**. Commit this script change in the seed commit; do not run `verify_stdlib.sh` before it is applied.
- [ ] **Step 2: Run the full stdlib gate once.**
  `ZIG=/tmp/p5m4b_work/zig1_5_clean; bash scripts/stdlib/verify_stdlib.sh "$ZIG"`; expect `STDLIB GATE OK`, 0 failures over the expected 427 fixture dirs (404 + M4A 5 + M4B 18). Record the exact new `expected_dirs.txt` paths. Also assert the `std_pq_test` KAT accessors populated by Tasks 1-8 are each non-empty.
- [ ] **Step 3: Run the default `-fsafe` gate.** Run `bash scripts/stdlib/run_crypto_safe.sh "$ZIG"` and `bash scripts/stdlib/run_ecc_safe.sh "$ZIG"` over all crypto/KEM/signature/TLS fixtures; record no traps/panics. Do not use only `run_fixtures.sh`.
- [ ] **Step 4: Run crosscheck and emit.** Run `bash scripts/stdlib/run_crosscheck.sh "$ZIG"` and `bash scripts/check_emit_support.sh "$ZIG"`; record exact counts. Any mismatch is a STOP.
- [ ] **Step 5: Rotate seed v169.** Base must be v168; fixed point must remain unchanged unless a compiler change was separately authorized; lib byte-identical to `sf/src`; use `bash scripts/seed/archive_seed.sh`; record exact archive/zip/manifest md5s.
- [ ] **Step 6: Update docs.** Seed facts, six new modules, KAT provenance, exact OIDs/codepoints, classical closure, hardware PENDING.
- [ ] **Step 7: Run performance/memory.** Run the KEM/signature fixtures under `bash scripts/stdlib/run_crypto_safe.sh "$ZIG" <dirs>` and record `size`/stack-frame evidence. Assert primitive Keccak/NTT frames <=4 KB and ML-KEM decapsulation <=16 KB where reachable; record the actual generic `-O0` frames (ML-DSA `verifyWithContext`, TLS `handleCertificateVerify`, fixture `buildFlight`) rather than understating them. Operator ruling R7 (2026-12-09) waives the literal all-set ML-DSA-65 <=16 KB / largest-frame <=4 KB limits as recorded limitations; SLH-DSA chains >64 KiB remain explicitly rejected. Record Keccak/NTT timing; no hardware claim.
- [ ] **Step 8: Record constant-time audit evidence.** Attach the Task 0 checklist results for ML-KEM decapsulation/FO, ML-DSA verify, and Keccak.
- [ ] **Step 9: Commit.** `git add README.md STD_README.MD docs/sf/QUICK_REF.md release/seed/CHANGELOG.md scripts/seed scripts/stdlib/check_win32_bindings.sh sf/docs/tech_docs/14_p5_tool_suite.md release/seed`; `git commit -m "chore(p5m4b): freeze stdlib and rotate seed v169"`.
- [ ] **Step 10: Review.** No merge until the independent plan review and operator approval; hardware remains PENDING.

---

### Task 14: `z98tls --probe` capability proof

**Files:**
- Create: `examples/z98/z98tls/main.zig`
- Create: `examples/z98/z98tls/README.md`, `WIN98.md`
- Create: `examples/z98/z98tls/tests/tier_tls_probe.sh`
- Create: `examples/z98/z98tls/tests/fixtures/` (recorded local-server responses only)

**Interfaces:**
- Consumes: `std_tls`, `std_tls_io`, `std_net`, `std_rootca`, `std_time_sync`; no `std_json`. `--json` prints one fixed, pre-escaped JSON object built with direct writes.
- Produces: `z98tls --probe <host>` that connects with `offer_pq=true`, reports the negotiated TLS version, selected group (classical or hybrid), certificate signature algorithm, and whether classical fallback occurred. A `--json` mode prints one stable line for CI/operator capture. It consumes the Task 11A `peerCertSigAlg()`/`fallbackUsed()` getters.

- [ ] **Step 1: Write the failing probe tier.** Use a local TLS fixture server or recorded transport; assert the exact output fields for a classical fallback and a PQ hybrid selection, both key=value and `--json`. Live endpoints are operator-only evidence, not a gate.
- [ ] **Step 2: Run RED.** Run `tier_tls_probe.sh`; expect missing app.
- [ ] **Step 3: Implement.** Reuse the existing TLS client and time gate; enable `offer_pq`; never print secrets; print exact values `group=x25519mlkem768|secp256r1mlkem768|classical`, `version=TLS1.3|TLS1.2`, `cert_sig=mldsa44|mldsa65|mldsa87|slhdsa-sha2-128s|slhdsa-sha2-128f|slhdsa-sha2-192s|slhdsa-sha2-192f|slhdsa-sha2-256s|slhdsa-sha2-256f|slhdsa-shake-128s|slhdsa-shake-128f|slhdsa-shake-192s|slhdsa-shake-192f|slhdsa-shake-256s|slhdsa-shake-256f|ecdsa-p256|ecdsa-p384|rsa-pss|rsa-pkcs1`, `fallback=true|false`; emit the fixed JSON line without `std_json`.
- [ ] **Step 4: Run GREEN.** Run `tier_tls_probe.sh`; expect PASS. Build the Win9x no-CRT PE and run `bash scripts/win32_cross/check_win9x_imports.sh <exe> 9x`; existing TLS fixtures unchanged.
- [ ] **Step 5: Commit.** `git add examples/z98/z98tls`; `git commit -m "example(p5m4b): add TLS probe"`.

---

### Task 15: Post-review constant-collision fix and stack measurement

**Files:**
- Modify: `sf/src/std_mlkem.zig`, `sf/src/std_mldsa.zig`, `sf/src/std_slhdsa.zig`
- Modify: `examples/z98/z98tls/main.zig`, `examples/z98/z98tls/tests/make_fixture.zig`
- Modify: `examples/z98/z98tls/tests/tier_tls_probe.sh`
- Modify: `repro/mi_matrix/stdlib_mldsa_kat_xmod/main.zig`, `stdlib_slhdsa_kat_xmod/main.zig`
- Modify: `examples/compiler_defects.md`
- Modify: `README.md`, `STD_README.MD`, `docs/sf/QUICK_REF.md`, `release/seed/CHANGELOG.md`, `sf/docs/tech_docs/14_p5_tool_suite.md`
- Modify: `scripts/seed/archive_seed.sh`, `scripts/seed/build_from_seed.sh` seed comments
- Modify: `docs/superpowers/plans/2026-12-07-z98-p5-m4c-publish-apps-plan.md` M4C start seed v169 -> v170 and target freeze v170 -> v171 (base v170)
- No new fixture dirs; expected_dirs remains 427.

**Interfaces:**
- Rename every colliding module-top-level max constant to a unique prefix, at minimum `MLKEM_MAX_K`, `MLDSA_MAX_K`, `SLH_MAX_K`; update every use. This is the operator-approved workaround for the emitter's unqualified top-level name collision; each module must use its own true bound, including ML-DSA `MAX_K=8`.
- Remove the `std_slhdsa`-first import workaround from `z98tls` and `make_fixture`; document the compiler defect as **D38** in `examples/compiler_defects.md` with symptom, repro, root cause, impact, source workaround, and future compiler fix.
- Fix `sampleInBall`: copy the first 8 sign bytes before any XOF re-squeeze; never read sign bits from a re-filled block.
- Add import-order regressions to the existing fixtures: ML-DSA KAT imports `std_mlkem` before `std_mldsa`; SLH-DSA KAT imports `std_mldsa` before `std_slhdsa`; valid vectors must still pass without the workaround.
- Add a `-fsafe` build/replay run to `tier_tls_probe.sh`; keep the `-ffast` run as the supplemental regression.
- Record `-fstack-usage` maxima and run the local replay path under a 1 MB stack (`ulimit -s 1024` or equivalent). If the stack is not safe on the measured path, STOP before Task 16 and present exact frames.

- [x] **Step 1: Rename the constants and update all uses; remove the import-order workaround.** Add the D38 defect entry.
- [x] **Step 2: Fix `sampleInBall` sign-bit capture; add the two import-order regressions.**
- [x] **Step 3: Run focused ML-KEM/ML-DSA/SLH/TLS fixtures, the `-fsafe` app tier, and full 427 gate; no traps/panics.**
- [x] **Step 4: Measure emitted stack frames; run the local replay under a 1 MB stack; record exact results.**
- [x] **Step 5: Run safe/crosscheck/emit; rotate seed v170; update docs and the M4C start seed to v170.**
- [x] **Step 6: Commit.** `git add sf/src examples/z98/z98tls examples/compiler_defects.md repro/mi_matrix/stdlib_mldsa_kat_xmod repro/mi_matrix/stdlib_slhdsa_kat_xmod README.md STD_README.MD docs/sf/QUICK_REF.md release/seed/CHANGELOG.md sf/docs/tech_docs/14_p5_tool_suite.md scripts/seed docs/superpowers/plans/2026-12-07-z98-p5-m4c-publish-apps-plan.md release/seed`; `git commit -m "fix(p5m4b): resolve PQ constant collision and reseed v170"`.

---

### Task 16: Adapt tls_demo and build the W9x PQ kit

**Files:**
- Modify: `examples/z98/demo/tls_demo/main.zig`, `README.md`, `WIN98.md` (create if absent)
- Modify: `scripts/win32_cross/prepare_p5_m4_kit.sh`
- Modify: `lin_bin/README.md`, `lin_bin/cookbook.md`
- Create/refresh generated kit under `lin_bin/p5m4_kit` (git-ignored, source-only)

**Interfaces:**
- Adapt `tls_demo` to exercise the new PQ-capable `TlsConfig` fields without changing its default HTTPS behavior; support an explicit PQ/classical probe mode sufficient for a W9x smoke test. Use only the frozen stdlib APIs.
- Extend the kit generator to include `z98tls` and `tls_demo` with the correct KERNEL32/WSOCK32/CRT/no-CRT variants, app fixtures, and a short `cookbook` section for a W9x PQ probe.
- Build the kit from the v170 seed; verify all wrappers, logs, and no artifacts. OWC/MSVC/hardware remain operator gates; Wine evidence is not a substitute.

- [ ] **Step 1: Adapt `tls_demo` and add its tier/docs.**
- [ ] **Step 2: Extend the kit manifest/generator for `z98tls` and `tls_demo`; include fixtures and cookbook steps.**
- [ ] **Step 3: Build all wrappers from v170; run the available MinGW/Wine smoke gates.**
- [ ] **Step 4: Commit.** `git add examples/z98/demo/tls_demo scripts/win32_cross/prepare_p5_m4_kit.sh lin_bin/README.md lin_bin/cookbook.md`; `git commit -m "example(p5m4b): add PQ W9x kit"`.
