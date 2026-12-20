> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_tls_tofu_xmod — TLS TOFU trust (P5-M4D Task 6)

Deterministic stdout `tls tofu ok\n`, rc 0.

Uses the shared synthetic TLS 1.3 server fixture
(`../stdlib_tls_hrr_xmod/fixture.zig`) and the captured RSA transcript from
`../stdlib_tls13_auth_xmod/rsa_pss_data.zig` with an **empty trust store**.

Coverage under `TlsConfig.trust_mode = .tofu`:

- fresh `tlsInit` reports `tlsPeerFingerprintSha256 == false`,
  `tlsPeerNotAfter == 0`, and `peer_cert_valid == false`;
- a valid leaf/CertificateVerify completes TLS 1.3 without any trust anchor;
- the reported fingerprint equals SHA-256 of the leaf DER, `peer_cert_valid`
  is true, and `tlsPeerNotAfter` equals the leaf `notAfter` (2030-01-01);
- a second peer certificate (captured RSA transcript) reports a different
  fingerprint, so callers can detect a pin mismatch;
- an expired leaf still completes under `.tofu`; `tlsPeerNotAfter` is in the
  past so the caller can warn and continue explicitly;
- a re-sealed PKCS#1 v1.5 CertificateVerify transcript still fails closed
  (`error.HandshakeFailed`), proving TOFU replaces chain trust but never key
  possession; the leaf was still parsed and its fingerprint recorded.

The synthetic leaf is signed by the key carried in its own SPKI and the store
is empty (no anchor). No peer DER is exposed or stored by the fixture.
