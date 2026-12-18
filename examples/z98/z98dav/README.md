# z98dav — WebDAV CLI (P5M5 Task A1)

`z98dav` is the scriptable CLI face of the P5M5 `z98dav` app. It is app-only
code over the frozen `std_dav` protocol library (no stdlib/seed edits, no
wire parsing in the app). Listings and transfers stream; local 8.3 destination
names and collision suffixes come from `std_path83`.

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
  is added.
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

## Build and recorded tier

```sh
ZIG=/tmp/a0_seed/zig1_5_clean OUT=/tmp/p5m5_a1_dav \
  sh examples/z98/z98dav/tests/tier_dav.sh
```

The tier builds `z98dav` and `tests/dav_test.zig` with the frozen v182 seed
compiler, runs the recorded `mock_http` + fixtures driver (args/exit codes,
Basic auth/password redaction, directory URL redirect, listing/GET/PUT/MKCOL/
DELETE/MOVE, streaming, traversal/percent-encoded href, 8.3 collision names,
401/412, missing creds, tty-only progress, 1000-entry performance/memory
metrics), checks the built CLI's error/redaction paths, and runs the guarded
no-CRT Win9x cross-build (PE32 i386, `EXTRA_LIBS="-lwsock32"`) plus the
closed-world import gate when MinGW is available. No live network is used.
