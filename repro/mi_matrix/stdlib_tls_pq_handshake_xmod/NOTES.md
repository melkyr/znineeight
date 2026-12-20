> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_tls_pq_handshake_xmod — PQ TLS negotiation (Task 11A)

Deterministic stdout `tls pq handshake ok\n`, rc 0.

The fixture builds the TLS 1.3 server flight in `pq_fixture.zig` (no network,
no external server). The certificate and issuer identity is a test-only
SLH-DSA-SHA2-128f key derived from fixed seeds; the leaf certificate carries a
CSOR SLH-DSA-SHA2-128f SPKI and is signed by the same key. The CertificateVerify
signature is produced by the fixture's test-only FIPS 205 signer built from the
public `std_slhdsa` helpers. Production `std_tls` only verifies.

Coverage:
- X25519MLKEM768 (0x11EC): 1216-byte client share, 1120-byte server share.
- SecP256r1MLKEM768 (0x11EB): 1249-byte client share, 1153-byte server share.
- PQ CertificateVerify scheme 0x0912 (SLH-DSA-SHA2-128f); getters report the
  scheme and no fallback.
- Every ML-DSA (0x0904..0x0906) and SLH-DSA (0x0911..0x091C) codepoint is
  offered and routed; schemes not matching the leaf key fail closed with
  `UnsupportedAlgorithm`. An unassigned 0x0907 also fails closed.
- Short ML-KEM ciphertext / short P-256 share / all-zero X25519 share /
  off-curve P-256 point are rejected.
- Ten certificate entries (over the `x509.MAX_CHAIN + 1` certificate-list
  storage) are rejected with `ChainTooLong`.
