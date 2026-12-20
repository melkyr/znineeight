# Z98 P5-M4C — Publish and Pairing App Preflight

- **Date:** 2026-12-10 (Task 0 of `docs/superpowers/plans/2026-12-07-z98-p5-m4c-publish-apps-plan.md`)
- **Worktree/branch:** `/workspace/znineeight/.worktrees/p5-m4c-publish-apps`, `p5/m4c-publish-apps`
- **Base commit:** `00518baf3942aa9631997b661339ced690e67d18` (`docs(p5m4c): amend known safe and emit defects`)
- **Baseline seed:** v170 (M4B), `release/seed/zig1-seed.tgz`, fixed point `1a42993a219f5f402bd906503ba814d5`
- **Work compiler:** `/tmp/p5m4c_work/zig1_5_clean`
- **Probes/logs:** `/tmp/p5m4c_preflight/` (not committed)
- **Mode:** docs/probe preflight only; no product code, fixture, or seed artifact changed.

**Verdict: GO.** All required publish/pairing APIs are expressible with the
v170 stdlib plus the plan's Task 1-8 extensions. No compiler-feature change is
needed. Two tracked concerns (below) must be handled in Task 1 and need no
Task 0 STOP. The two known baseline defects are reproduced exactly and remain
scheduled for Task 0A (WireGuard `-fsafe`) and Task 0B (`httpgit.zig` emit).

Tracked concerns (not NO-GO):

1. `readResponseHeadOver` treats the first status line as final; it does not
   skip interim `1xx`. Task 1 must loop over `1xx` (`100 Continue`) until the
   final response. Expressible; no compiler change.
2. The only redirect handling is in the plain-TCP `get`/`post` helpers: one
   hop on `301/302/303/307` (not `308`), and `absoluteLocation` always rebuilds
   an `http://` URL, dropping the TLS scheme. The `*Over` paths and the new
   streaming PUT follow no redirects. IA documents that `307 Location`
   redirects are common. Task 1/7/10 must decide and implement `307/308`
   handling in the upload/PUT path (or re-issue the PUT against `Location`).
   Expressible; this is a plan-gap to close, not a compiler blocker.
3. `std_http`'s `body_len` is a `usize` (32-bit on the i386 target), so a
   single streamed PUT cannot declare a `Content-Length` above 4 GiB. IA's
   single-PUT path must reject or chunk files at/above 4 GiB; the `UploadSource`
   `lo/hi` totals in Task 7 must not be truncated into `usize` for the IA
   one-shot PUT. Expressible (reject/chunk); needs a Task 7/10 ruling.

---

## Step 1 — Build the work compiler (v170 gate)

Command (exact):

```sh
rm -rf /tmp/p5m4c_work && \
FIXED_POINT_MD5=1a42993a219f5f402bd906503ba814d5 \
bash scripts/seed/build_from_seed.sh release/seed/zig1-seed.tgz /tmp/p5m4c_work
```

Log: `/tmp/p5m4c_build.log`. Exit 0.

| Field | Required | Observed |
|---|---|---|
| hop1 binary md5 | `1a42993a219f5f402bd906503ba814d5` | `1a42993a219f5f402bd906503ba814d5` |
| hop2 binary md5 | `1a42993a219f5f402bd906503ba814d5` | `1a42993a219f5f402bd906503ba814d5` |
| closure | hop1 == hop2 | `two-hop closure OK` |
| recorded fixed point | match | `recorded fixed point OK` |
| `sf/src/std*.zig` files | 103 | 103 |
| `sf/src/std_*.zig` files | 102 | 102 |
| `lib/` files | 103 | 103 |
| `lib/` byte-identity to `sf/src` | exact | exact (cmp over all `std*.zig`) |
| by-path modules | 85 | 85 (`73 public/core + 11 PAL + 1 data`) |
| `expected_dirs.txt` pinned dirs (non-comment) | 427 | 427 |

Binding gate: `bash scripts/stdlib/check_win32_bindings.sh` ->
`BINDING GATE OK (103 std files; 85 by-path = 73 public/core + 11 PAL + 1 data)`.
Logs: `/tmp/p5m4c_bindings.log`, `/tmp/p5m4c_preflight/step1_counts.log`.
**v170 confirmed; not a STOP.**

