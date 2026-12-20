> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# Refactor std-examples

Status: read-only quality audit evidence. No source changes were made for this document.
Baseline: branch `zig1_start`, HEAD `b6280e71`, seed v176 (after the P5-M4D merge and kit generator).
Original baseline: HEAD `dfc57bf8` (P5-M4C merge). The P5-M4D additions are covered in §5.12.
Scope: `examples/z98/*` excluding `undersanded`, plus `sf/src/std*.zig` and the P5-M4D app-common layer under `examples/z98/common/`.
Method: controller metrics + independent read-only audit agents. Findings are agent-reported unless marked **spot-checked**. This document is evidence for a later refactor plan; it does not authorize fixes.

---

## 0. Executive verdict

This is not a "push LOC fast" codebase. It has serious engineering signals:

- explicit error sets at module and app boundaries;
- fixed buffers, caller-owned arenas, and no hidden heap;
- function-pointer seams (`HttpTransport`, `LaunchIo`, `resident.Task`, `InflateSource/Sink`);
- real KAT/golden tests, PngSuite, ACVP vectors, matrix/corpus gates, Wine/import gates;
- documented compiler constraints and app-local workarounds.

The main gap is **shared substrate and decomposition**, not competence:

1. App-common layer is too shallow: QR/BMP, LAN HTTP, boot/crash, INI, CLI, image selection, and TLS factory aliases are copied.
2. A few God modules carry unrelated responsibilities: `z98res`, `z9git` roots, `z9play`, `std_gfx_pal`, `std_tls` + `std_x509`, `std_crypto`, `std_http`.
3. Facades are fragmented: codec contracts differ; HTTP has a transport path plus a separate `get`/`post` path; TLS re-parses X.509 key/signature data; test-only registries leak into production.
4. Several concrete correctness/security issues exist and should be fixed before cosmetic refactors.

This is architecturally credible. It will look more serious by fixing security bugs first, then creating the missing common layer and splitting God modules, not by adding features or chasing impossible Zig abstractions.

---

## 1. Scale and audit coverage

### 1.1 Example LOC (excluding `undersanded`)

| Example | LOC |
|---|---:|
| z9gb | 16029 |
| z9play | 15684 |
| z9torr | 10114 |
| z9git | 9615 |
| z9dbg | 6072 |
| z98wall | 5831 |
| z9edit | 4082 |
| rogue_mud_upgraded | 2436 |
| demo | 2183 |
| z98drop | 2100 |
| rogue_mud | 2048 |
| z98res | 1378 |
| lisp_interpreter_upgraded | 1138 |
| lisp_interpreter_curr | 1022 |
| z98view | 904 |
| lisp_interpreter_adv | 871 |
| gfx_demo | 850 |
| z98tls | 840 |
| lisp_interpreter | 801 |
| z98time | 507 |
| z98zip | 491 |
| json_parser_workaround | 457 |
| qrtool | 451 |
| json_parser | 424 |
| json_parser_upgraded | 418 |
| z98shot | 349 |
| game_of_life | 348 |
| mud_server | 298 |
| z9zstddecomp | 297 |
| lzw | 263 |
| mandelbrot | 64 |
| quicksort | 60 |
| sort_strings | 58 |
| heapsort | 57 |
| tco_defer | 25 |
| func_ptr_return | 25 |
| days_in_month | 25 |
| prime | 21 |
| tco_factorial | 20 |
| tco_return_try | 15 |
| fibonacci | 11 |
| hello | 8 |

The original table predates P5-M4D. The new app/common additions (Zig sources only)
are approximately: `z98irc` 2,745, `z98print` 2,471, `z98gem` 2,071,
`z98shot` 418, and `examples/z98/common/` 1,357.

### 1.2 Stdlib LOC (largest modules)

| Module | LOC |
|---|---:|
| std_rootca_data.zig (generated) | 4648 |
| std_tls.zig | 2798 |
| std_gfx_pal.zig | 2625 |
| std_crypto.zig | 2335 |
| std_http2.zig | 2039 |
| std_tcpip.zig | 1493 |
| std_zstd.zig | 1408 |
| std_gpa.zig | 1371 |
| std_x509.zig | 1330 |
| std_ecc.zig | 1300 |
| std_http.zig | 1183 |
| std_jpeg.zig | 1179 |
| std_slhdsa.zig | 1073 |
| std_cipher.zig | 1064 |
| std_net.zig | 979 |
| std_mlkem.zig | 917 |
| std_wireguard.zig | 893 |
| std_dsound_pal.zig | 883 |
| std_deflate.zig | 837 |
| std_pathfind.zig | 831 |
| std_hpa.zig | 829 |
| std_ddraw_pal.zig | 828 |
| std_png.zig | 760 |
| std_noise.zig | 752 |
| std_image.zig | 751 |
| std_resident.zig | 733 |
| std_hpack.zig | 697 |
| std_gfx_px_core.zig | 668 |
| std_stream.zig | 640 |

`std_rootca_data.zig` is generated; exclude it from style scoring.

### 1.3 Audit clusters

1. `z9*` developer tools: z9gb, z9play, z9torr, z9git, z9dbg, z9edit, z9zstddecomp.
2. `z98*` apps + qrtool + common: wall, res, drop, view, zip, tls, arch, sky, up, clip, qrtool.
3. Demos/games/language samples: demo, gfx_demo, rogue_mud*, mud_server, lisp*, json*, game_of_life, lzw, mandelbrot, sorts, tco*, tiny samples.
4. Stdlib transport/TLS/HTTP: std_tls, std_http, std_http2, std_http1, std_tcpip, std_net, std_x509, std_hpack, std_hpa, std_rootca, std_upload interaction.
5. Stdlib crypto/PQ: std_crypto, std_cipher, std_ecc, std_shake, std_mlkem, std_mldsa, std_slhdsa, std_pq_hybrid, std_pq_test, std_wireguard.
6. Stdlib media/GFX: image, jpeg, png, pngenc, gif, bmp, tga, pnm, gfx_px, gfx_px_core, gfx_pal, resident, shell, qr, gdi_capture.
7. Stdlib core/data/platform: arena, gpa, page, pool, buf, file, os, state, json, jsonw, time, path83, sort, stream, utf8, bits, rand, mem, upload.

---

## 2. Cross-cutting architecture themes

### 2.1 Missing app-common layer

**High leverage.**
QR/BMP writing, LAN HTTP servers, boot/crash setup, INI parsing, CLI helpers, image scale selection, and TLS factory aliases are copied across apps.

Candidates:

- `examples/z98/common/qr_bmp.zig` — QR BMP + URL-text BMP fallback.
- `examples/z98/common/lan_http.zig` — connection state, accept/select, response pump, token/query/state/log helpers.
- `examples/z98/common/app_boot.zig` — base dir, `joinPath`, `dirOf`, crash paths, crash handler, redaction hook.
- `examples/z98/common/ini.zig` — section/key scanner.
- `examples/z98/common/cli.zig` — `argAt`, `eq`, `parseU32/64`.
- `examples/z98/common/image_select.zig` — scaled dims, JPEG/PNG selection, compose scratch estimate.
- `examples/z98/common/image_load.zig` — sniff dispatch, normalized decode outcome, dimensions/scaled decode.
- Reuse `std_http.TransportFactory` in `common/tls_http.zig` and `common/mock_http.zig`; remove per-app adapters.

As of P5-M4D, `common/tls_http.zig`, `common/mock_http.zig`, `common/cred.zig`,
`common/text_fold.zig`, `common/ui_gfx.zig`, and `common/pixel_source*.zig`
exist. The remaining gap is QR/BMP, LAN HTTP, boot/crash, INI, CLI, image
load/select, a raw TLS connector, TOFU pin storage, UI replay, and factory
adapters. See §5.12.

### 2.2 God modules / responsibilities

- `examples/z98/z98res/main.zig` (~1,933 lines): config, tray/menu, QR, autostart, LAN picker, launch, screenshot, wall timer, ingest, process supervision; imports other apps’ internals.
- `examples/z98/z9git/{repo,httpgit,pack}.zig`: transport, protocol, persistence, checkout, log, pack index are coupled by file.
- `examples/z98/z9play`: CLI/TUI playback stacks duplicate mixer/backend/track-open; FLAC has two decode paths.
- `sf/src/std_gfx_pal.zig` (~2,625 lines): Win32, DDraw COM, GDI, px present, atlas, theme, event pump, clipboard.
- `sf/src/std_tls.zig` + `std_x509.zig`: duplicate SPKI/key/sig/OID parsing and dispatch.
- `sf/src/std_crypto.zig`: hashes/MAC/KDF/CRC/RC4/modpow plus RSA/PKCS#1/PSS.
- `sf/src/std_http.zig`: transport path and legacy `get`/`post` path with separate sockets/redirect behavior.

