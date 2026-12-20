> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# cred_hygiene_good_xmod

Positive control for `scripts/check_credential_hygiene.sh`.

Run:

```sh
TARGET=repro/mi_matrix/cred_hygiene_good_xmod \
  sh scripts/check_credential_hygiene.sh
```

Expected: `CREDENTIAL HYGIENE OK`, exit 0. The help text is a string literal
(help text is exempt) and `flood_tokens` is the IRC flood counter, not a
credential. The fixture also runs as a normal native program.

This fixture is off the stdlib pin (`scripts/stdlib/expected_dirs.txt`) but is
part of the corpus universe.
