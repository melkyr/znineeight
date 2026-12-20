> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# z98dav — WebDAV CLI and dual-pane commander (P5M5 Tasks A1/A2)

`z98dav` provides the scriptable CLI face and the 100×40 Windows dual-pane
commander of the P5M5 `z98dav` app. It is app-only code over the frozen
`std_dav` protocol library and `std_ui` widgets (no stdlib/seed edits, no wire
parsing in the app). Listings and transfers stream; local 8.3 destination names
and collision suffixes come from `std_path83`.

Launch the commander on Windows with `z98dav ui`; `z98dav <sub>` runs the CLI
documented below.

## Usage

```text
z98dav <sub> [flags] args
  ls <remote> [--depth N]
  get <remote> <local>
  put <local> <remote>
  rm <remote>
  mkdir <remote>
  move [--overwrite] <src-remote> <dst-remote>

flags: --url URL  --cred FILE  --depth N  --overwrite
env:   Z98DAV_URL  Z98DAV_CRED
```

- `--url` is the WebDAV base URL (`http://` or `https://`); `--base` is not
  accepted.
- `--cred FILE` selects an INI credential file. Precedence is
  `--cred` > `Z98DAV_CRED` > default `z98dav.cred` beside the executable.
- URL precedence is `--url` > `Z98DAV_URL` > `[dav] url` in the credential
  file.
- `--depth N` supports only `N=1` (`std_dav` v1 PROPFIND Depth: 1); any other
  value is a usage error. `--recursive` is not supported and is a usage error.
- `--overwrite` sets MOVE `Overwrite: T` (default `F`).
- `<remote>` parameters are relative to `--url` and are joined with a single
  slash and percent-encoded by `std_dav`; leading `/`, `..`, backslashes,
  drive prefixes, and control bytes are rejected (`InvalidPath`, exit 2).
- `get` destinations are sanitized/reserved through
  `std_path83.reserveUnique(dir, base)`; `std_path83` joins with `\` and
  uppercases/truncates to 8.3, allocating `~N` on collisions (for example
  `B_C.TXT` -> `B_C~1.TXT`, and `MY_FILE.TXT` -> `MY_FIL~1.TXT` per the frozen
  path83 truncation rule). A local path with a directory component uses that
  directory token and its basename; an existing directory (or trailing `/`)
  uses the remote basename; a bare token is treated as the destination
  directory token. Directory/recursive downloads are unsupported.
- `put` requires an existing regular local file (directories and missing
  files are rejected before any request).
- `ls` writes one stdout line per entry: `"name\tsize\tdate"`. `date` is the
  server's `getlastmodified` text (validated with the shared RFC 1123 parser;
  empty when absent). Errors go to stderr; progress is written to stderr only
  when stderr is a tty.

## Dual-pane commander (Windows GUI)

`z98dav ui` launches the 100×40 dual-pane commander (the Windows build uses
`std_gfx`/`common/ui_gfx`; on non-Windows hosts the command exits 2 and the
recorded headless driver covers the same production `ui.zig`/`app.zig`/
`queue.zig` code). Local root defaults to the current directory; the remote
pane starts disconnected and is connected through the F9 modal.

### Layout and exact rows

- Row 0: local and remote roots (active pane highlighted).
- Row 1: `Name` / `Size` / `Date` headers; rows 2–31: two 49-column table
  panes with a one-column gutter and virtual scrolling (`..` + 1008-entry cap).
- Row 32: separator; turns into an inline `T_ATTENTION` error row on failures.
- Rows 33–37: virtual transfer queue, 5 visible rows.
- Row 38 exact: `"N active · N done · N queued   RATE   host · state"`
  (`RATE` from a rolling 5 s progress window; `host` is the connected base
  host or `-`; state `connected`/`disconnected`).
- Row 39 exact:
  `"[Tab] pane [F5] copy [F6] move [F7] mkdir [F8] del [F9] connect [F10] quit"`.

### Keys and modals

| Key | Action |
| --- | --- |
| `Tab` | switch active pane |
| `Up/Down/j/k/Home/End/PgUp/PgDn` | move selection; with queue expanded moves queue selection |
| `Ins` | toggle mark on current row then advance |
| `Ctrl+A` | mark all visible real rows in the active pane |
| `F5` / `F6` | copy / move marked set (else current row) to the other pane |
| `F7` | mkdir prompt (local directory or remote MKCOL) |
| `F8` | delete destructive confirm (count, names, irreversible warning in `T_ATTENTION`) |
| `F2` | rename prompt (`MOVE` for remote, local rename) |
| `F9` | Connect modal: URL/User/Password(masked)/Remember/Connect/Disconnect/Cancel; validates `http://` or `https://`; Remember writes `[dav]` credentials through `common/cred.zig`; Disconnect clears the remote pane |
| `Enter` | enter directory; on a remote file downloads to the local pane current directory and selects it (no shell-open) |
| `Ctrl+L` / `Ctrl+R` | local / remote root prompt (remote rejects traversal) |
| `Ctrl+Q` | expand / collapse queue only (never quit) |
| `c` / `r` | cancel selected transfer / retry selected failed transfer |
| `F1` | focus-trapped key map + colour legend modal |
| `Ctrl+T` | cycle theme and mark all cells dirty |
| `Esc` | hierarchy: modal → queue collapse → clear inline error → parent directory |
| `F10` | quit; with active/queued transfers opens count + `Cancel`/`Abort and quit` confirm |