### 2.3 Facade fragmentation

- Codec decode shapes differ: JPEG/PNG take `arena + scratch`; GIF/TGA/PNM/BMP take only `arena`. Only JPEG/PNG expose dimensions and scaled decode.
- Every app repeats codec sniff/switch/error classification.
- HTTP `get`/`post` bypass `HttpTransport`, cannot use TLS, and implement weaker redirect rules.
- TLS re-parses the leaf and SPKI after X.509 chain verification.
- Test-only registries and seams are reachable from production modules.

### 2.4 Test seams and production surface

- `std_state`, `std_upload`, `std_os` expose mutable `pub var` function pointers/globals used as test seams.
- `std_http1` exposes `sendMemory`/`connMemory` even though injection already exists.
- `std_rootca` imports `std_pq_test` and exposes `pqTestBundle`/`pqTestAnchorCount`.
- `z9torr` ships env-gated self-tests with large test BSS; `z9edit` ships multiple `--*-test` paths.

---

## 3. Confirmed correctness/security evidence

These are high-confidence read-only findings; several were spot-checked directly by the controller. They are **not fixed**.

### 3.1 `std_arena.zig:15` — allocation bound overflow

```zig
if (self.used + size > self.capacity) return error.OutOfMemory;
```

`used + size` can overflow. Under fast mode the bound can wrap; under safe mode it traps instead of returning `OutOfMemory`.

Suggested guard:

```zig
if (self.used > self.capacity or size > self.capacity - self.used) return error.OutOfMemory;
```

Severity: Important. Effort: S. Risk: low.

### 3.2 `std_gpa.zig:581-592` — safe-mode free trusts previous footer

Safe free reads previous block footer (`pv`, `psz`) and calls `removeFreeAt(...)` without validating `prev`, `psz`, alignment, or block identity. A one-block underflow can turn `safe_checks` into an arbitrary-write primitive.

Suggested: require `psz % 8 == 0`, `off >= BLOCK_START + psz`, `prev >= base + BLOCK_START`, and `blockSize(prev) == psz` before surgery.

Severity: Important. Effort: S. Risk: low.

### 3.3 `std_upload.zig:688-745` — no-progress 308 loop

If a 308 returns `Range` equal to `sent_rel`, the code neither advances nor bumps attempts/backoff. A misbehaving server can cause an unbounded request loop.

Suggested: cap resume iterations per chunk and treat no-progress 308 as failure after backoff.

Severity: Important. Effort: S. Risk: low.

### 3.4 `std_wireguard.zig:364-373` — RNG reset to zero

`wgInit` sets `dev.rng = rand.xoshiroInit(0)`. Ephemeral private keys and sender indices come from a known state unless every caller reseeds.

Suggested: accept RNG/seed in `wgInit`, or require nonzero RNG state and return an error.

Severity: Important. Effort: S-M. Risk: medium (API/call sites).

### 3.5 `std_crypto.zig:1963-1968` — misleading HMAC-BLAKE2s name

`hmacBlake2s` is keyed BLAKE2s, not HMAC-BLAKE2s. WireGuard implements real HMAC-BLAKE2s locally for Noise.

Suggested: rename to `blake2sKeyed`/`blake2sMac`; share a real streaming HMAC only if needed.

Severity: Important. Effort: S. Risk: low.

### 3.6 AES table timing

`std_cipher.zig:441-464,632-687,718-773` uses secret-indexed S-box/T-tables. Unlike ChaCha/Poly1305, AES is not constant-time against cache/timing attackers.

Suggested: document the threat model, or plan a bitsliced AES later. Do not present this as a small cleanup.

Severity: Important (security posture). Effort: high. Risk: high.

### 3.7 `std_http.get/post` bypass transport and TLS

`std_http.zig:1459-1604`: `getOnce`/`postOnce` use raw sockets and `parseUrl`, which rejects `https`. `get`/`post` follow only one hop, lack host/https-downgrade checks, resolve relative Location incorrectly, and `post` re-sends the body on 301/302/303.

Suggested: make `get`/`post` thin wrappers over `httpGetOver`/`httpPostOver`; one redirect follower; one head/body builder.

Severity: Important. Effort: M. Risk: M.

### 3.8 `std_qr.zig:637-649` — `renderMono` scale zero

`renderMono` divides by `s` without guarding `scale == 0`. `renderQrDib` guards it, but the primitive does not.

Suggested: return early or return an error.

Severity: Minor. Effort: S. Risk: low.

### 3.9 `std_time.zig:60-61` — ignored `gettimeofday` failure

Return value ignored; `tv` stays undefined on failure and `ticksMs` returns garbage.

Suggested: check failure and fall back.

Severity: Minor. Effort: S. Risk: low.

### 3.10 `std_buf.zig:46-52` — unchecked growth arithmetic

`b.len + extra` and `new_cap * 2` are unchecked. Growth bump-allocates new arena regions, permanently wasting prior capacity (~2x).

Suggested: overflow-safe guards; document arena overhead.

Severity: Minor. Effort: S. Risk: low.

### 3.11 `examples/z98/json_parser/*` — arena parameter lie

`parseJson(arena, ...)` and `readFile(arena, ...)` ignore their arena arguments and allocate from module-global 1 MiB `g_arena` (`json.zig:59,66`; `file.zig:31,42`). `Parser.arena` is never used. `arena.zig` is dead, yet README says it is imported. Same pattern in `_upgraded` and `_workaround`.

Suggested: pass an explicit arena through, or remove the parameter and document process-global ownership; delete the dead module and update docs.

Severity: Important for an example that teaches ownership. Effort: M. Risk: low.

### 3.12 `std_stream` duplicated line readers

`std_stream.zig:63-318` duplicates `compact`, `takeLine`, `takeRest`, `takeOverflow`, pending-CR carry, and chunk sizing across File and Socket readers (~300 LOC). The sync/async split is justified; the source-type duplication is not.

Suggested: pure `LineWindow` core embedded by both readers; keep sync/async wrappers.

Severity: Important (maintainability). Effort: M. Risk: M.

---

## 4. Examples: `z9*` developer tools

Overall: serious. Strong seams (`platform/backend.zig`, `backend_select.zig`, `player.Decoder`), deterministic tests, Win9x gates. Main problem is giant roots and duplicated infrastructure.

### 4.1 Important — z9git has three God modules

Evidence:

- `examples/z98/z9git/repo.zig:1470` clone, `:1589` checkout, `:1628-1755` author/date/log formatting, `:2311` log walk.
- `examples/z98/z9git/httpgit.zig:225-508` raw TCP/TLS transport, `:1111-1301` state file, `:1965-2172` clone/fetch orchestration.
- `examples/z98/z9git/pack.zig:1558-1864` external-memory idx synthesis.

Smallest high-leverage: split `httpgit/transport.zig`, `httpgit/state.zig`, `repo/checkout.zig`, `repo/log.zig`, `pack_idx.zig`; keep public wrappers. Effort high; risk medium.

### 4.2 Important — z9git reimplements shared TLS/HTTP transport

`z9git/httpgit.zig:225-508` overlaps `examples/z98/common/tls_http.zig:77-315`. Two TLS pumps, two root-store loaders, two factory shapes.

Suggested: use common TLS transport; z9git keeps `http://` wrapper and redirect/resume policy. Effort M; risk low-medium.

### 4.3 Important — z9play WAV header/LE writers copied

`z9play/main.zig:315-370` duplicates `z9play/platform/audio_wavfile.zig:66-120`; header patching duplicated at `main.zig:700-739` vs `audio_wavfile.zig:184-199`.

Suggested: expose one WAV module or make `audio_wavfile` emit/patch functions public. Effort low; risk low.

### 4.4 Important — z9play duplicates frontend playback stack

Mixer/backend glue: `main.zig:153-205` vs `ui.zig:388-430`. Backend selection: `ui.zig:425-465` plus `main.zig:1016-1022`. Track open/header/decode: `main.zig:747-870` (WAV), `main.zig:931-1160` (PLAY), `ui.zig:494-670`.

Suggested: extract `playback.zig`; keep mode-specific UI text. Effort M-H; risk M.

### 4.5 Important — z9play FLAC has two near-identical decode paths

`z9play/flac.zig:179-330` vs `:917-1065`; block size `:330-344` vs `:1065-1078`; separate bit readers `:44-112` vs `:679-817`.

Suggested: one bit-source seam and one residual/subframe implementation; keep byte-slice and streaming backends. Effort high; risk medium.

