# Z98 P5 tool-suite umbrella design

**Status:** approved for planning by the user 2026-12-04.
**Authority:** this document is self-contained and authoritative for P5. No
external roadmap or milestone text file is required to execute it.
**Control plan:** `docs/superpowers/plans/2026-12-04-z98-p5-tool-suite-umbrella-plan.md`.
**M1 plan:** `docs/superpowers/plans/2026-12-04-z98-p5-m1-trusted-base-plan.md`.

## 1. Intent

Build the Win98 "useful again" tool suite in four milestones. The suite is shared
stdlib mechanisms plus small foreground tools and one resident hub. It is not a
single monolithic application, and it is separate from Undersanded and the later
game.

M1 is the load-bearing milestone: a trustworthy clock and a reusable QR/BMP
pairing/export primitive. Later milestones are only listed here; each receives
its own task-granular plan after its predecessor closes.

## 2. Goals

- Keep stdlib mechanisms separate from project policy.
- Make the clock rescue path independent of resident startup order.
- Make QR and BMP reusable by file-drop and the uploader.
- Keep all M1 tools no-CRT PE32 and Win9x-import clean.
- Use existing Z98 stdlib surfaces where they already exist; add only the gaps.
- Keep deterministic headless tests as CI gates and operator Win98 as final
  acceptance.
- Rotate the compiler seed once per milestone after all stdlib changes for that
  milestone have landed.

## 3. Non-goals

- Implementing P2-P8 in this umbrella pass.
- NT services, VxDs, threads, or preemptive execution.
- Replacing `std_gfx`; pixel work remains in `std_gfx_px` or GDI.
- Adding a package manager, hidden heap, or dynamic CRT dependency.
- Disabling TLS certificate time checks as a normal fix.
- Committing external code generators, Python scripts, or downloaded PEM files.

## 4. Project map

| ID | Project | Milestone | Type | Primary new/shared stdlib |
|---|---|---|---|---|
| P0 | `z98time` clock rescue | M1 | console tool | `std_time` ext, `std_net` UDP, `std_sntp`, `std_time_sync`, `std_state`, `std_rootca` |
| P1 | QR + BMP | M1 | stdlib + `qrtool` | `std_qr`, `std_bmp`, `std_state` helpers |
| P2 | `z98res` resident hub | M2 | resident tray app | `std_resident`, `std_shell`, `std_wsa_async` |
| P3 | `z98drop` file drop | M2 | resident task / exe | `std_http1_server`, `std_multipart`, `std_qr`, `std_resident` |
| P4 | inflate + PNG viewer | M3 | stdlib + viewer | `std_inflate`, `std_zip`, `std_png`, `std_image`, `std_bmp` |
| P5 | `z98shot` screenshot | M2 | foreground tool | GDI capture, `std_bmp`, later `std_pngenc` |
| P6 | `z98wall` wallpaper | M3 | resident task | `std_png`, `std_jpeg`, `std_image`, `std_bmp`, `std_resident` |
| P7 | TLS post-quantum | M4 | stdlib expansion | `std_shake`, `std_mlkem`, `std_mldsa`, `std_pq_hybrid`, TLS/X.509 ext |
| P8 | `z98up` uploader | M4 | foreground flagship | TLS/HTTP/JSON, `std_qr`, `std_file64`, `std_rootca` |

Parked: radio/MP3, Bilibili, IRC TLS, EPUB, IPP, SSH, CalDAV, PDF. They are not
part of P5.

## 5. Milestones

### M1 - Trusted base

Projects P0 and P1. Exit demo: a Win98 machine with a dead CMOS battery fixes
its own clock over UDP, renders a scannable QR, and exports a BMP.

M1 delivers only foreground/console tools and the synchronous clock library.
It does not deliver the resident hub, tray, wallpaper, file-drop, or HTTP server.

### M2 - Bytes in / bytes out

Projects P2, P3, P5. Exit demo: a phone scans the tray QR and uploads a file into
`C:\INBOX`; a screenshot goes the other way.

Prerequisites: M1 clock/QR/BMP and the M2 stdlib modules.

### M3 - Codecs and pixels

Projects P4 and P6. Exit demo: a daily image fetched over HTTPS is decoded,
watermarked, written as a screen-sized BMP, and set as the wallpaper; it works
offline from the cache.

### M4 - Modern crypto and publish

Projects P7 and P8. Exit demo: hybrid PQ TLS handshake, then a video uploaded to
YouTube from a Pentium II.

P7 may start during M3 in parallel; it has no image dependency. P8 requires the
clock/root-CA work from M1 and the TLS expansion from P7.

## 6. Architecture and ownership

The layer model is: L0 builtins/PAL, L1 OS/time/debug, L2 memory/strings,
L3 files/network, L4 TLS/HTTP/JSON, L5 codecs/images/QR/BMP,
L6 resident/shell/server/multipart, GUI `std_gfx`/`std_gfx_px`, and app exes.

Boundary rule:

- **Stdlib owns mechanisms:** SNTP packets, UDP, `SetSystemTime`, QR math, BMP
  bytes, CRC, rollback writer, HTTP parsing, multipart, resident message loop.
