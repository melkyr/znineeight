> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_slhdsa_core_xmod

GREEN fixture for `sf/src/std_slhdsa.zig` (Task 7, M4B PQ TLS plan). The
module is a PURE Z98 implementation of the FIPS 205 SLH-DSA core shared by
signing and verification:

- The complete FIPS 205 Table 2 parameter table for both families:
  `SLH-DSA-SHA2-128s/128f/192s/192f/256s/256f` and the twelve SHAKE
  counterparts. Each entry pins `(family, n, h, d, h'=hm, a, k, m, len,
  pk_bytes, sk_bytes, sig_bytes, category)`.
- 32-byte uncompressed `ADRS` for SHAKE and the 22-byte compressed `ADRSc`
  derived per FIPS 205 Section 11.2 Table 3 for SHA2.
- `PRF`, `F`, `H`, `T` and `H_msg` with the FIPS 205 Section 11 domain
  separation: SHA2 `PRF`/`F` use SHA-256 with `PK.seed || 0^(64-n)`; `H`/`T`
  use SHA-256 for category 1 and SHA-512 with `PK.seed || 0^(128-n)` for
  categories 3/5; `H_msg` is MGF1-SHA-256/SHA-512; SHAKE uses SHAKE256.
- WOTS+ chain (`wotsChain`), public-key generation (`wotsPkGen`), signature
  (`wotsSign`) and public-key recovery (`wotsPkFromSig`).
- FORS secret generation (`forsSkGen`), Merkle node (`forsNode`), signature
  (`forsSign`) and public-key recovery (`forsPkFromSig`).
- XMSS node (`xmssNode`), signature (`xmssSign`), public-key recovery
  (`xmssPkFromSig`), and hypertree signature/root/verify (`htSign`,
  `htCompute`, `htVerify`).

`slhdsaVerify` (top-level pure/external-pure entry point) is Task 8 and is not
present here.

## Coverage

- **Parameters:** exact FIPS 205 values for all twelve sets; structural
  invariants `h = d*h'`, `len = 2n+3`, `pk = 2n`, `sk = 4n`, and
  `sig = n*(1 + k*(a+1) + h + d*len)`; the first/last names in the
  compile-time table.
- **WOTS+ chain:** step-0 identity and the split property
  `chain(x, 0, 15) == chain(chain(x, 0, 7), 7, 8)` for SHA2 and SHAKE.
- **WOTS+:** `wotsPkGen` determinism; `wotsPkFromSig(wotsSign(msg))` recovers
  the generated public key for SHA2-128s/192f/256f and SHAKE-128s/192f/256f;
  a flipped message yields a different key.
- **FORS:** `forsNode` per-tree roots are deterministic; the full FORS public
  key `T(root_0 || ... || root_{k-1})` computed from `forsNode` equals
  `forsPkFromSig(forsSign(md))`, and a second digest recovers the same key.
  Covered with a tiny vector (`a=3, k=3`) for SHA2 and SHAKE and with the
  official SHA2-128f set.
- **XMSS:** `xmssPkFromSig(xmssSign(msg, leaf 0))` equals
  `xmssNode(0, h')` for the tiny SHA2/SHAKE vectors and SHA2-128f.
- **Hypertree:** `htCompute(htSign(msg))` equals a deterministic root, and
  `htVerify` accepts it. Flipped root, leaf index and message are rejected.
  Exercised with tiny SHA2/SHAKE vectors (`d=3, h'=3, a=3, k=3`).

The FORS/XMSS/hypertree round-trips use a tiny well-formed parameter vector so
the default `-fsafe` gate stays well inside its 120 s per-run limit; the large
official hypertrees are covered end-to-end by the Task 8 verify vectors in
`stdlib_slhdsa_kat_xmod`. The WOTS+ and parameter-table coverage uses the real
official sets.

## Expected-value provenance

This fixture commits no external KAT vectors; Task 8 adds FIPS 205 verify
vectors. Every check here is a structural or round-trip invariant that would
fail on an address-layout, hash-domain, checksum, tree-index or chaining
mistake. The parameter table is pinned against the FIPS 205 Table 2 values
already recorded in the M4B preflight document
(`docs/superpowers/specs/2026-12-07-z98-p5-m4b-preflight.md`).

RUNRC=0, stdout is byte-exact (`expected.txt`, `slhdsa core ok`).