### 4.6 Important — z9gb emitter hidden module globals

`z9gb/dynarec/x86.zig:85-87` (`g_epilogue`, `g_helper_called`, `g_cur_pc`), mutated `:544-564,1595-1596`, read `:287,1183-1234,1601-1606`.

Suggested: add fields to `Emit` (already passed by pointer) and delete globals. Effort low; risk low.

### 4.7 Minor — z9torr duplicates bencode dict access

`dht.zig:81-93,176-236`; `pex.zig:54-125`; `tracker.zig:125-137`; `resume.zig:92-100`; `torrent.zig:73`.

Suggested: `z9torr/bencode_util.zig`, or typed dict getters in `std_bencode.zig`. Effort low; risk low.

### 4.8 Minor — CLI primitives repeated per app

`z9gb/main.zig:55-87`; `z9play/cli.zig:38-59,118-133`; `z9torr/cli.zig:23-51`; `z9git/cli.zig:52-86`; `z9zstddecomp/main.zig:81-103`; `z9edit/main.zig:36-50`.

Suggested: app-common `cli.zig`, or stdlib if truly generic. Effort low; risk low.

### 4.9 Minor — test-only seams shipped in production

`z9torr/main.zig:233-237` env-gated `dht.selfTest`/`pex.selfTest`; implementations `dht.zig:669-697`, `pex.zig:310-360`; `z9edit/main.zig:466-758` (`--wheel-test`, `--keytest`).

Why: production binaries carry test BSS and branches.

Suggested: move self-tests to `tests/` entry files; keep documented map/mooneye harness in z9gb. Effort M; risk low.

### 4.10 Minor — inconsistent error discipline

`z9git/delta.zig:17,36,46`, `pack.zig`, `objects.zig` use inferred `!` (~150 decls) while boundary `GitError` is at `repo.zig:33`. `z9gb/emu.zig:155-163` collapses cart errors to `error.Io`.

Suggested: explicit module error sets; map at boundary. Effort M; risk low.

### 4.11 z9 do-not-refactor

- z9torr module globals/arenas (`main.zig:23-76`) — coroutine frame stability, 32-bit stack, scheduler storage.
- z9gb single module-scope `Emu` + 8 MiB ROM (`main.zig:44-47`, `emu.zig:53-76`) — whole-struct copies blow stack; dynarec needs stable addresses.
- z9play static mode arenas + pointer vtables (`main.zig:104-140`, `player.zig:30-41`) — no-heap/no-copy design.
- z9gb hardcoded `@offsetOf`/opcodes (`dynarec/x86.zig:36-70`) — compile-time ABI binding.
- z9git mmap/VirtualAlloc/fmap spill path (`pack.zig:20-57,115-240`) — bounded-memory design.
- z9torr scheduler `@panic`/`unreachable` invariants (`scheduler.zig:386-392,538-550`).
- z9play `TestStreamBitReader` (`flac.zig:829-870`) — intentional private bit-reader seam.
- z9torr local Win32 externs (`console.zig:9-18`) — documented example-only PAL.
- z9play explicit `fflush` (`main.zig:55-102`) — Win9x CRT buffering workaround.

---

## 5. Examples: `z98*` apps + common

Overall: competent Z98 code. Strong module headers, explicit errors, arena/GPA stage budgets, function-pointer seams, serious mock/fixture gates. Main problem: common boundary too shallow; z98res is the pressure point.

### 5.1 Important — six QR/BMP writers copy-pasted

- `z98drop/main.zig:232-350`
- `z98clip/main.zig:188-305`
- `z98res/main.zig:443-498`
- `z98arch/ia.zig:430-539`
- `z98sky/atproto.zig:854-963`
- `z98up/upload.zig:824-933`
- `qrtool/main.zig:85-144`

Near-identical 1-bit QR BMP + URL-text BMP fallback. Drift exists: qrtool uses `renderMono`/`g_mono`; others use `renderCells`; row caps differ (64, 160, 2048).

Suggested: `common/qr_bmp.zig` with `writeQr`/`writeUrl`; optionally a mono path. Effort S-M; risk low.

### 5.2 Important — z98drop/z98clip duplicate LAN HTTP server

- `z98drop/drop.zig:294-394,378-525,682-929,1438-1486,1499-1574`
- `z98clip/clip.zig:202-341,492-669,860-960`

Same token generation/state write, `Conn`/`Phase`, accept loop, connection lookup, response pump, header handling, select/writable path, timeouts. Constant-time token check duplicated (`drop.zig:631-641`, `clip.zig:461-471`). Constants diverged: `MAX_CONN` 4 vs 2; `BODY_CAP` 16 KiB vs 96 KiB; phase order differs.

Suggested: `common/lan_http.zig` for `Conn`, framing/pump, accept/select, token/query/state/log; route handlers stay app-local via function-pointer struct. Incremental: token/query/state/log first, then pump. Effort L; risk high.

### 5.3 Important — z98res God file with cross-app imports

Evidence: `z98res/main.zig:30-33,111-185,187-228,443-525,555-751,755-983,983-1243,1245-1774,1776-1933`.

~75 mutable globals; mixes time-sync INI, QR/BMP, autostart registry, LAN picker, menu/launch, screenshot, wall scheduling, ingest watcher, worker supervision. Imports `z98wall/cache.zig`, `z98drop/drop.zig`, `z98shot/main.zig` directly. No native unit test despite pure path/config logic.

Suggested split: `res_config.zig` (555-751), `res_menu.zig` (798-1243), `res_ingest.zig` (1416-1774), `res_qr.zig` (416-525); promote cache/drop/shot APIs out of app dirs. Effort L; risk medium-high.

### 5.4 Important — publish app boot boilerplate and duplicate TransportFactory

Canonical type: `sf/src/std_http.zig:1175-1178`.
Duplicate types: `common/tls_http.zig:37-40`, `common/mock_http.zig:14-17`.
Adapters/boot copies: `z98arch/main.zig:66-128,147-184`; `z98sky/main.zig:66-137,156-193`; `z98up/main.zig:83-146,171-208`; `z98wall/main.zig:751-757`; `z98res/main.zig:232-307,323-363`.

Status: `z98wall/fetch.zig:103-105` now aliases `tls_http.TransportFactory`, but the shared modules still define their own factory types and the publish-app adapters remain. `common/cred.zig`, `common/tls_http.zig`, `common/mock_http.zig`, `common/text_fold.zig`, `common/ui_gfx.zig`, and `common/pixel_source*.zig` are delivered; see §5.12 for new duplication.

Suggested: export ready-made `http.TransportFactory` constructors from `tls_http`/`mock_http` (one error mapping), delete per-app adapters, and add `common/app_boot.zig` for base/join/crash with a redaction callback. Effort S-M; risk low.

### 5.5 Minor — z98up/z98sky repeat arena cleanup

`z98up/main.zig:342-372,411-431,451-453`; `z98sky/main.zig:258-318,340-343`.

Suggested: `freeStages` helper; no `defer` (compiler lowers function-top defer too early). Effort S; risk low.

### 5.6 Minor — hand-rolled INI scanners copied

`z98res/main.zig:555-751`; `z98drop/drop.zig:526-614`; `z98clip/clip.zig:341-435`; `z98wall/cache.zig:187-269`.

Behavior differs: `cache.zig:250` strips `\r`; res/drop/clip do not. Bool parsing and unknown-key handling duplicated.

Suggested: `common/ini.zig` line/section iterator with callback; migrate one at a time. Effort M; risk medium.

### 5.7 Minor — image scale/fit policy duplicated

`z98wall/wall.zig:111-197`; `z98view/main.zig:332-453`.

Duplicate `scaledDims`, `composeScratchBytes`, JPEG candidate search, PNG downscale choice, 2M-pixel and 8 MB scratch gates. Viewer has `fit`; wall is FILL-only.

Suggested: `common/image_select.zig` or stdlib helper beside `std_image.fitCrop`; parameterize mode/status. Effort M; risk medium.

### 5.8 Minor — `fetchOnce` mixed transaction

`z98wall/fetch.zig:1195-1393`, especially `1250-1392`: manifest load, source dispatch, metadata gate, temp download, CRC, backup/rename, manifest save, rollback in one function. 21 `catch {}` cleanup sites in file.

Suggested: `installOne` + `commitManifest`; centralize temp cleanup. Effort M; risk medium.

### 5.9 Minor — shared TLS transport is globally single-flight

`common/tls_http.zig:53-55,159-205,247-285`: one module-level `g_tls_session`/`g_tls_rng` reused by every `openTransport`. Two concurrent transports would alias TLS state. Current apps are serial; invariant undocumented.

