> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# Example Metrics: Runtime and Compiler Peak RSS (0.30.0, seed v183)

Measurement date: 2026-12-20. Host: Linux 32-bit builds, seed v183 compiler
`f6f7fc8adecc6c38802e2acfa04000aa`. Peak RSS is GNU `/usr/bin/time -v`
"Maximum resident set size (kbytes)".

Two separate measurements are recorded:

1. **Runtime RSS** — the compiled example or deterministic smoke/test driver
   executing. Windows-only entries run under Wine/Xvfb and include Wine loader
   overhead. Reproduce with `scripts/examples/measure_examples.sh`; temporary
   logs from this run are under `/tmp/readme_rss/`.
2. **Compile RSS** — the `zig1` compiler process emitting C89 for the example's
   primary entry (`-fsafe --dump-c89 --output-dir <fresh>`, canonical `-osl` or
   `-osw` target). No gcc/link/runtime work is included. Three sequential runs
   with fresh output directories; table records median. Reproduce with
   `scripts/examples/measure_compile_rss.sh`; logs are under
   `/tmp/z98_compile_rss/`.

Runtime notes:
- `wireguard_demo` runtime was measured on its offline config-error path because
  kernel WireGuard (`ip`/`wg`) is not installed on this host.
- `z98drop` does not self-exit; its runtime value is a 3-second Wine timeout run.
- `z98clip` was measured on its default-off startup path.
- `mud_server` was driven with `demo/canonical_feed.txt` over a 4-second server
  lifetime.
- `tls_demo` was measured against the local `https_echo.py` fixture server.
- `lisp_interpreter` (legacy variant) built and ran on this seed; its historical
  `NOTES.md` records an old broken status.

## Runtime execution peak RSS

