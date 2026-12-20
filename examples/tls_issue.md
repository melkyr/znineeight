> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# TLS live-handshake defect and handshake audit

Date: 2026-12-14
Worktree/branch: `.worktrees/p5-p0-safety` / `p5/p0-safety` (HEAD `80c1d69e`, seed v178)
Scope: read-only live investigation; no source changes made by this investigation.

## 1. Summary

z98gem and z98irc cannot complete a live TLS handshake against real servers
(Libera Chat, other IRC TLS servers, `geminiprotocol.net`) because the TLS
client does not implement TLS `CertificateRequest` handling. Servers that
request an optional client certificate cause `error.HandshakeFailed` before
any application protocol or rendering occurs.

This is a shared `std_tls` defect, not an app, CA-store, DNS, PQ, or rendering
defect. HTTPS test servers that do not send `CertificateRequest` pass, while a
local TLS 1.3 server sending `CertificateRequest` reproduces the failure.

## 2. Live test evidence

Using the repo's own `z98tls --probe` (same `std_tls`/`std_x509`/`std_rootca`
path as z98gem/z98irc), built from seed v178 at `/tmp/p5post_v178`:

| Target | Result |
|---|---|
| `irc.libera.chat:6697` | `tls: HandshakeFailed` |
| `irc.oftc.net:6697` | `tls: HandshakeFailed` |
| `irc.efnet.org:6697` | `tls: HandshakeFailed` |
| `irc.rizon.net:6697` | `tls: HandshakeFailed` |
| `irc.quakenet.org:6697` | `tls: Timeout` |
| `geminiprotocol.net:1965` | `tls: HandshakeFailed` |
| `example.com / www.google.com / cloudflare.com / www.debian.org / www.kernel.org / www.bbc.co.uk / www.apple.com / www.microsoft.com / www.openssl.org :443` | TLS 1.3 OK |

Controls:

- OpenSSL connects successfully to `irc.libera.chat:6697` and
  `geminiprotocol.net:1965`.
- Local TLS 1.3 server with X25519 only (no PQ): z98 probe **OK**
  (`version=TLS1.3 group=classical fallback=true`).
- Local TLS 1.3 server with `-Verify 0` (sends `CertificateRequest`): OpenSSL
  client OK, z98 probe **HandshakeFailed**.
- `openssl s_client -tls1_3 -msg` shows both Libera and
  `geminiprotocol.net` send a TLS 1.3 `CertificateRequest` before their
  `Certificate` message.

Note: `geminiprotocol.net` uses a self-signed certificate. z98gem uses TOFU for
that; the probe above uses CA trust, so a CA-mode probe would also reject the
self-signed leaf. The earlier `CertificateRequest` failure happens before that
and is the blocker for both apps.

## 3. Confirmed root cause

`sf/src/std_tls.zig` has no handling for TLS handshake type 13
(`CertificateRequest`):

- `hs_certificate_request` is not defined (`std_tls.zig:476-487`).
- TLS 1.3 `drainHandshake` reaches `handleHandshakeMessage` for unknown
  message types, which returns `error.HandshakeFailed`
  (`std_tls.zig:2431-2544`).
- `handleCertificate` states `no client auth in this profile`
  (`std_tls.zig:2121`).
- `finishServerFlight13` sends only the client `Finished`
  (`std_tls.zig:1359-1377`); there is no empty client `Certificate`.
- TLS 1.2 `sendClientFlight` also has no empty `Certificate` path
  (`std_tls.zig:2357-2410`).

Required behavior (TLS 1.3):

1. During `RecvCertificate`, accept a server `CertificateRequest`: record that
   client auth was requested, update the transcript, keep waiting for the
   server `Certificate`.
2. In the client flight, if requested, send an empty client `Certificate`
   message (certificate_request_context = empty, certificate_list = empty),
   update the transcript, then send `Finished` (no `CertificateVerify`).
3. If the server requires a client certificate and rejects the empty one, map
   the alert (`certificate_required`) to a clear error.

TLS 1.2 parity: accept `CertificateRequest`, send empty `Certificate` before
`ClientKeyExchange`, update the transcript.

## 4. Full handshake audit

### 4.1 TLS 1.3 server messages