Suggested: embed TLS state in `Conn`, or document/assert single active transport. Effort M; risk medium.

### 5.10 Minor — server-engine logic lacks native tests

`z98drop/tests/tier_drop.sh:1-20`; `z98clip/tests/tier_clip.sh:1-30`; `z98res/tests/tier_ingest.sh:1-20`.

Token compare, query parse, state round-trip, config clamps, and response framing are pure and testable, but gates are Wine/source-assertion first. z98res has no native unit test.

Suggested: `drop_core_test.zig`, `clip_core_test.zig`, `res_core_test.zig`; optional shared test harness. Effort S-M; risk low.

### 5.11 z98 do-not-refactor

- `z98wall/wall.zig:215-238` — local civil-date helpers; deliberate no-OS-import boundary.
- `z98wall/main.zig:464-557` — explicit GPA stage allocation/free order; encodes 24 MB budget and compiler defer workaround.
- `z98tls/main.zig:90-101,396-460,581-692` — diagnostic replay/`--dump-hello` path; forcing through common TLS hides session internals.
- `z98view/main.zig:105-112,279-301` — local `SystemParametersInfoA`/work-area fallback; avoids std_shell dependency.
- `z98zip/main.zig:28-37,148-161` — local `@cInclude`/`CreateDirectoryA`/`mkdir`; native-gate boundary.
- `z98wall/cache.zig:659-694` — hand-rolled `[crc32]` guard above `std_state` 4 KiB cap.
- `drop.zig:631-641` / `clip.zig:461-471` — constant-time token compare; preserve fixed-length mismatch accumulator.
- `common/mock_http.zig:63-74` — 64-byte read chunking intentionally crosses streaming boundaries.
- `z98clip` use of `std_shell_clip` — already correct shared boundary.

### 5.12 P5-M4D native clients and app-common layer

Scope: `z98gem`, `z98irc`, `z98print`, the `common/` modules added for them, and
the `z98shot` PixelSource integration. No Critical reachable defect was found;
the items below are Important or Minor and are evidence for a later plan.

#### 5.12.1 Important — credential helper residue

`common/cred.zig:114-130` shifts registry rows without zeroing the vacated row;
`hasSecrets()` (`:164-166`) can then reopen core dumps while the old secret
bytes remain. `siblingPath` (`:138-153`) has a fixed 512-byte buffer and
`forget` ignores failure (`:185-194`), so a long path can leave `.bk`/`.tp`
plaintext copies. Effort S; risk low (CLI forget is usually a fresh process),
but the contract should wipe the registry and fail closed on backup cleanup.
Add a save → forget → registry-empty test.

#### 5.12.2 Important — transport is forked three ways

`z98gem/main.zig:527-682` and `z98irc/main.zig:511-620` duplicate time/net/TLS
connect and pump code. `z98print/ipp_client.zig:350-431` uses `common/tls_http`
for TLS but a private plain-HTTP transport. `common/tls_http` and
`common/mock_http` still own duplicate factory types; adapters remain in
arch/sky/up/wall.

Suggested: extract `common/tls_conn.zig` for fixed-buffer time/net/TLS
connect/read/write/close plus timeout constants; keep protocol framing
app-local. Export ready-made `std_http.TransportFactory` constructors from the
shared modules rather than forcing Gemini/IRC through HTTP abstractions.
Effort M; risk M.

#### 5.12.3 Important — `z98gem` silent render loss

`z98gem/main.zig:878-887` blanks a folded line that does not fit `[4096]u8`.
`:900-908` renders zero lines for a >512-line document while reporting
`truncated=0`. `Line.off/len` are `u16` (`:889-898`), so 65,536 bytes of render
output traps under `-fsafe` or wraps under `-ffast`.

Suggested: use `u32` offsets/lengths (or reject before the cast), mark
`truncated`/error when folding or line extraction overflows, and chunk long
logical lines instead of dropping them. Effort S-M; risk low.

#### 5.12.4 Important — CHANGED pin is only guarded by widget flags

`z98gem/main.zig:1004-1023`: `acceptPending` does not re-check `g_modal`, so a
direct/replayed OK event can fetch despite a `.changed` fingerprint modal
(`:383-406,1111-1117`). Add an early `g_modal == .changed` / `.none` guard and
test the delivered event, not only the disabled widget. Effort S; risk low.

#### 5.12.5 Important — test-only code and fabricated output in production

`z98irc/client.zig:96-139` embeds send logs/counters; `z98irc/main.zig:1293-1316`
prints literal values such as `tabs=2 active=0`, `rle=ok`, and
`backoff=1000,...`, so regressions can pass. `z98print/ipp_client.zig:19,70-100,271-323,777-805`
links `common/mock_http` and replay state into the production `Client`.
`z98gem` ships an unused `testClientHello` (`:1750-1765`) while its test keeps a
copy (`tests/gem_test.zig:39-67`) and claims it calls the app builder.

Suggested: move replay/mock wiring and send telemetry behind `tests/`, or
explicitly sanction in-binary replay as the operator-approved architecture.
Derive emitted test values from real state; delete dead exports. Effort M;
risk M (test artifact policy decision).

#### 5.12.6 Important — print behavior and memory

`z98print/format.zig:30,81` silently stops text PostScript at 60 lines and
still succeeds. `main.zig:604-635` returns 0 after four job polls without a
completed state. `main.zig:63-79` reserves roughly 35 MiB of BSS (16 MiB arena,
4 MiB image, 2 MiB request/doc/PS, 4 MiB output, etc.), far above gem/irc and
undocumented in README/WIN98.

Suggested: return a distinct text-too-long/pagination policy; return nonzero
and emit a timeout status for an incomplete job; reduce or document the memory
budget. Effort S-M; risk low-medium. The memory target is an operator decision.

#### 5.12.7 Important — duplicated TOFU pins, UI replay, boot, and file helpers

- `z98gem/known.zig` and `z98print/known.zig` are identical 229-line copies
  except for comments. Extract `common/tofu_pins.zig`; keep pin policy
  app-local (gem modal, print CLI).
- The 14-field UI event parser/replayer is copied in gem/irc/print
  (`gem/main.zig:1357-1497,1683-1729`; `irc/main.zig:1056-1161,1513-1560`;
  `print/main.zig:1002-1119`). Extract `common/ui_replay.zig` with a callback;
  keep dispatch local.
- `joinPath`/`dirOf`/`setBase`/crash/CLI loops still repeat across
  arch/sky/up/res/clip/shot plus new gem/irc/print. Extend the existing
  `common/app_boot.zig`, `common/cli.zig`, `common/ini.zig`, and fixed-buffer
  file-read plan rather than inventing generic abstractions.
- `z98res/main.zig:30-33` imports `../z98drop/drop.zig`,
  `../z98shot/main.zig`, and `../z98wall/cache.zig`. Promote the screenshot core
  out of `z98shot/main.zig` before splitting z98res.

#### 5.12.8 Minor — common-module polish

- `common/ui_gfx.zig:64-75` paints one cell per `gfxDrawText` call (up to 4000
  calls/frame) and ignores `Cell.attr`; coalesce same-style runs or document
  the limitation.
- `common/mock_http.zig:19-22,76-81,145-148` has a dead `Exchange.request`,
  unused `expectedRequest`, and returns `data.len` when capture truncated.
  Either assert requests or delete the dead surface.
- `z98shot/main.zig:48,264-290` checks `width*3` but BMP stride rounds to 4;
  width 8193 would overflow `g_row_buf`. Guard the effective row stride.
- `z98print` TOFU expiry silently refreshes and continues while gem requires an
  explicit modal; this is a policy decision, not just a code smell.
- `z98shot` PixelSource layering is the good model: neutral PNM source, Win32
  GDI in a separate file, no copied BMP writer.

#### 5.12.9 Z98 / do-not-refactor for this layer

- Do not push Gemini or IRC through the HTTP `TransportFactory`; they are not
  HTTP. Extract a raw TLS connector instead.
- Do not replace fixed IRC rings, gem source buffers, or fixed UI buffers with
  heap/dynamic abstractions. Preserve caller arenas, fixed arrays, out-params,
  function-pointer seams, and manual cleanup.
- Do not introduce generics, methods, traits, `anytype`, or comptime
  abstractions. Use concrete functions and fixed structs.
- Do not replace manual cleanup with `defer`/`errdefer`; the compiler lowering
  workaround is deliberate.
- No unmarked compiler-defect workaround was found in the new apps.

---

## 6. Examples: demos, games, language samples

Overall: mostly appropriate. Tiny samples are intentionally simple. Large demos are structured and tested. Main issues are stale harnesses/docs and misleading arena API.

