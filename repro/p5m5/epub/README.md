> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# p5m5 supplemental corpus — epub

Provenance: **locally authored** design/fuzz notes and entry-point mapping for
the P5M5 `std_epub` work. No W3C/xmltest/Autobahn/litmus or other third-party
suite files are vendored here (operator ruling G1/G2); external suites are
supplied by the operator through `Z98_XMLTEST_DIR`, `Z98_AUTOBAHN_DIR`, and
`Z98_LITMUS_DIR` / `Z98_LITMUS_URL` for
`scripts/stdlib/run_external_conformance.sh`.

Primary deterministic fixtures remain under
`repro/mi_matrix/stdlib_epub_*_xmod/` (pinned in
`scripts/stdlib/expected_dirs.txt`); this directory is supplemental only and
does not replace plan fixture scope. Fuzz drivers/corpus live under
`repro/p5m5/fuzz/epub/` where applicable; perf drivers live under
`repro/p5m5/perf/`.