### Queue, conflict, and safety semantics

- **Serialized execution:** one active blocking transfer at a time, remaining
  transfers wait as queued; display order is active, queued, failed, done.
- **Cooperative cancellation / timeout:** `RequestSource`/`ResponseSink`
  callbacks check the cancel flag and a 120 s per-transfer idle timeout; a
  cancelled/timed-out download removes its partial local file. Failures remain
  in the queue with a `DavError` name reason (for example `AuthRequired`,
  `BadResponse`, `Conflict`, `HttpFailed`) and are retryable with `r`.
- **Conflict modal:** side-by-side source/target size + date with
  `Overwrite`, `Skip`, `Rename`, `Cancel`, and `Apply to all` (applies the next
  policy choice to the current batch only). Rename uses `name~1.ext`
  (`name~2.ext`, ...); local destination names still pass through
  `std_path83.sanitizeFilename` (and local writes stay inside the local root;
  remote traversal display names are re-encoded on request and written to
  sanitized in-root names).
- **Memory/perf:** `PaneList` (display/href/local-name fixed pools + table
  metadata) is 64,320 B (≤64 KiB), `queue.Queue` is 53,160 B (≤64 KiB), fixed
  app state peak is ≈260 KB (<3 MiB); the 1000-entry listing loads within the
  ≤300 ms budget.
- **Credentials:** the Connect modal masks password cells as `*`, never paints
  or logs the raw password, registers redaction through `common/cred.zig`, and
  disconnect clears URL/auth/host and the remote pane (transports are opened
  per request by `std_dav`, so no persistent connection remains).

## Credential file

`--cred` (or `Z98DAV_CRED`, or `z98dav.cred` beside the executable) is loaded
through `common/cred.zig` (CRC-framed state body) with a plain-INI fallback:

```ini
[dav]
url = https://nas.example/remote.php/dav/files/me/
user = alice
pass = app-password
```

Credentials are required: missing file/unreadable file/missing user or pass
exits 3. The password and Basic authorization value are never printed or
included in errors or progress; crash backtraces redact registered credential
slots through `common/cred.zig`. Basic auth is constructed with
`std_http.basicAuthValue`; `std_dav` attaches it only to original-base-host
requests and refuses cross-host/HTTPS-downgrade redirects.

## Transport / TLS policy

- `http://` uses `common/plain_http.zig` with explicit connect/read/write
  timeouts.
