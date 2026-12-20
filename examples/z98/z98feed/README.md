> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# z98feed — feed store and refresh service (Task A3)

`z98feed` refreshes RSS 2.0 and Atom feeds into a local CRC-guarded store and
hosts the hourly resident refresh task. The reader/store opens locally with no
network access; refresh is a separate process-per-run worker. Task A4 adds the
interactive reader UI over this store.

The app consumes the frozen seed v183 (P5M5 post-audit stdlib batch) stdlib (`std_rss`, `std_http`, `std_time`,
`std_state`, `std_resident`, `std_tls`/`std_x509`) and shared app modules
(`common/tls_http.zig`, `common/plain_http.zig`, `common/cred.zig`,
`common/mock_http.zig`, `common/ini.zig`, `common/tofu_pins.zig`) plus the new
`common/store_big.zig` store layer. It makes no stdlib/seed edits.

## CLI

```
z98feed --refresh [--feed N] [--quiet]
z98feed --resident
z98feed ui
```

- `ui` launches the 100×40 interactive reader on Windows (the recorded native
  driver covers the same production `ui.zig`/`app.zig` code; on non-Windows
  hosts `z98feed ui` exits 2 with `ui requires Windows`).
- `--refresh` refreshes all configured feeds, or only feed index `N`.
- `--quiet` suppresses normal stdout progress; failures still go to stderr.
- `--resident` registers the hourly `std_resident` task (timer id 0, 3600000 ms)
  and spawns `z98feed.exe --refresh` (`spawn_detached`, singleton) for each
  timer tick. The task only spawns the worker; it contains no UI or wire
  parsing. Spawn/timer events append `feed timer 3600000` / `feed spawn <pid>`
  lines to `resident.log` beside the executable.
- Default store directory is the executable directory (`moduleBase`, or `.`
  when no module path is available): `feeds.ini`, `feedNNN.dat`, `refresh.state`,
  `known_hosts.ini`, `z98feed.cred`, `resident.log`.

Exit codes (same R17 mapping as `z98dav`):

| Code | Meaning |
| ---: | :--- |
| 0 | success (all selected feeds refreshed, or none configured) |
| 1 | local/store/transfer failure (feeds/state/cache I/O, corrupt local store) |
| 2 | bad arguments/path (unknown flag, bad `--feed`, out-of-range feed) |
| 3 | auth/transport/HTTP failure (DNS/TCP/TLS/timeout/redirect/non-2xx) |
| 4 | partial/rejected (at least one feed succeeded and another failed, or malformed feed rejected) |

## `feeds.ini` (`common/store_big.zig` frame)

The whole body is stored through `common/store_big.zig` (`MAX_BIG_BYTES =
65536`, identical `std_state` text frame: body + `[crc32]\nhash=0x<8hex>\n`).
Sections are contiguous from 0, max 64:

```ini
[feed.0]
id=<feed-id>
url=<raw URL>
title=<raw UTF-8 title>
```

- Values are raw UTF-8 with no literal LF/CR; invalid UTF-8 or newline is
  rejected. Duplicate URLs are rejected on both add and load.
- `id` is generated when adding a feed as FNV-1a-64 of the URL bytes, lowercase
  16-hex. It is stable across renumbering.
- Removing feed N renumbers later sections and shifts the `feed(N+1)` cache set
  (`.dat` plus `.tp`/`.bk` siblings) down to feedN, removing the old last cache
  set, in a rollback transaction with snapshots; `refresh.state` entries are
  renumbered in the same transaction. A cache backup read failure aborts before
  any mutation, restore/rollback failures propagate (fault-injectable via
  `store.removeFeedWithIo`), and overflowing decimal feed indices in
  `feeds.ini`/`refresh.state` are rejected as malformed without overflow traps.

## Per-feed cache `feedNNN.dat` (NNN = 3 digits)

Stored through `common/store_big.zig` as a CRC-guarded frame. The body is LF
TSV, one line per item, in fetch order:

```
id<TAB>published_unix<TAB>flags<TAB>title<TAB>link<TAB>summary<LF>
```

- `id`: `guid` if non-empty, else `link` if non-empty, else FNV-1a-64 over
  `(title ++ 0x00 ++ published_raw)` rendered lowercase 16-hex.
- `published_unix`: signed decimal from `std_rss`; `-1` when absent. It is
  never used as fetch age or eviction order.
- `flags`: decimal; bit 0 = read (`1` read, `0` unread). Marking read/unread
  changes the flag in place, preserving the item line position.
- Missing summary is the empty field. Fields escape `\\`, `\t`, `\n`, `\r`
  and any other byte `<0x20` or `0x7F` as `\xHH` (lowercase hex); bytes
  >=0x80 remain raw UTF-8.
