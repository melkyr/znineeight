> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_mlkem_core_xmod

GREEN fixture for `sf/src/std_mlkem.zig` (Task 2, M4B PQ TLS plan). The module
is a PURE (no imports, no allocation, no errors) Z98 implementation of the
FIPS 203 ML-KEM algebra core: q=3329, n=256, the incomplete 7-layer NTT,
pointwise base multiplication, CBD sampling, SampleNTT rejection sampling,
compress/decompress, and the published Montgomery/Barrett constants.

Task 2 deliberately stops at the core. Keygen/encaps/decaps, the FO transform,
and the deterministic `d,z,m` KAT entry points are Task 3; the KEM KAT vectors
are added then. This fixture uses no committed KATs, only self-consistency
properties and a handful of externally generated expected values.

## Coverage

- **Parameters:** `mlkem512` / `mlkem768` / `mlkem1024` k, eta1, eta2, du, dv
  and exact ek/dk/ct sizes (`800/1632/768`, `1184/2400/1088`,
  `1568/3168/1568`). `@sizeOf(Poly) == 512`, `@sizeOf(u16) == 2`.
- **Constants:** `QINV=62209`, `QINV_SIGNED=-3327`, `MONT=-1044`,
  `R_MOD_Q=2285`, `BARRETT_V=20159`, `INV_NTT_SCALE=1441` (mont^2/128),
  `INV_128=3303`; selected published signed Montgomery `Zetas[]` entries;
  reference `barrettReduce` (with the published `+ (1<<25)` rounding) and
  `montgomeryReduce` on positive, negative, and boundary inputs.
- **NTT:** forward+inverse round-trip for each parameter set (three different
  deterministic polynomials). Because `invNtt` has the reference
  `invntt_tomont` semantics, the target is `f * R mod q`; plus an NTT-domain
  multiply checked against a schoolbook negacyclic convolution (`x^256 + 1`)
  to validate the Montgomery zeta table and basemul layout.
- **CBD:** eta=2 and eta=3 on all-zero and all-0xFF inputs (both sample to all
  zeros), plus a deterministic byte pattern with externally generated head and
  tail coefficients.
- **Uniform sampling (`parse`):** rejection over a 900-byte deterministic
  stream (55 rejected values, 156 groups consumed, 256 accepted), and a
  hand-crafted 6-byte stream proving `d1 >= q` is skipped while `d2` is still
  examined and the accepted values land in stream order.
- **Compress/decompress:** for d in {4,5,10,11}, `compress(decompress(y,d),d)
  == y` and `decompress(compress(x,d),d) == x` for every decompressed value
  (fixed points), range checks, and generated mid/high expected values.

## Expected-value provenance

All expected values were generated with an independent Python FIPS 203
reference implementation: the published signed Montgomery zetas
`17^BitRev7(i) * 2^16 mod q`, the `SamplePolyCBD_eta` bit-sum, the
`SampleNTT` 3-byte rejection rule, integer `Compress_d`/`Decompress_d`
rounding, and reference Montgomery/Barrett reductions (including the published
Barrett `+ (1<<25)` rounding). Binary values are computed at runtime where
practical; only small head/tail/consumed values are embedded.

RUNRC=0, stdout is byte-exact (`expected.txt`, `mlkem core ok`).
