# Z98 P5-M4A — Preflight and API Audit

- **Date:** 2026-12-08 (Task 0 of `docs/superpowers/plans/2026-12-07-z98-p5-m4a-refinements-resident-plan.md`)
- **Branch:** `p5/m4a-refinements-resident`; base `169eda51`
- **Baseline seed:** v166 (`release/seed/zig1-seed.tgz`, archive md5 `fd0258186b960b06dbeae6a47247b5ea`)
- **Work compiler:** `/tmp/p5m4a_work/zig1_5_clean`
- **Probes:** `/tmp/p5m4a_preflight/` (not committed)
- **Mode:** docs/probe preflight only; no product code changed.

**Verdict: GO.** Every plan assumption in Task 0 held. No STOP condition was
reached. One expected additive gap is recorded (Win32 `WaitForSingleObject` /
`GetExitCodeProcess`) and assigned to Task 3; nothing is worked around here.

---

## Step 1 — Build the work compiler

Command (exact):

```sh
rm -rf /tmp/p5m4a_work && bash scripts/seed/build_from_seed.sh release/seed/zig1-seed.tgz /tmp/p5m4a_work
```

Observed (log `/tmp/p5m4a_preflight/step1_build.log`):

| Field | Required | Observed |
|---|---|---|
| hop1 binary md5 | `1a42993a219f5f402bd906503ba814d5` | `1a42993a219f5f402bd906503ba814d5` |
| hop2 binary md5 | `1a42993a219f5f402bd906503ba814d5` | `1a42993a219f5f402bd906503ba814d5` |
| two-hop closure | hop1 == hop2 | `two-hop closure OK` |
| `lib/` files | 97 | 97 |
| `lib/std_*.zig` | 96 | 96 |
| `lib/std.zig` present | yes | yes |
| by-path modules | 79 | 79 |

By-path derivation (`scripts/stdlib/check_win32_bindings.sh`, log
`/tmp/p5m4a_preflight/step1_bindings.log`):

```
BINDING GATE OK (97 std files; 79 by-path = 67 public/core + 11 PAL + 1 data)
```

Direct count: `std_*.zig = 96`, `*_pal = 11`, `std.zig` re-exports = 17,
`by_path = 96 - 17 = 79`, `public_core = 79 - 11 - 1 = 67`. Matches the plan.
No mismatch; Step 1 is not a STOP.

---

## Step 2 — Verify reusable APIs

Every listed API was read and compiled with the seed work compiler in default
(`-fsafe`) mode; the emitted C built with the fixture flag-set and the Linux
`build_target.sh`. `std_shell` is Win32-bound (`std_shell_pal.zig` includes
`<shellapi.h>`), so its probe was compiled/run with the Windows no-CRT cross
helper (`scripts/win32_cross/cross_nocrt.sh`, `DUMP_TARGET=-osw`) and run under
Wine/Xvfb. Evidence: `/tmp/p5m4a_preflight/step2_probes.log`,
`/tmp/p5m4a_preflight/step2_shell_cross.log`; probe sources under
`/tmp/p5m4a_preflight/probes/`.

| API | Signature site | Probe | Result |
|---|---|---|---|
| `std_jpeg.decode` | `sf/src/std_jpeg.zig:886` `decode(src, arena, scratch, max_pixels)` | `probe_jpeg` | emit/build/run 0; rejects empty input |
| `std_png.decode` | `sf/src/std_png.zig:102` `decode(src, arena, max_px)` | `probe_png` | emit/build/run 0; rejects empty input |
| `std_image.fitCrop` | `sf/src/std_image.zig:367` `fitCrop(src, dw, dh, mode, arena, scratch)` | `probe_fitcrop` | emit/build/run 0; `fitCrop ok 4x4` |
| `std_resident.Task/Ctx` | `sf/src/std_resident.zig:27` (`Ctx`), `:33` (`Task`) | `probe_resident` | emit/build/run 0; `Task 28 Ctx 12 Resident 28 WM_TIMER 275` |
| `std_qr.encodeBytes` | `sf/src/std_qr.zig:452` `encodeBytes(data, out)` | `probe_qr` | emit/build/run 0; `version 1 size 21` |
| `std_http.httpGetHeadersOver` | `sf/src/std_http.zig:930` | `probe_http` | emit/build/run 0; `ok 200` |
| `std_http.httpGetStreamOver` | `sf/src/std_http.zig:944` | `probe_http` | emit/build/run 0; `ok status 200 bytes 5` |
| `std_file.seek` | `sf/src/std_file.zig:336` `seek(f, offset: i64, whence)` | `probe_file_seek` | emit/build/run 0; `ok 3` |
| `std_gpa` | `sf/src/std_gpa.zig` `gpaInit/gpaAlloc/gpaFree/gpaDeinit` | `probe_gpa` | emit/build/run 0; `alloc/free/deinit ok freed` |
| `std_os.createProcessA` | `sf/src/std_os.zig:182` | `probe_os_createprocess` | emit/build/run 0; Linux guard returns `rc 0` |
| `std_shell` (`exeDir`) | `sf/src/std_shell.zig:72` | `probe_shell` | Windows cross `XRUNRC=0`; Wine `exeDir ok len 36` |

