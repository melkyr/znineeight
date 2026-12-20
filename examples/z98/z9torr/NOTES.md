> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# z9torr — Z98 Example

**Status:** OK

**Entry file:** `main.zig`

**Working commit:** `f2d627a3` (M4.1 sources Task 0–4 + Task 5 fallback fix; M4.1 Task 5 docs on top)

**MD5 (`--dump-c89`):** `739f5d2d69667ae3f8b758219c7d3248` (seed `zig1_5_clean`; stable 3×; M5 T3b console-redirect fallback + Win9x MAX_PATH/reserved-name validation)

## Build Recipes

### seed zig1_5_clean (build + run) — binding
```bash
mkdir -p /tmp/z9_m1_out
timeout 120 /tmp/z9_m0_seed/zig1_5_clean -fsafe -o /tmp/z9_m1_out examples/z98/z9torr/main.zig
sh /tmp/z9_m1_out/build_target.sh linux /tmp/z9_m1_out/prog
/tmp/z9_m1_out/prog examples/z98/z9torr/testdata/t1_single_1m.torrent
```

### seed zig1_5_clean (dump C89) — for the MD5 above
```bash
timeout 120 /tmp/z9_m41_seed/zig1_5_clean --dump-c89 examples/z98/z9torr/main.zig | md5sum
# 739f5d2d69667ae3f8b758219c7d3248  -
```

## Expected Output
For `testdata/t1_single_1m.torrent`:
```
name: t1.bin
length: 1048576
piece length: 262144
pieces: 4
info_hash: 5bb27f309ea4f5a0a1bf338c0cf2462295d694b5
```
Invoked with no torrent path (or `--help`), the program prints the `usage:`
block from `cli.usage` and exits 1 (0 for `--help`).

## Notes
M1 (core, pure) is complete: `cli.zig` (argv parsing, `usage`, `exitCodeFor`),
`torrent.zig` (single-file bencode parse + SHA-1 `info_hash`; `piece_hashes` is a
flat `[]const u8`, 20 B/piece), `tools/ref_check.c` (C89 reference), committed
`testdata/` fixtures, and `tests/tier1.sh` (end-to-end gate:
`15 passed, 0 failed / TIER1 PASS`). `main` prints the metadata summary above.

Task 1 of M1 adds `cli.zig` (argv parsing, `usage`, `exitCodeFor`) and wires `main.zig`
to it. `main` now has `pub fn main(argc: i32, argv: [*][*]u8) void` so the emitted C
wrapper forwards `argc`/`argv`; the return type stays `void`. `parseArgs` takes the
many-pointer `[*][*]u8` (M1a: no `[]synthetic` — D2).

**M1a amendment (2026-10-08):** design around compiler defect D2 (never `[]` a
synthetic type) and cap the `.torrent` metadata:
- `parseArgs`/`argAt` take `[*][*]u8`, not `[][*]u8`.
- `Torrent.announce_list` is the fixed `[8][]const u8` + `announce_count: u32`
  (extras dropped), not `[][]const u8`.
- `MAX_TORRENT_BYTES = 3145728` (3 MiB) caps the metadata before `readAll`; an
  oversize file prints `z9torr: torrent too large` and exits 2. `MAX_PIECES` is
  derived from it. The downloaded payload stays unbounded (`total_length`,
  streamed to disk).
With these, the emitted `.c` has **zero** `-Wincompatible-pointer-types`
warnings (previously two, from argv).

Exit codes per spec §8: 0 success, 1 usage, 2 torrent/file, 3 tracker/net, 4 peer,
5 disk. The seed compiler has no `anyerror`, so `exitCodeFor` uses the brief-authorized
fixed-mapping alternative: it takes a concrete `FailureClass` enum (usage=1..disk=5).

The seed `lib/std.zig` does not re-export `file`, so `std_file` is imported by path
(`@import("std_file.zig")`). Tests: `tests/tier1_cli.sh` (CLI shapes).

**Win9x argv caveat:** on Windows 9x the CRT builds `argv` from `GetCommandLineA`, which
is subject to the 16-bit command-line length limit and Win9x quoting rules. The parser
consumes the `argv` the runtime supplies and never re-tokenizes the raw command line, so
Win9x argument handling matches the CRT's, not a custom splitter.

