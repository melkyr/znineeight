# Z98 P5-M2 Bytes In / Bytes Out Implementation Plan

**Status:** CLOSED — operator ruling 2026-12-20

Operator ruled this plan finished and closed. Completed work and noted residuals/operator-pending items are accepted; unchecked boxes are SDD bookkeeping, not authorized pending work. Future work requires a new plan. Accepted completion: implementation and Task 16 review clean; remaining Win98 hardware, MSVC6, throughput/cursor operator closeout items are accepted as operator-pending/deferred and closed under this plan.

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Deliver the M2 resident transfer demo: `z98res` tray hub, `z98drop` LAN upload/download, and `z98shot` screenshot export, built from seven new stdlib mechanisms plus a `std_net` TCP extension and a shared Win32 binding-ownership layer.

**Architecture:** Stdlib-first. Native pure modules get deterministic fixtures; Windows-only modules get cross-build/import-gate/Wine evidence. Task 8 froze seed **v159**. Task 10 captures the binding baseline and pauses the app work. Task 11 establishes one declaration owner per Win32 header family, runs the full stdlib gate once, and rotates seed **v160**. Tasks 12-13 continue `z98drop` and `z98res` as `-p2` tasks on v160. The resident owns one message loop and never opens a `std_gfx` window.

**Tech Stack:** Z98 → C89, existing `std_net`/`std_file`/`std_os`/`std_bmp`/`std_qr`/`std_state`/`std_time_sync`, shared Win32 declaration modules, no-CRT Win9x PE32, MinGW cross-build, Python 3 correctness oracle only.

**Spec:** `docs/superpowers/specs/2026-12-04-z98-p5-m2-bytes-in-out-design.md`

**Binding ownership:** Task 10 creates `docs/superpowers/specs/2026-12-04-z98-win32-binding-ownership-baseline.md`; Task 11 maintains `docs/superpowers/specs/2026-12-04-z98-win32-binding-ownership-design.md`.

## Global Constraints

- **Self-contained:** this plan and the M2 design spec are the authority. No `examples/P5-M2.txt` dependency is required at execution.
- **Python oracle only:** Python 3 generates/checks corpora and vectors. No Python file, external code, or downloaded data is committed. Record Python version and exact oracle commands in `sf/docs/tech_docs/14_p5_tool_suite.md`. Python is never a performance authority.
- **One M2 plan:** stdlib through resident tray is in scope.
- **Stdlib first:** Tasks 1-7, Task 8 full stdlib gate and seed v159; Task 11 reopens the stdlib freeze for binding-ownership changes, runs the full gate once, and rotates v160; Tasks 12-13 continue the apps on v160.
- **Focused testing:** during stdlib work run only the changed library's fixture(s). Do not run the full stdlib gate per module.
- **App work cannot change stdlib:** a stdlib defect reopens Task 11, focused + full gate, and a new seed.
- **Seed counts:** Task 8 produced **v159**: 85 std files (`std.zig` + 84 `std_*.zig`), by-path 67 = 55 public/core + 11 `*_pal` + 1 `std_rootca_data`. Task 11 decides the exact post-binding module count; Task 11g must derive it from `sf/src/std*.zig` and update all current-count records before rotating v160.
- **Fixed point:** M2 changes only stdlib files; compiler fixed point MUST remain `9b0f17fb245692bd4a93bc8008d4ef7c` across v159 and v160. Moving it is a STOP.
- **Stdlib fixtures:** Task 8 reached **389** = 379 `repro/mi_matrix` + 10 `stdlib_test`. Task 10 adds a Windows-only shell/resident conflict repro (not in the stdlib pin). Task 11 may add binding fixtures; the final pin is recorded in Task 11g and Task 14.
- **Win32 ownership:** one declaration owner per Win32 symbol; no monolithic all-Windows module; shared declaration modules contain declarations/constants/layouts only; no Windows-calling wrapper bodies; no unconditional Windows headers in shared declaration modules; each PAL keeps its header/prelude and `@isWindows` behavior.
- **App continuation:** the current `z98drop` draft is paused, not discarded. Task 12 reuses it as `z98drop-p2`; Task 13 builds `z98res-p2`; `z98shot` is revalidated on v160 in Task 11g.
- **Matrix:** `z98drop`, `z98res`, and `z98shot` are Windows-only, so the native example matrix remains **30/30** with three new exclusions. Use the documented per-entry recipe in `README.md`/`docs/sf/QUICK_REF.md`; there is no aggregate runner.
- **Win9x:** no `MSVCRT.DLL`; `check_win9x_imports.sh ... 9x` must pass. Win98 is authoritative; Wine/Xvfb is evidence only.
- **No push / no merge** before operator Win98 signoff. No destructive git.
- **Scope boundary:** no PNG/JPEG, wallpaper, TLS/PQ, or gameplay work.
- **TDD:** stdlib and binding tasks write the failing focused fixture first, implement minimally, run focused GREEN, and commit. App-continuation tasks add their focused tier in the same task before commit; they may reuse the paused app surface because it already exists.

## Review Focus

- **Boundary split:** delimiter split at every offset must produce identical part data; boundary length is capped at 70 bytes.
- **Path traversal:** `.`, `..`, drive paths, UNC, reserved device names, and `MAX_PATH` overflow must reject or sanitize deterministically.
- **HTTP ambiguity:** bare LF, oversized headers, missing POST `Content-Length`, chunked requests, bad `Expect`, HEAD/body rules, and partial nonblocking sends.
- **Token policy:** missing/mismatched token must reject; 22-char Base64url token must fit the 53-byte QR payload; comparison must not early-exit.
- **Single message loop:** resident must not open `std_gfx`; `WM_SOCKET`, menu, timers, and shutdown all route through one `std_resident` loop.
- **Capture memory:** one top-down DIB, no second full-frame copy; capture above 1600×1200 fails cleanly.
- **Win32 ownership:** one declaration owner per symbol; no incompatible duplicate signatures; combined import fixtures must fail on the old declarations and pass after the binding fix.
- **Target-neutrality:** shared declaration modules must not inject Windows headers into native builds; `std_resident` must remain natively importable.
- **Header-provider integrity:** binding changes must not weaken direct-call selection or hide unresolved header/provider gaps.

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

- [ ] **Step 1: Freeze stdlib.** No further `sf/src/std_*.zig` change after this step without reopening the freeze via Task 11.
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

### Task 10: Win32 binding baseline and app-work freeze

**Files:**
- Create: `docs/superpowers/specs/2026-12-04-z98-win32-binding-ownership-baseline.md`
- Create: `repro/mi_matrix/win_m2_shell_resident_xmod/main.zig`
- Create: `repro/mi_matrix/win_m2_shell_resident_xmod/NOTES.md`