### 6.1 Important — stale small-example `run.sh` harnesses

`examples/z98/hello/run.sh:5,12` (same in ~10 files). `ZIG0="$SCRIPT_DIR/../../zig0"` resolves to the `archive/zig0/examples/zig0/` directory, not a compiler; link line uses legacy `archive/zig0/src/runtime`, not zig1 recipes. `examples/run_all_examples.sh:9` calls these stale scripts and omits most scoped demos.

Suggested: one shared smoke harness from the zig1 recipe, or delete these and list in one canonical runner. Effort S; risk low.

### 6.2 Important — JSON parser API lies about arena ownership

See 3.11. `json_parser`, `_upgraded`, `_workaround`.

### 6.3 Important — `rogue_mud_upgraded` is not a coherent upgrade

`rogue_mud_upgraded/main.zig:24` removed base async NPC/client coroutine globals; `lib/combat.zig:58` is synchronous `updateEnemies(arena,dungeon)`; `main.zig:481-523` adds compiler-probe `demoInfo`. But `NOTES.md` is byte-identical to base and still claims async 22-module networking (`NOTES.md:4-7,45-48`); README claims enhanced networking.

Suggested: document the real delta, rename to `rogue_mud_sync`/`rogue_mud_features`, or restore async if "upgraded" means superset. Keep `demo/net_main.zig` one-line fork. Effort M; risk low-medium.

### 6.4 Minor — lisp upgraded docs identify the wrong program

`lisp_interpreter_upgraded/README.md:1`, `NOTES.md:1` say `lisp_interpreter_curr`; build commands target curr paths. `missing_features_lisp.md:10`, `stress_expressions.md:3` also reference curr. `json_parser_upgraded/NOTES.md` is a byte-identical copy of base.

Suggested: update names/paths; add "delta from curr". Effort S; risk low.

### 6.5 Minor — Game of Life 174-line copy with 3-line platform delta

`game_of_life/main.zig:42,90,119` vs `main_lin.zig:42,90,119`: only `Cell.Dead` syntax, `system("cls")` vs `system("clear")`, one type annotation.

Suggested: `life.zig` core + two tiny roots. Effort S-M; risk low.

### 6.6 Minor — `mud_server` stalls pipelined commands

`mud_server/main.zig:256-277`: processes only first newline, shifts remaining bytes, then suspends. After `recv` drains kernel buffer, select may not report leftover user-space line. `"look\r\nnorth\r\n"` can wait indefinitely.

Suggested: drain all complete lines before suspend, or track buffered newline. Effort S; risk low.

### 6.7 Minor — stale expected outputs

`days_in_month/NOTES.md:33-39` describes month-name/null-byte output, but `main.zig:19-23` prints numeric month lines. `tco_defer/NOTES.md:23-34` describes actual wrong output; README says no useful behavior.

Suggested: regenerate NOTES or label as compiler-regression fixtures. Effort S; risk low.

### 6.8 Minor — LZW `defer` demo registered too late

`lzw/main.zig:23-45`: `defer` after fallible work and early returns, so completion line is skipped on error; `errdefer` in `compress.zig:5`/`decompress.zig:21` plus main catch can double-report.

Suggested: move completion defer to function start or centralize finish path. Effort S; risk low.

### 6.9 Intentional duplication — do not DRY

- Lisp family: standalone evolutionary snapshots; old variants intentionally broken/limited.
- `json_parser_workaround`: hand-rolled tags/`switch` deliberately contrasts with `union(enum)`.
- `json_parser_upgraded`: 2-line switch-expression delta.
- `rogue_mud_upgraded/demo/net_main.zig`: exact one-line flag fork.
- `tco_*`: each isolates one TCO edge case.
- `gfx_demo`: single-file harness/test modes keep compile graph small.

---

## 7. Stdlib: transport, TLS, HTTP, X.509

Overall: solid sans-I/O bones; fixed buffers, explicit bounds, pump APIs, function-pointer seams. Not yet hardened: transport abstraction bypassed, security parsers duplicated, two-pass modules.

### 7.1 Important — `std_http.get/post` bypass transport and TLS

See 3.7.

### 7.2 Important — redirect policy forked

`std_http.zig:1517-1527,1591-1604,1431-1448` vs `1364-1400`.

`get`/`post` follow one hop, no host/https downgrade checks, relative Location incorrect, `post` resends body on 301/302/303. Body path rejects 301/302/303 and applies `RedirectPolicy`.

Suggested: one `resolveLocation` + `RedirectPolicy` follower; 303 → GET. Effort M; risk M-H.

### 7.3 Important — TLS duplicates X.509 key/sig/OID parsing

`std_tls.zig:946-1152,550-570,2154-2156` vs `std_x509.zig:117-151,795-868,906-988`.

`std_tls` reimplements ECDSA DER, RSA key parsing, SPKI parsing, OID/sig-alg tables, PQ dispatch. `handleCertificate` verifies via `x509VerifyChain`, then parses leaf and SPKI again. `findPath` re-parses intermediates on every recursion (`std_x509.zig:1217-1272`). Divergence is security-critical.

Suggested: expose `x509.spkiParse`/key+sig classification once; have `x509VerifyChain` return parsed leaf `Cert`; reuse OID table. Effort M; risk M.

### 7.4 Important — `std_hpa` counts then rebuilds

`std_hpa.zig:234-332` vs `386-466`: duplicate transition detection, node counting, cross edges, O(n²) intra-cluster `jpsFind`. Build does expensive work twice.

Suggested: one analysis pass or shared enumerators. Effort M; risk H (exactness).

### 7.5 Important — HTTP/2 leaks TLS/net state

`std_http2.zig:14-20,543-591,1730-1782,1856-1869`: owns `fd: net.Socket`, imports `std_tls`/`std_tls_io`/`std_net`, `http2Close` special-cases `tls_io` pending despite generic `Transport`.

Suggested: extend `Transport` with `pending_fn`/`flush_fn` or close-status; remove `tls_io`/`fd` from `Http2Conn`. Effort M; risk M.

### 7.6 Minor — header/body parsing repeated

`std_http.zig:259-314,599-672,447-469,896-920,747-765`: header parsing/body reading 3-4 times.

Suggested: call `readResponseBodyBuffered` everywhere; one header-line iterator. Effort L; risk low.

### 7.7 Minor — request-head construction repeated

`std_http.zig:555-589,809-823,865-894,1013-1055,1469-1479`: five builders with duplicate default-port/scheme logic though `parseTransportUrl` supplies port.

Suggested: one `buildHead`. Effort L-M; risk low.

### 7.8 Minor — TLS offer lists manually mirrored

`std_tls.zig:1799-1830` vs `1367-1486,1504-1605`: `clientOffersSuite`/`clientOffersGroup`/`clientOfferedKeyShare` mirror ClientHello lists; comment admits "Mirror". Drift can accept unoffered or reject offered.

Suggested: one offer table driving builder/predicates. Effort M; risk M-L.

### 7.9 Minor — TLS 1.2 AES-GCM nonce inlined

`std_tls.zig:279-293,345-353,403-410`: nonce construction inlined in `protectRecord`; `recordNonce`/`recordNonce13` duplicate XOR case.

Suggested: one nonce helper per layout, always called. Effort L; risk low.

### 7.10 Minor — `std_tcpip` IPv4 checksum duplication

`std_tcpip.zig:570-613` vs `1037-1060`: `buildSegment` vs `writeIpv4Header`; `pseudoSum` vs `pseudoSumFor`. Also `tcpConnect` predictable ISS `0x12340000 + id*0x101` (`:736`).

Suggested: shared header/pseudo-sum; RNG ISN if exposed. Effort L; risk low.

### 7.11 Minor — error taxonomy duplicated/lossy

`std_tls_io.zig:17-49`; `std_http2.zig:1807-1833`: `TlsIoError` relists all `TlsError` + `NetError`; `http2MapTlsError` maps cert errors to generic.

Suggested: compose error sets; one boundary mapping. Effort L-M; risk low.

### 7.12 Minor — test-only surface in production

`std_http1.zig:303-326` (`sendMemory`/`connMemory`); `std_upload.zig:61-63` (`sleep_fn`); `std_rootca.zig:18,30-39` (`std_pq_test` + `pqTestBundle`).

Suggested: use existing seams; isolate PQ test vectors. Effort L; risk low.

### 7.13 Transport do-not-refactor