| Example | Runtime entry / mode | Peak RSS (KiB) | rc | Notes |
|---|---|---:|---:|---|
| days_in_month | main, no args | 1,020 | 0 | native |
| fibonacci | main, no args | 984 | 0 | native |
| func_ptr_return | `func_ptr_return.zig`, no args | 1,024 | 0 | native |
| game_of_life | `main_lin.zig`, no args | 1,848 | 0 | native, 100 generations |
| heapsort | main, no args | 1,120 | 0 | native |
| hello | main, no args | 1,128 | 0 | native |
| json_parser | main, cwd example, `test.json` | 1,260 | 0 | native |
| json_parser_upgraded | main, cwd example, `test.json` | 1,408 | 0 | native |
| json_parser_workaround | main, cwd example, `test.json` | 1,268 | 0 | native |
| lisp_interpreter | main, EOF stdin | 5,232 | 0 | legacy variant |
| lisp_interpreter_adv | main, EOF stdin | 5,224 | 0 | advanced variant |
| lisp_interpreter_curr | main, EOF stdin | 1,156 | 0 | current variant |
| lisp_interpreter_upgraded | main, EOF stdin | 1,240 | 0 | upgraded variant |
| lzw | main, stdin `c\nBANANA` | 1,176 | 0 | native |
| mandelbrot | `mandelbrot.zig`, no args | 1,128 | 0 | native |
| prime | main, no args | 1,016 | 0 | native |
| quicksort | `quicksort.zig`, no args | 1,032 | 0 | native |
| sort_strings | `sort_strings.zig`, no args | 976 | 0 | native |
| tco_defer | main, no args | 1,028 | 0 | native |
| tco_factorial | main, no args | 976 | 0 | native |
| tco_return_try | main, no args | 1,008 | 0 | native |
| rogue_mud | main, stdin `demo/canonical_feed.txt` | 1,268 | 0 | native |
| rogue_mud_upgraded | main, stdin `demo/demo_feed.txt` | 1,136 | 0 | native |
| mud_server | main, timed 4s server + canonical feed | 1,388 | 0 | timeout exit |
| demo/tls_demo | main POST to local `https_echo.py` | 3,108 | 0 | local TLS fixture |
| demo/wireguard_demo | main config-error smoke (`wg.conf`) | 1,464 | 1 | kernel WireGuard unavailable |
| undersanded | `undtool_native.zig --test-rules` | 1,900 | 0 | native Linux gate runner |
| gfx_demo | Wine, `--smoke 30 --dump-grid` | 11,524 | 0 | Wine |
| qrtool | main `HELLO hello.bmp` | 992 | 0 | native |
| z9dbg | `dbg_test.zig coff .` | 1,492 | 0 | native test driver |
| z9edit | `errtab_test.zig`, no args | 1,004 | 0 | native core driver |
| z9gb | main `--headless --frames 2 --fb-out` | 2,908 | 0 | native |
| z9git | main `clone .../packed_repo DIR` | 3,368 | 0 | native local repo |
| z9play | main `--info short.ogg` | 1,464 | 0 | native |
| z9torr | `testdata/ratelimit_test.zig` | 992 | 0 | native module harness |
| z9zstddecomp | main `plain.zst OUT` | 1,284 | 0 | native |
| z98arch | `arch_test.zig FIXTURES CASE` | 2,132 | 0 | native recorded transport |
| z98clip | Wine, default-off `resident.ini` | 13,792 | 0 | Wine |
| z98dav | `dav_test.zig FIXTURES` | 3,204 | 0 | native recorded transport |
| z98drop | Wine, 3s timeout with `resident.ini` | 17,240 | 124 | Wine server timeout |
| z98epub | `epub_test.zig FIXTURES` | 6,360 | 0 | native |
| z98feed | `feed_test.zig FIXTURES` | 5,660 | 0 | native recorded transport |
| z98gem | Wine, `gem_replay.zig --test-events` | 14,832 | 0 | Wine replay |
| z98irc | Wine, `z98irc_replay.zig --test-events` | 18,280 | 0 | Wine replay |
| z98print | Wine, `z98print_harness.zig --test-events` | 16,100 | 0 | Wine replay |
| z98res | Wine, `--self-test` | 13,524 | 0 | Wine |
| z98shot | Wine, `--out pnm_out --pnm sample.ppm` | 13,016 | 0 | Wine |
| z98sky | `sky_test.zig FIXTURES CASE` | 2,808 | 0 | native recorded transport |
| z98time | main `--status` with floor=0 | 1,412 | 0 | native |
| z98tls | main replay `server_classical.bin` | 2,824 | 0 | native replay |
| z98up | `up_test.zig FIXTURES CASE` | 3,716 | 0 | native recorded transport |
| z98view | `budget_test.zig`, no args | 23,928 | 0 | native driver |
| z98wall | `cache_test.zig selftest CASE` | 2,080 | 0 | native driver |
| z98zip | main `list good.zip` | 1,264 | 0 | native |

## Compiler emission peak RSS

Primary entry per example (Linux `-osl` unless listed as Windows `-osw` below;
classic alternate entries: `func_ptr_return.zig`, `game_of_life/main_lin.zig`,
`mandelbrot.zig`, `quicksort.zig`, `sort_strings.zig`). `-osw` entries:
`gfx_demo`, `undersanded`, `z98clip`, `z98drop`, `z98gem`, `z98irc`, `z98print`,
`z98res`, `z98shot`, `z98view`, `z98wall`, `z9edit`.