---

## Step 2 — Existing app/stdlib baselines and the two known defects

Compiler: `ZIG=/tmp/p5m4c_work/zig1_5_clean`.

### 2a. App tiers (all PASS, Wine/Xvfb evidence only)

| Tier | Script | Result | Log |
|---|---|---|---|
| TIER_ZIP | `examples/z98/z98zip/tests/tier_zip.sh` | `9 passed, 0 failed` -> `TIER_ZIP PASS` | `/tmp/p5m4c_preflight/tier_zip.log` |
| TIER_VIEW | `examples/z98/z98view/tests/tier_view.sh` | `42 passed, 0 failed` -> `TIER_VIEW PASS` | `/tmp/p5m4c_preflight/tier_view.log` |
| TIER_WALL | `examples/z98/z98wall/tests/tier_wall.sh` | `30 passed, 0 failed` -> `TIER_WALL PASS` | `/tmp/p5m4c_preflight/tier_wall.log` |
| TIER_RES | `examples/z98/z98res/tests/tier_res.sh` | `12 passed, 0 failed, 6 pending` -> `TIER_RES PASS` | `/tmp/p5m4c_preflight/tier_res.log` |
| TIER_DROP | `examples/z98/z98drop/tests/tier_drop.sh` | `41 passed, 0 failed, 3 pending` -> `TIER_DROP PASS` | `/tmp/p5m4c_preflight/tier_drop.log` |

The `pending` items are the documented real-Win98/hardware items (LAN picker
persistence, in-process drop QR window, QR scan/Esc-click), unchanged.

### 2b. HTTP/TLS/JSON/PNG fixtures

Command: `bash scripts/stdlib/run_fixtures.sh "$ZIG" <32 dirs>` where the dirs
are every `repro/mi_matrix/stdlib_http*`, `stdlib_tls*`, `stdlib_json*`,
`stdlib_png*`. Log: `/tmp/p5m4c_preflight/fixtures_http_tls_json_png.log`.
Result: `run_fixtures: 32 PASS / 0 FAIL over 32 dirs`.

### 2c. Known defect for Task 0A — WireGuard `-fsafe` trap (RED)

Command (exact): `bash scripts/stdlib/run_crypto_safe.sh "$ZIG" repro/mi_matrix/stdlib_wg_transport_xmod`.

Observed (log `/tmp/p5m4c_preflight_wg_red.log`):

```
Trace/breakpoint trap ... (timeout: the monitored command dumped core)
FAIL repro/mi_matrix/stdlib_wg_transport_xmod (RUN1-RC133(EXPECTED0))
run_crypto_safe: 0 PASS / 1 FAIL over 1 dirs
```

Expected stdout `wireguard transport ok` (rc 0) is absent under `-fsafe`.
Same fixture under `-ffast`: `run_fixtures: 1 PASS / 0 FAIL` (log
`/tmp/p5m4c_preflight/wg_fast.log`), i.e. the defect is safe-mode-only.
Source targets for Task 0A: `sf/src/std_wireguard.zig:616` `replayAccept`
(left shift at `:636`) and `:742` `rotl32` (`:745`); reference masked-rotate
idiom `sf/src/std_bits.zig:80-84`.

### 2d. Known defect for Task 0B — z9git `httpgit.zig` emit (RED)

Command (exact): `"$ZIG" -osw -o /tmp/p5m4c_httpgit_emit examples/z98/z9git/httpgit.zig`
(after `rm -rf`/`mkdir -p`). Observed (log
`/tmp/p5m4c_preflight_httpgit_red.log`): 13 errors, exit 2, anchored on the
`std_slhdsa` private `MAX_LEN` colliding with z9git's `MAX_LEN`:

```
/tmp/p5m4c_work/lib/std_slhdsa.zig:679:22: error[3050]: array size is not a constant expression
    var pks: [MAX_LEN * MAX_N]u8 = undefined;
```