- `https://` uses the shared `common/tls_http.zig` TLS 1.2/1.3 configuration
  (M1 time gate via `std_rootca.timeGate`, optional root store load, TOFU trust
  mode) and `common/tofu_pins.zig` pins in `known_hosts.ini` (relative to the
  current working directory). First contact pins `(host, port)`; fingerprint
  mismatch is a hard block; an expired pin is refreshed. No new Win32 surface
  is added. TLS connections reuse the module's single bounded `Conn` slot
  (released on close/error) rather than leaking ~33 KiB per open in the caller
  arena; one active connection lifetime covers the full request. The timed open
  paths recheck the total deadline immediately after `net.resolve`; blocking OS
  DNS resolution (`net.resolve`/`gethostbyname`) is documented as outside the
  30 s hard budget (no async DNS redesign, operator PE1-017 ruling).
- `std_dav` enforces the redirect policy (cap 5, GET/HEAD/PROPFIND only,
  same-host, HTTPS latch, no downgrade); non-followable method redirects such
  as PUT/MOVE are denied.

## Exit codes

| code | meaning |
| ---: | --- |
| 0 | success |
| 1 | local/transfer failure (local file open/read/write, out of memory) |
| 2 | bad arguments or path (usage, `--recursive`, bad URL, invalid remote/local path, missing/non-regular put source, unsupported directory get) |
| 3 | auth/transport/HTTP status (missing credentials, 401, connect/TLS/redirect/internal HTTP failure, 4xx/5xx response) |
| 4 | partial/rejected (409/412 conflict, partial listing/GET/PUT after output/bytes, entry cap) |

## Streaming and memory

`get` streams the 2xx response body through `std_dav.getToSink` into the local
file; a failed/partial GET removes the destination file. `put` streams the
local file through `std_dav.putFromSource` using a bounded request source.
`ls` streams multistatus entries through the `std_dav` entry sink; no whole
listing is buffered. Fixed app state is <1 MiB; a 1000-entry listing measures
≈33 KiB of arena/GPA high-water (≤64 KiB listing budget, <1 MiB app peak).

## Kit and operator gate

The P5 kit generator (`scripts/win32_cross/prepare_p5_all_kit.sh`) emits
`prebuilt/z98dav/z98dav.exe` plus source variants
`z98dav_{owc,mingw,msvc}_{crt,nocrt}` linking
`kernel32/wsock32/user32/gdi32`. `tests/tier_dav.sh` is the recorded gate.
Real Win98/OWC/MSVC builds, interactive window pixels, and live NAS/WebDAV/TLS
servers remain the operator gate; Wine/Xvfb is evidence only.

## Build and recorded tier

```sh
ZIG=/tmp/a0_seed/zig1_5_clean OUT=/tmp/p5m5_a2_dav \
  sh examples/z98/z98dav/tests/tier_dav.sh
```

The tier builds `z98dav` and the two recorded drivers with the frozen seed v183 (P5M5 post-audit stdlib batch)
compiler. `tests/dav_test.zig` runs the A1 CLI/mock-Http driver (args/exit
codes, Basic auth/password redaction, directory URL redirect, listing/GET/PUT/
MKCOL/DELETE/MOVE, streaming, traversal/percent-encoded href, 8.3 collision
names, 401/412, missing creds, tty-only progress, 1000-entry performance/memory
metrics) and checks the built native CLI's error/redaction paths.
`tests/commander_test.zig` runs the A2 dual-pane driver in both `-ffast` and
`-fsafe` against replaced-response fixtures with no live socket/DNS/TLS:
layout/headers/row38/row39, every key/modal/conflict path, queue serialization/
cancel/retry/idle-timeout/rolling-throughput, traversal containment, empty/
error states, listing/queue/peak metrics, and byte-identical semantic
token-grid goldens in `tests/fixtures/golden/` (`main`/`help` `.screen`/
`.tokens`). The guarded no-CRT Win9x cross-build uses
`EXTRA_LIBS="-lwsock32 -luser32 -lgdi32"` for the GUI-capable production entry
and the closed-world import gate passes when MinGW is available. No live
network is used.