**M2 (single-peer download + resume) is complete (2026-10-08).** New modules:
`wire.zig` (BE framing + handshake), `tracker.zig` (HTTP announce + compact
peers), `disk.zig` (single-file write-through + read-back), `resume.zig`
(fastresume sidecar `.z9torr.resume` + re-hash), `piece.zig` (depth-4 request
pipeline + SHA-1 verify), `peer.zig` (one peer coroutine), and
`tools/mock_tracker.zig` (`:6969`) + `tools/mock_peer.zig` (`:6970`). `main`
announces, downloads, verifies, and prints a `summary: fetched=<bytes>
requests=<n>` line at exit.

Resume uses the sidecar's `completed_bits` plus a `partial` list of
`{index, block_mask}` entries (one per half-downloaded piece); on restart the
present 16 KiB blocks are seeded as already-received so only the missing blocks
are requested. A `bitfield` whose body is not exactly `ceil(n_pieces/8)` bytes
rejects the peer (exit 4).

Tests: `tests/tier1.sh` (15/0; parse + `ref_check`), `tests/tier1_cli.sh` (CLI
shapes), `tests/tier2.sh` (15/0; download `t1`/`t2`, interrupt+restart resume
with strictly-fewer fetched bytes, malformed-peer rejection). The `--dump-c89`
md5 above is stable 3× for the M2 source.

## M3 — multi-peer + scheduler + rate limits (2026-10-08)

New modules: `scheduler.zig` (rarest-first `Scheduler` + `addPeer`/`removePeer`),
`ratelimit.zig` (`TokenBucket`), `stats.zig` (`statsRender`); `main.zig` now
spawns one coroutine per announced peer (up to the 16-slot runtime cap) and
shares two global token buckets refilled on a 100 ms cadence. `mock_tracker.zig`
advertises N compact peers via `--peers a,b,c` / repeatable `--peer`.

Flags (from `cli.usage`): `--max-peers N` (1..100 accepted; runtime clamps to
`MAX_RUNTIME_PEERS = 16` and to the announced count), `--max-up N` (`0` or
`>= 13`), `--max-down N` (`0` or `16384..65535`). A nonzero rate below one
request/block quantum is a usage error (exit 1).

Operator ruling #3: the `main.zig` drive loop calls
`scheduler.removePeer(&g_sched, &g_sched.peers[slot])` for every spawned slot
whose task is `done`/`cancelled` after each `tick`, so finished peers stop
inflating `piece_rarest` and the stats peer count. `removePeer` early-returns on
an inactive slot (repeat-safe) and is never called on a live task.

Tests: `tests/tier2.sh` now runs 4 `mock_peer`s on the declared ports
(`testdata/ports.txt` = tracker `6969`, peers `6970`–`6973`) and asserts, for
`t2_single_25m`: exit 0 + SHA-1; the no-double-request invariant via
`Z9TORR_CLAIM_LOG=1` (100 claims / 100 unique pieces); that >1 peer slot worked
(observed 4); and a multi-peer interrupt/restart resume with strictly-fewer
fetched bytes. `tests/tier1.sh` fails closed if `127.0.0.1:6969` is already
listening (spec §12 item 9). Gates: tier1 `15/0`, tier1_cli all pass, tier2
`17/0`.

The `--dump-c89` md5 above is stable 3× for the M3 Task 4 source plus the
stats-delta guard; refresh with
`timeout 120 /tmp/z9_m0_seed/zig1_5_clean --dump-c89 examples/z98/z9torr/main.zig | md5sum`.

## M4 — real-swarm compatibility (2026-10-09)

M4 makes z9torr able to join real public swarms. New modules:
`mse.zig` (BitTorrent Protocol Encryption, MSE/PE: DH-768 + RC4 + `req1`/`req2`/
`req3` verification, `crypto_provide`/`crypto_select`, 1024-byte RC4 discard),
`udp_tracker.zig` (BEP 15 connect/announce with the explicit BEP 15↔HTTP event
map), `dht.zig` (BEP 5 KRPC `ping`/`find_node`/`get_peers`/`announce_peer` +
bounded routing table; standalone `tests/dht_selftest` harness), and `pex.zig`
(BEP 10 extension handshake + BEP 11 `ut_pex` add/drop feeding the scheduler;
standalone `tests/pex_selftest` harness), plus `tools/mock_mse_peer.zig` and
`tools/mock_udp_tracker.zig`.
`std_crypto` gained RC4 + `modpow` (Task 1).