followed by cascading `error[20]: identifier 'pks'/'nib' is not declared` at
`:692/:699/:704/:705/:719/:725/:726/:728/:733/:734/:741`. This is the exact
`std_slhdsa` `MAX_LEN * MAX_N` emit collision the brief names. Task 0B renames
the z9git-private `MAX_LEN` to `Z9GIT_MAX_LEN`; no wire/behavior change.

---

## Step 3 — `std_file` 64-bit behavior (exact high-word semantics)

Read: `sf/src/std_file.zig`, `sf/src/std_file_pal.zig`,
`sf/src/include/zig_pal.c`, `repro/mi_matrix/stdlib_file_seek64_xmod`.

- Public surface: `std_file.seek(f, offset: i64, whence) i64`
  (`std_file.zig:336`) and `std_file.size(f) i64` (`:343`). `size` caches into
  `File.size_cache: i64` (`:44`). `open` seeds `size_cache = -1` (`:321`).
- POSIX (`!@isWindows()`): `seekHandle` -> `llseekHandle` (`:217`) uses the
  i386 `_llseek` syscall (`SYS_LLSEEK = 140`) with the i64 offset split into
  `high`/`low` u32 words and the absolute result written through `*i64 res`;
  `sizeHandle` (`:246`) seeks to `SEEK_END` via `_llseek`, restores the saved
  `SEEK_CUR` position, and returns the i64 end. `open` uses `O_LARGEFILE`
  (`32768`) so a 32-bit process can grow past 2 GiB. This is why the existing
  Linux fixture is already GREEN and must not be recreated.
- Windows default (Win9x, `ZIG_WIN_NT` unset): `seekHandle` -> `pal_file_seek64`
  (`std_file_pal.zig:29`; `zig_pal.c:340`). Exact behavior:
  `high = (LONG)((u64)distance >> 32)`, `low = (DWORD)(distance & 0xFFFFFFFF)`,
  `SetFilePointer(handle, (LONG)low, &high, method)`; on
  `INVALID_SET_FILE_POINTER` with `GetLastError() != ERROR_SUCCESS` it fails;
  otherwise `*new_pos = ((i64)high << 32) | (i64)r`, where `SetFilePointer`
  wrote the updated signed `LONG high` back in place. So bits 32-63 come from
  the signed high word, and the low result is zero-extended.
  `pal_file_size` (`zig_pal.c:324`) uses `GetFileSize(handle, &hi)` (low DWORD
  return, high DWORD out-param), fails only on
  `INVALID_FILE_SIZE && GetLastError() != ERROR_SUCCESS`, and reports
  `((i64)hi << 32) | (i64)lo`.
- Windows `ZIG_WIN_NT`: `GetFileSizeEx` / `SetFilePointerEx` with
  `LARGE_INTEGER` (native i64), unchanged.
- Existing Linux fixture `repro/mi_matrix/stdlib_file_seek64_xmod` is SPARSE:
  seek/write one marker byte at `BIG = 2147484672` (2 GiB + 1 KiB), then
  asserts `size() == BIG+1`, `seek(End) == BIG+1`, re-seek and marker read;
  golden `seek64 = 2147484673` / rc 0. It is already in `expected_dirs.txt`
  and must not be duplicated.
- Task 2's Windows-only fixture must pin the high-word `SetFilePointer` /
  `GetFileSize` behavior without needing a >2 GiB file (a high-word-denominated
  seek/return and the `GetFileSize` high DWORD path), plus the `ZIG_WIN_NT`
  `*Ex` branch.

---

## Step 4 — HTTP/TLS request construction and the shared helper design

Read: `sf/src/std_http.zig`, `examples/z98/z98wall/fetch.zig`.

Current surface (`std_http.zig`, base `00518baf`):

- `buildPostHead` (`:551`): hardcodes `POST `, path+query, `Host`,
  `Connection: close`, optional `Content-Type`, optional `Accept`,
  `Content-Length`, blank line. No caller headers, no `Expect: 100-continue`,
  no method parameter.
