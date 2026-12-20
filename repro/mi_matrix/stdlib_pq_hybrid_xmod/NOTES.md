> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_pq_hybrid_xmod

GREEN fixture for the Task 4 RFC 10024 hybrid combiners in
`sf/src/std_pq_hybrid.zig` (M4B PQ TLS plan). The module consumes the pure
`std_mlkem` (ML-KEM-768), `std_ecc` (X25519, P-256 ECDH), and `std_rand`
primitives. It does not introduce a custom combiner: the shared secret is the
registered RFC 10024 concatenation in the group-defined order.

## Coverage

- Pinned codepoints: `X25519MLKEM768 = 0x11EC`, `SecP256r1MLKEM768 = 0x11EB`.
- Share/secret lengths: 1216/1120/64 and 1249/1153/64.
- Exact concatenation orders, asserted with distinct fill bytes so a reversal
  is loud:
  - X25519MLKEM768 client `ML-KEM ek(1184) || X25519(32)`, server
    `ML-KEM ct(1088) || X25519(32)`, secret `ML-KEM ss(32) || X25519 ss(32)`.
  - SecP256r1MLKEM768 client `P-256(65) || ML-KEM ek(1184)`, server
    `P-256(65) || ML-KEM ct(1088)`, secret `P-256 ss(32) || ML-KEM ss(32)`.
- Parse/layout round-trips for all four share layouts.
- Two derived transcript vectors (`std_pq_test.hybridKats()`):
  `x25519mlkem768-derived-transcript` and
  `secp256r1mlkem768-derived-transcript`.
- Full deterministic client/server exchange round-trips for both groups
  (`hybrid*ClientKeygen` / `hybrid*ServerExchange` / `hybrid*ClientFinish`);
  both sides must agree on the 64-byte secret.

## Vector provenance (DERIVED, not published)

RFC 10024 publishes no transcript test vectors (confirmed in the Task 0
preflight). The committed hybrid vectors are therefore local derivations:

- ML-KEM-768 `d || z` is the `mlkem768-keygen` ACVP input already committed in
  `std_pq_test.mlkemKats()`; `m` is the `mlkem768-encaps` ACVP input tail.
- X25519 uses the RFC 7748 §5.2 Alice/Bob scalars and public keys.
- P-256 uses `p256Generate` seeded with `0x5eed000000000001` /
  `0x5eed000000000002`, then cross-ECDH.
- `input` = `SHA3-256(client_share || server_share)` over the fixed local
  transcript; `expected` = the 64-byte hybrid secret in RFC 10024 order.
- The fixture recomputes both from the primitives (`std_mlkem`,
  `std_ecc`, `std_shake`) and compares to the committed registry bytes. These
  values are regression vectors, **not** claims of RFC-published vectors.

The ML-KEM component in the derived secret (first in X25519MLKEM768, second in
SecP256r1MLKEM768) is the same for both groups because both use the same fixed
`d || z || m`; the X25519/P-256 components are independently known/cross-checked.

## Constant-time / safety notes

- The module only copies fixed-size public share fields and calls the audited
  primitives; it contains no secret-dependent branch or index.
- X25519 rejects an all-zero result (`error.WeakPublicKey`); P-256 ECDH
  validates the generated scalar and the peer point, and rejects an all-zero
  output. No private key or shared secret is logged or printed.
- `-fsafe` runs the fixture in the default-mode harness.

## Commands

```
ZIG=/tmp/p5m4b_work/zig1_5_clean
cp sf/src/std*.zig /tmp/p5m4b_work/lib/
bash scripts/stdlib/run_fixtures.sh "$ZIG" repro/mi_matrix/stdlib_pq_hybrid_xmod
bash scripts/stdlib/run_crypto_safe.sh "$ZIG" repro/mi_matrix/stdlib_pq_hybrid_xmod
```

RED used a lib copy without `std_pq_hybrid.zig`; emit failed with
`error[3048]: could not resolve imported file 'std_pq_hybrid.zig'`.

RUNRC=0, stdout is byte-exact (`expected.txt`, `pq hybrid ok`).
