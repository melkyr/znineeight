> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_mldsa_core_xmod

GREEN fixture for `sf/src/std_mldsa.zig` (Task 5, M4B PQ TLS plan). The module
is a PURE Z98 implementation of the FIPS 204 ML-DSA algebra core shared by
signing and verification:

- `q = 8380417 = 2^23 - 2^13 + 1`, `n = 256`, `d = 13`, `zeta = 1753`,
  `256^-1 mod q = 8347681`.
- The full 8-layer NTT (len = 128, 64, ..., 1) and its inverse over the FIPS 204
  Appendix B `zetas[1..255]`; the inverse finishes with `256^-1 mod q`.
- Pointwise NTT multiplication and canonical polynomial add/sub.
- `Power2Round`, `Decompose`, `HighBits`, `LowBits`, `MakeHint`, `UseHint`.
- `HintBitUnpack` with the FIPS 204 Algorithm 21 malformed-input rejections.
- `polyChkNorm` for the verification infinity-norm bound.
- `MlDsaParams` for ML-DSA-44/65/87 (k, l, eta, tau, beta, gamma1, gamma2,
  omega, challenge bytes, public-key and signature sizes).

Sampling (`ExpandA`, `SampleInBall`), `pkDecode`/`sigDecode`, and
`mldsaVerify` are Task 6. The module imports `std_shake` for that follow-on
work; this fixture does not exercise hashing.

## Coverage

- **Parameters:** `Q == 8380417` and `Q == 2^23 - 2^13 + 1`; exact ML-DSA-44
  (`(4,4)`, eta 2, tau 39, beta 78, gamma1 2^17, gamma2 (q-1)/88, omega 80,
  c~ 32, pk 1312, sig 2420), ML-DSA-65 (`(6,5)`, eta 4, tau 49, beta 196,
  gamma1 2^19, gamma2 (q-1)/32, omega 55, c~ 48, pk 1952, sig 3309), and
  ML-DSA-87 (`(8,7)`, eta 2, tau 60, beta 120, gamma1 2^19, gamma2 (q-1)/32,
  omega 75, c~ 64, pk 2592, sig 4627).
- **Zetas:** every entry `zetas[k]`, k = 1..255, is recomputed in the fixture
  as `1753^BitRev8(k) mod q` and compared to the module table; `zetas[0] == 0`.
- **NTT:** forward+inverse round-trip is the identity for one deterministic
  polynomial per parameter set. A pointwise NTT product is checked against a
  schoolbook negacyclic convolution modulo `x^256 + 1`, which validates the
  zeta ordering and the transform direction.
- **Rounding:** `Power2Round` at 0, the `2^12`/`2^13` neighbourhood, a mid
  value, and the `q-1`/`q-2` top edge; `Decompose`/`HighBits`/`LowBits` at
  `0, gamma2-1, gamma2, gamma2+1, 2*gamma2-1, 2*gamma2, 2*gamma2+1`, the
  top `43`/`15` regions, and `q-1` (the `r1 = 0, r0 -= 1` special case) for
  both `gamma2 = (q-1)/88` and `(q-1)/32`.
- **Hints:** `UseHint` for h=0, positive and non-positive low bits, and the
  wrap for both `gamma2`; `MakeHint` small/large/boundary shifts.
- **Hint decoding:** a hand-built valid encoding (one poly empty, one with two
  strictly increasing indices, collective total 4) is unpacked and checked per
  polynomial; five malformed encodings are rejected: cumulative count above
  omega, decreasing cumulative count, non-increasing indices, a nonzero unused
  index byte, and a wrong encoded length.
- **Norm:** `polyChkNorm` accepts coefficients strictly inside the bound and
  rejects an exact-bound coefficient.

## Expected-value provenance

Rounding/hint expected values were generated with an independent Python FIPS
204 reference implementing Algorithms 35-40 exactly (`mod^+`, `mod^+/-`, the
`q-1` special case, and the `UseHint` modulo wrap). The NTT is self-validating
(zeta recomputation plus round-trip identity and a schoolbook convolution), so
no committed binary vectors are needed. `mldsa_hint` in the preflight probes
established that Z98 express-maps the `[N]u8` hint buffer (sliced before
indexing), `[N]i32` polynomials, q=8380417, and i64 products confined to
`mulModQ`.

RUNRC=0, stdout is byte-exact (`expected.txt`, `mldsa core ok`).