- `httpPostOver` (`:723`), `httpPostStreamOver` (`:762`): build via
  `buildPostHead`; buffered vs. sink response. `httpPostStreamBodyOver`
  (`:958`): same head plus a `RequestSource` body streamed in 64 KiB chunks,
  exact `body_len` enforced (`n == 0` or `n > want` -> `BadResponse`).
- `httpGetOver` (`:791`), `httpGetHeadersOver` (`:930`),
  `httpGetStreamOver` (`:944`): GET, with caller `extra_headers` on the latter
  two, validated by `validateHeaderList` -> `hasHeaderInjection` rejects
  CR/LF/NUL (`BadHeader`).
- `readResponseHeadOver` (`:595`): first status line is treated as final;
  identity + chunked body handling follow. No interim `1xx` loop.
- Redirects: only the plain-TCP `get` (`:1096`) and `post` (`:1170`) follow a
  single `301/302/303/307` hop via `absoluteLocation` (`:1010`). `308` is not
  followed. `absoluteLocation` always rebuilds `http://` (even for an `https`
  base), dropping the TLS scheme. The `*Over` transports do not redirect.
- Missing today: PUT; caller headers on POST; `Expect: 100-continue`; interim
  `100 Continue`; `308 Resume Incomplete` handling. Task 1 adds
  `httpRequestBodyOver(...)` (method + headers) and `httpPutStreamBodyOver`
  (`method="PUT"`), keeping existing POST/GET signatures unchanged.
- Caps: header block 8 KiB; buffered body 1 MiB; streaming response buffer
  1 MiB but unbounded body (hardware-capped). `STREAM_MAX_BYTES = 0xFFFFFFFF`.
- `HttpTransport` (`:315`) is the seam: `{state, read_fn, write_fn, close_fn}`;
  `RequestSource` (`:334`) and `ResponseSink` (`:325`) are the streaming seams.

z98wall app-local TLS/root-CA/time path (`examples/z98/z98wall/fetch.zig`):

- `RealFactory` (`:1420`): `{factory, arena, store_loaded, store: x509.TrustStore,
  net_inited}` plus globals `g_tls_session: tls.TlsSession`, `g_tls_rng`.
- `currentUnix` (`:1475`): `time.wallClockUnix()`; if `>0` and
  `rootca.timeGate(now)` use it; else `time_sync.timeEnsure` with servers
  `pool.ntp.org`/`time.windows.com`, `TIME_FLOOR`, `TIME_SLACK`,
  `state_path=""`, `TIME_TIMEOUT_MS`, `allow_approximate=false`.
- `openReal` (`:1549`): requires `https://`, `parseHostPort`, `net.init`,
  `net.resolve`, `net.tcpSocket`, `net.connectToIp`, `net.setNonBlocking`,
  lazy `rootca.loadStore`, `now = currentUnix()`, RNG seed
  `now ^ time.highRes() ^ sock`, `TlsConfig{hostname, store, rng, now_unix,
  min=TLS1.2, max=TLS1.3, alpn_h2=false, prefer_chacha20=false,
  offer_aes256=false, offer_pq=false}`, `tls.tlsInit`, `tls_io.tlsIoInit`,
  handshake pump with `waitIo`/`select`; returns an `HttpTransport`.
- `realFactoryInit` (`:1620`) wires `open_fn`.

Design (implement in Task 9A, not now; do not duplicate): new
`examples/z98/common/tls_http.zig` exposing
`openTransportUrl(url, arena, store, now_unix)` (reject non-`https://` before
any connect) and `openTransport(host, port, ...)` for validated callers,
reusing `std_tls`, `std_tls_io`, `std_net`, `std_rootca`, `std_time_sync`, and
returning the existing `std_http.HttpTransport`. Add
`examples/z98/common/mock_http.zig` as the only transport used by native app
tiers, and replace z98wall's `RealFactory` with the helper. Close the
transport on every error path.

---

## Step 5 — Clipboard, PNG, and QR limits

### Clipboard

