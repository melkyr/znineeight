> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# tls_demo — HTTPS GET/POST over `std_net` + `std_tls` (Phase 1 M4/M5)

`tls_demo` is a Z98 program that fetches an HTTPS URL through
`std_http.httpGetOver` (GET) or sends a file body through
`std_http.httpPostOver` (POST) using a transport built on `std_net` TCP and the
sans-I/O `std_tls` TLS 1.2/1.3 client. The session offers TLS 1.3 first and
falls back to TLS 1.2 when the server selects it. Server certificates are
validated against the pinned `ca_store.bin` trust store (M3) with the
driver-supplied wall clock. It runs on Linux and builds as a `-osw` Win9x
(no-CRT) executable.

```
tls_demo [--pq] [--aes256] [url] [store] [clock_override_unix]
tls_demo --post <url> --body <file> [--content-type <ct>] [--accept <a>]
         [--store <path>] [--clock <unix>] [--pq] [--aes256]
```

The positional form remains the GET path, unchanged. The `--post` form sends a
file body and keeps the same certificate validation and resource line. The two
new flags default off, are combinable, and leave the default ClientHello wire
image unchanged when absent.

- `url` — default `https://www.google.com/`.
- `store` — default `ca_store.bin`; if that file is not in the current
  directory the demo falls back to
  `examples/z98/demo/tls_demo/ca_store.bin` (tree-relative).
- `clock_override_unix` — optional seconds-since-epoch. Use it on a Win9x
  machine with a dead/incorrect RTC. Without it the demo reads
  `std_time.wallClockUnix()`; an implausible system clock fails cleanly as
  `cert: time`.
- `--post` — selects POST mode; the URL follows immediately.
- `--body` — file read into the demo arena. The body is capped at 1 MiB; a
  larger or unreadable file fails as `tls: BadArgs`.
- `--content-type`, `--accept` — optional POST request headers. An empty value
  omits that header.
- `--store`, `--clock` — POST-mode equivalents of the positional `store` and
  `clock_override_unix`.
- `--pq` — set `TlsConfig.offer_pq=true`: offer the RFC 10024 hybrid groups
  (`X25519MLKEM768`, `SecP256R1MLKEM768`) and PQ signature schemes. Works in
  both GET and POST modes.
- `--aes256` — set `TlsConfig.offer_aes256=true`: also offer
  `TLS_AES_256_GCM_SHA384`. Works in both GET and POST modes.

Only HTTPS URLs are accepted. Neither GET nor POST follows HTTP redirects
(`301`/`302` are returned as-is), supports custom headers beyond the POST
`Content-Type`/`Accept` above, or decompresses gzip, so the URL must return the
response directly. Buffered response bodies are capped at 1 MiB. The demo uses
`httpGetOver`/`httpPostOver`; the streaming POST variant
(`httpPostStreamOver`, exercised by `z9git`) is not used here.

## TLS 1.3 notes

- Default suites: `TLS_AES_128_GCM_SHA256` (`0x1301`) and
  `TLS_CHACHA20_POLY1305_SHA256` (`0x1303`), with an x25519 key_share.
  `--aes256` adds `TLS_AES_256_GCM_SHA384` (`0x1302`); `--pq` adds the RFC
  10024 hybrid groups and PQ signature offers. No PSK/resumption, 0-RTT, or
  HelloRetryRequest by default; a key_share the server cannot satisfy without
  HRR fails as `tls: UnsupportedGroup`.
- Server auth: chain/hostname validation is unchanged (`std_x509`).
  CertificateVerify accepts ECDSA P-256/SHA-256, P-384/SHA-384, or RSA-PSS
  SHA-256/SHA-384. PKCS#1 v1.5 CertificateVerify is rejected (RFC 8446
  §4.4.3) as `tls: HandshakeFailed`.
- Key update: not implemented. A post-handshake `KeyUpdate` closes the
  session as `tls: Closed`; `NewSessionTicket` is ignored. Reconnect to rekey.
