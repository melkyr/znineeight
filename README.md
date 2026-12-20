> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project. Z98 represents a specific interpretation of the Zig language, designed to target 1998-era hardware and C89 code generation. As such, it contains intentional differences from the official Zig specification.

# Z98 0.30.0 "Ethylenediaminetetraacetic Acid (EDTA)" — Self-Hosted Compiler (zig1)
**A self-hosting subset of Zig → C89 compiler, now compiling itself.**

> **Are you looking for the bootstrap era?** The pre-self-hosted (C++98 `zig0`) guide that
> previously lived in this file is preserved byte-verbatim in
> [archive/zig0/README_zig0_bootstrap.md](archive/zig0/README_zig0_bootstrap.md). This page documents the current
> self-hosted (`zig1`) era.

## Project Overview
Z98 is a subset of the Zig language. This compiler is not affiliated with the official Zig project.

Z98 targets the Windows 9x-era class of hardware (Pentium II/III, 32 MB RAM, 1998-era tools) via a
"Progressive Enhancement" strategy: a **Stage 0** bootstrap compiler written in C++98 (`zig0`,
Milestones 1–11) compiles a **Stage 1** compiler written in a subset of Zig; **Stage 1** now
compiles itself to become the fully self-hosted compiler, **zig1** — the subject of this release.

- **Stage 0 (`zig0`, C++98)** — the retired bootstrap compiler. Bootstrap-era work ended 2026-04-27.
  Its preserved guide is [archive/zig0/README_zig0_bootstrap.md](archive/zig0/README_zig0_bootstrap.md);
  the tracked archive layout/status is [archive/zig0/README.md](archive/zig0/README.md).
