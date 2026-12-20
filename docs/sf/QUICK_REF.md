> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# Z98 Compiler Quick Reference

## ⭐ SUBAGENT CHEAT-SHEET — READ THIS SECTION BEFORE ANY BUILD/COMPILE/RUN ⭐

**Every subagent doing build/compile/run/gate work MUST read this section first.** These are the
exact, verified commands. Do not improvise flags or rediscover linking — copy these.

> **Runtime safety:** `-fsafe` is the default (six runtime checks — cast / div-mod / shift /
> null-unwrap / index-OOB / integer-overflow — plus `undefined` `0xAA` poison); `-ffast` disables
> them. `unreachable`/`@panic` trap in **both** modes (`@panic` prints `panic: <msg>` to **stderr**).
> `std.arena.alloc` is `ArenaError![*]u8` — use `try`/`catch`, never `orelse` (`error[3016]`).

> **Mutable `for` capture (`|*item|`):** `for (xs) |*item|` / `|*item, index|` binds a pointer
> into the iterable storage (`*T`, or `*const T` for a const element type such as `[]const T` /
> `*const [N]T`, or a const-bound array; a const binding of a mutable slice keeps `*T`); `item.*` /
> `item.field` write through it while the binding stays immutable. A range iterable, a
> non-variable array value, or an iterable with no resolvable element type rejects `error[3078]`.
> `if`/`while`/switch-prong pointer captures remain unsupported.

> **CWD collision hazard:** `zig1` writes shared `.zig1_*.tmp` spill files in the CWD. Two `zig1`
> runs in the same directory collide — parallel invocations can emit empty or corrupt dumps, and a
> byte-identity/pin md5 taken from such a run is meaningless. Run gate/compile invocations
> **sequentially**, or give each run its own CWD. Measured 2026-10-27: two parallel dumps in one CWD
> produced empty stdout (md5 `d41d8cd98f00b204e9800998ecf8427e`); sequential reruns were clean.

### Build zig1 (the compiler under test)

zig0 is retired and the old zig0 cycle (`sf/scripts/build_release.sh`,
`sf/build/out_release/`) no longer builds current `sf/src` — do NOT use it as
the build path or gate on it. Rebuild from the committed seed with the recipe
in the next section; that is the only supported path.

### Seed model — rebuild zig1 from the committed seed (`release/seed/`) [updated: 2026-12-19 — seed v183]

**Seed location + contents:** the committed rotating seeds are
`release/seed/zig1-seed.tgz` (Linux/gcc canonical fixed point) and
`release/seed/zig1_seed_w9.zip` (Win9x companion) — both git-tracked;
provenance + rotation history in `release/seed/CHANGELOG.md`, full recipes +
current md5s in the archive's `zig1-seed/SEED_README.txt` and the v183 CHANGELOG entry.

**Current seed: v183** — label seed v183 (P5M5 post-audit stdlib batch). Rotated
2026-12-19 from packaging base HEAD `f8d45462` (FPE1) after FPE2 `std_epub`
PE1-001/002/028 fixes; compiler fixed point unchanged. Archived binary md5
(= fixed point) `f6f7fc8adecc6c38802e2acfa04000aa`; archive md5
`87cc316158d6f5c59240387a04c43cda`; Win9x zip md5
`d458c3babcb71ae0869765dd2f075811`; `gen/` 48 `.c` + 49 `.h` (13,488,153
bytes); `lib/` **130** std `.zig` (`std.zig` + 129 `std_*.zig`; by-path **112** =
94 public/core + 17 `*_pal` companions + 1 internal `std_rootca_data` data
module) plus `lib/manifest.md5` (per-file std attribution pin, manifest md5
`c4d2cc2d2b3cbc662dd9f3d033cb75f0`; same module inventory as v182 including
the P5M5 S2–S9 modules `std_xml.zig`, `std_flow.zig`, `std_html.zig`,
`std_ui_keys.zig`, `std_dav.zig`, `std_ws.zig`, `std_rss.zig`, `std_epub.zig`,
with `std_epub.zig` carrying the post-audit scratch/index/listing fixes).
A rebuild from the committed v183 archive is two-hop
**hop1 == hop2 == `f6f7fc8a…`**. The compiler source is **`-fsafe`-clean**.
v183 keeps the fixed point `f6f7fc8a…` unchanged (stdlib-only rotation):
fixture pin 532 dirs = 522 `repro/mi_matrix/stdlib_*` + 10 `stdlib_test/*`
(FPE1 added the ui flags panic fixture, FPE2 added the epub workspace fixture);
crosscheck 10/10; emit 9/9; full fast fixtures 532/0 and safe 529/532 with 3
pre-existing unrelated safe-trap fixtures; fuzz 5/5 x 10000; perf 6/6.
v182 (now superseded) was the P5M5 stdlib freeze (label seed v182 (P5M5 stdlib
batch), packaging base HEAD `c83f120b`, archive md5
`95757a3d4b47d5902637bdb74376b181`, Win9x zip md5
`2165a06263e3253fd08109648c0cf6b4`, manifest md5
`aa808809d6ce8b1bb36579b1b170f9e0`, `lib/` moved 122 -> 130 via the eight
plan-authorized P5M5 modules, fixture pin 530, corpus 1540 = 1330 OK / 63
GREEN / 147 FAIL / 0 ICE / 0 CRASH, frozen `frozen_1124.txt` unchanged,
fixed point unchanged `f6f7fc8a…`).
v181 (now superseded) moves the fixed point from `d29feed8…` to `f6f7fc8a…` with the F1 C89/OWC
emitter fixes (G1 declaration-order, G2-a/b/c aggregate zero-init, G2-d
tagged-union payload zeroing) and adds 27 durable C89 fixtures (corpus 1488 =
1461 + 27; frozen `frozen_1124.txt` unchanged); the `lib/` payload is unchanged
at 122 std files; the fixture pin is 478 dirs.
v180 (now superseded) adds the Windows no-CRT Option B CRT shims (`memmove`,
`memcmp`, `memchr`, `strcmp`, `strchr`, `strrchr`, `strcpy`, `strncpy`) to the
emitted `zig_runtime.c`; the compiler fixed point moved from `0e78817e…` to
`d29feed8…`; the `lib/` payload is unchanged at 122 std files; the fixture pin
is 478 dirs.
v179 (now superseded) was the merged P2/TLS stdlib rotation (Tasks 31-35): HTTP/2 transport I/O split,
endian/state-frame/LineWindow helpers, X.509 parser-table and TLS offer-table
dedupe, RSA verify and SHA/ML-KEM boundary cleanup, font/QR/clipboard/GFX PAL/GDI
capture splits, and TLS handshake/chain/KeyUpdate remediation. The compiler is
unchanged (fixed point stays `0e78817e…`); only the `lib/` payload moved; the
fixture pin is 478 dirs (the Task 42 full sweep is complete).
v178 (now superseded) was the Part B P0 stdlib safety rotation (Tasks 21-25):
subtraction-safe arena/GPA/buffer bounds, upload/crypto contracts, unified HTTP
transport redirects, small core fixes, and P5-M4D safety residues. The compiler
was unchanged (fixed point stays `0e78817e…`); the `lib/` payload was 112 std
files (by-path 94 = 82+11+1); the fixture pin was 449 dirs.
v177 (now superseded) was the P5 post-M4D OWC/UI repair freeze: universal emitted-C89 literal
chunking moved the fixed point to `0e78817e…` (Tasks 2F/2BF), `std_pq_test`
startup decoding is hardened (Task 3), `<shellapi.h>` precedes every hand
`Shell_NotifyIconA` declaration (Task 1F), and the shared UI substrate lands
(Tasks 5-9). The six Part A by-path modules `std_ui`, `std_gemini`, `std_irc`,
`std_ipp`, `std_ps`, `std_pwg` remain, with no new `std.zig` re-exports; the D38
unique top-level prefixes `UI_MAX_CELLS`, `GFX_MAX_CELLS`, `QR_MAX_CELLS` are
retained; the fixture pin is 446 dirs, the gate is 446
dirs / 0 failures, crosscheck 10/10, emit 9/9. Hardware/Win98/OWC/MSVC/live
services remain operator-only PENDING (no hardware claim). v174 (now
superseded) was the P5-M4C Task 15
regression-edge hardening (v173 was the Task 9C
redirect-hardening fix; v172 was the redirect/replay hardening; v171 was the
P5-M4C publish-apps stdlib freeze; the P5-M4B PQ/TLS surface is unchanged):
`std_http.HttpError.RedirectDenied` covers disallowed host, HTTPS downgrade,
hop/loop, missing/ambiguous `Location`, and reset failure; every `Location`
form is normalized (absolute, protocol-relative, relative, query-only,
trailing/duplicate slash, dot segments); `std_upload` maps
`RedirectDenied`/`BadUrl`/`BadHeader`/`TooLarge` to `NonRetryable` and uses a
fixed `[16]Header` chunk copy (17+ rejected before I/O). v173 adds
initial-host suffix validation, CR/NUL rejection in absolute `Location`,
trimmed sensitive-header matching, and relative `Location` dot-segment
normalization. v172 added `std_http` `RedirectPolicy`, `TransportFactory`,
`ReplaySource`, and `httpRequestBodyRedirectOver` for bounded 307/308
body-request redirects (HTTPS/host policy, sensitive-header forwarding,
reset-before-replay), and `std_upload` added `UploadSource.reset_fn`,
`UploadRedirect`, and `uploadPutRedirect` for the single-PUT IA path. v171
added `std_jsonw`
streaming JSON writer, `std_upload` resumable/chunked
upload substrate (`lo`/`hi` 64-bit lengths, `TooLarge` at/above 4 GiB single
PUT, CRC/rollback resume, redacted headers/URLs), and `std_shell_clip`
target-neutral clipboard filter (`MAX_CLIP = 32768`). `std_http` adds
streaming PUT with `Expect: 100-continue`; `std_pngenc` adds fixed-Huffman
`encodeCompressed`; `std_qr` grows to v4-v6 (capacities 78/106/134, `MAX_URL`)
with all consumer buffers updated; `std_shell` adds `clipboardGetText`
(bounded `OpenClipboard` retry, 32 KiB cap). The 64-bit file-offset behavior
is audited/pinned (Windows fixture only) and the IA/Bluesky/YouTube
credential-hygiene/`--forget` expectations are defined. The seven new pinned
P5-M4C fixtures took the full gate to 434 dirs / 0 failures, crosscheck 10/10,
emit 9/9. Hardware performance was **PENDING** (no hardware claim). The fixed
point stayed `1a42993a…` and the `lib/` payload remained 106 std files,
by-path 88.
v170 (now superseded) was the P5-M4B PQ/TLS constant-collision fix rotation
(unique `MLKEM_MAX_K`/`MLDSA_MAX_K`/`SLH_MAX_K`/`MLKEM_Q`, ML-DSA
`sampleInBall` sign-bit capture, compiler defect **D38**; fixed point stayed
`1a42993a…` at 103 files, by-path 85, 427 dirs / 0 failures).
v168 (now superseded) was the P5-M4A PNG-scratch rotation.
v167 (now superseded) was the initial P5-M4A refinements rotation.
v166 (now superseded) was the D33 decoder-cap workaround: the five
BMP/PNG/GIF/TGA/PNM decoders rename their `max_pixels` parameter to `max_px` so
a passed 2M app cap is honored instead of the imported 4M library constant (the
Z98 `@intCast` name-resolution collision is recorded as D33 in
`examples/compiler_defects.md`); the fixed point stayed `1a42993a…` at 97 std
files, by-path 79.
v165 (now superseded) was the bounded JPEG/fit lifetime rotation: `std_jpeg.decode`
takes a caller-owned scratch arena for component planes/MCU buffers and writes
the final RGBA8 (EXIF orientation applied during the final write) to the output
arena; `std_image.fitCrop` keeps at most one full-size horizontal intermediate
in scratch and writes the final image to the output arena, so boxH + boxV +
output are never live together.
v164 (now superseded) was the banded GDI px present rotation: it enabled
`1..1600x1200` `gfxPxOpen` while memory mode and `gfxPxAttach` keep 640x480,
and the px GDI fallback presents in 32-row horizontal bands through a ~200 KiB
static BGRX DIB instead of a 7.68 MB full-frame buffer.
v163 (now superseded) first reopened the freeze for the variable-size window
with a full-frame GDI DIB.
v162 (now superseded) was the P5-M3 codecs/pixels stdlib freeze: the compiler
was unchanged (fixed point stays `1a42993a…`) and the `lib/` payload grew to 97
std files from nine new codec/image/JSON modules (`std_json`, `std_image`,
`std_zip`, `std_png`, `std_pngenc`, `std_jpeg`, `std_gif`, `std_tga`,
`std_pnm`), by-path 79.
v161 (now superseded) is the P5-M2 F1 cdecl-convention rotation: default-cdecl
Z98 definitions and forward declarations carry `Z98_CDECL`, the two stdlib Win32
injections use the OWC postfix spelling, and the eight emission pins moved by
the added token; the `lib/` payload stayed at 88 std files.
v160 (now superseded) was the Task 11 Win32 binding ownership rotation: the
compiler was unchanged (fixed point stayed `9b0f17fb…`) and the `lib/` payload
grew to 88 std files.
v159 (now superseded) was the M2 bytes-in/bytes-out stdlib rotation: the
compiler was unchanged (fixed point stays `9b0f17fb…`) and the `lib/` payload
grew to 85 std files.
v158 (now superseded) was the T2-1 `std_sntp` budget-elapsed fix rotation: the
compiler was unchanged (fixed point stays `9b0f17fb…`) and the 76-file `lib/`
set was carried forward. v157 (now superseded) was the M1 trusted-base stdlib
rotation: the compiler was unchanged (fixed point stays `9b0f17fb…`) and the
`lib/` payload grew to 76 std files.
v156 is the F10 D31 / F11b quality-remediation rotation: the shared array-copy
sink transport now covers C-adjusted parameters, indexed/field/global rows,
pointer and pointer-to-array destinations, tagged/untagged union payloads, and
the Z98-only async row source; F11b adds one shared `resolveFieldDesignator`,
one array-copy preflight, fail-closed non-array field sources, scratch-writer
hardening, and the bounded M-6/M-7 merges. F2/F9 source forms are unchanged.
The fixed point moved from v155 `edaa9547…` to `9b0f17fb…`; the eight emission
pins are unchanged because no stored-source emission moved (table below).
Corpus is `1306 = 1118 OK / 62 GREEN / 126 FAIL / 0 ICE / 0 CRASH` (class md5
`528bdbe99f1d47abc2dbd1f5df0ea978`); frozen-1124 is
`74aa4b134b557299dd1b40ab31a7f582` with zero movers. D29 and D30 remain open.
Operator OWC 1.9 / MSVC 6 / MinGW GCC 3.4.2 P4 / Win98 hardware evidence is
pending; Wine is supporting evidence only.
v155 (now superseded) was the F9 array-value generalization rotation:
array-field and deref returns, optional returns, array parameters and call
arguments, nested arrays, and async array stores share the F2 structural
copy/ABI transport; F2's original local-source shapes were correct and are
unchanged, so F9 extends coverage, not a rebaseline. It moved the fixed point
from v154 `0ed51f64…` to `edaa9547…`.
v154 (now superseded, provisional) was the compiler critical-defect fixes
rotation: F1 nested/indexed-base array lvalues, F2/F2a array-by-value
transport, F3 untyped nested array field materialization, F4/F4b function
aliases, F5 zero-length array consts, F6 explicit `Z98_CDECL` on bare function
pointers, F7 header-visible mapped stdcall direct calls, F8 `*_os` provider +
D23 negative + F6 baseline refs, and H/Task 14a header-declared same-module
extern aliases; it moved the fixed point from v153 `a2fc8105…` to `0ed51f64…`
and the eight emission pins moved only by F6's `Z98_CDECL` token.
v153 (now superseded) was the stdlib paint/present non-565 GDI fix rotation:
it restored the format gate (DD only for a 565 primary, GDI otherwise) and
carried the optimized `pxGdiPresent565` 565 -> 32bpp BGRX DIB path; the
compiler source was unchanged, so the fixed point stayed `a2fc8105…`.
v152 (now superseded) was the stdlib paint/present rotation:
`scripts/seed/archive_seed.sh` packages every current `sf/src/std*.zig`
dynamically in `LC_ALL=C` sorted order, so the archive `lib/` grew from 65 to
69 files and carried the updated gfx modules.
v151 (now superseded) was the Windows console prelude-guard rotation: it
supersedes v150 (which was cut before the Task 3b-H prelude-guard fix) and
carries the `c89_emit` console prelude macro guards for console+`std_net`
modules, so OWC no longer fails there; the fixed point moved from
`0f72ce60…` to `a2fc8105…`, and `lib/` remained 65.
v150 (now superseded) was the Win9x `-osw` emission-restore rotation: the
`c89_emit` error-union main-wrapper declaration-order fix (strict C89), the
sema module-member `error[3060]` diagnostic, and the current `lib/` (including
`std_dinput.zig`/`std_dinput_pal.zig` with `dinputPollRaw`/`pollRaw`). v149 was
the std-only Phase 4 P3 final-review rotation; its narrative and fixed-point
history remain in `release/seed/CHANGELOG.md`.