**Interfaces:**
- Consumes: Tasks 0-9; the exploration already performed for M2.
- Produces: written binding baseline, durable shell+resident conflict repro, paused app state, and exact evidence for Task 11.

- [ ] **Step 1: Write the baseline document.** Record the existing exploration rather than repeating it:
  - declaration inventory: about 200 unique Win32 extern names
  - 48 duplicated names, 69 extra declaration lines, 26 duplicated type names
  - duplicate clusters: loader 5-way; window/message 3-4-way; clipboard 2-way; GDI 2-way; DDraw vtables; QPC; POSIX open/close
  - 25 used names absent from `win32_extern_header_map`
  - `Shell_NotifyIconA` hard conflict: `std_shell_pal.zig:8` (`shellapi.h`) vs `std_resident_pal.zig:22,139`
  - target-neutral vs Windows-only classification
  - import graph and untested combinations
  - compiler constraints: `@cInclude`, direct-call provider map, `@isWindows`, Win9x/MinGW
  - candidate boundaries, not yet frozen
- [ ] **Step 2: Add the durable conflict repro.** `repro/mi_matrix/win_m2_shell_resident_xmod/main.zig` must import both `std_shell` and `std_resident`, call `resident.openTest(...)`, and call `shell.ensureDir(...)`. It is a Windows cross fixture; do not add it to `scripts/stdlib/expected_dirs.txt`. `NOTES.md` records seed v159 and the current expected failure.
- [ ] **Step 3: Record the current failure.**

```sh
ROOT="$PWD" DUMP_TARGET=-osw EXTRA_LIBS="-luser32 -lshell32 -ladvapi32" \
  bash scripts/win32_cross/cross_nocrt.sh /tmp/p5m2_std/zig1_5_clean \
  repro/mi_matrix/win_m2_shell_resident_xmod/main.zig \
  /tmp/p5m2_shell_resident /tmp/p5m2_shell_resident/prog.exe
```

Expected: `XRUNRC=GCCFAIL` with conflicting `Shell_NotifyIconA` types.
- [ ] **Step 4: Record the paused app state.**
  - `z98shot` is committed at `ef91eb48`; it imports shell but not resident.
  - `z98drop` draft is uncommitted and cannot compile.
  - `z98res` is not started and would inherit the same conflict.
  - Seed remains v159; no product/seed change in this task.
- [ ] **Step 5: Commit.**

```bash
git add docs/superpowers/specs/2026-12-04-z98-win32-binding-ownership-baseline.md \
  repro/mi_matrix/win_m2_shell_resident_xmod
git commit -m "docs(p5m2): add Win32 binding baseline"
```

---

### Task 11: Win32 binding ownership

**Files:**
- Create: `docs/superpowers/specs/2026-12-04-z98-win32-binding-ownership-design.md`
- Create: shared declaration modules frozen by Task 11a, candidate names:
  - `sf/src/std_win32_shell.zig`
  - `sf/src/std_win32_base.zig`
  - `sf/src/std_win32_gdi.zig`
  - `sf/src/std_win32_ddraw.zig`
  - `sf/src/std_win32_audio.zig`
  - `sf/src/std_win32_input.zig`
- Modify: PALs and Windows-only modules selected by 11a/11b
- Create: `scripts/stdlib/check_win32_bindings.sh`
- Modify: `scripts/stdlib/verify_stdlib.sh`
- Create/Modify: binding fixtures and the Task 10 conflict repro
- Modify: `README.md`, `docs/sf/QUICK_REF.md`, `release/seed/CHANGELOG.md`, seed archives, seed-count comments

**Interfaces:**
- Consumes: Task 10 baseline and conflict repro.
- Produces: one declaration owner per Win32 symbol, shared declaration modules, combined-import fixtures, binding gate, full stdlib gate, seed v160.

- [ ] **Step 11a / I1: Freeze the ownership map.** Update the binding design with:
  - exact symbol -> owner module map
  - exact module names and responsibilities
  - canonical signatures
  - header/provider per symbol
  - target tier: base/target-neutral vs Windows-only
  - migration order
  - deferred/NO-GO symbols
  - which PALs keep local declarations
  - exact new module count and seed-count delta

  No code. End with GO/NO-GO. Commit docs only with `docs(p5m2): freeze Win32 binding ownership`.
- [ ] **Step 11b / I2: Resolve high-risk exceptions.** Study only the unresolved high-risk areas: DDraw duplicate vtables, audio, input, and any signature drift I1 cannot settle. Choose migrate-now or explicit NO-GO/defer for each. No code. Commit docs only.
- [ ] **Step 11c: Shell/tray pilot.** Create the shared shell/tray declaration owner and migrate `std_shell_pal` and `std_resident_pal`. Remove or reconcile the conflicting `Shell_NotifyIconA` declaration exactly as I1 froze. Make the Task 10 conflict repro build and run. Run focused shell, resident, and combined fixtures. No full gate.
- [ ] **Step 11d: Base declarations.** Follow I1. Create the shared base declaration owner only if approved. Migrate only the approved overlapping declarations in `std_os_pal`, `std_file_pal`, `std_time_pal`, `std_page_pal`, `std_stdin_pal`. Keep native/Linux builds working. Focused tests only.
- [ ] **Step 11e: GDI/capture/clipboard.** Follow I1. Create the shared GDI declaration owner only if approved. Migrate the approved duplicated declarations in `std_gdi_capture` and `std_gfx_pal`. Add a combined GDI/shell or GDI/gfx fixture as I1 requires. Focused tests only.
- [ ] **Step 11f: DDraw/audio/input.** Follow I2. Migrate only what 11b proved safe. For each deferred subsystem, record explicit NO-GO and leave a durable note; do not force a merge. Focused tests only for migrated subsystems.
- [ ] **Step 11g: Binding gate, full gate, seed v160, z98shot revalidation.**
  1. Create `scripts/stdlib/check_win32_bindings.sh`: fail on duplicate symbols with incompatible signatures, multiple owners, missing owner entries, or target-tier violations.
  2. Wire it into `scripts/stdlib/verify_stdlib.sh`.
  3. Run all focused binding fixtures.
  4. Build the gate compiler and run the full stdlib gate once:
     ```sh
     rm -rf /tmp/p5m2_binding_std
     bash scripts/seed/build_from_seed.sh release/seed/zig1-seed.tgz /tmp/p5m2_binding_std
     ZIG=/tmp/p5m2_binding_std/zig1_5_clean
     GEN=/tmp/p5m2_binding_std/gen
     cp sf/src/std*.zig /tmp/p5m2_binding_std/lib/
     bash scripts/stdlib/verify_stdlib.sh "$ZIG"
     ```
     Expected: `STDLIB GATE OK`; binary md5 remains `9b0f17fb245692bd4a93bc8008d4ef7c`.
  5. Rotate seed v160:
     ```sh
     bash scripts/seed/archive_seed.sh "$ZIG" "$GEN" release/seed/zig1-seed.tgz \
       --update-changelog --win9x-zip release/seed/zig1_seed_w9.zip
     ```
  6. Verify archive/zip/manifest and derive the exact current file counts from `sf/src/std*.zig`. Update README/QUICK_REF/CHANGELOG and current-count comments; historical counts stay historical.
  7. Rebuild and re-run the `z98shot` tier against v160:
     ```sh
     ZIG=/tmp/p5m2_binding_std/zig1_5_clean OUT=/tmp/p5m2_shot_v160 \
       sh examples/z98/z98shot/tests/tier_shot.sh
     ```
     Expected: `TIER_SHOT PASS`; no z98shot source change unless the binding API requires it.
  8. Commit with `chore(std): establish Win32 binding ownership and seed v160`.