- **Stage 1/2 (`zig1`, Z98)** — the self-hosted compiler. Since 2026-04-27 it is written in Z98
  (a Zig subset) under `sf/src/`, emits ANSI C89, and self-compiles to a byte-identical binary
  (deterministic fixed point — see [Determinism](#determinism)).

## Timeline
- **2025-12-07** — Repository created; bootstrap (`zig0`) work started.
- **2025-12-07 → 2026-04-27** — Bootstrap era (~4.7 months; releases 0.10.0 → 0.13.0). *Historical.*
- **Elapsed (overall, through 0.20.0)** — project 2025-12-07 → 2026-09-06: **~9 months**. *Historical.*
- **2026-04-27** — Self-hosted era began: branch `zig1_start` born (`main` last commit same day);
  first self-hosted commit `cb11d5c6` "Self hosting initial milestone0 commit".
- **2026-04-27 → 2026-09-06** — Self-hosted / 0.20.0 development window (~4.3 months;
  **1500 commits** on `zig1_start` since `main`). *Historical.*
- **2026-09-06** — **Z98 0.20.0 "Oxalic Acid"** released, the first self-hosted release.
  *Historical; no 0.20.0 tag exists.*
- **2026-09-06 → 2026-10-29** — 0.21.0 development window: **53 days (~7.6 weeks)**,
  **1,864 commits** from `ab49e167` to `d609186c` (no merges); followed by the Win9x truth hotfix
  (`cdec5098`, `1e7b303a`) and seed v129 rotation (`b5580232`). *Historical.*
- **2026-10-29** — Z98 **0.21.0 "Terephthalic Acid"** released (seed v129). *Historical.*
- **2026-11-02** — Win9x emission fixes rotate the seed v130 → v131 (included in the 0.21.1 hotfix). *Historical.*
- **2026-11-03** — Z98 0.21.1 "Terephthalic Acid" (hotfix), seed **v132**. *Historical.*
- **2026-11-04** — Z98 0.21.2 "Terephthalic Acid" release boundary (seed **v135**, 51 std files; historical).
- **2026-11-04 → 2026-12-19** — 49 seed rotations **v135 → v183** grow `lib/` from 51 to 130
  std `.zig` files (Phase 3/3.1/3.3/3.5/4, P5 M1-M4D, OWC/UI repair, P5M5; historical seed
  history in `release/seed/CHANGELOG.md` and `RELEASENOTES.md`).
- **2026-12-20** — Bootstrap `zig0` material archived under `archive/zig0/`, repository tidy,
  fresh v183 measurements/staged artifacts, and **Z98 0.30.0 "Ethylenediaminetetraacetic Acid
  (EDTA)"** released (seed **v183**, fixed point `f6f7fc8adecc6c38802e2acfa04000aa`).

## Current Status
**Z98 0.30.0 "Ethylenediaminetetraacetic Acid (EDTA)" is the current release (2026-12-20 UTC).**
It supersedes 0.21.2 and rolls up seed rotations v135-v183 (49 rotations), the retired `zig0`
bootstrap archive and repository tidy, P5M5/PE1/FPE/A-series work, and fresh v183 release
artifacts. The audited range since the 0.21.2 boundary (`a7f0d6eff`, 2026-11-04) contains **1,245
commits** (1,223 non-merge + 22 merges) over 46 days. Release notes and changelog:
[RELEASENOTES.md](RELEASENOTES.md) and [CHANGELOG.md](CHANGELOG.md).

**Current seed: v183 (P5M5 post-audit stdlib batch; rotated 2026-12-19 from packaging base
`f8d45462`).** The compiler fixed point is **`f6f7fc8adecc6c38802e2acfa04000aa`** (two-hop rebuild
closure `hop1 == hop2 == f6f7fc8a…`):
- archive `release/seed/zig1-seed.tgz` md5 `87cc316158d6f5c59240387a04c43cda`
- Win9x companion `release/seed/zig1_seed_w9.zip` md5 `d458c3babcb71ae0869765dd2f075811`
- `gen/` 48 canonical `.c` + 49 canonical `.h` (13,488,153 bytes)
- `lib/` **130** std `.zig` files (`std.zig` + 129 `std_*.zig`; by-path **112** = 94 public/core
  + 17 `*_pal` companions + 1 internal `std_rootca_data` data module) plus `lib/manifest.md5`
  (manifest md5 `c4d2cc2d2b3cbc662dd9f3d033cb75f0`)
- fixture pin **532 dirs**; fresh v183 gates: `verify_stdlib` **532 PASS / 0 FAIL**, crosscheck
  **10/10**, binding gate 130 std files, `check_emit_support` **9/9**, repo hygiene **PASS**
  (685 active docs / 6,676 active files), 20-app kit **20 prebuilt EXEs / 120 wrappers / 2,238
  generated C/H**; compiler source is `-fsafe`-clean.

**Release artifact scope:** Z98 0.30.0 ships **Linux/C/source/seed/kit artifacts only**. The
Windows/Win9x compiler binaries are **waived/excluded** by operator-signed `W32_WAIVER.md` dated
2026-12-20: no `zig1_w32.exe`, `zig1_w32_msvc.exe`, or `z98_mingw_crt_w32.exe` is staged, shipped,
or claimed, and no hash/import-gate/Wine-smoke/hardware claim is made for those slots. See
[Release Artifacts (0.30.0)](#release-artifacts-0300) and the archive links in [Documentation](#documentation).

**Archive and repository tidy (Tasks 1-8):** 888 tracked bootstrap-era files moved byte-unchanged
to `archive/zig0/` with [archive/zig0/README.md](archive/zig0/README.md),
[archive/zig0/MANIFEST.md](archive/zig0/MANIFEST.md), and checksums
([docs/development/bootstrap-archive-audit.md](docs/development/bootstrap-archive-audit.md));
the active `docs/reference/Caveats_and_Workarounds.md` keeps only current self-hosted sections
while the unchanged original bytes live at `archive/zig0/docs/reference/Caveats_and_Workarounds.md`.
The tracked hygiene gate is `scripts/release/check_repo_hygiene.sh`; active script defaults require
explicit compiler paths; active references were rewritten to current or `archive/zig0/...` targets;
the canonical disclaimer is present in 685 active docs; `docs/sf/AGENTS.md` and
`docs/sf/QUICK_REF.md` were amended to post-bootstrap v183 truth. The maintained example matrix
is **30/30** dump/gcc/link. Historical corpus measurements (v156/v147/v161 and earlier) remain
recorded with their seed labels below; fresh v183 release measurements are in
`.superpowers/sdd/2026-12-20-bootstrap-archive-0.30-release/measurements.md`.

**Phase 4 P3 (playable DMG) is complete.** The `z9gb` Win32 backend adds DirectDraw pixel
presentation (`std_ddraw`), DirectInput8 keyboard/gamepad with a `GetAsyncKeyState` keyboard
fallback (`std_dinput`), QPC frame pacing, the DMG APU, and DirectSound with a WinMM `waveOut`
fallback (`std_dsound`); JOYP input (`FF00`) is wired through `emuSetButtons` (Task 5.1).
Windowed display requires the DirectX 6/8 runtimes: `IDirectDraw7` needs the DX6+ runtime and
gamepad input needs `dinput8.dll` (DX8); stock Win98 ships DX5, and a missing `dinput8.dll` falls
back to keyboard-only input. The authoritative performance gate is host headless `2048.gb`
(`--headless --frames 600 --audio`) at **>= 59.0 fps** (measured 967.742 fps); Wine windowed
`2048.gb` is evidence only, never Win98, and sandbox Wine is painfully slower (measured 47.658
fps, `child_rc=0`). Operator-supplied Wine numbers are non-authoritative. Audio falls back to
WinMM when DirectSound is unavailable. No Win98 real-hardware run was performed: the Wine result
is not hardware evidence.

**Phase 4 P4 (CGB support) is complete.** `z9gb` now runs Game Boy Color software with `--cgb`:
CGB color palettes (`BCPS/BCPD`, `OCPS/OCPD`), tile attributes, two VRAM banks and eight WRAM
banks, double-speed mode via `KEY1`, general-purpose/HBlank HDMA (`HDMA1..HDMA5`), and CGB APU
semantics. A CGB-only cartridge is a hard requirement: without `--cgb` it prints
`z9gb: CgbRequired` and exits 2. The P4 hard gates `cgb-acid2`, `cgb_sound`, and `interrupt_time`
all pass (`tier_cgb.sh` 18 passed; DMG tiers unchanged: `tier_smoke` 18, `tier_dmg` 49 plus gates
3, `tier_audio` 10, `tier_win32` 35). The committed `cgb-acid2` golden is derived from the official
`mattcurrie/cgb-acid2` v1.1 reference PNG (SHA-256
`9ea9c262…0c4fdf01`), not from this emulator, and is pinned at SHA-256
`0fba336c…71fcf9fd`. CGB host headless `2048.gb` measured **983.607 fps** (unchanged >= 59.0 fps
threshold); CGB-mode peak RSS measured **10,288 KiB** for the deterministic 8 MiB ROM workload.
Wine windowed `2048.gb` measured 47.620 fps as DMG-mode Wine evidence only (the Wine path
delegates to `tier_win32.sh --perf` and does not receive `--cgb`); it is never Win98 hardware.
No Win98 real-hardware CGB run was performed; real-hardware sign-off remains the operator's.

**Phase 4 P5 (SM83 dynarec) is complete.** `z9gb` adds `--dynarec`, a Win32/x86
basic-block translator that executes from a separate 1 MiB `VirtualAlloc`
`PAGE_EXECUTE_READWRITE` mapping; the interpreter remains the oracle and the
fallback for non-ROM PCs, interrupts/DMA, allocation failure, and *nix hosts
(where `--dynarec` prints `dynarec=disabled reason=unsupported-host`). The code
cache is separate from the 1 MiB stack and from static/BSS state
(`code_cache_bytes=1048576`, `stack_limit=1048576`, `static_bytes=9801224`,
dynarec state 262,196 bytes). The 2026-11-12 compatibility pass adds VBlank and
joypad IRQs, overflowing-translation rejection (the block falls back to the
interpreter), dynarec `tinstr`/`minstr`/`rejected`/`coverage` counters, MBC7
(93LC56 EEPROM plus the accelerometer register window; neutral tilt only, no
tilt input), and the MBC5 rumble bank-masking fix (motor bit decoded, no
feedback). Final gates: `tier_dmg --all` 57/0 and `--gates` 166/0,
`tier_dynarec` 27/0, `tier_smoke` 21/0, `tier_cgb` 39/0, `tier_audio` 17/0
(and `--gate` 9/0), `tier_win32` 39/0 and `--smoke` 18/0, `tier_perf` 10/0 plus
the `--compat --user-roms` matrix 16/0. On `2048.gb` over 600 frames, host
headless `--no-dynarec` measured **833.333 fps** (the unchanged >= 59.0 fps hard
gate, unpaced interpreter throughput); host `--dynarec` is disabled as
unsupported on *nix, so host runs cannot judge dynarec. The primary throughput
metric is Wine headless turbo `T-cycles/sec = 42,134,400 / wall`, using medians
of three alternating runs after a warmup. The verdict is workload-dependent: at
1.2% coverage `2048.gb` is interpreter-dominated and effectively neutral
(**8,102,769** with dynarec versus **8,087,217** without, within run-to-run
noise); at 31.7% coverage Pokemon Crystal measured **7,773,875** versus
**9,321,770** (16.6% slower); at 97.3% coverage Pokemon Pinball measured
**13,591,742** versus **10,721,221** (26.8% faster). The original P5 "no
measurable gain" verdict came from the 2048-only, ≤6%-coverage workload; it is
not a universal result. Wine windowed fps (47.661 without dynarec, 47.134 with
it) is display-bound evidence only. No fixed speedup threshold applies. Wine is
evidence only, never Win98; no real Win98 dynarec run was performed and
real-hardware sign-off remains the operator's.

**Phase 1 (TLS + WireGuard) is complete.** The std library now carries the
browser-grade TLS 1.2/1.3 client (`std_tls` over `std_crypto`/`std_cipher`/
`std_ecc`/`std_asn1`/`std_x509`/`std_http`), the WireGuard initiator
(`std_wireguard`), and the client-only userspace IPv4/TCP/UDP/DNS/ICMP stack
(`std_tcpip`). On Linux the closeout tiers run real HTTPS and a MUD session
through a real Linux kernel WireGuard tunnel; the `-osw` builds are
emission/import-gated and are **not executed by `tier_tls`**. `tier_wireguard`
additionally executes its demo under Wine, while `tls_demo/README.md` documents
a manual Wine run. Measured RAM/CPU tables are in the two demo READMEs.

**Phase 3.3 (HTTP/2) is complete and shipped in seed v145.** The std library adds
`std_tls_io` (nonblocking `TlsIo` socket driver over `std_net`), `std_hpack`
(full HPACK decode with a literal-only encoder), and `std_http2` (coroutine-driven
HTTP/2 client with connection reuse and multiplexing). TLS gains ALPN
(`alpn_h2`, `tlsAlpnSelected`) and the opt-in `prefer_chacha20` suite/group
ordering; the HTTP/2 path sets it, and the default `false` keeps existing wire
fixtures byte-identical. Both transports work: TLS+ALPN `h2` and cleartext h2c
via prior knowledge only (no HTTP/2 Upgrade). The caller owns the event loop:
select **read and write** readiness with a bounded timeout and a stall watchdog,
and re-arm for writability whenever `http2Pump` reports pending output; the
non-suspending pump returns `WouldBlock` and request coroutines suspend in
`http2Wait`. HPACK decoding is full (canonical Huffman + ring dynamic table);
encoding is literal-only. Closed/reset streams are **leased** until
`http2Release`; buffered response bodies are copied into the caller-owned
`out.body` capacity and capped at 1 MiB (larger bodies use `ResponseSink`).
There is no server push, no priority scheduling, and no HTTP/2 Upgrade. The
local integration tier uses an ephemeral Node 18+ `http2` server generated in
`/tmp`; when Node is absent it prints `SKIP` and never claims PASS. Server-backed
fixtures pin argless usage goldens, and z9git remains unchanged on HTTP/1.1.
Win9x evidence for the HTTP/2 path is cross-build/emission only — no h2 hardware
run is claimed.

## Key Features
**Language-wins builtins & semantics** (the zig1 feature set):
- Introspection builtins `@offsetOf`, `@bitSizeOf`, `@bitOffsetOf` (struct field byte offsets /
  bit sizes, folded at comptime).
- Pointer builtins `@intFromPtr`, `@ptrFromInt`, `@fieldParentPtr`.
- `@bitCast` (same-size integer reinterpretation).
- `export fn` / `export var` (source-named, non-mangled symbols) and cross-module `pub var`
  scalar stores.
- `switch` case ranges (`1...10 => …`) and clean primary diagnostics for unsupported builtins /
  unknown types (a `error[3000]` primary; the documented downstream void-cascade on untyped
  results is expected, not a defect).

**Target model** — per-invocation target flags `-osl` (linux, default) / `-osw` (windows) with the
`--target linux|windows` alias; `@isWindows()` folds from the chosen target (comptime-pruned).

**Networking (`std_net`)** — rewritten with target-selected OS extern bindings: wsock32
(WSAStartup 1.1 → WSACleanup) on Windows / libc on Linux, one OS-prototype header
(`sf/src/include/net_prelude.h` via `@cInclude`); additive public client factory
`createTcpClient(port: u16) i32`. The old `@socket*` builtins were removed — direct callers get a
clean `error[3000]: unsupported builtin function`.

**Async / coroutines** — cooperative `@async*` builtins (`@asyncInit` / `@asyncSuspend` /
`@asyncResume` / `@asyncFrameSize`) compile every suspending function into a step machine, driven by
the `std.async` library: a per-task child-frame `Context` pool, `Task`/`Scheduler`, and
`tick` / `addTask` / `removeTask` / `awaitTask` / `waitFor` / `cancel`. The converted `rogue_mud`
(NPC AI, per-client broadcast, cross-module create/schedule/cancel) and `mud_server` (per-client
tasks) examples exercise it. See `sf/docs/tech_docs/12_async_coroutines.md` and the language spec
§4.1.

**Spill management** — `-s<N>` trades RAM for disk I/O (default `-s0` = all six compiler-state
spills on disk, lowest `pool=`); `-mm<N>` sets the hard pool budget (default 64 MB). Compiler
output is byte-identical in every `-s` mode.

**Determinism** — byte-identical self-emission to a fixed point; see below.

**Upgraded showcase examples** — `examples/z98/lisp_interpreter_upgraded` and
`examples/z98/rogue_mud_upgraded` (each with committed canonical/demo goldens and a demo client),
gated by `scripts/closeout/verify_upgraded.sh`.

## Determinism
The self-hosted compiler is deterministic end-to-end. Successive self-host hops emit **byte-identical
C89** and rebuild **byte-identical binaries** — the self-compile fixed point is closed.

- **Current self-compile fixed point:** self-compiled `zig1` binary md5
  `f6f7fc8adecc6c38802e2acfa04000aa` (canonical 48 module `.c` + 49 module `.h`,
  13,488,153 bytes, 0 `error[`, 0 PANIC; a rebuild from the committed v183
  archive is hop1 == hop2 == `f6f7fc8adecc6c38802e2acfa04000aa`), committed
  seed **v183** (`release/seed/zig1-seed.tgz`, archive md5
  `87cc316158d6f5c59240387a04c43cda`; Win9x companion zip md5
  `d458c3babcb71ae0869765dd2f075811`; `lib/manifest.md5` md5
  `c4d2cc2d2b3cbc662dd9f3d033cb75f0`, 130 std `.zig` files). v183 is the P5M5
  post-audit stdlib batch: adds `std_xml`, `std_flow`, `std_html`,
  `std_ui_keys`, `std_dav`, `std_ws`, `std_rss`, and `std_epub` with no new
  `std.zig` re-exports; the six P5-M4D Part A by-path modules `std_ui`,
  `std_gemini`, `std_irc`, `std_ipp`, `std_ps`, and `std_pwg` remain, and the
  D38 unique top-level constant prefixes `UI_MAX_CELLS`, `GFX_MAX_CELLS`, and
  `QR_MAX_CELLS` are retained. The std set is 130 files / 129 `std_*.zig` /
  17 re-exports / by-path 112 = 94 public/core + 17 PAL + 1 data; the fixture
  pin is 532 dirs, the fresh v183 gate is 532 PASS / 0 FAIL, crosscheck 10/10,
  binding gate 130 std files, emit 9/9. Hardware/Win98/OWC/MSVC/live services
  remain operator-only and are not claimed.
- **Historical fixed-point transitions:** v135-v141 `cf68f192…`; v142-v145
  `cd8d283b…`; v146 `de5e99b6…`; v147-v149 `73c75a65…`; v150 `0f72ce60…`;
  v151-v153 `a2fc8105…`; v154 `0ed51f64…`; v155 `edaa9547…`; v156-v160
  `9b0f17fb…`; v161-v176 `1a42993a…`; v177-v179 `0e78817e…`; v180
  `d29feed8…`; v181-v183 `f6f7fc8a…`. Seed rotation history is recorded in
  `release/seed/CHANGELOG.md` and `RELEASENOTES.md`.
- **Historical fixed point (0.20.0-era):** `553a39b4…` / seed v27 (45 module `.c` + 46 module `.h`);
  the operator-approved C89-AHEAD closeout (2026-09-13) was at the earlier fixed point
  `1467d932…` / seed v10. The old N-hop chain (seed v26 `f03d8485…` → hop1/hop2 `553a39b4…`) is
  retained here as history only. zig0 is retired; the seed model
  (`scripts/seed/build_from_seed.sh`) is the only rebuild path.
- **Self-emission byte-identity:** the 48-module `.c` + 49 `.h` self-emission set is byte-identical on
  every successive hop (only hidden `.zig1_*.tmp` spill scratch is non-deterministic — compare
  emitted `.c`/`.h` only). Output is byte-identical at every `-s0`…`-s6` spill level and under
  both target flavours (linux / `-osw`).

**4-program emission gate** (current; seed v183 P5M5 post-audit stdlib batch
re-baseline, operator-authorized in A7; md5 of `zig1 --dump-c89 …`; repo-root
CWD; reference `zig1` md5 `f6f7fc8adecc6c38802e2acfa04000aa`; rows are the
default `-fsafe` emission — the full 8-pin safe/fast table is in
`docs/sf/QUICK_REF.md`):

| Program | md5 (default `-fsafe`) |
|---|---|
| `examples/z98/game_of_life/main.zig` | `d351110487dbdca265b11565c7090779` |
| `examples/z98/lisp_interpreter_curr/main.zig` | `6c912f0dcc72b23890ef19b84555de6a` |
| `examples/z98/json_parser/main.zig` | `bde6b4cb37eeeba102df9337948f5485` |
| `examples/z98/mud_server/main.zig` | `85d9542cf7daf656853a6d85d50664eb` |

Historical note: these pins moved at v154/v161 and were re-baselined for seed
v183 in A7. Analyzer warnings remain on stderr and do not contaminate the
stdout hash. Historical corpus/golden summary: the corpus universe is
enumerated by `scripts/corpus/list_corpus_dirs.sh`; the historical v161
measurement was 1337 dirs = 1140 OK / 62 GREEN / 135 FAIL / 0 ICE / 0 CRASH
(the historical v156 remeasurement was 1306 dirs = 1118 OK / 62 GREEN / 126
FAIL / 0 ICE / 0 CRASH, class md5 `528bdbe99f1d47abc2dbd1f5df0ea978`; the
historical Phase 4 P2 v147 measurement was 1279 dirs = 1093 OK / 63 GREEN /
123 FAIL / 0 ICE / 0 CRASH, class md5 `47cac0ca24240759d0df922e5fd7a976`).
The historical frozen-1124 subset was `17eb6474b9ff6895cd1b3b3615584e3c`
(950 OK / 59 GREEN / 115 FAIL); the historical v161 subset was 1124 entries,
md5 `74aa4b134b557299dd1b40ab31a7f582` (950 OK / 58 GREEN / 116 FAIL).
Example matrix 30/30; fresh v183 release gates: stdlib 532/0 + crosscheck
10/10 + emit 9/9.

## Build Machine & Toolchain
> AMD Ryzen 7 7700X 8-core/16-thread up to ~5.58 GHz, 32 GB RAM, Debian; gcc/g++ 12.2.0;
> i686-w64-mingw32-gcc 12-win32

The 0.30.0 Linux/C/source/seed/kit artifacts were built, staged, and verified on this machine:
Debian GNU/Linux 12 (bookworm), gcc 12.2.0, `i686-w64-mingw32-gcc` 12-win32, Wine 8.0,
Python 3.11.2, GNU tar 1.34, `gcc -m32` available; no MSVC or OpenWatcom locally. Linux builds
target 32-bit (`-m32`) C89 output; Windows cross-source builds use `i686-w64-mingw32-gcc`
(12-win32). Z98 0.30.0 ships **no Windows/Win9x compiler binaries**; `zig1_w32.exe`,
`zig1_w32_msvc.exe`, and `z98_mingw_crt_w32.exe` are waived/excluded per `W32_WAIVER.md` (see
[Release Artifacts (0.30.0)](#release-artifacts-0300)). The historical 0.21.2 Windows compilers
were built and manually tested on the operator's Windows 98 machine with MSVC 6, OpenWatcom 1.9,
and MinGW gcc 3.4.5, but those older binaries are not part of 0.30.0.

### Known issue: MinGW GCC 3.4.2 (Win9x no-CRT)

The operator's native MinGW on the P4 identifies as **GCC 3.4.2
(mingw-special)** (the release notes label the toolchain 3.4.5; the binary
reports 3.4.2). It miscompiles calls to Win32 imports that the emitted C
routes through a mismatched function-pointer cast: it warns `function called
through a non-compatible type` and replaces the call with `int $5`. z9gb then
faults at `CreateFileA` with exception 05H. This is emitted-C UB, not a
control-flow or optimization problem: 20 control-flow shapes still trap, while
direct calls work.

Use **modern `i686-w64-mingw32-gcc`** or **OpenWatcom** for a working build.
The planned emitter fix is to emit a direct call when the call site has the
platform header (`std_os_prelude.h`/`<windows.h>`) and keep the stdcall cast
for header-less externs. See `examples/compiler_defects.md` D23 and
`examples/z98/z9gb/KNOWN_GAPS.md` §9.

## Release Artifacts (0.30.0)
Z98 0.30.0 ships **Linux/C/source/seed/kit artifacts only**. Exact sizes/hashes from the
Task 11 manifest (`release/staging/0.30.0/MANIFEST.txt`; staging is git-ignored):

| File | Size (B) | md5 | sha256 | Notes |
|---|---:|---|---|---|
| `zig1_linux32` | 3,891,748 | `f6f7fc8adecc6c38802e2acfa04000aa` | `9f7d7ee010368d3be9b3f29c8f5f2801804e84a68a43f0e38b0930204b434f20` | v183 seed `zig1` binary; ELF 32-bit i386; equals fixed point |
| `src_c_zig1_linux.tgz` | 2,225,361 | `55f1bec2f96c48db160d7401387bd647` | `dd0d1c3c8e022bec1457da5b204e704eef9c76ce978efffb23f88017f55b9613` | fresh `-osl -ffast` emitted C89 set (52 `.c` + 51 `.h`) |
| `src_c_zig1_w32.zip` | 2,253,852 | `e55114f5edd0e89b87c46c613b41fc49` | `dad6597ff5b5db6ed117b333e8c9b6f2193729182d965c76490e0d47c822d254` | fresh `-osw -ffast` C source set (52 `.c` + 51 `.h`); C source, not a compiled Windows binary |
| `zig1_src.tgz` | 3,146,951 | `660752cbdc250455af536a9ddab4103c` | `e14ce0dda50857bcc553fc6a7d5419fe07ef3eafe21fd68f3b474661f5f1fcb8` | self-hosted source tree tgz (388 files: `sf/src` + `lib` + `RELEASE_README` + provenance pointers) |
| `zig1_src.zip` | 3,285,751 | `6b9b20f6fa2f1a910e308bde8db901b7` | `85dae39776c02168c1c078f3a0b185a1f72a8bd76d9c86a011ec3792bccb4fb9` | same tree, zip; prefix `zig1_src_tree/` |
| `zig1-seed.tgz` | 4,953,913 | `87cc316158d6f5c59240387a04c43cda` | `fbc2cee377965268137af4dae1e73c2f3517e53a9a47dd34cc540679dd63a073` | v183 bootstrap seed archive |
| `zig1_seed_w9.zip` | 3,771,048 | `d458c3babcb71ae0869765dd2f075811` | `22ab1501ce591e8676460ed811a2130a1f45a499f55fcca00db7cf11f318825b` | v183 Win9x companion seed (C source/scripts, not a compiler binary) |
| `z98-0.30.0-p5-kit.zip` | 24,087,473 | `e243009d84c2288cadc929309349b5db` | `d2c5a8a52383c211200469d224927932785d6b1eaeeeb2b4cd8b0ff2d76f479f` | 20-app v183 P5 kit package (3,049 files excluding `.build`; 20 prebuilt EXEs, 120 wrappers, 2,238 C/H) |
| `W32_WAIVER.md` | 2,557 | `2ad5d8669a219ac7c38a7dfbae83e344` | `9e0de9cbcf9f744a04eaabfa6d545ceb703204655ac60442c5500371fdf21d23` | operator-signed 2026-12-20 waiver excluding Win9x compiler binaries |
| `MANIFEST.txt` | 34,205 | `bf66ab2b73b7c6cb3ded2b17a9ff6ea2` | `1415b6490656728a95732e89cfcc3d039760971bda9ed9e9b77f48289bad8743` | staged artifact manifest |

The shipped `lib/` payload is **131 files = 130 std `.zig` + `manifest.md5`** (`manifest.md5`
6,322 B, md5 `c4d2cc2d2b3cbc662dd9f3d033cb75f0`, sha256
`0633a9409ad0fbfde5366566060d971150c16240e51a4a58a6063bb65bddd3c4`; `md5sum -c` 130/130 OK);
`zig1_src_tree/` has 388 files. Both C archives have 52 `.c` + 51 `.h` byte-identical members
with aggregate md5 `94cce78edc2e83cee16aab1431e41424`; from-C and source-archive rebuilds both
reproduce `f6f7fc8adecc6c38802e2acfa04000aa`.

**Waived/excluded Windows slots (NOT staged, NOT shipped, NO hash/claim):**

| Slot | Toolchain | Status |
|---|---|---|
| `zig1_w32.exe` | OpenWatcom 1.9 static-CLIB canonical (required slot) | **EXCLUDED / WAIVED** per `W32_WAIVER.md` |
| `zig1_w32_msvc.exe` | MSVC 6 `/MT` (required slot) | **EXCLUDED / WAIVED** per `W32_WAIVER.md` |
| `z98_mingw_crt_w32.exe` | MinGW gcc CRT (optional slot; requires `msvcrt.dll`) | **EXCLUDED / WAIVED** per `W32_WAIVER.md` |

No Windows/Win9x compiler binaries are staged or shipped for 0.30.0, and no hashes, build claims,
import-gate claims, Wine-smoke claims, or hardware claims are made for those excluded slots. Old
v135 binaries from prior releases are not part of 0.30.0. `src_c_zig1_w32.zip` and
`zig1_seed_w9.zip` are C source/scripts, not compiled Windows binaries. The original blocker
record is retained in staging as resolved provenance only.

## RAM & Wall-Clock Comparison
Measured on the build machine, each row 3× under `/usr/bin/time -v` in fresh scratch dirs with
fresh output names (no incremental caching); **median** reported. wall = "Elapsed (wall clock)",
RSS = "Maximum resident set size (kbytes)". All runs: rc=0, 0 `error[`, 0 PANIC.

### Current measurements (v183 / Z98 0.30.0, Task 10 fresh, 2026-12-20)

Reference binary `/tmp/rel030_build/zig1_5_clean`, md5
`f6f7fc8adecc6c38802e2acfa04000aa`, size 3,891,748 bytes for staged
`zig1_linux32`; built from committed seed v183 (`release/seed/zig1-seed.tgz`).
All rows are medians of 3 fresh runs (rc=0, 0 `error[`, canonical 48 `.c` + 49
`.h`); raw logs are in
`.superpowers/sdd/2026-12-20-bootstrap-archive-0.30-release/measurements.md`.

| Row | Phase | Wall (s) | Peak RSS (kB) | Notes |
|---|---|---|---|---|
| D-safe | `zig1 -s0 --dump-c89` self-emission (default `-fsafe`) | 11.43 | 22,188 | emission-set md5 `1d2d244b366b0d1b78bba624dd0b6acb` |
| D-fast | `zig1 -s0 -ffast --dump-c89` self-emission | 11.16 | 21,584 | emission-set md5 `94cce78edc2e83cee16aab1431e41424` |
| E | gcc `-m32` compile+link of D-fast C (`build_target.sh linux zig1_next`) | 10.74 | 187,172 | ≈183.0 MiB; `zig1_next` md5 `148fd66e61072cf7607f37f33bac09c2` identical 3/3 |

Fresh v183 spill ladder (`-ffast --markers --track-memory`; medians of 3;
all 21 emissions byte-identical, md5 `5dcdd48e83f5e659dafbdf6319917638`):

| Level | Median wall (s) | Median peak RSS (kB) | `pool` (K) | `total` (K) |
|---|---:|---:|---:|---:|
| `-s0` | 12.13 | 21,684 | 19,519 | 2,898 |
| `-s1` | 13.29 | 48,760 | 52,340 | 18,269 |
| `-s2` (`-mm128`) | 13.71 | 100,660 | 120,916 | 18,272 |
| `-s3` (`-mm128`) | 13.71 | 100,456 | 120,916 | 18,272 |
| `-s4` (`-mm128`) | 13.74 | 103,308 | 123,988 | 18,272 |
| `-s5` (`-mm128`) | 13.76 | 105,744 | 127,060 | 18,272 |
| `-s6` (`-mm160`) | 13.81 | 108,252 | 131,156 | 18,272 |

The `-s6` row uses `-mm160` per the 2026-12-20 operator ruling after the recorded
`-s6 -mm128` OOM (`pool limit=131072K pool=131156K`, rc=3, 0 C/H).

### Historical measurements (v156, Task 24b, 2026-12-04; superseded by v183)

Reference binary `/tmp/cdf24b_fix_build/zig1_5_clean`, md5
`9b0f17fb245692bd4a93bc8008d4ef7c`, size 3,799,376 bytes; built from the
committed v155 seed and rotated as v156. Task 24b measured the `-ffast`
self-emission row and the arena; `-fsafe` and gcc-backend rows were not
re-measured, and the v135 rows below remain historical.

`size` (32-bit ELF):

```text
   text       data        bss        dec        hex
3652464       2352  268956792  272611608   103fb918
```

| Row | Phase | Wall (s) | Peak RSS (KiB) | ≈ MB | Emitted `.c` |
|---|---|---|---|---|---|
| D-fast | `zig1 -s0 -ffast --dump-c89` self-emission | 11.05 | 21,516 | 21.0 | 48 |

Peak RSS runs: 21,516 / 21,356 / 21,680 KiB; median wall 11.05 s.

Arena from `--markers --track-memory -ffast --dump-c89 sf/src/main.zig`
(3 runs identical):
`perm=1023K mod=1023K scr=760K pool=20358K type_db=504K total=2806K`.

### Historical measurements (v135, measured 2026-11-05)

Reference binary `release/staging/0.21.2/zig1_linux32`, md5 `cf68f192900e7f6618c11e1712b74b3a`,
built from `release/seed/zig1-seed.tgz` with two-hop closure `hop1 == hop2`; the same binary is
archived as seed v135. Raw logs are `/tmp/m212/`. The v132 numbers are retained in the 0.21.1
release notes.

| Row | Phase | Wall (s) | Peak RSS (kB) | ≈ MB | Emitted `.c` |
|---|---|---|---|---|---|
| D-safe | `zig1 -s0 --dump-c89` self-emission (default `-fsafe`) | 6.91 | 20,716 | 20.2 | 48 |
| D-fast | `zig1 -s0 -ffast --dump-c89` self-emission | 6.73 | 20,100 | 19.6 | 48 |
| E | gcc `-m32` compile+link of the D-fast output (`sh build_target.sh linux zig1_next`) | 9.56 | 181,564 | 177.3 | (48 in) |

> Row E produces `zig1_next` md5 `44d1bf034c678bde26a4e2ac45eda354` — a build-recipe binary, not
> the fixed point. All three E builds were byte-identical.

#### Historical spill ladder (`-s0` … `-s6`), self-emission at v135

RSS is the median of 3; `pool` is copied from the `--markers --track-memory` line (3× identical).
All 21 ladder emissions were byte-identical across levels and repetitions.

| Level | Pool (K) | Max RSS (KiB) | Notes |
|---|---:|---:|---|
| `-s0` | 18,677 | 20,284 | all disk |
| `-s1` | 50,421 | 45,900 | |
| `-s2` | 119,477 | 95,532 | needs `-mm128` |
| `-s3` | 119,477 | 95,180 | needs `-mm128` |
| `-s4` | 123,573 | 99,368 | needs `-mm128` |
| `-s5` | 126,645 | 101,336 | needs `-mm128` |
| `-s6` | 131,765 | 104,080 | all RAM; needs `-mm160` (the 128 MB limit ICEs) |

#### Historical deep-input evidence (v135, 1 MB stack)

| Shape | rc @ `ulimit -s 1024` | Max RSS (KiB) | Wall (s) |
|---|---:|---:|---:|
| 120-term runtime-valued `+` chain | 0 | 7,112–7,256 | 0.05 |
| 300-deep nested blocks | 0 | 4,264–4,516 | ~0.00 |

### Historical measurements (0.20.0-era and v123-era; not current)

| Row | Phase | Wall (s) | Peak RSS (kB) | ≈ MB | Emitted `.c` |
|---|---|---|---|---|---|
| A | g++ → zig0 (C++98 bootstrap, 64-bit; historical) | 1.52 | 186,432 | 182.1 | — |
| B | zig0 → gen-0 C89 (historical bootstrap) | 3.10 | 46,704 | 45.6 | 43 |
| C | gcc -m32 compile+link of emitted C89 → zig1 (historical bootstrap) | 1.87 | 87,280 | 85.2 | (43 in) |
| D | zig1 `-s0` self-compile → C89 | 3.90 | 16,376 | 16.0 | 45 module (48 full) |
| E | gcc -m32 compile+link of zig1's self-emitted C89 → zig1_5 | 5.87 | 160,712 | 157.0 | (48 in; 45 module) |

> **Note:** Rows A/B/C are historical 0.20.0-era bootstrap measurements (`zig0` retired; not re-measurable). Rows D/E were current at fixed point `553a39b4…` (historical; superseded by the historical v135 measurements above, themselves superseded by v156): their Wall/Peak RSS figures are the medians at that fixed point and their emitted `.c` counts are 45 module (48 full) for D and 48 full (45 module) for E.

> **The gcc caveat (historical v135 ~177 MB, superseded by v156; older historical ~85 MB and ~157 MB, all measured).** The gcc
> backend is the memory hotspot of building the compiler from source. At v135, Row E — gcc `-m32`
> over zig1's **own** self-emission — peaks at **~177 MB** (181,564 kB, 9.56 s). The historical
> 0.20.0-era Row C (gcc over the gen-0 C89 that zig0 emitted) peaked at **~85 MB** (linux `-m32`;
> the mingw cross higher, ~168 MB), and the historical Row E at `553a39b4…` peaked at **~157 MB**
> (5.87 s). Because each self-host hop recompiles the same byte-identical self-emission, the
> historical v135 Row E figure applies to every `zig1_5`-style next-generation hop and to any
> compiler-from-source build that starts from a self-hosted zig1. Row A (the g++ C++98 bootstrap)
> was ~182 MB, but only matters when rebuilding `zig0` from scratch; 0.21.2 ships no zig0. Rows
> B (~46 MB) and the historical D (~16 MB) fit comfortably in era-class RAM; the historical v135 RUN
> figure is ~20 MB (superseded by v156; see above).

Supporting data for row D at fixed point `553a39b4…` (historical): `zig1 -s0 --markers --track-memory` self-compile reported
`pool=14145K` (~13.8 MB pool) with RSS ~16.0 MB — that older build **met** the "~16 MB at `-s0`" figure (pool 14,145 K = 2,239 K under; RSS 16,376 kB = 8 kB under, at the boundary). At the **M1 measured** fixed point `21c957…` (historical; see the M1 section below), the measured peak is 20792 KiB RSS with pool 18871K.

### Historical full measured compiler peak (v123-era fixed point `2fc64ffe…`)  [measured 2026-10-27 at seed v123]

**These are historical measurements, taken at seed v123 and superseded by the historical v135 rows
above (themselves superseded by v156); v132 is recorded in the 0.21.1 release notes.** Measured 2026-10-27 at
`a567926c223492787786dd460563f32a` (seed v123), fixed-point binary
`/tmp/memfix_build/zig1_5_clean` built by
`bash scripts/seed/build_from_seed.sh release/seed/zig1-seed.tgz /tmp/memfix_build`
(two-hop closure hop1 == hop2 == `a567926c…`). Every RSS/wall figure is the
**median of 3 runs** under `/usr/bin/time -v` in fresh scratch dirs; arena
figures come from a separate `--markers --track-memory` run (3×, identical).
All raw runs: `.superpowers/sdd/2026-10-26-iterative-lowering-plan/memory-measurements.md`.

| Workload | Max RSS (KiB) | Wall (s) | Arena |
|---|---:|---:|---|
| (a) fixed-point self-emission (`-ffast --dump-c89`) | 20348 | 6.65 | pool=18416K, total=2795K |
| (b) full stdlib gate, compiler-only max (346 invocations) | 16960 | 0.55 | not exposed |
| (c) z9play `main.zig` `-fsafe` emit | 8368 | 0.38 | pool=4993K, total=2190K |

Row (b) is the maximum over the 346 compiler invocations of a full
`scripts/stdlib/verify_stdlib.sh` gate pass (336 fixtures + 10 crosscheck
modules; each compiler call timed through a wrapper), median of 3 gate passes;
**0.55 s is that largest invocation's wall (`stdlib_tls13_handshake_xmod`),
not the full gate wall**. Whole-build and whole-gate process-tree maxima
include gcc and are **not** compiler RSS. Arena `total` is `perm + mod + scr`;
`pool` is reported separately (not part of `total`). No regression vs the
historical M1 figures below: (a) 20348 vs 20792 KiB (0.98×), (b) 16960 vs
28836 KiB (0.59×), (c) 8368 vs 8140 KiB (1.03×).

#### Historical v123 spill ladder (`-s0` … `-s6`), self-emission

Pool from `--markers --track-memory` (3× identical); max RSS / wall are 3×
medians of `-s<N> -ffast --dump-c89` self-emission runs. *Historical; superseded
by the historical v135 ladder above (itself superseded by v156).*

| Level | Arena pool | Max RSS (KiB) | Wall (s) | Notes |
|---|---:|---:|---:|---|
| `-s0` | 18416K (18.0 MB) | 20344 | 6.84 | all disk; fits default `-mm` |
| `-s1` | 51407K (50.2 MB) | 45732 | 7.51 | fits default `-mm` |
| `-s2` | 120400K (117.6 MB) | 95764 | 7.70 | needs `-mm128` |
| `-s3` | 120400K (117.6 MB) | 95816 | 7.78 | needs `-mm128` |
| `-s4` | 124496K (121.6 MB) | 99232 | 7.72 | needs `-mm128` |
| `-s5` | 127568K (124.6 MB) | 101664 | 7.78 | needs `-mm128` |
| `-s6` | 130640K (127.6 MB) | 103008 | 7.84 | all RAM; needs `-mm128` |

`-s2`+ abort with `memory limit exceeded` rc=3 under the default 64 MB `-mm`
budget; all ladder figures at `-s2`+ were measured with `-mm128`. Emission is
byte-identical in every mode (known property; not re-verified here).

#### Historical v123 deep-input evidence (iterative lowering) — 1 MB-stack compiles that used to SIGSEGV

| Shape | rc @ `ulimit -s 1024` | Max RSS (KiB) | Wall (s) | Pre-milestone |
|---|---:|---:|---:|---|
| 120-term runtime-valued `+` chain | 0 | 7084 | 0.05 | rc=139 (SIGSEGV) |
| 300-deep nested blocks `{ { { … } } }` | 0 | 4704 | ~0.00 | rc=139 (SIGSEGV) |

The iterative-lowering milestone (continuation stacks for the lowerer) means
these shapes now compile at 1 MB stack (`ulimit -s 1024`, rc=0) where the
pre-milestone lowerer SIGSEGV'd (rc=139). Mechanism: C-stack recursion →
explicit continuation stacks — the lowerer's C stack is now O(1) instead of
~70 KB + ~18 KB per nesting level. Fixtures are the
`scripts/compiler/gate_lower_depth.sh` case 6 / case 10 shapes, run 3× each
(rc identical every run).

### Phase 1 M1 measured compiler peak (historical fixed point `21c957…`)

One run on the build machine at the **M1 measured** seed v111 / fixed point
`21c957730d268f1e7883176fa5413b65`, fixed-point binary `/tmp/m1_build/zig1_5_clean`, under
`/usr/bin/time -v` (not the 3× medians used for the historical table above). **This section is
historical.** The compiler fixed point has since moved on (M2 T1C-F `45158dce…`, then the
iterative-lowering milestone); the v123-era fixed point `2fc64ffe…` is measured (last full
measurements at seed v123) in the section above, and the historical v135 fixed point is
`cf68f192…` (re-measured in the historical v135 section above; superseded by v156 `9b0f17fb…`).

| Workload | Max RSS (KiB) | Wall (s) | Arena |
|---|---:|---:|---|
| (a) fixed-point self-emission (`-ffast --dump-c89`) | 20792 | 5.66 | pool=18871K, total=2921K |
| (b) full stdlib gate, compiler-only max (321 invocations) | 28836 | 0.32 | not exposed |
| (c) z9play `main.zig` `-fsafe` emit | 8140 | 0.36 | pool=4609K, total=2032K |

Row (b) is the maximum over 321 compiler invocations in the full `scripts/stdlib/verify_stdlib.sh`
gate; **0.32 s is that largest invocation's wall, not the full gate wall** (~153 s including gcc).
Whole-build and whole-gate process-tree maxima include gcc and are **not** compiler RSS. Arena
`total` is `perm + mod + scr`; `pool` is reported separately (not part of `total`).

Exact recipe, runnable from the repo root:

```bash
# build the fixed-point binary first
# M1 historical measurement; v123-era fixed point is 2fc64ffedb3ba5f4e8adf35896729e54 (figures last measured at seed v123 a567926c…, above); historical v135 fixed point is cf68f192900e7f6618c11e1712b74b3a (re-measured in the historical v135 section above; superseded by v156 9b0f17fb…)
FIXED_POINT_MD5=21c957730d268f1e7883176fa5413b65 \
  bash scripts/seed/build_from_seed.sh release/seed/zig1-seed.tgz /tmp/m1_build

# (a) compiler-only peak RSS + wall
rm -rf /tmp/m1_emit && mkdir -p /tmp/m1_emit
/usr/bin/time -v /tmp/m1_build/zig1_5_clean -ffast --dump-c89 \
  --output-dir /tmp/m1_emit sf/src/main.zig

# arena (separate run; exposes pool/perm/mod/scr/type_db/total)
rm -rf /tmp/m1_emit_arena && mkdir -p /tmp/m1_emit_arena
/tmp/m1_build/zig1_5_clean --markers --track-memory -ffast --dump-c89 \
  --output-dir /tmp/m1_emit_arena sf/src/main.zig 2>&1 | grep 'track-memory:'
```

**Compiler target:** **<16 MB goal; tracked per Phase 1 milestone.** The current v183
fixed-point `-ffast` self-emission fails on both axes: D-fast 21,584 KiB RSS (21.1 MB;
+5.1 MB over) and `-s0` `pool` 19,519K (19.1 MB; +3.1 MB over); D-safe is 22,188 KiB
RSS (21.7 MB; +5.7 MB over). The historical v156 fixed point measured 21,516 KiB RSS
(21.0 MB; +5.0 MB over) and pool 20,358K (19.9 MB; +3.9 MB over). The historical v135
fixed point `cf68f192…` measured 20,716 KiB RSS (20.2 MB; +4.2 MB over) and pool
18,677K (18.2 MB; +2.2 MB over). The historical v123-era fixed point `2fc64ffe…`
measured 20,348 KiB RSS (19.9 MB; +3.9 MB over) and pool 18,416K (18.0 MB; +2.0 MB
over); the historical M1 (`21c957…`) also failed on both axes: 20,792 KiB RSS (20.3 MB;
+4.3 MB over) and pool 18,871K (18.4 MB; +2.4 MB over).

**Demo RAM budget (Phase 1):** **16 MB target / 32 MB hard ceiling, enforced with
`ulimit -v 32768` + recorded peak RSS**.

## Minimum Requirements
| Requirement | Linux | Windows 9x |
|---|---|---|
| **RUNNING `zig1`** (compiling a program with a released binary) | `zig1` binary + the 130-file std `lib/` set next to it (`std.zig` + 129 `std_*.zig` + `manifest.md5`; auto-discovered; current v183 seed); fresh v183 medians: D-safe **11.43 s / 22,188 kB**, D-fast **11.16 s / 21,584 kB** at `-s0`; `-s0` `pool` 19,519K / 19.1 MB; the <16 MB goal is not met | **No Windows/Win9x compiler binary ships in 0.30.0** (waived/excluded per `W32_WAIVER.md`); build from `zig1_seed_w9.zip` C source/scripts with OWC/MSVC/MinGW on a Windows host; Windows runtime not measured/claimed — Wine is evidence only |
| **BUILDING the compiler from source** | gcc (C89) for the emitted C — fresh v183 **Row E 10.74 s / 187,172 kB** (~183 MB peak); rebuild from the committed seed (no zig0) | no 0.30.0 prebuilt Windows compiler binary; historical 0.21.2 operator-built binaries are not part of 0.30.0; `zig1_seed_w9.zip` provides C source/scripts for Windows-hosted builds |

> **At v183/0.30.0, Linux `zig1` self-compiles at ~21.6 MB peak RSS / ~19.1 MB pool at `-s0`
> (D-safe ~22.2 MB) — the <16 MB compiler goal is not met, and the old ~16 MB RUN claim no
> longer holds.** Building the compiler from source remains dominated by the gcc backend
> (fresh v183 Row E ~183 MB; historical v135 Row E ~177 MB; older self-host gcc step ~157 MB;
> see the gcc caveat above), so a 16 MB machine cannot build it from source. Running
> (compiling programs) and building (recompiling the compiler) have different memory
> profiles; do not assume a small-RAM era machine that can run the released binaries can
> also build them.

## PII/PIII Time Estimates
Engineering estimates — not measurements. Clock-scaled from the table above via
`T_p = T_m × f_m/f_p × k` (`k` = 1.0 default uncertainty multiplier; `f_m` = 4.0 GHz conservative
single-core figure for the 7700X; PII representative 300–450 MHz, PIII 700–1000 MHz). Each entry
is a range spanning the clock band; the low end is the k=1.0 clock-only lower bound.

Current v183 / Z98 0.30.0 estimates (Task 10, 2026-12-20; engineering estimates, not measurements):

| Row (median `T_m`) | PII 300–450 MHz (s) | PIII 700–1000 MHz (s) |
|---|---|---|
| D-safe — `zig1 -s0` self (11.43 s) | 101.6 – 152.4 | 45.7 – 65.3 |
| D-fast — `zig1 -s0 -ffast` self (11.16 s) | 99.2 – 148.8 | 44.6 – 63.8 |
| E — gcc `-m32` compile+link (10.74 s) | 95.5 – 143.2 | 43.0 – 61.4 |

Historical v135 estimates, superseded by v156 and current v183 (0.20.0-era estimates are retained in the 0.20.0 release notes):

| Row (median `T_m`) | PII 300–450 MHz (s) | PIII 700–1000 MHz (s) |
|---|---|---|
| D-safe — `zig1 -s0` self (6.91 s) | 61.4 – 92.1 | 27.6 – 39.5 |
| D-fast — `zig1 -s0 -ffast` self (6.73 s) | 59.8 – 89.7 | 26.9 – 38.5 |
| E — gcc `-m32` compile+link (9.56 s) | 85.0 – 127.5 | 38.2 – 54.6 |

**Methodology.** Each row was run 3× under `/usr/bin/time -v` on the reference machine (AMD Ryzen 7
7700X — see machine statement), in fresh scratch directories with fresh output names per repetition
to defeat any incremental caching; the median wall-clock ("Elapsed (wall clock)") and median peak
RSS ("Maximum resident set size (kbytes)") are reported. The PII/PIII figures are clock-scaled
engineering estimates computed as `T_p = T_m × f_m/f_p × k`, where `T_m` is the measured median wall
time on the reference machine, `f_m = 4.0 GHz` is a conservative single-core figure for the 7700X,
`f_p` is the target-era representative clock (PII 300–450 MHz; PIII 700–1000 MHz), and `k = 1.0` is
the default uncertainty multiplier. Each entry is a range spanning the platform's clock band; the
low end is the k=1.0 clock-only lower bound. Memory-bound phases (notably Row E, the gcc backend at
~183 MB measured at v183; historical v135 ~177 MB) scale worse than the clock ratio on small-RAM
era machines where paging dominates — apply 1.5–3× as the stated upper rationale (roughly up to
~430 s on PII and ~184 s on PIII at the worst end for v183 Row E). **These are engineering
estimates; verify on the operator's real VM.**

## Getting Started / Building from Source / Building a Program
Two workflows: run a released binary, or build `zig1` from the source archive.

**Build `zig1` from source** — download the release source archive **`zig1_src.tgz`** (linux) or
**`zig1_src.zip`** (win9x-unpackable). It contains the full compiler source tree (`sf/src/*.zig` +
`sf/src/include/`), a `RELEASE_README.txt` with the exact where/how build commands, and a
`lib/` std payload. The current repo seed is **v183** with **130** std `.zig` files; the historical
0.21.2 release source archive carried 51. This source is a Zig-subset program, **not** directly compilable by a C toolchain: the
seed model is the only rebuild path — rebuild it from the committed seed
`release/seed/zig1-seed.tgz` with only `gcc` via
`bash scripts/seed/build_from_seed.sh release/seed/zig1-seed.tgz <out_dir>` (two-hop fixed-point
closure; zig0 is retired). For the legacy bootstrap (`zig0`) toolchain build, see
[archive/zig0/README_zig0_bootstrap.md](archive/zig0/README_zig0_bootstrap.md) and [archive/zig0/docs/Building.md](archive/zig0/docs/Building.md).

**Compile a program with `zig1`** — `zig1 -o <dir> prog.zig` emits a **complete self-contained
C89 tree** (needed-only modules + runtime/platform headers + runtime sources) and a companion
`build_target.sh`. Then build it:
```bash
zig1 -o out hello.zig
sh out/build_target.sh          # or: ./out/build_target.sh after the first run
./out/prog
```
`build_target.sh` compiles the emitted `<dir>/*.c` with `-I .` and links the emitted runtime
objects, so no repo include path and no hand-listed runtime trio are needed. `--dump-c89` is now a
**debug alias**: on its own it writes a single C file to stdout; with `-o <dir>` it writes
per-module `.c`/`.h` files.
(For the current repo seed, install the **130 std `.zig` files** — `std.zig` plus 129 `std_*.zig` —
plus `lib/manifest.md5` next to the `zig1` binary in a `lib/` dir for `@import("std")`; the
historical 0.21.2 release shipped 51 files. Windows users pass `-I <lib>` explicitly.)
The authoritative, always-verified command set lives in [docs/sf/QUICK_REF.md](docs/sf/QUICK_REF.md);
the build script is `scripts/seed/build_from_seed.sh`. The 0.30.0 release binary `zig1_linux32`
ships with a sibling `lib/` and `MANIFEST.txt` (md5/sha256/sizes) under git-ignored
`release/staging/0.30.0/`; no Windows/Win9x compiler binary is shipped for 0.30.0 (waived/excluded
per `W32_WAIVER.md`).

**Historical release artifacts (0.21.2, seed v135; historical — not part of 0.30.0; separate from the current v183/130-file repo seed — see [Determinism](#determinism))** — `zig1_linux32` (md5 `cf68f192900e7f6618c11e1712b74b3a`, the v135
fixed point); `zig1_w32.exe` (OpenWatcom static CLIB, md5 `3e944a2c4d4842422ff9108d534a9f42`);
`zig1_w32_msvc.exe` (MSVC 6 `/MT`, md5 `1141ecbf15e720da955b0434eeb8624d`); `z98_mingw_crt_w32.exe`
(MinGW CRT, md5 `f08ddae7fc7924e7a372174c437ed380`; requires `msvcrt.dll`);
`z98-0.21.2-win9x-binaries.zip` (the three compilers + hashes); `src_c_zig1_linux.tgz` /
`src_c_zig1_w32.zip`; `zig1_src.tgz` / `zig1_src.zip`; the v135 seed archives `zig1-seed.tgz` /
`zig1_seed_w9.zip`; the 51-file `lib/` (manifest md5 `62008632c1f057c42b04bf5883f6da5d`); and
`MANIFEST.txt`. No zig0 ships in 0.21.2.

## Command-Line Flags
`zig1`'s flag set (the self-hosted compiler; for the `zig0` bootstrap flags see
[archive/zig0/README_zig0_bootstrap.md](archive/zig0/README_zig0_bootstrap.md)):

| Flag | Purpose |
|---|---|
| `-o <dir>` / `--output-dir <dir>` | Output dir for emitted `.c`/`.h`; setting it turns on default C89 emission (needed-only modules + self-contained runtime + `build_target.sh`) |
| `--dump-c89` | Emit C89 (debug alias): single-file to stdout, or per-module `.c`/`.h` when `-o` is set |
| `-I <dir>` / `--lib-dir <dir>` | Add a module search dir for `@import` (importer dir, then `-I` dirs in order, then `<exe_dir>/lib`, then CWD) |
| `-osl` / `-osw` | Target OS: linux (default) / windows; folds `@isWindows()` |
| `--target <linux\|windows>` | Alias for the target OS |
| `-fsafe` | **Default.** Enable the six runtime checks (cast / div-mod / shift-count / null-unwrap / index-OOB / integer-overflow) and the `undefined` `0xAA` poison fill |
| `-ffast` | Disable the six runtime checks and poison fill (used for the compiler self-build). `unreachable`/`@panic` still trap in both modes |
| `-s<N>` | Spill level 0–6 (default `-s0`): how many of the six compiler-state spills live in RAM instead of `.zig1_*.tmp` disk files. Deactivation order S-AST → S-LIR → S-HASH → S-RES → S-SIDE → S-EXTRA. Higher `-s` = more RAM, less disk I/O; emission byte-identical in every mode. **Current v183/0.30.0 ladder (Task 10 fresh, `-ffast --markers --track-memory`, self-emission):** `-s0` pool=19519K (19.1 MB, all disk); `-s1` pool=52340K (51.1 MB); `-s2`/`-s3` pool=120916K (118.1 MB, `-mm128`); `-s4` pool=123988K (121.1 MB, `-mm128`); `-s5` pool=127060K (124.1 MB, `-mm128`); `-s6` pool=131156K (128.1 MB, `-mm160`; the 128 MB limit OOMed and is recorded). Historical v156 `-s0` pool=20358K (19.9 MB); historical v135 ladder: `-s0` pool=18677K (18.2 MB); `-s1` pool=50421K (49.2 MB); `-s2`/`-s3` pool=119477K (116.7 MB); `-s4` pool=123573K (120.7 MB); `-s5` pool=126645K (123.7 MB); `-s6` pool=131765K (128.7 MB, needs `-mm160`). Historical (superseded): v123-era `2fc64ffe…` pool=18416K/51407K/120400K/124496K/127568K/130640K; `553a39b4…` ≈ 13.8/33.1/70.0/73.0/74.0/77.0 MB pool; M1 `21c957…` `-s0` pool=18871K. Bare/non-digit/out-of-range `-s` = error rc=1 |
| `-mm<N>` | Hard pool budget in MB (default 64). Levels whose pool exceeds the budget abort with `memory limit exceeded` rc=3 (e.g. `-s2`..`-s5` need `-mm128`; `-s6` needs `-mm160`) |
| `-m <size>` / `--max-mem <size>` | Pool memory budget with k/M/G suffix |
| `--track-memory`, `--markers` | Memory tracking / pipeline markers (e.g. the `pool=` report line) |
| `-e <n>` / `--max-errors <n>` | Maximum errors before abort |
| `-q` / `--quiet` | Quiet mode |
| `-W` / `--warnings-as-errors`, `--warn-all`, `--warn-error` | Warning policy |
| `--color <mode>`, `--error-format <fmt>` | Diagnostic rendering |
| `--no-null-check`, `--no-lifetime-check`, `--no-leak-check` | Disable individual static analyzers |
| `--test`, `--sanity-test` | Compiler self-test / sanity-test mode |

Runtime safety defaults to `-fsafe`. The compiler self-build passes `-ffast`, so the compiler's own emitted C is not check-instrumented; a user program's emitted C (default `-fsafe`) will differ accordingly.

## Running Tests
- **Unit/analyzer tests**: the sf test binaries under `sf/src/tests/` (e.g. the analyzer test bin);
  plus `zig1 --test` / `--sanity-test`.
- **Corpus gate**: the corpus universe is listed by `scripts/corpus/list_corpus_dirs.sh`
  (manifest `repro/mi_matrix/EXPECTED_FAIL.md`, v296) — run `zig1 --dump-c89` + gcc `-c` per dir,
  classified OK/FAIL/GREEN per the QUICK_REF classifier. No corpus total is asserted here;
  historical measured classifications include the P5-M4A v168 measurement (1366 dirs = 1162 OK /
  62 GREEN / 142 FAIL / 0 ICE / 0 CRASH; the historical P5-M3 v166 measurement was 1358 dirs =
  1156 OK / 62 GREEN / 140 FAIL / 0 ICE / 0 CRASH, and the historical post-M2 v161 measurement
  was 1337 dirs = 1140 OK / 62 GREEN / 135 FAIL / 0 ICE / 0 CRASH).
- **Fresh v183 release verification (Task 10, 2026-12-20)**: `scripts/stdlib/verify_stdlib.sh`
  PASS (532 PASS / 0 FAIL over 532 dirs; crosscheck 10/10; binding gate 130 std files),
  `scripts/check_emit_support.sh` PASS (9/9), `scripts/release/check_repo_hygiene.sh` PASS
  (685 active docs / 6,676 active files), `prepare_p5_all_kit.sh` PASS (20 apps / 20 prebuilt
  EXEs / 120 wrappers / 2,238 C/H), and app-kit Win9x import gate 20/20 PASS.
- **Example matrix**: 30 `examples/z98` programs, 30/30 dump/gcc/link.
- **Golden fixtures**: 9/9 golden outputs.
- **Upgraded-showcase gate**: `scripts/closeout/verify_upgraded.sh` (A1–B7) gates
  `lisp_interpreter_upgraded` and `rogue_mud_upgraded` against their committed canonical/demo
  goldens (with `scripts/closeout/flush.c` for timeout-safe server output).
- The bootstrap-era root `./test.sh` runner is gone from this branch; the live suites above are the
  current verification surface. See [docs/sf/QUICK_REF.md](docs/sf/QUICK_REF.md) for exact commands.

## Minimal Distribution
To build a Z98 program on a target machine you need:
1. **`zig1`** — the self-hosted compiler binary. Z98 0.30.0 ships Linux `zig1_linux32`; no
   Windows/Win9x compiler binary is shipped for 0.30.0 (waived/excluded per `W32_WAIVER.md`).
2. **The std modules** — the shipped `lib/` set is **130 std `.zig` files** plus `manifest.md5`:
   `std.zig` plus 129 `std_*.zig` (`manifest.md5` md5 `c4d2cc2d2b3cbc662dd9f3d033cb75f0` for v183).
   `std.zig` re-exports the 17 core modules (`io`, `fmt`, `arena`, `str`,
   `mem`, `math`, `debug`, `net`, `async`, `bits`, `os`, `time`, `page`, `gpa`,
   `pool`, `buf`, `fold`); the by-path modules (**112** = 94 public/core + 17 `*_pal` companions
   + 1 internal `std_rootca_data` data module) are the same inventory documented
   under [Standard Library](#standard-library) above
   (linux: in a `lib/` dir beside the binary; windows: on the `-I` search path).
3. **Runtime sources & headers** — emitted into the program's output dir by `zig1 -o <dir>`
   (`zig_runtime.c`/`.h`, `zig_pal.c`, `c_exit.c`, `zig_compat.h`, and `net_prelude.h` when
   `std_net` is emitted); the canonical dev copies live in `sf/src/include/`.

## Documentation
- [docs/](docs/) — building, language spec, design, and reference docs.
- [sf/docs/initial_design/](sf/docs/initial_design/) — design intent as first thought (`Design_p2.md`,
  `TYPE_SYSTEM_p2.md`, `LIR_C89_Emission_p2.md`, and the design corpus); [sf/docs/tech_docs/](sf/docs/tech_docs/)
  records the observed implementation. The **QUICK_REF** cheat sheet with the authoritative
  build/compile/gate commands stays in [docs/sf/](docs/sf/).
- [docs/reference/Language_Spec_Z98.md](docs/reference/Language_Spec_Z98.md) — the Z98 language
  specification.
- [sf/docs/tech_docs/12_async_coroutines.md](sf/docs/tech_docs/12_async_coroutines.md) — the
  async/coroutine deep-dive (`@async*` builtins, step machine, `Context` ABI, `std.async`).
- [docs/superpowers/](docs/superpowers/) — plan/spec/design history for the self-hosted era.
- [repro/mi_matrix/EXPECTED_FAIL.md](repro/mi_matrix/EXPECTED_FAIL.md) — the mi_matrix corpus
  manifest (v296), paired with the canonical generator
  [scripts/corpus/list_corpus_dirs.sh](scripts/corpus/list_corpus_dirs.sh).
- [CHANGELOG.md](CHANGELOG.md) and [RELEASENOTES.md](RELEASENOTES.md) — current 0.30.0 release
  notes/changelog plus historical release history.
- [archive/zig0/README.md](archive/zig0/README.md) — retired `zig0` bootstrap archive layout,
  timeline, and active-input warning.
- [archive/zig0/MANIFEST.md](archive/zig0/MANIFEST.md) — full archived old-path/archive-path,
  category, evidence, and SHA-256 manifest.
- [docs/development/bootstrap-archive-audit.md](docs/development/bootstrap-archive-audit.md) —
  bootstrap classification, disclaimer, and active-dependency audit.
- [archive/zig0/README_zig0_bootstrap.md](archive/zig0/README_zig0_bootstrap.md) — the preserved bootstrap-era (`zig0`)
  README, kept byte-verbatim.

## Standard Library  [updated: 2026-12-20 — v183]
The Z98 standard library lives in `sf/src/`. The `sf/src` std set is **130**
files: `std.zig` plus **129** `std_*.zig`. `std.zig` re-exports **17** modules
(`io`, `fmt`, `arena`, `str`, `mem`, `math`, `debug`, `net`, `async`, `bits`,
`os`, `time`, `page`, `gpa`, `pool`, `buf`, `fold`); the remaining **112**
`std_*.zig` files are imported by path — **94** public/core modules (`std_asn1`, `std_audio`, `std_audio_core`, `std_base64`,
`std_bencode`, `std_bmp`, `std_cipher`, `std_crypto`, `std_ddraw`, `std_deflate`, `std_dinput`, `std_dsound`, `std_ecc`, `std_endian`, `std_file`, `std_fft`, `std_font8x16`, `std_gdi_capture`, `std_gfx`, `std_gfx_px`, `std_gfx_px_core`,
`std_heap`, `std_hex`, `std_hpa`, `std_hpack`, `std_http`, `std_http1`, `std_http2`, `std_http2_io`, `std_lz4`, `std_map`, `std_multipart`, `std_noise`,
`std_num`, `std_parse`, `std_path83`, `std_pathfind`, `std_physics`, `std_qr`, `std_rand`, `std_resident`, `std_rle`, `std_rootca`, `std_rsa`,
`std_shell`, `std_sntp`, `std_sort`, `std_state`, `std_stdin`, `std_stream`, `std_tcpip`, `std_time_sync`, `std_tls`, `std_tls_io`, `std_utf8`,
`std_win32_base`, `std_win32_gdi`, `std_win32_shell`, `std_wireguard`, `std_wsa_async`, `std_x509`, `std_zstd`, `std_json`, `std_image`, `std_zip`, `std_png`, `std_pngenc`, `std_jpeg`, `std_gif`, `std_tga`, `std_pnm`, `std_mldsa`, `std_mlkem`, `std_pq_hybrid`, `std_pq_test`, `std_shake`, `std_slhdsa`, `std_jsonw`, `std_upload`, `std_shell_clip`, `std_ui`, `std_gemini`, `std_irc`, `std_ipp`, `std_ps`, `std_pwg`, `std_xml`, `std_flow`, `std_html`, `std_ui_keys`, `std_dav`, `std_ws`, `std_rss`, `std_epub`) plus **17** platform companions
(`std_clipboard_pal`, `std_ddraw_pal`, `std_dinput_pal`, `std_dsound_pal`, `std_file_pal`, `std_gdi_capture_pal`, `std_gfx_clip_pal`, `std_gfx_core_pal`, `std_gfx_pal`, `std_gfx_px_pal`, `std_gfx_text_pal`, `std_os_pal`, `std_page_pal`, `std_resident_pal`, `std_shell_pal`, `std_stdin_pal`,
`std_time_pal`) and **1** internal `std_rootca_data` data module. v183 is the
P5M5 post-audit stdlib batch: adds `std_xml` (resumable pull parser), `std_flow`
(reader layout/pagination), `std_html` (subset parser), `std_ui_keys` (shared
key constants), `std_dav`, `std_ws`, `std_rss`, and `std_epub` (post-audit
scratch/index/listing fixes), with no new `std.zig` re-exports; the six
P5-M4D Part A by-path modules `std_ui` (native UI layout/diff/widgets),
`std_gemini` (Gemini response codec), `std_irc` (IRC line/message codec),
`std_ipp` (IPP request/response codec), `std_ps` (PostScript page/text encoder),
and `std_pwg` (PWG raster encoder) remain. The compiler fixed point is
`f6f7fc8adecc6c38802e2acfa04000aa`; the D38 unique top-level prefixes
`UI_MAX_CELLS`, `GFX_MAX_CELLS`, and `QR_MAX_CELLS` are retained.
The std set is 130 files / 129 `std_*.zig` / 17 re-exports / by-path 112 = 94
public/core + 17 PAL + 1 data; the fixture pin is 532 dirs, the fresh v183 gate
is 532 PASS / 0 FAIL, crosscheck 10/10, binding gate 130 std files, emit 9/9.
Hardware/Win98/OWC/MSVC/live services remain operator-only and are not claimed.
Historical stdlib notes (superseded by v183): v174 was the P5-M4C Task 15 regression-edge
hardening (v173 was the Task 9C
redirect-hardening fix; v172 was the redirect/replay hardening; v171 was the
P5-M4C publish-apps stdlib freeze; v170 was the P5-M4B PQ/TLS
constant-collision fix rotation): `std_http.HttpError.RedirectDenied`, full
`Location` normalization for absolute, protocol-relative, relative,
query-only, trailing/duplicate-slash, and dot-segment forms, `std_upload`
fail-fast `NonRetryable` mapping for `RedirectDenied`/`BadUrl`/`BadHeader`/
`TooLarge`, and a fixed `[16]Header` chunk copy (17+ rejected before I/O).
v173 adds initial-host suffix validation, absolute `Location` CR/NUL
rejection, trimmed sensitive-header matching, and relative `Location`
dot-segment normalization. v172 adds
`std_http` `RedirectPolicy`, `TransportFactory`, `ReplaySource`, and
`httpRequestBodyRedirectOver` for bounded 307/308 body-request redirects with
HTTPS/host policy, sensitive-header forwarding, and reset-before-replay;
`std_upload` adds `UploadSource.reset_fn`, `UploadRedirect`, and
`uploadPutRedirect` for the single-PUT IA path. v171 adds `std_jsonw` (streaming JSON writer
with `boolValue`/`nullValue` and invalid-UTF-8 rejection), `std_upload`
(resumable/chunked upload substrate; 64-bit lengths/offsets kept as `lo`/`hi`
pairs, `TooLarge` at/above 4 GiB for single-PUT uploads, CRC/rollback resume
state, redacted headers/URLs), and `std_shell_clip` (target-neutral clipboard
filter: printable ASCII + CR/LF/TAB, 32 KiB `MAX_CLIP`, dropped-control
count). `std_http` adds streaming PUT with `Expect: 100-continue`;
`std_pngenc` adds fixed-Huffman DEFLATE `encodeCompressed` (32 KiB greedy
LZ77, caller `workspace`); `std_qr` grows to v4-v6 with exact capacities
78/106/134 (`MAX_URL`, 134 accept / 135 `TooLong`) and every consumer buffer
(qrtool, z98res, z98drop, `std_resident`) is updated; and `std_shell`
adds `clipboardGetText` (bounded `OpenClipboard` retry, 32 KiB cap) for
bidirectional handoff. The 64-bit file-offset behavior is audited and pinned
(Windows fixture only; no new Linux fixture), and the IA/Bluesky/YouTube
credential-hygiene expectations (`--forget`, no secrets in logs/crash state)
are defined. The P5-M4B post-quantum/TLS surface above is unchanged. The
seven new P5-M4C fixtures took the full gate to 434 dirs / 0 failures,
crosscheck 10/10, emit 9/9; hardware performance was not claimed (no hardware
claim). The PngSuite host baseline remains **full-decode-only** (it calls
`std_png.decode` and does not exercise `decodeScaled` or `encodeCompressed`);
`stdlib_png_downscale_xmod` is the scaled-path gate and
`stdlib_pngenc_fixed_xmod` is the compressed-encode gate. `std_page` provides the portable page reservation API
(`pageInit`/`pageReserve`/`pageCommit`/`pageDecommit`/`pageRelease`), `std_gpa`
the TLSF/medium/large general-purpose allocator (default `target64`: 64 KiB
medium cap, 2 MiB chunks, 64 MB target; `align` a power of two in `[8, 4096]`;
`safe_checks` explicit, not implied by `-fsafe`), and `std_pool` a fixed-block
pool; thread-local storage (TLS) remains design-only and `.encrypted` is deferred. `std_crypto` provides streaming SHA-1/256/384/512, MD5,
CRC-32, HMAC-SHA256, HKDF, BLAKE2s, RC4, and modexp; `std_rsa` provides RSA PKCS#1 v1.5 / PSS verify over `std_crypto` hashes; `std_cipher`
provides ChaCha20, Poly1305, ChaCha20-Poly1305, AES-128, and AES-128-GCM (const T-tables);
`std_ecc` provides X25519, P-256 keygen/ECDH/ECDSA verify, and P-384 ECDSA verify; `std_asn1`
provides the streaming DER reader and `std_x509` certificate parsing, leaf-to-anchor chain
verification, SAN dNSName hostname matching, and the pinned trust-store loader; `std_tls`
provides the sans-I/O TLS 1.2/1.3 record layer and client handshakes (TLS 1.3 suites,
x25519, HKDF-Expand-Label key schedule, ECDSA/P-384/RSA-PSS CertificateVerify), ALPN
negotiation (`alpn_h2`, `tlsAlpnSelected`), and the opt-in `prefer_chacha20` suite/group
ordering; `std_tls_io` provides the nonblocking `TlsIo` socket driver over `std_net`
(handshake/read/write pumps returning `WouldBlock`); `std_hpack` provides full HPACK
decode with a literal-only encoder; `std_http2` provides the coroutine-driven HTTP/2
client (frames, connection reuse, multiplexing, flow control, transport close seam;
a non-suspending `http2Pump`, suspending `http2Wait`, leased streams released
with `http2Release`, and caller-owned `out.body` capacity capped at 1 MiB), and
`std_http2_io` provides the TLS+ALPN and h2c prior-knowledge transport adapters;
`std_wireguard` provides the sans-I/O WireGuard initiator (NoiseIK handshake, transport
data path, timers, replay window, and cookie consumption); and `std_tcpip` provides the
client-only userspace IPv4/TCP/UDP/DNS/ICMP stack driven by a sans-I/O poll pump. See the
guide for the library's model and an index that links each domain's detailed doc:


- [STD_README.MD](STD_README.MD) — the Z98 standard library guide and index.

## Example Showcase
`examples/z98/` carries the maintained example suite (matrix 30/30 dump/gcc/link), including
complete programs that exercise the language-wins features and the PAL/networking runtime:
- **`game_of_life`** — interactive simulation on the PAL UI layer.
- **`lisp_interpreter_curr`** and the upgraded **`lisp_interpreter_upgraded`** — a complete Lisp
  interpreter with tagged unions, deep switches and arena GC (upgraded edition adds committed
  canonical/demo goldens under `demo/`).
- **`json_parser`** — JSON parser exercising optional types and error handling.
- **`demo/tls_demo`** — real HTTPS fetch with the TLS 1.2/1.3 client, X.509
  validation, and the pinned trust store; Linux and `-osw` Win9x builds.
- **`demo/wireguard_demo`** — userspace TCP/IP (`std_tcpip`) through a real
  WireGuard tunnel to `mud_server`; Linux and `-osw` Win9x builds.
- **`mud_server`** — non-blocking telnet server over `std_net`, with one coroutine task per client.
- **`rogue_mud`** and the upgraded **`rogue_mud_upgraded`** — a networked roguelike (A* pathfinding,
  BSP maps, export symbols, coroutine NPC AI / per-client broadcast, and a `demo/` client/server pair
  `net_main.zig` / `net_demo_client.zig` using `std_net.createTcpClient`).
- **`z9git`** — a read-only Git client (local/`file://` plus smart HTTP(S) clone, log, checkout;
  shallow/partial clone, resumable prefix packs, and a bounded external-memory idx writer).
- **`z9zstddecomp`** — a single-shot zstd frame decompressor CLI (`std_zstd` frames, skippable
  frames, checksums, and RFC 8878 magic/raw dictionaries; bounded output and window caps).
- **`z98time`** — a no-CRT Win9x console clock-rescue tool (`--ensure`, `--status`, `--query`,
  `--set-manual`; SNTP + CRC-guarded state; operator checklist in `examples/z98/z98time/WIN98.md`).
- **`qrtool`** — a no-CRT QR-to-BMP exporter (`--capacity`, 1-bit BMP export, Windows-only
  `--show`; max 53 bytes; operator checklist in `examples/z98/qrtool/WIN98.md`).
- **`z98shot`** — a no-CRT Win9x screen-capture tool (on-demand 24-bit BMP,
  `--delay`/`--cursor`, 8.3 `SHOT.BMP`/`SHOT~N.BMP` reservation) that now
  streams through the shared `PixelSource` (GDI screen or headless `--pnm`);
  real-hardware pixel content is not claimed (operator evidence only).
- **`z98drop`** — a no-CRT Win9x HTTP upload/download drop server (token URL,
  4 connections, multipart upload to `C:\INBOX`, `/shots` outbox download;
  `--qr` opens a real resident QR window and falls back to a local BMP).
- **`z98res`** — the resident tray hub (clock/drop/shot tasks, URL/QR,
  Start-with-Windows toggle, shutdown flush; spawns no-arg `z98wall.exe --once`
  at startup and every 6 hours; in-process drop QR and LAN picker; operator
  checklist in `examples/z98/z98res/WIN98.md`).
- **`z98view`** — a no-CRT Win9x image viewer (PNG/JPEG/GIF/uncompressed BMP/TGA/PNM
  through the shared `std_gfx_px` tier; `--fit`, `--save`, `--esc-test`; window
  capped at 1600x1200; JPEG scaled IDCT / PNG row downscale to the target with
  a 2,000,000-pixel output cap). Real Win98 pixels are operator evidence only.
- **`z98wall`** — a no-CRT Win9x wallpaper composer/setter (FILL cover crop,
  deterministic date/credit watermark, exact screen-sized BMP,
  `SystemParametersInfoA` + `TileWallpaper=0`/`WallpaperStyle=0`; folder,
  `COLLECT\MANIFEST.INI` collection, and HTTPS fetch modes; target-sized scaled
  decode with the same 2,000,000-pixel cap and 24,000,000 B budget; `--resident`
  self-test only).
- **`z98zip`** — an optional no-CRT Win9x console ZIP list/extract tool
  (`std_zip` stored/deflate, CRC-32 verified, unsafe paths rejected); not
  required for the M4A exit demo.
- **`z98gem`** — a cell-native Gemini browser (`std_ui`/`std_gfx`, TLS +
  TOFU, address bar/document pane/status, links, back/forward, bookmarks).
  Pins are plaintext local state; a mismatch is a hard block and
  CertificateVerify/key possession is still enforced.
- **`z98irc`** — a native IRC client over TLS 1.3 with CAP/SASL PLAIN, a
  2000-line scrollback ring, completion/history/flood bucket, and
  reconnect/backoff; no DCC. IRC credentials are plaintext at rest through the
  shared credential slot and crash text is redacted.
- **`z98print`** — a native IPP/CUPS print client (`ipp://` plain HTTP on 631,
  `ipps://` TOFU with per-`(host, port)` pins). Text prints as Level 2
  PostScript; images use IPP/PWG raster or PNG/JPEG. No capture or resident
  spooler. Pins are plaintext local state.
- **P5M5 20-app kit** — the seed **v183** source kit (532 stdlib fixture dirs)
  includes `z98gem`, `z98irc`, `z98print`, `z98shot`, `z98dav`, `z98feed`,
  `z98epub`, and the earlier apps (20 apps total: 20 prebuilt no-CRT EXEs, 120
  wrappers, 2,238 generated C/H; `z98-0.30.0-p5-kit.zip`), with Win9x import
  gates, manifest wrappers, and `scripts/check_credential_hygiene.sh` extended
  to reject credential-to-log calls (string literals/help text and the IRC
  flood-token counter are exempt). Live capsules/servers/CUPS devices and real
  Win98 hardware remain operator-only and are not claimed; no live or hardware
  PASS is claimed.
- **`z9gb`** — a DMG (original Game Boy) and CGB (Game Boy Color) emulator, now at **P5
  (SM83 dynarec)**: CPU, MMU/timer/serial, scanline PPU, MBC1/MBC3(+RTC)/MBC5/MBC7,
  battery `.sav`/`.rtc` saves, DMG/CGB APU, CGB color palettes/attributes, VRAM/WRAM
  banking, double-speed, HDMA, a deterministic headless backend, plus a Win32 backend with
  DirectDraw presentation, DirectInput8 keyboard/gamepad (keyboard fallback), QPC pacing,
  DirectSound (WinMM `waveOut` fallback), and wired JOYP input; the Win32/x86 `--dynarec`
  uses a separate 1 MiB executable cache with interpreter fallback. MBC7 adds the 93LC56
  EEPROM and accelerometer window but tilt input is **not** wired (neutral `0x8000`);
  MBC5 rumble is decoded/masked with no motor feedback; MBC7 rumble is not implemented.
  CGB is opt-in with
  `--cgb`; a CGB-only cartridge requires it (`CgbRequired`, exit 2). Runs are unlimited
  by default: windowed stops on quit/`Esc`, while headless needs a finite `--frames N`
  to exit (`--frames 0` is unlimited and `--fb-out` is written only by a finite run).
  Bounded headless examples: `z9gb --headless --cgb --frames 600 --rom
  "Pokemon Crystal.gbc"`, `... --rom "Pokemon Pinball.gbc"`, and
  `z9gb --headless --frames 600 --rom "k_dl.gb"`. Gates:
  `tests/tier_dmg.sh` (`--all`, `--gates`), `tests/tier_cgb.sh` (CGB hard gates
  `cgb-acid2`, `cgb_sound`, `interrupt_time`), `tests/tier_dynarec.sh`,
  `tests/tier_smoke.sh`, `tests/tier_audio.sh --gate`, `tests/tier_win32.sh --smoke`,
  `tests/tier_perf.sh` (with `--compat --user-roms` for the dynarec workload matrix),
  plus `tests/measure_rss.sh` (`--cgb` for CGB measurements).
  Build/link prerequisites for Linux/*nix and Win9x are in
  [`examples/z98/z9gb/README.md`](examples/z98/z9gb/README.md); shipping Win32 builds
  pass `EXTRA_CFLAGS=-O2` to `scripts/win32_cross/cross_nocrt.sh`.
- Plus the classic single/multi-module programs (`hello`, `prime`, `fibonacci`, `days_in_month`,
  `heapsort`, `quicksort`, `sort_strings`, `mandelbrot`, `lzw`, `func_ptr_return`, `tco_*`).

See `scripts/closeout/verify_upgraded.sh` for the canonical/demo golden gates on the upgraded
showcase programs.