- TLS 1.2 remains available in the same client; the tier keeps a local
  `-tls1_2` fallback case green.

## Build and run (Linux)

From the repository root, using a seed-built compiler whose sibling `lib/`
carries `std_tls.zig`, `std_http.zig`, and the rest of the std modules:

```bash
mkdir -p /tmp/tls_demo
/path/to/zig1_5_clean -fsafe -o /tmp/tls_demo examples/z98/demo/tls_demo/main.zig
sh /tmp/tls_demo/build_target.sh linux /tmp/tls_demo/tls_demo

/tmp/tls_demo/tls_demo \
  https://www.google.com/ \
  examples/z98/demo/tls_demo/ca_store.bin
```

To use the default store lookup, copy the asset next to the executable and run
from that directory:

```bash
cp examples/z98/demo/tls_demo/ca_store.bin /tmp/tls_demo/
cd /tmp/tls_demo && ./tls_demo https://example.com/
```

## Build and run (Win9x, `-osw`)

```bash
mkdir -p /tmp/tls_demo_win
/path/to/zig1_5_clean -fsafe -osw -o /tmp/tls_demo_win \
  examples/z98/demo/tls_demo/main.zig
sh /tmp/tls_demo_win/build_target.sh mingw /tmp/tls_demo_win/tls_demo.exe
```

Copy `tls_demo.exe` and `ca_store.bin` to the Win9x machine and run:

```bat
tls_demo.exe https://example.com/ ca_store.bin
tls_demo.exe --post https://example.com/upload --body payload.bin --store ca_store.bin
```

The system clock is the default. Only when the RTC is dead, pass a current
seconds-since-epoch value as the trailing GET argument or via `--clock`.

The executable imports only `KERNEL32.DLL` and `WSOCK32.DLL` (no CRT/msvcrt)
and passes `scripts/win32_cross/check_win9x_imports.sh 9x`. Win95 needs the
Winsock 2 update installed (Win98/ME ship it). The demo only needs an existing
TCP stack; the WireGuard userspace stack is a later milestone.

## Output

On success:

```
status=200
<first 4096 bytes of the response body>
tls_demo ok status=200 bytes=90582 arena_peak=231301 rss_peak=3112 cpu_ms=1750
tls_group=classical
tls_fallback=false
```

- `status` — HTTP status parsed by `std_http`.
- body — at most the first 4096 bytes; a trailing newline is added if the body
  does not end with one.
- `bytes` — full fetched body length (the `std_http` cap is 1 MiB).
- `arena_peak` — bytes allocated from the demo's 4 MiB `std_arena` (the arena is
  never reset, so used == peak).
- `rss_peak` — Linux `VmHWM` from `/proc/self/status`, in KiB. `0` on Windows.
- `cpu_ms` — user+system CPU ms from `/proc/self/stat` fields 14/15 (Linux
  `CLK_TCK` is 100 on the supported hosts), measured after the fetch. `0` on
  Windows.
- `tls_group` — stable name from the frozen TLS API
  (`std_tls.TlsSession.peer_group`): `x25519mlkem768`,
  `secp256r1mlkem768`, or `classical`.
- `tls_fallback` — `true` when `--pq` was passed but the server selected a
  classical group (`std_tls.fallbackUsed()`), else `false`. It is never true
  without `--pq`.

The two `tls_*` lines contain no secrets or key material and are printed after
every successful handshake (including the default path).

On failure the process exits nonzero and prints exactly one reason line:

```
cert: CertificateExpired
cert: CertificateNotYetValid
cert: UnknownIssuer
cert: HostnameMismatch
cert: BadSignature
cert: ChainTooLong
cert: UnsupportedAlgorithm
cert: time
tls: HandshakeFailed
tls: Corrupt
tls: AuthenticationFailed
tls: RecordTooLarge
tls: Closed
tls: UnsupportedSuite
tls: UnsupportedGroup
tls: DnsFailed
tls: ConnectFailed
tls: Timeout
tls: StoreRead
tls: StoreCorrupt
tls: BadArgs
tls: HttpBadUrl
tls: HttpTooLarge
tls: TlsInternal
tls: OutOfMemory
tls: UnsupportedVersion
tls: BadConfig
tls: AppTooLarge
tls: OutputTooSmall
tls: BadAction
tls: WeakPublicKey
tls: InvalidPrivateKey
tls: InvalidPublicKey
tls: HttpBadResponse
tls: HttpFailed
```

## Measured resources

The demo is a 32-bit program with fixed static state: `TlsSession` is 124400
bytes (about 121.5 KiB), the store arena is 512 KiB, and the fetch arena is
4 MiB. The response body itself is capped at 1 MiB by `std_http`, and a POST
request body is capped at 1 MiB by the demo before the request is sent.

Measured at Phase 1 M7 closeout on the seed-v119 compiler
(`45158dce…`). Linux rows are local `openssl s_server` fetches
(`tier_tls.sh`, exact 14-byte body); the Wine row is the same `-osw` exe under
32-bit Wine against the same local server on a fixed port. `arena_peak` and
`rss_peak` are bytes/KiB from the demo resource line; `cpu_ms` is user+system
milliseconds.

| Environment | Path | `arena_peak` (B) | `rss_peak` (KiB) | `cpu_ms` |
|---|---|---|---:|---:|
| Linux | TLS 1.2 fallback | 321 | 2880 | 330 |
| Linux | TLS 1.3 AES-128-GCM | 321 | 3064 | 260 |
| Linux | TLS 1.3 ChaCha20-Poly1305 | 321 | 2908 | 230 |
| Linux (`ulimit -v 32768`) | TLS 1.2 fallback | 321 | 2756 | 330 |
| Wine `-osw` | TLS 1.2 fallback | 321 | 6908 | 90 |

The tier also records `/usr/bin/time -v` for the Linux fetch under
`ulimit -v 32768` (32 MiB hard ceiling): observed peak process RSS was
**2504 KiB** at closeout. Every row is well below the 16 MiB target. Wine reads
the host `/proc` for `rss_peak`/`cpu_ms`; real Win9x hardware reports `0` when
those files are absent, and its memory is operator-owned.

The response body is capped at 1 MiB; the largest internet body observed at
closeout was ~510 KiB, which also fits the budget.

## Trust store

`ca_store.bin` is the M3 pinned store: magic `Z98CA100`, anchor count, total
length, then `(subject, SPKI, notBefore, notAfter)` per anchor. It was produced
from the Mozilla bundle with the sibling `caconv` tool; see
[`caconv/README.md`](caconv/README.md) for the refresh recipe.

## Tests and troubleshooting

```bash
bash examples/z98/demo/tls_demo/tests/tier_tls.sh
Z98_NET=1 bash examples/z98/demo/tls_demo/tests/tier_tls.sh
```

The tier builds the demo, checks `-h` usage (rc 0, including `--pq`/`--aes256`)
and bad POST arguments (rc 1), then runs a hermetic HTTPS POST against
`tests/https_echo.py` (python3 TLS server with the committed localhost
certificate) with a small body and a 1 MiB multi-record body, and asserts the
status, echoed body bytes, and `bytes`. It also runs a local
`openssl s_server -tls1_2` fallback happy path and TLS 1.3 happy paths for both
default suites (`-tls1_3 -ciphersuites TLS_AES_128_GCM_SHA256` and
`TLS_CHACHA20_POLY1305_SHA256`) with an exact body, asserts the
expired/wrong-host/untrusted negatives, and checks the new
`tls_group=`/`tls_fallback=` lines: default GET (`classical`/`false`), `--pq`
GET (`classical`/`true` against a classical server), `--aes256` against a
TLS 1.3 `TLS_AES_256_GCM_SHA384` server, and `--pq --aes256` combined. It
checks the
`Z98_NET` internet smoke (google.com + example.com; RSA-PSS TLS 1.3 via
`aws.amazon.com` with `www.mozilla.org` fallback; ECDSA TLS 1.3 via
`letsencrypt.org` with `example.com` fallback) or prints a loud SKIP when
unset. Internet cases reject block/challenge pages even when the status is 200.
The tier measures RAM under `ulimit -v 32768` and builds/gates the `-osw` Win9x
executable. Test certificates and keys under `tests/certs/` are **test-only**
and must never be trusted outside the tier. Local ECDSA TLS 1.3 test leaves are
deferred; remote letsencrypt.org/example.com cover ECDSA CertificateVerify.