- Refresh deduplicates by `id`: an existing item is updated in place at its
  original line position and keeps its read flag; new items append with flags
  0.
- Per-feed cap is 200 items. Eviction policy is read-first, then unread,
  ascending line index. The same policy fits an encoded cache body to
  `MAX_BIG_BYTES` (never truncates a field; oversized items are evicted /
  skipped by the policy).
- Global resident cache budget is 512 KiB (`524288` bytes), counted over the
  complete cache frame bytes (`body + 24`). After each successful feed refresh
  the store enforces the global budget with the same read-first then unread,
  ascending feed index then line index eviction, persisting changed victim
  caches through `store_big` CRC rollback.

## `refresh.state`

Stored through `std_state` (CRC wrapper, 4096-byte cap). Body keys are ordered:

```
version=1
last_attempt_unix=<unix>
last_success_unix=<unix>
feed.<N>.last_status=<token>
feed.<N>.failures=<count>
```

`last_status` tokens: `ok`, `transport`, `http`, `auth`, `malformed`, `store`
(empty before first refresh). `failures` is the consecutive failure count
(reset to 0 on success). `last_attempt_unix` updates on every run;
`last_success_unix` updates only when every selected feed succeeds. A malformed
feed or network/HTTP failure retains the previous cache file untouched and
records the error status/failure count.

## Fetch policy, auth, TLS

- `std_rss` streaming parser consumes the HTTP response body; recorded raw
  HTTP/1.1 bytes are replayed through `common/mock_http.zig` in tests.
- Redirects follow `std_http` `httpRequestRedirectOver` with `max_hops=5`,
  same-host pinning (`allow_host_suffix=""`) and HTTPS-downgrade refusal;
  auth headers are only forwarded under that pin.
- Request headers: optional `Authorization: Basic ...` from credentials, then
  `User-Agent: z98feed/1.0`, `Accept: application/rss+xml,
  application/atom+xml, application/xml, text/xml, */*`.
- Credentials: `z98feed.cred` beside the executable (override with
  `Z98FEED_CRED`), either a `common/cred.zig` state slot or plain INI:
  `[feed] user=<user> pass=<pass>`. Missing file means unauthenticated public
  refresh. Secret bytes are registered with `cred.installCrashRedaction()` and
  wiped after auth construction; the stack auth copy is wiped on every exit
  path (`defer`), and the work arena is zeroed before every reset so
  Authorization/request-buffer bytes do not remain in freed/reset memory. They
  are never written to stdout, stderr, state, cache, or logs.
- HTTPS uses `common/tls_http` with TOFU pin persistence in `known_hosts.ini`
  beside the executable and root-CA loading via `std_rootca` (same policy as
  `z98dav`); fingerprint mismatch refuses the connection.
- Connect timeout is capped at 10 s (`CONNECT_TIMEOUT_MS`) for both plain
  HTTP (`common/plain_http.zig` `openTimed`) and TLS
  (`common/tls_http.zig` `openTransportUrlTlsTimed`); total per-feed request
  deadline is 30 s (`TOTAL_TIMEOUT_MS`) shared across redirect hops. Every
  blocking connect/read/write wait receives the remaining total budget (or the
  10 s connect cap when smaller), and the deadline is rechecked immediately
  after `net.resolve`, so the deadline is hard rather than a pre-call check;
  redirect cap 5. Blocking OS DNS resolution (`net.resolve` /
  `gethostbyname`) itself is documented as outside the 30 s hard budget (no
  async DNS redesign, operator PE1-017 ruling).

## Reader UI (Windows GUI, 100×40)

`z98feed ui` opens the interactive list + preview reader over the A3 store. It
opens the local store instantly; refresh stays a process-per-run background
worker.

### Layout and exact rows

- Row 0: feed tabs (`[0 All]`, `[1..9]` first nine feeds; `*` marks unread).
  Feeds beyond nine are reachable only through the All tab and Feed column;
  `Ctrl+F` feed picker is rejected.
- Row 1: table headers `Date` (6), `Title` (70), `Feed` (12), `Flag` (2);
  rows 2–13 are the virtual item table, unread marker `•`, selection inverted.
- Row 14: separator; becomes the inline `T_ATTENTION` error row or live
  `Search: <text>` row.
- Rows 15–37: `std_ui` pager article preview (23 rows, scroll mode default)
  rendered from the item title/meta plus HTML/XHTML description through
  `std_html` + `std_flow`. Empty store shows exact
  `"No items. Ctrl+R to refresh."`.
- Row 38: `N feeds • M unread • refreshed <age>`; while refreshing, a
  `std_ui` progress model replaces the status row with progress/percentage.