Note: `httpGetStreamOver` allocates a 1 MiB `STREAM_BUF_BYTES` arena buffer
(`sf/src/std_http.zig:487`), so the probe arena is 2 MiB; the first 64 KiB
attempt failed with `OutOfMemory` and is not an API defect.

**`httpPostStreamBodyOver` is explicitly NOT used by M4A and was NOT probed**
(`sf/src/std_http.zig:958`). It exists but is out of scope for M4A.

---

## Step 3 — Current app baselines (strace-free source evidence)

All four tiers were run with `ZIG=/tmp/p5m4a_work/zig1_5_clean` and explicit
`OUT=/tmp/p5m4a_<tier>`. Logs: `/tmp/p5m4a_preflight/tier_{view,wall,res,drop}.log`.

| App | Tier | Result |
|---|---|---|
| z98view | `tier_view.sh` | `TIER_VIEW PASS` (21 passed, 0 failed) |
| z98wall | `tier_wall.sh` | `TIER_WALL PASS` (6 passed, 0 failed) |
| z98res | `tier_res.sh` | `TIER_RES PASS` (9 passed, 0 failed, 4 Win98 PENDING) |
| z98drop | `tier_drop.sh` | `TIER_DROP PASS` (29 passed, 0 failed, 2 Win98 PENDING) |

Source evidence (no `strace` used anywhere):

- **z98wall static BSS.** `i686-w64-mingw32-size /tmp/p5m4a_wall/z98wall.exe`:
  `text 2176408  data 3484  bss 224768  dec 2404660`. `.bss` section
  `objdump -h` size `0x36e00` = 224,768 B. Module-scope statics are only
  `g_wall_gpa` (`main.zig:512`), `g_wall_cfg` (`main.zig:513`), plus the TLS
  session/rng in `fetch.zig:828-829`; there is no multi-MB image BSS.
- **z98res arena sizes.** `examples/z98/z98res/main.zig:67-68,81-85`:
  `ARENA_BUF = 65536` for `g_arena_buf` and `g_work_arena_buf`; `CRASH_BUF = 4096`
  for `g_log_arena_buf` and `g_crash_buf`. QR scratch `CELL_BUF = 1369`,
  `ROW_BUF = 128`. `z98res.exe` `size`: `text 1128876 data 3628 bss 583392`.
- **z98drop URL length.** Token is fixed `TOKEN_LEN = 22` (`drop.zig:54`);
  `QR_MAX_URL = 53` and `qrUrlFits(url) = url.len <= 53` (`drop.zig:50,624-625`).
  The shared URL format is `http://HOST:PORT/?t=TOKEN`, so
  `len = 34 + len(host) + digits(port)`: a 12-char dotted IPv4 with default
  `8080` is `50 B` (fits); a 15-char host with a 5-digit port is `54 B`
  (exceeds). The 53/54 boundary is pinned by z98res `--self-test`
  (`main.zig:829-837`: synthetic `a53` accepted, `a54` rejected). The
  `tier_drop` log confirms a 22-char Base64url token
  (`1HVtQeaO5agpT86rjSaeVw`). z98drop itself has no QR URL builder yet; Task 12
  adds it and must reuse `qrUrlFits`.