---

### Task 12: `z98drop-p2`

**Files:**
- Modify/Create: `examples/z98/z98drop/main.zig`
- Modify/Create: `examples/z98/z98drop/drop.zig`
- Create: `examples/z98/z98drop/README.md`
- Create: `examples/z98/z98drop/tests/tier_drop.sh`
- Modify: `sf/docs/tech_docs/14_p5_tool_suite.md`

**Interfaces:**
- Consumes: seed v160; Task 11 shared bindings; `std_resident`, `std_wsa_async`, `std_http1`, `std_multipart`, `std_path83`, `std_state`, `std_file`, `std_net`, `std_shell`, `std_rand`.
- Produces: shared drop engine used by `z98drop-p2` and `z98res-p2`, plus focused tier.

- [ ] **Step 1: Reconcile the paused draft.** Reuse the uncommitted `z98drop` files where valid; do not discard them. Fix only what the binding change or v160 requires.
- [ ] **Step 2: Implement the drop engine.** Routes `/`, `/shots`, `/shots/<name>`, `/upload?t=TOKEN`; 4 connections; per-connection temp `PART0.TMP`..`PART3.TMP`; 16 KiB body/8 KiB header buffers; 10 s header/30 s body/10 min total; 32 MiB default/64 MiB hard cap; `Connection: close`; HEAD/Content-Length rules. `drop.zig` exposes `pub fn qrUrlFits(url: []const u8) bool` (`url.len <= 53`) for Task 13.
- [ ] **Step 3: Implement token/state.** 128-bit token as 22-char Base64url; `CryptGenRandom` when available; xorshift fallback seeded from `highRes`, `ticksMs`, process id, cursor position, and memory stats; `drop.state` via `std_state`; single-loop XOR token compare with no early exit; equal/mismatch vectors.
- [ ] **Step 4: Implement upload/download.** Multipart stream to the connection temp; abort deletes; `.bk` rename; safe 8.3 name; list/fetch outbox BMPs with `Content-Type: image/bmp`.
- [ ] **Step 5: Implement the foreground app.** `z98drop` uses `std_resident` with one drop task, no tray; logs to `drop.log`; config `[drop] host/port/inbox/outbox/max_file_mb/max_conn`.
- [ ] **Step 6: Write and run the focused tier.** Build `$OUT/z98drop.exe` with `DUMP_TARGET=-osw EXTRA_LIBS="-lwsock32 -luser32 -lshell32 -ladvapi32"`; import gate; Wine + `curl` multipart upload, wrong/missing token, traversal attempt, concurrent uploads, list/download BMP.
  ```sh
  ZIG=/tmp/p5m2_binding_std/zig1_5_clean OUT=/tmp/p5m2_drop \
    sh examples/z98/z98drop/tests/tier_drop.sh
  ```
  Expected: `TIER_DROP PASS`; hardware lines PENDING.
- [ ] **Step 7: Commit with `example(p5m2): continue z98drop on v160`.**

No stdlib change. If a stdlib defect appears, reopen Task 11.

---

### Task 13: `z98res-p2`

**Files:**
- Create: `examples/z98/z98res/main.zig`
- Create: `examples/z98/z98res/README.md`
- Create: `examples/z98/z98res/WIN98.md`
- Create: `examples/z98/z98res/tests/tier_res.sh`
- Modify: `examples/z98/z98drop/drop.zig` only if the shared helper needs adjustment
- Modify: `sf/docs/tech_docs/14_p5_tool_suite.md`

**Interfaces:**
- Consumes: seed v160; Task 11 shared bindings; `std_resident`, `std_shell`, `std_net`, `std_qr`, `std_bmp`, `std_time_sync`, `std_state`, `std_gdi_capture`; shared `../z98drop/drop.zig`; shared shot writer `../z98shot/main.zig`.
- Produces: resident tray hub, three tasks, menu, install/uninstall/self-test.

- [ ] **Step 1: Implement config/state.** `resident.ini` keys per spec §9.3; `[drop] host` optional; time uses `z98time.ini` with the exact M1 keys in spec §9.3; `ensureDir` for state/inbox/outbox; `resident.log`; crash files.
- [ ] **Step 2: Implement tasks.** Clock: 30 s retry -> 24 h `timeEnsure`; Drop: 1 s housekeeping + `WM_SOCKET`; Shot: on-demand capture. Three `std_resident.Task` entries.
- [ ] **Step 3: Implement tray menu.** Show URL/QR; Open inbox; Open outbox; Capture; Sync time; Start with Windows toggle; Exit. `WM_COMMAND` broadcast; tasks ignore unknown IDs.
- [ ] **Step 4: Implement URL/QR.** Use `[drop] host` only if dotted IPv4 <= 15 chars, else `std_net.localIp`; URL `http://HOST:PORT/?t=TOKEN`; if > 53 bytes, show error and skip QR. Consume Task 12's `qrUrlFits`; test a synthetic 53-byte accept and 54-byte reject. Write `qr.bmp` via `std_qr`/`std_bmp`; clipboard; `std_shell.shellOpen`.
- [ ] **Step 5: Implement lifecycle.** Single instance per title via binding-owned resident identity; `--install`/`--uninstall` Run key with quoted absolute exe path; `WM_QUERYENDSESSION` flush; `WM_ENDSESSION` close sockets/remove tray; `WM_DESTROY` quit; `--self-test` uses `openTest`, skips `Shell_NotifyIconA`, ticks 100 times with resident task work disabled, then runs the synthetic 53/54 `qrUrlFits` vectors and writes `qr.bmp` as test evidence. It must not start the listener, set the clock, touch the clipboard, or shell-open.
- [ ] **Step 6: Write and run the focused tier.** Build `$OUT/z98res.exe` with `DUMP_TARGET=-osw EXTRA_LIBS="-luser32 -lshell32 -lwsock32 -ladvapi32 -lgdi32"`; import gate; Wine `--self-test` (including QR evidence), install/uninstall.
  ```sh
  ZIG=/tmp/p5m2_binding_std/zig1_5_clean OUT=/tmp/p5m2_res \
    sh examples/z98/z98res/tests/tier_res.sh
  ```
  Expected: `TIER_RES PASS`; hardware lines PENDING.
