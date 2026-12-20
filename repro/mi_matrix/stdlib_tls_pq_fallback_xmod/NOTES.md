> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_tls_pq_fallback_xmod — classical fallback (Task 11A)

Deterministic stdout `tls pq fallback ok\n`, rc 0.

With `offer_pq=true`, `std_tls` emits both RFC 10024 hybrid key shares plus a
classical X25519 share. This fixture's synthetic TLS 1.3 server selects X25519:
the handshake completes, `fallbackUsed()` is true, and the PQ certificate /
CertificateVerify path still authenticates the peer.

Also checked:
- A TLS 1.2 ServerHello carrying the RFC 8446 downgrade sentinel aborts at
  ServerHello (`HandshakeFailed`).
- `offer_pq=false` emits no hybrid key shares, preserving the classical
  ClientHello family (the byte-exact classical fixtures remain unchanged).
