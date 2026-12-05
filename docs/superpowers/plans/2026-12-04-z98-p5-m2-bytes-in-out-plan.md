# Z98 P5-M2 Bytes In / Bytes Out Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Deliver the M2 resident transfer demo: `z98res` tray hub, `z98drop` LAN upload/download, and `z98shot` screenshot export, built from seven new stdlib mechanisms plus a `std_net` TCP extension.

**Architecture:** Stdlib-first. Native pure modules get deterministic fixtures; Windows-only modules get cross-build/import-gate/Wine evidence. After the last stdlib change, run the full stdlib gate once, rotate seed **v159**, then build the three apps against that seed. The resident owns one message loop and never opens a `std_gfx` window.

**Tech Stack:** Z98 → C89, existing `std_net`/`std_file`/`std_os`/`std_bmp`/`std_qr`/`std_state`/`std_time_sync`, no-CRT Win9x PE32, MinGW cross-build, Python 3 correctness oracle only.

**Spec:** `docs/superpowers/specs/2026-12-04-z98-p5-m2-bytes-in-out-design.md`

## Global Constraints

- **Self-contained:** this plan and the M2 design spec are the authority. No `examples/P5-M2.txt` dependency is required at execution.
- **Python oracle only:** Python 3 generates/checks corpora and vectors. No Python file, external code, or downloaded data is committed. Record Python version and exact oracle commands in `sf/docs/tech_docs/14_p5_tool_suite.md`. Python is never a performance authority.
- **One M2 plan:** stdlib through resident tray is in scope.
- **Stdlib first:** Tasks 1-7, then one full stdlib gate, seed v159, then apps.
- **Focused testing:** during stdlib work run only the changed library's fixture(s). Do not run the full stdlib gate per module.
- **App work cannot change stdlib:** a stdlib defect reopens the freeze, focused + full gate, and a new seed.
- **Seed counts:** current v158: 76 std files (`std.zig` + 75 `std_*.zig`), by-path 58. M2 adds 9 files (7 public + `std_shell_pal.zig` + `std_resident_pal.zig`). Freeze target is **85 std files**, 84 `std_*.zig`, by-path **67** = 55 public/core + 11 `*_pal` + 1 `std_rootca_data`.
- **Fixed point:** M2 changes only stdlib files; compiler fixed point MUST remain v158 `9b0f17fb245692bd4a93bc8008d4ef7c`. Moving it is a STOP.
- **Stdlib fixtures:** five native fixtures are added. Stdlib pin becomes **389** = 379 `repro/mi_matrix` + 10 `stdlib_test`.
- **Matrix:** `z98drop`, `z98res`, and `z98shot` are Windows-only, so the native example matrix remains **30/30** with three new exclusions. Use the documented per-entry recipe in `README.md`/`docs/sf/QUICK_REF.md`; there is no aggregate runner.
- **Win9x:** no `MSVCRT.DLL`; `check_win9x_imports.sh ... 9x` must pass. Win98 is authoritative; Wine/Xvfb is evidence only.
- **No push / no merge** before operator Win98 signoff. No destructive git.
- **Scope boundary:** no PNG/JPEG, wallpaper, TLS/PQ, or gameplay work.
- **TDD:** stdlib tasks write the failing focused fixture first, implement minimally, run focused GREEN, and commit. App tasks add their focused tier in the same task before commit; they may implement the app surface first because the app does not exist yet.

## Review Focus

- **Boundary split:** delimiter split at every offset must produce identical part data; boundary length is capped at 70 bytes.
- **Path traversal:** `.`, `..`, drive paths, UNC, reserved device names, and `MAX_PATH` overflow must reject or sanitize deterministically.
- **HTTP ambiguity:** bare LF, oversized headers, missing POST `Content-Length`, chunked requests, bad `Expect`, HEAD/body rules, and partial nonblocking sends.
- **Token policy:** missing/mismatched token must reject; 22-char Base64url token must fit the 53-byte QR payload; comparison must not early-exit.
- **Single message loop:** resident must not open `std_gfx`; `WM_SOCKET`, menu, timers, and shutdown all route through one `std_resident` loop.
- **Capture memory:** one top-down DIB, no second full-frame copy; capture above 1600×1200 fails cleanly.

---

### Task 0: Preflight, work compiler, design, and oracle policy

**Files:**
- Create: `docs/superpowers/specs/2026-12-04-z98-p5-m2-bytes-in-out-design.md`
- Create: `docs/superpowers/plans/2026-12-04-z98-p5-m2-bytes-in-out-plan.md`
- Modify: `sf/docs/tech_docs/14_p5_tool_suite.md`

**Interfaces:**
- Consumes: current `zig1_start` seed and repository state.
- Produces: isolated worktree, work compiler, M2 design authority, Python-oracle policy, baseline facts, and exact Win9x import additions.

- [ ] **Step 1: Create the worktree.**

```sh
git worktree add .worktrees/p5-m2-bytes-in-out -b p5/m2-bytes-in-out zig1_start
cd .worktrees/p5-m2-bytes-in-out
```

If the spec/plan are untracked in the main tree, copy them into the worktree before the Task 0 commit. The worktree is the execution root for Tasks 1-13.
- [ ] **Step 2: Build the work compiler.**

```sh
rm -rf /tmp/p5m2_work
bash scripts/seed/build_from_seed.sh release/seed/zig1-seed.tgz /tmp/p5m2_work
ZIG=/tmp/p5m2_work/zig1_5_clean
md5sum "$ZIG"
```

