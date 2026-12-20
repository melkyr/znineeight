# Z98 — pronounced "zetta ninety-eight"

> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

Z98 is a self-hosted compiler for a concrete subset of Zig that emits portable
ANSI C89. It started as a C++98 bootstrap compiler (`zig0`) and is now `zig1`:
written in Z98, rebuilt from a committed seed, and self-compiling to a
byte-identical fixed point.

Current release: **0.30.0 "Ethylenediaminetetraacetic Acid (EDTA)"** (2026-12-20),
seed **v183**.

## Quick start

Build the compiler from the committed seed, then compile and run an example:

```sh
bash scripts/seed/build_from_seed.sh release/seed/zig1-seed.tgz /tmp/z98
Z=/tmp/z98/zig1_5_clean

mkdir -p /tmp/z98_hello
"$Z" -fsafe -o /tmp/z98_hello examples/z98/hello/main.zig
sh /tmp/z98_hello/build_target.sh linux /tmp/z98_hello/hello
/tmp/z98_hello/hello
```

Target selection: `-osl` (32-bit Linux, default) or `-osw` (Windows 9x/NT);
`-fsafe` is the default checked mode, `-ffast` disables runtime checks.
Seed v183 fixed point: `f6f7fc8adecc6c38802e2acfa04000aa`. More commands and
gate recipes are in [docs/sf/QUICK_REF.md](docs/sf/QUICK_REF.md).

## Compiler capabilities

- **Language:** multi-module imports, slices, optionals, error unions, tagged
  unions, `defer`/`errdefer`, tail-call optimization, `switch` captures/ranges,
  function pointers, `export fn`/`export var`, C interop, and compile-time
  introspection builtins. The authoritative semantics are in the
  [Z98 Language Specification](docs/reference/Language_Spec_Z98.md).
- **Target:** 32-bit C89 output with emitted `build_target.sh` recipes for Linux
  and Windows/Win9x; deterministic output and fixed-point self-compilation.
- **Runtime/model:** arena-based allocation, caller-driven cooperative
  coroutines (`std.async`), checked/`fast` runtime modes, and spill/memory
  controls (`-s0`..`-s6`, `-mm<size>`).
- **Tooling:** seed build/rotation scripts, corpus classification, stdlib
  fixtures/crosscheck/binding gates, strict-C89 gates, and per-app test tiers.

## Standard library

The library is concrete (no generics or allocator interfaces) and lives in
`sf/src/`: **130 files** = `std.zig` + **129 `std_*.zig`**.

- **17 re-exports via `@import("std")`:**
  `io`, `fmt`, `arena`, `str`, `mem`, `math`, `debug`, `net`, `async`, `bits`,
  `os`, `time`, `page`, `gpa`, `pool`, `buf`, `fold`.
- **94 public/core modules imported by path:** core/I/O/math/text (`std_file`,
  `std_stdin`, `std_endian`, `std_parse`, `std_path83`, `std_state`, `std_heap`,
  `std_map`, `std_sort`, `std_rand`, `std_num`, `std_noise`, `std_pathfind`,
  `std_physics`, `std_hex`, `std_base64`, `std_utf8`, `std_stream`,
  `std_audio`, `std_audio_core`); crypto/TLS/networking (`std_crypto`,
  `std_cipher`, `std_rsa`, `std_ecc`, `std_asn1`, `std_x509`, `std_rootca`,
  `std_tls`, `std_tls_io`, `std_http`, `std_http1`, `std_http2`,
  `std_http2_io`, `std_hpack`, `std_multipart`, `std_upload`, `std_ws`,
  `std_dav`, `std_gemini`, `std_irc`, `std_ipp`, `std_ps`, `std_pwg`,
  `std_sntp`, `std_time_sync`, `std_wireguard`, `std_tcpip`, `std_wsa_async`);
  codecs/formats (`std_deflate`, `std_zstd`, `std_zip`, `std_image`, `std_png`,
  `std_pngenc`, `std_jpeg`, `std_gif`, `std_tga`, `std_bmp`, `std_pnm`,
  `std_fft`, `std_lz4`, `std_rle`, `std_json`, `std_jsonw`, `std_bencode`,
  `std_hpa`, `std_shake`, `std_slhdsa`, `std_mldsa`, `std_mlkem`,
  `std_pq_hybrid`, `std_pq_test`, `std_xml`, `std_flow`, `std_html`,
  `std_rss`, `std_epub`); UI/GFX/tools (`std_ui`, `std_ui_keys`, `std_gfx`,
  `std_gfx_px`, `std_gfx_px_core`, `std_font8x16`, `std_gdi_capture`,
  `std_ddraw`, `std_dinput`, `std_dsound`, `std_win32_base`, `std_win32_gdi`,
  `std_win32_shell`, `std_shell`, `std_shell_clip`, `std_resident`, `std_qr`).