- TLS record codec/AEAD layouts `std_tls.zig:172-461`.
- `HttpTransport`/`ResponseSink`/`RequestSource`/`ReplaySource` seams `std_http.zig:319-341`.
- HTTP/2 `FrameReader`/`FrameWriter`, flow control, CONTINUATION scratch `std_http2.zig:275-437,1038-1450`.
- HPACK static/Huffman tables/dynamic ring `std_hpack.zig:506-697`.
- `std_tcpip` sans-I/O pump contract/fixed buffers `std_tcpip.zig:114-214,951-1027`.
- `std_x509` ASN.1/time/fixed arrays `std_x509.zig:153-668,870-904`; move only key/sig classification.
- `std_hpa` arena save/restore/JPS semantics `std_hpa.zig:386-397,621-828`.
- Generated `std_rootca_data.zig` and trust-store contract.

---

## 8. Stdlib: crypto / PQ

Overall: substantially coherent: pure modules, fixed arrays, caller state, explicit wrap arithmetic, no hidden heap, KATs, careful scalar/KEM handling. Main weakness: boundaries and duplicated security metadata.

### 8.1 Important — `std_crypto` God boundary

`std_crypto.zig:1970-2335`: RSA verification, `HashAlg`, PKCS#1 v1.5, PSS, MGF1, Montgomery big-int share a file with hashes/MAC/KDF/CRC/RC4/modpow.

Suggested: move RSA/PKCS#1/PSS to `std_rsa.zig`; re-export if needed. Effort M; risk low if pure move.

### 8.2 Important — WireGuard RNG reset

See 3.4.

### 8.3 Important — HMAC-BLAKE2s name collision

See 3.5.

### 8.4 Important — AES table timing

See 3.6.

### 8.5 Minor — ChaCha output-too-small silent no-op

`std_cipher.zig:184-197`: `chacha20Xor` returns void and does nothing when `dst.len < src.len`.

Suggested: `!void` with error, or enforce equal lengths. Effort low; risk medium (signature/call sites).

### 8.6 Minor — WireGuard replay leaves plaintext in caller buffer

`std_wireguard.zig:891-893`: decrypted plaintext written to `out` before `replayAccept`; replay returns `.dropped_replay` but leaves plaintext.

Suggested: zero `out` on rejection, or decrypt to temp. Effort low; risk low-medium.

### 8.7 Minor — SHA-384/SHA-512 duplication

`std_crypto.zig:1282-1294,1503-1541`: identical state structs; `sha384Update`/`sha512Update` exact copies.

Suggested: alias/shared core; distinct final truncation. Effort low; risk low.

### 8.8 Minor — ML-KEM SampleNTT duplicated

`std_mlkem.zig:303-327` vs `502-536`: rejection loop duplicated between public `parse` and `sampleNtt`; `parse` public mostly for fixtures.

Suggested: `sampleNtt` calls `parse`, or delete one. Effort low; risk low.

### 8.9 Minor — PQ hybrid restates ML-KEM lengths

`std_pq_hybrid.zig:28-42` vs `std_mlkem.zig:103-111`: ML-KEM-768 lengths duplicated although `mlkem768.ek_bytes` etc. exist.

Suggested: export/reference constants. Effort low; risk low.

### 8.10 Minor — dead crypto helpers/constants

`std_crypto.zig:25-37,1261-1280`; `std_wireguard.zig:38,48`: `rotl32`/`rotr32`/`rotl64`/`rotr64` unused; `mask64` only serves dead rotations; `WG_REKEY_AFTER_MESSAGES` unenforced; `WG_COOKIE_NONCE_LEN` unused.

Suggested: delete, or enforce rekey with tests. Effort low; risk low.

### 8.11 Minor — PQ test registry leaks into production

`std_pq_test.zig:185-197,452-489`; `std_rootca.zig:18,30-39`: `std_rootca` imports PQ KAT globals and exposes `pqTestBundle`; `hexDecode` lacks length/nibble validation and result ignored. Many algebra internals are `pub` mainly for fixtures (`std_mlkem.zig:42-56,307`; `std_mldsa.zig:32-46,320`).

Suggested: test-only module/facade; validate hex; mark fixture surface. Effort M; risk low-medium.

### 8.12 Minor — KAT coverage/provenance gaps

`std_pq_test.zig:262-272,323-326,412-450`: ML-KEM registry only positive vectors; SLH-DSA only "good"; hybrid vectors locally derived; no RFC transcript. Implicit-rejection/malformed paths not pinned.

Suggested: ACVP decaps invalid/IR and negative SLH-DSA vectors; source IDs/URLs in `PqKat`. Effort M; risk low.

### 8.13 Crypto DRY candidates

- HChaCha20/ChaCha quarter-round belongs in `std_cipher`; WireGuard reimplements at `std_wireguard.zig:742-795`.
- Real HMAC-BLAKE2s streaming in `std_crypto` or `std_hmac`; rename keyed BLAKE2s.
- SHA-384/512 update/core once.
- SampleNTT once.
- ML-KEM length constants from `std_mlkem`.
- AES-128/256-GCM setup/tag scaffolding (`std_cipher.zig:956-988,1032-1064`) only with narrow block seam.
- `load32le`/`store32le`, `copyBytes`/`zeroBytes`/`fillRandom` repeated; consolidate carefully.

### 8.14 Crypto do-not-refactor

- Unrolled SHA-1/SHA-256/SHA-512/MD5 compression/rotations `std_crypto.zig:66-140,247-394,496-711,1319-1470`.
- Keccak-f[1600] `[50]u32` sponge `std_shake.zig:24-309`.
- Poly1305 5x26 limbs, ChaCha20, GHASH `std_cipher.zig:81-167,231-379,783-857`.
- X25519 ref10/BearSSL i31 `std_ecc.zig:49-502,508-1161`.
- ML-KEM NTT/Montgomery/Barrett/canonical/FO `std_mlkem.zig:148-366,542-871`.
- ML-DSA NTT/modQ/norm/hint/verify `std_mldsa.zig:157-251,320-563`.
- SLH-DSA ADRS/domains/WOTS/FORS/XMSS/hypertree `std_slhdsa.zig:314-546,647-1073`.
- WireGuard transcript/KDF/mac/cookie `std_wireguard.zig:216-291,419-563`.
- RSA Montgomery/PKCS#1/PSS `std_crypto.zig:2005-2335` — move only.
- FIPS parameter tables `std_mlkem.zig:56-123`, `std_mldsa.zig:46-137`, `std_slhdsa.zig:80-285`.

---

## 9. Stdlib: media / GFX / UI

Overall: deliberate and mostly disciplined. Documented arena ownership, explicit errors, fixed arrays, function-pointer seams, neutral `std_gfx_px_core`. Codecs are format-specific for good reasons. Tests strong. Main issues: fragmented codec facade, God PAL, duplicated QR/BMP/font.

### 9.1 Important — codec contract fragmentation

`std_jpeg.zig:1076`, `std_png.zig:294`, `std_gif.zig:388`, `std_tga.zig:159`, `std_pnm.zig:79`, `std_bmp.zig:165`.

JPEG/PNG take `arena + scratch`; GIF/TGA/PNM/BMP take `arena`. Only JPEG/PNG have `*Dimensions` + `decodeScaled` (`std_jpeg.zig:1040`, `std_png.zig:260,359`). Consumers repeat switch/classification: `z98view/main.zig:303-312`, `z98wall/main.zig:225-251`, `z98sky/atproto.zig:672-696`.

Suggested: app-common `image_load.zig`: `decodeAny`/`dimensionsAny`, normalized `Ok/TooLarge/Oom/Unsupported/Corrupt`; keep `std_image` codec-free. Effort M; risk L.

### 9.2 Important — `std_gfx_pal` God PAL

`std_gfx_pal.zig:38-147,287-606,661-756,826-1100,1615-1793,2010-2153,2377-2634`: Win32 constants, COM vtables, DDraw, GDI atlas, px 565 present, banded DIB, theme, event pump, clipboard. `GfxState` in "pure" core carries Windows/DDraw handles (`std_gfx_px_core.zig:75-94`).

Suggested split without state change: `std_gfx_pal_px.zig` (px create/lock/present/expand), `std_gfx_pal_text.zig` (atlas/text), `std_gfx_pal_clip.zig` (clipboard); leave COM/window/pump. Effort H; risk M.

### 9.3 Important — clipboard implemented twice

`std_gfx_pal.zig:2552-2634` vs `std_shell_pal.zig:152-226`.

Gfx clipboard: `hwnd` owner, no open retry, LF→CRLF, no size cap. Shell: null owner, 8 retries, no CRLF normalization, 32 KiB cap. `MAX_CLIP` duplicated `std_shell_pal.zig:40`, `std_shell_clip.zig:8`.