- `std_shell.clipboardSetText(s)` exists (`sf/src/std_shell.zig:128`), delegating
  to `std_shell_pal.clipboardSetText` (`std_shell_pal.zig:149`):
  `OpenClipboard(null)`, `EmptyClipboard`, `GlobalAlloc(GMEM_MOVEABLE, len+1)`,
  `GlobalLock`, copy + NUL, `GlobalUnlock`, `SetClipboardData(CF_TEXT, mem)`
  (ownership on success), `CloseClipboard`.
- The getter is **absent**: no `clipboardGetText` in `std_shell.zig` or
  `std_shell_pal.zig`. The shared owner `std_win32_shell.zig` already declares
  `OpenClipboard`, `GetClipboardData`, `CloseClipboard`, `GlobalLock`,
  `GlobalSize` (and the rest of the §5 registry), so Task 8's getter needs no
  new binding. `MAX_CLIP = 32768` and the pure `std_shell_clip` filter are the
  Task 8 deliverables.

### PNG (`std_pngenc`)

- `encode` is stored-DEFLATE only: per-row filter byte 0 + tightly packed
  RGBA8, inside a zlib wrapper (`0x78 0x01`, Adler-32 over the raw
  filter+pixel stream), chunks IHDR/IDAT/IEND, all CRCs from
  `std_crypto.crc32`, byte-deterministic. No compressor.
- Stored-block output size: `raw = h*(w*4+1)`; `blocks = ceil(raw/65535)`;
  `stored_len = raw + blocks*5` (BFINAL/BTYPE=00 + LEN + NLEN per block);
  `zlib_len = 2 + stored_len + 4`; `total = 57 + zlib_len`. So output is
  `raw + 5*ceil(raw/65535) + 63` bytes. This is why a 1 MB Bluesky blob needs
  Task 5's fixed-Huffman + greedy LZ77 (`encodeCompressed`, workspace >= 65536).
- The existing `encode` stored path stays; Task 5 adds `WorkspaceTooSmall` and
  the compressed path without changing stored output.

### QR (`std_qr`) and every consumer

- `QrCode.modules: [29][29]u8` (`std_qr.zig:20`); `CELLS = 841` (`:23`);
  `cell(y,x) = y*29 + x`; `versionForLength` caps at `<=53` else 0 (TooLong)
  (`:29`); `dataCodewords` 19/34/55, `eccCodewords` 7/10/15, size `4v+17`
  (21/25/29); ECC L, one RS block per version. Penalty/scratch buffers:
  `data [841]` (`:444`), `base/reserved/best/cand [841]` (`:490-502`),
  `out_mods [29][29]` (`:522`), `run`/penalty buffers as currently sized.
- Consumers to grow in Task 6 (`[29][29]`/`841`/`53`/`1369`/`37`):
  - `sf/src/std_resident.zig`: `renderQrDib` copies `qr.modules` into
    `[29][29]` (`:290`); `QR_MAX_DIM=512`, `QR_DIB_MAX_BYTES=512*4*512`;
    `showQrWindow` encodes the URL into a `QrCode`.
  - `examples/z98/z98res/main.zig`: `QR_MAX_URL=53` (`:52`), `CELL_BUF=1369`
    (37x37, `:85`), `ROW_BUF=128` (`:86`), `QR_SCALE=4`; `writeQrBmp` uses
    `QrCode` + `renderCells`; `--self-test` pins the 53/54 vectors
    (`:1255-1267`) and the "longer than 53 bytes" message (`:456`).
  - `examples/z98/z98drop/drop.zig`: `QR_MAX_URL=53` (`:50`), `qrUrlFits`
    (`:642`). `examples/z98/z98drop/main.zig`: `QR_CELL_BUF=1369` (`:33`),
    `QR_ROW_BUF=160` (`:34`), `URL_BMP_ROW_BUF=256` (`:35`), `URL_CAP=200`
    (`:29`), `QR_SCALE=4`; `writeQrBmp` + `writeUrlBmp` text fallback.
  - `examples/z98/qrtool/main.zig`: `QR_MAX_CELLS=37` (`:35`),
    `QR_MAX_DIM=148`, `QR_MAX_MONO`, `QR_MAX_STRIDE=64`, `g_mono`, "max 53"
    strings (`:62/:66/:70`), `version=3 size=29 ... capacity=53`.
  - `examples/z98/qrtool/tests/qr_core_test.zig`: `[841]` cells (`:100`),
    17/18 32/33 53/54 boundary (`:75-95`).
  - `repro/mi_matrix/stdlib_qr_encode_xmod/main.zig`: `[29][29]` locals,
    `[841]` cells, 53/54 accept/reject.
  - `repro/mi_matrix/stdlib_qr_dib_xmod/main.zig`: `[29][29]` locals; short URL
    v2 (25), long URL v3 (29); scale 13 (481 px) bound.