| Item | Current state | Risk / handling |
|---|---|---|
| `CertificateRequest` (13) | Missing | Blocker; send empty Certificate as above |
| Post-handshake auth | Post-handshake auth not offered; Established path rejects CR | Reject clearly; do not treat as generic handshake failure |
| `KeyUpdate` | Closes connection (`2486-2489`, `2510-2513`) | Long-lived connections need key update or an explicit close policy |
| `NewSessionTicket` | Ignored when Established | Verify tickets coalesced with other records; resumption not supported |
| HRR | Supported incl. cookie, transcript reset, second-HRR rejection (`1777-1783`, `1857-1930`) | Add explicit tests for cookie, P-256 selection, HRR with CCS/coalescing |
| TLS 1.3 plaintext alerts | Only app data/CCS accepted before keys (`2563-2604`) | Server fatal alerts become generic `HandshakeFailed`; parse plaintext alert for diagnostics |
| Alert mapping | Almost all alerts collapse to `HandshakeFailed`; only close_notify recognized | Surface alert level/code: `unknown_ca`, `certificate_expired`, `handshake_failure`, `protocol_version`, `decrypt_error`, `certificate_required`, `access_denied` |
| Record size | `TLS_MAX_WIRE_RECORD = 16384+8+16 = 16408` (`55-57`) | TLS 1.3 permits up to `2^14+256 = 16640`; padded records can fail `RecordTooLarge` |
| Fragmentation/coalescing | Handshake reassembly and multiple messages supported | Add tests for split records, multiple handshake messages per record, zero-length/padded records |
| Legacy CCS | Tolerated with `frag=1` | Keep; test multiple/interleaved CCS |
| No resumption/PSK/0-RTT | Not offered | Usually optional; servers still work |

### 4.2 TLS 1.2

| Item | Current state | Risk / handling |
|---|---|---|
| `CertificateRequest` | Missing | Same empty Certificate path |
| Extended Master Secret (RFC 7627) | Not offered | Older strict servers may require EMS |
| Secure renegotiation | SCSV/renegotiation_info not offered | Older IRC/Gemini servers may require |
| Signature schemes | Offered/verified ECDSA P-256/P-384 and RSA-PSS SHA-256/384 (`1166-1230`, `1624-1638`, `2206-2246`) | Missing RSA-PSS SHA-512, ECDSA SHA-512, RSA-PKCS1 SHA-384/512 for SKE/CertificateVerify; x509 itself parses SHA-512 signatures |
| NewSessionTicket ordering | Only handled in Established | Verify TLS 1.2 server ticket ordering |
| Renegotiation | Unsupported | Reject HelloRequest cleanly; do not hang |
| Cipher suites | TLS 1.2: ECDHE AES-128-GCM / ChaCha20 only; no AES-256 | AES-256-only legacy servers fail; CBC deliberately not offered |
| DHE | Not offered | Acceptable unless a legacy server mandates it |

### 4.3 ClientHello / negotiation

| Item | Current state | Risk / handling |
|---|---|---|
| SNI | Always sent for non-empty hostname (`1564-1574`) | Omit SNI for IP literals; consider trailing-dot/IDN normalization |
| Groups | P-256, X25519 (+ hybrids when `offer_pq`) (`1578-1600`) | P-384-only servers fail; x509 supports P-384 keys but group not offered |
| Ciphers | TLS 1.3 AES-128-GCM/ChaCha; AES-256 only if `offer_aes256`; gem/irc set `offer_aes256=false` | Server mandating AES-256-GCM fails; add/support option |
| ALPN | No ALPN unless `alpn_h2`; HTTP/2 sets h2 | Most HTTP/1.1 servers fine; strict ALPN servers fail |
| OCSP/SCT/status_request | Not requested | Optional; skip server CertificateEntry extensions safely |
| Signature algorithms cert extension | Not sent separately | Server cert selection limited to offered signature schemes |

### 4.4 X.509 and trust

