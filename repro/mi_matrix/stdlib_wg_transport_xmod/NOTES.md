# stdlib_wg_transport_xmod

GREEN fixture for `std_wireguard` transport (Phase 1 M6). Canned exchange and
transport vectors from the vendored `wireguard-lwip` reference pins the
transport record, session counters, replay window, timers, rekey continuity,
and CookieReply mac2 path. GREEN contract: byte-exact stdout
`wireguard transport ok\n`, RUNRC=0. Any mismatch or wrong action/error panics.

## Known `-fsafe` failure (out of scope)

This fixture traps (`SIGTRAP`, runner rc 133) under the compiler's default
`-fsafe` mode; it passes under `-ffast`. The trap reproduces on the pre-rename
baseline as well, so it is a pre-existing safe-mode failure in the fixture /
`std_wireguard` path, unrelated to the P5-M4B PQ seed v170 constant-collision
fix (Task 15).

Per the Task 15 operator ruling, this is **out of scope**: no library or
fixture code change is made here. It is excluded from the 41-dir crypto/TLS
`-fsafe` gate list used for Task 15 (the same exclusion as the M4B Task 13
safe set) and is recorded in the known safe-mode failure note in
`sf/docs/tech_docs/14_p5_tool_suite.md`. Do not treat this fixture as a
`-fsafe` gate until the underlying trap is diagnosed and fixed under a separate
task.

## Commands

```
ZIG=/tmp/p5m4b_work/zig1_5_clean
bash scripts/stdlib/run_fixtures.sh "$ZIG" repro/mi_matrix/stdlib_wg_transport_xmod
# -fsafe: traps (known, out of scope)
bash scripts/stdlib/run_crypto_safe.sh "$ZIG" repro/mi_matrix/stdlib_wg_transport_xmod
```

expected.txt = `wireguard transport ok`, expected.rc = `0`.