- **17 private PAL companions + 1 internal data module** (`std_rootca_data`).
- Full guide and API conventions: [STD_README.MD](STD_README.MD); per-domain
  docs live in [sf/docs/std_lib/](sf/docs/std_lib/).

## Examples

All paths below are under `examples/z98/`. **RSS (KiB)** is the runtime maximum
resident set size of the deterministic example/driver execution (`†` = Wine-hosted
Windows build, includes Wine overhead; `‡` = offline config-error path).
**Compile RSS (KiB)** is the peak RSS of the `zig1` compiler process emitting that
example's primary entry (`-fsafe --dump-c89 --output-dir`, no gcc/link/runtime).
Measurements are from the 32-bit Linux host with seed v183. Full commands and
notes are in [docs/development/example-rss.md](docs/development/example-rss.md).

### Language and classic examples

| Example | What it does | Features exercised | RSS (KiB) | Compile RSS (KiB) |
|---|---|---|---:|---:|
| `days_in_month` | Days in each month of a leap year | `switch` expressions, loops, `@intCast`, printing | 1,020 | 10,124 |
| `fibonacci` | Recursive Fibonacci (`55`) | recursion, arithmetic, `std.io` | 984 | 10,244 |
| `func_ptr_return` | Functions returning/invoking function pointers | function pointers, indirect calls | 1,024 | 10,164 |
| `game_of_life` | Conway's Game of Life console run | tagged unions, switch captures, control flow, platform roots | 1,848 | 10,260 |
| `heapsort` | In-place heapsort of fixed array | arrays, loops, swaps, printing | 1,120 | 10,144 |
| `hello` | Modular Hello World | multi-module imports, strings, print helper | 1,128 | 10,224 |
| `json_parser` | Parses bundled JSON and pretty-prints it | optionals, error unions, tagged unions, arenas | 1,260 | 10,320 |
| `json_parser_upgraded` | Upgraded JSON parser variant | tagged unions, optionals, errors, explicit arena module | 1,408 | 10,204 |
| `json_parser_workaround` | JSON variant with tagged-union print workaround | arena, optionals, error handling, value printing | 1,268 | 10,288 |
| `lisp_interpreter` | Minimal Lisp REPL | tagged values, interning, dual arenas, builtins | 5,232 | 10,252 |
| `lisp_interpreter_adv` | Advanced Lisp REPL with deep copy | permanent/temp arenas, deep-copy, parser/evaluator | 5,224 | 10,432 |
| `lisp_interpreter_curr` | Stable Lisp interpreter with TCO | TCO eval loop, tagged unions, arenas | 1,156 | 10,456 |
| `lisp_interpreter_upgraded` | Upgraded Lisp with observable builtin demo | new builtins, TCO, arenas, golden feeds | 1,240 | 10,788 |
| `lzw` | LZW compressor/decompressor demo | multi-module errors, slices, `defer`, C stdio interop | 1,176 | 5,332 |
| `mandelbrot` | ASCII Mandelbrot renderer | `f64` math, nested loops, fixed arrays, casts | 1,128 | 10,216 |
| `prime` | Prints primes up to ten | loops, conditionals, modulo, `@intCast` | 1,016 | 10,308 |
| `quicksort` | Quicksort with comparator functions | function-pointer parameters, many-item pointers, recursion | 1,032 | 10,112 |
| `rogue_mud` | Roguelike MUD stress test | BSP maps, A*, labeled loops, captures, networking, persistence | 1,268 | 14,832 |
| `rogue_mud_upgraded` | Upgraded roguelike with demo/net variant | export symbols, net variant, BSP, A*, coroutines | 1,136 | 11,368 |
| `sort_strings` | Sorts strings via multi-level pointers | multi-level pointers, string literals, insertion sort | 976 | 10,208 |
| `tco_defer` | Tail recursion with `defer` (100k deep) | TCO, `defer`, deep recursion | 1,028 | 10,188 |
| `tco_factorial` | Tail-recursive factorial accumulator | TCO, wrapping multiply, deep recursion | 976 | 10,008 |
| `tco_return_try` | Tail recursion in error-union function | TCO, error unions/`try`, deep recursion | 1,008 | 10,140 |