- Row 39 exact:
  `"[Enter] read [n/p] unread [r] mark [o] QR to phone [Ctrl+R] refresh [F1] keys"`.

### Keys and modals

| Key | Action |
| --- | --- |
| `Up/Down` or `j/k`, `Home/End/PgUp/PgDn` | move item selection |
| `Enter` | mark current item read and focus article pager |
| `Esc` | hierarchy: modal → search → refresh cancel → inline error → pager→list |
| `Space/PgDn/PgUp/Home/End` | pager scroll (scroll mode default) |
| `n` / `p` | next / previous unread with wrap |
| `r` / `R` | mark item read / confirm mark-all-read (count + warning) |
| `o` | QR article URL via `std_resident.showQrWindow`/`pollQrWindow` + `common/qr_bmp` fallback; caption is the article URL |
| `Ctrl+C` | copy article URL via the `common/ui_gfx` clipboard backend; failure is inline attention |
| `Ctrl+R` | start background refresh and show progress/cancel in row 38; Esc cancels |
| `a` / `d` | Add Feed modal (URL/Title) / destructive remove-feed confirm (item count + warning) |
| `/` | live title search (case-insensitive, filters while typing) |
| `Ctrl+0` / `Ctrl+1..9` | All tab / first nine feed tabs |
| `Ctrl+T` | cycle theme and mark all cells dirty |
| `F1` | focus-trapped key map + colour legend modal |

Mark-read, add, and remove actions persist through the A3 store
(`store.markRead`/`addFeed`/`removeFeed`). After add/remove the reader
reloads feeds/caches. `Ctrl+C`/`o` act on the selected item's article URL.
Reader resident item cache is capped at 512 KiB (compactly copied titles/links/
summaries + rows in the 512 KiB cache arena); preview layout is measured at
≤20 ms on the recorded fixture and the fixed app peak is below 3 MiB.

## `common/store_big.zig`

- `MAX_BIG_BYTES = 65536`; identical `std_state` text frame format.
- `.tp`/`.bk` siblings **replace the final extension** (`feeds.ini` ->
  `feeds.tp`/`feeds.bk`; `feed000.dat` -> `feed000.tp`/`feed000.bk`).
- `StoreError = error{OutOfMemory, TooLarge, ReadFailed, WriteFailed,
  CrcMismatch, RenameFailed}`; `writeBig(path, body)`,
  `readBig(arena, path)`.
- `TooLarge` is a hard reject before any file creation when `body.len >
  MAX_BIG_BYTES`. Read is bounded to `MAX_BIG_BYTES + 32` bytes and rejects
  larger files/large bodies.
- Write sequence: write `.tp`, close, reread `.tp` and verify CRC, remove stale
  `.bk`, rename current -> `.bk`, rename `.tp` -> current; on commit failure
  rename `.bk` back to current. `writeBigWith` and `store.removeFeedWithIo`
  accept injectable `std_state.StateIo` seams for CRC/rollback fault-injection
  tests.

## Kit and operator gate

The P5 kit generator (`scripts/win32_cross/prepare_p5_all_kit.sh`) emits
`prebuilt/z98feed/z98feed.exe` plus source variants
`z98feed_{owc,mingw,msvc}_{crt,nocrt}` linking
`kernel32/wsock32/user32/gdi32/shell32/advapi32`. `tests/tier_feed.sh` is the
recorded gate. Real Win98/OWC/MSVC builds, interactive window/QR/clipboard
behavior, and live feed/TLS servers remain the operator gate; Wine/Xvfb is
evidence only.

## Tier / verification

```
ZIG=/tmp/a0_seed/zig1_5_clean OUT=/tmp/p5m5_a3_feed \
  sh examples/z98/z98feed/tests/tier_feed.sh
```

The tier builds `feed_test.zig`, `reader_test.zig` (fast + safe), and `main.zig`
with the frozen seed v183 (P5M5 post-audit stdlib batch), runs recorded RSS/Atom/malformed/500/401/redirect
fixtures, store CRC/rollback fault injection, add/remove renumber+rename with
cache sibling shift and transactional rollback/overflow/auth-wipe tests,
escaping/id/dedupe/read persistence, per-feed 200 + 64 KiB and global 512 KiB
eviction metrics, service timer/spawn log, built CLI exit/redaction checks, the
A4 reader token-grid/replay/event suite (HTML/XHTML preview, unread/search/
mark-read, add/remove/confirm, refresh progress/cancel, QR/clipboard mocks,
F1/Ctrl+T/Esc, empty/error, pager boundaries/orphan) with fast/safe semantic
goldens and preview/cache/peak metrics, and the guarded no-CRT Win9x
cross-build/import gate when MinGW is present. Fixture provenance is in
`examples/z98/z98feed/tests/fixtures/README.md`.