Suggested: one Win32 clipboard helper; move CRLF/cap/filter into target-neutral `std_shell_clip`. Effort M; risk M.

### 9.4 Important — QR/quiet-zone rendering duplicated

`std_qr.zig:618-658`; `std_resident.zig:279-317`; `std_resident_pal.zig:353-398`; app copies: `z98res/main.zig:446-495`, `z98sky/atproto.zig:854-899`, `z98arch/ia.zig:430-475`, `z98clip/main.zig:191-240`, `z98drop/main.zig:235-285`, `z98up/upload.zig:824-870`.

Quiet-zone offset, scale, bit inversion, bottom-up BMP row order repeated; types differ (`u8` vs `u32` scale).

Suggested: `std_qr.moduleAt`/`renderScaled`; app-common `image_bmp.zig` with `writeQr1Bit`/`writeText1Bit` over `std_bmp`. Effort M; risk L.

### 9.5 Minor — dead params/errors/fields/test seams

`std_gif.zig:126-130,376`; `std_bmp.zig:24`; `std_pngenc.zig:25`; `std_gfx_px_core.zig:12`; `std_image.zig:28`; `std_qr.zig:48`. GIF `decodeLzw` unused arena; `BmpError.OutOfMemory`, `PngEncodeError.OutOfMemory`, `PxError.OutOfMemory` never occur; `RGB8` unused; `QrWorkspace.out_mods` unused. Test hooks in `std_gfx_pal.zig:2260-2345,797-816,846`; `std_gfx_px.zig:375-387`.

Suggested: remove or mark frozen; move test seams to test PAL if build permits. Effort S; risk L.

### 9.6 Minor — `renderMono` scale zero

See 3.8.

### 9.7 Minor — resident QR API pretends to be resident-scoped

`std_resident.zig:322-343`; `std_resident_pal.zig:108-109,403-468`: `showQrWindow(r,...)`/`pollQrWindow(r)`/`closeQrWindow(r)` ignore `r`; PAL stores one global `g_qr_gfx/g_qr_open`.

Suggested: store handle in `Resident`/`Ctx`, or validate singleton and remove parameter. Effort M; risk L-M.

### 9.8 Minor — resident launcher fixed globals; `openTest` swallows init errors

`std_resident.zig:105-109,123-136,195-220,454-463`: fixed `[8]` menu/proc tables; global launch buffers; `openTest` uses `tasks[i].init(...) catch {};` at `:219`; menu INI fixed 4096 arena.

Suggested: return/record init status; zero tables on init; name caps; check INI size. Effort S-M; risk L.

### 9.9 Minor — duplicated limits/constants

`std_gfx_pal.zig:100-101` vs `std_gfx_px_core.zig:69-70`; `std_resident.zig:273` vs `std_resident_pal.zig:347`; `std_shell.zig:24` vs `std_shell_pal.zig:31`; `std_shell_pal.zig:40` vs `std_shell_clip.zig:8`; `std_gfx.zig:28` vs `std_gfx_pal.zig:167-170`; `std_gdi_capture.zig:111`.

Suggested: shared neutral `std_ui_limits.zig` or import canonical constants from owner. Effort S-M; risk L.

### 9.10 Minor — 8x16 font owned by `std_image` and duplicated

`std_image.zig:529-694`; `undersanded/font8x16.zig:13-119`; `std_resident_pal.zig:383-390`; `std_gfx_px_core.zig:41-48`.

Suggested: `std_font8x16.zig` with `GLYPHS` + `drawText8x16`; update consumers; delete example copy. Effort M; risk L-M. Preserve bytes/license.

### 9.11 Minor — `std_gdi_capture` breaks std/PAL split

`std_gdi_capture.zig:1-24,104-106`: public module directly `@cInclude("<windows.h>")`, declares Win32 externs, exposes GDI `Capture`; only `screen`/`drawCursor` runtime-guarded.

Suggested: neutral API + `std_gdi_capture_pal.zig`, or document Windows-only and keep out of neutral closures. Effort M; risk L-M.

### 9.12 Minor — codec KATs are self-generated

`stdlib_jpeg_decode_xmod/main.zig:10-17`; `stdlib_png_downscale_xmod/main.zig:398-410`; `stdlib_jpeg_scale_xmod/main.zig:13-15`; `z98view/tests/tier_view.sh:28-30`.

Fixtures made by in-fixture encoders; PNG downscale compared against `std_image.boxDownscale`; JPEG scale uses same downscaler with tolerance. Symmetric writer/reader bugs can cancel.

Suggested: small committed corpus with reference-decoder RGBA hashes: 16-bit PNG + tRNS, real 4:2:0 JPEG with AC, EXIF orientation, interlaced GIF, RLE TGA. Effort S-M; risk L.

### 9.13 Media do-not-refactor

- `std_gfx_px_core` pure software pixel core, clipping/565/LUT/glyph.
- Per-format codec internals: JPEG Huffman/IDCT/scaled IDCT/chroma/EXIF; PNG streaming sinks/filters/inflater; GIF LZW/interlace; TGA RLE/cursor; PNM header; BMP reader.
- JPEG/PNG arena/scratch contracts.
- Function-pointer seams `Task`, `LaunchIo`, deflate sinks, HTTP transport.
- QR ECC/mask/penalty tables, font bytes/license, DDraw COM vtables, Win98 layouts, 4M-pixel cap, 16 KiB row cap, 33-rect coalescing, banded GDI DIB.
- Low-level `std_bmp` streaming writer; build helpers above it.
- Committed golden/stdout tests.

---

## 10. Stdlib: core / data / platform

Overall: above prototype. Contract-first headers, explicit errors, fixed buffers, vtable seams, strong fixtures, real OS paths. Weaknesses: foundational arithmetic, duplicated byte/line seams, test seams in production.

### 10.1 Important — `std_arena` overflow

See 3.1.

### 10.2 Important — `std_gpa` safe-free footer trust

See 3.2.

### 10.3 Important — `std_upload` no-progress 308

See 3.3.

### 10.4 Minor — upload retry classification drift

`std_upload.zig:595-604` vs `708-712`: single-PUT `uploadPutRedirect` maps only `RedirectDenied` to `NonRetryable`; `BadUrl`/`BadHeader`/`TooLarge` become retryable `HttpFailed`; chunk path correctly fail-fasts.

Suggested: shared classifier. Effort S; risk low.

### 10.5 Minor — `std_stream` duplication

See 3.12.

### 10.6 Minor — mutable `pub var` test seams

`std_state.zig:25-27`; `std_upload.zig:63`; `std_os.zig:37-38`: function pointers/globals exposed; `argc()`/`argv()` before `initArgs` reads undefined.

Suggested: seam struct/private `*With`; initialize OS globals and explicit `initialized`. Effort M; risk medium (API churn).

### 10.7 Minor — error taxonomy drift

`std_state.zig:142`; `std_json.zig:32-39`: body-too-large reported as `OutOfMemory`; `body.len + TAIL_LEN` can overflow; `JsonError` carries `OutputFull`/`Unsupported` never emitted.

Suggested: `StateError.BodyTooLarge`; overflow-safe compare; trim/justify JSON members. Effort S; risk low.

### 10.8 Minor — `std_json` aggregate import

`std_json.zig:29`: imports aggregate `std` for `std.arena`, unlike siblings importing `std_arena.zig` directly; contrary to path boundary.

Suggested: import by path. Effort S; risk low.

### 10.9 Minor — Windows `Dir.path` lifetime mismatch

`std_file.zig:473-475` vs `483-491`: Windows `Dir.path` aliases caller slice; POSIX copies into arena, contradicting documented lifetime.

Suggested: copy on Windows or set empty; no current read. Effort S; risk low.

### 10.10 Minor — `std_time` gettimeofday ignored

See 3.9. Also document/pin `std_time_pal.zig:58` `time() -> i64` against i386 `time_t` widening.

### 10.11 Minor — `std_buf` overflow/growth waste

See 3.10.

### 10.12 Minor — GPA target config dead

`std_gpa.zig:64,182`: `GpaConfig.target` stored but never read; profiles differ only by `medium_max`/`chunk_bytes`. TargetProfile implies behavior that does not exist.

Suggested: remove or derive/validate sizes. Effort S; risk low.

### 10.13 Additional core notes

- `std_pool.zig:114-127`: no double-free detection despite "validation always on".
- `std_os.zig:54-58`: `argv(i)` no bound check.
- `std_path83.zig:141`: hardcoded `'\\'` (Win-only module, unguarded).
- `std_stream` sync/async and `await*` scalar-status workarounds are forced by async frame layout.
- `std_sort` `I32Box`/`U32Box`/`StrBox` boilerplate is the Z98 replacement for generics; do not replace with `void*` stride.

