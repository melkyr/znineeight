> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# Z98 Standard Library — User Guide

The Z98 standard library is the set of `std_*.zig` modules shipped with the
self-hosted `zig1` compiler. It is written in Z98 — a deliberately concrete
subset of Zig — and compiled in-process, on demand, when a user program imports
a module. The module sources in `sf/src/std_*.zig` are the source of truth; this
page is the curated entry point, and each domain has its own detailed doc under
[`sf/docs/std_lib/`](#domain-docs).

Because Z98 has no generics, the library is **concrete**: each function and
container is written for exact types (`u32`, `[]const u8`, `*void`, …). The
language surface is slices (`[]u8` / `[]const u8`), optionals (`?T`), error
unions (`!T`), `try` / `catch`, and `if (x) |v| { … }` unwrapping. OS-specific
work is hidden behind private per-target PAL units, so the public API is the
same on linux and win32.

## What the standard library is not

- **Not the official Zig standard library.** Z98 is an independent project and
  intentionally differs from Zig.
- **Not generic.** There is no `ArrayList(T)`, no traits, no comptime
  parameterization; the three hash maps and one heap are the only containers.
- **Not an allocator framework.** There is no allocator interface, no `free`,
  and no reference counting — the arena is the only allocation mechanism (R1).
- **Not concurrent.** No threads, locking, or atomics (R5).
- **Not a hidden runtime.** Coroutines have no executor and no poll loop; the
  caller drives the scheduler (R4).
- **Not a grab-bag.** Application policy, graph algorithms, application math,
  regex, container types beyond the three maps and one heap, and a testing
  framework are explicitly out of scope. Image/codec kernels (`std_json`,
  `std_image`, `std_zip`, `std_png`, `std_pngenc`, `std_jpeg`, `std_gif`,
  `std_tga`, `std_pnm`) are in scope as of seed v162.
- **Win32 declarations are internal owners, not public API.** DirectDraw, audio,
  and input declarations remain out of scope; the M2 internal declaration owners
  `std_win32_shell`, `std_win32_base`, and `std_win32_gdi` (plus the private
  `*_pal` units) hold the shared bindings behind the public wrappers.
- **Not a set of public PAL modules.** The private `std_<module>_pal.zig` units
  are implementation details and are never imported directly.

## How to import

Seventeen core modules are re-exported through `@import("std")` — reach them as
`std.<name>`:

> `io`, `fmt`, `arena`, `str`, `mem`, `math`, `debug`, `net`, `async`, `bits`, `os`,
> `time`, `page`, `gpa`, `pool`, `buf`, `fold`

```zig
const std = @import("std");
std.io.write("hello\n");
```

Every other module is imported by path. The bare name resolves (the search path
appends `.zig`), and the sibling `.zig` form also works; the `.zig` form is the
canonical style used by the `stdlib_test/` usage programs:

```zig
const std_file = @import("std_file");        // resolves to std_file.zig
const std_crypto = @import("std_crypto.zig"); // equivalent, explicit
```

## Shipped seed

The committed seed is **v177** (`release/seed/zig1-seed.tgz`, archive md5
`e27b9e09b25b351d4692dbf3040edfa5`), with **112** std files (`std.zig` +
111 `std_*.zig`; by-path **94** = 82 public/core + 11 private `*_pal`
companions + 1 internal `std_rootca_data` data module) and `lib/manifest.md5`
md5 `fde259c930ee46e8431bd7f9558afa9e`. The Win9x companion zip is
`release/seed/zig1_seed_w9.zip` (md5 `5f058ef8ddaa27d90faa95e027e20a30`).
v177 is the P5 post-M4D OWC/UI repair freeze: the six P5-M4D Part A by-path
modules `std_ui`, `std_gemini`, `std_irc`, `std_ipp`, `std_ps`, and `std_pwg`
remain with no new `std.zig` re-exports. The compiler fixed point moves to
`0e78817e…` via universal emitted-C89 literal chunking (Tasks 2F/2BF);
`std_pq_test` startup decoding is hardened (Task 3), `<shellapi.h>` precedes
every hand `Shell_NotifyIconA` declaration (Task 1F), and the shared UI
substrate lands (Tasks 5-9). The D38 unique top-level constant prefixes
`UI_MAX_CELLS`, `GFX_MAX_CELLS`, and `QR_MAX_CELLS` are retained (import order
is not the workaround); the fixture pin is **446 dirs**, the gate is
**446 dirs / 0 failures**, crosscheck **10/10**, and emit **9/9**. The
fixed point is
`0e78817e97d520355ea13406a38c5637`. Hardware performance and
Win98/OWC/MSVC/live services remain operator-only PENDING (no hardware
claim). v174 (now superseded) was the P5-M4C Task 15 regression-edge hardening
(v173 was the Task 9C redirect-hardening fix;
v172 was the redirect/replay hardening; v171 was the P5-M4C publish-apps
stdlib freeze carrying the P5-M4B PQ/TLS surface, v170): `std_http.HttpError` adds
`RedirectDenied` for disallowed host, HTTPS downgrade, hop/loop, missing or
ambiguous `Location`, and reset failure, and every `Location` form is
normalized (absolute, protocol-relative, relative, query-only,
trailing/duplicate slash, dot segments). `std_upload` maps
`RedirectDenied`/`BadUrl`/`BadHeader`/`TooLarge` to `NonRetryable` and uses a
fixed `[16]Header` chunk copy (17+ headers rejected before I/O). v173 adds
initial-host suffix validation, CR/NUL rejection in absolute `Location`,
trimmed sensitive-header matching, and relative `Location` dot-segment
normalization. v172 added `std_http` `RedirectPolicy`,
`TransportFactory`, `ReplaySource`, and `httpRequestBodyRedirectOver` for
bounded 307/308 body-request redirects (HTTPS/host policy, sensitive-header
forwarding, reset-before-replay), and `std_upload` added
`UploadSource.reset_fn`, `UploadRedirect`, and `uploadPutRedirect` for the
single-PUT IA path. v171 added the three
by-path modules `std_jsonw` (streaming JSON writer), `std_upload`
(resumable/chunked upload substrate; 64-bit lengths kept as `lo`/`hi` pairs,
`TooLarge` at/above 4 GiB for single-PUT uploads, CRC/rollback resume state,
redacted headers/URLs), and `std_shell_clip` (target-neutral clipboard filter
with `MAX_CLIP = 32768`). `std_http` adds streaming PUT with
`Expect: 100-continue`, `std_pngenc` adds fixed-Huffman `encodeCompressed`,
`std_qr` grows to v4-v6 (exact capacities 78/106/134, `MAX_URL`; 134 accept /
135 `TooLong`) with every consumer buffer updated, `std_shell` adds
`clipboardGetText` (bounded `OpenClipboard` retry, 32 KiB cap), the 64-bit
file-offset behavior is audited/pinned (Windows fixture only), and the
IA/Bluesky/YouTube credential-hygiene and `--forget` expectations are defined.
PQ TLS offers hybrid groups `0x11EC`/`0x11EB`, ML-DSA `0x0904..0x0906`, and
SLH-DSA-SHA2/SHAKE `0x0911..0x091C`; PQ X.509 classifies the 15 CSOR OIDs
`2.16.840.1.101.3.4.3.17..31` with no AlgorithmIdentifier parameters. The
classical X25519/P-256/P-384/RSA-PSS and TLS 1.2/1.3 paths are unchanged and
fail-closed; a handshake chain over 64 KiB (`TLS_HANDSHAKE_MAX = 65536`) is an
explicit `RecordTooLarge`. The seven new pinned P5-M4C fixtures took the full
gate to **434 dirs / 0 failures**, crosscheck **10/10**, and emit **9/9**.
Hardware performance was **PENDING** (no hardware claim). v170 (now superseded)
was the P5-M4B PQ/TLS constant-collision fix rotation (unique
`MLKEM_MAX_K`/`MLDSA_MAX_K`/`SLH_MAX_K`/`MLKEM_Q`, compiler defect **D38**);
v168/v167/v166/v165/v164 were the P5-M4A refinements and PNG/JPEG rotations.
The historical v174 Win9x companion zip md5 was
`a24aa9c963fab752a88e7083e7be604d`.

**Phase 3.3 HTTP/2 surface.** `std_tls` gains ALPN (`alpn_h2`,
`tlsAlpnSelected`) and the opt-in `prefer_chacha20` suite/group ordering;
`std_tls_io` adds the nonblocking `TlsIo` socket driver over `std_net`;
`std_hpack` provides full HPACK decode with a literal-only encoder;
`std_http2` provides a transport-agnostic coroutine-driven HTTP/2 client
(frames, streams, flow control, and body API; no Upgrade) and uses the shared
`std_http` `CloseStatus`/transport close seam; and `std_http2_io` provides the
TLS+ALPN `h2` and h2c prior-knowledge transport adapters
(`http2OpenTls`/`http2OpenTcp`/`http2MapTlsError`/`http2TlsClose`). The caller drives a non-suspending
`http2Pump` from an event loop that selects **read and write** readiness with a
bounded timeout and a stall watchdog; request coroutines suspend in
`http2Wait`. Streams are leased until `http2Release`; buffered bodies are
copied into the caller-owned `out.body` capacity and capped at 1 MiB (larger
bodies use `ResponseSink`). There is no server push, no priority scheduling,
and no HTTP/2 Upgrade. The local integration tier uses an ephemeral Node 18+
server and prints `SKIP` when Node is absent; server-backed fixtures pin
argless usage goldens. z9git remains on HTTP/1.1. Win9x evidence for the
HTTP/2 path is cross-build/emission only (no h2 hardware claim).

## Phase 1 result — TLS + WireGuard complete

Phase 1 shipped both half-stacks and their demos: browser-grade TLS 1.2/1.3
(`std_crypto`, `std_cipher`, `std_ecc`, `std_asn1`, `std_x509`, `std_tls`,
`std_http`), the WireGuard initiator (`std_wireguard`), and the userspace
IPv4/TCP/UDP/DNS/ICMP stack (`std_tcpip`). Integration proof lives in
[`tls_demo`](examples/z98/demo/tls_demo/README.md) (real HTTPS on Linux and
`-osw` Win9x) and
[`wireguard_demo`](examples/z98/demo/wireguard_demo/README.md) (MUD banner
through a real Linux kernel WireGuard tunnel). Both fit the 16 MiB target /
32 MiB hard ceiling; measured tables are in each README. Phase 1 is complete;
deferred items are listed in the design spec (§8).

## Layer model (L0–L6)  [updated: 2026-10-23 — M7]

The library is layered so dependencies only ever point downward. Imports are
strict: lower layers only, never siblings, never higher (R3).

| Layer | Meaning | Modules |
|---|---|---|
| Core | Builtin-backed console + descriptor I/O | `std.io` |
| **L0** | Foundation — no library imports; arena, raw memory, pure bit/integer math | `std.arena`, `std.mem`, `std.bits`, `std.math`, `std_fold` |
| **Alloc** | Explicit allocator stack over the page layer: portable reservation/commit, general-purpose allocator (TLSF small + page-run medium + large), fixed-block pool | `std.page` (+ private `std_page_pal`), `std.gpa`, `std.pool` |
| **L1** | Process, clocks, and diagnostics over the builtins and a per-OS PAL | `std.os`, `std.time`, `std.debug` |
| **L2** | Data layer built on L0 — string slices and growable buffers | `std.str`, `std.buf` |
| **L3** | Resources — owned-handle files, stdin, and sockets | `std_file`, `std_stdin`, `std.net` |
| **L4** | Collections and byte codecs — concrete maps, sort/search, a stable min-heap, RLE, LZ4 block decode, zstd frame/dictionary decode, and raw DEFLATE/zlib inflate | `std_map`, `std_sort`, `std_heap`, `std_rle`, `std_lz4`, `std_zstd`, `std_deflate` |
| **L5** | Codecs, cryptography, numerics, and search — base64/hex, UTF-8, streaming hashes/PRFs/HKDF/BLAKE2s, RSA verify, symmetric ciphers, elliptic curves, DER/X.509 parsing and chain verification, TLS 1.2/1.3 client + ALPN/nonblocking driver, HPACK, HTTP/2 client and transport adapters, WireGuard initiator protocol, userspace IPv4/TCP/UDP/DNS/ICMP stack, number parse/format, explicit adaptive ODE integration, grid pathfinding, hierarchical HPA\* pathfinding, position-based physics | `std_base64`, `std_hex`, `std_utf8`, `std_crypto`, `std_cipher`, `std_ecc`, `std_asn1`, `std_x509`, `std_tls`, `std_tls_io`, `std_hpack`, `std_http2`, `std_http2_io`, `std_wireguard`, `std_tcpip`, `std_parse`, `std_num`, `std_pathfind`, `std_hpa`, `std_physics` |
| **L6** | Composition — coroutine-aware line and frame readers | `std_stream` |
| async runtime | Outside L0–L6 — the cooperative scheduler and child-frame pool | `std.async` |
| **GUI** | Windowed cell-grid drawing, input events, and clipboard; app-facing contract over a per-OS backend | `std_gfx`, `std_gfx_pal` |

## Rules (R1–R7)

These rules hold across the whole library. Each domain doc states the ones that
apply to its modules.

- **R1 — Arena by default.** Every arena-allocating function takes
  `arena: *std.arena.Arena` as its first parameter and returns
  `error.OutOfMemory` (alone or inside the module's error set) when the
  caller-owned backing buffer is exhausted. Functions never own memory across
  calls, and arena memory is reclaimed only in bulk by `std.arena.reset`. The
  caller keeps the backing buffer alive and aligned for as long as any pointer
  from the arena is used. The sanctioned explicit exceptions are `std.gpa`
  (non-nested lifetimes: `gpaAlloc`/`gpaFree`/`gpaResize`, default `target64`
  profile, `align` a power of two in `[8, 4096]`, `safe_checks` explicit) and
  `std.pool` (fixed-block pool over caller storage); both sit on `std.page`.
- **R2 — One error set per module.** Each module declares a single named error
  set at the top of its file. Translation between modules happens at the call
  site; there is no `catch unreachable` in the library.
- **R3 — Imports.** Import direction is strict — lower layers only, never
  siblings, never higher. All seventeen core names are re-exported through
  `std.zig`; everything else is imported by path. Two sanctioned exceptions:
  `std_debug` (L1) imports `std_buf` (L2) and `std_io` for `backtrace` and
  logging, and `std_stdin` (L3) imports `std_file` (L3) to share the
  handle-based read path.
- **R4 — Coroutines (Model C).** A suspending operation comes in three flavors
  where meaningful — pure, `Sync`, and `Async` (the same signature plus an
  `Async` suffix, in the same module). The async form is a **separate
  implementation** that yields via the `@asyncSuspend` builtin; there is no
  executor and no poll loop, and no transitive coloring. The caller owns the
  scheduler and advances the world explicitly with `std.async.tick`. The HTTP/2
  client follows this contract directly: the caller's readiness loop drives the
  non-suspending `http2Pump` (select read **and** write, bounded timeout, stall
  watchdog), while request coroutines suspend in `http2Wait`.
- **R5 — Single-threaded.** No locking, no atomics, no concurrency.
- **R6 — Determinism.** No output may depend on addresses, the wall clock, or
  the process ID unless the module's contract says so. The `-fsafe` `0xAA`
  undefined-fill is not a contract.
- **R7 — Verification.** Every public function is covered by an automated
  regression check under `repro/mi_matrix/stdlib_<module>_<name>_xmod`; a module
  is complete when its checks pass and the dependency-graph check passes. Layer
  bands also ship composed usage programs under `stdlib_test/`.


## Architecture debt and refactor backlog

The library API at seed v176 is stable; architecture cleanup is tracked
separately in [examples/Refactor std-examples.md](examples/Refactor%20std-examples.md).
That document is read-only audit evidence and a prioritized backlog. It is not
part of the API contract and does not authorize fixes by itself.

The current priorities are:

- correctness/security first: arena/GPA bounds, upload resume loops, WireGuard
  RNG initialization, `std_http.get`/`post` transport bypass, and test-only
  seams reachable from production modules;
- finish the example app-common substrate: boot/crash, INI, CLI, QR/BMP, LAN
  HTTP, image load/select, and ready-made transport factory adapters;
- split the remaining God modules: `std_http`, `std_x509`/`std_tls`,
  `std_gfx_pal`, `std_crypto`, and `examples/z98/z98res/main.zig`;
- preserve Z98 constraints: fixed buffers, caller-owned arenas, explicit error
  sets, function-pointer seams, no generics, no hidden heap.

The P5-M4D app-common layer under `examples/z98/common/` (`cred`, `tls_http`,
`mock_http`, `text_fold`, `ui_gfx`, `pixel_source`) is example code, not
stdlib. `mock_http` is a test transport and must not be linked by production
clients.

## Which module for which job  [updated: 2026-10-23 — M7]

| Job | Module | Domain doc |
|---|---|---|
| Console output and simple descriptor file I/O | `std.io` | [io.md](sf/docs/std_lib/io.md) |
| Open/read/write/seek files by owned handle; whole-file helpers | `std_file` | [io.md](sf/docs/std_lib/io.md) |
| Read lines or all of standard input | `std_stdin` | [io.md](sf/docs/std_lib/io.md) |
| Allocate scratch or owned memory | `std.arena` | [memory.md](sf/docs/std_lib/memory.md) |
| Raw byte/u32/u64 copy, zero, and equality | `std.mem` | [memory.md](sf/docs/std_lib/memory.md) |
| String search, compare, trim, split, join, replace | `std.str` | [text.md](sf/docs/std_lib/text.md) |
| Growable byte buffer with endian appends | `std.buf` | [text.md](sf/docs/std_lib/text.md) |
| Popcount, rotate, bit-reverse, bitfield extract/insert | `std.bits` | [bits_math.md](sf/docs/std_lib/bits_math.md) |
| Integer min/max/clamp/abs and power-of-two alignment | `std.math` | [bits_math.md](sf/docs/std_lib/bits_math.md) |
| Left fold over slices with a caller-supplied `fn` combiner | `std_fold` | [fold.md](sf/docs/std_lib/fold.md) |
| Program arguments, environment, working directory, exit | `std.os` | [os_time.md](sf/docs/std_lib/os_time.md) |
| Monotonic/wall clocks and sleep | `std.time` | [os_time.md](sf/docs/std_lib/os_time.md) |
| Logging, assertions, panic, trap hook, core dump, backtrace | `std.debug` | [os_time.md](sf/docs/std_lib/os_time.md) |
| TCP/UDP sockets, `select`, non-blocking transfers | `std.net` | [net.md](sf/docs/std_lib/net.md) |
| Cooperative scheduler and child-frame pool | `std.async` | [async_stream.md](sf/docs/std_lib/async_stream.md) |
| Coroutine-aware line and length-prefixed frame readers | `std_stream` | [async_stream.md](sf/docs/std_lib/async_stream.md) |
| Hash maps (`u32→u32`, `u32→*void`, string→`*void`) | `std_map` | [collections.md](sf/docs/std_lib/collections.md) |
| In-place sort and `u32` binary search | `std_sort` | [collections.md](sf/docs/std_lib/collections.md) |
| Stable min-heap priority queue | `std_heap` | [collections.md](sf/docs/std_lib/collections.md) |
| Run-length encode/decode | `std_rle` | [collections.md](sf/docs/std_lib/collections.md) |
| PCG32 / xoshiro256\*\* pseudorandom generators | `std_rand` | [rand.md](sf/docs/std_lib/rand.md) |
| OpenSimplex 2D/3D noise and fBm | `std_noise` | [noise.md](sf/docs/std_lib/noise.md) |
| LZ4 raw block decode | `std_lz4` | [codecs.md](sf/docs/std_lib/codecs.md) |
| Zstd frame decode, including RFC 8878 dictionaries | `std_zstd` | [zstd.md](sf/docs/std_lib/zstd.md) |
| Raw DEFLATE / zlib inflate with consumed-input reporting | `std_deflate` | [deflate.md](sf/docs/std_lib/deflate.md) |
| JSON tokenizer / parser / serializer (streaming, no heap) | `std_json` | [codecs.md](sf/docs/std_lib/codecs.md) |
| RGBA8 image buffer: box/bilinear resize, fit/fill, blend, rotate, font | `std_image` | [codecs.md](sf/docs/std_lib/codecs.md) |
| ZIP archive read/extract (stored + deflate, CRC, ZIP64 reject) | `std_zip` | [codecs.md](sf/docs/std_lib/codecs.md) |
| PNG decode (baseline, five filters, color types, tRNS, 16-bit) | `std_png` | [codecs.md](sf/docs/std_lib/codecs.md) |
| PNG encode (RGBA8) | `std_pngenc` | [codecs.md](sf/docs/std_lib/codecs.md) |
| Baseline JPEG decode (4:4:4/4:2:2/4:2:0, restarts, APP14/EXIF) | `std_jpeg` | [codecs.md](sf/docs/std_lib/codecs.md) |
| GIF decode (LZW, interlace, transparency) | `std_gif` | [codecs.md](sf/docs/std_lib/codecs.md) |
| TGA decode (RLE, origins) | `std_tga` | [codecs.md](sf/docs/std_lib/codecs.md) |
| PNM decode (P5/P6, comments, maxval) | `std_pnm` | [codecs.md](sf/docs/std_lib/codecs.md) |
| HTTP/1.1 GET/POST over a caller transport; streaming response sink | `std_http` | [http.md](sf/docs/std_lib/http.md) |
| HTTP/2 client over TLS+ALPN `h2` or h2c prior knowledge; multiplexed streams | `std_http2`, `std_http2_io` | [QUICK_REF](docs/sf/QUICK_REF.md) |
| HPACK decode (Huffman + dynamic table); literal-only encode | `std_hpack` | [QUICK_REF](docs/sf/QUICK_REF.md) |
| Nonblocking TLS socket driver (handshake/read/write pumps) | `std_tls_io` | [tls.md](sf/docs/std_lib/tls.md) |
| Adaptive ODE integration (explicit Dormand–Prince RK45) | `std_num` | [num.md](sf/docs/std_lib/num.md) |
| Grid pathfinding (JPS, preprocessed JPS+) | `std_pathfind` | [pathfind.md](sf/docs/std_lib/pathfind.md) |
| Hierarchical pathfinding (HPA\*, exact transition tiles) | `std_hpa` | [hpa.md](sf/docs/std_lib/hpa.md) |
| Position-Based Dynamics (Verlet + distance constraints) | `std_physics` | [physics.md](sf/docs/std_lib/physics.md) |
| Base64 encode/decode | `std_base64` | [codecs.md](sf/docs/std_lib/codecs.md) |
| Hex encode/decode | `std_hex` | [codecs.md](sf/docs/std_lib/codecs.md) |
| UTF-8 validate, decode, encode, count | `std_utf8` | [codecs.md](sf/docs/std_lib/codecs.md) |
| SHA-1/256/384/512, MD5, CRC-32, HMAC, HKDF, BLAKE2s | `std_crypto` | [crypto.md](sf/docs/std_lib/crypto.md) |
| RSA PKCS#1 v1.5 / PSS signature verify | `std_crypto` | [crypto.md](sf/docs/std_lib/crypto.md) |
| ChaCha20, Poly1305, ChaCha20-Poly1305 AEAD | `std_cipher` | [cipher.md](sf/docs/std_lib/cipher.md) |
| AES-128 block and AES-128-GCM AEAD | `std_cipher` | [cipher.md](sf/docs/std_lib/cipher.md) |
| SHAKE128/256, SHA3-256/512, raw Keccak-f[1600] | `std_shake` | [crypto.md](sf/docs/std_lib/crypto.md) |
| ML-KEM-512/768/1024 keygen, encaps, decaps (FIPS 203) | `std_mlkem` | [crypto.md](sf/docs/std_lib/crypto.md) |
| ML-DSA-44/65/87 signature verify (FIPS 204) | `std_mldsa` | [crypto.md](sf/docs/std_lib/crypto.md) |
| SLH-DSA SHA2/SHAKE 128/192/256 s/f verify (FIPS 205) | `std_slhdsa` | [crypto.md](sf/docs/std_lib/crypto.md) |
| RFC 10024 X25519/P-256 + ML-KEM hybrid combiners | `std_pq_hybrid` | [crypto.md](sf/docs/std_lib/crypto.md) |
| PQ KAT/downgrade/root registry (test-only) | `std_pq_test` | [crypto.md](sf/docs/std_lib/crypto.md) |
| X25519 key agreement | `std_ecc` | [ecc.md](sf/docs/std_lib/ecc.md) |
| P-256 keygen / ECDH / ECDSA verify; P-384 ECDSA verify | `std_ecc` | [ecc.md](sf/docs/std_lib/ecc.md) |
| DER TLV read/scan (streaming, no allocation) | `std_asn1` | [asn1.md](sf/docs/std_lib/asn1.md) |
| X.509 certificate parse, chain verify, hostname match, trust store | `std_x509` | [x509.md](sf/docs/std_lib/x509.md) |
| TLS 1.2/1.3 client (sans-I/O records + handshakes) | `std_tls` | [tls.md](sf/docs/std_lib/tls.md) |
| TLS ALPN negotiation + ChaCha20-first suite/group preference | `std_tls` | [tls.md](sf/docs/std_lib/tls.md) |
| WireGuard initiator (NoiseIK handshake, transport, timers, replay) | `std_wireguard` | [wireguard.md](sf/docs/std_lib/wireguard.md) |
| Userspace IPv4/TCP client, UDP, DNS A, ICMP echo | `std_tcpip` | [tcpip.md](sf/docs/std_lib/tcpip.md) |
| Window/input/cell-grid text drawing | `std_gfx` + `std_gfx_pal` | [gfx.md](sf/docs/std_lib/gfx.md) |
| Parse/format integers and fixed-point `f64` | `std_parse` | [codecs.md](sf/docs/std_lib/codecs.md) |
| Streaming JSON writer (bool/null names, UTF-8 validation) | `std_jsonw` | [src](sf/src/std_jsonw.zig) |
| Resumable/chunked upload substrate (64-bit `lo`/`hi` lengths) | `std_upload` | [http.md](sf/docs/std_lib/http.md) |
| Clipboard text filter and 32 KiB cap | `std_shell_clip` | [src](sf/src/std_shell_clip.zig) |

## Worked example

A complete program that reads a file, sums its integer lines, and prints the
total plus a CRC-32 of the raw bytes. It composes six modules: `std.arena`
(ownership), `std_file` (resource), `std.str` (text), `std_parse` (format),
`std_crypto` (hash), and `std.io` (output). Illustrative, not compiled by a
gate.

```zig
const std = @import("std");
const std_file = @import("std_file");
const std_crypto = @import("std_crypto");
const std_parse = @import("std_parse");

var backing: [8192]u8 = undefined;

pub fn main() !void {
    // The arena wraps caller-owned storage; nothing here owns memory (R1).
    var arena = std.arena.init(backing[0..]);

    // Whole-file read into one arena allocation.
    const data = try std_file.readAll(&arena, "numbers.txt");

    // splitLines allocates the outer array; each segment aliases `data`.
    const lines = try std.str.splitLines(&arena, data);

    // Sum every line that parses as an i32; non-numbers are skipped.
    var total: i32 = 0;
    for (lines) |line| {
        if (std_parse.parseInt(line)) |n| {
            total += n;
        }
    }

    // Format into a caller-owned stack buffer and write it.
    var numbuf: [16]u8 = undefined;
    std.io.write(std_parse.itoa(numbuf[0..], total));
    std.io.writeByte('\n');

    // Fingerprint the raw input with CRC-32.
    const crc = std_crypto.crc32Final(
        std_crypto.crc32Update(std_crypto.crc32Init(), data),
    );
    var crcbuf: [16]u8 = undefined;
    std.io.write(std_parse.utoa(crcbuf[0..], crc));
    std.io.writeByte('\n');

    // Reclaim every allocation at once; there is no free.
    std.arena.reset(&arena);
}
```

## Domain docs  [updated: 2026-10-23 — M7]

Every domain has a full doc with an overview, a quick start, and a structured
entry for each public function. Read the one for the job at hand:

- [memory.md](sf/docs/std_lib/memory.md) — `std.arena`, `std.mem`: the arena
  ownership model and raw memory operations.
- [text.md](sf/docs/std_lib/text.md) — `std.str`, `std.buf`: string slices and
  growable byte buffers.
- [bits_math.md](sf/docs/std_lib/bits_math.md) — `std.bits`, `std.math`: bit
  twiddling and integer math.
- [fold.md](sf/docs/std_lib/fold.md) — `std_fold`: per-type left folds over
  slices with a function-pointer combiner.
- [os_time.md](sf/docs/std_lib/os_time.md) — `std.os`, `std.time`,
  `std.debug`: process primitives, clocks, and diagnostics.
- [io.md](sf/docs/std_lib/io.md) — `std.io`, `std_file`, `std_stdin`: console,
  file, and stdin I/O.
- [net.md](sf/docs/std_lib/net.md) — `std.net`: TCP/UDP sockets and
  non-blocking primitives.
- [async_stream.md](sf/docs/std_lib/async_stream.md) — `std.async`,
  `std_stream`: the Model C scheduler and stream readers.
- [collections.md](sf/docs/std_lib/collections.md) — `std_map`, `std_sort`,
  `std_heap`, `std_rle`: maps, sort/search, heap, and RLE.
- [rand.md](sf/docs/std_lib/rand.md) — `std_rand`: PCG32 and xoshiro256\*\*
  deterministic pseudorandom generators.
- [noise.md](sf/docs/std_lib/noise.md) — `std_noise`: 2014 OpenSimplex 2D/3D
  noise and fBm.
- [crypto.md](sf/docs/std_lib/crypto.md) — `std_crypto`: SHA-1/256/384/512,
  MD5, CRC-32, HMAC-SHA256, HKDF, BLAKE2s/HMAC-BLAKE2s, RC4, modexp, and RSA
  PKCS#1 v1.5 / PSS verify.
- [crypto.md](sf/docs/std_lib/crypto.md) — post-quantum: `std_shake`
  (SHAKE/SHA3/Keccak), `std_mlkem` (FIPS 203), `std_mldsa` (FIPS 204 verify),
  `std_slhdsa` (FIPS 205 verify), `std_pq_hybrid` (RFC 10024), and the
  test-only `std_pq_test` KAT/root registry. No dedicated PQ domain doc yet;
  the API source of truth is each `sf/src/std_*.zig`.
- **P5-M4C publish-app pairs (no dedicated domain doc yet; source of truth
  `sf/src/std_*.zig`):** `std_jsonw` streaming JSON writer, `std_upload`
  resumable/chunked upload substrate over `std_http` streaming PUT
  (`Expect: 100-continue`), and `std_shell_clip` target-neutral clipboard
  filter. `std_pngenc.encodeCompressed` is the fixed-Huffman DEFLATE path,
  `std_qr` covers v4-v6 (78/106/134-byte `MAX_URL`), and
  `std_shell.clipboardGetText` is the 32 KiB-capped getter.
- **P5-M4D native-client modules (no dedicated domain doc yet; source of truth
  `sf/src/std_*.zig`):** `std_ui` cell-native layout/diff/widgets,
  `std_gemini` response codec, `std_irc` line/message codec, `std_ipp`
  request/response codec, `std_ps` Level 2 PostScript text encoder, and
  `std_pwg` PWG Raster encoder. They are by-path modules with no new `std.zig`
  re-exports. TLS apps use `timeEnsure`; Gemini/TOFU and z98print IPPS pins are
  plaintext local state, TOFU replaces chain trust only while
  CertificateVerify/key possession is still verified, and a mismatch is a hard
  block. IRC SASL credentials are plaintext at rest through the shared
  credential slot with redacted crash text. Seed **v177** carries these
  modules at 446 stdlib fixture dirs; live services and hardware remain
  operator-only **PENDING**.
- [cipher.md](sf/docs/std_lib/cipher.md) — `std_cipher`: ChaCha20, Poly1305,
  ChaCha20-Poly1305 AEAD, AES-128, and AES-128-GCM (const T-tables, GHASH).
- [ecc.md](sf/docs/std_lib/ecc.md) — `std_ecc`: X25519, P-256
  keygen/ECDH/ECDSA verify, and P-384 ECDSA verify.
- [asn1.md](sf/docs/std_lib/asn1.md) — `std_asn1`: streaming DER TLV reader
  with definite-length and minimal-encoding validation.
- [x509.md](sf/docs/std_lib/x509.md) — `std_x509`: certificate parsing,
  browser-grade leaf-to-anchor chain verification, SAN dNSName hostname
  matching, and the pinned §5.5 trust-store loader.
- [tls.md](sf/docs/std_lib/tls.md) — `std_tls`: sans-I/O TLS 1.2/1.3 record
  layer and client handshakes over the M2/M3 crypto and X.509 stack.
- [wireguard.md](sf/docs/std_lib/wireguard.md) — `std_wireguard`: sans-I/O
  WireGuard initiator (NoiseIK handshake, transport data path, timers,
  replay window, cookie consumption).
- [tcpip.md](sf/docs/std_lib/tcpip.md) — `std_tcpip`: userspace IPv4, TCP
  client policy, UDP, DNS A-record resolution, ICMP echo, and fixed memory
  bounds.
- [codecs.md](sf/docs/std_lib/codecs.md) — `std_base64`, `std_hex`,
  `std_utf8`, `std_parse`, `std_lz4`: encoders/decoders, number parsing, and
  raw LZ4 block decode (legacy `std_crypto` primitives are indexed in
  [crypto.md](sf/docs/std_lib/crypto.md)).
- [codecs.md](sf/docs/std_lib/codecs.md) — `std_json`, `std_image`, `std_zip`,
  `std_png`, `std_pngenc`, `std_jpeg`, `std_gif`, `std_tga`, `std_pnm`: the M3
  JSON and image/codec kernels (no dedicated domain doc yet; the API source of
  truth is each `sf/src/std_*.zig`).
- [zstd.md](sf/docs/std_lib/zstd.md) — `std_zstd`: single-shot zstd frame
  decode with a caller-overridable window cap, plus RFC 8878 dictionaries
  (`zstdDecompressDict`; magic or raw content).
- [deflate.md](sf/docs/std_lib/deflate.md) — `std_deflate`: single-shot raw
  DEFLATE / zlib inflate (`inflateRaw`, `inflateZlib`) with a mandatory
  consumed-input `used` out-param and no heap.
- [http.md](sf/docs/std_lib/http.md) — `std_http`: HTTP/1.1 GET and POST over
  a caller-supplied transport, plus a streaming response sink for large bodies.
- [QUICK_REF](docs/sf/QUICK_REF.md) — `std_tls_io`, `std_hpack`, `std_http2`,
  `std_http2_io`: Phase 3.3 HTTP/2 surface notes (there is no dedicated domain
  doc yet; the API source of truth is `sf/src/std_tls_io.zig`,
  `sf/src/std_hpack.zig`, `sf/src/std_http2.zig`, and
  `sf/src/std_http2_io.zig`).
- [num.md](sf/docs/std_lib/num.md) — `std_num`: explicit adaptive
  Dormand–Prince RK45 with a caller-supplied state vector and derivative
  callback.
- [pathfind.md](sf/docs/std_lib/pathfind.md) — `std_pathfind`: JPS on dynamic
  8-connected grids and preprocessed JPS+ on static grids, with the cardinal
  10 / diagonal 14 no-corner-cut movement model.
- [hpa.md](sf/docs/std_lib/hpa.md) — `std_hpa`: exact-cost HPA\* on static
  grids, with clipped clusters, transition tiles, and cluster-local JPS
  refinement.
- [physics.md](sf/docs/std_lib/physics.md) — `std_physics`: Position-Based
  Dynamics (Verlet integration plus iterative distance projection) for cloth,
  soft bodies, and ropes.
- [gfx.md](sf/docs/std_lib/gfx.md) — `std_gfx`, `std_gfx_pal`: windowed
  cell-grid drawing, input events, palette, and clipboard over a per-OS backend.

## Further reading

- [docs/reference/Language_Spec_Z98.md](docs/reference/Language_Spec_Z98.md) —
  the Z98 language specification.
- [sf/docs/tech_docs/12_async_coroutines.md](sf/docs/tech_docs/12_async_coroutines.md) —
  the compiler-side async/coroutine deep dive.
- [docs/sf/QUICK_REF.md](docs/sf/QUICK_REF.md) — the build / compile / gate
  command cheat sheet.
- `stdlib_test/` — runnable usage programs that compose the modules per layer
  band.
- `repro/mi_matrix/stdlib_*_xmod/` — the per-function regression checks (R7).