Expected: `9b0f17fb245692bd4a93bc8008d4ef7c`.
- [ ] **Step 3: Record baseline.** Seed v158; std counts 76/75/58; matrix 30/30; stdlib pin 384; clean/dirty status.
- [ ] **Step 4: Record Python oracle.** Run `python3 --version`; record it. State that Python is correctness-only and that transient commands live under `/tmp/m2_oracle`.
- [ ] **Step 5: Write the design and this plan.** The design must be self-contained: contracts, counts, security, config, testing, Python policy, and hardware boundary.
- [ ] **Step 6: Commit docs only.**

```bash
git add docs/superpowers/specs/2026-12-04-z98-p5-m2-bytes-in-out-design.md \
  docs/superpowers/plans/2026-12-04-z98-p5-m2-bytes-in-out-plan.md \
  sf/docs/tech_docs/14_p5_tool_suite.md
git commit -m "docs(p5m2): add M2 design and execution plan"
```

---

### Task 1: `std_http1`

**Files:**
- Create: `sf/src/std_http1.zig`
- Create: `repro/mi_matrix/stdlib_http1_parse_xmod/main.zig`
- Create: `repro/mi_matrix/stdlib_http1_parse_xmod/expected.txt`
- Create: `repro/mi_matrix/stdlib_http1_parse_xmod/expected.rc`
- Modify: `scripts/stdlib/expected_dirs.txt`

**Interfaces:**
- Consumes: no new stdlib module; `std_net` only for `Conn.fd`.
- Produces: spec §8.1 `HttpError`, `Request`, `Conn`, `SendFn`, `parseRequest`, `connMemory`, `connSocket`, `connWithSend`, `flush`, `writeStatus`, `writeHeader`, `endHeaders`, `writeBody`.

- [ ] **Step 1: Write the Python oracle.** Use transient Python 3 `http.client`/`http.server` commands to generate valid request corpora and expected fields. Record the exact command and version in the tech doc. Include split headers, bare LF, 8 KiB cap, missing/invalid `Content-Length`, chunked, `Expect`, boundary extraction, HEAD/body rules, `Content-Length` responses, and method whitelist.
- [ ] **Step 2: Write the failing fixture.** Pin exact method/path/query/content-length/boundary/expect results and exact error classifications. Include a `connWithSend` short-write case that returns 2 bytes, then `WouldBlock`, then succeeds; assert `sent`/`want_write` and final bytes. Also stream a body larger than `out` through repeated `flush` to prove reset/compaction. Add `repro/mi_matrix/stdlib_http1_parse_xmod` to `scripts/stdlib/expected_dirs.txt` before RED.
- [ ] **Step 3: Run focused RED.**

```sh
ZIG=/tmp/p5m2_work/zig1_5_clean
cp sf/src/std*.zig /tmp/p5m2_work/lib/
bash scripts/stdlib/run_fixtures.sh "$ZIG" repro/mi_matrix/stdlib_http1_parse_xmod
```

Expected: FAIL because `std_http1.zig` is absent.
- [ ] **Step 4: Implement the API.** Single-pass, zero-copy tokenizer; `CRLF CRLF` only; reject bare LF; 8 KiB header cap; POST requires `Content-Length`; chunked -> `UnsupportedTransferEncoding`; `Expect: 100-continue`; `Connection: close`; nonblocking `Conn.send`; `would_block`/`sent` resume; HEAD never writes a body.
- [ ] **Step 5: Run focused GREEN.** Same command; expected PASS and exact stdout.
- [ ] **Step 6: Commit.**

```bash
git add sf/src/std_http1.zig repro/mi_matrix/stdlib_http1_parse_xmod scripts/stdlib/expected_dirs.txt
git commit -m "feat(std): add HTTP/1.1 request and response primitives"
```

---

### Task 2: `std_multipart`

**Files:**
- Create: `sf/src/std_multipart.zig`
- Create: `repro/mi_matrix/stdlib_multipart_scan_xmod/main.zig`
- Create: `repro/mi_matrix/stdlib_multipart_scan_xmod/expected.txt`
- Create: `repro/mi_matrix/stdlib_multipart_scan_xmod/expected.rc`
- Modify: `scripts/stdlib/expected_dirs.txt`

**Interfaces:**
- Consumes: `std_http1.Request.boundary`.
- Produces: spec §8.2 `MpEvent`, `Part`, `MpState`, `init`, `feed`, `next`.

- [ ] **Step 1: Write the Python oracle.** Use Python `email.parser` for multipart metadata/body checks and Python `bytes.find` for every delimiter split offset. Generate multi-part, zero-length, quoted filename, missing filename, 8-part accept, 9-part reject, epilogue, boundary-inside-payload, and a 71-byte boundary reject. Record exact commands.
- [ ] **Step 2: Write the failing fixture.** Pin event trace, part metadata, exact data bytes, and malformed cases. Add the fixture to `expected_dirs.txt` before RED.
- [ ] **Step 3: Run focused RED.**

```sh
ZIG=/tmp/p5m2_work/zig1_5_clean
cp sf/src/std*.zig /tmp/p5m2_work/lib/
bash scripts/stdlib/run_fixtures.sh "$ZIG" repro/mi_matrix/stdlib_multipart_scan_xmod
```