Common failures:

- `cert: UnknownIssuer` — the server chain does not reach a pinned anchor. Check
  the `store` path and whether a proxy/MITM is intercepting TLS.
- `cert: HostnameMismatch` — the URL host is absent from the leaf SAN.
- `cert: CertificateExpired` / `CertificateNotYetValid` — the system clock is
  wrong or the certificate is stale. Pass the current Unix time as the third
  argument (`date +%s`).
- `cert: time` — the system clock is implausible (before 2000 or after 2100)
  and no `clock_override_unix` was supplied.
- `tls: DnsFailed` / `ConnectFailed` / `Timeout` — no DNS/route, a firewall, or
  (on Win95) no Winsock 2 update.
- `tls: UnsupportedSuite` / `UnsupportedGroup` — the server offers none of the
  offered suites (TLS 1.3 `AES_128_GCM_SHA256`/`CHACHA20_POLY1305_SHA256`, or
  the TLS 1.2 `ECDHE-{ECDSA,RSA}-{AES128-GCM,CHACHA20-POLY1305}-SHA256` set) or
  no acceptable group (TLS 1.3 requires x25519; TLS 1.2 accepts P-256/x25519).
- `tls: StoreRead` / `StoreCorrupt` — missing or malformed `ca_store.bin`; rerun
  `caconv` from the current Mozilla bundle.

## Related demos and docs

- [`wireguard_demo`](../wireguard_demo/README.md) — the Phase 1 M7 demo: a
  userspace TCP/IP client (`std_tcpip`) over a real WireGuard tunnel to
  `mud_server`. Same Linux + `-osw` Win9x build/run shape and the same resource
  line.
- [`sf/docs/std_lib/tcpip.md`](../../../../sf/docs/std_lib/tcpip.md) — the
  userspace stack contract (TCP policy, DNS/ICMP, memory bounds).
- [`sf/docs/std_lib/tls.md`](../../../../sf/docs/std_lib/tls.md) — the
  sans-I/O TLS client this demo drives.

## Committed test material (`tests/certs/`)

| file | purpose |
|---|---|
| `root.pem`, `root.key` | test-only CA that signs the happy/wrong/expired leaves |
| `localhost.pem`, `localhost.key` | valid leaf, `SAN=DNS:localhost` |
| `expired.pem`, `expired.key` | leaf valid 2020-01-01 … 2021-01-01 (`CertificateExpired`) |
| `wronghost.pem`, `wronghost.key` | valid leaf, `SAN=DNS:wrong.example.test` |
| `rogue-root.pem`, `rogue-root.key` | test-only CA absent from `store.bin` |
| `untrusted.pem`, `untrusted.key` | `localhost` leaf signed by the rogue root |
| `store.bin` | pinned store containing only `root.pem` |

They were generated with host `openssl` (RSA-2048, SHA-256) and `store.bin` with
`sibling/caconv root.pem store.bin` (`wrote 1 anchors`). The local tier uses
`openssl s_server -WWW` (with `-tls1_2` or `-tls1_3`) so the body is
file-exact; the RSA leaf exercises RSA-PSS CertificateVerify under TLS 1.3. The
hermetic POST echo case uses `tests/https_echo.py` with the same localhost
certificate and `store.bin`.