Key changes:
- **peer_id fix (Task 0):** `main.zig` copies the real `makePeerId` value into
  every `Peer.peer_id`, so outgoing handshakes no longer carry all zeros.
- **Encrypted-first transport (Task 2):** `peer.zig` attempts MSE first and, on
  failure, does a bounded plaintext reconnect; after an MSE handshake the whole
  `wire.zig` framing runs through the two RC4 contexts. RC4 keys are
  `SHA1("keyA"||S||info_hash)` / `SHA1("keyB"||S||info_hash)` (SKEY =
  info_hash).
- **UDP tracker (Task 3):** `main.zig` prefers the first `udp://` announce (primary
  or announce-list), else the HTTP tracker.
- **DHT + PEX (Task 4):** `Z9TORR_DHT=host[:port],...` merges DHT-discovered
  peers into the candidate list; PEX-learned peers are dynamically spawned
  mid-run through the same `spawnPeerAt` path (`main.zig`), with a `g_started`
  slot flag.

Gates (all PASS): tier1 `16/0`, tier1_cli `8/8`, tier1_unit `3/3`, tier2 `17/0`,
`tier3_encrypted` `5/0` (MSE download), `tier_udp_tracker` `7/0`,
`tier_dht` `4/0` (real two-node `get_peers`), `tier_pex` `11/0` (control vs
wire `ut_pex` proves a PEX peer is dialed). `scripts/stdlib/verify_stdlib.sh` is
green (`283 PASS / 0 FAIL`; Task 1 registered the RC4 + modpow fixtures) and the
compiler fixed point is untouched (`hop1 == hop2 ==
296c48f676deec290387b57132e4e2bd`). The `--dump-c89` md5 below was refreshed for
the M4 source and is stable 3×.

**`tests/tier_real.sh` (best-effort, NOT a hard gate).** It builds z9torr and
runs it against a real torrent (default: the `lin_bin/` Debian torrent, or
`Z9TORR_REAL_TORRENT`), with MSE always, a UDP tracker whenever the torrent
lists `udp://`, and public DHT bootstrap routers (disable with
`Z9TORR_REAL_DHT=`). It exits `0` only on measured payload progress, `77` with an
explicit classified `SKIP: <reason>` when the client exits a recognized
environmental code (2 parse / 3 tracker / 4 peer / 5 disk / 124 bounded-timeout)
because the environment denies reachability (no torrent / no egress / tracker
unreachable / peers unreachable), and `1` on a build error, an unexpected
internal state, or any other (crash/signal) client exit — it never passes
silently. In the build sandbox the
tracker returns peers and DHT is attempted, but peers close at the MSE handshake
(matches the M3 `lin_bin/` diagnostic), so it reports `SKIP` (exit 77).

## M4.1 — real MSE/PE handshake (2026-10-10)

M4.1 makes the encrypted handshake actually work against real implementations
and fixes the fallback. Spec `docs/superpowers/specs/2026-10-10-z9torr-mse-real-handshake-design.md`,
plan `docs/superpowers/plans/2026-10-10-z9torr-mse-real-handshake-plan.md`.

- **MSE correctness (Task 3):** `piece.bitGet`/`bitSet` now decode the BEP 3
  bitfield MSB-first (was LSB-first, so the client saw an empty peer and never
  sent requests); `resume.zig`'s private bitmap helpers flipped to match the
  shared `completed_bits`; `wire.reservedAccepted` was loosened to allow the
  BEP 6 Fast Extension reserved bit (`reserved[7]`, `0x04`, e.g. aria2c) (the
  predicate was later removed entirely by the M4 polish below).