**Win9x companion zip:** `release/seed/zig1_seed_w9.zip` unpacks to
`zig1-seed-w9/{README.txt, lib/, win/}`. `win/` is the Windows-target
`zig1 -osw` compiler C/runtime with the two emitted static-CRT compiler
build scripts plus the MinGW fallback pair, no prebuilt `zig1.exe`. To build
the compiler on the era machine:

```bat
rem OpenWatcom: run C:\WATCOM\OWSETENV.BAT in this window first
cd zig1-seed-w9\win
build_owc_crt.bat
copy prog.exe ..\zig1.exe
```

or `build_target_crt.bat` from a fresh window after `VCVARS32.BAT` (never with
the Watcom env); with a Windows-hosted MinGW gcc put its `bin` directory on
`PATH` and use `build_mingw_crt.bat` (CRT-linked) or `build_mingw_nocrt.bat`
(no-CRT). The OpenWatcom/MSVC scripts read compiler flags from `z98_cc.rsp`
(`/fpc` / `/Op`) and link inputs from `z98_link.lnk` / `z98_link.rsp`; the
MinGW scripts are response-file-free (gcc 3.4.5 has no `@file`) with explicit
chunked `gcc -r` partial links and a short final link. Each script echoes
every command and its output to `00.txt` in `win/` (last line `Built: prog.exe`
or `BUILD FAILED`) and writes `prog.exe` (arguments are ignored by design — the
scripts are command.com-safe); copy it to `..\zig1.exe`. The MSVC script's
`CL_EXE` / `LINK_EXE` variables can point at absolute tool paths when another
toolchain shadows `cl.exe`/`link.exe`. `..\lib\` is the standard library. The MSVC/OWC pair uses a static CRT (`/MT` / OpenWatcom static CLIB),
no `msvcrt.dll`, single EXE, and may import KERNEL32 names beyond the strict 9x
whitelist. The compiler
source in the zip is `-fsafe`-clean; the Windows-hosted `std_async.zig:259`
field-resolution failure was root-caused to a C89 update-stream fseek elision
in `spill_store.zig` and fixed, so this CRT build is **app-ready**. The compiler's own
no-CRT build is deferred until the asm_x86 backend; emitted programs still
default to no-CRT. The zip is not a fixed-point artifact; `archive_seed.sh`
packs it deterministically with python3 `zipfile`.


Top-level `zig1-seed/`: `zig1` (reference binary), `gen/` (its self-emission C89
module set — 48 `.c` + 49 `.h`, including `zig_special_types.h`; the emitted
runtime/support sources are NOT in `gen/`), top-level `c_exit.c`, `runtime/`
(the emitted 6: `zig_compat.h`, `zig_runtime.h`, `zig_special_types.h`,
`zig_runtime.c`, `zig_pal.c`, `zig_nocrt.c` — NO `net_prelude.h`), `lib/` (the
tracked seed archive **v183 carries the full 130 std `.zig`** = `std.zig` plus
129 `std_*.zig`; `scripts/seed/build_from_seed.sh` and `archive_seed.sh` install
the current `sf/src` set into the produced compiler's `lib/` and the archive;
`archive_seed.sh` packages every current `sf/src/std*.zig` dynamically in
`LC_ALL=C` sorted order),
and `SEED_README.txt`.

**Std-module inventory:** the `sf/src` std set is **129** `std_*.zig` + `std.zig`
(`std_io`, `std_fmt`, `std_arena`, `std_str`, `std_mem`, `std_math`, `std_debug`,
`std_net`, `std_async`, `std_audio`, `std_audio_core`, `std_bits`, `std_os`, `std_os_pal`, `std_time`,
`std_time_pal`, `std_page`, `std_page_pal`, `std_gpa`, `std_pool`, `std_buf`,
`std_file`, `std_file_pal`, `std_stdin`,
`std_stdin_pal`, `std_stream`, `std_crypto`, `std_cipher`, `std_ecc`, `std_endian`,
`std_parse`, `std_bencode`, `std_bmp`, `std_font8x16`, `std_clipboard_pal`,
`std_map`, `std_sort`, `std_heap`, `std_rle`, `std_rootca`, `std_rootca_data`, `std_rsa`, `std_base64`, `std_hex`,
`std_utf8`, `std_http`, `std_http1`, `std_multipart`, `std_rand`, `std_noise`, `std_lz4`, `std_zstd`,
`std_deflate`, `std_ddraw`, `std_ddraw_pal`, `std_dinput`, `std_dinput_pal`, `std_dsound`, `std_dsound_pal`, `std_num`, `std_path83`, `std_pathfind`, `std_hpa`, `std_physics`, `std_qr`, `std_asn1`, `std_x509`,
`std_tls`, `std_tls_io`, `std_hpack`, `std_http2`, `std_http2_io`, `std_win32_base`, `std_win32_gdi`, `std_win32_shell`, `std_wireguard`, `std_wsa_async`, `std_tcpip`, `std_gfx`, `std_gfx_clip_pal`, `std_gfx_core_pal`, `std_gfx_pal`, `std_gfx_px_pal`, `std_gfx_text_pal`, `std_gfx_px`, `std_gfx_px_core`,
`std_sntp`, `std_state`, `std_time_sync`, `std_shell`, `std_shell_pal`, `std_resident`, `std_resident_pal`, `std_gdi_capture`, `std_gdi_capture_pal`, `std_fold`, `std_fft`, `std_json`, `std_image`, `std_zip`, `std_png`, `std_pngenc`, `std_jpeg`, `std_gif`, `std_tga`, `std_pnm`, `std_mldsa`, `std_mlkem`, `std_pq_hybrid`, `std_pq_test`, `std_shake`, `std_slhdsa`, `std_jsonw`, `std_upload`, `std_shell_clip`, `std_ui`, `std_gemini`, `std_irc`, `std_ipp`, `std_ps`, `std_pwg`, plus the P5M5 S2–S9 modules `std_xml`, `std_flow`, `std_html`, `std_ui_keys`, `std_dav`, `std_ws`, `std_rss`, `std_epub`). `std.zig` re-exports
the core **17** names (`io/fmt/arena/str/mem/math/debug/net/async/bits/os/time/page/gpa/pool/buf/fold`);
the higher-layer modules (L3-L6) are imported by path, not re-exported.
`scripts/seed/build_from_seed.sh` installs all 130 into the rebuilt compiler's `lib/`; by-path is **112** = 94 public/core + 17 `*_pal` + 1 `std_rootca_data`.

**Phase 3.1 allocators (`std.page`/`std.gpa`/`std.pool`) — scope and limits.**
`std.page` exposes `posix_mode` = `auto`/`remap`/`protect`/`modern` (POSIX
`mmap`/`mprotect`; Windows `VirtualAlloc`); the optional `madvise_fn` callback is
used only by the `modern` mode. Win32 `pageRelease` is
`VirtualFree(ptr, 0, MEM_RELEASE)` — the size argument is deliberately 0, unlike
POSIX `munmap`, which rounds the reservation size. `std.gpa` profiles are
`target32/64/128/256/512/modern`; the default is `target64` (64 KiB medium cap,
2 MiB chunks, 64 MB target). `align` must be a power of two in `[8, 4096]`.
`safe_checks` is explicit in `GpaConfig`: `-fsafe` alone does **not** enable the
GPA magic/ownership validation. TLS is design-only; `.encrypted` is deferred;
there is no compiler allocator migration and no security or cycle-target claim.
Win9x evidence is cross-build/Wine only.
**`std_crypto` (M4):** carries streaming SHA-1/SHA-256/MD5 + CRC-32 plus RC4 (`rc4Init`/`rc4Apply`, RFC 6229 vectors) and modular exponentiation (`modpow`, fixed 32-bit limbs sized for the MSE/PE 768-bit Diffie-Hellman prime) for the encrypted handshake.
**`std_crypto` M2 additions:** SHA-384/512, HMAC-SHA256 (one-shot + streaming), HKDF extract/expand (RFC 5869), BLAKE2s + HMAC-BLAKE2s (RFC 7693 / WireGuard MAC). **`std_rsa`:** verify-only RSA PKCS#1 v1.5 / PSS (RFC 8017, generic modexp cap 4096-bit) over `std_crypto` hashes; errors `BadSignature` / `Corrupt` (`UnsupportedAlgorithm` is unrepresentable via `HashAlg`).
**`std_cipher` (M2):** ChaCha20 (RFC 8439, 20 rounds unrolled), Poly1305 (donna 5×26-bit limbs, constant-time), ChaCha20-Poly1305 AEAD (`error.AuthenticationFailed`), AES-128 (FIPS-197, 4 KiB `const` T-tables `R/r` rodata), AES-128-GCM (SP800-38D, GHASH 4-bit tables). Pure, no heap/arena; fixtures `stdlib_chacha_poly_xmod` + `stdlib_aes_gcm_xmod`; T-table gate `scripts/compiler/gate_cipher_rodata.sh`. Doc: `sf/docs/std_lib/cipher.md`.
**`std_ecc` (M2):** X25519 (ref10 26/25-bit ladder, RFC 7748 clamp + all-zero `error.WeakPublicKey`), P-256 keygen/ECDH/ECDSA verify, P-384 ECDSA verify (shared BearSSL i31 engine, MIT). No heap/libm/f64; constant-time scalar paths; uncompressed pubkeys 65/97 bytes. Fixtures `stdlib_x25519_xmod` + `stdlib_ecc_verify_xmod` (plus `scripts/stdlib/run_ecc_safe.sh`). Doc: `sf/docs/std_lib/ecc.md`.
**`std_asn1` (M3):** streaming DER TLV reader (`Asn1Reader`/`Tlv`/`TagClass`, `asn1Init`/`asn1Remaining`/`asn1ReadTlv`); no allocation, slices alias the input, definite/minimal-length only, `error.Corrupt` only. Fixture `stdlib_asn1_xmod`. Doc: `sf/docs/std_lib/asn1.md`.
**`std_x509` (M3):** certificate parse (`Cert`/`x509Parse`), browser-grade leaf-to-anchor chain verification (`x509VerifyChain`, depth ≤ 8, exact §5.4 error set), SAN dNSName-only hostname matching, and pinned §5.5 trust store (`trustStoreLoad`). Fixtures `stdlib_x509_parse_xmod`, `stdlib_x509_verify_xmod`, `stdlib_truststore_xmod`. Asset + converter: `examples/z98/demo/tls_demo/ca_store.bin`, `examples/z98/demo/tls_demo/caconv/`. Doc: `sf/docs/std_lib/x509.md`.
**`std_tls` (M4/M5):** sans-I/O TLS 1.2/1.3 record layer + client handshakes — 5-byte header, 16 KiB plaintext cap, four TLS 1.2 suites (`ECDHE-{ECDSA,RSA}-{AES128-GCM,CHACHA20-POLY1305}-SHA256`) plus two TLS 1.3 suites (`AES_128_GCM_SHA256`/`CHACHA20_POLY1305_SHA256`), RFC 5288/7905 nonces, ECDHE P-256/x25519 (1.2) and x25519 key_share (1.3), SNI, `std_x509` chain validation at the caller's `now_unix`, PRF_SHA256 Finished (1.2) / HKDF-Expand-Label + 32-byte Finished (1.3), ECDSA P-256/P-384 and RSA-PSS CertificateVerify (PKCS#1 v1.5 rejected), `SendClientHello … Established`. KeyUpdate is unsupported (receipt → `error.Closed`). Fixtures `stdlib_tls_record_xmod`, `stdlib_tls12_handshake_xmod`, `stdlib_tls13_handshake_xmod`, `stdlib_tls13_auth_xmod`, `stdlib_tls13_fallback_xmod`. Demo `examples/z98/demo/tls_demo`; tier includes local 1.3 (both suites), 1.2 fallback, and a `Z98_NET=1` RSA-PSS host. Doc: `sf/docs/std_lib/tls.md`.
**`std_tls` ALPN + `prefer_chacha20` (Phase 3.3):** `TlsConfig.alpn_h2` (default `false`) appends the ALPN extension offering `h2` then `http/1.1`; `TlsSession.alpn`/`tlsAlpnSelected` report `.none`/`.h2`/`.http11`/`.other`, and a server-selected protocol the client never offered is rejected (`HandshakeFailed`). `TlsConfig.prefer_chacha20` (default `false`) reorders suites ChaCha20-first (TLS 1.3 `0x1303` before `0x1301`; the TLS 1.2 ChaCha pair before AES) and supported groups x25519-first; the HTTP/2 path sets it, and the default keeps existing wire fixtures byte-identical. Fixture `stdlib_tls_alpn_xmod`; gate `scripts/stdlib/run_tls_alpn.sh`.
**`std_tls_io` (Phase 3.3):** nonblocking TLS socket driver on `std_net` — `TlsIo`, `TlsIoError` (the full `TlsError`∪`NetError` name union, 31 names; no catch-map), `tlsIoInit`/`tlsIoHandshakePump`/`tlsIoReadPump`/`tlsIoWritePump`/`tlsIoClose`/`tlsIoCloseForce`, with `tlsIoPending` (queued ciphertext, `out_off < out_len`) and `tlsIoClosePending` (a prior close deferred). The pumps are non-suspending, own their out/in buffers, flush pending wire bytes before each step, and return `WouldBlock` instead of blocking; `tlsIoCloseForce` flushes best-effort then closes the fd. Fixture `stdlib_tls_io_xmod`; gate `scripts/stdlib/run_async_io.sh <zig1> tlsio`.
**`std_hpack` (Phase 3.3):** 61-entry static table, integer/string codec, full canonical-Huffman decode (two-level table + rare-code tail), ring dynamic table with caller storage and O(1) eviction; encoding is literal-only. `hpackInit`/`hpackDecode`/`hpackEncode`; malformed input fails closed as `HpackError.Corrupt`. Fixtures `stdlib_hpack_vectors_xmod`, `stdlib_hpack_huffman_xmod`, `stdlib_hpack_dynamic_xmod`.
**`std_http2` (Phase 3.3):** frame/settings codec, connection/streams/flow control, transport close seam, and the body API; no `std_tls`/`std_tls_io`/`std_net` imports and no fd/TLS state on `Http2Conn`. `CloseStatus` is `http.CloseStatus` (`closed`/`pending`), `Transport.close_fn` is `fn (*void, bool) http.CloseStatus` (`bool` = force), and `http2OpenTransport` is the test seam. `std_http2_io` owns the TLS+ALPN and h2c adapters: `http2OpenTls` (returns `NotHttp2` unless `tlsAlpnSelected == .h2`), `http2OpenTcp`, `http2MapTlsError`, and `http2TlsClose`. `Http2Config` defaults: `max_streams` 16, `max_header_list` 65536, `initial_window` 65535, `max_frame_size` 16384, `header_table_size` 4096. `http2Submit` queues, `http2Pump` is non-suspending (`progress`/`would_block`/`closed`) and never blocks, and `http2Wait` suspends. The caller loop must select **read AND write** readiness with a bounded timeout and a stall watchdog, and re-arm writability whenever the pump reports pending output. A closed/reset stream slot is **leased**, not free: `http2Wait` by id stays valid until `http2Release` returns the slot to idle; `http2Close` reclaims abandoned leases and is graceful/retryable: it flushes HTTP output, calls `close_fn(state,false)`, returns `CloseStatus.pending` without finalizing while HTTP output or the transport close is pending, and the caller re-arms writability and retries until `.closed` (a blocked close never finalizes or leaks the socket); `http2TlsClose` preserves the queued-TLS-ciphertext (`tlsIoPending`) and deferred-close (`tlsIoClosePending`) ordering, driving one nonblocking `tlsIoWritePump(io, empty)` flush per call when ciphertext is queued and retrying TLS close until `.closed`; `http2CloseForce` is the unconditional teardown (one best-effort flush, calls `close_fn(state,true)` exactly once, unsent output dropped; TLS force uses `tlsIoCloseForce`, which closes the fd even when the final ciphertext flush would block), and `http2ClosePending` remains available for polling loops. No `http2Fd`; callers select readiness from their transport (`TlsIo.sock` for TLS or their socket for h2c). Buffered `TooLarge` is stream-local: `http2Pump` continues, `http2Wait` returns `error.TooLarge`, and other streams keep running. Malformed response header semantics (RFC 7540 §8.1.2.6: empty/uppercase/non-token names, CR/LF/NUL values, missing/duplicate/misordered `:status`) are also stream-local: RST that stream, keep pumping, and `http2Wait` returns `error.Protocol`; HPACK `Corrupt` remains connection-level. Convenience functions `http2Get`/`http2Post`/`http2GetStream`/`http2PostStream` are `Http2Error!void` with a trailing `id_out: *u32` (D14: Z98 cannot lower the suspending `Http2Error!u32` wrapper shape), wait internally, and do not release. Buffered bodies are copied into the **caller-owned `out.body` capacity** and capped at 1 MiB; over-cap or too-small capacity returns `TooLarge`, and larger bodies use `ResponseSink`. Headers stay valid until release. No server push, no priority scheduling, no HTTP/2 Upgrade. Fixtures `stdlib_http2_frames_xmod`/`_state_`/`_body_`/`_tls_`/`_h2c_xmod`; gates `run_fixtures.sh` / `run_phase33_safe.sh` and `run_http2.sh` (Node 18+; absent prints `SKIP`, never PASS). z9git remains HTTP/1.1.
**`std_wireguard` (M6):** sans-I/O WireGuard **initiator** (`WgDevice`/`WgPeer`, `wgInit`/`wgAddPeer`/`wgTick`/`wgReceive`/`wgSend`; `WgAction = union(enum){ none, send_handshake, send_keepalive, session_up, inner_packet, dropped_replay }`). NoiseIK per §5.7 with HKDF-BLAKE2s KDF and ChaCha20-Poly1305; initiation 148 B / response 92 B / transport header 16 B with zero padding to 16 and a 64-bit LE counter nonce. TAI64N comes from `wall_unix_ns` (never `now_ms` — a monotonic-derived timestamp is rejected as a replay after restart). Timers via `wgTick(now_ms)` only (no `sleep`): 120 s rekey, 180 s reject (`wgSend`/`wgReceive` → `error.SessionExpired`), 5 s + bounded jitter retry, 10 s keepalive. 2048-bit replay window (authenticate before window update), CookieReply consumption with `mac2` (generation out of scope), and rekey continuity (active session/keys/indices/counter/replay preserved while a new initiation is pending; the response installs pending state atomically and returns `.session_up`). Errors `Corrupt`/`AuthenticationFailed`/`NoSession`/`SessionExpired`/`OutputTooSmall` (+ `NoSpace`/`InvalidPeer`). Fixtures `stdlib_wg_handshake_xmod`, `stdlib_wg_transport_xmod`, crosscheck `stdlib_wireguard_cross_xmod` (3 vectors). Doc: `sf/docs/std_lib/wireguard.md`.
**`std_tcpip` (M7):** client-only userspace IPv4 stack (`TcpipConfig`/`TcpipStack`, `tcpipInit`/`tcpipPoll`, `tcpConnect`/`tcpSend`/`tcpRecv`/`tcpClose`, `udpOpen`/`udpSendTo`/`udpRecvFrom`, `dnsResolve`, `icmpPing`; `TcpipAction = union(enum){ send_pkt, wait, connected, data, closed, failed, done }`). Sans-I/O pump: the caller feeds raw IPv4 datagrams and sends the returned datagrams. TCP client only (3WHS, fixed 8 KiB window, MTU-authoritative `mss = min(peer MSS, mtu - 40)`, fixed 1 s RTO with simplified Karn, slow start + AIMD, no SACK/scaling, no fragment reassembly); UDP one TX/RX slot per socket; DNS A/IN only (CNAME chains `DnsFailed`); ICMP echo with fixed 1 s × 3 retries. `tcpipPoll` returns `.done` on a terminal DNS/ICMP request; the final helper call returns the A record/RTT or `DnsFailed`/terminal `Timeout`. State is arena-backed and fixed: `TcpipStack` 648 B + `max_sockets × (TcpSock 65648 + UdpSock 2988)`. Fixtures `stdlib_tcpip_tcp_xmod`, `stdlib_tcpip_udp_xmod`, `stdlib_tcpip_dns_xmod`; demo `examples/z98/demo/wireguard_demo`; tier `tier_wireguard.sh`. Doc: `sf/docs/std_lib/tcpip.md`.
**`std_http` transport (M4 + Phase 3 v136/v138):** `HttpTransport` (read/write/close callbacks) and `httpGetOver` (GET, HTTP/1.1, `Connection: close`, identity + chunked body decode) make HTTPS a std capability. Phase 3 adds `httpPostOver` (POST with `content_type`/`accept`; empty values omit those headers; same 1 MiB whole-body cap) and `httpPostStreamOver` with `ResponseSink` (headers land in `out_head` with an empty body; de-chunked body bytes flow to the sink in bounded ~1 MiB chunks, unbounded apart from hardware); the convenience `post()` mirrors `get()`. v138 adds `httpGetHeadersOver` (buffered GET with caller headers, including `Range` for static servers), `httpGetStreamOver` (the same extra-header GET with the body streamed to a `ResponseSink`), and `RequestSource`/`httpPostStreamBodyOver` (a POST request body streamed from a caller source with a declared `Content-Length`, response streamed through the same sink path). Extra-header names/values reject CR/LF/NUL with `BadHeader`. `get()`/`post()` follow a 301/302/303/307 `Location` once. The pure `parseResponse` still requires a `Content-Length` or a close-delimited body and rejects `Transfer-Encoding: chunked` with `BadResponse` (the transport paths decode chunked); keep-alive remains **DEFERRED**. Fixtures `stdlib_http_transport_xmod`, `stdlib_http_post_xmod`, `stdlib_http_post_stream_xmod` (v138 adds no new fixture dirs; the eight `stdlib_http_*` dirs are 8/8 PASS). Doc: `sf/docs/std_lib/http.md`.
**`std_zstd` dictionaries (Phase 3 v136):** `zstdDecompressDict(src, dst, dict, max_window_log) !u32` accepts RFC 8878 magic dictionaries (id parsed; a frame's nonzero dict id must match, a frame id of 0 accepts any supplied dict) and raw-content dictionaries (dict-id-0 frames only); the dict's entropy tables seed first-block Repeat and its content pre-seeds history. `zstdDecompress` itself is unchanged and still rejects a nonzero dict id. Fixtures `stdlib_zstd_dict_{basic,entropy,hist,mismatch,raw}_xmod`. Doc: `sf/docs/std_lib/zstd.md`.
**`std_deflate` (Phase 3 v136):** new L4 single-shot inflater, no heap, caller-owned `dst`. `inflateRaw(src, dst, used) !u32` decodes RFC 1951 raw DEFLATE; `inflateZlib(src, dst, used) !u32` validates the RFC 1950 CMF/FLG/FCHECK wrapper, rejects `FDICT`, and verifies Adler-32. Both write the consumed input byte count (wrapper included) to `used`; errors are `error.Corrupt` / `error.OutputTooSmall`. Fixtures `stdlib_deflate_*_xmod`. Doc: `sf/docs/std_lib/deflate.md`.
**`std_math` f64 (M2, z9play):** adds pure-Z98 `sqrt(x: f64) f64` (correctly rounded: exact integer square root of the significand, 0 ULP), plus `sin(x: f64) f64` / `cos(x: f64) f64` (Cody-Waite argument reduction on a split `2/pi` + fdlibm `__kernel_sin`/`__kernel_cos` minimax, one op per statement so the C89 emitter's f64 stores defeat x87 excess precision). **Pure Z98 — no libm, no `@sqrt`/`@sin`/`@cos` builtins**; the emitted C imports no math symbol (the z9play M2 tier asserts `nm -u` has no `sqrt`/`sin`/`cos`/`pow` and DT_NEEDED has no `libm`). `sin`/`cos` are valid for `|x| <= 2^20*(pi/2) ≈ 1.65e6` (fdlibm medium-reduction cap; covers the Vorbis IMDCT/window range with >60x headroom) and return NaN outside it; `sqrt` maps `x<0` to NaN and passes `0`/`inf` through. Accuracy <= 1 ULP vs a glibc/python oracle. Fixture: `repro/mi_matrix/stdlib_math_f64_xmod`; z9play gate: `examples/z98/z9play/tests/tier_math.sh`. See `sf/src/std_math.zig`.
**`std_noise` (M2):** Kurt Spencer's **2014 OpenSimplex v1.1** (NOT OpenSimplex2) — `opensimplexInit`/`noise2d`/`noise3d`/`noiseFbm2d`, 512 B state (`perm` + `perm_grad`) seeded via `std_rand` xoshiro Fisher–Yates; f64 throughout (no f32 shortcut — it fails the visual golden). Canonical 2014-reference constant literals (`0.366025403784439` / `-0.16666666666666666`); the temporary adjacent-literal lexer workaround was removed at the M2 T1D closeout (T1B correctly-rounded `parseF64`). Pins: crosscheck `scripts/stdlib/vectors/std_noise/grid.expected` md5 `94314ebd32053089b226387770c0cd5d` (Z98 == C89 ref), visual golden `pgm fnv1a64 4921c94f3ec08543` (`stdlib_noise_basic_xmod`). Doc: `sf/docs/std_lib/noise.md`.
**`std_num` (M4):** Dormand–Prince **7-stage embedded 5(4)** adaptive RK45 (`Rk45Config`/`Rk45State`/`rk45Step`), FSAL 7th stage reused via the caller's `dy`, scaled-RMS error norm, accept `err <= 1`, reject `0.9*err^(-1/5)`, grow `1.5x` only when `err < 0.5` (capped at `max_step`). Allocation-free, caller-owned `y`/`dy`, error set exactly `error.StepTooSmall`, fixed scratch cap `RK45_MAX_DIM = 64`. Explicit method — stiff systems are out of scope. Pins: basic fixture `stdlib_num_basic_xmod` (byte-exact stdout), crosscheck `stdlib_num_cross_xmod` + `scripts/stdlib/vectors/std_num/basic.{in,expected}` (Z98 == C89 ref). Doc: `sf/docs/std_lib/num.md`.
**`std_pathfind` (M5):** Jump Point Search (`Point`/`Grid`/`jpsFind`) plus optional static-grid JPS+ (`JpsPlus`/`jpsPlusBuild`/`jpsPlusFind`). 8-connected uniform cell cost: cardinal 10, diagonal 14, heuristic `10*max+4*min`; strict no-corner-cut (a diagonal needs both adjacent cardinals walkable), Harabor & Grastien SoCS 2012. `jpsFind` reads the live grid; `jpsPlusBuild` precomputes 8 signed `i32` distances per cell in N,NE,E,SE,S,SW,W,NW order (positive jump, negative wall, 0 blocked) at 32 bytes/cell persistent (33 bytes/cell peak with the transient build bitmap), arena only, and the map must be rebuilt if tiles change. Both functions return the full tile count; `out` is capacity, writes at most `out.len/2` forward pairs, ignores an odd trailing slot. Pins: basic/plus fixtures + crosscheck (`stdlib_pathfind_*`, Z98 == C89 A*); report-only perf: JPS+ 6.06 ms vs `jpsFind` 8.87 ms per query (22% obstacle), 0.127 ms vs 3.37 ms (open); A* still faster. Doc: `sf/docs/std_lib/pathfind.md`.

**`std_physics` (M6):** Position-Based Dynamics (`Particle`/`DistanceConstraint`/`PbdWorld`, `pbdInit`/`pbdAddParticle`/`pbdAddDistance`/`pbdPin`/`pbdStep`) for cloth, soft bodies, and ropes. `pbdStep` integrates non-pinned particles with `new = pos + (pos-prev)*(1-damping) + gravity*dt*dt`, stores `prev = old pos`, then runs `iterations` projection rounds over a seeded Fisher–Yates shuffle of the constraint order. Distances use f64 `std_math.sqrt` then an f32 cast; projection splits by inverse mass (`wa/(wa+wb)`, `wb/(wa+wb)`) and skips `len==0`/`wa+wb==0`. `stiffness` is the per-iteration fraction (1 = exact in one projection); cloth starts at 1 with 4–8 iterations, soft bodies use lower stiffness and more iterations. v1 has no collision constraints; a pin is `inv_mass = 0` (never moves). Same seed + world + dt sequence ⇒ bit-identical trajectory. Over-capacity adds, negative `inv_mass`, `a==b`, out-of-range indices, and `pbdPin` out of range panic. Pins: basic/cross fixtures, particle/distance panic fixtures, `stdlib_test/physics_usage`, and crosscheck (`stdlib_physics_*`, Z98 == C89 ref). Doc: `sf/docs/std_lib/physics.md`.

**`std_hpa` (M7):** Exact-cost **HPA\*** (`Cluster`/`AbstractNode`/`AbstractEdge`/`AbstractMap`, `hpaBuild`/`hpaFind`) over the M5 8-connected grid (cardinal 10, diagonal 14, strict no-corner-cut). Clusters are clipped `cluster_w × cluster_h` rectangles, row-major. One abstract node per **transition tile** (walkable with a legal cross-cluster 8-neighbour); node ids are cluster-major then row-major. Cross-cluster adjacencies are directed 10/14 edges both ways; every reachable same-cluster transition-node pair gets both directed edges at the exact cluster-restricted `jpsFind` cost. Adjacency ranges are sorted by `to`. `hpaFind` adds temporary `S`/`G` nodes (cluster-local reachability, plus a direct `S -> G` edge for same-cluster queries), searches with the octile heuristic and `(f<<32)|(~g)` key, then refines with cluster-local `jpsFind`, dropping duplicate boundary tiles. Build leaves only map allocations in the caller arena; query scratch is separate and resettable. Maps are static — rebuild after any tile change. Classic Botea entrance-segment compression is deferred; v1 is exact, not approximate. `out` is capacity in `u32` slots, writes at most `out.len/2` forward pairs, ignores an odd trailing slot, and returns the full tile count. Pins: basic/cross fixtures, `stdlib_test/hpa_usage`, crosscheck (`stdlib_hpa_*`, Z98 == C89 full-grid A\*), 3× deterministic. Doc: `sf/docs/std_lib/hpa.md`.

- **Compiler↔std separation:** the compiler's import graph reaches **no std module** —
  the transitive `@import` closure from `sf/src/main.zig` is zero std modules. The std lib is
  **user-side `.zig`, compiled on demand** from `<exe_dir>/lib/`; the self-emission fixed point
  is therefore **independent of the std lib** (adding or removing std modules does not move it).
- zig0 is retired; the seed model (`scripts/seed/build_from_seed.sh`) is the only rebuild path.
- **C89-AHEAD note:** `runtime/` carries the compiler's **emitted, mode-specific** support (the
  `-ffast` self-emission support), not the canonical `-fsafe` `sf/src/include` files, so a
  gcc-only rebuild of the archive C reproduces the archived binary's fixed point exactly.


### Compiler limits — `Type`-column ceilings  [added: 2026-10-08]

The type-registry `Type` record (`sf/src/type_registry.zig`) is **20 B**; its four
ceiling columns are `name_id`/`payload_idx` = **u32** and `module_id`/`alignment` =
**u16**. The only residual ceilings are the u16 pair — **65,535** modules / alignment
value — and both are **effectively unreachable** (no program reaches 65,535 modules or
such alignment values; `name_id`/`payload_idx` are back to the pre-plan u32 width).

The earlier structural-narrowing `Type` 32 B→16 B shrink had created real user-facing
ceilings that the **type-limit widening** (2026-10-08) raised: `name_id` u16 (65,535
distinct interned strings — a **global** interner id, not a type count), `payload_idx`
u16 (65,535 entries in one payload array), `module_id` u8 (256 modules) and `alignment`
u8 (255). The widening removed those and deleted the
`typeDbCeiling`/`typeNarrowU16`/`typeNarrowU8` guards.

The string interner imposes **no** ceiling: its buckets auto-migrate u16→u32 when the
u16 range is exhausted (`sf/src/string_interner.zig`), so a wide program keeps interning.
No `Type`-column user ceiling remains in practice.

### Compiler limits — expression / recursion depth  [added: 2026-10-26]

Two independent depth ceilings exist. Both are documented here; the defects file
(`examples/compiler_defects.md`) tracks only open defects.

**1. Parser — expression *nesting* cap: 12.** `sf/src/parser.zig:373-378` increments
`expr_depth` per nested expression and emits `panic: max expression recursion depth
exceeded` past 12. This bounds *nesting* (`f(g(h(x)))`, `if (c) if (c) …`), not chain
length. A chain `a0 + a1 + … + aN` is left-associative and parses at depth 1, so it is
unaffected by this cap.

**2. Semantic analyzer — expression *chain* ceiling.**
`semanticAnalyzerResolveExpr` (`sf/src/semantic_analyzer.zig`, 86 recursive call sites)
recurses per AST level at ~7.7 KB of C stack.

**Effective ceiling is a fixed 130 terms on every platform** — `SEMA_GUARD_MAX`
(`sf/src/semantic_analyzer.zig`), a depth guard added 2026-10-26. Past it the compiler
reports a clean `error[3077] expression nesting too deep for semantic analysis (limit 130)`
and emits no `.c`. The guard is a flat count, so it does **not** scale with available
stack. The table below is the *natural* stack-derived ceiling the guard is sized under;
on a large-stack platform the guard is what actually binds, not the stack.

| stack | natural ceiling (terms) | effective |
|---|---|---|
| 1 MB — Win9x MSVC default `/STACK` | ~139 | **130** (guard) |
| 2 MB — MinGW `SizeOfStackReserve` | ~270 | **130** (guard) |
| 8 MB — Linux default | ~1080 | **130** (guard) |

**The guard does not raise the ceiling** — it makes the failure honest instead of a
stack-overflow SIGSEGV. Phase 2.5 Task 2 executed both refinements: the cap was
re-measured and raised 128 -> 130 (1 MB wall ~139 terms; 131 trips with an 8-frame
margin) and the diagnostic moved to the limit-family `error[3077]`
(`ERR_3077_EXPR_NESTING_LIMIT`, outside the corpus `ICE_RE`), so a guard trip classifies
as FAIL rather than ICE. Raising it further still needs `semanticAnalyzerResolveExpr`
converted to the explicit continuation stack the lowerer uses (deferred; see the
semantic-analyzer limit note above).

**`error[3078]` is the mutable-capture reject, not a depth guard.**
`ERR_3078_MUTABLE_CAPTURE_UNSUPPORTED` fires level-0 (rc=2 / 0 `.c`) for a `|*item|`
capture whose iterable has no addressable element: a range iterable or a
non-variable array value reports `mutable for-item capture requires an addressable
element (a range or a copied array value has none)`, and a named capture over an
iterable with no resolvable element type reports `mutable for-item capture requires
an iterable with a resolvable element type`. It is outside the corpus `ICE_RE`.

**Real-world incidence is low.** Every real Z98 source in the repo was scanned — the
compiler itself, the std library, all `examples/`, all 1193 corpus dirs (the count at scan
time; the current live total is 1306). Longest operator
chains: 35 ops (a synthetic repro fixture), 10 (`std_ecc.zig` curve polynomial multiplies),
9 (`lexer.zig` keyword-match `and` chains). Distribution: 1 line ≥20 ops, **0 lines ≥40**.
Production code tops out at ~10 terms, so the tightest platform (Win9x, 1 MB) has ~3.8x
headroom over real code.

**The lowerer is no longer depth-limited.** It was converted to an explicit continuation
stack in the iterative-lowering milestone (2026-10-26), so lowering no longer consumes C
stack per expression level. `repro/mi_matrix/emission_sibling_payload_xmod` (the original
70-term repro) compiles at 1 MB stack; it did not before.

### Calling convention (Win9x) — `extern "stdcall"` / `extern "cdecl"`  [added: 2026-09-14]

- **Surface:** a calling convention may be written on an extern fn declaration and on a function-pointer type — `extern "stdcall" fn(...) T`, `extern "cdecl" fn(...) T`, `extern "c" fn(...) T`; a bare `fn(...) T` is default cdecl. Accepted names: `"c"`/`"cdecl"` → cdecl (byte-identical to no string), `"stdcall"` → stdcall. Unknown → `error[3045]`; variadic `stdcall` → `error[3012]`; assigning a cross-convention fn-pointer → `error[3000]` (all clean: rc=2, 0 `.c`).
- **`Z98_STDCALL` macro** (emitted in `zig_compat.h`; single hand-edited source `sf/src/emit_support.zig`, `sf/src/include/zig_compat.h` is its generated snapshot): `__attribute__((stdcall))` on Win32 gcc, `__stdcall` on MSVC/Watcom, **empty on non-Windows** — so linux default-cdecl emission is byte-identical.
- **`Z98_CDECL` macro** (same `zig_compat.h`, sibling of `Z98_STDCALL`, same guard order): `__attribute__((cdecl))` on Win32 gcc, `__cdecl` on MSVC/Watcom, **empty on non-Windows**. F6/D22 (2026-12-03) emits a bare/cdecl function-pointer typedef with the explicit `Z98_CDECL` token so OpenWatcom does not use its `__watcall` default; explicit `stdcall` typedefs keep `Z98_STDCALL` byte-for-byte. The eight dump pins below moved only by this token.
- **Header-aware call selection (operator ruling; SUPERSEDES the earlier forced-prototype rule):** do **NOT** emit a second convention-bearing prototype for a convention extern. The C header remains the **sole declaration source** (this is what lets `std_net` use the real `<winsock.h>`/`windows.h` prototypes without conflict). On a Windows target, a mapped Win32 `stdcall` extern call emits the direct header call (`CreateFileA(args)`) only when its exact declaring header — `windows.h`, `mmsystem.h`, or `winsock.h`, or a platform prelude that provides it under `_WIN32` (`std_os_prelude.h`/`std_time_prelude.h`/`std_page_prelude.h`/`net_prelude.h`) — is visible in the call-site module's import closure; the exhaustive map covers all 121 names. Header-less, unmapped, non-extern, and non-Windows cases keep the convention-qualified `FS_…` typedef cast in `zig_special_types.h`: `((zT_…_FS_…)CreateFileA)(...)`. `func_ref` values stay on the cast path. `typeRegistryGetOrCreateFn` marks the stdcall fn type used so the `FS_…` typedef is emitted. Standalone header-less stdcall fixtures are **emission-inspection only** — the cast names the extern symbol, whose declaration is the C header's responsibility.
- **`std_net` Win32 externs** are migrated to `extern "stdcall"` (all 15 in `sf/src/std_net.zig`); a `std`-importing dump gains the `FS_…` typedefs, header-covered winsock calls emit direct calls (`WSAStartup(...)`), and any header-less/unmapped name keeps the use-site cast (the re-export pulls `std_net` in).



### Compile + RUN a program (repro or example) with zig1  — VERIFIED RECIPE
```bash
# the gate compiler is the seed-built zig1; sf/build/out_release/zig1 is retired (cannot build)
bash scripts/seed/build_from_seed.sh release/seed/zig1-seed.tgz /tmp/z9_seed
/tmp/z9_seed/zig1_5_clean --dump-c89 <FILE.zig> > /tmp/x.c 2>/tmp/x.err ; echo "dump rc=$?"
gcc -m32 -std=c89 -Wno-long-long -Wno-pointer-sign -I sf/src/include \
    /tmp/x.c sf/src/include/zig_runtime.c sf/src/include/zig_pal.c -o /tmp/x ; echo "gcc rc=$?"
