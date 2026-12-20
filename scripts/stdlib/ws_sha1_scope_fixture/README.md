> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# ws_sha1_scope_fixture

Provenance: locally authored self-test fixtures for
`scripts/stdlib/check_ws_sha1_scope.sh` (binding S7/R9). No external code or
suite copied. `good` models the allowed std_ws -> std_crypto SHA-1 handshake
import with no SHA-1 in std_tls*; the `bad_*` dirs model rejected cases:
withdrawn std_sha1 module/import, local SHA-1 implementation, embedded SHA-1
constants, and std_tls SHA-1 use. Run `check_ws_sha1_scope.sh --self-test`.