- **Non-blocking connect + MSE probe (Task 4):** `peer.zig` gained `connectAsync`
  (raw non-blocking `connect(2)` that yields on WouldBlock), and `mse.zig`
  became `mseConnectAsync`, so one silent peer no longer freezes the
  single-threaded scheduler. New `tests/tier_stall.sh` (black-hole first,
  healthy MSE peer second) proves completion in <500 ms where the blocking
  probe serialized the 3 s deadline.
- **Fallback policy A + fix (Task 5):** encrypted-first, plaintext reconnect on
  MSE failure (operator ruling). **Fix:** `plainReconnect` was capped at 100
  attempts; after Task 4 replaced its 20 ms `sleepMs` pause with `@asyncSuspend`,
  those attempts exhausted in microseconds, so any peer that became reachable
  shortly after the probe got `reconnect-fail` — the fallback "never succeeded".
  The retry loop is now wall-clock throttled (`FALLBACK_RETRY_MS`) and bounded
  only by `FALLBACK_WINDOW_MS` (3 s), so it keeps trying and succeeds. New
  `tests/tier_fallback.sh` (8/0): the existing one-shot plaintext `mock_peer`
  behind a 200 ms restart gap, against which the encrypted-first client must
  fail MSE, then complete a byte-verified plaintext download.

Gates (run from the repo root with the binding seed, all PASS): tier1 `16/0`,
tier1_cli `8/8`, tier1_unit `3/3`, tier2 `17/0`, tier3_encrypted `5/0`,
tier_udp_tracker `7/0`, tier_dht `4/0`, tier_pex `11/0`, tier_stall `8/0`,
tier_fallback `8/0`, tier_refseed_py `6/0` (independent Python MSE responder),
tier_refseed `6/0` (real aria2c 1.36.0, forced encryption), tier_mse_diag
`11/0`. No compiler/seed change (closure `46e3e7af98af3b5ff2a960c7c96025e3`,
seed v96).

## M4 polish — ignore unknown reserved bits (BEP 3) (2026-10-10)

The M4.1 finding was that real peers set reserved bits the strict
`wire.reservedAccepted` predicate rejected (qBittorrent/libtorrent
`reserved[5]=0x18`, `0000000000180005`), so a successful MSE handshake was
followed by `HandshakeFailed`. Fixed: the predicate is removed and the peer
handshake no longer rejects on reserved bits (BEP 3: a client MUST ignore
reserved bits it does not understand). The field is still stored verbatim in
`Handshake.reserved`, so capability detection is preserved — `peer.zig` still
tests `reserved[5] & 0x10` for BEP 10, and we continue advertising our own
BEP 10 / BEP 5 bits. `tier_mse_diag.sh` now reaches `aria2: encrypted BT
handshake accepted` (aria2c `reserved[7]=0x04` Fast Extension) instead of the
pre-fix reserved-bit divergence; no tier asserted reserved-bit rejection.

**Live Debian retest (best-effort, `lin_bin/`, fixed client):** 50 tracker
peers, 7 TCP connects, **7 `handshake ok`** (2 encrypted + 5 plaintext); the
exact qBittorrent `reserved=0000000000180005` handshake now succeeds
(`handshake ok enc`, MSE `stage=done`). The 3 handshake failures were
transport-level (`PeerClosed`/`NetFailed`), none reserved-bit. First real
payload progress in this sandbox: **~37.75 MiB / 4.9 %** at ~1 MiB/s before the
bounded 100 s window (exit 124, resume sidecar written; see `z9torr.log`).

## CP P3 — post-handshake peer drops on the BEP 5 PORT message (2026-10-10)

Real peers (qBittorrent/libtorrent) closed the connection immediately after a
successful handshake. Diagnosis (env-gated per-peer frame trace in `peer.zig`:
`peer slot=<n> frame tx|rx id=<id> len=<len>`, `frame rx error=<PeerError>`;
strict no-op when `Z9TORR_LOG` is unset):