Expected: FAIL because `std_multipart.zig` is absent.
- [ ] **Step 4: Implement BMH + carry.** Pattern `CRLF--boundary`; 256-entry shift table; retain last `pattern_len-1` bytes; final `--boundary--`; zero-copy `part_data`; 8 KiB per-part headers; caps 8/64/128/64; boundary cap 70 -> malformed. `feed` emits the first event and retains the chunk; `next` continues.
- [ ] **Step 5: Run focused GREEN.** Same command; expected PASS.
- [ ] **Step 6: Commit.**

```bash
git add sf/src/std_multipart.zig repro/mi_matrix/stdlib_multipart_scan_xmod scripts/stdlib/expected_dirs.txt
git commit -m "feat(std): add streaming multipart parser"
```

---

### Task 3: `std_path83`

**Files:**
- Create: `sf/src/std_path83.zig`
- Create: `repro/mi_matrix/stdlib_path83_sanitize_xmod/main.zig`
- Create: `repro/mi_matrix/stdlib_path83_sanitize_xmod/expected.txt`
- Create: `repro/mi_matrix/stdlib_path83_sanitize_xmod/expected.rc`
- Create: `repro/mi_matrix/win_m2_path83_join_xmod/main.zig`
- Modify: `scripts/stdlib/expected_dirs.txt`

**Interfaces:**
- Consumes: `std_file.exists` and `std_file.openDir` for collision checks.
- Produces: spec §8.3 `PathError`, `sanitizeFilename`, `reserveUnique`.

- [ ] **Step 1: Write the Python reference.** Generate traversal, `..`, `C:`, UNC, reserved-device, long-stem, collision `~1..~9999`, and `MAX_PATH` vectors. Commit only expected Z98 outputs.
- [ ] **Step 2: Write the native sanitize fixture.** Pin sanitized names and rejects in `stdlib_path83_sanitize_xmod`; add it to `expected_dirs.txt` before RED. Native Linux testing covers `sanitizeFilename` only.
- [ ] **Step 3: Write the Windows join/collision fixture.** `win_m2_path83_join_xmod` creates collision files under a temp directory and exercises `reserveUnique` with `\`; it is a cross/Wine test, not in the stdlib pin.
- [ ] **Step 4: Run focused RED.**

```sh
ZIG=/tmp/p5m2_work/zig1_5_clean
cp sf/src/std*.zig /tmp/p5m2_work/lib/
bash scripts/stdlib/run_fixtures.sh "$ZIG" repro/mi_matrix/stdlib_path83_sanitize_xmod
```

Expected: FAIL because `std_path83.zig` is absent.
- [ ] **Step 5: Implement exact rules.** Strip directory components; reject `.`/`..`; map outside `A-Z a-z 0-9 . _ -` to `_`; uppercase; reject reserved device names when the segment before the first dot, after trimming trailing dots and spaces, is a reserved stem; split last dot; 8+3; `~N` collision with stem truncation; 260-byte joined path.
- [ ] **Step 6: Run focused GREEN and Windows cross/Wine join test.** Expected: native PASS; cross build success; Wine stdout `join ok`.

```sh
ROOT="$PWD" DUMP_TARGET=-osw EXTRA_LIBS="" \
  bash scripts/win32_cross/cross_nocrt.sh \
  /tmp/p5m2_work/zig1_5_clean \
  repro/mi_matrix/win_m2_path83_join_xmod/main.zig \
  /tmp/p5m2_pathjoin /tmp/p5m2_pathjoin/prog.exe
xvfb-run -a wine /tmp/p5m2_pathjoin/prog.exe
```
- [ ] **Step 7: Commit.**

```bash
git add sf/src/std_path83.zig repro/mi_matrix/stdlib_path83_sanitize_xmod \
  repro/mi_matrix/win_m2_path83_join_xmod scripts/stdlib/expected_dirs.txt
git commit -m "feat(std): add Win9x-safe path sanitizer"
```

---

### Task 4: `std_shell` + `std_shell_pal`

**Files:**
- Create: `sf/src/std_shell.zig`
- Create: `sf/src/std_shell_pal.zig`
- Create: `repro/mi_matrix/win_m2_shell_xmod/main.zig`
- Modify: `sf/docs/tech_docs/14_p5_tool_suite.md`

**Interfaces:**
- Consumes: `std_os.modulePath`, `std_os.env`, `std_file`.
- Produces: spec §8.4 `ShellError`, `exeDir`, `writableDir`, `ensureDir`, `runKeySet`, `runKeyRemove`, `clipboardSetText`, `shellOpen`.

- [ ] **Step 1: Write the Windows cross fixture.** It prints the exe dir and writable dir and exits 0; it is not added to `expected_dirs.txt`.
- [ ] **Step 2: Implement `std_shell`.** Exe dir from `std_os.modulePath` with `"."` fallback; writable-dir probe (create+delete), `TEMP`, then `C:\WINDOWS\TEMP`; one-level `ensureDir`; Run-key and clipboard/shell-open delegation to PAL.
- [ ] **Step 3: Implement `std_shell_pal`.** `GetModuleFileNameA`, `CreateDirectoryA`, `RegCreateKeyExA`, `RegSetValueExA`, `RegOpenKeyExA`, `RegDeleteValueA`, `RegCloseKey`, clipboard APIs, `ShellExecuteA`. `runKeySet` receives the full quoted command line; the app composes it.
- [ ] **Step 4: Cross-build and Wine run.**

```sh
ROOT="$PWD" DUMP_TARGET=-osw EXTRA_LIBS="-lshell32 -ladvapi32 -luser32" \
  bash scripts/win32_cross/cross_nocrt.sh \
  /tmp/p5m2_work/zig1_5_clean \
  repro/mi_matrix/win_m2_shell_xmod/main.zig \
  /tmp/p5m2_shell /tmp/p5m2_shell/prog.exe