/tmp/x ; echo "run rc=$?"
```
- You **must** link `sf/src/include/zig_runtime.c` AND `sf/src/include/zig_pal.c`, and pass
  `-I sf/src/include`. Missing any of these is the #1 cause of wasted turns.
- **Default safety mode is `-fsafe`.** A user program's emitted C includes the six check guards, so it
  differs from the `-ffast` compiler self-emission. Pass `-ffast` to `zig1` to reproduce pre-C89-AHEAD
  emitted C. No new link flags are needed — `pal_trap()` lives in the already-linked `zig_pal.c`.
- For **mud_server** add `sf/src/include/net_runtime.c` ONLY when building the pre-F6
  `examples/zig0/mud_server` bootstrap example — the migrated `examples/z98/mud_server`
  (std_net) links WITHOUT it (F6).
- For a **no-`main` repro** (compile-only, no link/run) use `gcc -m32 -std=c89 -c ... -o /dev/null`.
- **[updated: 2026-08-14] examples/repros now use bare `@import("std")`**, resolved
  via the search path: (1) importer's dir, (2) `-I`/`--lib-dir` dirs in CLI order, (3) the default
  install path `<exe_dir>/lib`, (4) CWD. To run a migrated example/repro you must first install the
  canonical std lib next to the compiler under test:
  `mkdir -p <exe_dir>/lib && cp sf/src/std.zig sf/src/std_io.zig sf/src/std_fmt.zig sf/src/std_arena.zig sf/src/std_net.zig sf/src/std_str.zig sf/src/std_mem.zig sf/src/std_math.zig sf/src/std_debug.zig sf/src/std_async.zig sf/src/std_bits.zig sf/src/std_os.zig sf/src/std_os_pal.zig sf/src/std_time.zig sf/src/std_time_pal.zig sf/src/std_page.zig sf/src/std_page_pal.zig sf/src/std_gpa.zig sf/src/std_pool.zig sf/src/std_buf.zig sf/src/std_file.zig sf/src/std_file_pal.zig sf/src/std_stdin.zig sf/src/std_stdin_pal.zig sf/src/std_stream.zig sf/src/std_crypto.zig sf/src/std_cipher.zig sf/src/std_ecc.zig sf/src/std_parse.zig sf/src/std_bencode.zig sf/src/std_map.zig sf/src/std_sort.zig sf/src/std_heap.zig sf/src/std_rle.zig sf/src/std_base64.zig sf/src/std_hex.zig sf/src/std_utf8.zig sf/src/std_http.zig sf/src/std_rand.zig sf/src/std_noise.zig sf/src/std_lz4.zig sf/src/std_zstd.zig sf/src/std_deflate.zig sf/src/std_num.zig sf/src/std_pathfind.zig sf/src/std_physics.zig sf/src/std_hpa.zig sf/src/std_asn1.zig sf/src/std_x509.zig sf/src/std_tls.zig sf/src/std_tls_io.zig sf/src/std_hpack.zig sf/src/std_http2.zig sf/src/std_http2_io.zig sf/src/std_wireguard.zig sf/src/std_tcpip.zig sf/src/std_gfx.zig sf/src/std_gfx_pal.zig sf/src/std_fold.zig sf/src/std_fft.zig <exe_dir>/lib/`
  (for `/tmp/fx_subfolder/zig1` that is `/tmp/fx_subfolder/lib/`). The canonical set
  includes `std_fmt.zig` (the print-formatting layer, auto-imported by the compiler
  whenever a `print` is lowered); a compiler whose `lib/` predates it can resolve a
  `print`-using program only when the std_fmt file is import-adjacent.
- A compiler ICE shows as `dump rc=134` (SIGABRT) with a `PANIC:` line — note the panic text may land
  on **stdout** (`/tmp/x.c`), not stderr.

**`--check` (sema-only; no emission).** `zig1 --check <FILE.zig>` runs import resolution →
semantic analysis → static analyzers → const-init and stops. It prints the banner and all
diagnostics, exits 0 when clean and 2 on errors; with `-W`/`--warn-error` a warning-only run
also exits 2. It truly ignores `-o`/`--output-dir`/`-d` (no output-path validation, no spill
redirect): no `.c`/`.h`/build scripts/`.zig1_lir.tmp` are written, while the earlier
`.zig1_*.tmp` scratch spills are left in the CWD. Use it for syntax/type checks without an
output directory.

### Windows (`-osw`) build — Win9x target; every `std` import emits `std_net`, so link `-lwsock32`  [updated: 2026-09-30]

On seed v89 the `std` re-export pulls `std_net` in, so **every** `@import("std")` program — even a stdio-only one such as `docs/sf/manuals/src/vol3/hello.z98` — emits **`std_net_*.c/.h`** and its mingw link **needs `-lwsock32`** (without it: `undefined reference to '_imp__recv@16'` / `'_imp__WSAStartup@8'`). This is consistent with the `std_net` use-site-cast note above; the earlier "EMITEMIT prunes `std_net` from a never-net `std` import" claim does not hold for the seed-v89 re-export.
- `net_prelude.h` is now **emitted into the output dir by the compiler** (self-contained emission, alongside `zig_compat.h`/`zig_runtime.h`/`zig_runtime.c`/`zig_pal.c`/`c_exit.c`); it resolves via `-I .` in the dump dir. It is no longer pulled from `sf/src/include`. (The pre-EMITEMIT header-location note is superseded: `net_prelude.h` is now emitted, while link-time `-lwsock32` is still needed by every `std` importer on seed v89.)
- **PROBE (re-measured 2026-09-30, seed v89):** never-net `repro/mi_matrix/std_import_bare_xmod` `-osw` **does** emit `std_net_*.c/.h`; mingw link **without** `-lwsock32` FAILS (`undefined reference to '_imp__recv@16'`), **with** rc=0. `docs/sf/manuals/src/vol3/hello.z98` (only `std.io.print`) behaves identically. Net `repro/mi_matrix/net_bind_startup_xmod` likewise emits `std_net` and needs `-lwsock32`.
- The emitted companion `build_target.sh` sets `LIBS="-lwsock32"` in its mingw branch for every `std`-importing program (the `.bat`/owc scripts likewise on `-osw`); prefer it:
```bash
cd /workspace/znineeight
# 1) emit the self-contained dir (default emission; no --dump-c89 needed)
timeout 120 <zig1> -osw -o <dump> <entry.zig>
# 2) build for windows (mingw gcc); the script links -lwsock32 (every std import emits std_net)
cd <dump> && timeout 120 sh build_target.sh mingw
```
- Harness wrapper: `scripts/win32_cross/cross_build_run.sh <zig1> <entry> <workdir> <exe> [-lwsock32]` — `cross_build_run.sh` links `-lwsock32` unconditionally (Amendment A0), so no extra flag is needed.

### GUI (`std_gfx`) no-CRT build + Xvfb/Wine smoke — `gfx_demo` / `z9edit` [added: 2026-10-27]

`std_gfx` is a std module pair (`sf/src/std_gfx.zig` + `std_gfx_pal.zig`) with a
Win9x window + windowed DirectDraw7 backend. GUI programs are built with the
no-CRT harness and three additive hooks:

```bash
cd /workspace/znineeight
DUMP_TARGET="-osw" \
EXTRA_LIBS="-luser32 -lgdi32" \
  bash scripts/win32_cross/cross_nocrt.sh <zig1> \
    examples/z98/z9edit/main.zig /tmp/z9edit/work /tmp/z9edit/z9edit.exe

