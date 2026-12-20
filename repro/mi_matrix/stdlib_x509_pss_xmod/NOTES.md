> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_x509_pss_xmod — RSA-PSS certificate parameters

M4B Task 10B fixture for `sf/src/std_x509.zig`.

## Contract

Deterministic byte-exact stdout `x509 pss ok\n`, exit code 0. The fixture parses
committed DER certificates (`certs_data.zig`), builds a pinned §5.5 trust store
from each root certificate at run time, and drives `x509Parse` /
`x509VerifyChain`. Synthetic minimal certificates cover parameter shapes that
OpenSSL will not emit.

## Certificate provenance

Generated once with host OpenSSL 3.0.22 (25 Aug 2026), 2048-bit RSA, validity
2026-12-09..2036-12-06. The fixture clock is fixed at 2027-01-15T08:00:00Z
(`1800000000`), inside every certificate. Files in `certs_data.zig`:

| Symbol | Signature | Notes |
|---|---|---|
| `root_der` | id-RSASSA-PSS SHA-256 | RSA `rsaEncryption` SPKI; self-signed trust anchor |
| `pssroot_der` | id-RSASSA-PSS SHA-256 | RSA-PSS key; SPKI algorithm is `id-RSASSA-PSS` |
| `leaf256_der` | id-RSASSA-PSS SHA-256 | saltLength 32 |
| `leaf384_der` | id-RSASSA-PSS SHA-384 | saltLength 48 |
| `leaf512_der` | id-RSASSA-PSS SHA-512 | saltLength 64 |
| `leaf_mgfbad_der` | id-RSASSA-PSS SHA-256 | MGF1 uses SHA-384 |
| `leaf_salt20_der` | id-RSASSA-PSS SHA-256 | saltLength 20 |
| `leaf_sha1_der` | id-RSASSA-PSS SHA-1 defaults | empty params SEQUENCE |
| `leaf_pkcs1_der` | sha256WithRSAEncryption | unchanged PKCS#1 v1.5 path |
| `pssleaf256_der` | id-RSASSA-PSS SHA-256 | leaf under the `id-RSASSA-PSS` anchor |

Representative commands (all were run in one scratch directory; the committed
DER bytes are embedded verbatim):

```sh
openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:2048 -out root.key
openssl req -new -x509 -key root.key -subj '/CN=pss-root.example.test' \
  -days 3650 -sha256 -addext 'basicConstraints=critical,CA:TRUE' \
  -sigopt rsa_padding_mode:pss -sigopt rsa_pss_saltlen:digest -out root.pem
openssl genpkey -algorithm RSA-PSS -pkeyopt rsa_keygen_bits:2048 -out pssroot.key
openssl req -new -x509 -key pssroot.key -subj '/CN=pss-pssroot.example.test' \
  -days 3650 -sha256 -addext 'basicConstraints=critical,CA:TRUE' \
  -sigopt rsa_padding_mode:pss -sigopt rsa_pss_saltlen:digest -out pssroot.pem
openssl x509 -req -in leaf.csr -CA root.pem -CAkey root.key \
  -days 3650 -extfile ext.cnf -sha256 \
  -sigopt rsa_padding_mode:pss -sigopt rsa_pss_saltlen:digest -out leaf256.pem
# leaf384/leaf512 vary -sha256/-sha384/-sha512.
# leaf_mgfbad adds -sigopt rsa_mgf1_md:sha384.
# leaf_salt20 uses -sigopt rsa_pss_saltlen:20.
# leaf_sha1 uses -sha1 (OpenSSL emits the RFC 4055 SHA-1 defaults).
# pssleaf256 is signed by pssroot.pem/pssroot.key.
openssl x509 -in X.pem -outform DER -out X.der
```

`leaf_mgfbad.pem` and `leaf_salt20.pem` do not verify under OpenSSL's default
RSA-PSS policy check, which is intentional: they are parameter-policy negatives.

## Policy pinned by this fixture

- The signature `AlgorithmIdentifier` must contain a params SEQUENCE. Entirely
  absent parameters are `Corrupt` (`id-RSASSA-PSS` with no params is the SHA-1
  default, which is out of policy).
- `hashAlgorithm` absent defaults to SHA-1 -> `.unsupported`.
- `maskGenAlgorithm` must be MGF1; its hash must equal the message hash.
- Supported message hashes are SHA-256/384/512. The baseline salt length is the
  message digest length (RFC 4055 §3.1); other salt lengths are an explicit
  `UnsupportedAlgorithm`.
- `trailerField` defaults to 1; any other value is an explicit
  `UnsupportedAlgorithm`.
- Inner (TBS) and outer PSS parameters must normalize equal, otherwise
  `Corrupt`.
- `id-RSASSA-PSS` SPKI is accepted as an RSA key (its restriction parameters do
  not change verification here).

## Coverage

- Good PSS chains: SHA-256/384/512, all verifying with `rsaVerifyPss`.
- Corrupted PSS signature -> `BadSignature`.
- MGF1 hash != message hash, saltLength != digest, SHA-1 defaults -> explicit
  `UnsupportedAlgorithm`.
- Leaf under an `id-RSASSA-PSS` SPKI anchor -> valid chain.
- Existing PKCS#1 v1.5 chain -> still valid.
- Synthetic certificates: absent PSS params -> `Corrupt`; inner/outer params
  mismatch -> `Corrupt`; `trailerField = 2` parses but verification returns
  `UnsupportedAlgorithm`.

Existing X.509 parse/verify and TLS chain fixtures remain unchanged and pass.