- [ ] **Step 7: Commit with `example(p5m2): continue z98res on v160`.**

No stdlib change. If a stdlib defect appears, reopen Task 11.

---

### Task 14: Win9x integration, docs, and operator checklist

**Files:**
- Modify: `scripts/win32_cross/check_win9x_imports.sh`
- Modify: `README.md`, `docs/sf/QUICK_REF.md`, `sf/docs/tech_docs/14_p5_tool_suite.md`
- Modify: app `WIN98.md` files if gaps found

**Interfaces:**
- Consumes: Tasks 9, 11, 12, 13.
- Produces: exact import whitelist, counts, matrix record, corpus classification, operator checklist.

- [ ] **Step 1: Add exact import gates.** Add `SHELL32` and `ADVAPI32` cases and the exact symbol table in spec §13. Add `WSAAsyncSelect`, `gethostname`, `CreateDIBSection`, `GdiFlush`, `GetSystemMetrics`, `DrawIconEx`, `CreateMutexA`, `FindWindowA`, `GetCurrentProcessId`, `CryptAcquireContextA`, `CryptGenRandom`, `CryptReleaseContext`, tray/menu/timer APIs, and the remaining spec §13 symbols. Do not add `GetCursorInfo`; it is dynamically resolved. Run each app gate:
  ```sh
  bash scripts/win32_cross/check_win9x_imports.sh /tmp/p5m2_shot_v160/z98shot.exe 9x
  bash scripts/win32_cross/check_win9x_imports.sh /tmp/p5m2_drop/z98drop.exe 9x
  bash scripts/win32_cross/check_win9x_imports.sh /tmp/p5m2_res/z98res.exe 9x
  ```
  Expected: `IMPORT GATE PASS (9x)`.
- [ ] **Step 2: Matrix and counts.** Confirm native matrix **30/30** over the exact 30-entry list in spec §14, using the per-entry `README.md`/`QUICK_REF.md` recipe; record `z98drop`, `z98res`, `z98shot` as Windows-only non-matrix. Confirm the Task 11g seed v160 stdlib count and pin; do not reuse v159 values.
- [ ] **Step 2a: Run the exact 30-entry matrix with the per-entry recipe.**
  ```sh
  ZIG=/tmp/p5m2_binding_std/zig1_5_clean
  OUT=/tmp/p5m2_matrix
  for d in days_in_month fibonacci func_ptr_return game_of_life heapsort hello \
    json_parser json_parser_upgraded json_parser_workaround lisp_interpreter \
    lisp_interpreter_adv lisp_interpreter_curr lisp_interpreter_upgraded lzw \
    mandelbrot mud_server prime quicksort rogue_mud rogue_mud_upgraded \
    sort_strings tco_defer tco_factorial tco_return_try z98time z9gb z9git \
    z9play z9torr z9zstddecomp; do
    rm -rf "$OUT/$d"; mkdir -p "$OUT/$d"
    entry="examples/z98/$d/main.zig"
    [ -f "$entry" ] || entry="examples/z98/$d/$d.zig"
    "$ZIG" -o "$OUT/$d" "$entry" || exit 1
    (cd "$OUT/$d" && sh build_target.sh linux prog) || exit 1
  done
  ```
  Expected: all 30 entries dump/build_target/link; this uses the documented
  `zig1 -o DIR <entry>` + `sh DIR/build_target.sh linux prog` recipe (`-I .`)
  from `README.md`/`docs/sf/QUICK_REF.md`. Record any entry-specific extra libs
  from its README.
- [ ] **Step 3: Corpus classification.**
  ```sh
  ZIG=/tmp/p5m2_binding_std/zig1_5_clean
  bash scripts/corpus/classify "$ZIG" /tmp/p5m2_corpus.txt
  ```
  Record the new `win_m2_*` and app dirs; require 0 ICE/0 CRASH. If a
  Windows-only dir is a native FAIL, record it as an expected Windows-only
  classification rather than silently excluding it.
- [ ] **Step 4: Operator checklist.** Tray icon/menu; QR scan; upload to `C:\INBOX`; screenshot to `C:\OUTBOX`; browser download; shutdown flush; Run-key install/uninstall; 100-tick idle CPU; P2 throughput; all hardware `PENDING`.
- [ ] **Step 5: Commit.**
  ```bash
  git add scripts/win32_cross/check_win9x_imports.sh README.md \
    docs/sf/QUICK_REF.md sf/docs/tech_docs/14_p5_tool_suite.md \
    examples/z98/z98res examples/z98/z98drop examples/z98/z98shot
  git commit -m "docs(p5m2): add Win9x M2 operator notes"
  ```

---

### Task 15: Pre-closeout corrections

**Files:**
- Modify: `docs/superpowers/plans/2026-12-04-z98-p5-m2-bytes-in-out-plan.md`
- Modify: `docs/superpowers/specs/2026-12-04-z98-p5-m2-bytes-in-out-design.md`
- Modify: M2 SDD task reports in `.superpowers/sdd/2026-12-04-z98-p5-m2-bytes-in-out-plan/`
- Modify: stale Task 14 comments only in `examples/z98/z98drop/tests/tier_drop.sh`, `examples/z98/z98res/tests/tier_res.sh`, and `examples/z98/z98shot/tests/tier_shot.sh`
- Read: all M2 code, seed v160, ledger, task reports, and prior review files

**Interfaces:**
- Consumes: Tasks 0-14 and the pre-closeout audit.
- Produces: committed Task 13 I1 Option A spec/plan amendment, corrected Task 14 commands, reconciled report/ledger records, and one full hardened-gate stdlib result on seed v160. No product code, no seed rotation, no push.