```

Expected: build success; `xvfb-run -a wine /tmp/p5m2_shell/prog.exe` prints a non-empty exe dir and writable dir.
- [ ] **Step 5: Commit.**

```bash
git add sf/src/std_shell.zig sf/src/std_shell_pal.zig repro/mi_matrix/win_m2_shell_xmod
git commit -m "feat(std): add shell and writable-directory helpers"
```

---

### Task 5: `std_resident` + `std_resident_pal`

**Files:**
- Create: `sf/src/std_resident.zig`
- Create: `sf/src/std_resident_pal.zig`
- Create: `repro/mi_matrix/stdlib_resident_dispatch_xmod/main.zig`
- Create: `repro/mi_matrix/stdlib_resident_dispatch_xmod/expected.txt`
- Create: `repro/mi_matrix/stdlib_resident_dispatch_xmod/expected.rc`
- Create: `repro/mi_matrix/win_m2_resident_xmod/main.zig`
- Modify: `scripts/stdlib/expected_dirs.txt`

**Interfaces:**
- Consumes: nothing Windows-specific in the pure dispatch path.
- Produces: spec §8.5 `ResError`, `Ctx`, `Task`, `open`, `openTest`, `run`, `close`, `trayTip`, `menuAdd`, `timerSet`, `dispatchMessage`.

- [ ] **Step 1: Write the pure dispatch fixture.** Use `openTest` with fake tasks; record `init/tick/command/message/shutdown`; dispatch `WM_TIMER`, `WM_COMMAND`, a synthetic socket message, `WM_QUERYENDSESSION`, `WM_ENDSESSION`, and `WM_DESTROY`; assert order. Add the fixture to `expected_dirs.txt` before RED.
- [ ] **Step 2: Run focused RED.**

```sh
ZIG=/tmp/p5m2_work/zig1_5_clean
cp sf/src/std*.zig /tmp/p5m2_work/lib/
bash scripts/stdlib/run_fixtures.sh "$ZIG" repro/mi_matrix/stdlib_resident_dispatch_xmod
```

Expected: FAIL because `std_resident.zig` is absent.
- [ ] **Step 3: Implement pure module.** `std_resident` owns public types, `openTest`, and `dispatchMessage`; `openTest` constructs a static resident with no window/tray/mutex. The PAL is target-neutral at compile time and is only invoked by `open`/`run`.
- [ ] **Step 4: Implement PAL.** Real `extern "stdcall"` `WndProc` definition; hidden overlapped window; Win98 `NOTIFYICONDATAA`; `Shell_NotifyIconA`; `SetForegroundWindow` + `WM_NULL`; `TrackPopupMenu`; `SetTimer`; `CreateMutexA`/`ERROR_ALREADY_EXISTS`; `FindWindowA` + `PostMessage`; session-end shutdown; tray removal.
- [ ] **Step 5: Run focused GREEN and Windows cross build.**

```sh
ZIG=/tmp/p5m2_work/zig1_5_clean
cp sf/src/std*.zig /tmp/p5m2_work/lib/
bash scripts/stdlib/run_fixtures.sh "$ZIG" repro/mi_matrix/stdlib_resident_dispatch_xmod
ROOT="$PWD" DUMP_TARGET=-osw EXTRA_LIBS="-luser32 -lshell32" \
  bash scripts/win32_cross/cross_nocrt.sh \
  "$ZIG" repro/mi_matrix/win_m2_resident_xmod/main.zig \
  /tmp/p5m2_resident /tmp/p5m2_resident/prog.exe
```

Expected: native PASS; native fixture `nm -u` contains no `RegisterClassA`, `Shell_NotifyIconA`, or `LoadIconA`; cross build success.
- [ ] **Step 6: Commit.**

```bash
git add sf/src/std_resident.zig sf/src/std_resident_pal.zig \
  repro/mi_matrix/stdlib_resident_dispatch_xmod \
  repro/mi_matrix/win_m2_resident_xmod scripts/stdlib/expected_dirs.txt
