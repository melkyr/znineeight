> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_mldsa_kat_xmod

GREEN fixture for the Task 6 ML-DSA verification in `sf/src/std_mldsa.zig`
(M4B PQ TLS plan): FIPS 204 `ML-DSA.Verify` for all three parameter sets
(ML-DSA-44/65/87), deterministic verify only, with parameter-set lengths checked
before any public-key or signature parsing.

## Coverage

- NIST ACVP FIPS 204 `sigVer`, external-pure AFT vectors from
  `std_pq_test.mldsaKats()` (6 total, one passing and one failing per set):
  - ML-DSA-44: tg 1 tc 3 (pass), tg 1 tc 12 (fail)
  - ML-DSA-65: tg 3 tc 32 (pass), tg 3 tc 33 (fail)
  - ML-DSA-87: tg 5 tc 63 (pass), tg 5 tc 66 (fail)
- Exact public-key sizes 1312/1952/2592 and signature sizes 2420/3309/4627.
- Derived negative coverage from every passing vector:
  - wrong message (first message byte flipped);
  - wrong public key (first `rho` byte flipped);
  - wrong context (first context byte flipped) and an empty-context call through
    `mldsaVerify` (all committed pass vectors use a non-empty context);
  - malformed signature: flipped challenge `c~`, flipped first `z` byte, and a
    hint cumulative count of 0xFF (must fail hint decoding);
  - length rejection: public key one byte short/long and signature one byte
    short/long, all before parsing.

Every rejected case must return `error.BadSignature` without a panic. The
fixture prints only the fixed `mldsa kat ok`/`FAIL` string.

## Registry layout

`std_pq_test.mldsaKats()` stores external-pure ACVP vectors as:

- `input = pk(pk_bytes) || ctx_len(1) || ctx || message`
- `expected = signature(sig_bytes)`

The binary vectors are stored as printable ASCII hex string constants and
decoded into raw `[N]u8` globals by a module initializer (`hexDecode`), matching
the ML-KEM registry. This avoids the emitter's C-string sanitizing of control
bytes and keeps `std_pq_test` pure.

## Vector provenance

Small subset of the NIST ACVP-Server ML-DSA FIPS 204 `sigVer` prompt / expected
result files. The full ACVP corpus is **not** committed.

- Repository: `https://github.com/usnistgov/ACVP-Server`
- Revision: `c719d09ba78c58c8a2083f0967c23fafb2e088bc` (current master /
  `v1.1.0.44`; the preflight doc also records release `v1.1.0.43` as commit
  `975de31eb83d87039ec88934fdc47d8c312b892d`).
- License: NIST-developed software, public service; see the ACVP-Server README.

Downloaded files (SHA-256):

| File | SHA-256 |
| --- | --- |
| `gen-val/json-files/ML-DSA-sigVer-FIPS204/prompt.json` | `c079f98addbde09bb8a577fa37683fa592a32e82ea116f1de21c91eda8c8c9bb` |
| `gen-val/json-files/ML-DSA-sigVer-FIPS204/expectedResults.json` | `09404115e6ae01df4d7da39d26923f5e7d0f4f4aa8337968e06151ec322e4013` |

Selected vectors (`sha256(obj)` is SHA-256 of the canonical
`{"tgId":...,"prompt":<test>,"expected":<test>}` JSON with sorted keys):

| KAT name | group / tcId | context / message bytes | sha256(obj) |
| --- | --- | --- | --- |
| `mldsa44-acvp-good` | tg 1 tc 3 | 255 / 1268 | `0ca9e6be0b6ae66722f0ccd21a07ee35f41c95e95cb9dbb1327b177da73ba487` |
| `mldsa44-acvp-bad` | tg 1 tc 12 | 183 / 1 | `2a1282ec2f270fd77656ec143ec062b8645e4855e925ae6ee2f53c95cbf382f6` |
| `mldsa65-acvp-good` | tg 3 tc 32 | 217 / 1 | `ae07396cde96a9caead182d1d5c24dcf774fae90033305c665dd3c1842adf8b8` |
| `mldsa65-acvp-bad` | tg 3 tc 33 | 233 / 163 | `2a7223a43d3c4dd541372b28b6189ffff78106ccf285708c8f0c9066647d4d9f` |
| `mldsa87-acvp-good` | tg 5 tc 63 | 116 / 7096 | `66e2e730d4751e0a30030a11d3a974f66e02851faf34635a5cbe671767544a07` |
| `mldsa87-acvp-bad` | tg 5 tc 66 | 13 / 1 | `a85851e86ac5b930e5e087f00d5ed7470170f11da651bd01317e4e488ce38555` |

## FIPS 204 verify path

- `tr = SHAKE256(pk, 64)`; `M' = 0x00 || |ctx| || ctx || msg`;
  `mu = SHAKE256(tr || M', 64)`.
- `ExpandA`: SHAKE128(`rho || j || i`) rejection sampling; the result is
  already an NTT-domain polynomial (FIPS 204 `RejNTTPoly`), so it is used
  without a second forward NTT.
- Public key: `rho` + 10-bit `t1`; `t1` is shifted by `2^d` and NTT'd.
- Signature: challenge `c~` (32/48/64 B), 18/20-bit `z` (centred and checked
  against `gamma1 - beta`), then the `omega + k` hint bytes decoded by the
  Task 5 `hintBitUnpack`.
- Compute `w = Az - c*t1*2^d`, apply `UseHint`, pack `w1`, and require
  `c~ == SHAKE256(mu || w1Encode(w1), |c~|)`.
- `mldsaVerify(params, pk, msg, sig)` uses an empty context;
  `mldsaVerifyContext(params, pk, msg, ctx, sig)` passes the ACVP context.

## Constant-time checklist notes (preflight Section B)

- B1 public-only inputs; no secret-key path; deterministic, no rejection loop.
- B2 lengths are compared with `pk_bytes`/`sig_bytes` before any indexing, and
  the derived short/long cases are exercised.
- B3 `hintBitUnpack` validates count bounds, strict index ordering, and unused
  index bytes before indexing; the 0xFF cumulative-count case is exercised.
- B4 fixed NTT/rounding/expansion bounds; only public parse/shape failures
  return early.
- B5 64-bit products stay inside `mulModQ`; the default `-fsafe` run is clean.
- B6 wrong message/key/context, malformed signature, and bad lengths all return
  `error.BadSignature` without a panic.

## Commands

```
ZIG=/tmp/p5m4b_work/zig1_5_clean
cp sf/src/std*.zig /tmp/p5m4b_work/lib/
bash scripts/stdlib/run_fixtures.sh "$ZIG" repro/mi_matrix/stdlib_mldsa_kat_xmod
bash scripts/stdlib/run_crypto_safe.sh "$ZIG" repro/mi_matrix/stdlib_mldsa_kat_xmod
```

RED used the Task 5 `std_mldsa.zig` in the lib copy with the new registry and
fixture; the fixture then failed with
`error[3060]: no field or member function named 'mldsaVerifyContext'` /
`'mldsaVerify'`.

GREEN: focused fixture PASS; safe (`-fsafe`) PASS; existing
`stdlib_mldsa_core_xmod`, `stdlib_mlkem_kat_xmod`, and
`stdlib_shake_kat_xmod` regressions PASS (4 PASS / 0 FAIL over 4 dirs).

RUNRC=0, stdout is byte-exact (`expected.txt`, `mldsa kat ok`).