- [ ] **Step 1: Correct Task 14 plan commands.** In this plan, replace the unrunnable Task 14 Step 2a aggregate loop with the per-entry README/QUICK_REF recipe actually used for the exact 30-entry matrix. Correct the corpus command to use the explicit `ZIG=/tmp/p5m2_binding_std/zig1_5_clean` variable form and `"$ZIG"`. Do not change the 30-entry list, the expected 30/30 result, or any count.
- [ ] **Step 2: Reconcile reports and ledger.** Replace `task-10-report.md`'s stale BLOCKED z98drop content with the actual Task 10 Win32 binding baseline record (`c0d47f98`, baseline doc, conflict repro). Add the missing deferred-review-minor lines to the Task 0, 5, 6, 7, 9, 11a, 11b, 11c, 11d, 12, 13, and 14 reports, and correct their stale “Concerns” text. Record Task 13 M5 (clipboard failure swallowed) and M6 (WIN98 threat-model wording) as open minors for Task 16. Correct the Task 14 Step 2a failure narrative to the observed `21 OK / 9 GCC_FAIL` run, while retaining the genuine 30/30 run2 evidence.
- [ ] **Step 3: Remove only stale Task 14 comments** from the three app tier scripts. Do not change test behavior.
- [ ] **Step 4: Run the full stdlib gate once on v160 with the hardened binding gate.**
  ```sh
  cp sf/src/std*.zig /tmp/p5m2_binding_std/lib/
  bash scripts/stdlib/verify_stdlib.sh /tmp/p5m2_binding_std/zig1_5_clean
  ```
  Expected: `STDLIB GATE OK` with 389/389 fixtures, 10/10 crosscheck, and `BINDING GATE OK`. If it fails, HARD STOP and present; do not change product code in this task.
- [ ] **Step 5: Verify no product or seed change.**
  ```sh
  git diff --check
  md5sum release/seed/zig1-seed.tgz release/seed/zig1_seed_w9.zip
  ```
  Expected: archive `c2be9bde4163a00de7ab53d561fa7fe3`; zip `f02aaf7d8475aba1b9525ef73dfb991f`.
- [ ] **Step 6: Commit the pre-closeout corrections.**
  ```sh
  git add docs/superpowers/plans/2026-12-04-z98-p5-m2-bytes-in-out-plan.md \
    docs/superpowers/specs/2026-12-04-z98-p5-m2-bytes-in-out-design.md \
    examples/z98/z98drop/tests/tier_drop.sh \
    examples/z98/z98res/tests/tier_res.sh \
    examples/z98/z98shot/tests/tier_shot.sh
  git commit -m "docs(p5m2): close out pre-review corrections"
  ```
  Reports and ledger remain workspace artifacts; do not stage them.

---

### Task 16: Final review and hardware STOP

**Files:**
- Read: all M2 changes
- Modify: only review fixes if required
- Hardware: operator Win98

**Interfaces:**
- Consumes: Tasks 0-15.
- Produces: final review verdict, operator signoff record, merge decision.

- [ ] **Step 1: Re-run the focused evidence.** Five native stdlib fixtures, binding gate, full stdlib/seed evidence, all three app tiers, import gates, example matrix, corpus classification.
- [ ] **Step 2: Dispatch the SDD final reviewer.** Review the M2 spec, plan, binding-ownership design, stdlib, apps, seed v160, docs, and hardware checklist. No self-approval.
- [ ] **Step 3: Fix Critical/Important findings only.** Any stdlib fix reopens Task 11 and rotates a new seed.
- [ ] **Step 4: STOP for operator hardware.** Record PENDING until the operator tests on real Win98.
- [ ] **Step 5: Merge only after signoff.** No push.


---

## Self-review

- **Spec coverage:** design §§8-17 map to Tasks 1-14; binding ownership maps to Tasks 10-11; P5-M2 exit criteria map to Tasks 12-16 and hardware STOP.
- **Type consistency:** `std_net.Socket`, `IpAddr`, `std_resident.Ctx/Task`, `std_http1.Conn/SendFn`, `std_multipart.MpState`, `std_gdi_capture.Capture`, and the Task 11 shared declaration modules use one owner and one canonical signature per symbol.
- **Counts:** Task 8 produced v159 85/84/67; Task 11 decides the new module count and Task 11g records the exact v160 counts; stdlib pin starts at 389 and Task 11g/14 record any binding fixtures; matrix 30/30.
- **Review Focus tests:** boundary split/boundary cap (Task 2), path traversal (Task 3), HTTP ambiguity/short write (Task 1), token/QR capacity (Task 12/13), single loop (Task 5/13), capture memory/geometry (Task 7/9), Win32 ownership and target-neutrality (Task 10/11).
- **Python policy:** oracle commands recorded; no Python files committed; performance remains Z98/hardware.
- **Executability:** Task 10 captures the existing exploration; Task 11a/11b use that baseline instead of re-exploring; all Windows cross commands specify `DUMP_TARGET=-osw` and `EXTRA_LIBS`; Task 14 gives exact import-gate commands and corpus classification.

---

## Extra post tasks

These are post-closeout hardware-enablement tasks. They do not reopen M2 product code or seed v160. Later post tasks (clipboard failure handling, seed build stamp, docs consolidation) are not added until the operator verifies this kit.

### Extra Task A: P4 Win98 OWC kit

**Files:**
- Create: `scripts/win32_cross/prepare_p5_m2_kit.sh`
- Modify: `lin_bin/README.md`
- Create: `lin_bin/p5_m2_kit/` (generated)
- Create: `lin_bin/p5_m2_kit.zip` (generated)
- Remove: old generated kit directories and zips under `lin_bin/` (`undersanded_paint_kit*`, `z9edit_paint_kit*`); keep `lin_bin/README.md`, `lin_bin/k_dl.gb`, `lin_bin/sample.txt`

**Interfaces:**
- Consumes: seed v160 compiler `/tmp/p5m2_binding_std/zig1_5_clean`; app sources under `examples/z98/{z98time,qrtool,z98shot,z98drop,z98res}`.
- Produces: a self-contained Win98/OWC source kit for the P4 machine. No prebuilt exe is shipped.

- [ ] **Step 1: Clean `lin_bin`.** Remove only old generated kits/zips. Keep the base files (`README.md`, `k_dl.gb`, `sample.txt`) and do not touch unrelated worktrees.
- [ ] **Step 2: Add the kit generator.** Implement `scripts/win32_cross/prepare_p5_m2_kit.sh`. It must:
  - use the v160 seed compiler;
  - run `-osw` for each app into `lin_bin/p5_m2_kit/<app>/`;
  - keep emitted `.c/.h`, runtime support, and the compiler-generated `build_owc_crt.bat`;
  - remove any `.zig1_*.tmp` spill files;
  - add app-specific OWC wrappers using the established `examples/z98/undersanded/tests/prepare_m16_kit.sh` pattern;
  - write a root `README.txt` and per-app notes with exact `C:\WATCOM\OWSETENV.BAT` commands.
- [ ] **Step 3: Generate the five app directories.**
  - `z98time` — console; OWC wrapper links `wsock32`.
  - `qrtool` — console wrapper with `user32 gdi32`; provide a GUI wrapper for `--show` as well. Note that DirectX 7 headers are required for `--show`.
  - `z98shot` — console; `user32 gdi32 shell32 advapi32`.
  - `z98drop` — console; `wsock32 user32 shell32 advapi32`.
  - `z98res` — GUI/tray; `user32 shell32 wsock32 advapi32 gdi32`.