git commit -m "feat(std): add resident tray framework"
```

---

### Task 6: `std_wsa_async` and `std_net` TCP extension

**Files:**
- Create: `sf/src/std_wsa_async.zig`
- Modify: `sf/src/std_net.zig`
- Create: `repro/mi_matrix/stdlib_net_tcp_xmod/main.zig`
- Create: `repro/mi_matrix/stdlib_net_tcp_xmod/expected.txt`
- Create: `repro/mi_matrix/stdlib_net_tcp_xmod/expected.rc`
- Create: `repro/mi_matrix/win_m2_wsa_async_xmod/main.zig`
- Modify: `scripts/stdlib/expected_dirs.txt`

**Interfaces:**
- Consumes: existing `std_net` TCP primitives.
- Produces: spec §8.6 `tcpListen`, `tcpAccept`, `localIp`, `FD_*`, `bindToWindow`, `event`, `eventError`.

- [ ] **Step 1: Write the failing native TCP fixture.** `tcpListen(0, 4)` succeeds on Linux and closes; `formatIp(IpAddr{192,168,1,100})` prints `192.168.1.100`; expected `ok 192.168.1.100`. Add the fixture to `expected_dirs.txt` before RED.
- [ ] **Step 2: Run focused RED.**

```sh
ZIG=/tmp/p5m2_work/zig1_5_clean
cp sf/src/std*.zig /tmp/p5m2_work/lib/
bash scripts/stdlib/run_fixtures.sh "$ZIG" repro/mi_matrix/stdlib_net_tcp_xmod
```

Expected: FAIL because `tcpListen` is absent.
- [ ] **Step 3: Implement `std_net` wrappers.** Reuse `createTcpServer`/`bindListen`/`accept`; do not add a second socket layer. `tcpAccept` maps `WouldBlock` to `null`; other failures map. Add `localIp` with exact dotted-octet mapping and non-loopback preference.
- [ ] **Step 4: Implement `std_wsa_async`.** `WSAAsyncSelect`; `FD_ACCEPT|FD_READ|FD_WRITE|FD_CLOSE`; `WSAGETSELECTEVENT`/`ERROR` equivalents; no blocking calls.
- [ ] **Step 5: Run focused GREEN and Windows cross build.**

```sh
ZIG=/tmp/p5m2_work/zig1_5_clean
cp sf/src/std*.zig /tmp/p5m2_work/lib/
bash scripts/stdlib/run_fixtures.sh "$ZIG" repro/mi_matrix/stdlib_net_tcp_xmod
ROOT="$PWD" DUMP_TARGET=-osw EXTRA_LIBS="-lwsock32" \
  bash scripts/win32_cross/cross_nocrt.sh \
  "$ZIG" repro/mi_matrix/win_m2_wsa_async_xmod/main.zig \
  /tmp/p5m2_wsa /tmp/p5m2_wsa/prog.exe
```

Expected: native PASS; cross build success. Record `localIp` non-loopback selection and `127.0.0.1` fallback as Wine/operator evidence; it is not a deterministic gate.
- [ ] **Step 6: Commit.**

```bash
git add sf/src/std_net.zig sf/src/std_wsa_async.zig \
  repro/mi_matrix/stdlib_net_tcp_xmod \
  repro/mi_matrix/win_m2_wsa_async_xmod scripts/stdlib/expected_dirs.txt
git commit -m "feat(std): add nonblocking TCP and WSAAsyncSelect"
```

---

### Task 7: `std_gdi_capture`

**Files:**
- Create: `sf/src/std_gdi_capture.zig`
- Create: `repro/mi_matrix/win_m2_capture_xmod/main.zig`

**Interfaces:**
- Consumes: `std_bmp` for the test output.
- Produces: spec §8.7 `CapError`, `Capture`, `screen`, `release`, `drawCursor`.

- [ ] **Step 1: Implement capture.** `GetSystemMetrics`; reject >1600×1200; `GetDC(NULL)`; `CreateCompatibleDC`; `CreateDIBSection` 24bpp `BI_RGB`, negative height; `BitBlt SRCCOPY`; `GdiFlush`; restore/delete DCs; return DIB. The arena is reserved/unused.
- [ ] **Step 2: Implement `release` and `drawCursor`.** `release` deletes the DIB. `drawCursor` creates a temporary DC, selects the DIB, and uses `DrawIconEx`. `GetCursorInfo` is resolved at runtime via `LoadLibraryA`/`GetProcAddress` and is not a static import; if unavailable (Win98), return `CursorFailed` and leave pixels unchanged.
- [ ] **Step 3: Write the Windows cross/Wine probe.** Capture under a 1024×768 Xvfb screen and write a BMP through `std_bmp`; parse width/height/stride/header/file size. Hardware pixel check remains PENDING.
- [ ] **Step 4: Run cross/Wine evidence with exact geometry.**

```sh
ROOT="$PWD" DUMP_TARGET=-osw EXTRA_LIBS="-luser32 -lgdi32" \
  bash scripts/win32_cross/cross_nocrt.sh \
  /tmp/p5m2_work/zig1_5_clean \
  repro/mi_matrix/win_m2_capture_xmod/main.zig \
  /tmp/p5m2_capture /tmp/p5m2_capture/prog.exe
xvfb-run -a -s "-screen 0 1024x768x24" wine /tmp/p5m2_capture/prog.exe
```

Expected: width 1024, height 768, 24 bpp, stride 3072, header 54, file size `54 + 768*3072`.
- [ ] **Step 5: Commit.**

```bash
git add sf/src/std_gdi_capture.zig repro/mi_matrix/win_m2_capture_xmod
git commit -m "feat(std): add GDI screen capture"
```

---

### Task 8: Stdlib freeze, full gate, seed v159

**Files:**
- Modify: `README.md`, `docs/sf/QUICK_REF.md`, `release/seed/CHANGELOG.md`
- Modify: `release/seed/zig1-seed.tgz`, `release/seed/zig1_seed_w9.zip`
- Modify: `scripts/seed/archive_seed.sh`, `scripts/seed/build_from_seed.sh` current-count comments only

**Interfaces:**
- Consumes: Tasks 1-7.
- Produces: one full stdlib gate, seed v159, archive/zip/manifest records.

- [ ] **Step 1: Freeze stdlib.** No further `sf/src/std_*.zig` change after this step without reopening Task 8.
- [ ] **Step 2: Build the gate compiler and refresh its lib.**

```sh
rm -rf /tmp/p5m2_std
bash scripts/seed/build_from_seed.sh release/seed/zig1-seed.tgz /tmp/p5m2_std
ZIG=/tmp/p5m2_std/zig1_5_clean
GEN=/tmp/p5m2_std/gen
cp sf/src/std*.zig /tmp/p5m2_std/lib/
```

- [ ] **Step 3: Run the full stdlib gate once.**

```sh
bash scripts/stdlib/verify_stdlib.sh "$ZIG"
```

Expected: `STDLIB GATE OK`; 389 fixtures PASS; 10 crosscheck PASS.
- [ ] **Step 4: Rotate seed v159.**

```sh
bash scripts/seed/archive_seed.sh "$ZIG" "$GEN" release/seed/zig1-seed.tgz \
  --update-changelog --win9x-zip release/seed/zig1_seed_w9.zip
