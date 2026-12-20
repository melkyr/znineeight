> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_aes256gcm_xmod

GREEN fixture for `sf/src/std_cipher.zig` AES-256/AES-256-GCM and
`sf/src/std_crypto.zig` HMAC-SHA384/HKDF-SHA384 (Task 9A, M4B PQ TLS plan).

## AES-256 block

FIPS-197 Appendix C.3 AES-256 single-block KAT:

- key `000102...1e1f`, plaintext `00112233445566778899aabbccddeeff`
- ciphertext `8ea2b7ca516745bfeafc49904b496089`

## AES-256-GCM

Canonical GCM spec test cases 13-16 (AES-256; McGrew/Viega GCM
`gcmEncryptExtIV256` forms, also used by NIST CAVP):

| case | PT | AD | tag |
|---|---|---|---|
| 13 | empty | empty | `530f8afbc74536b9a963b4f1c4cb738b` |
| 14 | 16 zero | empty | `d0d1c8a799996bf0265b98b5d48ab919` |
| 15 | 64 | empty | `b094dac5d93471bdec1a502270e3cc6c` |
| 16 | 60 | 20 | `76fc6ece0f4e1768cddf8853bb2d551b` |

All four ciphertexts/tags were independently re-derived with the OpenSSL
`aes-256-ecb` block primitive plus a separate GHASH/CTR computation. The
fixture also checks a flipped tag returns `error.AuthenticationFailed` and a
ct/pt length mismatch returns `error.Corrupt`.

## HMAC-SHA384

RFC 4231 cases 1-4, 6 and 7 (48-byte output; case 5 is omitted because RFC
4231 publishes only its 128-bit truncation). Both the one-shot and the
`HmacSha384` streaming (7-byte chunks) forms are checked.

## HKDF-SHA384

RFC 5869 defines the extract/expand construction but publishes published
SHA-384 vectors only for SHA-256/SHA-1. This fixture applies the RFC 5869
A.1-A.3 input triples to SHA-384:

- A.1: salt `000102...0c`, IKM `0b` x22, info `f0f1...f9`, L=42
- A.2: salt `60...af`, IKM `00...4f`, info `b0...ff`, L=82
- A.3: empty salt, IKM `0b` x22, empty info, L=42

The expected 48-byte PRK values and OKM values were computed with an
independent Python `hmac`/`hashlib.sha384` implementation of RFC 5869 (the same
oracle used to confirm the RFC 4231 HMAC outputs). The fixture also checks
`hkdfExpandSha384` returns `error.Corrupt` for an output longer than
`255 * 48` bytes.

## GREEN contract

Deterministic byte-exact stdout `cipher aes256gcm sha384 ok\n`, exit rc 0.
