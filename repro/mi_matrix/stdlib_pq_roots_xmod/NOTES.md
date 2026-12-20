> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_pq_roots_xmod — PQ test roots (Task 12)

Deterministic stdout (see `expected.txt`), exit code 0. The fixture reads
`pqTestBundle()` / `pqTestAnchorCount()` directly from `std_pq_test`; the
shipped classical `bundle()` (55,710 B, 118 anchors) and `anchorCount()` are
unchanged.

## Provenance / external signer

- The PQ test root is a **test-only** SLH-DSA-SHA2-128f identity derived from
  fixed seeds (`sk_seed = 0x11..0x20`, `pk_seed = 0x40..0x4f`). It is not a
  production trust anchor and `std_pq_test`/`std_rootca` make no production PQ
  root claim.
- `pqTestBundle()` is a pinned `Z98CA100` trust-store vector generated once
  from that identity's subject DER, SPKI DER and 2024-01-01..2030-01-01
  validity. The full root certificate signature is not needed because the
  trust-store format pins subject/SPKI/validity only.
- The leaf certificate is assembled by this fixture at run time and signed by
  the same test root using the fixture-local FIPS 205 SLH-DSA signer (the tree
  ships verifiers, not a production signer). The fixture first re-derives the
  root public key from the fixed seeds and asserts it byte-matches the SPKI in
  the committed bundle, so the bundle cannot drift from the test key.

## Coverage

- PQ test chain: leaf -> pinned PQ root anchor verifies at 2027-01-15.
- Bad PQ signature: a bit-flipped leaf signature returns `BadSignature`.
- Wrong root: the same leaf against the classical 118-anchor store returns
  `UnknownIssuer`.
- Classical chain: committed ECDSA leaf -> intermediate -> root verifies under
  an anchor parsed from the committed ECDSA root certificate.
- Classical invariants: `bundle().len == 55710`, `anchorCount() == 118`, and
  the loaded classical store has 118 anchors.
- Hybrid local handshake: X25519MLKEM768 and SecP256r1MLKEM768 client/server
  exchanges agree on the 64-byte secret.
- `std_pq_test` KAT accessors are non-empty and deterministic (16/9/6/12/2).
- RFC 8446 downgrade sentinel helper accepts only the exact 8-byte marker.
