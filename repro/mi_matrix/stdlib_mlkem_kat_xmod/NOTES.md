> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_mlkem_kat_xmod

GREEN fixture for the Task 3 ML-KEM KEM in `sf/src/std_mlkem.zig` (M4B PQ TLS
plan): FIPS 203 `ML-KEM.KeyGen`, `ML-KEM.Encaps`, `ML-KEM.Decaps`, the K-PKE
subroutines, the FO re-encrypt/compare, and implicit rejection. The module
imports only the pure `std_shake` and `std_rand` modules; the randomized public
wrappers take a caller-supplied `xoshiro256**` state.

## Coverage

- Deterministic KATs from `std_pq_test.mlkemKats()` (9 vectors, all three
  parameter sets):
  - keygen through `mlkemKeygenInternal(params, d, z, ek, dk)`;
  - encapsulation through `mlkemEncapsInternal(ek, m, ct, ss)`;
  - decapsulation through `mlkemDecapsInternal(dk, ct, ss)`.
- Exact sizes: ek 800/1184/1568, dk 1632/2400/3168, ct 768/1088/1568, ss 32;
  formulas `ek = 32*(12k+1)`, `dk = 768k+96`, `ct = 32*(du*k+dv)`.
- 1000 randomized public-API round-trips via `mlkemKeygen` / `mlkemEncaps` /
  `mlkemDecaps`, cycling all parameter sets, shared secrets must agree.
- Malformed-ciphertext implicit rejection for all three sets: one ciphertext
  byte is flipped (length unchanged); the returned secret must differ from the
  real one, equal `J(z || ct) = SHAKE256(z || ct, 32)` extracted from dk, and be
  deterministic. No panic/crash.

## Vector provenance

All vectors are a small subset of the NIST ACVP-Server ML-KEM FIPS 203 prompt /
expected result files. Full corpus is not committed.

- Repository: `https://github.com/usnistgov/ACVP-Server`
- Revision: `c719d09ba78c58c8a2083f0967c23fafb2e088bc` (current master /
  `v1.1.0.44` per the preflight doc; release `v1.1.0.43` is commit
  `975de31eb83d87039ec88934fdc47d8c312b892d`).
- License: NIST-developed software, public service; see the ACVP-Server README.

Downloaded files (SHA-256):

| File | SHA-256 |
| --- | --- |
| `gen-val/json-files/ML-KEM-keyGen-FIPS203/prompt.json` | `41fba17a98bd1f1964b0aadc5ea0c719a25c2a147a953a8671e55a5008363fec` |
| `gen-val/json-files/ML-KEM-keyGen-FIPS203/expectedResults.json` | `f88e02c023e01202529f4701fcfd81426ba6a074c0d2a64df044fbadf01e170f` |
| `gen-val/json-files/ML-KEM-encapDecap-FIPS203/prompt.json` | `ace9bd00814c71c9b1043438533c28c81f57b880d795ff1ab0d0b5a5edc2f29d` |
| `gen-val/json-files/ML-KEM-encapDecap-FIPS203/expectedResults.json` | `47709884b4d8b462f5fa7de8b5f88a06b9a774e223c55f32c004351c65fcf122` |

Selected vectors (`sha256(obj)` is SHA-256 of the canonical
`{"tgId":...,"prompt":<test>,"expected":<test>}` JSON with sorted keys):

| KAT name | file / tgId / tcId | in / out bytes | sha256(obj) |
| --- | --- | --- | --- |
| `mlkem512-keygen` | keyGen tg 1 tc 1 | 64 / 64 | `db2d53ef692da888e7f4410099400d17e3d9eb0e607ba51f1a5b53e2a6f06719` |
| `mlkem768-keygen` | keyGen tg 2 tc 26 | 64 / 64 | `8dfff659d0ef36add0b3e9722ea95bec11e82d15e9becc4933ce4f2983216a25` |
| `mlkem1024-keygen` | keyGen tg 3 tc 51 | 64 / 64 | `0914ff1914d77a5b6c775248432c1c68e82f2af355b664c7be540d63246a4ae0` |
| `mlkem512-encaps` | encapDecap tg 1 tc 1 | 832 / 800 | `bdc3f2729a3a51e90e82a65e347f8523f84f77cc774235e7af65fefbecd6bb6f` |
| `mlkem768-encaps` | encapDecap tg 2 tc 26 | 1216 / 1120 | `ca91c26f073c2a5117efb4141ef4701412f764fa405fce1f621cd3e4d6c04ade` |
| `mlkem1024-encaps` | encapDecap tg 3 tc 51 | 1600 / 1600 | `baef944b26d5c1ae6b524141d20a3ddcde678253e546e57d2b61615d776260f9` |
| `mlkem512-decaps` | encapDecap tg 4 tc 76 | 2400 / 32 | `9dca0eb63af34fabe43c9f8ea53c9b4168fad6c32cf756ec3321a7e2a55bb0bd` |
| `mlkem768-decaps` | encapDecap tg 5 tc 86 | 3488 / 32 | `bec6e7768d4a88268cf492d22e6384951444a201233d2011f4fb2c9be3cd3ea0` |
| `mlkem1024-decaps` | encapDecap tg 6 tc 96 | 4736 / 32 | `224666ea33f4f94cf0b75a130b1f64cd74be07f157a15d8277b028c3d4c2b690` |