| Example | Compile entry | Target | Peak RSS (KiB) | rc |
|---|---|---|---:|---:|
| days_in_month | `days_in_month/main.zig` | `-osl` | 10,124 | 0 |
| tls_demo | `demo/tls_demo/main.zig` | `-osl` | 13,900 | 0 |
| wireguard_demo | `demo/wireguard_demo/main.zig` | `-osl` | 12,036 | 0 |
| fibonacci | `fibonacci/main.zig` | `-osl` | 10,244 | 0 |
| func_ptr_return | `func_ptr_return/func_ptr_return.zig` | `-osl` | 10,164 | 0 |
| game_of_life | `game_of_life/main_lin.zig` | `-osl` | 10,260 | 0 |
| gfx_demo | `gfx_demo/main.zig` | `-osw` | 7,320 | 0 |
| heapsort | `heapsort/main.zig` | `-osl` | 10,144 | 0 |
| hello | `hello/main.zig` | `-osl` | 10,224 | 0 |
| json_parser | `json_parser/main.zig` | `-osl` | 10,320 | 0 |
| json_parser_upgraded | `json_parser_upgraded/main.zig` | `-osl` | 10,204 | 0 |
| json_parser_workaround | `json_parser_workaround/main.zig` | `-osl` | 10,288 | 0 |
| lisp_interpreter | `lisp_interpreter/main.zig` | `-osl` | 10,252 | 0 |
| lisp_interpreter_adv | `lisp_interpreter_adv/main.zig` | `-osl` | 10,432 | 0 |
| lisp_interpreter_curr | `lisp_interpreter_curr/main.zig` | `-osl` | 10,456 | 0 |
| lisp_interpreter_upgraded | `lisp_interpreter_upgraded/main.zig` | `-osl` | 10,788 | 0 |
| lzw | `lzw/main.zig` | `-osl` | 5,332 | 0 |
| mandelbrot | `mandelbrot/mandelbrot.zig` | `-osl` | 10,216 | 0 |
| mud_server | `mud_server/main.zig` | `-osl` | 12,492 | 0 |
| prime | `prime/main.zig` | `-osl` | 10,308 | 0 |
| qrtool | `qrtool/main.zig` | `-osl` | 10,332 | 0 |
| quicksort | `quicksort/quicksort.zig` | `-osl` | 10,112 | 0 |
| rogue_mud | `rogue_mud/main.zig` | `-osl` | 14,832 | 0 |
| rogue_mud_upgraded | `rogue_mud_upgraded/main.zig` | `-osl` | 11,368 | 0 |
| sort_strings | `sort_strings/sort_strings.zig` | `-osl` | 10,208 | 0 |
| tco_defer | `tco_defer/main.zig` | `-osl` | 10,188 | 0 |
| tco_factorial | `tco_factorial/main.zig` | `-osl` | 10,008 | 0 |
| tco_return_try | `tco_return_try/main.zig` | `-osl` | 10,140 | 0 |
| undersanded | `undersanded/main.zig` | `-osw` | 16,104 | 0 |
| z98arch | `z98arch/main.zig` | `-osl` | 34,664 | 0 |
| z98clip | `z98clip/main.zig` | `-osw` | 30,396 | 0 |
| z98dav | `z98dav/main.zig` | `-osl` | 29,892 | 0 |
| z98drop | `z98drop/main.zig` | `-osw` | 31,920 | 0 |
| z98epub | `z98epub/main.zig` | `-osl` | 15,252 | 0 |
| z98feed | `z98feed/main.zig` | `-osl` | 29,988 | 0 |
| z98gem | `z98gem/main.zig` | `-osw` | 25,636 | 0 |
| z98irc | `z98irc/main.zig` | `-osw` | 46,188 | 0 |
| z98print | `z98print/main.zig` | `-osw` | 42,288 | 0 |
| z98res | `z98res/main.zig` | `-osw` | 21,544 | 0 |
| z98shot | `z98shot/main.zig` | `-osw` | 11,216 | 0 |
| z98sky | `z98sky/main.zig` | `-osl` | 34,112 | 0 |
| z98time | `z98time/main.zig` | `-osl` | 11,264 | 0 |
| z98tls | `z98tls/main.zig` | `-osl` | 34,828 | 0 |
| z98up | `z98up/main.zig` | `-osl` | 34,164 | 0 |
| z98view | `z98view/main.zig` | `-osw` | 13,660 | 0 |
| z98wall | `z98wall/main.zig` | `-osw` | 43,276 | 0 |
| z98zip | `z98zip/main.zig` | `-osl` | 11,196 | 0 |
| z9dbg | `z9dbg/main.zig` | `-osl` | 10,912 | 0 |
| z9edit | `z9edit/main.zig` | `-osw` | 7,772 | 0 |
| z9gb | `z9gb/main.zig` | `-osl` | 10,484 | 0 |
| z9git | `z9git/main.zig` | `-osl` | 42,228 | 0 |
| z9play | `z9play/main.zig` | `-osl` | 11,448 | 0 |
| z9torr | `z9torr/main.zig` | `-osl` | 32,240 | 0 |
| z9zstddecomp | `z9zstddecomp/main.zig` | `-osl` | 6,468 | 0 |