```

- [ ] **Step 5: Verify the archive.** Confirm archive/zip `lib/` has 85 std files (`std.zig` + 84 `std_*.zig`), manifest matches, and the archived binary md5 is `9b0f17fb245692bd4a93bc8008d4ef7c`. Record archive/zip/manifest md5s and `gen/` counts. M2 is stdlib-only; if the fixed point moves, STOP.
- [ ] **Step 6: Update current-seed records.** README/QUICK_REF/CHANGELOG: v159, 85 files, 84 `std_*.zig`, by-path 67 (55 public/core + 11 `*_pal` + 1 internal data). Update current-count comments only; historical counts stay historical.
- [ ] **Step 7: Commit.**

```bash
git add README.md docs/sf/QUICK_REF.md release/seed/CHANGELOG.md \
  scripts/seed/archive_seed.sh scripts/seed/build_from_seed.sh \
  release/seed/zig1-seed.tgz release/seed/zig1_seed_w9.zip
git commit -m "chore(seed): rotate M2 stdlib and seed v159"
```

---

### Task 9: `z98shot` application

**Files:**
- Create: `examples/z98/z98shot/main.zig`
- Create: `examples/z98/z98shot/README.md`
- Create: `examples/z98/z98shot/tests/tier_shot.sh`
- Modify: `sf/docs/tech_docs/14_p5_tool_suite.md`

**Interfaces:**
- Consumes: seed v159; `std_gdi_capture`, `std_bmp`, `std_path83`, `std_shell`, `std_os`, `std_time`, `std_debug`.
- Produces: `z98shot.exe` modes and focused tier.

- [ ] **Step 1: Write the app against seed v159.** Implement `--out DIR`, `--delay MS`, `--cursor`; `std.os.initArgs`; read `resident.ini` from the writable dir with `[shot] outdir`, `[shot] delay` (milliseconds), `[shot] cursor`; missing config defaults to `C:\OUTBOX`, 0 ms, cursor off; `std_shell.ensureDir`; trap handler with `crash.dmp`/`crash.log`; output `SHOT.BMP` via `std_path83.reserveUnique`.
- [ ] **Step 2: Write capture.** `std_gdi_capture.screen`; optional `drawCursor`; `std_bmp.write24Header`; rows from `height-1` down to 0; `writeRow`; `finish`. No PNG.
- [ ] **Step 3: Write the focused tier.** Build `$OUT/z98shot.exe` with `DUMP_TARGET=-osw EXTRA_LIBS="-luser32 -lgdi32 -lshell32 -ladvapi32"`; import gate; Wine/Xvfb run at 1024×768; parse BMP header, 24-bit, bottom-up, stride 3072; hardware pixel check PENDING.
- [ ] **Step 4: Run the tier.**

```sh
ZIG=/tmp/p5m2_std/zig1_5_clean OUT=/tmp/p5m2_shot \
  sh examples/z98/z98shot/tests/tier_shot.sh
```

Expected: `TIER_SHOT PASS`; hardware lines recorded PENDING.
- [ ] **Step 5: Commit.**

```bash
git add examples/z98/z98shot sf/docs/tech_docs/14_p5_tool_suite.md
git commit -m "example(p5m2): add z98shot screenshot tool"
```

---

### Task 10: `z98drop` application

**Files:**
- Create: `examples/z98/z98drop/main.zig`
- Create: `examples/z98/z98drop/drop.zig`
- Create: `examples/z98/z98drop/README.md`
- Create: `examples/z98/z98drop/tests/tier_drop.sh`
- Modify: `sf/docs/tech_docs/14_p5_tool_suite.md`

**Interfaces:**
- Consumes: seed v159; `std_resident`, `std_wsa_async`, `std_http1`, `std_multipart`, `std_path83`, `std_state`, `std_file`, `std_net`, `std_shell`, `std_rand`.
- Produces: shared drop engine used by `z98drop` and `z98res`, plus focused tier.

- [ ] **Step 1: Implement the drop engine.** Routes `/`, `/shots`, `/shots/<name>`, `/upload?t=TOKEN`; 4 connections; per-connection temp `PART0.TMP`..`PART3.TMP`; 16 KiB body/8 KiB header buffers; 10 s header/30 s body/10 min total; 32 MiB default/64 MiB hard cap; `Connection: close`; HEAD/Content-Length rules. `drop.zig` also exposes `pub fn qrUrlFits(url: []const u8) bool` (`url.len <= 53`) for the shared tray QR.
- [ ] **Step 2: Implement token/state.** 128-bit token as 22-char Base64url; `CryptGenRandom` when available; xorshift fallback seeded from `highRes`, `ticksMs`, process id, cursor position, and memory stats; `drop.state` via `std_state`; single-loop XOR token compare with no early exit; record a code-review note and equal/mismatch vectors.
- [ ] **Step 3: Implement upload/download.** Multipart stream to the connection temp; abort deletes; `.bk` rename sequence; safe 8.3 name; list/fetch outbox BMPs with `Content-Type: image/bmp`.
- [ ] **Step 4: Implement the foreground app.** `z98drop` uses `std_resident` with one drop task, no tray; logs to `drop.log`; config `[drop] host/port/inbox/outbox/max_file_mb/max_conn`.
- [ ] **Step 5: Write the focused tier.** Build `$OUT/z98drop.exe` with `DUMP_TARGET=-osw EXTRA_LIBS="-lwsock32 -luser32 -lshell32 -ladvapi32"`; import gate; Wine + `curl` multipart upload, wrong/missing token, traversal attempt, concurrent uploads, list/download BMP. Native parser fixtures remain the hard parser gates.
- [ ] **Step 6: Run the tier.**

```sh
ZIG=/tmp/p5m2_std/zig1_5_clean OUT=/tmp/p5m2_drop \
  sh examples/z98/z98drop/tests/tier_drop.sh