- **z98drop `openTest` polling loop.** `examples/z98/z98drop/main.zig:78`
  `resident.openTest(tasks[0..], ctxs[0..])`; loop at `:80-84` calls
  `resident.dispatchMessage(r, resident.WM_TIMER, 0, 0)` then
  `drop.poll(&g_drop, 500)`. This is the baseline normal headless mode Task 12
  keeps (while `z98drop --qr` gets the real resident host).
- **z98wall 64 KiB stack local + 4800 B row buffer.**
  `main.zig:396` `var store: [65536]u8 = undefined;` (the 64 KiB local in
  `runFolder`), `main.zig:376` `var row_buf: [wall.MAX_ROW_BYTES]u8`, and
  `wall.zig:39` `MAX_ROW_BYTES = ((1600 * 24 + 31) / 32) * 4 = 4800`. Related
  `main.zig:385` `abs_buf: [PATH_OUT_BYTES]` with `PATH_OUT_BYTES = 4200`
  (`main.zig:55`). These are the Task 7 remediation targets.

---

## Step 4 — Z98 expressiveness probes

Compiled and run on Linux with the seed work compiler (default `-fsafe`).
Sources `/tmp/p5m4a_preflight/express/`, log
`/tmp/p5m4a_preflight/step4_express.log` (all `emit/build/run = 0`).

| Pattern | Probe | Observed |
|---|---|---|
| `JpegScale = enum(u8) { full=1, half=2, quarter=4, eighth=8 }` | `express_jpegscale` | `size 1 quarter-int 4 div 4` |
| streamed PNG row callback (`fn (*void, []const u8, i32) void`) | `express_png_row_callback` | `rows 3 bytes 48` |
| `LaunchMode = enum(u8) { in_process=0, spawn_wait=1, spawn_detached=2 }` | `express_launchmode` | `size 1 in_process 0 spawn_wait 1 spawn_detached 2 timeout 120000` |
| `std_image.Dim` shape `struct { w: i32, h: i32 }` + ceil-scale | `express_dim` | `size 8 src 4000x3000 quarter 1000x750` |
| QR DIB buffer (24-bit bottom-up, quiet zone, integer scale, caller buffer) | `express_qr_dib` | `bytes 40368 max 1048576` |

These are language-shape probes; `JpegScale`, `std_image.Dim`,
`jpegDimensions`, and `decodeScaled` are added by Task 1, not present yet.

**No tagged-union probe was written or claimed.** `LaunchMode` is verified as a
plain `enum(u8)`, exactly as the plan requires.

---

## Step 5 — Win9x wait/spawn bindings and LAN bindings

Present today (read from `sf/src`):

| Symbol | Owner | Notes |
|---|---|---|
| `CreateProcessA` | `std_os_pal.zig:63`; wrapper `std_os.zig:182` | whitelisted `KERNEL32_9X` |
| `CloseHandle` | `std_os_pal.zig:72`; wrapper `std_os.zig:235`; also local `std_resident_pal.zig:106` | whitelisted `KERNEL32_9X` |
| `TerminateProcess` | `std_os_pal.zig:71`; wrapper `std_os.zig:230` | whitelisted `KERNEL32_9X` |
| `MsgWaitForMultipleObjectsEx` | `std_gfx_pal.zig:634`; used `:2359` | whitelisted `USER32_ALL` |

Missing today (Task 3 must add exactly these two; both are absent from the
Win9x whitelist `scripts/win32_cross/check_win9x_imports.sh`):

- `WaitForSingleObject` — no declaration anywhere in `sf/src`; not in `KERNEL32_9X`.
- `GetExitCodeProcess` — no declaration anywhere in `sf/src`; not in `KERNEL32_9X`.

Exact current `CreateProcessA` call (`sf/src/std_os.zig:184`):

```zig
pal.CreateProcessA(app, cmd, nullVoid(), nullVoid(), @intCast(i32, 0),
    @intCast(u32, 0x00000002), nullVoid(), nullConst(), startup, info);
```

That is `bInheritHandles = 0`, `dwCreationFlags = 0x00000002`
(`DEBUG_ONLY_THIS_PROCESS`), `lpEnvironment = NULL`,
`lpCurrentDirectory = NULL`. M4A therefore needs a separate non-debug
`spawnProcessA` with `CREATE_NO_WINDOW` and an explicit cwd, leaving this
debugger helper untouched.

LAN discovery:

- `gethostname` and `gethostbyname` are declared in `std_net.zig` (`:13`
  injected `gethostname`; `:689` `gethostbyname`; `:691` `gethostname`), used by
  `localIp` (`std_net.zig:747-762`).
