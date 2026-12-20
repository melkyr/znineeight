> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_x509_pq_xmod — PQ X.509 OIDs and SPKI

M4B Task 10A fixture for `sf/src/std_x509.zig`.

## Contract

Deterministic byte-exact stdout `x509 pq ok\n`, exit code 0. The fixture builds
minimal DER certificates at run time (no file I/O, no embedded certificate
corpus) and drives `x509Parse` / `x509VerifyChain`.

## OID provenance (pinned)

Source: NIST Computer Security Objects Register (CSOR) algorithm registration,
retrieved 2026-12-09 by the M4B preflight. The preflight page SHA-256 is
`c6a170d27d5e0a503a4a3a979f82f34fdfe201fc843b4bc9727fd5a2a7814646`.
Arc: `nistAlgorithms = 2.16.840.1.101.3.4`; `sigAlgs = { nistAlgorithms 3 }`.

PQ algorithm identifiers carry **no parameters** (no NULL, no absent-and-present
equivocation). The fixture rejects a present parameter as `Corrupt`.

| Algorithm | Dotted OID | DER content octets |
|---|---|---|
| ML-DSA-44 | `2.16.840.1.101.3.4.3.17` | `60 86 48 01 65 03 04 03 11` |
| ML-DSA-65 | `2.16.840.1.101.3.4.3.18` | `60 86 48 01 65 03 04 03 12` |
| ML-DSA-87 | `2.16.840.1.101.3.4.3.19` | `60 86 48 01 65 03 04 03 13` |
| SLH-DSA-SHA2-128s | `2.16.840.1.101.3.4.3.20` | `60 86 48 01 65 03 04 03 14` |
| SLH-DSA-SHA2-128f | `2.16.840.1.101.3.4.3.21` | `60 86 48 01 65 03 04 03 15` |
| SLH-DSA-SHA2-192s | `2.16.840.1.101.3.4.3.22` | `60 86 48 01 65 03 04 03 16` |
| SLH-DSA-SHA2-192f | `2.16.840.1.101.3.4.3.23` | `60 86 48 01 65 03 04 03 17` |
| SLH-DSA-SHA2-256s | `2.16.840.1.101.3.4.3.24` | `60 86 48 01 65 03 04 03 18` |
| SLH-DSA-SHA2-256f | `2.16.840.1.101.3.4.3.25` | `60 86 48 01 65 03 04 03 19` |
| SLH-DSA-SHAKE-128s | `2.16.840.1.101.3.4.3.26` | `60 86 48 01 65 03 04 03 1a` |
| SLH-DSA-SHAKE-128f | `2.16.840.1.101.3.4.3.27` | `60 86 48 01 65 03 04 03 1b` |
| SLH-DSA-SHAKE-192s | `2.16.840.1.101.3.4.3.28` | `60 86 48 01 65 03 04 03 1c` |
| SLH-DSA-SHAKE-192f | `2.16.840.1.101.3.4.3.29` | `60 86 48 01 65 03 04 03 1d` |
| SLH-DSA-SHAKE-256s | `2.16.840.1.101.3.4.3.30` | `60 86 48 01 65 03 04 03 1e` |
| SLH-DSA-SHAKE-256f | `2.16.840.1.101.3.4.3.31` | `60 86 48 01 65 03 04 03 1f` |

Public-key sizes are the FIPS 204/205 values already in `std_mldsa` /
`std_slhdsa` (ML-DSA 1312/1952/2592; SLH-DSA 32/48/64). The fixture uses
synthetic key octets of exactly those lengths.

## Coverage

- Every OID: `SigAlg` classification, matching `PkAlg` SPKI classification,
  non-empty subject/issuer/SPKI/signature spans, and `x509VerifyChain` dispatch.
- Dispatch proof: each leaf's issuer anchor is the same PQ SPKI and the
  signature is deliberately short. The PQ verifier is therefore entered and
  rejects the length as `BadSignature`; an unimplemented/misclassified algorithm
  would surface `UnsupportedAlgorithm`. The tree has no ML-DSA/SLH-DSA signer and
  the ACVP KATs sign fixed messages, not a TBSCertificate, so this band pins
  routing rather than a valid PQ certificate signature.
- Rejects: PQ signature AlgorithmIdentifier with a NULL parameter; PQ SPKI
  AlgorithmIdentifier with a NULL parameter; non-minimal PQ OID; key BIT STRING
  with unused bits set; truncated certificate.
- Unregistered CSOR sibling `2.16.840.1.101.3.4.3.99` and SHA-1
  `sha1WithRSAEncryption` stay `.unknown` and fail verification as
  `UnsupportedAlgorithm`.

Existing classical X.509 parse/verify fixtures remain unchanged and pass.