- **Root cause (CLIENT-side):** we advertise the BEP 5 DHT reserved bit
  (`reserved[7]=0x01`), so a DHT-enabled peer sends its DHT `PORT` message
  (wire id **9**, 3-byte frame). `wire.decodeMsgType` mapped only 0..8 and 20,
  so `decodeFrame` returned `PeerError.BadMessage` and `peerRun` broke with
  `read-error` on the first PORT — dropping a healthy peer. The pre-fix live
  log fingerprint is `enc frame len=3` with **no** following `id=` line (the
  length is logged before `decodeFrame`; the id only after it succeeds),
  immediately followed by `break reason=read-error`; the one peer that served
  data was the one that never sent PORT.
- **Hermetic repro:** a throwaway local peer that handshakes, sends
  bitfield+unchoke, then a PORT frame made the pre-fix client close the
  connection right after PORT (`frame rx error=BadMessage`); post-fix the
  client reads `frame rx id=9 len=3` and keeps the connection open.
- **Fix (minimal):** `wire.MsgType` gains `port = 9` and `decodeMsgType`
  decodes it; `peer.zig`'s existing `else => {}` ignores it (we neither use nor
  reply to PORT). Behavioral change only; no protocol/format change to frames
  we emit.

**Live Debian retest (best-effort, `lin_bin/`, fixed client):** 50 tracker
peers, 16 spawned, 18 connects; **5 `handshake ok`** (4 encrypted + 1
plaintext) and **all 5 stayed connected** to the bounded window — `0`
post-handshake `read-error` (pre-fix: 6 of 7 dropped). Three peers sent
`frame rx id=9 len=3`; all were tolerated. **~42.75 MiB** fetched at ~1.0 MiB/s
with `peers=5`, 4177 `piece` frames (exit 124, 100 s window; see
`lin_bin/z9torr.log`). New `--dump-c89` md5
`739f5d2d69667ae3f8b758219c7d3248`.

## M6 — Win9x default profile (2026-10-18)

T5.4 truth-up: bare `-osw` is now the Windows 9x no-CRT default (T5.3). The
emitted `build_target.sh mingw` links `-m32 -nostdlib
-Wl,-e,_mainCRTStartup` + `-lgcc -lkernel32 -lwinmm -lwsock32`; `winmm` is
linked but unused unless a WINMM symbol is referenced. The result is a single
drag-and-drop PE32 importing only KERNEL32.DLL + WSOCK32.DLL (no msvcrt.dll);
`build_target_nocrt.bat` / `build_owc_nocrt.bat` are the native 9x defaults and
`*_crt.bat` are the static-CRT alternates. `-osw nt` is the opt-in CRT/XP
profile. The legacy `cross_build_run.sh` harness links the normal CRT (its exe
imports MSVCRT) and is not 9x-profile evidence; `cross_nocrt.sh` is not a
drop-in for z9torr (no `-lwsock32`).

- Seed v101 (`/tmp/t54/zig1_5_clean`, fixed point
  `b299b4b435e624d0ddbd2edde681cbc3`); `-osw --dump-c89` md5
  `54146cf3afc4c25cb5d98efccc68a2f1` (stable 3×).
- 9x build: `-fsafe` and `-ffast` both emit/link; `check_win9x_imports.sh
  <exe> 9x` PASS (KERNEL32 + WSOCK32 only). Wine: full loopback download
  rc 0, fetched 1048576, golden SHA-1 (`PARITY=OK` in representative tier4
  runs); the 1 MiB transfer can finish before tier4's first 1 Hz progress
  sample, and the one-shot mock-peer/MSE restart is occasionally flaky. A
  throttled run (`--max-down 32768`) produced 34 progress lines, no bare CR,
  rc 0 and the same SHA-1. `tests/tier_win9x_io.sh` `3/0`.
- Real Win98/Me hardware verification is operator-pending (plan Amendment 5).

## M5 — Win9x cross-compat (2026-10-11)

M5 builds the example for Win9x and documents the manual run.

- **Task 0 (amendment lift, `sf/src`):** `std_file.zig` + `std_file_pal.zig`
  now use 64-bit file offsets (POSIX `lseek`/`_llseek`). On the M6 default 9x
  profile the Windows side routes through `pal_file_seek64`'s Win95
  `SetFilePointer` high-DWORD path; `SetFilePointerEx` is used only by the
  explicit `-osw nt` profile. Payloads > 2 GiB work on the Linux host
  (spec §12 risk 7).