### Networking demos

| Example | What it does | Features exercised | RSS (KiB) | Compile RSS (KiB) |
|---|---|---|---:|---:|
| `mud_server` | Non-blocking telnet MUD server | `std_net` sockets/select, coroutine per client, line buffering | 1,388 | 12,492 |
| `demo/tls_demo` | HTTPS GET/POST TLS client demo | TLS 1.2/1.3, X.509/pinned trust, POST, PQ/AES options | 3,108 | 13,900 |
| `demo/wireguard_demo` | Userspace TCP/IP over WireGuard tunnel to MUD | NoiseIK WireGuard, `std_tcpip`, coroutines, resource metrics | 1,464‡ | 12,036 |

### Applications and tools

| Example | What it does | Features exercised | RSS (KiB) | Compile RSS (KiB) |
|---|---|---|---:|---:|
| `undersanded` | Win9x expedition/combat game + Linux gate runner | cell+px art, audio, saves/data, simulation/replay, assets, UI/goldens | 1,900 | 16,104 |
| `gfx_demo` | `std_gfx` window/backend demo with grid dump | DirectDraw7/GDI, events, themes, glyph atlas, work counters | 11,524† | 7,320 |
| `qrtool` | QR-to-BMP exporter / capacity tool | `std_qr` v1–v6, 1-bit BMP, capacity bounds, preview hook | 992 | 10,332 |
| `z9dbg` | Source-level debugger | `.z98dbg` maps, breakpoints, stepping, backtrace, ptrace/Win98 backends | 1,492 | 10,912 |
| `z9edit` | Single-file source editor | gap buffer, lexer, undo log, identifiers, themes, `std_gfx` window | 1,004 | 7,772 |
| `z9gb` | DMG/CGB Game Boy emulator | SM83 CPU/PPU/APU, MBC1/3/5/7, dynarec, saves, headless/Win32 | 2,908 | 10,484 |
| `z9git` | Read-only Git client | pack/idx, OFS/REF deltas, smart HTTP(S), shallow/partial, resume, TLS | 3,368 | 42,228 |
| `z9play` | Ogg Vorbis/FLAC player (CLI + TUI) | Ogg/FLAC decode, PCM WAV, audio backends, streaming/TUI | 1,464 | 11,448 |
| `z9torr` | BitTorrent client | bencode, HTTP/UDP tracker, MSE/PE, DHT, PEX, coroutines, resume | 992 | 32,240 |
| `z9zstddecomp` | Single-shot zstd decompressor CLI | zstd frames/checksums/dictionaries, window/output caps, exit codes | 1,284 | 6,468 |
| `z98arch` | Internet Archive publisher | TLS, credential CRC store, streaming PUT, redirects, QR, redaction | 2,132 | 34,664 |
| `z98clip` | Clipboard-to-phone LAN server | LAN HTTP/token auth, OS clipboard, QR window, TTL | 13,792† | 30,396 |
| `z98dav` | WebDAV CLI and dual-pane commander | PROPFIND/GET/PUT/MOVE, 8.3 names, streaming, credentials, TLS/TOFU | 3,204 | 29,892 |
| `z98drop` | LAN upload/download drop server | multipart upload, token auth, LAN listener, QR window/BMP | 17,240† | 31,920 |
| `z98epub` | EPUB import, library store, paginated reader | `std_epub`, SHA-256 identity, CRC rollback, pagination, UI goldens | 6,360 | 15,252 |
| `z98feed` | RSS/Atom store, refresh worker, reader UI | RSS/Atom parsing, HTTP/TLS TOFU, CRC store, eviction, resident/replay | 5,660 | 29,988 |
| `z98gem` | Cell-native Gemini browser | Gemini TLS/TOFU, `std_ui` rendering, links/bookmarks, replay events | 14,832† | 25,636 |
| `z98irc` | Native IRC client over TLS 1.3 | CAP/SASL, scrollback ring, completion/history, flood bucket, replay | 18,280† | 46,188 |
| `z98print` | Native IPP/CUPS print client | IPP ops, PostScript/PNG/JPEG/PWG, TOFU pins, replay | 16,100† | 42,288 |
| `z98res` | Resident Win9x tray hub | tray/resident loop, timers, menu, QR, clipboard, ingest, self-test | 13,524† | 21,544 |
| `z98shot` | Screen capture to 24-bit BMP | GDI capture, 8.3 naming, `PixelSource` PNM seam, BMP output | 13,016† | 11,216 |
| `z98sky` | Bluesky image publisher | AT Protocol session, PNG encode/downscale, uploadBlob/createRecord, redaction | 2,808 | 34,112 |
| `z98time` | Win9x clock-rescue CLI | `timeEnsure`, SNTP, CRC state, manual UTC set, fallback paths | 1,412 | 11,264 |
| `z98tls` | TLS capability probe | PQ offers, recorded replay, CA/TOFU trust, JSON output, alerts | 2,824 | 34,828 |
| `z98up` | YouTube video upload | OAuth device flow, resumable upload, resume state, QR, redaction | 3,716 | 34,164 |
| `z98view` | Minimal image viewer | PNG/JPEG/GIF/BMP/TGA/PNM decode, scaled fit, BMP save | 23,928 | 13,660 |
| `z98wall` | Win98 wallpaper composer/setter | image decode/FILL crop, calendar overlay, manifest, wallpaper API, ingest | 2,080 | 43,276 |
| `z98zip` | ZIP list/extract CLI | stored/deflate, CRC-32 verify, traversal rejection, 8.3 flattening | 1,264 | 11,196 |

