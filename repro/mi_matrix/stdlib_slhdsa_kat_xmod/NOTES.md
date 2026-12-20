> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_slhdsa_kat_xmod

GREEN fixture for `sf/src/std_slhdsa.zig` (Task 8, M4B PQ TLS plan).

`std_slhdsa.slhdsaVerifyContext(p, pk, msg, ctx, sig)` and
`std_slhdsa.slhdsaVerify(p, pk, msg, sig)` implement FIPS 205 Algorithm 20 for
all twelve SHA2/SHAKE, 128/192/256, s/f sets. `slhdsaVerify` uses the empty
context; `slhdsaVerifyContext` encodes the FIPS 205 pure message
`M' = 0x00 || |ctx| || ctx || msg`. Both are deterministic, allocation-free,
and check `pk.len == 2n`, `sig.len == params.sig_bytes` and `|ctx| <= 255`
before any parsing. The FORS ADRS is set to `layer = 0`, the digest-selected
tree address, `type = FORS_TREE` and the digest-selected keypair/leaf address
before `forsPkFromSig`; the hypertree helper sets its own WOTS_HASH/TREE types
per layer. No signing path is added.

## Committed KAT subset

One NIST ACVP FIPS 205 `SLH-DSA-sigVer-FIPS205` external-pure AFT good vector
for every parameter set. Registry layout:
`input = pk || ctx_len(1) || ctx || message`, `expected = signature`.
The fixture unpacks each vector and checks:

- `slhdsaVerifyContext` accepts the good vector with its context.
- `slhdsaVerify` (empty context) accepts only the vectors whose ACVP context is
  empty; non-empty-context vectors are rejected.
- Flipped message, flipped pk, flipped signature and changed context are all
  rejected with `error.BadSignature`.
- For all twelve official parameter sets: signature one byte short/long, pk one
  byte short/long, context length 256, and a correct-length all-zero signature
  are rejected without a panic.

Selected test cases (all external/pure, passing):

| Set | tg | tc | msg | ctx | sig |
|---|---|---|---|---|---|
| SLH-DSA-SHA2-128s | 19 | 258 | 762 | 216 | 7856 |
| SLH-DSA-SHA2-128f | 1 | 1 | 3775 | 189 | 17088 |
| SLH-DSA-SHA2-192s | 21 | 288 | 1 | 74 | 16224 |
| SLH-DSA-SHA2-192f | 3 | 33 | 4815 | 42 | 35664 |
| SLH-DSA-SHA2-256s | 23 | 309 | 4364 | 104 | 29792 |
| SLH-DSA-SHA2-256f | 5 | 65 | 6477 | 0 | 49856 |
| SLH-DSA-SHAKE-128s | 25 | 337 | 6408 | 141 | 7856 |
| SLH-DSA-SHAKE-128f | 7 | 98 | 1 | 254 | 17088 |
| SLH-DSA-SHAKE-192s | 27 | 368 | 6119 | 250 | 16224 |
| SLH-DSA-SHAKE-192f | 9 | 120 | 6537 | 0 | 35664 |
| SLH-DSA-SHAKE-256s | 29 | 405 | 3999 | 183 | 29792 |
| SLH-DSA-SHAKE-256f | 11 | 148 | 321 | 24 | 49856 |

## Expected-value provenance

Small subset of the NIST ACVP-Server `SLH-DSA-sigVer-FIPS205` vector set; the
full corpus is not committed.

- Repository: `https://github.com/usnistgov/ACVP-Server`
- Revision: `c719d09ba78c58c8a2083f0967c23fafb2e088bc` (`v1.1.0.44`, per the
  M4B preflight; release `v1.1.0.43` = `975de31eb83d87039ec88934fdc47d8c312b892d`).
- Files:
  - `gen-val/json-files/SLH-DSA-sigVer-FIPS205/prompt.json`
    SHA-256 `42c00dcb860901b310ab6b3b3e25c6cb18d473306cb6a173a8675e93c88245ad`
  - `gen-val/json-files/SLH-DSA-sigVer-FIPS205/expectedResults.json`
    SHA-256 `f7a5744806df55bd603fbefc637f438756246f963cd5160c5596ec3c7919d3fe`
- Per-vector canonical-object SHA-256 (`json.dumps(test, sort_keys=True,
  separators=(',', ':'))`):
  - SHA2-128s tc 258: `c0cb277a7663166e335a5eaaeab1c6890a70123d7d01ca43c57b42b544900f09`
  - SHA2-128f tc 1: `08272318a4d83b54e54a233eaa16c3f25f00eefc01926dc22819b2b76206944c`
  - SHA2-192s tc 288: `0b0130022d5d61a49e52888005f8e003cd6a026a6ad05391843b3b9804fa49b1`
  - SHA2-192f tc 33: `bbe107802580d5f325efa7ded83634f4ee0fee428d90ab6f3947adbce9835b0d`
  - SHA2-256s tc 309: `22e1730af020bb5cdf2370906656b51b306c49e4569ca4728eb4eb9654117c14`
  - SHA2-256f tc 65: `3016f72b4a9ab4f5231cfeb224c826711df785c19bdf7bff01eb1e8af5f86ff9`
  - SHAKE-128s tc 337: `afec27bd1a18eb74be3c3365e1cb892beb4c6827c54cc0c2b08b09251bbcfbef`
  - SHAKE-128f tc 98: `df79bc709d85c4c3d59ee4d60a3029a1b2551705308d6a438ae6565b5940415a`
  - SHAKE-192s tc 368: `4c23000b237ed9c33788ebf54c1d7c618e9790d4f3363fb09e1dd6e7a3b5b65f`
  - SHAKE-192f tc 120: `c15b1ef76a1d9e6e0fa2dc30c01c0acda0c2720a51cddb743b8b5d82719f07e0`
  - SHAKE-256s tc 405: `b3a5a8edc57b0da165e3ab250b33c1a482d0dbaa5b18c078b45389e9af566e71`
  - SHAKE-256f tc 148: `4909535a8dc188c9629e2354e346c1a400e6e0d76490f80026786e081e2bfc04`

The vector bytes are stored as printable ASCII hex and decoded into raw `[N]u8`
globals by the existing `std_pq_test.hexDecode` runtime initializer, matching
the ML-KEM/ML-DSA convention and avoiding the emitter's C-string sanitizing of
control bytes.

RUNRC=0, stdout is byte-exact (`expected.txt`, `slhdsa kat ok`).
