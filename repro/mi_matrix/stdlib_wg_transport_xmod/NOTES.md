> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_wg_transport_xmod

GREEN fixture for `std_wireguard` transport (Phase 1 M6). Canned exchange and
transport vectors from the vendored `wireguard-lwip` reference pins the
transport record, session counters, replay window, timers, rekey continuity,
and CookieReply mac2 path. GREEN contract: byte-exact stdout
`wireguard transport ok\n`, RUNRC=0. Any mismatch or wrong action/error panics.

## Commands

```
ZIG=/tmp/p5m4c_work/zig1_5_clean
bash scripts/stdlib/run_fixtures.sh "$ZIG" repro/mi_matrix/stdlib_wg_transport_xmod
# -fsafe: passes (masked replay rotate / rotl32)
bash scripts/stdlib/run_crypto_safe.sh "$ZIG" repro/mi_matrix/stdlib_wg_transport_xmod
```

expected.txt = `wireguard transport ok`, expected.rc = `0`.