```

Expected: `TIER_DROP PASS`; hardware lines PENDING.
- [ ] **Step 7: Commit.**

```bash
git add examples/z98/z98drop sf/docs/tech_docs/14_p5_tool_suite.md
git commit -m "example(p5m2): add z98drop LAN transfer"
```

---

### Task 11: `z98res` resident hub

**Files:**
- Create: `examples/z98/z98res/main.zig`
- Create: `examples/z98/z98res/README.md`
- Create: `examples/z98/z98res/WIN98.md`
- Create: `examples/z98/z98res/tests/tier_res.sh`
- Modify: `examples/z98/z98drop/drop.zig` (shared `qrUrlFits` helper)
- Modify: `sf/docs/tech_docs/14_p5_tool_suite.md`

**Interfaces:**
- Consumes: seed v159; `std_resident`, `std_shell`, `std_net`, `std_qr`, `std_bmp`, `std_time_sync`, `std_state`, `std_gdi_capture`; shared `../z98drop/drop.zig`; shared shot writer.
- Produces: resident tray hub, three tasks, menu, install/uninstall/self-test.

- [ ] **Step 1: Implement config/state.** `resident.ini` keys per spec §9.3; `[drop] host` optional; time uses `z98time.ini` with the exact M1 keys in spec §9.3; `ensureDir` for state/inbox/outbox; `resident.log`; crash files.
- [ ] **Step 2: Implement tasks.** Clock: 30 s retry -> 24 h `timeEnsure`; Drop: 1 s housekeeping + `WM_SOCKET`; Shot: on-demand capture. Three `std_resident.Task` entries.
- [ ] **Step 3: Implement tray menu.** Show URL/QR; Open inbox; Open outbox; Capture; Sync time; Start with Windows toggle; Exit. `WM_COMMAND` broadcast; tasks ignore unknown IDs.
- [ ] **Step 4: Implement URL/QR.** Use `[drop] host` only if dotted IPv4 <= 15 chars, else `std_net.localIp`; URL `http://HOST:PORT/?t=TOKEN`; if > 53 bytes, show error and skip QR. Add `pub fn qrUrlFits(url: []const u8) bool` returning `url.len <= 53`; test a synthetic 53-byte accept and 54-byte reject through it. Otherwise write `qr.bmp` via `std_qr`/`std_bmp`; clipboard; `std_shell.shellOpen`.
- [ ] **Step 5: Implement lifecycle.** Single instance via mutex/FindWindow; `--install`/`--uninstall` Run key with quoted absolute exe path; `WM_QUERYENDSESSION` flush; `WM_ENDSESSION` close sockets/remove tray; `WM_DESTROY` quit; `--self-test` uses `openTest`, skips `Shell_NotifyIconA`, ticks 100 times.
- [ ] **Step 6: Write the tier.** Build `$OUT/z98res.exe` with `DUMP_TARGET=-osw EXTRA_LIBS="-luser32 -lshell32 -lwsock32 -ladvapi32 -lgdi32"`; import gate; Wine `--self-test`, install/uninstall, QR write; hardware tray/phone PENDING.
- [ ] **Step 7: Run the tier.**

```sh
ZIG=/tmp/p5m2_std/zig1_5_clean OUT=/tmp/p5m2_res \
  sh examples/z98/z98res/tests/tier_res.sh
```

Expected: `TIER_RES PASS`; hardware lines PENDING.
- [ ] **Step 8: Commit.**

```bash
git add examples/z98/z98res sf/docs/tech_docs/14_p5_tool_suite.md
git commit -m "example(p5m2): add z98res resident hub"
```

---

### Task 12: Win9x integration, docs, and operator checklist

**Files:**
- Modify: `scripts/win32_cross/check_win9x_imports.sh`
- Modify: `README.md`, `docs/sf/QUICK_REF.md`, `sf/docs/tech_docs/14_p5_tool_suite.md`
- Modify: app `WIN98.md` files if gaps found

**Interfaces:**
- Consumes: Tasks 9-11.
- Produces: exact import whitelist, counts, matrix record, corpus classification, operator checklist.