### 10.14 Core DRY candidates

- `std_endian` / extend `std_mem`: `getU*LE/BE`, `putU*`, `eqBytes`, `hex8`; replaces duplication in `std_buf`, `std_upload`, `std_file`, `std_state`, `std_wireguard`, `std_x509`.
- `LineWindow` core for `std_stream`.
- `nullVoid`: 13 copies across file/os/page/time/audio/gfx/pal; move to shared base.
- CRC-framed state codec: `std_state` and `std_upload` share CRC32; share LE field codec/frame.
- Upload source shim: fold `DirectShim`/`ReplayShim` and read functions; share retry classifier.
- GPA: isolate tier internals; delete dead config.

### 10.15 Core do-not-refactor

- `std_stream` sync/async split and `await*` scalar-status workaround.
- `std_sort` concrete wrapper boilerplate.
- Hardcoded POSIX/Win32 constants in `std_file`/`std_page`.
- `@isWindows()` pruning and per-module PAL files.
- GPA fixture introspection of packed headers/magic.
- `std_buf` arena-owned no-deinit model and `std_state` rollback order.

---

## 11. Consolidated refactor backlog (candidate order)

This is triage evidence, not authorization.

### P0: correctness/security first

1. `std_arena` overflow guard.
2. `std_gpa` safe-free footer validation.
3. `std_upload` no-progress 308 loop + retry classifier.
4. WireGuard `wgInit` RNG contract.
5. `hmacBlake2s` rename (and shared real HMAC-BLAKE2s if needed).
6. AES table timing: document threat model or plan bitsliced AES.
7. `std_http.get/post` over transport/TLS + one redirect policy.
8. JSON parser arena ownership (examples).
9. `renderMono` zero-scale guard; `std_time` gettimeofday failure; `std_buf` growth guards.
10. Remove/fix mutable test seams and test-only production APIs.
11. P5-M4D: `cred` registry/backup residue; gem render bounds and `.changed`
    re-check; print incomplete-job success and 60-line text cap; shot effective
    row-stride guard. These are small and precede cosmetic extraction.

### P1: app-common substrate

Delivered in M4C/M4D: `common/tls_http.zig`, `common/mock_http.zig`,
`common/cred.zig`, `common/text_fold.zig`, `common/ui_gfx.zig`,
`common/pixel_source.zig`, and `common/pixel_source_win.zig`. Do not re-plan
these as missing.

1. `common/qr_bmp.zig`.
2. `common/lan_http.zig` (incremental: token/query/state/log then pump).
3. `common/app_boot.zig` (base/join/crash/redaction; add new app call sites).
4. `common/ini.zig`.
5. `common/cli.zig`.
6. `common/image_select.zig` + `common/image_load.zig`.
7. Export ready-made `std_http.TransportFactory` constructors; delete adapters.
8. `common/tofu_pins.zig` (gem/print identical pin store).
9. `common/ui_replay.zig` (gem/irc/print event parsing/replay).
10. `common/tls_conn.zig` (raw Gemini/IRC TLS connect/pump; share the TLS core,
    not HTTP protocol).
11. Fixed-buffer whole-file read helper; extend the shared tier harness pattern.
12. Shared test harness where duplication is high.

### P2: stdlib boundaries

1. `std_http`: one head builder, one body reader, one redirect follower; thin `get`/`post`.
2. `std_x509`/`std_tls`: one SPKI/key/sig/OID parser; one offer table.
3. `std_http2`: transport close/pending seam; remove TLS/net state.
4. `std_endian` / `LineWindow`; state/upload CRC codec.
5. Split `std_crypto` RSA; dedupe SHA-384/512; ML-KEM constants/SampleNTT.
6. `std_font8x16`; QR render helper; one clipboard helper; shared UI limits.
7. Split `std_gfx_pal` by function group.
8. `std_gdi_capture` neutral/PAL split.

### P3: example decomposition

1. z9git: split transport/state/checkout/log/pack-index; use common TLS.
2. z9play: extract playback and WAV; unify FLAC bit-source/residual.
3. z98res: split config/menu/QR/ingest/supervision; remove cross-app internal imports.
4. z9gb: move emitter globals into `Emit`.
5. z9torr: bencode helper; z9edit/z9torr move self-tests out of production.
6. Stale demo harness/docs; JSON parser arena; rogue/lisp notes; Game of Life; mud pipelining; LZW defer.
7. Add independent codec corpus hashes.
8. z98gem: separate transport/render/UI; remove dead test export; correct the
   replay claim.
9. z98irc: move send telemetry/replay out of the production `Client`; derive
   test output from state; add a native client transcript test.
10. z98print: split the production client from the mock/replay harness; decide
    text pagination and job-timeout exit policy; reduce/document BSS.
11. z98res: promote `z98shot`’s screenshot core to a library module before
    splitting the 1933-line root.
12. P5-M4D: add at least one external/reference-generated TLS, IPP, or codec
    transcript per protocol family; remaining fixtures are self-generated.

---

## 12. Z98 constraints that shape any plan

- No methods, generics, traits, closures, or `comptime`.
- Use free functions, fixed arrays, tagged unions, explicit error sets, function-pointer seams.
- No hidden heap; caller-owned arenas/buffers.
- Preserve `@cInclude` isolation in `_pal` modules; neutral modules must not import Windows headers.
- Preserve COM vtable slot order, Win98 struct sizes/layouts, `extern "stdcall"` types, closed-world symbol behavior.
- Dependency direction: neutral core → no PAL; app common → stdlib; stdlib → no app.
- `defer`/`errdefer` not reliable in this compiler; manual cleanup is intentional.
- Noreturn catch blocks lower poorly; keep app-local failure helpers.
- Inner `undefined` in returned structs mis-lowers; use out-params.
- No `[]synthetic`; fixed arrays/named structs.
- `switch` needs `else`.
- `-fsafe` traps on discarded high bits; keep masked shifts and `+%`/`-%`/`*%` where intentional.
- Constant-time selects and explicit wrap arithmetic are security-sensitive; do not "simplify".
- 1 MiB stack / 32-bit / coroutine frame stability justify module globals.
- Async frame-layout workaround forces scalar-status loops; do not collapse.
- Direct imports only, no aggregate `std` barrel (with existing exceptions noted).

---

## 13. Evidence limitations / verification plan for the later plan

- Audit was read-only; most findings are static inspection, not runtime reproduction.
- Spot-checked directly: `std_arena` guard, GPA safe-free footer use, upload 308 loop, `wgInit` RNG, `hmacBlake2s`, QR `renderMono`, `std_time` gettimeofday, JSON parser arena, `std_http.get/post`.
- P5-M4D refresh at `b6280e71` was a separate read-only static audit of the new apps/common layer; no compiler, Wine, or tier runs were performed for §5.12.
- Before fixing, each claim should get a focused RED test or repro:
  - arena near-`maxInt` size;
  - GPA corrupted previous footer under `safe_checks`;
  - upload mock server returning repeating 308 with same Range;
  - WireGuard deterministic key check after init without reseed;
  - HMAC-BLAKE2s known-answer mismatch/name test;
  - HTTP `get` to `https` and redirect-host/downgrade cases;
  - JSON parser with two arenas proving which one is used;
  - QR scale 0; time failure injection; buf overflow.
- Refactors should be gated by existing apps’ tiers and stdlib fixtures; no full-suite churn for docs-only changes.

---

## 14. Merge hygiene note

Historical note from the original baseline: local merge `p5/m4c-publish-apps` → `zig1_start` at `dfc57bf8` also brought `.superpowers/sdd/2026-12-07-z98-p5-m4c-publish-apps-plan/task-16-fix-report.md` into git. The plan expected `/tmp` logs, not a committed SDD report. This document does not remove it; decide separately whether a cleanup commit is wanted. The current baseline is `b6280e71`; this note does not affect the P5-M4D findings.

---

## 15. Evidence source summary

- Controller metrics: file counts, LOC, `std_rootca_data` exclusion, merge state.
- Agent A: z9 tools.
- Agent B: z98 apps/common.
- Agent C: demos/games/language samples.
- Agent D: stdlib transport/TLS/HTTP.
- Agent E: stdlib crypto/PQ.
- Agent F: stdlib media/GFX.
- Agent G: stdlib core/data/platform.
- Controller spot-checks: `std_arena.zig`, `std_gpa.zig`, `std_upload.zig`, `std_wireguard.zig`, `std_crypto.zig`, `std_qr.zig`, `std_time.zig`, `json_parser`, `std_http.zig`.