Layout used by the fixture:

- keygen `input = d(32) || z(32)`; `expected = SHA3-256(ACVP ek) ||
  SHA3-256(ACVP dk)` (the full 10.7 KiB key pairs are committed as digests so
  the registry stays small; the fixture still runs keygen end-to-end and checks
  the exact ek/dk sizes and output commitments).
- encaps `input = ek(ek_bytes) || m(32)`; `expected = ct(ct_bytes) || ss(32)`.
- decaps `input = dk(dk_bytes) || ct(ct_bytes)`; `expected = ss(32)`.

The vectors are stored in `std_pq_test.mlkemKats()` as printable ASCII hex
string constants and decoded into raw `[_]u8` globals by a module initializer
(`hexDecode`). The `PqKat.input`/`expected` slices are raw bytes at runtime.
This avoids the emitter's C-string sanitizing of control bytes without a
30 KiB `0xNN` literal, and keeps the module pure (no imports, no allocation).

## Constant-time audit (preflight Section A, A1-A8)

Target: `mlkemDecapsInternal` and the FO path (`pkeDecrypt`, `pkeEncrypt`,
compare/select).

- A1 no secret branch: every `if` depends on public lengths, parameter set,
  loop state, or the modulus validity of the public encapsulation key
  (`that[i][j] >= Q`, SampleNTT rejection on public `rho`). No branch on `dk`
  secrets, `m'`, `r'`, `J(z||ct)`, or the shared secret.
- A2 no secret index: all subscripts are loop counters or public byte offsets;
  secret-key/ciphertext/message bytes are only read sequentially.
- A3 constant-time compare: decapsulation accumulates
  `diff |= cprime[i] ^ ct[i]` over the full ciphertext with no early exit; it
  does not use `std_mem.eqlU8`.
- A4 implicit rejection: the fallback key is selected branchlessly with an
  equality byte mask derived from `diff` (`nz = nz | (0 -% nz); eq = (nz>>7)^1;
  mask = 0 -% eq`). No early return before the compare (length mismatch is the
  only public early reject, and it outputs `J(z||ct)`).
- A5 full work on bad input: a same-length malformed ciphertext still runs
  decrypt, G, re-encrypt, and full compare before selecting.
- A6 compress/parse/sampling: fixed loop bounds; rejection sampling is driven
  by the public matrix XOF; message bit packing uses arithmetic select, no
  branch.
- A7 arithmetic: NTT/inverse NTT/basemul have fixed bounds and no early exit;
  no division/modulo by a secret (only constant divisors `Q` and `2^16`); the
  module is `-fsafe` clean on valid and malformed inputs.
- A8 no secret logging: `std_mlkem.zig` contains no `std.io`/`@panic`; the
  fixture prints only a fixed `mlkem kat ok`/`FAIL` string.

## Commands

```
ZIG=/tmp/p5m4b_work/zig1_5_clean
cp sf/src/std*.zig /tmp/p5m4b_work/lib/
bash scripts/stdlib/run_fixtures.sh "$ZIG" repro/mi_matrix/stdlib_mlkem_kat_xmod
bash scripts/stdlib/run_crypto_safe.sh "$ZIG" repro/mi_matrix/stdlib_mlkem_kat_xmod
```

RED used the Task 2 (`HEAD`) `std_mlkem.zig` in the lib copy; the fixture then
fails with `error[3060] no field or member function named 'mlkemKeygenInternal'
/ 'mlkemEncapsInternal' / 'mlkemDecapsInternal' / 'mlkemKeygen' /
'mlkemEncaps' / 'mlkemDecaps'`.

RUNRC=0, stdout is byte-exact (`expected.txt`, `mlkem kat ok`).