- Task 6 target constants: `MAX_URL=134`, `MAX_MODULES=41`, `MAX_CELLS=1681`;
  `QrCode.modules [41][41]`; codeword buffers `[172]`; versions 4-6, sizes
  33/37/41; capacities **78/106/134**; v4 80 data/20 ECC (1 block), v5 108/26
  (1 block), v6 136/36 (2 blocks, 68/18 interleaved); alignment centers v4
  `{6,26}`, v5 `{6,30}`, v6 `{6,34}`. v1-v3 output stays byte-identical.

### URL-length facts vs. QR capacities

- IA item URL `https://archive.org/details/z98-image-<yyyymmdd>-<crc32hex>` =
  28 + 27 = **55 bytes** (fits v4/78). With the plan's 100-char identifier cap:
  28 + 100 = **<=128 bytes** (fits v6/134).
- Bluesky post URL `https://bsky.app/profile/<handle>/post/<rkey>` =
  25 + len(handle) + 6 + 13. Fits 134 for handle <= 90; else BMP fallback.
- Clip URL `http://<HOST>:<PORT>/clip?t=<token>` = 7 + host + 1 + port + 8 +
  token (e.g. 7+15+1+5+8+32 = **68 bytes**, fits v4/78). >134 -> BMP fallback.
- Capacities to enforce: v1 17, v2 32, v3 53, v4 **78**, v5 **106**, v6 **134**;
  135 -> `TooLong`.

---

## Step 6 — Service docs (exact endpoints/fields)

### Internet Archive S3-like API (ias3)

- PUT item/file: `https://s3.us.archive.org/<identifier>/<filename>`. Items map
  to buckets; a PUT creates the item.
- Simple auth: `Authorization: LOW <accesskey>:<secret>` over HTTPS.
- Create-on-PUT: `x-archive-auto-make-bucket: 1` (docs also show
  `x-amz-auto-make-bucket:1`).
- Metadata: `x-archive-meta-<name>: <value>` (or `x-amz-meta-...`); numeric
  prefixes (`x-archive-meta01-...`) for repeats; `--` -> `_`; UTF-8;
  `uri(...)` for unsafe bytes.
- `x-archive-queue-derive: 0` (skip derive); `x-archive-size-hint: <bytes>`;
  `x-archive-interactive-priority: 1` (express).
- `Expect: 100-continue` is explicitly recommended; `307 Location` redirects are
  common; `Range` is ignored for normal PUT.
- Overload: `503 SlowDown`; rate probe
  `GET https://s3.us.archive.org/?check_limit=1&accesskey=<key>&bucket=<bucket>`
  -> JSON `{bucket, accesskey, over_limit, detail}`, `over_limit` 0/1.
- Public/item URLs: `https://archive.org/details/<identifier>`,
  `https://archive.org/download/<identifier>/<filename>`.

### Bluesky AT Protocol (XRPC, PDS base `https://bsky.social/xrpc/`)

- `POST com.atproto.server.createSession` body `{identifier, password}`
  (app password) -> `{accessJwt, refreshJwt, handle, did, ...}`.
- `POST com.atproto.server.refreshSession` with `Authorization: Bearer
  <refreshJwt>` -> new `{accessJwt, refreshJwt, handle, did}`.
- `POST com.atproto.repo.uploadBlob` with `Authorization: Bearer <accessJwt>`,
  body `*/*` (raw image bytes, e.g. `Content-Type: image/png`) -> `{blob}`
  (blob ref `$type`/`ref.$link`/`mimeType`/`size`).
