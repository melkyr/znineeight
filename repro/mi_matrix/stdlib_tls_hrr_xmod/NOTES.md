> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_tls_hrr_xmod — HelloRetryRequest (Task 11B)

Deterministic stdout `tls hrr ok\n`, rc 0.

The fixture drives the production client against a synthetic TLS 1.3 server
built in `fixture.zig` (no network, no wall clock). It first returns a
HelloRetryRequest for secp256r1 — a group that is in `supported_groups` but
absent from the first key_share — then completes the handshake after
ClientHello2 with a P-256 ECDH exchange, an SLH-DSA-SHA2-128f certificate,
and an SLH-DSA CertificateVerify (0x0912).

Coverage:
- RFC 8446 §4.1.3 magic-random HRR detection.
- Transcript replacement with `message_hash(ClientHello1)` under both the
  SHA-256 suite (0x1301) and the SHA-384 suite (0x1302); the server derives its
  handshake secrets and Finished over `message_hash || HRR || ClientHello2`,
  so an incorrect client transcript fails the server Finished check.
- ClientHello2 carries a single secp256r1 key share; the first ClientHello has
  no such share and differs from ClientHello2.
- Cookie extension: the HRR cookie extension_data is echoed verbatim in
  ClientHello2 (inner length and bytes checked).
- Second HRR aborts with `HandshakeFailed`.
- A retry for x25519 (already in the first key_share) aborts with
  `HandshakeFailed`; an unknown group is `UnsupportedGroup`.
- With `min_version = TLS 1.3` and `offer_pq = true` (`offer_12` false) the
  ClientHello omits secp256r1 from `supported_groups`; an HRR naming it is
  rejected with `UnsupportedGroup` and no ClientHello2 is emitted (the group
  predicate mirrors the wire advertisement exactly).
- A retry suite the client never advertised is `UnsupportedSuite`; an HRR with
  an unexpected or duplicate extension aborts with `HandshakeFailed`.
- The ServerHello after an HRR must keep the HRR-selected suite; switching to a
  different (even offered) suite aborts with `HandshakeFailed`.
- The whole HRR + server flight is delivered one byte at a time in the SHA-384
  scenario (record reassembly / ClientHello fragmentation on the receive side).
- `g_session` reports TLS 1.3, the negotiated suite, the retry group, and the
  SLH-DSA CertificateVerify scheme.

GREEN contract: stdout `tls hrr ok\n`, rc 0. Also passes the default-mode
`-fsafe` gate (`scripts/stdlib/run_crypto_safe.sh`).