bash scripts/win32_cross/check_win9x_imports.sh /tmp/z9edit/z9edit.exe 9x
# PASS: GDI32/USER32/KERNEL32, no DDRAW, no MSVCRT
```

- `DUMP_TARGET="-osw"` is required when the program imports `std_time`/`std_os`
  (z9edit does, for the 2 s ident-idle timer); without it the emitted C takes
  the POSIX branches and the mingw link fails on `gettimeofday`/`fork`. The
  env var is empty by default, so every pre-existing caller is unchanged.
- No extra C file is needed: DDraw is loaded dynamically from `ddraw.dll` and
  the window is polled (`GetClientRect`/`IsWindow`) instead of using a stdcall
  WndProc shim. `EXTRA_LIBS` adds GDI/User32 only (no `ddraw`).
- `EXTRA_CFLAGS` (default empty) is appended to every emitted/runtime C compile;
  pass `EXTRA_CFLAGS="-O2"` for an optimized shipping build (the default keeps
  existing callers byte-identical).
- **OWC no-CRT is not a GUI build:** the emitted `build_owc_nocrt.bat` uses
  `option nodefaultlibs` and links only `kernel32,clib3r,winmm`, so `user32`
  and `gdi32` stay unresolved. For GUI programs use `build_owc_crt.bat`
  (verified static-CRT Win9x path), `build_target_crt.bat` (MSVC 6), or
  `build_mingw_crt.bat` (MinGW, needs `msvcrt.dll`); the no-CRT alternates
  remain valid for non-GUI console programs.
- The gate is `examples/z98/z9edit/tests/tier_edit_gui.sh` (build + import
  gate + compile RSS + Xvfb/Wine `--smoke` 2× save-byte golden + all three
  theme screenshots/save bytes + F2 cycle + bad-config fallback). `gfx_demo` has
  the layer-only `examples/z98/gfx_demo/tests/tier_gfx.sh` (also runs
  `--theme-test` for the memory-safe theme API).
- **Themes (P4-M4):** `std_gfx.Theme = { white, solarized, dark }`, default
  **white**; `gfxSetTheme` rebuilds the PAL brushes + glyph atlas (old theme
  kept on failure). z9edit reads `z9edit.ini` then `z9edit.cfg` (exe dir first,
  then CWD) for `theme=white|solarized|dark`, case-insensitive; unknown/missing/
  malformed -> white. `F2` cycles white -> solarized -> dark -> white for the
  session only (it never rewrites the config). A memory Gfx accepts
  `gfxSetTheme` and leaves the grid unchanged.
- **GDI fallback (Phase 2.5):** startup-only backend choice in `std_gfx_pal`.
  GDI is used when any DirectDraw open step fails, when
  `GetDeviceCaps(GetDC(NULL), BITSPIXEL) < 8` (16-color machines), or when
  `Z98_GFX_SOFTWARE=1`. The GDI path reuses the glyph atlas into a compatible
  client-sized back bitmap and presents with one window-DC `BitBlt` per frame;
  memory mode ignores the env var and never opens a backend. `gfxOpen` logs
  exactly one `gfx: backend=ddraw|gdi` line. Both GUI tiers run the same
  windowed/pixel sections in normal and forced-GDI modes. The automatic
  fallback and real 16-color fidelity are operator-hardware checks.
- **Visible startup errors:** `gfxShowError(title, msg)` uses `MessageBoxA` in
  a GUI build (live window or before the window opens) and stderr + the
  existing exit code in console/memory mode; `--smoke`/memory paths never call
  it, and the tiers never trigger the message box (timeout-guarded runs).

**Xvfb + Wine smoke recipe** (evidence, never a pixel gate):

```bash
Xvfb :77 -screen 0 1024x768x24 -nolisten tcp &
export DISPLAY=:77 WINEPREFIX=/tmp/z9edit/wineprefix WINEARCH=win32 WINEDEBUG=-all
wineboot -i
cd /tmp/z9edit && wine ./z9edit.exe --smoke in.z98 out.tmp &   # prints flushed READY
# wait for READY, then:
import -window root shot.png
wineserver -k; kill %1
cmp out.tmp edit_smoke.expected
```

The app paints a few frames before the scripted sequence so windowed DDraw has
presented (an immediate capture during the first idle can be black). Pixel
output is Wine/font-specific; the save-byte golden and exit 0 are the gates.
Real hardware is the operator's Win98 session.

**Measured on this test box (P4-M3, 2026-10-27):**

| Metric | Value | Notes |
|:--|--:|:--|
| `z9edit/main.zig` compile max RSS (`-osw --dump-c89`) | **7,012–7,304 KiB** | compile-only 16 MB gate |
| `z9edit` runtime RSS under Wine | **≈35.4 MiB** | evidence only, not gated (Wine overhead) |
| Open 100 KB (native core `bufLoad` + `identScan`) | **≈40 ms** | 3,414 lines |
| `--smoke` save bytes | md5 `974243c97df614039f01da3b86c67b3c` | 2× byte-identical |
| Xvfb screenshot | 1024×768, mean 0.0280 / 222 colors | evidence only |

**The 16 MB gate is compile-only.** Runtime RSS is not gated; the Wine number
is evidence, and real Win98 keystroke→screen/runtime RSS are **not measured**
here (operator hardware).


### Spill level switch (`-s<N>`) — RAM/I-O tradeoff  [updated: 2026-10-29]

`-s<N>` picks how many of the six spills live in RAM instead of the `.zig1_*.tmp` disk files.
Default `-s0` = all on disk. Deactivation order (oldest-spill-first): **S-AST → S-LIR → S-HASH →
S-RES → S-SIDE → S-EXTRA** — `-s1` moves AST to RAM, `-s2` also LIR, ... `-s6` = all RAM (no spill
files). S-EXTRA is the AST index-side `extra_children`/`extra_ranges` write-through pool pair
(`.zig1_extra_ec.tmp` / `.zig1_extra_er.tmp`). Higher `-s` = more RAM, less disk I/O; emission is
**byte-identical in every mode** (same data, different storage). **Current v156 `-s0` (Task
24b):** pool=20358K (19.9 MB, all disk). **Historical v137 spill ladder
(unchanged from v135/v136 — same fixed point `cf68f192…`; the numbers were measured on the v135
seed on 2026-11-05, not re-measured for v136 or v137):** `-s0` pool=18677K (18.2 MB, all disk);
`-s1` pool=50421K (49.2 MB); `-s2`/`-s3` pool=119477K (116.7 MB); `-s4` pool=123573K
(120.7 MB); `-s5` pool=126645K (123.7 MB); `-s6` pool=131765K (128.7 MB, all RAM). `-s0`
and `-s1` fit the 64 MB `-mm` default; `-s2`–`-s5` must be paired with `-mm128`, and
**`-s6` now needs `-mm160`** (its pool exceeds 128 MB; `-mm128` ICEs with rc=3). Historical v123
ladder (fixed point `2fc64ffe…`, measured 2026-10-27): `-s0` pool=18416K; `-s1` 51407K;
`-s2`/`-s3` 120400K; `-s4` 124496K; `-s5` 127568K; `-s6` 130640K. Historical (superseded): seed v89 ≈
20.6/57.4/…/130.6 MB pool; `553a39b4…` ≈ 13.8/33.1/70.0/73.0/74.0/77.0 MB;
M1 `21c957…` `-s0` pool=18871K. Range 0..6; bare
`-s` / non-digit / out-of-range (`-s7`) error rc=1. Per-level smoke: `.zig1_ast.tmp` absent at
`-s1`, `.zig1_lir.tmp` absent at `-s2`, ..., `.zig1_extra_ec.tmp`/`.zig1_extra_er.tmp` absent at
`-s6` — the spill-file ladder is the mode marker.

### Corpus gate (`repro/mi_matrix/*/main.zig` + the top-level `repro/` sweep) — classify by gcc EXIT CODE  [updated: 2026-09-02]
For each `repro/mi_matrix/*/main.zig`: run `zig1 --dump-c89 --output-dir DIR`, then compile
every emitted per-module `.c` file:
```bash
for f in DIR/*.c; do gcc -m32 -std=c89 -Wno-long-long -Wno-pointer-sign -I sf/src/include -c "$f" -o /dev/null || exit 1; done
```
- **Classify by gcc EXIT CODE, never by empty-stderr** (warnings are nonzero-length but rc=0; a
  stderr-emptiness classifier gives false counts like 68/63).
- `dump` rc≥128 = CRASH; stderr matching `error\[(48|9001|3043)\]|AddressSanitizer` = ICE; gcc rc==0 = OK; else FAIL.
  (`error[3048]` file diagnostics and a clean undefined-module-member `error[3042]` reject with 0 `.c` are
  deliberately NOT in the ICE regex — they are frontend rejections, not internal compiler errors, so they
  classify as ordinary FAIL. Genuine ICE markers `error[48]`/`error[9001]`/`error[3043]`/`AddressSanitizer`
  stay ICE. The canonical classifier is `scripts/corpus/classify`.)

- **A repro that fails the frontend (dump emits 0 `.c` files with a `error[NNNN]` diagnostic) is a
  FAILURE — a real compiler gap — NOT "OK".** Do NOT count an empty output dir as OK. The per-file
  gcc loop above is only the emission check; a frontend error must be checked separately:
  ```bash
  if [ -z "$(ls DIR/*.c 2>/dev/null)" ]; then result=FAIL; fi   # 0 .c emitted = frontend gap
  ```
- **Green-guards are a distinct bucket**: a valid program CORRECTLY rejected by the frontend with the
  documented `error[3000]` diagnostic and 0 `.c` emitted is a green-guard (correct rejection matching
  the zig0 oracle), counted SEPARATELY from FAIL; a green-guard moving to OK/FAIL is a regression.
  (See EXPECTED_FAIL.md "Green-guards" section.)


**Analyzer detection paths activated (2026-08-03):** null, lifetime, and doublefree
detection now route through `visitStatement` for full control-flow-aware analysis.
Single wrapper function `detectorVisit` (`sf/src/analyzer.zig:759`); per-pass
statement handler stored in `AnalyzerContext.on_stmt_cb` (`sf/src/analyzer.zig:383`).

### Byte-identical gate (mud / gol / lisp / json) — z98-only, self-consistency check

Gate entries (`examples/z98/` paths, NOT `examples/zig0/`). The gate compiler is the
**seed-built `zig1`** — the release path is retired (`sf/build/out_release/zig1` does not exist
and cannot build current `sf/src`; zig0 aborts), so build the seed first:
```bash
bash scripts/seed/build_from_seed.sh release/seed/zig1-seed.tgz /tmp/z9_seed
# <mode> = -fsafe (default) or -ffast; <ENTRY> = the examples/z98 gate program
/tmp/z9_seed/zig1_5_clean <mode> --dump-c89 <ENTRY> > /tmp/new.c
diff /tmp/ref.c /tmp/new.c   # compare against reference (ref.c captured at prior gate baseline)
/tmp/z9_seed/zig1_5_clean <mode> --dump-c89 <ENTRY> | md5sum   # compare to the 8-pin table below
```
This is the command that reproduces the 8-pin table below (the retired
`sf/build/out_release/zig1` path is NOT used by any current gate).

**Gate-program runtime outputs** (stable byte-identity reference; runtime behavior is the gate — dump byte-identity alone is not sufficient):
- `game_of_life` (100 generations) stdout: `fcbf7e7cead5082f0a8caadd5a8f0ff9`
- `lisp_interpreter_curr` `(+ 1 2)` stdout: `b3d9f8974da24ddbf9d389f3d7d97322`; canonical 12-line feed stdout: `96654b3910a54d8bb7ec3ddfc0f26c6a`
- `json_parser` stdout: `8bda3d5a1ec07d14a301bc343df32bf8`
- `mud_server` server stdout: `66c8f0abb926cca7baf9a0d1692ab318` / client bytes: `93147d0f0bbd983a9d844fea8b7a6fa7` (canonical session via `demo/session.sh`, rc 0)
- `scripts/closeout/verify_upgraded.sh` runs the whole battery and prints `CLOSEOUT OK` (A1-A5, B1-B7) on success.

**8-pin table (current; seed v183 (P5M5 post-audit stdlib batch) re-baseline, operator-authorized in A7).** The v181 rotation
re-measured these pins against the v181 seed-built compiler after the F1 C89
fixes; only the `mud_server` and `game_of_life` `-ffast` pins moved (all
`-fsafe` pins and the `lisp_interpreter_curr`/`json_parser` fast pins were
unchanged from the v179 P2/TLS re-baseline). The committed seed v182/v183
`lib/` (S1-S9 stdlib modules) deterministically moves all eight pins with no
compiler fixed-point movement; A7 re-baselined only the table/gate pins to the
observed seed v183 values under operator ruling (no gate rerun per ruling;
post-v183 corpus/frozen/compiler-gate evidence from the A7 run reused).
Historical note: the v161 rotation moved all eight pins by the `Z98_CDECL` token added to
default-cdecl definitions and forward declarations plus the two frozen postfix
stdlib injection spellings; F6/D22 first moved them at v154. Measured with the
seed-built compiler from the repo root with relative entry paths:
`<seed-built zig1_5_clean> <mode> --dump-c89 <ENTRY> | md5sum`. Pin values are
**compiler-build dependent**; compare only same-build runs. A pre-v178
measurement mismatch (pristine v177 emitted mud `796cf4…`, gol `84315f…`, lisp
`9d0d44…`, CWD-invariant) is recorded in the Part B P0 STOP report; it caused no
gate failure, and the v179 std-only rotation re-baselined the table at that rotation.

| Entry Path | `-fsafe` md5 (authoritative) | `-ffast` md5 |
|---|---|---|
| `examples/z98/mud_server/main.zig` | `85d9542cf7daf656853a6d85d50664eb` | `8649a5fa50469754800b5d2c9ad79510` |
| `examples/z98/game_of_life/main.zig` | `d351110487dbdca265b11565c7090779` | `c0d1feb7cec17f1b8a5cae00cf749a84` |
| `examples/z98/lisp_interpreter_curr/main.zig` | `6c912f0dcc72b23890ef19b84555de6a` | `faeef939048fb31d89fffddb5af07a3a` |
| `examples/z98/json_parser/main.zig` | `bde6b4cb37eeeba102df9337948f5485` | `f063fb31bea8c9019b8e3696f69aa61e` |

- Self-consistency gate: compare current zig1 `--dump-c89` against a pre-captured reference .c file. If the reference .c is outdated (intentional baseline change), re-capture via `cp /tmp/new.c /tmp/ref.c`. Never compare against parent-zig1 output directly — parent builds may fail silently.
- Do **NOT** compare `zig1 --dump-c89` output against `zig0`'s C output. `zig0` emits a legacy bootstrap format that is byte-level incompatible with zig1.

### TCO gate recipes (examples/z98/tco_*) — [updated: 2026-08-03]

Self-recursion TCO: emitted C must contain a `z_bb_0:` label in the recursive fn + rebind assigns +
`goto z_bb_0;` back-edge (NO retained self `call`). Deep recursion (100k) must run with O(1) stack.

```bash
ZIG=${ZIG:-<out_dir>/zig1_5_clean}
for ex in tco_factorial tco_return_try tco_defer; do
  OUT=/tmp/tco_$ex
  rm -rf "$OUT" && mkdir -p "$OUT"
  "$ZIG" -fsafe -o "$OUT" examples/z98/$ex/main.zig || exit 1
  (cd "$OUT" && sh build_target.sh linux prog) || exit 1
  grep -R -n "goto z_bb_0;" "$OUT"/*.c || exit 1
  "$OUT/prog" || exit 1
done
```

Expected: each program prints its documented result and exits 0; the recursive
function has a `z_bb_0:` back-edge and no retained self-call. `tco_defer` fires
its defer exactly once at terminal return.



Gate: dump rc=0, gcc rc=0, run rc=0, `goto z_bb_0;` present, no self-call retained in the emitted
recursive fn. A compiler ICE shows as `dump rc=134` with a `PANIC:` line (may land on stdout).
`gcc -Wunused-label` warnings for `z_bb_0:` are expected and harmless.

**Consumer-guard note:** `hasOtherConsumers` (`lower.zig:4265`) scans all blocks before
`zeroCallCFG` to ensure no secondary consumers of the call result exist. Defensive — not
triggerable by current Z98 patterns. [updated: 2026-08-03]

### z_bb_0: labels in every function — [updated: 2026-08-03]

Since the TCO feature (F-S2/F-S3), **every** emitted function body contains a `z_bb_0:` label
(AMENDMENT 8). It is the entry-block label emitted by the `.loop_header` LirInst arm
(`c89_emit.zig:2775`), and it is the target of self-TCO `goto z_bb_0;` back-edges. It is EXPECTED:
- For self-recursive fns it is the live TCO jump target.
- For all other fns it is an unused label → `gcc -Wunused-label` warning (tolerated; the md5-gate
  baselines already include the label).

Do NOT treat `z_bb_0:` or the unused-label warning as a regression.

### Multi-Module Build — self-contained output dir  [updated: 2026-09-10]

`zig1 -o DIR <entry>` emits a **complete self-contained C89 tree** (needed-only module `.c`/`.h`
plus runtime/platform headers and runtime sources) and a companion `build_target.sh`. Build it:

```bash
zig1 -o DIR <entry>            # default emission (no --dump-c89 needed)
cd DIR
gcc -m32 -std=c89 -O0 -Wall -Wno-long-long -Wno-pointer-sign \
    -Wno-implicit-function-declaration -I . -c *.c
gcc -m32 -O0 *.o -o prog
# or simply:
sh DIR/build_target.sh         # (./DIR/build_target.sh after the first run)
```
- `-I .` is enough — the emitted dir carries its own runtime/platform headers (`zig_compat.h`,
  `zig_runtime.h`, and `net_prelude.h` iff `std_net` is emitted). No repo
  `-I sf/src/include` and no hand-listed `zig_runtime.c`/`zig_pal.c`/`c_exit.c` trio are needed;
  the emitted support sources are already in `DIR/*.c`.
- Run `gcc -c` INSIDE DIR — `gcc -c DIR/*.c` from outside writes the `.o` files to the caller's
  CWD, so the `*.o` link glob fails (`cannot find DIR/*.o`).
- The emitted `build_target.sh` uses an intentional **modules-then-runtime link order** (the
  compiler-enumerated module `.o` list first, runtime `.o` last). This deliberately differs from
  the seed recipe's plain alphabetical `*.o` glob and is not a bug.
- `--dump-c89` remains a debug alias: single-file to stdout without `-o`, or per-module `.c`/`.h`
  with `-o`.

### Editing source
Use `edit` (exact strings) or `fastedit` (line ranges, see AGENTS.md §X.7 — re-read the region
immediately before each edit; edit bottom-to-top). No `sed`/python/bulk transforms.

**HARD RULE — destructive git is PROHIBITED (every agent + controller).** Never run `git reset --hard`, `git reset --keep`, `git checkout -- <file>`, `git restore`, `git clean`, `git stash drop/clear`, force-push, or any other history-rewriting / work-discarding command. A 2026-10-08 `git reset --hard` silently destroyed uncommitted edits to two tracked ledger files. If you need to move off the current commit, **STOP and report to the controller — do not reset/clean.** Undo a mistaken commit with a NEW commit (or `git revert`), never by discarding state. `git commit --amend` on your OWN just-created commit is the only rewrite permitted, and only when nothing else is uncommitted. When in doubt: **stop and report, do not act.**

---


### Canonical Examples vs Legacy Oracle Examples

- **Canonical examples** live under `examples/z98/` and use current Z98 syntax
  (`@cInclude` + `extern fn`).
- `examples/zig0/` is legacy oracle material only; do not use it as the current
  build/example reference.
- **App entries (matrix 30/30):** `examples/z98/z9git` (local/`file://` +
  smart HTTP(S) clone/log/checkout, shallow/partial/resume; gate
  `tests/tier_git.sh`) and `examples/z98/z9zstddecomp` (`std_zstd` frame/dict
  CLI; gate `tests/tier_zstddecomp.sh`). `examples/z98/z98time` is the native
  P5-M1 clock-rescue tool (`--ensure`, `--status`, `--query`, `--set-manual`;
  gate `tests/tier_time.sh`), and `examples/z98/qrtool` is the Windows-only
  (`std_gfx`) QR/BMP exporter (non-matrix; native core gate
  `tests/tier_qr.sh`). `examples/z98/z9gb` is the Phase 4 P5
  SM83-dynarec emulator (`--headless`, `--windowed`, `--cgb`, `--dynarec`,
  `--no-dynarec`, `--dynarec-stats`, `--frames`, `--fb-out`, `--rom`, `--serial`,
  `--turbo`, `--audio`, `--scale`, `--mooneye`, `--save`, `--rtc-fixed`;
  DMG/CGB CPU/PPU/timer/serial/APU, CGB palettes, VRAM/WRAM banking,
  double-speed, HDMA, MBC1/MBC3(+RTC)/MBC5/MBC7, JOYP input, battery saves;
  MBC7 includes the 93LC56 EEPROM and accelerometer window (tilt latches neutral
  `0x8000`; no tilt input); MBC5 rumble is decoded/masked with no motor feedback;
  MBC7 rumble is not implemented; DirectDraw presentation, DirectInput8 keyboard/gamepad with keyboard fallback,
  QPC pacing, DirectSound with WinMM `waveOut` fallback; Win32/x86 dynarec from a
  separate 1 MiB executable cache with interpreter fallback; gates
  `tests/tier_dmg.sh --all`, `tier_cgb`, `tier_dynarec`, `tier_smoke`,
  `tier_audio --gate`, `tier_win32 --smoke`, `tier_perf`). CGB is opt-in via
  `--cgb`; a CGB-only cartridge without it prints `z9gb: CgbRequired` and exits
  2. Runs are unlimited by default (windowed stops on quit/`Esc`; headless needs
  a finite `--frames N`; `--frames 0` is unlimited and `--fb-out` requires a finite,
  completed run). On *nix `--dynarec` prints `dynarec=disabled reason=unsupported-host` and
  runs the interpreter. Example READMEs carry the exact CLI, flags and exit
  codes.

### Compile + run an example with the seed-built compiler

```bash
ZIG=${ZIG:-<out_dir>/zig1_5_clean}
OUT=/tmp/z1ex
rm -rf "$OUT" && mkdir -p "$OUT"
"$ZIG" -fsafe -o "$OUT" examples/z98/json_parser/main.zig
(cd "$OUT" && sh build_target.sh linux prog)
```

For diagnostics:
```bash
"$ZIG" --markers --dump-c89 --output-dir /tmp/z1ex \
  examples/z98/mud_server/main.zig 2> /tmp/z1ex/markers.txt
```

`--dump-c89` requires a pre-created `--output-dir`. The emitted directory
contains its own build scripts and runtime support; prefer
`build_target.sh linux` over hand-assembling a gcc link line.

### Build mud_server

Use the same `-fsafe -o <out>` + `build_target.sh linux` recipe on
`examples/z98/mud_server/main.zig`. There is no current zig0 build cycle.

### Build z9gb (P5 SM83 dynarec)

```bash
ZIG=${ZIG:-<out_dir>/zig1_5_clean}
OUT=/tmp/z9gb_p5
rm -rf "$OUT" && mkdir -p "$OUT"
"$ZIG" -ffast -o "$OUT" examples/z98/z9gb/main.zig
sh "$OUT/build_target.sh" linux "$OUT/z9gb"
"$OUT/z9gb" --headless --frames 1 --fb-out /tmp/z9gb_p5.fb
"$OUT/z9gb" --headless --cgb --frames 1 --fb-out /tmp/z9gb_p5_cgb.fb
"$OUT/z9gb" --headless --dynarec --frames 1 --fb-out /tmp/z9gb_p5_dyn.fb
# *nix prints dynarec=disabled reason=unsupported-host; the dynarec is Win32/x86 only.
```

P5 emulates a DMG/CGB CPU, MMU/timer/serial, APU, and scanline PPU with
MBC1/MBC3(+RTC)/MBC5/MBC7 cartridges, JOYP input, and battery `.sav`/`.rtc`
saves. The 2026-11-12 compatibility pass adds VBlank/joypad IRQs, dynarec
overflow rejection (interpreter fallback), `tinstr`/`minstr`/`rejected`/`coverage`
counters, MBC7 (93LC56 EEPROM + accelerometer window; neutral `0x8000` tilt
only, no tilt input or CLI), and MBC5 rumble bank masking (motor bit decoded,
no feedback). MBC7 `.sav` is the raw 256-byte erased-`0xFF` EEPROM view.
CGB is opt-in with `--cgb`: color BG/OBJ palettes (`BCPS/BCPD`, `OCPS/OCPD`),
tile attributes, two VRAM banks, eight WRAM banks, double-speed via `KEY1`, and
general-purpose/HBlank HDMA. A CGB-only cartridge without `--cgb` prints
`z9gb: CgbRequired` and exits 2; a CGB-compatible cartridge boots in DMG mode
without the flag. The host headless backend is the default and the authoritative
performance platform; the Win32 backend adds DirectDraw pixel presentation,
DirectInput8 keyboard/gamepad with a `GetAsyncKeyState` keyboard fallback, QPC
pacing, and DirectSound with a WinMM `waveOut` fallback. The startup line reports
`input=dinput8|fallback` and `audio=dsound|waveout`. Windowed display requires
the DirectX 6/8 runtimes (`IDirectDraw7` needs DX6+; `dinput8.dll` for gamepad
needs DX8); without `dinput8.dll` input falls back to keyboard-only. The
Win32/x86 `--dynarec` executes basic blocks from a separate 1 MiB
`VirtualAlloc` `PAGE_EXECUTE_READWRITE` mapping, not BSS or stack; it falls back
to the interpreter for non-ROM PCs, interrupts/DMA, cache-allocation failure,
overflowing translations, and all *nix hosts. Measured accounting:
`code_cache_bytes=1048576`, `stack_limit=1048576`, `static_bytes=9801224`,
dynarec state 262,196 bytes. The authoritative performance gate is host headless
`2048.gb` (`--headless --frames 600 --audio`) at >=59.0 fps; `--no-dynarec`
measured 833.333 fps (unpaced interpreter throughput; host `--dynarec` is
unavailable on *nix, so host runs cannot judge dynarec). CGB peak RSS measured
10,288 KiB. The primary dynarec throughput metric is Wine headless turbo
`T-cycles/sec = 42,134,400 / wall` (600 frames × 70,224), using medians of three
alternating runs after a warmup. The verdict is workload-dependent:
`2048.gb` at 1.2% coverage is interpreter-dominated and effectively neutral
(8,102,769 T-cycles/sec with `--dynarec` versus 8,087,217 without, within
run-to-run noise;
`dynarec=on blocks=192 executed=45382 fallback=10187028 tinstr=129109
minstr=10187028 rejected=11322 coverage=12‰`); Pokemon Crystal at 31.7%
coverage measured 7,773,875 versus 9,321,770 (16.6% slower); Pokemon Pinball at
97.3% coverage measured 13,591,742 versus 10,721,221 (26.8% faster). The
original P5 "no measurable gain" verdict came from the 2048-only,
≤6%-coverage workload, not a universal result. No fixed speedup threshold
applies. Wine windowed `2048.gb` fps (47.661 with `--no-dynarec`, 47.134 with
`--dynarec`) is display-bound evidence only, never Win98.
`--frames` is unlimited by default (`--frames 0` is explicitly unlimited);
headless needs a finite count to exit, and `--fb-out` is written only by a
finite, completed run. The framebuffer dump is 92,160 bytes (160×144
little-endian RGB32). Shipping Win32 builds pass `EXTRA_CFLAGS=-O2` (default
empty) plus `EXTRA_LIBS="-luser32 -lgdi32 -lwinmm"` through
`scripts/win32_cross/cross_nocrt.sh`.

```bash
# Inline tiers (fast + safe) and external hard gates; both must PASS:
bash examples/z98/z9gb/tests/tier_dmg.sh "$ZIG" --all
bash examples/z98/z9gb/tests/tier_dmg.sh "$ZIG" --gates
# P4 CGB unit/CLI and the three CGB hard gates; all must be present/passing:
bash examples/z98/z9gb/tests/tier_cgb.sh "$ZIG"
bash examples/z98/z9gb/tests/run_cgb_acid2.sh "$ZIG"
bash examples/z98/z9gb/tests/run_cgb_sound.sh "$ZIG"
bash examples/z98/z9gb/tests/run_cgb_interrupt_time.sh "$ZIG"
# Playable/native/audio/dynarec/performance/smoke tiers (PASS/SKIP truthfully):
bash examples/z98/z9gb/tests/tier_audio.sh --gate "$ZIG"
bash examples/z98/z9gb/tests/tier_dynarec.sh "$ZIG"
bash examples/z98/z9gb/tests/tier_win32.sh --smoke "$ZIG"
bash examples/z98/z9gb/tests/tier_perf.sh "$ZIG"
bash examples/z98/z9gb/tests/tier_perf.sh "$ZIG" --cgb
# P5 primary throughput (Wine headless turbo only; reuses the -O2 exe if built):
bash examples/z98/z9gb/tests/tier_perf.sh "$ZIG" --throughput-only
# P5 compat workload matrix (2048 + user ROMs; missing user ROMs are SKIP):
bash examples/z98/z9gb/tests/tier_perf.sh "$ZIG" --compat \
  --user-roms /path/to/user/roms
bash examples/z98/z9gb/tests/tier_smoke.sh "$ZIG"
# Memory + three-run framebuffer determinism (CGB pass-through):
bash examples/z98/z9gb/tests/measure_rss.sh "$ZIG" /tmp/z9gb_p5_rss --cgb
```

External ROMs are not committed. Gate runners read `Z9GB_ROM_DIR`, else
`/tmp/z9gb_roms`, else `examples/z98/z9gb/testdata/roms`; populate the tree from
the pinned sources in `examples/z98/z9gb/testdata/roms/README.md` and verify
with `sha256sum -c .../testdata/roms/manifest.sha256`. DMG hard gates remain
Blargg `dmg_sound` (pinned SHA-256) plus `cpu_instrs`/`instr_timing`/`mem_timing`,
the 15-ROM Mooneye timer/MBC1/PPU/OAM subset, and `dmg-acid2` (golden SHA-256
`c831675c9cff3289d505364286cfb5322a6807fa074386851744f28cdeb84083`). P4 hard gates
are `cgb-acid2`, `cgb_sound`, and `interrupt_time`; a SKIP is truthful but cannot
be claimed as PASS, and any skipped CGB hard gate blocks closeout. The committed
`cgb-acid2` golden is derived from the official `mattcurrie/cgb-acid2` v1.1
reference PNG (SHA-256
`9ea9c262c5383353e77d715d021a0f7c5ccbe438f88082cb225756e50c4fdf01`), not from
this emulator, and is pinned at SHA-256
`0fba336ce7d7cb4ef76049a4548ff0e7a5147be79fb34bfd266ce7bb71fcf9fd`. P5 adds
the `tier_dynarec` unit/parity gate (27 checks) plus dynarec on/off parity in the
DMG/CGB/audio/Win32 tiers; every `--dynarec` run must report nonzero
`dynarec=on blocks=N executed=N`. Dynarec throughput is measured with
`tier_perf.sh --throughput-only` and the `--compat --user-roms` workload matrix
(Wine headless turbo, warmup + three alternating runs per mode, median
T-cycles/sec with `--dynarec` coverage); windowed fps is display-bound and host
headless fps is unpaced interpreter throughput, so neither judges dynarec. The
host headless `2048.gb` performance gate requires >=59.0 fps (`--no-dynarec`,
threshold not lowered). Real-hardware
caveat: Wine cross-build runs are functional evidence only, never Win98
hardware; no Win98 real-hardware CGB or dynarec run was performed and sign-off
remains the operator's. A failed `VirtualAlloc` disables dynarec and falls back
to the interpreter, which is not a dynarec PASS claim.


### Build P5-M1 tools (z98time, qrtool)

`z98time` is a native matrix entry; `qrtool`'s QR/BMP core is native but the
app is Windows-only because `--show` imports `std_gfx`. Focused tiers (v161
seed):

```bash
ZIG=${ZIG:-<out_dir>/zig1_5_clean}
ZIG=$ZIG OUT=/tmp/p5m1_time sh examples/z98/z98time/tests/tier_time.sh
ZIG=$ZIG OUT=/tmp/p5m1_qr sh examples/z98/qrtool/tests/tier_qr.sh
```

No-CRT Win9x build + import gate (KERNEL32+WSOCK32 for `z98time`;
KERNEL32+GDI32+USER32 for `qrtool`; no MSVCRT):

```bash
ROOT="$PWD" DUMP_TARGET=-osw EXTRA_LIBS="-lwsock32" \
  bash scripts/win32_cross/cross_nocrt.sh "$ZIG" examples/z98/z98time/main.zig \
  /tmp/p5m1_time/win /tmp/p5m1_time/z98time.exe
bash scripts/win32_cross/check_win9x_imports.sh /tmp/p5m1_time/z98time.exe 9x
ROOT="$PWD" DUMP_TARGET=-osw EXTRA_LIBS="-luser32 -lgdi32" \
  bash scripts/win32_cross/cross_nocrt.sh "$ZIG" examples/z98/qrtool/main.zig \
  /tmp/p5m1_qr/win /tmp/p5m1_qr/qrtool.exe
bash scripts/win32_cross/check_win9x_imports.sh /tmp/p5m1_qr/qrtool.exe 9x
```

Operator hardware checklists: `examples/z98/z98time/WIN98.md` and
`examples/z98/qrtool/WIN98.md`. Wine/Xvfb is evidence only; dead-CMOS/SNTP,
phone-scan, and Paint are PENDING until real Win98.

### Build P5-M2 tools (z98shot, z98drop, z98res)

`z98drop`, `z98res`, and `z98shot` are no-CRT Windows-only non-matrix apps; the
native example matrix stays **30/30**. Focused tiers on the v161 seed:

```bash
ZIG=${ZIG:-<out_dir>/zig1_5_clean}
ZIG=$ZIG OUT=/tmp/p5m2_shot_v161 sh examples/z98/z98shot/tests/tier_shot.sh
ZIG=$ZIG OUT=/tmp/p5m2_drop sh examples/z98/z98drop/tests/tier_drop.sh
ZIG=$ZIG OUT=/tmp/p5m2_res sh examples/z98/z98res/tests/tier_res.sh
```

`check_win9x_imports.sh` now carries the exact design §13 M2 additions
(KERNEL32, USER32, GDI32, WSOCK32, plus SHELL32/ADVAPI32 cases; `GetCursorInfo`
stays dynamic). All three v161 exes pass:

```bash
bash scripts/win32_cross/check_win9x_imports.sh /tmp/p5m2_shot_v161/z98shot.exe 9x
bash scripts/win32_cross/check_win9x_imports.sh /tmp/p5m2_drop/z98drop.exe 9x
bash scripts/win32_cross/check_win9x_imports.sh /tmp/p5m2_res/z98res.exe 9x
# expected: IMPORT GATE PASS (9x)
```

Post-M2 corpus with the v161 compiler is **1337 dirs = 1140 OK / 62 GREEN /
135 FAIL / 0 ICE / 0 CRASH**. The M2 Windows-only native FAILs are expected
classifications (`win_m2_capture/gdi_gfx/path83_join/shell_gfx/shell_resident/
shell_xmod` and `z98drop`/`z98res`/`z98shot`); `win_m2_resident_xmod` and
`win_m2_wsa_async_xmod` are OK. Seed v161: **88** std files, by-path **70**,
fixed point `1a42993a…`. Operator hardware checklist:
`examples/z98/z98res/WIN98.md`. Tray/menu, QR scan, upload/download, capture,
shutdown flush, Run key, idle CPU, and P2 throughput are PENDING until real
Win98; Wine/Xvfb is evidence only.

### Build P5-M3 tools (z98view, z98wall, z98zip)

`z98view`, `z98wall`, and the optional `z98zip` are no-CRT Windows-only
non-matrix apps; the native example matrix stays **30/30**. Focused tiers and
9x import gates on seed v170:

```bash
ZIG=${ZIG:-<out_dir>/zig1_5_clean}
ZIG=$ZIG OUT=/tmp/p5m3_view sh examples/z98/z98view/tests/tier_view.sh
ZIG=$ZIG OUT=/tmp/p5m3_wall sh examples/z98/z98wall/tests/tier_wall.sh
ZIG=$ZIG OUT=/tmp/p5m3_zip sh examples/z98/z98zip/tests/tier_zip.sh   # optional

bash scripts/win32_cross/check_win9x_imports.sh /tmp/p5m3_view/z98view.exe 9x
bash scripts/win32_cross/check_win9x_imports.sh /tmp/p5m3_wall/z98wall.exe 9x
bash scripts/win32_cross/check_win9x_imports.sh /tmp/p5m3_zip/z98zip.exe 9x
# expected for each: IMPORT GATE PASS (9x)
```

M3 adds USER32 `SystemParametersInfoA` to the 9x whitelist. The other M3
imports were already present (`GetSystemMetrics`, `CreateDIBSection`, `GetDC`,
`ReleaseDC`, `StretchDIBits`, `RegCreateKeyExA`, `RegSetValueExA`,
`RegOpenKeyExA`, `RegCloseKey`); DDraw stays dynamic (`DirectDrawCreate`) and
`GetCursorInfo` stays out. `GetDeviceCaps` is not a new M3 addition (it was
already whitelisted for the GDI/gfx path). The z98wall wrappers link
`-lwsock32` because HTTPS fetch pulls `std_net`; z98view and z98zip do not.

### Build P5-M4A tools (z98view, z98wall, z98res, z98drop)

v170 retains the P5-M4A refinements (v167 added them; v168 added the PNG
scratch arena): scaled JPEG/PNG decode, `std_resident` menu/launch modes plus
a non-blocking QR window and caller-buffer DIB renderer, `std_os` spawn/wait
bindings, and `std_net` LAN address selection (`std_shell` stays clean). The
M4A apps stay no-CRT Windows-only non-matrix entries; the native matrix stays
**30/30**. Focused tiers on seed v170:

```bash
ZIG=${ZIG:-<out_dir>/zig1_5_clean}
ZIG=$ZIG OUT=/tmp/p5m4a_view sh examples/z98/z98view/tests/tier_view.sh
ZIG=$ZIG OUT=/tmp/p5m4a_wall sh examples/z98/z98wall/tests/tier_wall.sh
ZIG=$ZIG OUT=/tmp/p5m4a_wallc sh examples/z98/z98wall/tests/tier_wall_collection.sh
ZIG=$ZIG OUT=/tmp/p5m4a_wallf sh examples/z98/z98wall/tests/tier_wall_fetch.sh
ZIG=$ZIG OUT=/tmp/p5m4a_wallr sh examples/z98/z98wall/tests/tier_wall_resident.sh
ZIG=$ZIG OUT=/tmp/p5m4a_res sh examples/z98/z98res/tests/tier_res.sh
ZIG=$ZIG OUT=/tmp/p5m4a_resl sh examples/z98/z98res/tests/tier_res_launch.sh
ZIG=$ZIG OUT=/tmp/p5m4a_drop sh examples/z98/z98drop/tests/tier_drop.sh

bash scripts/win32_cross/check_win9x_imports.sh /tmp/p5m4a_view/z98view.exe 9x
bash scripts/win32_cross/check_win9x_imports.sh /tmp/p5m4a_wall/z98wall.exe 9x
bash scripts/win32_cross/check_win9x_imports.sh /tmp/p5m4a_res/z98res.exe 9x
bash scripts/win32_cross/check_win9x_imports.sh /tmp/p5m4a_drop/z98drop.exe 9x
# expected for each: IMPORT GATE PASS (9x)
```

The 9x whitelist adds exactly `WaitForSingleObject` and `GetExitCodeProcess`
(already owned: `MsgWaitForMultipleObjectsEx`, `CreateProcessA`,
`TerminateProcess`); no `WS2_32`/`WSAIoctl`/`IPHLPAPI` symbol is added.
z98wall/z98res/z98drop link `-lwsock32` (fetch/drop/LAN); z98view and z98zip do
not. All window/DIB apps link `-lgdi32`. The kit generator
`scripts/win32_cross/prepare_p5_all_kit.sh` emits z98view/z98wall/z98res/
z98drop plus optional z98zip with source-only output and manifest wrappers.
F3 fixed D36; the canonical P5 kit generator now emits with `-ffast` using the
seed v183 (P5M5 post-audit stdlib batch) fixed point
`f6f7fc8adecc6c38802e2acfa04000aa`.
(`std_png.decode`); `stdlib_png_downscale_xmod` is the scaled-path gate.
Operator checklist: `lin_bin/cookbook.md`. Real Win98/hardware remains
**PENDING**; Wine/Xvfb is evidence only.

### Build P5-M4C publish/pairing tools (z98arch, z98sky, z98up, z98clip, qrtool)

The P5-M4C kit (seed **v174**) adds the Internet Archive, Bluesky, YouTube,
clipboard-handoff, and qrtool entries. `z98arch`, `z98sky`, and `z98up` compile
natively (corpus OK); `z98clip` and the window-bearing `qrtool --show` are
Windows-only. The native example matrix stays **30/30**.

```bash
ZIG=${ZIG:-/tmp/p5m4c_work/zig1_5_clean}
ZIG=$ZIG OUT=/tmp/p5m4c_arch  sh examples/z98/z98arch/tests/tier_arch.sh
ZIG=$ZIG OUT=/tmp/p5m4c_sky   sh examples/z98/z98sky/tests/tier_sky.sh
ZIG=$ZIG OUT=/tmp/p5m4c_up    sh examples/z98/z98up/tests/tier_up.sh
ZIG=$ZIG OUT=/tmp/p5m4c_clip  sh examples/z98/z98clip/tests/tier_clip.sh
ZIG=$ZIG OUT=/tmp/p5m4c_ingest sh examples/z98/z98res/tests/tier_ingest.sh
ZIG=$ZIG OUT=/tmp/p5m4c_res   sh examples/z98/z98res/tests/tier_res.sh
ZIG=$ZIG OUT=/tmp/p5m4c_drop  sh examples/z98/z98drop/tests/tier_drop.sh
ZIG=$ZIG OUT=/tmp/p5m4c_qr    sh examples/z98/qrtool/tests/tier_qr.sh

bash scripts/win32_cross/check_win9x_imports.sh <out>/z98arch.exe 9x
bash scripts/win32_cross/check_win9x_imports.sh <out>/z98sky.exe 9x
bash scripts/win32_cross/check_win9x_imports.sh <out>/z98up.exe 9x
bash scripts/win32_cross/check_win9x_imports.sh <out>/z98clip.exe 9x
bash scripts/win32_cross/check_win9x_imports.sh <out>/qrtool.exe 9x
# expected for each: IMPORT GATE PASS (9x)
```

Publish usage: `z98arch <file>` / `--set-key <access>:<secret>` /
`--forget`; `z98sky <image>` / `--set-app-password <handle>:<password>` /
`--forget`; `z98up --youtube <file>` / `--set-client <id>:<secret>` /
`--paste-refresh-token <token>` / `--forget`. Credentials are stored beside
the executable through `std_state` CRC + rollback, never in `wall.ini` or
`resident.ini`; crash backtraces are redacted. The z98res menu loads
`[menu.3]`-`[menu.5]` for the three publish CLIs and `[menu.6]` Open
collection; `Share clipboard` remains the single z98clip owner.

The credential/Bilibili hygiene gate scans only `examples/z98` app
sources/logs/crash state (not plans/specs and not `wBitsPerSample`):

```bash
sh scripts/check_credential_hygiene.sh   # CREDENTIAL HYGIENE OK
```

P11 flow: `clip_enabled=1` in `resident.ini` `[clip]`, start z98clip from the
z98res `Share clipboard` menu, open the printed QR/URL, and POST/GET `/clip`.
P15 flow: drop an image into `COLLECT\INBOX`; z98res polls every 5 s and
spawns `z98wall.exe --ingest`, which moves the original into `COLLECT`,
updates `MANIFEST.INI`, and sets the wallpaper. The ingest image-stage budget
is **24,000,000 bytes (10M+8M+6M), not 8 MB**.

Bilibili is **not supported**: no Bilibili, upos, `std_cookies`, WBI,
`bili_jct`, `SESSDATA`, `qrcode_key`, or `X-Upos-Auth` code or sample is
shipped. Live archive.org/bsky.social/YouTube acceptance, OAuth consent, real
Win98 tray/menu/QR/clipboard behavior, and hardware are operator-only
**PENDING**; Wine/Xvfb is evidence only.

Kit: `ZIG=/tmp/p5m4c_work/zig1_5_clean bash
scripts/win32_cross/prepare_p5_all_kit.sh` emits source-only z98view, z98wall,
z98res, z98drop, z98arch, z98sky, z98up, z98clip, qrtool, z98tls, tls_demo, and
optional z98zip (12 apps, 72 manifest variants); every MinGW wrapper builds and
`sh lin_bin/p5m4_kit/check_logs.sh mingw` prints `LOG CHECK OK`.

Native matrix (30 entries, `-ffast -o OUT` + `build_target.sh linux`; the
Windows-only non-matrix entries are excluded: `demo gfx_demo qrtool undersanded
z9dbg z9edit z98drop z98res z98shot z98view z98wall z98zip`) is **30/30 PASS**.
Corpus with the v174 seed:

```bash
ZIG=/tmp/p5m4c_work/zig1_5_clean
bash scripts/corpus/classify "$ZIG" /tmp/p5m4c_corpus.txt
```

Result: **1399 dirs = 1193 OK / 62 GREEN / 144 FAIL / 0 ICE / 0 CRASH**. The
M4C-related new dirs classify as expected: `stdlib_http_put_xmod`,
`stdlib_jsonw_xmod`, `stdlib_iso8601_xmod`, `stdlib_pngenc_fixed_xmod`,
`stdlib_qr_large_xmod`, `stdlib_upload_xmod`,
`stdlib_clipboard_filter_xmod`, `win_m4c_file64_xmod`, `z98arch`, `z98sky`, and
`z98up` are OK; `win_m4c_clipboard_xmod` and `z98clip` are Windows-only native
FAILs. Historical v170 M3/M4A counts stay historical. Operator checklist:
`lin_bin/cookbook.md`. Real Win98/hardware remains **PENDING**; Wine/Xvfb is
evidence only.

### Build P5-M4D native clients (z98gem, z98irc, z98print, z98shot)

The P5-M4D kit on seed **v176** (444 stdlib fixture dirs) adds the Gemini, IRC,
IPP print, and PixelSource screenshot apps. All four are Windows-only
non-matrix entries; the native example matrix stays **30/30** because the new
apps transitively include Windows headers through `std_gfx_pal`.

```bash
ZIG=${ZIG:-/tmp/p5m4d_t14b_work/zig1_5_clean}
ZIG=$ZIG OUT=/tmp/p5m4d_common sh examples/z98/common/tests/tier_common.sh
ZIG=$ZIG OUT=/tmp/p5m4d_uigfx  sh examples/z98/common/tests/tier_ui_gfx.sh
ZIG=$ZIG OUT=/tmp/p5m4d_gem    sh examples/z98/z98gem/tests/tier_gem.sh
ZIG=$ZIG OUT=/tmp/p5m4d_irc    sh examples/z98/z98irc/tests/tier_irc.sh
ZIG=$ZIG OUT=/tmp/p5m4d_print  sh examples/z98/z98print/tests/tier_print.sh
ZIG=$ZIG OUT=/tmp/p5m4d_shot   sh examples/z98/z98shot/tests/tier_shot.sh

bash scripts/win32_cross/check_win9x_imports.sh <out>/z98gem.exe 9x
bash scripts/win32_cross/check_win9x_imports.sh <out>/z98irc.exe 9x
bash scripts/win32_cross/check_win9x_imports.sh <out>/z98print.exe 9x
bash scripts/win32_cross/check_win9x_imports.sh <out>/z98shot.exe 9x
# expected for each: IMPORT GATE PASS (9x); no new whitelist symbols
```

Security/state notes: Gemini TOFU pins (`known_hosts.ini`) and z98print IPPS
pins are plaintext local files keyed by `(host, port)`; TOFU replaces chain
trust only, CertificateVerify/key possession is still verified, and a changed
pin is a hard block. IRC SASL credentials are plaintext at rest through the
shared credential slot; crash text is redacted. Text prints as Level 2
PostScript and images negotiate PNG/JPEG/PWG. `z98shot` streams BMP rows
through the shared PixelSource; `z98print` never captures.

Help/UX notes (F2–F4): `z98irc` locally echoes successful `PRIVMSG`/`/me` once
(failed or flood-denied sends append nothing), adds `/help` and bounded `/list`
(321/322/323), and opens a focus-trapped F1 help overlay; `z98gem` paints
`connecting <host>` before blocking time/connect work, surfaces failures in
status/notice `error=`, cancels TOFU on Cancel/Esc without writing a pin, and
opens F1 help; `z98print` adds a focus-trapped F1 help overlay/token-grid
coverage with hint and status advertising `F1 help`. All three use shared
`ui_replay.KEY_F1` and close help on F1/Esc/Enter.

The credential gate now also rejects missing `cred.installCrashRedaction` in
`examples/z98/z98irc` and credential-to-log calls (`std.io.print`/`printInt`/
`write` with `password`/`passwd`/`secret`/`token`/`api_key`/`refresh_token`
or `_password`/`_token` names; string literals/help text and the IRC
flood-token counter are exempt). `TARGET=<dir>` runs it on a fixture:

```bash
sh scripts/check_credential_hygiene.sh   # CREDENTIAL HYGIENE OK
TARGET=repro/mi_matrix/cred_hygiene_good_xmod sh scripts/check_credential_hygiene.sh
TARGET=repro/mi_matrix/cred_hygiene_bad_xmod  sh scripts/check_credential_hygiene.sh  # exit 1
```

Kit: `ZIG=/tmp/fpe2_seed/zig1_5_clean bash
scripts/win32_cross/prepare_p5_all_kit.sh` emits the 20-app seed v183 (P5M5
post-audit stdlib batch) kit (source z98view, z98wall, z98res, z98drop, z98arch,
z98sky, z98up, z98clip, qrtool, z98tls, tls_demo, z98gem, z98irc, z98print,
z98shot, z98time, z98zip, z98dav, z98feed, and z98epub; 20 prebuilt no-CRT
EXEs, 120 wrappers derived from the manifest row lists (114 M4/M5-style + 6
z98time M2-style), 2238 generated C/H from the generator output, 532 stdlib
fixture dirs). P5M5 stdlib post-audit batch is frozen in seed **v183** (FPE2;
seed v182 was the S10 freeze; all stdlib frozen once per operator approach 1
— a deliberate single-freeze deviation from P5M5's "seed after W0+W1"); Phase A
apps A0/A0b/A1–A6 and A7 kit/docs are complete (SF1 safe-fixture hygiene
follows).

Corpus with the v176 seed: **1415 dirs = 1205 OK / 62 GREEN / 148 FAIL / 0 ICE
/ 0 CRASH**. The new native app dirs are expected Windows-only native FAILs
(`z98gem`, `z98irc`, `z98print`, `z98shot`); both credential fixtures classify
OK. Historical v174 counts stay historical. Live Gemini/IRC/CUPS services and
real Win98 hardware remain operator-only **PENDING**; Wine/Xvfb is evidence
only.

## Run tests

Current coverage is the stdlib fixture/crosscheck harness; `build_test.sh` is a
legacy, pre-existing broken path and is not the gate.

```bash
bash scripts/stdlib/verify_stdlib.sh <out_dir>/zig1_5_clean
bash scripts/stdlib/run_fixtures.sh <out_dir>/zig1_5_clean <fixture-dir>
bash scripts/stdlib/run_crosscheck.sh <out_dir>/zig1_5_clean <module>

# Phase 3.3 (HTTP/2) gates. Server-backed cases need Node 18+; when Node is
# absent they print SKIP and never claim PASS. The argless usage goldens are
# checked before any server starts.
bash scripts/stdlib/run_tls_alpn.sh <zig1>      # TLS 1.2/1.3 ALPN + prefer_chacha20
bash scripts/stdlib/run_async_io.sh <zig1> net  # coroutine socket helpers
bash scripts/stdlib/run_async_io.sh <zig1> tlsio # std_tls_io pumps
bash scripts/stdlib/run_http2.sh <zig1>         # TLS+ALPN h2 / h2c / flow / GOAWAY / RST
bash scripts/stdlib/run_phase33_safe.sh <zig1>  # Phase 3.3 fixtures under -fsafe
```


## P5M5 conformance / fuzz / perf hooks (S10 freeze; seed v183) [added: 2026-12-18]

**External conformance (G3/R14, operator hooks; no unlicensed suites vendored):**

```bash
bash scripts/stdlib/run_external_conformance.sh xmltest
bash scripts/stdlib/run_external_conformance.sh autobahn
bash scripts/stdlib/run_external_conformance.sh litmus
```

- Env: `Z98_XMLTEST_DIR`, `Z98_AUTOBAHN_DIR`, `Z98_LITMUS_DIR`
  (`Z98_LITMUS_URL` optional; DIR wins).
- Prints `CASE <id> PASS|FAIL` per case and `SUITE <name> cases=<n> fail=<n>`.
- Missing corpus prints `SKIP <suite>: corpus not present` and exits 0;
  present-but-failing exits 1.
- **CI vs operator split:** CI treats SKIP as report-only (local deterministic
  fixtures below are the mandatory CI evidence); the operator gate requires all
  three suites present and passing (no unlicensed vendoring; operator supplies
  the external corpora). Locally authored XML/namespace/WS replay fixtures and
  provenance remain under `repro/mi_matrix/stdlib_*_xmod/` and `repro/p5m5/`.

**Fuzz (G4/R16):** `scripts/stdlib/p5m5_fuzz.sh <xml|dav|ws|rss|epub>` runs
10000 seeds under explicit `-fsafe`; corpus `repro/p5m5/fuzz/<module>/` with
provenance READMEs; pass = no trap/crash (exit 0).

**Perf/memory (G4/R16):** `scripts/stdlib/p5m5_perf.sh
<xml|flow|dav|ws|rss|apps>` prints
`METRIC <name> value=<n> unit=<u> threshold=<t> PASS|FAIL`; timing uses
`std.time.highRes()/highResFreq()`, memory is arena+GPA high-water (not RSS).
Thresholds: XML >=3 MB/s; flow 50 KB <=60 ms / <=200 KB; DAV 1000-entry
PROPFIND <=300 ms / <=64 KB; WS mask >=30 MB/s; RSS 100 items <=60 ms; runtime
app peak <3 MB, EPUB import exception <5 MiB (`5242880`). `apps` mirrors tier
sizes (production ui.State/work arenas, 512 KiB DAV, 2 MiB feed GPA reader,
2944 KiB EPUB import workspace + cap-sized/metadata-heavy fixtures). Hosts
report numbers; target gates. Drivers live under `repro/p5m5/perf/`.

## Std-lib Runtime Gate

Runtime-behavior gate for the std-lib fixtures (spec
`docs/superpowers/specs/2026-09-18-std-lib-test-hardening-design.md` §2). The
corpus classifier stays compile-only; this gate builds, links, RUNS, and
golden-diffs each fixture.

```bash
# full discovered std set (repro/mi_matrix/stdlib_*/ + stdlib_test/*/)
bash scripts/stdlib/run_fixtures.sh <seed-built-zig1_5_clean>

# restrict to explicit dirs (repo-relative or absolute)
bash scripts/stdlib/run_fixtures.sh <zig1> repro/mi_matrix/stdlib_bits_table_xmod

# re-capture a fixture's goldens from the observed run (writes expected.txt +
# expected.rc and prints what it wrote; refuses an undeclared nonzero rc).
# ALWAYS review the observed output against the fixture's documented GREEN
# contract before committing a capture.
bash scripts/stdlib/run_fixtures.sh --capture <zig1> repro/mi_matrix/stdlib_bits_table_xmod

# closeout wrapper (full discovered set; nonzero + STDLIB GATE FAILED on any fail)
bash scripts/stdlib/verify_stdlib.sh <zig1>
```

Per fixture the harness: `zig1 -ffast -o <tmp> <entry>` → gcc every emitted
`.c` with the binding flag-set (`-m32 -std=c89 -O0 -Wall -Wno-long-long
-Wno-pointer-sign -Wno-implicit-function-declaration -I .`) → `sh
<tmp>/build_target.sh linux <prog>` → run 3× under `timeout 120` from a scratch
CWD. A fixture passes only when all 3 stdouts are byte-identical, stdout
`cmp`-equals `<dir>/expected.txt`, and rc equals `<dir>/expected.rc`
(whitespace-trimmed).

**Discovery pin + unpinned-dir guard + port guard (binding):**
- Discovery is `repro/mi_matrix/stdlib_*/` (any `stdlib_*` dir, not just
  `_xmod`) plus `stdlib_test/*/`. In discovery mode the harness asserts the
  discovered dir set EQUALS the committed baseline
  `scripts/stdlib/expected_dirs.txt` (532 dirs today: 522
  `repro/mi_matrix/stdlib_*` + 10 `stdlib_test/*`), so a dropped/renamed/added
  fixture FAILS the gate instead of silently shrinking coverage. Update the pin
  intentionally when a band adds/removes fixtures.
- Independently of the discovery pin, a guard ALWAYS fails
  `unpinned-stdlib-dir (<dir>)` if any `repro/mi_matrix/stdlib_*/` or
  `stdlib_test/*/` dir exists on disk that is not in the pin — even in explicit
  `<dir>` runs, and even for a dir with no resolvable entry (so a std-looking
  dir cannot silently escape the gate). Explicit `<dir>` runs skip only the
  discovery-pin set-equality check (targeted runs), not the guard.
- A fixture that binds TCP ports ships `<dir>/ports.txt` (one port per line,
  `#` comments allowed). The harness fails `PORT-IN-USE:<port>` if a LISTEN
  socket already exists on a declared port before the run.

**Fixture naming contract (binding):**
- Std fixtures live at `repro/mi_matrix/stdlib_<module>_<name>_xmod/` (the
  `_xmod` suffix is the corpus convention; discovery matches any `stdlib_*`
  dir). Workflow-level fixtures live under `stdlib_test/<name>/`.
- Every discovered fixture MUST have a committed `expected.txt` +
  `expected.rc` and be listed in `scripts/stdlib/expected_dirs.txt` (no silent
  skips).

**Golden convention (binding):**
- `<dir>/expected.txt` = exact stdout bytes; `<dir>/expected.rc` = expected exit code.
- A missing golden is a FAIL (no silent skips).
- Goldens are runtime-only (stdout+rc), never emitted-C bytes; captured from a
  known-good compiler at the plan baseline and re-captured only on an intentional
  behavior change.
- `--capture` writes the observed stdout+rc, but REFUSES a nonzero rc that is
  not already declared in an existing `expected.rc` (a crashing fixture is not
  silently frozen — a probe declares its `expected.rc` first).
- Capture only after confirming the observed output matches the fixture's
  documented GREEN contract in its `main.zig` header (never freeze a wrong output).
- Expected-failure probes (e.g. `stdlib_debug_defaulttrap_xmod` rc=134,
  `stdlib_async_waitfor_unregistered_xmod` rc=133) ship an `expected.rc` of the
  signal code and an empty `expected.txt` — the expected failure is itself asserted.
- `.gitignore` carries `!expected.txt` so the stdout goldens are committable source.

`scripts/closeout/verify_upgraded.sh` phase C runs this gate, so `CLOSEOUT OK`
requires it to pass.


## Debug with GDB on the seed-built compiler

The current compiler is `<out_dir>/zig1_5_clean` from
`scripts/seed/build_from_seed.sh`; `sf/build/out_release/zig1` is retired.

### Emit + build with debug symbols
```bash
ZIG=${ZIG:-<out_dir>/zig1_5_clean}
mkdir -p /tmp/z1dbg
"$ZIG" --dump-c89 --output-dir /tmp/z1dbg <entry.zig>
gcc -m32 -g -O0 -std=c89 -Wno-long-long -Wno-pointer-sign \
    -I /tmp/z1dbg /tmp/z1dbg/*.c -o /tmp/z1dbg/prog
```

### Find a function or line in generated C
```bash
grep -n "function_name_part" /tmp/z1dbg/semantic_analyzer_*.c | head
grep -n "keyword" /tmp/z1dbg/semantic_analyzer_*.c | head
```

Generated C has **no `#line` directives**. Break on `zF_*`/`zT_*` symbols or
the module file/line; use the debugger sidecar once available. Run
`gdb --args /tmp/z1dbg/prog ...` with the same arguments as the original
program.


### Filter output to variable values
```bash
gdb -batch ... 2>&1 | grep "^\$"
```

### Common breakpoints in resolveSwitchExpr (line numbers may shift after edits)
| Purpose | Approx C Line | Look for |
|---------|---------------|----------|
| Function entry | search for `static unsigned int zF_...manticAnalyzerResolveSwitchExpr` | Declaration line + 14 = unified init |
| Loop start | search for `__loop_0_start` in function body | `if (!(i < prongs.len))` |
| `unified = bt` (i==0) | ~2225 | `un_box[0] = bt;` or `unified = bt;` |
| `bt == unified` check | ~2227 | `bt == un_box[0]` or `bt == unified` |
| TYPE_VOID return | ~2267 | `return zC_..._TYPE_VOID;` |
| Loop exit | ~2275 | `__loop_0_end:` label |


### Diagnostic markers

Use `pal.markerWrite` / `pal.markerWriteInt` with a named or direct string
literal (string literals coerce to `[]const u8`; no zig0 workaround needed):

```zig
var m: []const u8 = "LABEL:n";
pal.markerWriteInt(m, val);
```

`palMarkerWriteInt` writes `LABEL:n<value>\n`.

### Marker extraction — use `grep -a`, NOT `strings`

`strings` strips null bytes and can silently drop entries. Capture with the
seed-built compiler:

```bash
ZIG=${ZIG:-<out_dir>/zig1_5_clean}
"$ZIG" --markers --dump-c89 --output-dir /tmp/z1mk \
  examples/z98/mud_server/main.zig 2> /tmp/markers.bin
grep -a "^PREFIX:" /tmp/markers.bin
```

Further filters:
```bash
grep -a -c "^PREFIX:" /tmp/markers.bin
grep -a "^PREFIX:" /tmp/markers.bin | sed 's/PREFIX: *//' | sort -n
grep -a "^IFST:\|^PBD:\|^EBLK:" /tmp/markers.bin
```

Current reference for the `mud_server` capture (seed v179, after Task 41's
line-drain fix): **5535 lines / 64348 B** (md5
`f9be7d6035cb37cf14da632096e1578d`).



### Common marker labels in sema.zig (all use markerWriteInt)

| Marker | Meaning | Example |
|--------|---------|---------|
| STX:N | resolveExpr entry (node_idx) | STX:N   453 |
| STX:K | resolveExpr entry (kind) | STX:K    24 |
| STX:R | resolveExpr entry (result type) | STX:R    10 |
| A4:N/K/R | STB stored (non-VOID result) | A4:N   453 |
| STB:N/R | STB confirmation | STB:N   453 |
| BLK:N | resolveStmtDepth block handler entry | BLK:N   727 |
| BLK:C | Block child count | BLK:C    11 |
| BCK:B | Block child — block node_idx | BCK:B   727 |
| BCK:I | Block child — index | BCK:I     0 |
| BCK:N | Block child — child node_idx | BCK:N   345 |
| BCK:K | Block child — child kind | BCK:K    30 |
| EBLK:N | resolveExpr block handler entry | EBLK:N  753 |
| IFST:N | if_stmt handler — if_stmt node | IFST:N  427 |
| IFST:C | if_stmt handler — child_1 node | IFST:C  426 |
| IFST:K | if_stmt handler — child_1 kind | IFST:K   79 |
| IFST:2 | if_stmt handler — child_2 node | IFST:2    0 |
| IFST:K2 | if_stmt handler — child_2 kind | IFST:K2   0 |
| WST:N | while_stmt handler — node_idx | WST:N   726 |
| WST:K | while_stmt handler — body kind | WST:K    76 |
| WST:D | while_stmt handler — depth | WST:D     3 |
| PBD:N | resolveSwitchExpr prong body node | PBD:N   753 |
| PBD:K | resolveSwitchExpr prong body kind | PBD:K    76 |


## Non-Issues: Warnings That Are NOT Bugs or Blockers

Symptoms that look like failures but are EXPECTED. Do NOT treat them as
regressions, do NOT open blockers for them, and do NOT spend investigation
time chasing them.

| Symptom | Why it is NOT a bug | What to actually check |
|---------|---------------------|------------------------|
| **game_of_life: literal ANSI / terminal-clear escape codes appear in the output** | `system("clear")` writes terminal escape sequences to stdout. When output is piped or captured (not a live TTY), those sequences show up as literal bytes. **Both zig0 AND zig1 behave this way** — it is terminal behavior, not codegen. | Whether the patterns (glider, blinker, block, beehive, LWSS) and the `Generation: N` lines render correctly. The presence of escape codes is irrelevant. |
| **gcc *warnings* (as opposed to errors)** | Build commands intentionally suppress noise via `-Wno-long-long`, `-Wno-pointer-sign`, `-Wno-implicit-function-declaration`. Any remaining gcc *warnings* do not affect correctness of the produced binary. | Only the `error:` count matters. Gate builds on `gcc ... 2>&1 \| grep -c "error:"` equal to `0`. |

**Comparison rule:** do not use zig0 as an oracle. Validate against the frozen
corpus classification, pinned goldens, and the seed/fixed-point closure; emitted
C is not byte-compatible with legacy zig0 output.

## Memory Recall (DEPRECATED — use mnemoria instead)

Deprecated memory recall is not functional anymore.
Use Mnemoria below.
## Memory Recall via Mnemoria

Memories live in `.opencode/memory/` (managed by mnemoria; do NOT edit manually).

### Query Commands

```bash
# Stats
mnemoria --path .opencode/memory stats