- [ ] **Step 4: Add sample configs** for `z98time`, `z98drop`, and `z98res` in their kit directories. Do not include real tokens or machine-specific paths.
- [ ] **Step 5: Verify the kit contents.**
  - `bash -n scripts/win32_cross/prepare_p5_m2_kit.sh`
  - all five `-osw` dumps return 0;
  - every app directory has emitted C/H, runtime support, generated OWC script, wrapper(s), and a README;
  - wrappers name the correct subsystem and libraries above;
  - no `.zig1_*.tmp` remains;
  - `zip -T lin_bin/p5_m2_kit.zip` passes.
  - Do not claim OWC compile or Win98 runtime success; that is the operator gate below.
- [ ] **Step 6: Commit.**
  ```bash
  git add scripts/win32_cross/prepare_p5_m2_kit.sh lin_bin/README.md lin_bin/p5_m2_kit lin_bin/p5_m2_kit.zip
  git commit -m "chore(p5m2): add P4 OWC hardware kit"
  ```
  Old-kit removals are included in the same commit.

### Extra STOP: operator OWC/Win98 verification gate

- [ ] Copy `lin_bin/p5_m2_kit.zip` to the P4 Win98 machine and unpack it.
- [ ] Run `C:\WATCOM\OWSETENV.BAT`.
- [ ] Compile `z98time`, `qrtool`, `z98shot`, `z98drop`, and `z98res` with the provided OWC scripts.
- [ ] Record exact compile/link results and a first-run smoke result for each app. OWC/Win98 hardware remains the authority; Wine is not a substitute.
- [ ] **STOP. Do not start the later post tasks** (clipboard failure handling, seed build stamp, docs consolidation) until the operator reports whether the kit works.

---

## After operator tried M1/M2 apps

Status: kit v1 (`bc870b0f`) is **not closed**. The operator ran the P5-M2 kit and hit
OWC compile failures plus MinGW build/runtime failures. The Extra Task A / Extra STOP
text above is retained as the kit-v1 record; it is **historical** and does not close
the kit. The active work is the two investigations below, then F1/F2.

Observed evidence:

- OWC rejects generated prototypes:
  - `std_win32_shell_547433DF.h(8)`: `E1026 Invalid declarator`, `E1009 Expecting ';' but found 'int'`
  - `std_net_A8A17192.h(10)`: same pair
  - Generated spellings are `Z98_STDCALL int Shell_NotifyIconA(...)` and
    `Z98_STDCALL int gethostname(...)`; the existing resident WndProc uses the
    OWC-valid `int Z98_STDCALL ...` form.
- OWC rejects cdecl function-pointer assignment:
  - `main_*.c` `E1010 Type mismatch`
  - source conversion type is `(*)(...)` (OWC default `__watcall`)
  - target conversion type is `(__cdecl *)(...)`
  - F6/D22 put `Z98_CDECL` on function-pointer typedefs, but cdecl function
    definitions/forward declarations do not carry it.
- MinGW build/runtime results are separate:
  - `z98drop` MinGW built `prog.exe`, then crashed with
    `PROG caused an exception 05H ... 0187:00406857`, `EAX=00000000`, stack
    containing `0xAAAAAAAA` poison (`z98drop/mingw_out/Mingw_error.txt`).
  - `z98res` MinGW failed at link because the generated script omits app libs
    (`user32`, `shell32`, `advapi32`, `gdi32`).
  - `z98drop/mingw_out/main_E62FAFF1.err` contains OWC diagnostics, proving the
    kit log capture mixes toolchains.
  - MinGW syntax checks pass with warnings only: `long long` under
    `-std=c89 -pedantic`, ignored `#pragma comment`, dllimport attribute
    redeclaration, and pointer-signedness warnings. These are not the OWC
    compile failure.

Ownership boundary: the compiler owns Z98 ABI/convention emission and the
stdlib-owned injected prototypes. The compiler must **not** learn app-specific
DLL/header policy. Per-app libraries, subsystem, DirectX7 header requirements,
and wrappers belong to the app/kit build layer.

### Investigation Task I1: OWC ABI and convention roots

**Files:**
- Create: `docs/superpowers/specs/2026-12-04-z98-owc-abi-investigation.md`
- Create: focused `-osw` repros under `repro/mi_matrix/owc_*_xmod/`
- Read: `sf/src/c89_emit.zig`, `sf/src/std_win32_shell.zig`, `sf/src/std_net.zig`,
  `sf/src/std_resident_pal.zig`, `sf/src/emit_support.zig`, the kit logs.

**Interfaces:**
- Consumes: kit-v1 OWC logs and generated C.
- Produces: confirmed root-cause table, exact F1 contract, and durable generated-C
  conformance gate design. No product code.

- [ ] **Step 1:** Reproduce the two OWC classes from minimal `-osw` output: injected
  prototype order, and cdecl function definition versus `Z98_CDECL` pointer type.
- [ ] **Step 2:** Audit every convention-bearing emission site: function definitions,
  forward declarations, extern declarations, `FP_*`/`FS_*` typedefs, `func_ref`,
  and the two hand-written injections.
- [ ] **Step 3:** Decide whether cdecl definitions always emit `Z98_CDECL` or only
  when used as function values. State the invariant and why.
- [ ] **Step 4:** Freeze canonical injected spellings for `Shell_NotifyIconA` and
  `gethostname`; identify every other hand-written `Z98_STDCALL` prototype.
- [ ] **Step 5:** Define the durable conformance gate: no `Z98_STDCALL <type>`
  prefixes; cdecl definitions match `Z98_CDECL` consumers; injections pinned.
  State what remains OWC-hardware-only.
- [ ] **Step 6:** End with explicit GO/NO-GO and the frozen F1 contract. Commit docs
  and repros only with `docs(p5m2): investigate OWC ABI roots`.

### Investigation Task I2: build and runtime toolchain conformance

**Files:**
- Create: `docs/superpowers/specs/2026-12-04-z98-build-toolchain-investigation.md`
- Create: focused MinGW/OWC build-origin repros as needed
- Read: `scripts/win32_cross/prepare_p5_m2_kit.sh`, compiler-generated
  `build_owc_*.bat` / `build_mingw_*.bat`, app sources/tiers, and all kit logs.

**Interfaces:**
- Consumes: kit-v1 build/runtime evidence and app dependency graph.
- Produces: build-ownership decision, app dependency manifest design, MinGW
  runtime crash root cause, C89 warning policy, and frozen F2 contract. No product
  code.

- [ ] **Step 1:** Inventory per-app build facts: subsystem, libraries, DirectX7/header
  needs, output names, and any no-CRT/CRT split.
- [ ] **Step 2:** Determine what compiler-generated build scripts know and what the
  kit/app layer must own. Freeze the rule that compiler scripts stay generic and
  app-specific dependencies come from an app/kit manifest or wrapper.
