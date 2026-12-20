> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# p5m5 fuzz corpus — epub

Provenance: **locally authored** deterministic LCG seed corpus (fixed PRNG
seed in `main.zig`) plus the text seeds in `seeds.list` in this directory.
No external fuzz suite, mutation tool, or third-party corpus files are copied
or vendored.

Run via `scripts/stdlib/p5m5_fuzz.sh epub` (10000 seeds under `-fsafe`;
pass = no trap/crash, exit 0). This supplemental corpus does not replace the
pinned `repro/mi_matrix/stdlib_*_xmod` fixtures.
