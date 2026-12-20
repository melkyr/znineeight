> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_tls13_aes256_xmod

Task 9B fixture: TLS 1.3 `TLS_AES_256_GCM_SHA384` (0x1302) client handshake with
the suite-generic SHA-384 key schedule, AES-256-GCM record protection, and a
48-byte transcript hash / CertificateVerify content hash.

## Capture

`data.zig` was generated with `/tmp/t9b_cap/gen.zig`, a thin client built
against this `std_tls.zig`, connecting to a local OpenSSL 3.0.22 server:

```text
$ openssl s_server -accept <port> -tls1_3 \
    -ciphersuites TLS_AES_256_GCM_SHA384 \
    -cert examples/z98/demo/tls_demo/tests/certs/localhost.pem \
    -key  examples/z98/demo/tls_demo/tests/certs/localhost.key \
    -www -quiet -naccept 1 -keylogfile keylog.txt
$ gen <port> examples/z98/demo/tls_demo/tests/certs/store.bin > data.zig
```

The server certificate is RSA (signed by the committed `Z98 M4 Test Root`), so
the CertificateVerify scheme is RSA-PSS-SHA384 (0x0805). Client seed is
`0x0123456789abcdef`, `now_unix = 1893456000` (2030, inside the committed cert
window), hostname `localhost`.

Pinned lengths: `server_raw=5893`, `client_hello=145`, `client_flight=74`,
`app_plain=3967`, `cert_verify_len=260` (CertificateVerify body).

The four traffic secrets in `data.zig` were compared byte-for-byte against the
OpenSSL key log (all four matched exactly), which independently validates the
SHA-384 early/handshake/master schedule, `HKDF-Expand-Label`, traffic-secret
derivation, and the AES-256 record key/IV expansion.

## Asserts

- negotiated suite is `CipherSuite.tls13_aes_256_gcm_sha384` (0x1302)
- `suiteHashLen == 48`, `suiteKeyLen == 32`, `suiteFixedIvLen == 12`
- `peer_cert_verify_len == 260` (CertificateVerify content used a 48-byte hash)
- exact ClientHello (offers 0x1302 only when `offer_aes256=true`, three 1.3
  suites) and exact client Finished flight bytes
- exact early/handshake/master + four traffic secrets (all 48 bytes) and the
  client/server record keys (32) and IVs (12)
- exact server application plaintext
- `offer_aes256=false` regression: the 1.3-only ClientHello still offers exactly
  the two original 1.3 suites and never offers 0x1302
- `offer_aes256=false` with a server that selects 0x1302 fails closed at the
  ServerHello with `UnsupportedSuite`

## GREEN contract

stdout `tls 1.3 aes256 handshake ok\n`, rc 0.