- `POST com.atproto.repo.createRecord` body
  `{repo, collection:"app.bsky.feed.post", record:{$type:"app.bsky.feed.post",
  text, createdAt, embed:{$type:"app.bsky.embed.images",
  images:[{alt, image:<blob>}]}}}` -> `{uri, cid}`; `uri` is
  `at://<did>/app.bsky.feed.post/<rkey>`.
- Web post URL: `https://bsky.app/profile/<handle-or-did>/post/<rkey>`.
- Plan pins: app-password session; blob <= 1,000,000 bytes;
  `createdAt` exactly `YYYY-MM-DDTHH:MM:SS.000Z`; ASCII 300-byte text cap;
  downscale/PNG retry; >134-char post URL -> BMP fallback.

### Google OAuth 2.0 device flow (TV/limited input)

- Device code: `POST https://oauth2.googleapis.com/device/code`,
  `Content-Type: application/x-www-form-urlencoded`, params `client_id`,
  `scope` (space-delimited). Response
  `{device_code, user_code, verification_url, expires_in, interval}`
  (example `user_code=GQVQ-JKEC`, `verification_url=https://www.google.com/device`,
  `expires_in=1800`, `interval=5`).
- Token poll: `POST https://oauth2.googleapis.com/token`, params `client_id`,
  `client_secret`, `device_code`,
  `grant_type=urn:ietf:params:oauth:grant-type:device_code`. Success
  `{access_token, expires_in, refresh_token, scope, token_type:"Bearer"}`.
- Poll errors: `authorization_pending` (HTTP 428), `slow_down` (HTTP 403; retry
  interval +5 s), `access_denied` (HTTP 403), `expired_token` (HTTP 400).
  Other: `invalid_client` 401, `invalid_grant` 400.
- Refresh: `POST https://oauth2.googleapis.com/token` with `client_id`,
  optional `client_secret`, `grant_type=refresh_token`, `refresh_token`.
- UI: `user_code` must fit 15 `W`; verification URL must fit 40 chars; value is
  case-sensitive. YouTube scope `https://www.googleapis.com/auth/youtube`.
- Plan pins: large `user_code` text, QR of the verification URL, session
  `refreshSession()` + paste-refresh-token fallback (device flow may be
  unavailable for the client type).

### YouTube resumable upload + quota

- Start: `POST https://www.googleapis.com/upload/youtube/v3/videos?uploadType=resumable&part=snippet,status`
  with `Authorization: Bearer`, `Content-Type: application/json; charset=UTF-8`,
  `X-Upload-Content-Length`, `X-Upload-Content-Type`, body = video resource
  (`snippet`, `status`). -> `200` + `Location: <session URI>`.
- Upload chunks: `PUT <session URI>` with `Authorization: Bearer`,
  `Content-Length`, `Content-Type`, `Content-Range: bytes <first>-<last>/<total>`;
  chunk size a multiple of 256 KiB except the last (plan pins **262144**).
- Status query: empty `PUT` with `Content-Length: 0`,
  `Content-Range: bytes */<total>`; `308 Resume Incomplete` + `Range:
  bytes=0-<last>` (or no `Range` if none), else final `200/201` with the video
  resource; expired session `404` -> restart. `5xx` (500/502/503/504) ->
  exponential backoff (honor `Retry-After`).
- Quota: `videos.insert` costs 1 in its own 100/day bucket; overall default
  10,000 units/day; resets midnight Pacific. `search.list` 100/day.

### ntfy (optional ingest hook)

- `POST https://ntfy.sh/<topic>` (PUT also), message as body.
- Headers: `Title`/`X-Title` (aliases `t`/`ti`), `Priority`/`X-Priority`
  (1-5 or names), `Tags`/`X-Tags`, optional `Click`/`Attach`/`Actions`/
  `Markdown`. Topic `[-_A-Za-z0-9]`, <=64 chars; topic acts as the password.
- Plan pins: optional only if configured, sent over the shared TLS helper.

---

## Step 7 — Credential-hygiene evidence and gates