# Search by keyword (semantic)
mnemoria --path .opencode/memory search "keyword"

# Ask a question (RAG-based)
mnemoria --path .opencode/memory ask "What issues were found?"

# Recent timeline
mnemoria --path .opencode/memory timeline --limit 10

# Filter by agent (legacy memories stored under two agents):
mnemoria --path .opencode/memory search --agent legacy-zni "keyword"
mnemoria --path .opencode/memory search --agent legacy-deleted "keyword"

# View timeline for specific agent
mnemoria --path .opencode/memory timeline --agent legacy-zni --limit 5
```

### Legacy Agent Names

| agent_name | Content | Count |
|---|---|---|
| `legacy-zni` | Active memories from pre-migration logfmt system | 1,498 entries |
| `legacy-deleted` | Previously deleted/forgotten memories, retained for reference | 431 entries |

### Type Mapping (logfmt types → mnemonia entry_type)

| logfmt type | mnemonia entry_type |
|---|---|
| learning | discovery |
| decision | decision |
| plan | intent |
| blocker | problem |
| pattern | pattern |
| context | discovery |
| preference | discovery |

### Adding New Memories

```bash
mnemoria --path .opencode/memory add \
  --agent my-agent-name \
  --type discovery \
  --summary "Brief description" \
  "Detailed content here"