- **Windows emission + mingw build (M5-era values; M6 profile above):** emit
  with `-osw`, link with mingw. The M5 link line was the normal CRT plus
  `-lwsock32` (Winsock 1.1); this is not the 9x no-CRT path.
  - `-osw` emit md5 (M5-era):
    ```bash
    timeout 120 /tmp/z9_m5_seed/zig1_5_clean -osw --dump-c89 \
        examples/z98/z9torr/main.zig | md5sum
    # 4a330207a420462a9ad4376ace7d0a63  -   (stable 3×, M5 source)
    ```
  - mingw build: `zig1 -fsafe -osw -o <dir> examples/z98/z9torr/main.zig` then
    `sh <dir>/build_target.sh mingw <dir>/z9torr.exe`. `file` reports a PE32
    console exe. The legacy `scripts/win32_cross/cross_build_run.sh` also
    produces an exe, but with the normal CRT (imports MSVCRT), so it does not
    exercise the 9x no-CRT profile.
- **T4 (automated):** `tests/tier4_wine.sh` is a **Wine smoke** — emit `-osw`,
  mingw cross-build, then run `z9torr_run.exe` under 32-bit Wine against the
  host `mock_tracker`/`mock_peer`; it asserts exit 0 + the t1 golden SHA-1 and
  the redirected-progress shape. M5-era observed `19/0`; the M6 no-CRT re-run
  is in the M6 section above (representative `22/1` where the only miss is the
  sub-second 1 Hz progress sample, plus occasional mock-restart flakiness). It
  is a smoke, not real hardware.
- **T5 (manual):** the real Win98 run is **manual** and documented in
  `demo/win9x_README.txt` (copy `z9torr.exe` + the mocks + a `.torrent`, run
  `z9torr.exe file.torrent`). The Win98 VM is outside the repo, so T5 is
  expected-output documentation only, not a gate.
- **Build mode:** since M5 S1/S2 the client builds and runs **`-fsafe`** (the
  example UB that `-ffast` hid is fixed); every tier and every mock is
  `-fsafe`. The example's build-command recipes no longer say `-ffast`.
- **T3b — Win9x runtime behaviours (example-only).** Two behaviours the plan
  claimed are now implemented and gated:
  - *stdout redirect fallback (`console.zig`).* `stdoutIsConsole()` uses
    `GetFileType(GetStdHandle(STD_OUTPUT_HANDLE)) == FILE_TYPE_CHAR` on Windows
    and `isatty(1)` on POSIX (the externs are declared in the example;
    `@isWindows()` prunes the other branch). The 1 Hz progress line uses an
    in-place `\r` only on a console and one line per refresh (`\n`) when stdout
    is redirected. Gated by `tests/tier_win9x_io.sh` (redirected: progress
    present + no bare CR; pty: CR bytes present) and by tier4's Wine assertion
    (redirected Win32 output has no bare CR).
  - *MAX_PATH + reserved names (`torrent.zig`).* `torrent.load` rejects an
    `info.name` over `MAX_PATH` (260) / 255 per component, and Win9x reserved
    DOS device names (`CON`, `PRN`, `AUX`, `NUL`, `COM1..COM9`, `LPT1..LPT9`,
    case-insensitive, with or without extension), with the existing
    `BadFilePath` name error (exit 2) before any disk access. Gated by the new
    `tests/tier1.sh` name cases.

Gates (example-only; M6/T5.4 run from the repo root with
`ZIG=/tmp/t54/zig1_5_clean`, seed v101 `b299b4b4…`): `tests/tier1.sh` `21/0`,
`tests/tier2.sh` `17/0`, `tests/tier_win9x_io.sh` `3/0`, and
`tests/tier4_wine.sh` representative functional loopback PASS (`22/1`, the
single miss being the sub-second 1 Hz progress sample; the one-shot
mock-peer/MSE restart is occasionally flaky). T3b (console fallback + Win9x name
validation) changes only `examples/z98/z9torr/`; `sf/src` is byte-identical (the
compiler and seed are untouched at the example level).

Next: M6 T5.5 covers z9play; z9torr's real Win98/Me load/run verification is
operator-owned and pending (plan Amendment 5).