## Testing and hardware

Host-side gates include stdlib fixtures/crosscheck/bindings
(`scripts/stdlib/verify_stdlib.sh <seed-zig1>`), emit-support check
(`scripts/check_emit_support.sh`), strict-C89 sweep
(`scripts/compiler/gate_strict_c89.sh --sweep`), repository hygiene
(`scripts/release/check_repo_hygiene.sh`), and per-app tiers under
`examples/z98/*/tests/`.

The current real-hardware test target is a **laptop Pentium 4**. Host Linux
tests run separately with an explicit seed-built compiler path; some live
network, Windows GUI, or hardware-specific checks are operator-run only.

## Documentation, manuals, and technical docs

- [Language Specification](docs/reference/Language_Spec_Z98.md) — authoritative
  Z98 language rules.
- [Manuals](docs/sf/manuals/) — HTML/manual sources and build/check/serve scripts.
- [Technical documentation](sf/docs/tech_docs/INDEX.md) — as-built compiler
  pipeline, runtime, Windows support, and tool-suite docs.
- [Design intent](sf/docs/initial_design/) — original self-host design corpus.
- [Standard library guide](STD_README.MD) — API model and module index.
- [Quick reference](docs/sf/QUICK_REF.md) — build, seed, gate, and tier recipes.
- [Agent guidelines](docs/sf/AGENTS.md) — contribution rules and conventions.
- [Release notes](RELEASENOTES.md) · [Changelog](CHANGELOG.md) — release history,
  artifacts, and known issues.
- [Bootstrap archive](archive/zig0/README.md) — retired C++98 `zig0` source, tests,
  and documentation.
- [Example RSS measurements](docs/development/example-rss.md) — method and notes
  for the table above.
- [License](LICENSE) — MIT.
