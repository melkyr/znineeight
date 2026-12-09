# z98tls — TLS capability probe

`z98tls.exe` connects to one HTTPS host with PQ offers enabled
(`offer_pq=true`) and reports the negotiated TLS facts. It is a no-CRT Win9x
console tool built from the M4B trusted-base stdlib (`std_tls`, `std_x509`,
`std_rootca`, `std_net`, `std_time_sync`). It never prints key material.

## Usage

```text
z98tls.exe --probe <host[:port]> [--port N] [--store <path>]
           [--clock <unix>] [--json]

z98tls.exe --probe <host> --replay <server.bin> --seed <u64>
           [--store <path>] [--clock <unix>] [--json]

z98tls.exe --probe <host> --seed <u64> --dump-hello <clienthello.bin>
```

- `--probe <host[:port]>` resolves and connects (default port 443) and runs
  one TLS 1.2/1.3 handshake. `--port` overrides the inline port.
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
arguments).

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

## Build note: std_slhdsa import order

The frozen compiler emits array sizes as references to unqualified module
constants. `std_mldsa`, `std_mlkem`, and `std_slhdsa` all declare `MAX_K`
(8, 4, 35). If another module is emitted first, `std_slhdsa` array bounds can
resolve to the smaller constants and verification fails. Importing
`std_slhdsa.zig` first (before `std_tls.zig`) pins `MAX_K=35` for SLH-DSA; the
other modules then receive oversized (safe) arrays. This is a workaround for a
pre-existing emitter collision, not a library change. `make_fixture.zig` uses
the same import order for the same reason.