- **Projects own policy:** server lists, retry schedules, manual-date UI, tray
  text, upload routes, tokens, filenames, cache policy, OAuth, quota UX.

Existing surface to reuse: `std.os`, `std.time`, `std.debug`, `std.arena`,
`std.pool`, `std.gpa`, `std.buf`, `std.str`, `std.mem`, `std.bits`, `std_file`,
`std_net`, `std_stream`, `std.async`, `std_gfx`, TLS/HTTP/JSON, codecs.

## 7. Standard-library additions by milestone

- **M1:** `std_time` setter/civil/validity; UDP is already in `std_net`;
  `std_sntp`; `std_time_sync`; `std_state`; `std_rootca`; `std_qr`; `std_bmp`.
- **M2:** `std_shell`; `std_resident`; `std_wsa_async`; `std_http1_server`;
  `std_multipart`; GDI capture helpers.
- **M3:** `std_inflate`; `std_zip`; `std_png`; `std_pngenc`; `std_jpeg`;
  `std_image`.
- **M4:** `std_shake`; `std_mlkem`; `std_mldsa`; optional `std_slhdsa`;
  `std_pq_hybrid`; `std_x509`/`std_tls`/`std_rootca` extensions;
  `std_file64`; and a shared `std_json` (new stdlib module or an extracted
  generic version of the example-local `examples/z98/json_parser/json.zig`).

No project may duplicate a module owned by this table.

## 8. Testing and release policy

### 8.1 Stdlib-first ordering

For every milestone: land all stdlib changes first, then the example apps.
During stdlib work run only the focused fixtures for the library being changed.
Do not run the full standard-library gate after each module.

When all stdlib changes for the milestone are complete and no further stdlib
change is planned, run the full stdlib gate once and rotate the seed. Then build
the apps against that seed. App work must not change stdlib; if it finds a
stdlib defect, reopen the stdlib phase, rerun focused tests plus the full gate,
and rotate a new seed.

### 8.2 Gates

- Deterministic headless tests are CI gates.
- Wine/Xvfb window runs are evidence only, not pixel or hardware gates.
- Operator Win98 is authoritative for tray, shutdown, wallpaper, real network,
  QR scanning, and hardware performance.
- `check_win9x_imports.sh` is a hard gate for every PE32 artifact.
- Missing hardware evidence is recorded as PENDING, never as PASS.

### 8.3 Seed

Each milestone rotates the seed only after its stdlib work is frozen. Record the
fixed point, archive/zip md5s, manifest, counts, and README/QUICK_REF/CHANGELOG
updates in the milestone plan.

### 8.4 Hardware signoff and merge

A milestone is not merged when the plan finishes. After implementation, full
gates, seed rotation, and documentation, STOP and wait for the operator's real
Win98 signoff. Merge only after that signoff.

## 9. Root CA and external-tool policy

- Reuse the full existing Mozilla-derived trust bundle (118 anchors, 55,710 B)
  when it remains valid and within the M1 64 KB budget. Refresh only when anchor
  validity/coverage requires it.
- The root bundle is stdlib data. The user may regenerate it with the committed
  Z98 `caconv` tool and a host-side download; downloaded PEM files are never
  committed.
- External tools may generate or verify test oracles (for example QR matrices),
  but no external source, Python script, or tool dependency is committed.
- Required external tool names, versions, and commands are recorded in the
  milestone notes or stdlib tech docs.

## 10. Risks

| Risk | Severity | Mitigation |
|---|---|---|
| Dead CMOS breaks TLS | High | SNTP P0 plus `timeEnsure()` in every TLS app |
| Read-only exe directory | High | writable-dir probe and temp fallback |
| Resident starts too late | High | apps call `timeEnsure()` independently |
| Win98 shutdown kills state | Medium | session-end save plus rollback writer |
| Tray icon layout mismatch | Medium | pin Win98 `NOTIFYICONDATAA` layout |
| LAN file-drop abuse | Medium | token, LAN bind, max size, path safety |
| JPEG/Png scope creep | Medium | documented baseline boundaries |
| PNG/JPEG used directly as wallpaper | Medium | always write BMP for wallpaper |
| OAuth verification barrier | Medium | BYO credentials and testing mode |
| 64-bit offset gaps | Medium | audit `std_file` before P8 |
| Old compiler slow crypto | Medium | modern GCC release path; OWC/MSVC gates |
| PQ interop rare | High | hybrid plus classical fallback |

## 11. Decisions locked for M1

- Adapt to existing APIs: reuse `std_net` UDP/resolve and
  `std_x509.TrustStore`; do not add duplicate socket or DER-root abstractions.
- Use the full 118-anchor bundle, not a curated minimal subset.
- `std_rootca` exposes `bundle()`, `loadStore()`, and `timeGate()`; it does not
  expose a standalone DER `roots()` list.
- M1 is task-granular; M2-M4 are control-plan milestones only.
- Hardware signoff happens after implementation and seed rotation, before merge.