Where secrets/state live (base dir = executable directory; the resident state
default is `C:\Z98`; existing `resident.ini`, `z98time.ini`, `z98time.st`,
`resident.log`, `drop.state`, `drop.log`, `crash.dmp`, `crash.log` all live
beside the executable):

- IA keys: `z98arch --set-key <access>:<secret>` -> `CredentialSlot`
  (`examples/z98/common/cred.zig`, Task 9B) persisted to `z98arch.cred`
  (CRC + rollback via `std_state`).
- Bluesky app password: `z98sky --set-app-password <handle>:<password>` ->
  `z98sky.cred`.
- YouTube: client id/secret via `z98up --set-client`; refresh token persisted
  in `z98up.cred`; access/JWT tokens are memory-only; resumable session URI,
  confirmed-bytes lo/hi, and file identity (size + CRC) live in `z98up.state`
  (no secrets, still redacted).
- Crash state: `crash.dmp` (core) and `crash.log` (backtrace) written by the
  `z98res` trap handler (`examples/z98/z98res/main.zig:305-311`), plus
  `resident.log`. `installCrashRedaction()` (Task 9B) must be called before any
  credential load in `z98res` and every publish app; `redactCrashState(text)`
  scrubs known secret substrings; access tokens never touch logs/state.

`--forget` paths (each removes the file and zeroes the in-memory slot; Task 9B
`forget(slot, path)` uses `std_file.remove` + slot wipe):

- `z98arch --forget` -> remove `z98arch.cred`.
- `z98sky --forget` -> remove `z98sky.cred`.
- `z98up --forget` -> remove `z98up.cred` and `z98up.state` (refresh token +
  resumable session/confirmed bytes).
- `z98clip` has no persisted credential (per-run token/config), so no
  `--forget`; any optional ntfy token in config is cleared by editing/removing
  the config entry.

CI grep gate (created in Task 15 as `scripts/check_credential_hygiene.sh`):
scan only `examples/z98` app sources/logs/crash state (exclude
`examples/P5-*.txt`, plans, and specs). Forbid committed-secret patterns
(e.g. `AKIA[0-9A-Z]{16}`, long inline `Bearer ...`, literal `secret_key`/
`app_password`/`refresh_token` assignments) and the Bilibili/upos surface:
`X-Upos-Auth`, `std_cookies`, `WBI`, `bili_jct`, `SESSDATA`, `qrcode_key`,
`Bilibili`, `upos`; expect clean. Matching must be case-sensitive (or exclude
`examples/z98/z9play`), because case-insensitive `WBI` false-positives on
`wBitsPerSample` in `z9play`.

Step 7 probe at base `00518baf`:
- Case-sensitive Bilibili/upos grep over `examples/z98` (`*.zig/*.sh/*.md`):
  **0 matches** (log `/tmp/p5m4c_preflight/bili_gate_probe.log`).
- Committed-secret pattern probe over the same set: **0 matches**.

---

## Step 8 — GO/NO-GO

**GO.** Every required API is expressible in Z98 with the v170 stdlib plus the
planned Task 1-8 extensions:

- HTTP PUT + caller headers + `Expect: 100-continue` + interim `100` + `308`
  handling: add to `std_http` (Task 1). No compiler change.
- Shared TLS/root-CA/time transport: factor the proven z98wall `RealFactory`
  path into `examples/z98/common/tls_http.zig` (Task 9A).
- 64-bit offsets: already i64 on both targets; keep lo/hi in state, combine to
  i64 in locals (Tasks 2/7/12).
- JSON writer, ISO8601, fixed-Huffman PNG, QR v4-v6, clipboard getter: all
  planned, no missing primitive.

No STOP condition was reached: seed v170 matches exactly, all listed tiers and
32 HTTP/TLS/JSON/PNG fixtures pass, both known defects reproduce exactly, and
the service APIs reduce to HTTPS + HTTP/1.1 + JSON + DEFLATE/PNG + QR + Win32
clipboard. The three tracked concerns above (interim-1xx parser loop; IA
`307`/`308` redirect handling; 32-bit `usize` limit on IA single-PUT length)
must be closed in Task 1/7/10 and are not compiler blockers.