| Item | Current state | Risk / handling |
|---|---|---|
| Hostname matching | SAN dNSName only; wildcard supported (`std_x509.zig:1132-1167`) | No CN fallback for legacy CA certs; no IP SAN match |
| SAN count | `SAN_MAX=32`; more SANs -> `Corrupt` (`34`, `572`) | Real certificates can exceed 32 SANs |
| Key types | RSA (`rsaEncryption` SPKI), EC P-256/P-384, PQ (`std_tls.zig:991-1090`) | No Ed25519/Ed448, P-521, RSA-PSS SPKI |
| Chain policy | Path signatures + validity + hostname only (`std_x509.zig:1288-1322`) | No BasicConstraints/pathLen, KeyUsage, EKU, nameConstraints enforcement; CA=false accepted |
| Trust store | 118 anchors; `ISRG Root X1` present; `Root YR`/Let's Encrypt subject strings absent in store | System store has 142 anchors. Verify Libera chain after CR fix; refresh store if needed |
| TOFU | Verifies `CertificateVerify`/leaf key, pins SPKI, skips chain/hostname (`std_tls.zig:614-617`, `2161`) | Correct for self-signed Gemini; first contact still requires operator modal |
| Clock | `timeEnsure` NTP + wall clock; cert validity checked | Blocked NTP/wrong host clock gives expired/not-yet-valid |

### 4.5 Transport / platform

- `std_tls_io` nonblocking pumps: WouldBlock, backpressure, close_notify,
  EOF without close_notify, post-handshake records need coverage.
- DNS is blocking; egress filters may block non-443 ports (Quakenet timed out).
- Time sync timeout 1500 ms; failure falls back to wall clock.
- Root-store load uses a 512 KiB arena; store size/format `Z98CA100`.

## 5. HTTP / HTTP2 surface (if in scope)

Neither z98gem nor z98irc uses HTTP, but related handshake/response edges:

- `std_http1.parseResponse` rejects chunked; transport paths decode chunked.
- Keep-alive is explicitly deferred; connections close.
- Interim 1xx is skipped in transport; 101 Switching Protocols unsupported.
- HEAD/204/304 body rules, close-delimited bodies, duplicate Content-Length,
  chunk extensions/trailers, obs-fold, multiple Set-Cookie need coverage.
- No ALPN unless HTTP/2 (`alpn_h2`).
- Client-certificate HTTP auth (401/407) is unsupported.
- HTTP/2 ALPN h2, SETTINGS/GOAWAY/stream/HPACK limits are implemented; verify
  edge behavior separately.

## 6. Application-level behavior after TLS

- **z98gem**: `geminiprotocol.net` is self-signed and triggers the TOFU
  first-contact modal. Rendering/accepting that modal is required to load the
  body. A server requiring client cert returns Gemini status 60.
- **z98irc**: After TLS, Libera still needs CAP LS/SASL or a free nick;
  registered/taken nick may fail without `--set-password`; default channel
  `#z98` may not exist.
- **Rendering**: UI tiers use recorded events; a live Wine run is still needed
  to separate TLS failure from GUI/DDraw/GDI rendering failure.

## 7. Proposed phases

**Phase 0 — unblock live connections**

- Handle TLS 1.3 and TLS 1.2 `CertificateRequest`; send empty client
  `Certificate`; update transcript; add alert-code diagnostics.
- Tests: replay fixture with CertificateRequest; local `openssl s_server
  -Verify 0`; live probes for Libera and Gemini.
- Requires `std_tls` change and seed **v179** rotation.

**Phase 1 — interoperability**

- SHA-512 signature schemes; P-384 group; AES-256-GCM option.
- CN fallback and IP SAN; SAN cap; SNI IP omission.
- Record max 16640; TLS 1.2 EMS/SCSV/ticket ordering; HRR/CCS/fragmentation
  tests.
- Root-store refresh/verification against Libera chain.

**Phase 2 — robustness/security**

- KeyUpdate key derivation; post-handshake CR policy; plaintext alerts; full
  alert mapping.
- Chain constraints (BasicConstraints, KeyUsage, EKU, pathLen,
  nameConstraints) policy decision.
- Ed25519/P-521 if required; ALPN/OCSP/SCT options.
- HTTP/HTTP2 handshake/response audit if in scope.

**Phase 3 — live app validation**

- Wine/Xvfb z98gem live against `gemini://geminiprotocol.net/` (accept TOFU).
- z98irc live against `irc.libera.chat:6697` with unique nick/SASL.
- Confirm rendering independent of TLS.
