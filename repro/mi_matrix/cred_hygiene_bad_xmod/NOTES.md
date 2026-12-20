> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# cred_hygiene_bad_xmod

Negative control for `scripts/check_credential_hygiene.sh`.

Run:

```sh
TARGET=repro/mi_matrix/cred_hygiene_bad_xmod \
  sh scripts/check_credential_hygiene.sh
```

Expected: `FAIL: credential-to-log calls` and exit 1. The program intentionally
passes credential identifiers (`password`, `api_key`) to `std.io.write`; it is
test-only and must never be copied into an app.

This fixture is off the stdlib pin (`scripts/stdlib/expected_dirs.txt`) but is
part of the corpus universe.
