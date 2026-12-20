> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# z98tls — TLS capability probe

`z98tls.exe` connects to one TLS host with PQ offers enabled
(`offer_pq=true`, `offer_aes256=false`) and reports the negotiated TLS facts.
It is a no-CRT Win9x console tool built from the M4B trusted-base stdlib
(`std_tls`, `std_x509`, `std_rootca`, `std_net`, `std_time_sync`). It never
prints key material.

## Usage

```text
z98tls.exe --probe <host[:port]> [--port N] [--store <path>]
           [--clock <unix>] [--trust=ca|tofu] [--json]

z98tls.exe --probe <host> --replay <server.bin> --seed <u64>
           [--store <path>] [--clock <unix>] [--trust=ca|tofu] [--json]

z98tls.exe --probe <host> --seed <u64> --dump-hello <clienthello.bin>
```

`--trust=ca|tofu` may also precede the host (`--probe --trust=tofu <host>`).

- `--probe <host[:port]>` resolves and connects (default port 443) and runs
  one TLS 1.2/1.3 handshake. `--port` overrides the inline port.
- `--trust=ca|tofu` selects trust validation: `ca` (default) verifies the
  chain, hostname, and validity through the trust store; `tofu` skips chain
  trust (an empty/unrelated store is allowed) while still parsing the leaf and
  verifying CertificateVerify/key possession. There is no pin store in this
  probe.
- `--store <path>` loads a Z98CA100 trust bundle. Without it the shipped
  `std_rootca` classical bundle is used.
- `--clock <unix>` supplies the trusted UTC time for certificate validity.
  Without it the tool uses the wall clock when `std_rootca.timeGate` accepts
  it, else the existing `std_time_sync` SNTP ensure path.
- `--json` prints exactly one fixed pre-escaped JSON object instead of the
  four key=value lines. It is built with direct writes; no `std_json`.
- `--replay <server.bin>` is the recorded-transport test path: the app still
  builds the real ClientHello (same host, `--seed`, `offer_pq=true`) but reads
  the server flight from a file rather than a socket.
- `--dump-hello <file>` writes that same ClientHello and exits, so the fixture
  recorder can build a matching recorded flight.

## Output

Key=value mode (one line each, in this order):

```text
version=TLS1.3          # TLS1.3 | TLS1.2
group=x25519mlkem768    # x25519mlkem768 | secp256r1mlkem768 | classical
cert_sig=slhdsa-sha2-128f
fallback=false
```

`cert_sig` is the peer authentication scheme from
`std_tls.peerCertSigAlg()` (TLS 1.3 CertificateVerify or TLS 1.2
ServerKeyExchange). One of:

```text
mldsa44 mldsa65 mldsa87
slhdsa-sha2-128s slhdsa-sha2-128f slhdsa-sha2-192s slhdsa-sha2-192f
slhdsa-sha2-256s slhdsa-sha2-256f
slhdsa-shake-128s slhdsa-shake-128f slhdsa-shake-192s slhdsa-shake-192f
slhdsa-shake-256s slhdsa-shake-256f
ecdsa-p256 ecdsa-p384 rsa-pss rsa-pkcs1
```

`fallback=true` means `std_tls.fallbackUsed()` observed `offer_pq=true` while
the server selected a classical group. `--json` emits the same values as:

```json
{"version":"TLS1.3","group":"x25519mlkem768","cert_sig":"slhdsa-sha2-128f","fallback":false}
```

Exit codes: `0` success; `1` failure, with `cert: <Reason>` for certificate
problems or `tls: <Name>` for arguments/TLS/network (`tls: BadArgs` for bad
arguments). When the peer sent a TLS alert, failure diagnostics append the
`std_tls.tlsLastAlert`/`tlsAlertText` fields on the same line:

```text
tls: HandshakeFailed alert=certificate_required level=2 code=116 flight=3
```

A server that requires a client certificate and rejects the empty client
`Certificate` reports the named `certificate_required` alert.

## Fixtures and the focused gate

`tests/fixtures/` contains recorded local-server flights, not live captures:

- `server_classical.bin` — TLS 1.3, server selects X25519 while `offer_pq=true`
  (classical fallback), authenticates with a test-only SLH-DSA-SHA2-128f
  CertificateVerify.
- `server_pq.bin` — TLS 1.3, server selects X25519MLKEM768.
- `ca_store.bin` — the matching one-anchor Z98CA100 trust store.

The flights are built by `tests/make_fixture.zig` from the deterministic
ClientHello (`--dump-hello`, seed `305419896`, host `pq.test`) using the shared
Task 11A `pq_fixture` helper. The server RNG seed is fixed, so regeneration is
byte-for-byte stable. There is no production PQ signer; only the test-only
SLH-DSA identity exists.

Run the focused tier (native recorded-transport probe, fixture provenance,
no-CRT Win9x build, and import gate):

```sh
ZIG=/tmp/p5m4b_work/zig1_5_clean \
  sh examples/z98/z98tls/tests/tier_tls_probe.sh
```

Live endpoints are operator-only evidence, never a gate.

## Build note: PQ module constants (D38)

The frozen compiler resolves unqualified top-level constants by first match
across the import graph, so same-spelled constants in different modules can
collide (compiler defect **D38**). The std modules now use unique-prefixed
constants — `MLKEM_MAX_K = 4`, `MLKEM_Q = 3329`, `MLDSA_MAX_K = 8`, and
`SLH_MAX_K = 35` — so every module gets its true bound in any import order.
The former `std_slhdsa`-first workaround is no longer needed or used.