- [ ] **Step 3:** Diagnose the `z98drop` MinGW runtime crash: reproduce under Wine if
  possible; classify app logic, generated C, startup/no-CRT, resident loop, missing
  config, or MinGW-specific ABI. Do not label it a warning or an OWC failure.
- [ ] **Step 4:** Fix the log-integrity defect: OWC and MinGW compile/link/run logs
  must be separate and must record stderr. Cross-contaminated `.err` files are a
  kit-generator defect.
- [ ] **Step 5:** Classify the MinGW C89 warnings. Decide whether `long long` is the
  sanctioned 64-bit extension with a documented/gated warning policy, or whether a
  stricter no-extension path is required. Do not hide unrelated errors.
- [ ] **Step 6:** Decide whether qrtool needs a DirectX7 preflight or a headless app
  split; do not make the compiler know DirectX policy.
- [ ] **Step 7:** End with explicit GO/NO-GO and the frozen F2 contract. Commit docs
  and repros only with `docs(p5m2): investigate build toolchain roots`.

### F1/F2 after I1/I2

F1 is frozen by I1: compiler/stdlib convention and injected-prototype fix; durable
generated-C gate; full compiler/stdlib battery; seed v161.

F2 is frozen by I2 and is **extended by operator ruling (2026-12-06) to cover
MSVC as a first-class toolchain**, not just OWC/MinGW:

- Manifest toolchains are `owc`, `mingw`, and `msvc`. Each app variant carries
  `{toolchain, crt, output, subsystem, libs}`; there is no singular app-level
  `subsystem`. MSVC variants use the same per-app library set as their OWC
  counterparts, in MSVC `.lib` spelling.
- Per-app MSVC variants:
  - `z98time`: console, CRT and no-CRT.
  - `qrtool`: console CRT/no-CRT; GUI (`/SUBSYSTEM:WINDOWS`) CRT/no-CRT for
    `--show`; `needs_dx7=true` for the GUI variant.
  - `z98shot`, `z98drop`: console, CRT and no-CRT.
  - `z98res`: GUI/tray (`/SUBSYSTEM:WINDOWS`), CRT and no-CRT.
- MSVC wrappers compile through the compiler-generated MSVC
  `build_target_crt.bat` / `build_target_nocrt.bat` (or their exact flags) and
  then relink from all objects with the manifest variant libs, subsystem, and
  output name. The generated link result remains a lower bound and is not
  trusted as the final app link.
- MSVC stdout/stderr evidence uses the same separation and cross-signature
  rules as OWC/MinGW: `msvc_build.log` plus per-toolchain logs; no mixing with
  OWC/MinGW logs. A Win9x `command.com` capture is not MSVC evidence.
- MSVC compile/link/runtime evidence is operator Windows/MSVC 6 evidence (or a
  real Windows CI runner if one exists); Linux/Wine only validates manifest,
  wrapper text, and generated-C shape. If operator MSVC 6 evidence is not
  available at F2 closeout, record MSVC as **PENDING**, never PASS.
- Compiler scripts stay generic. MSVC app libs, subsystem, output, DirectX7
  headers, and wrappers are manifest/kit policy only; no compiler change may
  encode app-specific MSVC policy.
- F2 done criteria add: every MSVC variant has a manifest entry and wrapper;
  wrappers carry the correct `.lib` set and `/SUBSYSTEM`; generated MSVC
  script identity is recorded; MSVC evidence is either operator-confirmed or
  explicitly PENDING. The OWC/Win98 hardware gate remains authoritative.

No app or compiler code changes start until I1/I2 end with GO/NO-GO.


The later post tasks (clipboard failure handling, seed build stamp, docs
consolidation) stay queued after the kit is hardware-verified.

## Approved kit repair tasks (2026-12-06)

### Task K1 — UnderSanded regression, then P5 kit audit

**Files:** none unless UnderSanded is broken.

- [ ] Build UnderSanded with the v161 compiler:
      `examples/z98/undersanded/build.sh`,
      `tests/tier_m1_std.sh`, `tests/tier_m9_px.sh`,
      `tests/tier_m15_balance.sh`, and
      `tests/prepare_m16_kit.sh` with `VERIFY=1`.
- [ ] Regenerate `lin_bin/undersanded_m16_kit` and record OWC/MinGW
      compile/link evidence.
- [ ] If any UnderSanded step fails: **STOP** and root-cause. Do not proceed
      to kit UX changes.
- [ ] Read-only P5 kit audit: reproduce only the supported wrapper commands,
      separate wrapper logs from generated-script logs, and capture the OWC
      "creating file" error exactly.
- [ ] No product code changes unless UnderSanded is broken; then STOP.

### Task K2 — Kit entry points, logs, qrtool DX7

**Files:** `scripts/win32_cross/prepare_p5_m2_kit.sh`;
generated `lin_bin/p5_m2_kit/` and `lin_bin/p5_m2_kit.zip`.

- [ ] Rename every supported manifest wrapper to
      `<app>_<toolchain>_<shape>_<crt>`, e.g.
      `z98time_owc_console_crt.bat`,
      `qrtool_owc_gui_crt.bat`,
      `z98drop_mingw_console_nocrt.sh`,
      `z98res_msvc_gui_nocrt.bat`.
- [ ] Move compiler-generated `build_target*`, `build_mingw*`, and
      `build_owc*` scripts into `generated/`; root contains only the wrappers
      users should run.
- [ ] Write one `<app>_<toolchain>_<variant>.log` per wrapper; print the
      exact failing command and the log path; keep generated logs under
      `generated/`; never mix OWC/MinGW/MSVC logs.
- [ ] Reproduce and fix the OWC "creating file" error wrapper-only; do not
      suppress it.
- [ ] qrtool DirectX7: preflight is a warning only; always attempt the
      build. Missing `<ddraw.h>` fails naturally with the real compiler
      error. Document runtime DDraw DLL vs DirectX7 headers and an explicit
      DX7 include path for old MinGW. Do not bundle headers by default.
- [ ] Compare UnderSanded/z9gb/z9edit DDraw build/link policy; apply the same
      header/library ownership pattern where the plan allows.
- [ ] Regenerate the kit and rerun all five apps using only the renamed
      wrappers. Hardware remains PENDING.

### Task K3 — App usability and kit instructions

**Files:** `examples/z98/{z98shot,z98drop,qrtool,z98res}` sources/docs;
regenerated kit.

- [ ] `z98shot`: print a concise success line naming the written BMP.
- [ ] `z98drop`: add `--help` and `--self-test`; self-test uses `openTest`,
      ticks without networking, and prints `z98drop self-test OK`.
- [ ] `qrtool`: keep the warning-only DX7 preflight and document what
      `--show` needs.