- [ ] **Step 1: Add exact import gates.** Add `SHELL32` and `ADVAPI32` cases and the exact symbol table in spec §13. Add `WSAAsyncSelect`, `gethostname`, `CreateDIBSection`, `GdiFlush`, `GetSystemMetrics`, `DrawIconEx`, `CreateMutexA`, `FindWindowA`, `GetCurrentProcessId`, `CryptAcquireContextA`, `CryptGenRandom`, `CryptReleaseContext`, tray/menu/timer APIs, and the remaining spec §13 symbols. Do not add `GetCursorInfo`; it is dynamically resolved. Run each app gate:

```sh
bash scripts/win32_cross/check_win9x_imports.sh /tmp/p5m2_shot/z98shot.exe 9x
bash scripts/win32_cross/check_win9x_imports.sh /tmp/p5m2_drop/z98drop.exe 9x
bash scripts/win32_cross/check_win9x_imports.sh /tmp/p5m2_res/z98res.exe 9x
```

Expected: `IMPORT GATE PASS (9x)`.
- [ ] **Step 2: Matrix and counts.** Confirm native matrix **30/30** over the exact 30-entry list in spec §14, using the per-entry `README.md`/`QUICK_REF.md` recipe; record `z98drop`/`z98res`/`z98shot` as Windows-only non-matrix. Confirm stdlib 389; seed v159; 85/84/67.
- [ ] **Step 2a: Run the exact 30-entry matrix dump/gcc/link loop.**

```sh
ZIG=/tmp/p5m2_std/zig1_5_clean
OUT=/tmp/p5m2_matrix
for d in days_in_month fibonacci func_ptr_return game_of_life heapsort hello \
  json_parser json_parser_upgraded json_parser_workaround lisp_interpreter \
  lisp_interpreter_adv lisp_interpreter_curr lisp_interpreter_upgraded lzw \
  mandelbrot mud_server prime quicksort rogue_mud rogue_mud_upgraded \
  sort_strings tco_defer tco_factorial tco_return_try z98time z9gb z9git \
  z9play z9torr z9zstddecomp; do
  rm -rf "$OUT/$d"; mkdir -p "$OUT/$d"
  "$ZIG" -o "$OUT/$d" "examples/z98/$d/main.zig" || exit 1
  (cd "$OUT/$d" && gcc -m32 -std=c89 -O0 -c *.c && sh build_target.sh linux prog) || exit 1
done
```

Expected: all 30 entries dump/gcc/link; record any entry-specific extra libs from its README.
- [ ] **Step 3: Corpus classification.** Set `ZIG=/tmp/p5m2_std/zig1_5_clean`; run `bash scripts/corpus/classify "$ZIG" /tmp/p5m2_corpus.txt`; record the new `win_m2_*` and app dirs; require 0 ICE/0 CRASH. If a Windows-only dir is a native FAIL, record it as an expected Windows-only classification rather than silently excluding it.
- [ ] **Step 4: Operator checklist.** Tray icon/menu; QR scan; upload to `C:\INBOX`; screenshot to `C:\OUTBOX`; browser download; shutdown flush; Run-key install/uninstall; 100-tick idle CPU; P2 throughput; all hardware `PENDING`.
- [ ] **Step 5: Commit.**

```bash
git add scripts/win32_cross/check_win9x_imports.sh README.md \
  docs/sf/QUICK_REF.md sf/docs/tech_docs/14_p5_tool_suite.md \
  examples/z98/z98res examples/z98/z98drop examples/z98/z98shot
git commit -m "docs(p5m2): add Win9x M2 operator notes"
```

---

### Task 13: Final review and hardware STOP

**Files:**
- Read: all M2 changes
- Modify: only review fixes if required
- Hardware: operator Win98

**Interfaces:**
- Consumes: Tasks 0-12.
- Produces: final review verdict, operator signoff record, merge decision.

- [ ] **Step 1: Re-run the focused evidence.** Five native stdlib fixtures, full stdlib/seed evidence, all three app tiers, import gates, example matrix, corpus classification.
- [ ] **Step 2: Dispatch the SDD final reviewer.** Review the M2 spec, plan, stdlib, apps, seed v159, docs, and hardware checklist. No self-approval.
- [ ] **Step 3: Fix Critical/Important findings only.** Any stdlib fix reopens Task 8 and rotates a new seed.
- [ ] **Step 4: STOP for operator hardware.** Record PENDING until the operator tests on real Win98.
- [ ] **Step 5: Merge only after signoff.** No push.

---

## Self-review

- **Spec coverage:** design §§8-17 map to Tasks 1-13; P5-M2 exit criteria map to Tasks 9-13 and hardware STOP.
- **Type consistency:** `std_net.Socket`, `IpAddr`, `std_resident.Ctx/Task`, `std_http1.Conn/SendFn`, `std_multipart.MpState`, `std_gdi_capture.Capture` are named consistently across tasks.
- **Counts:** current 76/75/58 + 9 new files = 85/84/67; stdlib pin 384 + 5 native fixtures = 389; matrix 30/30.
- **Review Focus tests:** boundary split/boundary cap (Task 2), path traversal (Task 3), HTTP ambiguity/short write (Task 1), token/QR capacity (Task 10/11), single loop (Task 5 + 11), capture memory/geometry (Task 7/9).
- **Python policy:** oracle commands recorded; no Python files committed; performance remains Z98/hardware.
- **Executability:** Task 0 builds the work compiler; all Windows cross commands specify `DUMP_TARGET=-osw` and `EXTRA_LIBS`; Task 12 gives exact import-gate commands and corpus classification.