- Both are in the `WSOCK32_ALL` whitelist
  (`scripts/win32_cross/check_win9x_imports.sh:29`); emitted code links
  `-lwsock32` (`sf/src/c89_emit.zig:10538,10750`).
- Forbidden symbols are absent: `grep -rn
  'WSAIoctl|IPHLPAPI|WS2_32|ws2_32|GetAdaptersAddresses|GetAdaptersInfo'
  sf/src/` returns nothing. No `WS2_32`/`WSAIoctl`/`IPHLPAPI` addition is
  needed for the required private-IPv4 enumeration.

---

## Step 6 — PngSuite baseline reality

`sf/docs/tech_docs/14_p5_tool_suite.md` §9.13 (lines 1125-1200) records:

- A host harness at `/tmp/pngsuite_harness/main.zig` that is **not committed**
  and not a repo script; the corpus and harness live only under `/tmp`.
- It calls `std_png.decode(..., 32 MiB arena)` and prints
  `OK <path> <w>x<h> crc ...` — **full decode only**.
- Baseline result: `include=127 interlaced_skipped=35 invalid_skipped=14`,
  `summary ok 127 fail 0` (unchanged after the streaming rework).

It does **not** exercise `decodeScaled`. Task 2 must add a separate fixture
(`repro/mi_matrix/stdlib_png_downscale_xmod`) and must not claim PngSuite covers
the scaled path. This preflight makes no such claim.

---

## Step 7 — GO/NO-GO, new fixture dirs, counts, safe-mode commands

**GO.** All Task 0 assumptions are true for seed v166 at base `169eda51`. The
only additive gap (`WaitForSingleObject`, `GetExitCodeProcess`) is already the
plan's Task 3 work plus its whitelist update; it is not a workaround.

Exact new fixture directories:

- Task 1: `repro/mi_matrix/stdlib_jpeg_scale_xmod` (Linux, pinned)
- Task 2: `repro/mi_matrix/stdlib_png_downscale_xmod` (Linux, pinned)
- Task 3: `repro/mi_matrix/stdlib_resident_launch_xmod` (Linux, pinned);
  `repro/mi_matrix/win_m4a_resident_launch_xmod` (Windows-only, **not** pinned)
- Task 4: `repro/mi_matrix/stdlib_qr_dib_xmod` (Linux, pinned);
  `repro/mi_matrix/win_m4a_qr_window_xmod` (Windows-only, **not** pinned)
- Task 5: `repro/mi_matrix/stdlib_shell_lan_xmod` (Linux, pinned);
  `repro/mi_matrix/win_m4a_lan_xmod` (Windows-only, **not** pinned)

Expected counts after the five pinned Linux additions:

- `scripts/stdlib/expected_dirs.txt`: 404 pinned fixture dirs today (409 total
  lines − 5 header comment lines) → **409** pinned dirs.
- Full stdlib gate discovery: **409** dirs, 0 failures (Task 6 Step 1).
- Crosscheck: **10/10** (Task 6 Step 3).
- Std file counts must stay **97 / 96 / by-path 79** (no new std modules).

Standard focused command (per task):

```sh
ZIG=/tmp/p5m4a_work/zig1_5_clean
cp sf/src/std*.zig /tmp/p5m4a_work/lib/
bash scripts/stdlib/run_fixtures.sh "$ZIG" <task fixture dirs>
```

Safe-mode (`-fsafe`) command (default-mode harness, any fixture dirs):

```sh
bash scripts/stdlib/run_crypto_safe.sh /tmp/p5m4a_work/zig1_5_clean <dirs>
```

Full stdlib gate and binding gate (Task 6):

```sh
bash scripts/stdlib/run_fixtures.sh /tmp/p5m4a_work/zig1_5_clean
ZIG=/tmp/p5m4a_work/zig1_5_clean; bash scripts/stdlib/run_crosscheck.sh "$ZIG"
bash scripts/stdlib/check_win32_bindings.sh
```

Windows fixtures (Task 3/4/5) use the repo cross helper with explicit `ROOT`,
`DUMP_TARGET=-osw`, and the app's `EXTRA_LIBS`, then run under
`xvfb-run wine`; each will record its exact command in its `NOTES.md`.