- [ ] `z98res`: explicit run/expected matrix in README/WIN98, including
      `--self-test`.
- [ ] Regenerate the kit and record wrapper-only evidence; hardware remains
      PENDING.
### Task K4 — same-directory P5 kit, no zip artifacts

**Files:** `scripts/win32_cross/prepare_p5_m2_kit.sh`;
`lin_bin/README.md`; generated `lin_bin/p5_m2_kit/` only. No zip. Preserve
`lin_bin/README.md`, `lin_bin/k_dl.gb`, `lin_bin/sample.txt`, and the known-good
`lin_bin/undersanded_m16_kit/` folder. Remove stale zips and old P5 kit output.

- [ ] Clean `/tmp` P5/K kit/build artifacts before and after; do not remove
      the committed seed or repo files.
- [ ] Remove zip output from the generator: no `ZIPFILE`/`ZIP_BIN`, no zip
      creation, no zip verification, no zip instructions.
- [ ] Keep compiler-generated `build_owc*`, `build_mingw*`, and
      `build_target*` scripts in each app directory. Do not create or use a
      `generated/` subdirectory.
- [ ] Every OWC/MSVC wrapper starts with `cd /d "%~dp0"`. MinGW wrappers keep
      their existing `cd "$(dirname "$0")"`.
- [ ] Write app logs under `logs/`: wrapper `<wrapper>.log`, OWC
      `00.txt` -> `logs/<wrapper>_00.txt`, OWC per-TU `.err` ->
      `logs/<wrapper>_<tu>.err`, preflight logs under `logs/`. Do not delete
      retained error logs after a failed build.
- [ ] Link files use the literal output name (`echo name <app>.exe`), never a
      possibly-empty `%OUT%`; fail early if the output variable is empty.
- [ ] Remove `clib3r` from every no-CRT OWC manifest/library row. No-CRT links
      only the manifest OS libraries plus `zig_nocrt`/`c_exit` objects.
- [ ] qrtool DX7 preflight stays warning-only and lives in the app directory;
      its log goes under `logs/`.
- [ ] Completeness checks expect app-root build scripts, no `generated/`,
      no `.obj`/`.lnk`/`.exe`/logs in the source kit, and no zip.
- [ ] Host verification: seed v161 compiler; five `-osw` dumps; all ten
      MinGW wrappers build from both the kit root and the app directory; all
      wrapper logs are under `logs/`; no zip. OWC/MSVC/Win98 remain PENDING.
- [ ] Hardware STOP after operator runs `z98time` OWC first and reports the
      exact wrapper log + `logs/*.err` before any other app.
- [ ] Commit generator changes with
      `chore(p5m2): simplify hardware kit to app directories`.

### Final cosmetic closeout — console status

**Status:** operator-approved final code task. Cosmetic only; no kit
regeneration, no seed rotation, no wrapper changes, no stdlib changes.

**Files:**
- Modify: `examples/z98/z98shot/main.zig`
- Modify: `examples/z98/z98drop/main.zig`
- Modify: `examples/z98/z98drop/drop.zig`
- Modify: `examples/z98/qrtool/main.zig`
- Modify: `examples/z98/z98shot/tests/tier_shot.sh`
- Modify: `examples/z98/z98drop/tests/tier_drop.sh`
- Modify: `examples/z98/qrtool/tests/tier_qr.sh`
- Modify: `lin_bin/cookbook.md`

**Interfaces / contracts:**
- `z98shot` prints exactly `z98shot: screenshot taken and saved to <path>` on
  success, where `<path>` is the written `SHOT.BMP` / `SHOT~N.BMP` path.
- `z98drop` prints:
  - `z98drop: listening on port <port>` after successful init;
  - `z98drop: connection accepted (<active>/<max>)` on accept;
  - `z98drop: upload request (<Content-Length> bytes)` after valid POST headers;
  - `z98drop: receiving file "<NAME>"` on multipart file part begin;
  - `z98drop: saved "<NAME>" (<file_bytes> bytes)` after finalize.
  Key lines are also appended to `drop.log`. The shared `Drop` engine gets a
  console flag; `z98drop` sets it true, `z98res` leaves it false. No peer IP.
- `qrtool` prints `qrtool: wrote <path> (<bytes> bytes)` after a successful BMP
  write.
- `z98time` and `z9git` are unchanged; `z98res` gets no console output.

**Steps:**
- [x] Add a small console/status helper in `drop.zig`; log and console the
      events above, using existing `appendStr`/`utoaStr` helpers and `std.io`
      writes. Do not add stdlib APIs or peer-address plumbing.
- [x] Change `z98shot`'s `tryWriteShot` to return the written path length and
      print the success line from `runShot`.
- [x] Add the `qrtool` success line after `writeBmp` returns true. Use
      `std_file.size` or the writer result for the byte count; do not invent a
      size.
- [x] Update `tier_shot.sh` to assert the success line.
- [x] Replace `tier_drop.sh`'s “app wrote no stdout/stderr” assertion with
      assertions for the expected status lines; keep the existing `drop.log`
      checks and the `z98res` console-silence expectation.
- [x] Add a qrtool tier assertion for the success line.
- [x] Update `lin_bin/cookbook.md` expected-output examples for z98shot,
      z98drop, and qrtool. Do not regenerate `lin_bin/p5_m2_kit/`.
- [x] Run focused app tiers with the v161 seed compiler; no full stdlib gate,
      no seed rotation, no kit regeneration.
- [x] Commit with `example(p5m2): report app console status`.

**Known remaining pending at plan close:**
- z98res hardware verification (tray/menu, single instance, Run key/reboot,
  QR/clipboard/shell-open, hub upload/download, capture, time sync, shutdown,
  idle CPU/memory, throughput).
- MSVC 6 compile/link (license pending).
- z98drop throughput numbers and z98shot cursor-on pixel proof.
- P5 kit wrapper `cd /d` Win9x path remains deferred; use the
  compiler-generated `build_owc_crt.bat` for hardware builds.
- Deferred doc nits: z98drop source/README still say “never stdout”; one
  receiving-line test is not anchored; duplicate legacy `listen` log line.

## Plan closeout — 2026-12-06

**Status:** closed for code work. Hardware evidence remains pending.

- Final code commit: `f4085187 example(p5m2): report app console status`.
- Focused evidence: `tier_shot` 9/0/2; `tier_drop` 29/0/2; `tier_qr` 11/0/3;
  `tier_res` 9/0/4. All PASS on v161.
- No kit regeneration, no seed rotation, no stdlib change in the final task.
- K3 app-usability items are superseded/deferred; no separate `--help` or
  dedicated self-test was added beyond existing app behavior.
- Do not claim OWC/MSVC/Win98 PASS. Continue hardware testing in the next
  milestone.