```

> **Full reference:** `docs/sf/AGENTS.md` Section 9 covers all conventions, agent naming, and usage patterns in detail.

> **Memory store location (IMPORTANT — do not create a stray store):** the real,
> populated memory database lives at **`.opencode/memory`** (~2,100+ entries).
> ALWAYS pass `--path .opencode/memory` (or `-p .opencode/memory`). Running
> `mnemoria` from the repo root without `--path` reads/creates a DIFFERENT, near-empty
> store at `./mnemoria/` (a stray build-mode artifact with only a handful of entries) —
> that is NOT the project memory. If a search returns very few results, you are on the
> wrong store: re-run with `--path .opencode/memory`, raise `--limit` (default 10 is
> low; try `--limit 40`+), and vary phrasings before concluding a memory is absent.

## Writing Plans & Plan-Mode Write Permissions

The **superpowers `writing-plans` skill** produces bite-sized, TDD, task-by-task
implementation plans. Load it via the `skill` tool when you have a spec/requirements
for a multi-step task, before touching code.

- **Where plans are saved:** `docs/superpowers/plans/YYYY-MM-DD-<feature-name>.md`.
  Current plans are **tracked**; write them in build mode.
- `.opencode/plans/` is a legacy/untracked scratch area, not the current plan
  location.
- **Plan mode is READ-ONLY for tracked project/code state.** Memory writes via
  `mnemoria add` and `compress` are permitted; editing tracked files, committing,
  or other project/system mutations are not.
- **Do not re-litigate this.** If unsure, search
  `mnemoria --path .opencode/memory search "plan mode memory-tool allowed"`.


## Code Review via Superpowers Skill

Trigger the requesting-code-review skill when auditing completed changes.

**Manual review (in-session, plan mode):** `skill: requesting-code-review`
1. Obtain diff: `git diff` or `git diff BASE..HEAD`
2. Audit against template at `~/.cache/opencode/packages/superpowers@.../superpowers/skills/requesting-code-review/code-reviewer.md`
3. Checklist: plan alignment, code quality, architecture, edge cases, tests
4. Categorize: Critical / Important / Minor
5. Give clear verdict: Ready to commit / With fixes / Do not merge

**Subagent review (build mode):** Dispatch general-purpose subagent with `BASE_SHA`/`HEAD_SHA`, fill template from `code-reviewer.md`. Reviewer inspects `git diff BASE..HEAD`, returns Strengths + Issues + Assessment.

**Key principles:** Review early/often. Fix Critical before proceeding, Important before merge. Categorize by actual severity — not everything is Critical. Acknowledge strengths before listing issues.

### Review Hardening (MANDATORY)

- Deviations from contract = `BLOCKED` (never `DONE`); controller must STOP before any commit containing a deviation.
- Reviewer prompts: no "do not flag", no pre-judged severities, no shielding of findings.
- Every fix-task gate battery MUST include RUNTIME execution; compile-only gates forbidden.
- All Important/Critical review findings → fix subagent + re-review, or explicit operator ruling. No self-adjudication.
- Verification claims require evidence (file:line, output). Unevidenced = false.

**Full policy:** `docs/sf/AGENTS.md` §2.5 (post-incident, 2026-07-17).


### Tech Docs (as-built pipeline reference)
Location: sf/docs/tech_docs/
INDEX.md — master cross-reference (error→phase, function→file, marker→meaning)
00_shared_infra.md — Allocator, Interner, Diagnostics, PAL, Source Manager, utility modules
00_lexer_parser.md — Lexer, Parser, AST
01_import_resolution.md — Module graph & import resolution
02_symbol_registration.md — Symbol table registration
03_type_resolution.md — Type resolution & registry
04_comptime_eval.md — Compile-time evaluation
05_semantic_analysis.md — Semantic analysis (resolveExpr, resolveStmtDepth)
06_static_analyzers.md — Flow-sensitive static analyzers
07_lir_lowering.md — LIR lowering & control-flow flattening
08_c89_emission.md — C89 code emission & name mangling
09_pipeline_orchestration.md — Pipeline orchestration (main.zig, main_dump.zig)
10_c_runtime.md — C runtime layer (zig_runtime.c/h, zig_pal.c/h)
11_build_system.md — Build scripts & output isolation
