> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_tls_large_chain_xmod — handshake reassembly bounds (Task 11B)

Deterministic stdout `tls large chain ok\n`, rc 0.

`TLS_HANDSHAKE_MAX` stays 65536. This fixture pins both sides of the bound with
real SLH-DSA-SHA2-128f certificates padded with an unknown X.509 extension
(ignored by `std_x509`), built by the shared `../stdlib_tls_hrr_xmod/fixture.zig`
helper. The handshake is synthetic: no network, no wall clock.

Certificates:
- near-limit accept: the padded DER is 65523 bytes, so the TLS 1.3 Certificate
  handshake message is exactly `4 + 9 + 65523 = 65536` bytes. It is split across
  several 16 KiB records, accepted, verified, and the handshake completes.
- over-limit reject: the padded DER is 70000 bytes (70013-byte message). The
  client rejects it with `RecordTooLarge` before certificate parsing.

The single-buffer reassembly path (`TlsSession.hs_buf`) and the per-record
`hs_len + plain_len` check are exercised by the multi-record near-limit chain.
The over-limit chain is sent as an `include_auth = false` flight (ServerHello,
EncryptedExtensions, Certificate) since the size error occurs on the handshake
header.

GREEN contract: stdout `tls large chain ok\n`, rc 0. Also passes the
default-mode `-fsafe` gate (`scripts/stdlib/run_crypto_safe.sh`).
