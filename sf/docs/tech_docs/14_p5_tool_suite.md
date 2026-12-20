> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# 14 — P5 tool suite: M1 trusted base, M2 bytes-in/out, and M3 codecs/pixels tooling [updated: 2026-12-07 — P5 M3 Task 19]

> Covers: P5-M1 trusted-base baseline facts, the seed-built work compiler,
> existing stdlib surfaces the M1 work reuses, the shipped CA bundle, and the
> external-oracle/tooling policy for later tasks.
>
> Plan: `docs/superpowers/plans/2026-12-04-z98-p5-m1-trusted-base-plan.md`
> (Task 0). Spec: `docs/superpowers/specs/2026-12-04-z98-p5-m1-trusted-base-design.md`.
>
> **Status: Task 0 preflight/baseline complete.** Later tasks keep the
> baseline records below current (only the bundle provenance/validity and
> oracle command notes are expected to grow). This document is not a runtime
> dependency.
>
> **P5-M2 Task 0 (2026-12-04):** the M2 baseline, work compiler, and
> Python-oracle policy are recorded in §9. The M1 sections 1-8 above remain
> historical.

## 1. Baseline repository state (Task 0 Step 1)

Recorded at start of P5-M1 Task 0.

| Fact | Value |
|:--|:--|
| Branch | `p5/m1-trusted-base` |
| Worktree | `/workspace/znineeight/.worktrees/p5-m1-trusted-base` |
| `zig1_start` HEAD | `e6113671bc8a9b7d91c28294303c593972baf501` |
| HEAD subject | `docs(compiler): finish v156 record cleanup` |
| Seed | **v156** (`release/seed/zig1-seed.tgz`) |
| Fixed point / seed binary md5 | `9b0f17fb245692bd4a93bc8008d4ef7c` |
| Seed lib/std count | 69 (`std.zig` + 68 `std_*.zig`) |
| Working tree status | Clean except four untracked P5 docs (see below) |
| M1 stdlib changes landed yet | None (baseline is pre-M1) |

Untracked P5 docs present in the worktree at baseline:

- `docs/superpowers/specs/2026-12-04-z98-p5-tool-suite-design.md` (umbrella — not committed by Task 0)
- `docs/superpowers/plans/2026-12-04-z98-p5-tool-suite-umbrella-plan.md` (umbrella — not committed by Task 0)
- `docs/superpowers/specs/2026-12-04-z98-p5-m1-trusted-base-design.md` (M1 — committed by Task 0)
- `docs/superpowers/plans/2026-12-04-z98-p5-m1-trusted-base-plan.md` (M1 — committed by Task 0)

## 2. Seed-built work compiler (Task 0 Step 2)

Built exactly with the plan/brief recipe from the worktree root:

```sh
rm -rf /tmp/p5m1_work
bash scripts/seed/build_from_seed.sh release/seed/zig1-seed.tgz /tmp/p5m1_work
ZIG=/tmp/p5m1_work/zig1_5_clean
md5sum "$ZIG"
```

Result:

| Fact | Value |
|:--|:--|
| Work compiler path | `/tmp/p5m1_work/zig1_5_clean` |
| Work compiler md5 | `9b0f17fb245692bd4a93bc8008d4ef7c` |
| Two-hop closure | `hop1 == hop2 == 9b0f17fb245692bd4a93bc8008d4ef7c` |
| Work `lib/` std count | 69 |
| Build result | OK (warnings only: `warning[18]`, `warning[3033]` in `source_manager.zig`; no errors) |

The work compiler is the committed v156 seed fixed point, so M1 stdlib work
starts from an unmodified compiler at the recorded fixed point. Task 0 does
**not** run the full stdlib gate and does **not** rotate the seed; those are
Task 8 actions after all M1 stdlib changes freeze.

## 3. Existing stdlib surfaces reused by M1 (Task 0 Step 3)

M1 reuses the existing stdlib. Do **not** add a second UDP/endpoint layer and
do **not** add a DER-root list. The exact current surfaces (from `sf/src/`)
are:

### 3.1 `std_time.zig`

```zig
pub fn ticksMs() u32;
pub fn highRes() u64;
pub fn highResFreq() u64;
pub fn wallClockUnix() i64;
pub fn sleepMs(ms: u32) void;
```

`std_time` is read-only at baseline: there is no setter and no civil-date API.
M1 adds `setWallClockUnix`, `unixToSystemTime`, `systemTimeToUnix`,
`isPlausible`, `daysFromCivil`, `civilFromDays`, and `weekday` (spec §8.1).
`highRes`/`highResFreq` are the monotonic duration clock and remain untouched
by wall-clock setting.

### 3.2 `std_time_pal.zig`

Current OS externs relevant to time:

```zig
pub extern "stdcall" fn GetTickCount() u32;
pub extern "stdcall" fn QueryPerformanceCounter(lpPerformanceCount: *i64) i32;
pub extern "stdcall" fn QueryPerformanceFrequency(lpFrequency: *i64) i32;
pub extern "c" fn gettimeofday(tv: *void, tz: *void) i32;
pub extern "c" fn z98_time_monotonic_ns() i64;
pub extern "c" fn z98_time_clock_monotonic_available() i32;
pub extern "c" fn time(t: *void) i64;
pub extern "c" fn pal_wallclock_unix() i64;
```

No `SetSystemTime`/`settimeofday` setter exists at baseline; M1 Task 1 adds
them (spec §8.1).

### 3.3 `std_net.zig` — existing UDP/resolve surface

```zig
pub const Socket = i32;
pub const IpAddr = struct { a: u8, b: u8, c: u8, d: u8 };
pub const NetError = error { /* ... */ };

pub fn init() i32;
pub fn cleanup() void;
pub fn close(fd: i32) void;
pub fn udpBind(port: u16) NetError!Socket;
pub fn udpSendTo(s: *Socket, addr: IpAddr, port: u16, data: []const u8) NetError!void;
pub fn udpRecvFrom(s: *Socket, buf: []u8, out_addr: *IpAddr, out_port: *u16) NetError!usize;
pub fn udpSetTimeout(s: *Socket, ms: u32) NetError!void;
pub fn resolve(host: []const u8) NetError!u32;
```

`resolve` returns a **low-byte-first packed `u32`**: byte 0 is `a`, byte 1 is
`b`, byte 2 is `c`, byte 3 is `d`. Convert with
`a = v & 0xff`, `b = (v >> 8) & 0xff`, `c = (v >> 16) & 0xff`,
`d = (v >> 24) & 0xff`; do not treat it as network order. M1 `std_sntp`
(Task 2) consumes this surface unchanged.

### 3.4 `std_file.zig`

```zig
pub const FileError = error{ OpenFailed, ReadFailed, WriteFailed, SeekFailed,
    SizeFailed, FlushFailed, RemoveFailed, RenameFailed, OpenDirFailed,
    ReadDirFailed, OutOfMemory };
pub const Mode = enum { Read, Write, Append, ReadWrite };
pub const SeekWhence = enum { Set, Cur, End };
pub const File = struct { /* ... */ };

pub fn open(arena: *arena_mod.Arena, path: []const u8, mode: Mode) FileError!File;
pub fn close(f: *File) void;
pub fn read(f: *File, buf: []u8) FileError!usize;
pub fn write(f: *File, buf: []const u8) FileError!usize;
pub fn seek(f: *File, offset: i64, whence: SeekWhence) FileError!i64;
pub fn size(f: *File) FileError!i64;
pub fn flush(f: *File) FileError!void;
pub fn exists(path: []const u8) bool;
pub fn remove(path: []const u8) FileError!void;
pub fn rename(old_path: []const u8, new_path: []const u8) FileError!void;
pub fn readAll(arena: *arena_mod.Arena, path: []const u8) FileError![]u8;
pub fn writeAll(path: []const u8, data: []const u8) FileError!void;
```

M1 `std_state` (Task 3) consumes `writeAll`/`readAll`/`exists`/`remove`/`rename`;
`std_bmp` (Task 7) consumes `File`, `write`, and `flush`.

### 3.5 `std_crypto.zig`

```zig
pub fn crc32(data: []const u8) u32;
```

This is the IEEE 802.3 one-shot CRC used by `std_state` (re-exported, not
reimplemented).

### 3.6 `std_x509.zig` — existing trust store

```zig
pub const TrustStoreError = error{ Corrupt, OutOfMemory };

pub const TrustAnchor = struct {
    subject: []const u8,
    spki: []const u8,
    not_before: i64,
    not_after: i64,
};

pub const TrustStore = struct {
    anchors: []TrustAnchor,
};

pub fn trustStoreLoad(arena: *arena_mod.Arena, bytes: []const u8, out: *TrustStore) TrustStoreError!void;
```

`trustStoreLoad` reads the pinned little-endian `Z98CA100` format
(`"Z98CA100" | u32 count | u32 total_len | entries`) and copies subject/SPKI
bytes into the arena. M1 `std_rootca` (Task 5) wraps this existing loader; it
does not add a DER-root API.

### 3.7 `std_tls.zig`

```zig
pub const TlsConfig = struct {
    hostname: []const u8,
    store: *x509.TrustStore,
    rng: *rand.Xoshiro256,
    now_unix: i64,
    // ... min_version, max_version, ALPN/suite preferences ...
};

pub fn tlsInit(sess: *TlsSession, cfg: *TlsConfig) void;
pub fn tlsStep(sess: *TlsSession, input: []const u8, output: []u8) TlsError!TlsAction;
pub fn tlsRead(sess: *TlsSession, out: []u8) TlsError!usize;
pub fn tlsWrite(sess: *TlsSession, data: []const u8, output: []u8) TlsError!usize;
```

`std_tls` consumes a `*x509.TrustStore` and a caller-supplied `now_unix`; M1
does not change certificate policy or disable time checks. The M1 TLS time gate
is the existing X.509 not-before/not-after validity check plus a correct UTC
`now_unix` from `timeEnsure`/`std.time` (spec §8.5), with `std_rootca.timeGate`
covering the bundle's supported window.

## 4. CA bundle provenance (Task 0 Step 4)

Shipped bundle: `examples/z98/demo/tls_demo/ca_store.bin`.

| Fact | Value |
|:--|:--|
| Size | **55,710 bytes** |
| Anchor count | **118 anchors** |
| Within 64 KB | **55,710 <= 65,536** (yes) |
| Format | `Z98CA100` pinned little-endian trust store |
| Generator | committed Z98 `caconv` (`examples/z98/demo/tls_demo/caconv/`) |
| Source | `https://curl.se/ca/cacert.pem` |
| Downloaded | `2026-10-22` |
| Bundle snapshot | "Certificate data from Mozilla as of: Tue Oct 20 13:32:40 2026 GMT" |
| `cacert.pem` SHA-256 | `796f1389bfea13c0ed78f663b765baaff54a508e5483786bd6ece73c5e3e3cbe` |

Provenance is recorded in `examples/z98/demo/tls_demo/caconv/README.md`.
The existing 3-anchor fixture
`examples/z98/demo/tls_demo/caconv/testdata/mini_store.bin` remains available
for focused tests; M1 `std_rootca` embeds the full 118-anchor bundle as a Z98
byte array (spec §5, §8.5). Refresh the bundle only if validity/coverage
requires it.

### 4.1 Embedded data module and time-gate facts (Task 5)

`sf/src/std_rootca_data.zig` is the committed Z98 byte array generated
byte-for-byte from `ca_store.bin` by a transient host pipeline (not committed):

| Fact | Value |
|:--|:--|
| Generator | GNU coreutils `od` 9.1 + system `awk` (12 bytes/line, `0xNN` tokens) |
| Command | `od -An -v -tu1 examples/z98/demo/tls_demo/ca_store.bin \| awk '{for(i=1;i<=NF;i++){printf "0x%02x,",$i; n++; if(n%12==0) printf "\n"; else printf " "}} END{if(n%12!=0) printf "\n"}'` wrapped by `printf` header/footer into `pub const bytes = [55710]u8{...};` |
| Bundle MD5 | `604e08892c57e9c18b0742a7b3cc7304` |
| Bundle SHA-256 | `4a83ee354bef176781ed6e76ff95015d6f1ce96830df975b3d74d9df8b97a3a9` |
| Bundle CRC-32 | `0x8e6f85fc` (`std_crypto.crc32`) |
| Valid at 2026-01-01T00:00:00Z | 118 / 118 anchors |
| Earliest `not_after` | `1859728101` (2028-12-06T15:08:21Z) |
| Valid at 2038-01-01T00:00:00Z (`2147472000`) | 74 anchors |
| Valid at timeGate upper bound 2038-01-19T03:14:07Z (`2147483647`) | 72 anchors |

A pre-implementation smoke program proved the single 55,710-element Z98 array
literal is supported (emitted, compiled, linked, and printed
`len=55710 magic=Z98CA100`), so no split data module was needed.

### 4.2 QR matrix goldens and oracle (Task 6)

The committed `stdlib_qr_encode_xmod` matrices are independent reference
output, not generated from `std_qr`. Tools were acquired transiently under
`/tmp/p5m1_work/qr_ref` and were not committed.

| Fact | Value |
|:--|:--|
| Matrix oracle | `qrencode` 4.1.1 (Debian `qrencode` 4.1.1-1 + `libqrencode4` 4.1.1-1) |
| Oracle mode | byte mode (`-8`), ECC L (`-l L`), no margin (`-m 0`), ASCII (`-t ASCII`) |
| Matrix command | `qrencode -8 -l L -m 0 -t ASCII` with the payload on stdin; each ASCII module is two identical characters |
| Scanner | `zbarimg` 0.23.92 (Debian `zbar-tools` 0.23.92-7+deb12u1 + `libzbar0`) |
| Scan command | matrix rendered to a 10 px/module PBM (4-module quiet zone), converted with ImageMagick `convert` 6.9.11-60, then `zbarimg --raw`; all five payloads decoded byte-exactly |
| Penalty cross-check | qrencode 4.1.1 `mask.c` (`Mask_evaluateSymbol` for rules 1-3 plus its N4 formula), compiled transiently with `-DWITH_TESTS -DSTATIC_IN_RELEASE=` as `penalty_parts` |

Committed goldens:

| Fixture label | Payload | Version | Size | Chosen mask | Format (ECC L) |
|:--|:--|:--|:--|:--|:--|
| `hello` | `HELLO` | 1 | 21 | 0 | `0x77c4` |
| `url` | `http://example/` | 1 | 21 | 0 | `0x77c4` |
| `probe` | `mask probe 1234567890` | 2 | 25 | 2 | `0x7daa` |
| `fox` | `the quick brown fox jumps over 13 lazy dogs` | 3 | 29 | 5 | `0x6318` |
| `len53` | 53 × `X` | 3 | 29 | 0 | `0x77c4` |

Direct synthetic 21×21 `penaltyScore` cases (checkerboard base, target-rule
perturbation; values from the independent qrencode penalty code): rule 1
(`3`), rule 2 (`3`), rule 3 (`40`), rule 4 (`10`). The fixture embeds those
matrices as literals and asserts the exact totals.

## 5. External-oracle policy (Task 0 Step 5)

External tools are allowed **only** for oracle generation and verification of
test vectors (for example QR matrices, CA refresh, or host byte inspection).
They are:

- **never committed** (no binaries, package installs, Python scripts, or
  downloaded PEM files);
- **never a runtime dependency** (shipped tools and tests do not invoke them);
- recorded here or in milestone notes with the exact tool name, version, and
  command used.

Only Z98 tests, goldens, stdlib data, and the generated Z98 data array are
committed. Likely tools for later tasks:

- QR reference: `qrencode` or Python `qrcode`; optional scanner `zbarimg`.
- CA refresh: `curl` plus the committed Z98 `caconv`.
- Host file inspection: `xxd`, `od`, standard shell.

Later tasks must append their exact tool/version/command (and any recorded
constants such as root-bundle CRC or earliest `not_after`) to this document
when they use an oracle; Task 0 itself used no external oracle beyond the
standard build toolchain.

## 6. `z98time` application (Task 9)

`examples/z98/z98time` is the P5-M1 console clock-rescue tool (spec §9.1). It
consumes the frozen v158 seed stdlib and adds no stdlib changes.

### 6.1 Modes and exit codes

| Mode | Behavior |
|:--|:--|
| `--ensure` | `std_time_sync.timeEnsure`; exits 0 only for `ready` |
| `--status` | prints RTC Unix time, last-good, source, validity; no mutation |
| `--query` | `std_sntp.queryBest`; prints the sample, never sets the clock |
| `--set-manual YYYY-MM-DDTHH:MM:SSZ` | validates UTC, then `timeSetManual` |

Exit codes: 0 ready, 1 invalid/network failure, 2 bad args, 3 state failure,
4 set-time failure, 5 approximate (`allow_approximate=true` only).

### 6.2 Config, paths, crash files

- Config: `z98time.ini`, section `[time]`, in the writable directory (exe dir
  when the create+delete probe succeeds, else `std_os.env("TEMP")`, else
  `C:\WINDOWS\TEMP`).
- Defaults: `floor=1767225600` (2026-01-01T00:00:00Z), `slack=86400`,
  `timeout_ms=1500`, `servers=pool.ntp.org,time.windows.com`,
  `allow_approximate=false`; optional `state` path (relative values resolve in
  the writable directory, absolute values are used as given).
- Default state: `z98time.st` in the same writable directory; no fallback
  subdirectory is created. State body is `version/last_good/source/
  uncertainty_ms` plus the CRC-32 tail from `std_state`.
- Exe directory: `std_os.modulePath` with the file name stripped; POSIX uses
  the current directory because `modulePath` returns null there.
- Trap: `std.debug.setTrapHandler`; `crash.dmp` register context plus
  `crash.log` preallocated-buffer backtrace frames.

### 6.3 Focused tier evidence (native, no live network, no host clock set)

Command (v158 seed compiler; `ZIG=/tmp/p5m1_std_fix/zig1_5_clean`,
`OUT=/tmp/p5m1_time`):

```sh
ZIG=/tmp/p5m1_std_fix/zig1_5_clean OUT=/tmp/p5m1_time \
  sh examples/z98/z98time/tests/tier_time.sh
```

Result: `TIER_TIME PASS` — 15 passed, 0 failed, 3 pending. The tier covers
missing/valid `--status`, invalid argument arity, state write/read, `--query`
bad args and an empty server list, malformed/invalid-calendar/out-of-range
`--set-manual` rejection with no state write, approximate exit 5 with
`allow_approximate=true`, invalid exit 1 without it, and a read-only
exe-directory/TEMP fallback. A transient 32-bit `settimeofday` interposer
returns success without touching the host clock so the positive `--set-manual`
state-write path is exercised; it is built by the tier and never committed.
No live network is used.

PENDING (real Win98 hardware, never PASS from CI): live-network SNTP
`--query`/`--ensure` rescue; the real `SetSystemTime` host-clock set for
`--set-manual`/SNTP success; the dead-CMOS -> SNTP -> `--status` operator
checklist.

### 6.4 No-CRT Win9x build evidence

```sh
ROOT="$PWD" DUMP_TARGET=-osw EXTRA_LIBS="-lwsock32" \
  bash scripts/win32_cross/cross_nocrt.sh \
  /tmp/p5m1_std_fix/zig1_5_clean examples/z98/z98time/main.zig \
  /tmp/p5m1_time/win /tmp/p5m1_time/z98time.exe
bash scripts/win32_cross/check_win9x_imports.sh /tmp/p5m1_time/z98time.exe 9x
```

Result: `XRUNRC=0` (dump rc 0, no errors/panics, no-CRT link ok) and
`IMPORT GATE PASS (9x)`. Imports are KERNEL32 (`SetSystemTime`) and WSOCK32
only. `SetSystemTime` was added to the 9x KERNEL32 whitelist exactly; no other
whitelist entry changed.

## 7. `qrtool` application (Task 10)

`examples/z98/qrtool` is the P5-M1 QR/BMP export tool (spec §9.2). It consumes
the frozen v158 seed stdlib (`std_qr`, `std_bmp`, `std_file`, `std_os`) and
adds no stdlib changes. The Windows-only `--show` path additionally uses
`std_gfx`; the native core and its tier never import it.

### 7.1 Modes and exit codes

| Mode | Behavior |
|:--|:--|
| `<payload> <out.bmp>` | encode and write a 1-bit BMP, 4 px/module, quiet zone |
| `<payload> --show` | Windows-only 80x40 `std_gfx` cell window, two characters per module |
| `--capacity` | print max payload and version table |

Exit codes: 0 success, 1 encode/write/window failure (including `TooLong`),
2 bad arguments. A payload above 53 bytes is rejected before the output file is
opened, so no partial BMP is created. A later header/row/flush failure removes
the partial file.

### 7.2 Capacity and BMP geometry

```text
max_payload=53
mode=byte ecc=L
version=1 size=21 data_codewords=19 ecc_codewords=7 capacity=17
version=2 size=25 data_codewords=34 ecc_codewords=10 capacity=32
version=3 size=29 data_codewords=55 ecc_codewords=15 capacity=53
```

The renderer grid is `(size + 8)` cells including the 4-module quiet zone. At
4 px/module the BMP is `(size + 8) * 4` square, rows are bottom-up and 1-bit
MSB-first, `bfOffBits=62`, and the palette is black(0)/white(1). Light and
quiet-zone pixels are white (bit 1); dark QR modules are black (bit 0).

| Version | Modules | BMP width/height | 1-bit row stride | File size |
|:--|:--|:--|:--|:--|
| 1 | 21 | 116 | 16 | 1918 |
| 2 | 25 | 132 | 20 | 2702 |
| 3 | 29 | 148 | 20 | 3022 |

### 7.3 Focused native tier

No external oracle was needed: the tier reuses the independent qrencode
4.1.1 HELLO matrix golden recorded in §4.2. Compiler: v158 seed
`/tmp/p5m1_std_fix/zig1_5_clean` (md5
`9b0f17fb245692bd4a93bc8008d4ef7c`).

```sh
ZIG=/tmp/p5m1_std_fix/zig1_5_clean OUT=/tmp/p5m1_qr \
  sh examples/z98/qrtool/tests/tier_qr.sh
```

Result: `TIER_QR PASS` — 11 passed, 0 failed, 3 pending (Windows cross/import,
Wine `--show`, and Win98 scan recorded separately). The tier builds `qrtool`
and the no-`std_gfx` `tests/qr_core_test.zig` natively and covers:

- exact `--capacity` table and `--capacity` extra-arg rc2;
- 17/18, 32/33, 53/54 version and `TooLong` boundaries;
- HELLO `renderCells` against the qrencode 4.1.1 21x21 golden and
  `renderMono(scale 4)` shape;
- HELLO BMP parse: header, palette, bottom-up rows, 4x4 px module blocks,
  quiet zone, and the full HELLO matrix;
- 53-byte version-3 BMP (148x148, stride 20) and 54-byte rejection with no
  output file;
- native `--show` reporting Windows-only with no file/window.

### 7.4 No-CRT Win9x build and Wine `--show` evidence

```sh
ROOT="$PWD" DUMP_TARGET=-osw EXTRA_LIBS="-luser32 -lgdi32" \
  bash scripts/win32_cross/cross_nocrt.sh \
  /tmp/p5m1_std_fix/zig1_5_clean examples/z98/qrtool/main.zig \
  /tmp/p5m1_qr/win /tmp/p5m1_qr/qrtool.exe
bash scripts/win32_cross/check_win9x_imports.sh /tmp/p5m1_qr/qrtool.exe 9x
```

Result: `XRUNRC=0` (dump rc 0, no errors/panics, no-CRT link ok) and
`IMPORT GATE PASS (9x)`. Imports are KERNEL32, GDI32, and USER32 only (DDraw is
loaded dynamically; no MSVCRT).

Wine evidence only (never a pixel gate): Wine 8.0 under Xvfb opened the real
DDraw cell window for both HELLO (version 1) and a 53-byte payload (version 3,
74 chars wide by 37 rows, inside the 80x40 grid). Each run printed
`qrtool: show ready 80x40`, presented 1:1 at `632x453`, and produced a
screenshot. A Wine run of `<payload> <out.bmp>` produced a BMP byte-identical
to the native tier output (md5 `d3e15627ba2741d7497d95ed70d0a0e2` for HELLO).

PENDING (operator Win98 hardware, never PASS from CI): scanning the exported
BMP with a phone and opening it in Paint on real Win98.

## 8. Win9x integration and operator acceptance (Task 11)

[updated: 2026-12-04 — P5 M1 Task 11]

### 8.1 Example matrix and fixture pin

The maintained example matrix is **30/30** dump/gcc/link over the current
`examples/z98` depth-1 entries. Per-entry recipe (there is no aggregate
runner): `$ZIG -fsafe -o OUT <entry>`, then `(cd OUT && sh build_target.sh
linux prog)`. The native `z98time` joins the matrix; `qrtool` imports
`std_gfx` and is Windows-only, so it joins `gfx_demo`/`undersanded`/`z9dbg`/
`z9edit` as a non-matrix entry (`demo` has no depth-1 entry).

The stdlib fixture pin is **384** dirs = 374 `repro/mi_matrix/stdlib_*` + 10
`stdlib_test/*` (`scripts/stdlib/expected_dirs.txt` was already correct).

### 8.2 No-CRT import gates (re-run)

Both apps were re-built with the v158 seed and `check_win9x_imports.sh ... 9x
PASS`; no `MSVCRT.DLL`.

| App | Dump/link | Imports |
|:--|:--|:--|
| `z98time` | `XRUNRC=0`, c=23, no-CRT link ok | KERNEL32 (`SetSystemTime`), WSOCK32 |
| `qrtool` | `XRUNRC=0`, c=18, no-CRT link ok | KERNEL32, GDI32, USER32 (DDraw dynamic) |

### 8.3 Wine smoke (evidence only, never PASS)

Wine 8.0, `WINEDEBUG=-all`:

- `z98time.exe --status` rc 0: `rtc=1796418520`, `last_good=none`,
  `source=none`, `status=ready`.
- `qrtool.exe --capacity` rc 0: exact `max_payload=53` version table.
- `qrtool.exe HELLO hello.bmp` rc 0: 1918-byte BMP, md5
  `d3e15627ba2741d7497d95ed70d0a0e2`.
- `qrtool.exe HELLO --show` under Xvfb: `qrtool: show ready 80x40`,
  `present 1:1 client=632x453 back=640x480 dest=(4,23)`.

### 8.4 Operator checklist

The real-hardware checklist lives with the apps:
`examples/z98/z98time/WIN98.md` (dead CMOS -> `--ensure` -> `--status`, valid
`--set-manual` on a scratch clock with `source`/validity, `--query` without
setting, read-only exe dir + `TEMP` fallback) and `examples/z98/qrtool/WIN98.md`
(`--capacity`, HELLO BMP, Paint, phone scan, 53/54 boundary, optional `--show`,
end-to-end flow). State format is §6.2; capacity/BMP geometry is §7.2.

### 8.5 PENDING (operator Win98, never PASS from CI)

- Live-network SNTP `--query`/`--ensure` rescue.
- Real `SetSystemTime` host-clock set for `--set-manual` / SNTP success.
- Dead-CMOS -> SNTP -> `--status` operator checklist.
- Phone QR scan from the exported BMP and the BMP opening in Paint on Win98.

## 9. P5-M2 Task 0 preflight, work compiler, and Python-oracle policy

[updated: 2026-12-04 — P5 M2 Task 0]

M2 execution root: `/workspace/znineeight/.worktrees/p5-m2-bytes-in-out`,
branch `p5/m2-bytes-in-out`, created from `zig1_start` at
`d932ec8a838a806c7f0f3d35bda5940ba3eb731a` (`Merge branch
'p5/m1-trusted-base' into zig1_start`). This section records the M2 baseline
only; the M1 sections above remain historical.

### 9.1 Baseline repository state (Task 0 Step 3)

| Fact | Value |
|:--|:--|
| Branch | `p5/m2-bytes-in-out` |
| Worktree | `/workspace/znineeight/.worktrees/p5-m2-bytes-in-out` |
| `zig1_start` HEAD | `d932ec8a838a806c7f0f3d35bda5940ba3eb731a` |
| HEAD subject | `Merge branch 'p5/m1-trusted-base' into zig1_start` |
| Seed | **v158** (`release/seed/zig1-seed.tgz`) |
| Fixed point / seed binary md5 | `9b0f17fb245692bd4a93bc8008d4ef7c` |
| std files | **76** (`std.zig` + 75 `std_*.zig`) |
| by-path std | **58** (48 public/core + 9 `*_pal` + 1 internal `std_rootca_data`) |
| Stdlib fixture pin | **384** = 374 `repro/mi_matrix` + 10 `stdlib_test` |
| Native example matrix | **30/30** |
| Working tree status | Clean except untracked M2 design+plan copied from the main tree for the Task 0 commit |
| M2 stdlib changes landed | None (baseline is pre-M2) |

M2 freeze target (not yet reached): **85** std files (`std.zig` + 84
`std_*.zig`), by-path **67** = 55 public/core + 11 `*_pal` + 1
`std_rootca_data`; stdlib pin **389** = 379 `repro/mi_matrix` + 10
`stdlib_test`. Design §7 is the count authority.

### 9.2 Seed-built M2 work compiler (Task 0 Step 2)

Built exactly with the plan recipe from the worktree root:

```sh
rm -rf /tmp/p5m2_work
bash scripts/seed/build_from_seed.sh release/seed/zig1-seed.tgz /tmp/p5m2_work
ZIG=/tmp/p5m2_work/zig1_5_clean
md5sum "$ZIG"
```

| Fact | Value |
|:--|:--|
| Work compiler path | `/tmp/p5m2_work/zig1_5_clean` |
| Work compiler md5 | `9b0f17fb245692bd4a93bc8008d4ef7c` |
| Two-hop closure | `hop1 == hop2 == 9b0f17fb245692bd4a93bc8008d4ef7c` |
| Work `lib/` std count | 76 (`std.zig` + 75 `std_*.zig`) |
| Build result | OK; warnings only (`warning[18]`; `warning[3033]` in `source_manager.zig`); no errors |

The work compiler is at the v158 fixed point, so M2 stdlib work starts from an
unmodified compiler. Task 0 does not run the full stdlib gate and does not
rotate the seed; those are Task 8 actions after the M2 stdlib freeze.

### 9.3 Python-oracle policy (Task 0 Step 4)

`python3 --version` at Task 0: **Python 3.11.2**.

- Python is a **correctness oracle only**; it is never a performance authority
  (performance is measured on Z98/Win98 hardware per design §12).
- Oracle runs are transient and live under `/tmp/m2_oracle`; no Python source,
  generated corpus, external code, or downloaded data is committed. Only the Z98
  fixtures/goldens and their expected outputs are committed.
- The oracle categories are fixed by design §14: Python `http.client`/
  `http.server` for HTTP request corpora, Python `email.parser` for multipart
  metadata/body checks, Python `bytes.find` for every multipart delimiter split
  offset, and a Python reference for path-sanitizer vectors.
- Each later task (Tasks 1-3) records its exact oracle command and version in
  this document when it runs; Task 0 itself runs no oracle beyond the standard
  build toolchain and `md5sum`.

Exact Win9x import whitelist additions for M2 are fixed in design §13 and are
not restated here.

### 9.4 P5-M2 Task 1 HTTP/1.1 oracle (2026-12-04)

[updated: 2026-12-04 — P5 M2 Task 1]

`python3 --version` at Task 1: **Python 3.11.2** (same as Task 0).

Transient scripts under `/tmp/m2_oracle` (never committed) used
`http.client`/`http.server`, `urllib.parse`, and `email.message` to generate
valid request corpora and confirm the fixture's expected fields:

```sh
python3 /tmp/m2_oracle/http1_oracle.py
python3 /tmp/m2_oracle/http1_response_oracle.py
```

`http1_oracle.py` starts an `http.server` handler on `127.0.0.1:0`, sends
requests with `http.client.HTTPConnection`, and prints method/target/path/
query/content-length/boundary. Observed corpus (Python 3.11.2):

```text
method=GET target=/search?q=1&x=2 path=/search query=q=1&x=2 content_length= boundary=None
method=POST target=/up path=/up query= content_length=5 boundary=None
method=POST target=/up path=/up query= content_length=87 boundary='----z98boundary'
method=HEAD target=/index.html path=/index.html query= content_length= boundary=None
```

`http1_response_oracle.py` parses the pinned response bytes with
`http.client.HTTPResponse` (`status`, `reason`, headers, body) and confirms a
HEAD response with `Content-Length: 5` yields `body_len=0`:

```text
resp200 (200, 'OK', {'Content-Type': 'text/plain', 'Content-Length': '5'}, b'hello')
head=200 reason=OK content-length=5 body_len=0
```

The committed `stdlib_http1_parse_xmod` fixture pins the tokenizer results,
error classifications (`BadRequest`, `HeaderTooLarge`, `UnsupportedMethod`,
`UnsupportedVersion`, `LengthRequired`, `UnsupportedTransferEncoding`,
`ExpectationFailed`), the exact 8192-byte header cap boundary, the
`connWithSend` short-write/`WouldBlock` resume, and body streaming/compaction.
No Python source or corpus is committed.

### 9.5 P5-M2 Task 1 fix round 1 — error/ambiguous oracle (2026-12-04)

[updated: 2026-12-04 — P5 M2 Task 1 fix round 1]

Extended the transient Python 3.11.2 oracle to cover the Task 1 Step 1
ambiguous/error cases. Exact command:

```sh
python3 /tmp/m2_oracle/http1_error_oracle.py
```

Observed output (Python 3.11.2; script not committed):

```text
python: oracle for split headers / errors / caps
method GET     -> accepted
method HEAD    -> accepted
method POST    -> accepted
method PUT     -> UnsupportedMethod
method DELETE  -> UnsupportedMethod
method OPTIONS -> UnsupportedMethod
split headers -> {'method': 'GET', 'path': '/split', 'host': 'ex', 'x_a': '1'}
bare-lf parsed headers -> [('Host', 'x'), ('X', 'y')]
cap exact len=8192 endswith_crlfcrlf=True
cap over  len=8193 endswith_crlfcrlf=True
CL missing  -> None -> LengthRequired
CL valid    -> '5' int=ok
CL invalid  -> 'abc' int=ValueError
CL negative -> '-1' int=ok
chunked TE='chunked' contains_chunked=True -> UnsupportedTransferEncoding
expect '100-continue' -> expect_continue
expect '200-continue' -> ExpectationFailed
```

Interpretation pinned by the fixture/contract: split headers across TCP writes
still parse; Python tolerates a bare LF, while §8.1 requires `BadRequest`; the
8192-byte block is accepted and 8193 is `HeaderTooLarge`; a missing POST
`Content-Length` is `LengthRequired` and non-digit/negative values are
`BadRequest`; `chunked` is `UnsupportedTransferEncoding`;
`Expect: 100-continue` sets `expect_continue` and any other expectation is
`ExpectationFailed`; only GET/HEAD/POST are accepted.

Also pinned in fix round 1: the response writer is all-or-nothing per caller
chunk. Each writer call passes at most `out.len` bytes; a mid-chunk
`WouldBlock` returns before copying any byte of that chunk, the caller resumes
with `flush`, then retries the same chunk. The fixture's `midbody` case starts
a chunk with 2 free bytes in an 8-byte `out` and asserts the buffer still ends
at `ABCDEF` (no partial `GH` copied), `sink_len=0`, then drains and resumes to
`ABCDEFGHIJ`. Bodies larger than `out` loop chunks + `flush`.

### 9.6 P5-M2 Task 2 — multipart oracle (2026-12-04)

[updated: 2026-12-04 — P5 M2 Task 2]

`std_multipart` was checked with a transient Python 3.11.2 oracle
(`email.parser` for metadata/body, `bytes.find` for delimiter offsets). Exact
commands:

```sh
python3 --version
python3 /tmp/m2_oracle/multipart_oracle.py
```

Observed (Python 3.11.2; script not committed):

```text
CASE multi boundary='----z98mp' blen=9 body_len=203
  delim_offsets=[0, 68, 188]
  part0 name='field' filename=None ct='text/plain' data_len=5 data=b'hello'
  part1 name='file' filename='a b.txt' ct='text/plain' data_len=12 data=b'line1\r\nline2'
CASE zero boundary='----z98mp' blen=9 body_len=141
  delim_offsets=[0, 63, 126]
  part0 name='empty' filename=None ct='text/plain' data_len=0 data=b''
  part1 name='tail' filename=None ct='text/plain' data_len=1 data=b'x'
CASE quoted-filename boundary='----z98mp' blen=9 body_len=145
  delim_offsets=[0, 130]
  part0 name='up' filename='semi;colon.txt' ct='application/octet-stream' data_len=3 data=b'ABC'
CASE missing-filename boundary='----z98mp' blen=9 body_len=88
  delim_offsets=[0, 73]
  part0 name='plain' filename=None ct='text/plain' data_len=10 data=b'nodatafile'
CASE eight-accept boundary='----z98mp' blen=9 body_len=511
  delim_offsets=[0, 62, 124, 186, 248, 310, 372, 434, 496]
  part0..part7 name='p0'..'p7' filename=None data=b'd0'..b'd7'
CASE nine-reject boundary='----z98mp' blen=9 body_len=573
  delim_offsets=[0, 62, 124, 186, 248, 310, 372, 434, 496, 558]
  part0..part8 name='q0'..'q8' filename=None data=b'e0'..b'e8'
CASE epilogue boundary='----z98mp' blen=9 body_len=249
  delim_offsets=[0, 68, 188]
  part0 name='field' filename=None data=b'hello'
  part1 name='file' filename='a b.txt' ct='text/plain' data=b'line1\r\nline2'
CASE boundary-in-payload boundary='----z98mp' blen=9 body_len=123
  delim_offsets=[0, 66, 85, 108]
  part0 name='bin' filename=None data_len=47 data=b'before ------z98mp after\r\n------z98mpextra\r\nend'
CASE boundary-71-reject boundary='a'*71 blen=71 body_len=8
  (boundary cap -> malformed)
CASE boundary-70-accept boundary='a'*70 blen=70 body_len=198
  delim_offsets=[0, 122]
  part0 name='ok' filename=None data_len=1 data=b'z'
```

Interpretation pinned by the committed `stdlib_multipart_scan_xmod` fixture:
`email.parser` reports a default `text/plain` content type when the part has no
`Content-Type`; the Z98 `Part` leaves `ct_len=0` in that case. The fixture pins
the whole-body event trace (`part_begin`, exact `part_data` bytes, `part_end`,
`done`), the 71-byte boundary reject (`malformed`), the 70-byte accept, the
8-part accept / 9-part reject, the final delimiter + discarded epilogue, and the
false boundary inside payload (`...\r\n------z98mpextra\r\n...` remains data).
It also feeds the multi-part body one byte at a time and splits it in two at
every byte offset (including every `bytes.find` delimiter offset) and checks the
concatenated `part_data` bytes and metadata identically. No Python source or
corpus is committed.

### 9.7 P5-M2 Task 3 — path83 sanitizer oracle (2026-12-04)

[updated: 2026-12-04 — P5 M2 Task 3]

`std_path83.sanitizeFilename` was checked with a transient Python 3.11.2 oracle
implementing §8.3 in order (strip the last `/`, `\`, or `:` component; reject
`.`/`..`; map outside `A-Z a-z 0-9 . _ -` to `_`; uppercase; reject reserved
device names when the segment before the first dot, after trimming trailing
dots and spaces, is a reserved stem; split at the last dot; truncate stem to 8
and extension to 3). A final `.`/`..` guard rejects an all-dot result
(`all_dots`). Exact commands:

```sh
python3 --version
python3 /tmp/m2_oracle/path83_oracle.py
```

Observed (Python 3.11.2; script not committed):

```text
plain=PLAIN.TXT
slash=TRAV.TXT
backslash=TRAV.TXT
drive=FILE.TXT
drive_rel=FILE.TXT
unc=UNC.TXT
mixed_sep=D.TXT
mixed_case=MIXED-CA.DAT
long_stem=LONGFILE.TEX
long_ext=LONGFILE.EXT
dot_stem=REPORT-2.TXT
map_chars=WEIRD_NA.BIN
no_ext=NOEXT
stem12=ABCDEFGH.TXT
ext4=ABCDEFGH.123
stem9=ABCDEFGH.123
last_dot=A.B.C
multi_accept=FILE.TAR.GZ
com_multi_accept=COM10.X.Y
com0=COM0.TXT
console=CONSOLE.TXT
underscore=_FOO-.TXT
stars=___.TXT
empty=err:InvalidName
dot=err:InvalidName
dotdot=err:InvalidName
traverse=err:InvalidName
drive_only=err:InvalidName
dir_only=err:InvalidName
res_con=err:InvalidName
res_con_ext=err:InvalidName
res_prn=err:InvalidName
res_aux=err:InvalidName
res_nul=err:InvalidName
res_com1=err:InvalidName
res_lpt9=err:InvalidName
res_multi=err:InvalidName
res_trailing=err:InvalidName
res_trailing_space=err:InvalidName
res_com_multi=err:InvalidName
all_dots=err:InvalidName
too_long=err:NameTooLong
tiny=err:NameTooLong
```

The committed `stdlib_path83_sanitize_xmod` fixture pins these lines.
`reserveUnique` join/collision is covered only by the Windows cross/Wine
`win_m2_path83_join_xmod` fixture (native Linux covers `sanitizeFilename` only
because the joined separator is `\`). No Python source or corpus is committed.

### 9.8 P5-M2 Task 4 — shell/writable-dir cross/Wine evidence (2026-12-04)

[updated: 2026-12-04 — P5 M2 Task 4]

Task 4 adds `std_shell` and its internal PAL `std_shell_pal`. There is no
Python oracle and no native fixture for this Windows-only surface: the
contract is the no-CRT cross build plus the Wine `win_m2_shell_xmod` probe,
which prints the exe and writable directories and exits 0. It is intentionally
not added to `scripts/stdlib/expected_dirs.txt`.

Exact commands (work compiler `/tmp/p5m2_work/zig1_5_clean`; std sources copied
to `/tmp/p5m2_work/lib/` first):

```sh
ROOT="$PWD" DUMP_TARGET=-osw EXTRA_LIBS="-lshell32 -ladvapi32 -luser32" \
  bash scripts/win32_cross/cross_nocrt.sh \
  /tmp/p5m2_work/zig1_5_clean \
  repro/mi_matrix/win_m2_shell_xmod/main.zig \
  /tmp/p5m2_shell /tmp/p5m2_shell/prog.exe
xvfb-run -a wine /tmp/p5m2_shell/prog.exe
```

Observed (2026-12-04):

```text
dump: rc=0 error_brk=0 panic=0 c=13 no-crt link ok
XRUNRC=0
exe=Z:\tmp\p5m2_shell
writable=Z:\tmp\p5m2_shell
WINE_RC=0
```

Both directories are non-empty. `writableDir` selected the exe directory
because its create+delete probe succeeded; the probe file was removed. The
`TEMP` and `C:\WINDOWS\TEMP` fallbacks are implemented per spec §8.4 but were
not exercised because the exe directory was writable. No Python source or
corpus is committed.


### 9.9 P5-M2 Task 9 — `z98shot` and shared shot writer (2026-12-05)

[updated: 2026-12-05 — P5 M2 Task 9]

Task 9 adds `examples/z98/z98shot`. The app reads `resident.ini` from
`std_shell.writableDir` (section `[shot]`: `outdir`, `delay` in milliseconds,
`cursor`), with missing/unreadable config falling back to `C:\OUTBOX`, 0 ms,
cursor off. `--out DIR`, `--delay MS`, and `--cursor` override the config;
delay is bounded `0..30000`. The app calls `std_shell.ensureDir`, reserves
`SHOT.BMP`/`SHOT~N.BMP` with `std_path83.reserveUnique`, captures through
`std_gdi_capture.screen`, optionally calls `drawCursor`, and writes a 24-bit
bottom-up BMP through `std_bmp` with rows from `height-1` down to 0. There is
no PNG path. The public `writeShot` entry point in
`examples/z98/z98shot/main.zig` is the shared writer Task 11 imports; no
separate shot module exists.

Exact focused-tier command:

```sh
ZIG=/tmp/p5m2_std/zig1_5_clean OUT=/tmp/p5m2_shot \
  sh examples/z98/z98shot/tests/tier_shot.sh
```

Observed (2026-12-05):

```text
dump: rc=0 error_brk=0 panic=0 c=22 no-crt link ok
XRUNRC=0
file: z98shot.exe: PE32 executable (console) Intel 80386
ok   - no-CRT build produced /tmp/p5m2_shot/z98shot.exe
ok   - missing config wrote C:\OUTBOX\SHOT.BMP (rc0)
ok   - resident.ini [shot] outdir/delay/cursor selected config_out
ok   - flags wrote flag_out/SHOT.BMP (rc0)
ok   - second flag run reserved SHOT~1.BMP
ok   - --delay 30001 -> rc2 with no capture
== tier_shot summary: 8 passed, 0 failed, 3 pending ==
TIER_SHOT PASS
```

The tier parsed the default and config/flag BMPs as 1024x768, 24 bpp,
bottom-up (`height` positive), header 54, stride 3072, image size
`768*3072`, and file size 2,359,350 bytes.

Task 14 added the exact §13 import-whitelist cases (SHELL32/ADVAPI32 DLLs plus
GDI32 `CreateDIBSection`/`GdiFlush` and USER32 `DrawIconEx`/`GetSystemMetrics`/
other listed names), so the final 9x gate is now `IMPORT GATE PASS (9x)` for
`z98shot.exe` (see §9.12); it imports no `MSVCRT.DLL` and has no unexpected
DLL. Real Win98 pixel content and cursor-on pixels remain **PENDING**;
Wine/Xvfb geometry is evidence only, never hardware PASS.

### 9.10 P5-M2 Task 12 — `z98drop` and shared drop engine (2026-12-05)

[updated: 2026-12-05 — P5 M2 Task 12]

Task 12 resumes the paused `z98drop` draft on seed v160. `drop.zig` is the
shared engine Task 13 imports. It implements `GET /`, `GET /shots`,
`GET /shots/<name>`, and `POST /upload?t=TOKEN`; 4 connections; per-connection
`PART0.TMP`..`PART3.TMP`; 8 KiB headers / 16 KiB body; 10 s header / 30 s body
idle / 10 min total; 32 MiB default / 64 MiB hard cap; `Connection: close`;
and HEAD/Content-Length rules. `pub fn qrUrlFits(url)` returns `url.len <= 53`.

The token is 16 random bytes encoded as 22 Base64url characters.
`CryptGenRandom` is used when available; the xorshift fallback is seeded from
`highRes`, `ticksMs`, process id, cursor position, and memory stats. The 22
byte comparison is a single XOR-accumulator loop with no early exit, and the
token plus counters persist in `drop.state` through `std_state`.

Two paused-draft defects surfaced under the Wine smoke and were fixed:
`initConn` never entered `read_headers`, so accepted sockets were selected but
never read; and `finalizeUpload` required `temp_open` after `part_end` had
already closed it, so every valid upload became `500`. The draft's local
`GetCursorPos` declaration was replaced with the Task 11 shared
`std_win32_shell.GetCursorPos` owner.

Exact focused-tier command:

```sh
ZIG=/tmp/p5m2_binding_std/zig1_5_clean OUT=/tmp/p5m2_drop \
  sh examples/z98/z98drop/tests/tier_drop.sh
```

Observed (2026-12-05):

```text
dump: rc=0 error_brk=0 panic=0 c=28 no-crt link ok
XRUNRC=0
ok   - file: /tmp/p5m2_drop/z98drop.exe: PE32 executable (console) Intel 80386
PENDING - Task 14 import whitelist additions
ok   - z98drop listening on port 18644
ok   - app wrote no stdout/stderr (drop.log only)
ok   - drop.state token is 22-char Base64url
ok   - GET / returns the upload form
ok   - HEAD / has matching Content-Length and no body
ok   - missing token -> 403
ok   - one-char token mismatch -> 403
ok   - multipart upload landed as INBOX/HELLO.TXT
ok   - path traversal name sanitized inside INBOX
ok   - 4 concurrent uploads all landed and left no PART*.TMP
ok   - GET /shots lists SHOT.BMP
ok   - GET /shots/SHOT.BMP served image/bmp bytes
ok   - HEAD /shots/SHOT.BMP has matching Content-Length
ok   - outbox traversal attempt -> 404
ok   - drop.state up counter = 6
== tier_drop summary: 18 passed, 0 failed, 4 pending ==
TIER_DROP PASS
```

Task 14 added the exact §13 whitelist cases (SHELL32/ADVAPI32 DLLs and the
listed KERNEL32/USER32/GDI32/WSOCK32 names), so the final 9x gate is now
`IMPORT GATE PASS (9x)` for `z98drop.exe` (see §9.12). Real Win98 networking,
throughput, and file integrity remain **PENDING**; Wine is evidence only.

### 9.11 P5-M2 Task 13 — `z98res` resident tray hub (2026-12-05)

[updated: 2026-12-05 — P5 M2 Task 13]

Task 13 adds `examples/z98/z98res`. The hub owns one hidden `std_resident`
window/menu/tray and three task slots: clock (30 s retry, then 24 h
`timeEnsure`), drop (1 s housekeeping plus `WM_SOCKET`), and shot (on-demand
capture). It consumes the shared `../z98drop/drop.zig` engine and the public
`writeShot` entry in `../z98shot/main.zig`; there is no second drop or capture
implementation.

`resident.ini` supplies `[resident] autostart/state_dir`, `[drop] host/port/
inbox/outbox/max_file_mb/max_conn`, and `[shot] outdir/delay/cursor`.
`z98time.ini` reuses the M1 `[time]` keys with the spec §9.3 defaults. The app
calls `std_shell.ensureDir` for `state_dir`, `inbox`, and `outbox`, logs normal
lifecycle/menu events to `resident.log`, and installs the M1 trap handler for
`crash.dmp`/`crash.log`; `drop.zig` keeps `drop.state`/`drop.log`.

Tray menu: Show upload URL / QR; Open inbox; Open outbox; Capture screenshot;
Sync time now; Start with Windows; Exit. `WM_COMMAND` is broadcast to all tasks
and each task ignores IDs it does not own. Show URL uses `[drop] host` only
when it is a dotted IPv4 no longer than 15 characters, otherwise
`std_net.localIp`; the URL is `http://HOST:PORT/?t=TOKEN`. A URL longer than 53
bytes shows an error and skips the QR. A valid URL writes `qr.bmp` through
`std_qr`/`std_bmp`, copies it to the clipboard, and shell-opens the BMP.

Lifecycle: per-title resident identity for single instance; `--install` and
`--uninstall` write/remove `HKCU\...\Run\z98res` with the quoted absolute exe
path; `--self-test` uses `openTest`, never calls `Shell_NotifyIconA`, ticks the
three slots 100 times with task work disabled, checks synthetic 53/54
`qrUrlFits` vectors, and writes a deterministic `qr.bmp`. Plan Task 13 Step 6
requires the tier to run self-test and prove the QR write, so this is the
plan-mandated deviation from spec §9.3's "ticks 100 times with no work" wording;
the task ticks themselves remain work-free.

Exact focused-tier command:

```sh
ZIG=/tmp/p5m2_binding_std/zig1_5_clean OUT=/tmp/p5m2_res \
  sh examples/z98/z98res/tests/tier_res.sh
```

Observed (2026-12-05):

```text
dump: rc=0 error_brk=0 panic=0 c=38 no-crt link ok
XRUNRC=0
ok   - file: /tmp/p5m2_res/z98res.exe: PE32 executable (console) Intel 80386
PENDING - Task 14 import whitelist additions
ok   - --self-test exit 0 (100 ticks, 53/54 qrUrlFits vectors)
ok   - qr.bmp is a 148x148 1-bit BMP (3022 bytes)
ok   - self-test wrote no stdout/stderr
ok   - --install wrote the quoted absolute Run value
ok   - --uninstall removed the Run value
== tier_res summary: 8 passed, 0 failed, 6 pending ==
TIER_RES PASS
```

Task 14 closed the import gap: the exact §13 whitelist cases are in
`check_win9x_imports.sh` and the final 9x gate is `IMPORT GATE PASS (9x)` for
`z98res.exe` (see §9.12). Real Win98 tray/menu, single-instance surfacing,
phone QR scan, clipboard/shell-open, shutdown flush, Run-key persistence, idle
CPU, capture pixels, and throughput remain **PENDING**; Wine is evidence only.

### 9.12 P5-M2 Task 14 — Win9x integration, import gates, matrix, corpus, operator checklist (2026-12-05)

[updated: 2026-12-05 — P5 M2 Task 14]

Task 14 closes the M2 Win9x integration surface without changing stdlib or app
source. `scripts/win32_cross/check_win9x_imports.sh` now carries the exact
design §13 additions: KERNEL32 `CreateMutexA`/`GetCurrentProcessId`/
`GlobalMemoryStatus`; USER32 `LoadIconA`/`GetMessageA`/`CreatePopupMenu`/
`AppendMenuA`/`TrackPopupMenu`/`DestroyMenu`/`SetTimer`/`KillTimer`/
`GetSystemMetrics`/`FindWindowA`/`DrawIconEx`/`GetWindowLongA`/`GetCursorPos`;
GDI32 `CreateDIBSection`/`GdiFlush`; WSOCK32 `WSAAsyncSelect`/`gethostname`;
and new SHELL32 (`Shell_NotifyIconA`, `ShellExecuteA`) and ADVAPI32
(`RegCreateKeyExA`, `RegSetValueExA`, `RegOpenKeyExA`, `RegDeleteValueA`,
`RegCloseKey`, `CryptAcquireContextA`, `CryptGenRandom`,
`CryptReleaseContext`) cases. `GetCursorInfo` stays out because it is resolved
dynamically. The three no-CRT v160 apps pass the exact 9x gate:

```text
IMPORT GATE PASS (9x): /tmp/p5m2_shot_v160/z98shot.exe
IMPORT GATE PASS (9x): /tmp/p5m2_drop/z98drop.exe
IMPORT GATE PASS (9x): /tmp/p5m2_res/z98res.exe
```

Native example matrix remains **30/30** dump/gcc/link over the design §14 list.
The generic aggregate loop in plan Step 2a assumes `main.zig` for every entry;
four entries actually use their own name (`func_ptr_return.zig`,
`mandelbrot.zig`, `quicksort.zig`, `sort_strings.zig`), and the emitted headers
include `<net_prelude.h>`/`<std_os_prelude.h>` with angle brackets so the dump
directory needs `-I .`. The documented per-entry recipe (`-o OUT <entry>`, then
`sh OUT/build_target.sh linux prog`) therefore remains authoritative and was
used for all 30. No extra native Linux libs are needed. Windows-only recipes
record their extras: `z98time` `-lwsock32`; `z9gb` `-luser32 -lgdi32 -lwinmm`;
`z9git` `-lgcc -lkernel32 -lwinmm` plus WSOCK32 when the network path is built;
`mud_server`/`z9torr` get `-lwsock32` from the emitted scripts.

Corpus classification with the v160 seed-built compiler
(`export ZIG=/tmp/p5m2_binding_std/zig1_5_clean`;
`bash scripts/corpus/classify "$ZIG" /tmp/p5m2_corpus.txt`) is
**1331 dirs = 1134 OK / 62 GREEN / 135 FAIL / 0 ICE / 0 CRASH**. The new M2
directories are classified rather than excluded:

| Directory | Class | Why |
|:--|:--|:--|
| `repro/mi_matrix/win_m2_resident_xmod` | OK | target-neutral resident PAL proof |
| `repro/mi_matrix/win_m2_wsa_async_xmod` | OK | WSAAsyncSelect/TCP compile proof |
| `repro/mi_matrix/win_m2_capture_xmod` | FAIL (Windows-only) | native gcc lacks `windows.h` |
| `repro/mi_matrix/win_m2_gdi_gfx_xmod` | FAIL (Windows-only) | native gcc lacks `windows.h` |
| `repro/mi_matrix/win_m2_path83_join_xmod` | FAIL (Windows-only) | native gcc lacks Win32 `CreateDirectoryA`/`RemoveDirectoryA` |
| `repro/mi_matrix/win_m2_shell_gfx_xmod` | FAIL (Windows-only) | native gcc lacks `shellapi.h` |
| `repro/mi_matrix/win_m2_shell_resident_xmod` | FAIL (Windows-only) | native gcc lacks `shellapi.h` |
| `repro/mi_matrix/win_m2_shell_xmod` | FAIL (Windows-only) | native gcc lacks `shellapi.h` |
| `examples/z98/z98drop` | FAIL (Windows-only) | native gcc lacks `wincrypt.h` |
| `examples/z98/z98res` | FAIL (Windows-only) | native gcc lacks `wincrypt.h` |
| `examples/z98/z98shot` | FAIL (Windows-only) | native gcc lacks `windows.h` |

These FAIL rows are expected Windows-only native classifications, not silent
exclusions; M2 adds **0 ICE / 0 CRASH**. Seed v160 is confirmed at **88 std
files** (`std.zig` + 87 `std_*.zig`), by-path **70** (58 public/core + 11
`*_pal` + 1 `std_rootca_data`), fixed point `9b0f17fb245692bd4a93bc8008d4ef7c`,
archive md5 `c2be9bde4163a00de7ab53d561fa7fe3`, Win9x zip md5
`f02aaf7d8475aba1b9525ef73dfb991f`, manifest md5
`ad06343af284a47e4f6a37fb00c5b209`; stdlib pin **389** = 379
`repro/mi_matrix` + 10 `stdlib_test`. The v159 85-file / 67-by-path values are
historical only.

Operator checklist for real Win98 (record exact output/screenshots; Wine/Xvfb
is evidence only and every line is **PENDING** until the operator runs it):
tray icon and seven-item menu; URL shown and QR BMP scanned by phone; upload
lands in `[drop] inbox` (`C:\INBOX` by default); Capture writes
`SHOT.BMP`/`SHOT~N.BMP` to `[shot] outdir` (`C:\OUTBOX` by default); browser
download of the outbox BMP; `WM_QUERYENDSESSION` flush with no `PART*.TMP`
left; `--install`/`--uninstall` Run-key write/remove and reboot persistence;
100-tick idle CPU/timer budget; and P2 file-transfer throughput. The maintained
hardware checklist is `examples/z98/z98res/WIN98.md`. Tray/menu, single-instance
surfacing, phone QR scan, clipboard/shell-open, shutdown flush, Run-key
persistence, idle CPU, capture pixel content, and throughput remain **PENDING**
on real hardware. Matrix remains 30/30; `z98drop`, `z98res`, and `z98shot` are
Windows-only non-matrix entries. No push, no seed rotation, and no full stdlib
rerun in Task 14.

### 9.13 P5-M3 Task 6 — `std_png` host-only PngSuite baseline (2026-12-07)

The PngSuite corpus is not present in the repository. Per the operator-approved
Step 4 authorization it was downloaded once to `/tmp` and is **never committed**
(as is the temporary harness).

- Source page: `http://www.schaik.com/pngsuite/` (official PngSuite page)
- Archive: `http://www.schaik.com/pngsuite/PngSuite-2017jul19.tgz`
- Version/date: **2017jul19** (Willem van Schaik; README copyright 2011)
- Archive SHA-256: `0294b244c95a8342c01b00010cf34abdcabc7c6a34fd0fe1bd963917537bfdc8`
- Archive MD5: `c46287810b2ac63ddff10d454b16dcff`
- Extracted archive file count: 178 (176 `*.png`, plus README/LICENSE)

Commands used:

```sh
curl -sSL -o /tmp/PngSuite-2017jul19.tgz \
  http://www.schaik.com/pngsuite/PngSuite-2017jul19.tgz
sha256sum /tmp/PngSuite-2017jul19.tgz
md5sum /tmp/PngSuite-2017jul19.tgz
rm -rf /tmp/pngsuite_2017jul19 && mkdir -p /tmp/pngsuite_2017jul19
tar xzf /tmp/PngSuite-2017jul19.tgz -C /tmp/pngsuite_2017jul19
```

Host harness (`/tmp/pngsuite_harness/main.zig`, not committed): a Z98 program
with `pub fn main(argc: i32, argv: [*]*const u8)` that calls `os.initArgs`,
`file.readAll` per argv path, `std_png.decode` into a 32 MiB arena, then prints
`OK <path> <w>x<h> crc <pixel-crc32>` or `ERR <path> <error>`, and a final
summary. Built with the seed work compiler and the same host gcc flags as the
fixture gate:

```sh
ZIG=/tmp/p5m3_work/zig1_5_clean
cp sf/src/std*.zig /tmp/p5m3_work/lib/
cd /tmp/pngsuite_harness && rm -rf out && mkdir out
"$ZIG" -ffast -o out main.zig
cd out && for f in *.c; do
  gcc -m32 -std=c89 -O0 -Wall -Wno-long-long -Wno-pointer-sign \
      -Wno-implicit-function-declaration -I . -c "$f" -o /dev/null
done
sh ./build_target.sh linux ./prog
```

Selection and run (interlaced `*i*` files and corrupted `x*.png` files are out
of the non-interlaced decoder profile; 35 interlaced and 14 corrupted files were
skipped):

```sh
cd /tmp/pngsuite_2017jul19
files=(); interlaced=0; invalid=0
for f in *.png; do
  b=${f%.png}
  case "$b" in x*) invalid=$((invalid+1)); continue;; esac
  if [ "${#b}" -ge 8 ] && [ "${b:3:1}" = "i" ]; then
    interlaced=$((interlaced+1)); continue
  fi
  files+=("$f")
done
echo "include=${#files[@]} interlaced_skipped=$interlaced invalid_skipped=$invalid"
/tmp/pngsuite_harness/out/prog "${files[@]}" \
  > /tmp/pngsuite_harness/run.txt 2>/tmp/pngsuite_harness/run.err
tail -1 /tmp/pngsuite_harness/run.txt
```

Result: `include=127 interlaced_skipped=35 invalid_skipped=14`;
`summary ok 127 fail 0`. All 127 included PNGs (all valid non-interlaced
PngSuite files plus the `PngSuite.png` logo) decoded to RGBA8 with no failures.
The corpus and harness live only under `/tmp` and are not tracked by git.

Fix round 1 (streaming PNG rework): `std_png` now decodes through
`std_deflate.inflateZlibStream` (32 KiB LZ77 history), so this baseline also
exercises the streaming fixed/dynamic-Huffman path. The same harness was
rebuilt against the streaming decoder and rerun over the same 127 files:
`summary ok 127 fail 0`, and the per-file `run.txt` output was byte-identical to
the pre-streaming baseline (`diff` empty).

M4A note (plan Task 2): this PngSuite harness is **full-decode-only** — it calls
`std_png.decode` and does not exercise the row-streaming `decodeScaled` path.
It is still a manual `/tmp` procedure, not a committed script. The
`stdlib_png_downscale_xmod` fixture is the scaled-path gate (filters, palette
depths, 16-bit high byte, fractional boxes, the row-width cap, 2M/4M destination
caps, and the 4000x3000 dimensions-only case).

### 9.14 P5-M3 Task 10 — `std_jpeg` host-only IJG/ITU baseline (2026-12-07)

The IJG/ITU JPEG corpus is not present in the repository. Per the
operator-approved Step 4 authorization it was downloaded once to `/tmp` and is
**never committed** (as is the temporary harness).

- Source: `https://www.ijg.org/files/jpegsrc.v9f.tar.gz` (Independent JPEG
  Group official source archive)
- Version/date: **9f, 14-Jan-2024** (`change.log`: `Version 9f  14-Jan-2024`)
- Archive SHA-256: `04705c110cb2469caa79fb71fba3d7bf834914706e9641a4589485c1f832565b`
- Archive MD5: `9ca58d68febb0fa9c1c087045b9a5483`
- Corpus in the archive: IJG `testorig.jpg` and `testimg.jpg` (baseline SOF0,
  227x149, Y 2x2 + chroma 1x1), `testimgp.jpg` and `testprog.jpg`
  (progressive SOF2), and `testimg.ppm` (reference pixels).

Commands used (transient, under `/tmp`):

```sh
curl -sSL -o /tmp/jpegsrc.v9f.tar.gz https://www.ijg.org/files/jpegsrc.v9f.tar.gz
sha256sum /tmp/jpegsrc.v9f.tar.gz
md5sum /tmp/jpegsrc.v9f.tar.gz
rm -rf /tmp/ijg9f && mkdir -p /tmp/ijg9f
tar xzf /tmp/jpegsrc.v9f.tar.gz -C /tmp/ijg9f
cd /tmp/ijg9f/jpeg-9f
./configure --disable-shared
make -j2 djpeg cjpeg
./djpeg -dct fast -nosmooth -ppm testorig.jpg > /tmp/ijg9f/testorig.ppm
./cjpeg -sample 1x1 -quality 90 -outfile /tmp/ijg9f/testimg_444.jpg testimg.ppm
./cjpeg -sample 2x1 -quality 90 -outfile /tmp/ijg9f/testimg_422.jpg testimg.ppm
./cjpeg -sample 2x2 -quality 90 -outfile /tmp/ijg9f/testimg_420.jpg testimg.ppm
./cjpeg -sample 2x2 -quality 90 -restart 1 -outfile /tmp/ijg9f/testimg_rst.jpg testimg.ppm
```

Oracle configuration: **IJG `djpeg` 9f** with `-dct fast -nosmooth -ppm`,
matching `std_jpeg`'s integer AA&N IDCT and nearest-sample chroma upsampling
(the default ISLOW/fancy configuration is not a like-for-like comparison).
Host harness `/tmp/jpeg_harness/main.zig` (not committed): a Z98 program that
reads each JPEG with `std_file.readAll`, calls `std_jpeg.decode` into a 64 MiB
arena, and writes raw RGBA8. It was emitted with the seed work compiler
`/tmp/p5m3_work/zig1_5_clean` and compiled with the fixture gate's host gcc
flags (`-m32 -std=c89 -O0 -Wall ...`). A transient Python 3.11.2 script
(`/tmp/jpeg_harness/compare.py`, not committed) compared R/G/B channels against
the `djpeg` PPM, reporting max and mean absolute differences.

Results (`max` = largest absolute per-channel difference, `mean` over all
R/G/B samples):

| Input | Layout | Result | max | mean | channels > 4 | > 8 |
|:--|:--|:--|--:|--:|--:|--:|
| `testorig.jpg` | baseline 4:2:0 | OK 227x149 | 5 | 1.0171 | 7 | 0 |
| `testimg.jpg` | baseline 4:2:0 | OK 227x149 | 5 | 0.9639 | 7 | 0 |
| `testimg_444.jpg` | generated 4:4:4 | OK 227x149 | 6 | 1.0165 | 23 | 0 |
| `testimg_422.jpg` | generated 4:2:2 | OK 227x149 | 5 | 1.0153 | 24 | 0 |
| `testimg_420.jpg` | generated 4:2:0 | OK 227x149 | 6 | 1.0209 | 28 | 0 |
| `testimg_rst.jpg` | generated 4:2:0 + restart 1 | OK 227x149 | 6 | 1.0209 | 28 | 0 |
| `testgray.jpg` | generated grayscale | OK 227x149 | 4 | 0.5187 | 0 | 0 |
| `testimgp.jpg` | progressive SOF2 | `ERR Unsupported` | - | - | - | - |
| `testprog.jpg` | progressive SOF2 | `ERR Unsupported` | - | - | - | - |

Summary: all six baseline files decoded; the residual difference is bounded by
6 levels (mean ~1.0) and comes from `std_jpeg`'s wider integer IDCT arithmetic
and colour-conversion rounding versus libjpeg's fast 16-bit multipliers. No
channel differs by more than 6. Both progressive files are cleanly
`Unsupported`. The corpus, binaries, oracle PPMs, harness, and Python script
live only under `/tmp` and are not tracked by git.

### 9.15 P5-M3 Task 19 — Win9x integration, imports, matrix, corpus, operator checklist (2026-12-07)

[updated: 2026-12-07 — P5 M3 Task 19]

Task 19 closes the M3 Win9x integration surface without changing stdlib or app
source. `scripts/win32_cross/check_win9x_imports.sh` now carries the exact M3
USER32 addition `SystemParametersInfoA` (the wallpaper setter). The other M3
symbols were already whitelisted: USER32 `GetSystemMetrics`, `GetDC`,
`ReleaseDC`; GDI32 `CreateDIBSection`, `StretchDIBits`; ADVAPI32
`RegCreateKeyExA`, `RegSetValueExA`, `RegOpenKeyExA`, `RegCloseKey`. DDraw
stays dynamic (`DirectDrawCreate` is the only DDRAW import) and `GetCursorInfo`
stays out. `GetDeviceCaps` is not a new M3 addition (it was already whitelisted
for the GDI/gfx path). The three no-CRT v166 apps pass the exact 9x gate:

```text
IMPORT GATE PASS (9x): /tmp/p5m3_view/z98view.exe
IMPORT GATE PASS (9x): /tmp/p5m3_wall/z98wall.exe
IMPORT GATE PASS (9x): /tmp/p5m3_zip/z98zip.exe
```

`z98wall` imports WSOCK32 because the HTTPS fetch path pulls `std_net`;
`z98view` and `z98zip` do not. Native example matrix remains **30/30**
dump/gcc/link (documented per-entry recipe: `-ffast -o OUT <entry>`, then
`sh OUT/build_target.sh linux prog`). The Windows-only non-matrix entries are
`demo`, `gfx_demo`, `qrtool`, `undersanded`, `z9dbg`, `z9edit`, `z98drop`,
`z98res`, `z98shot`, `z98view`, `z98wall`, `z98zip`; the remaining 30 include
`z98time`, `z9gb`, `z9git`, `z9play`, `z9torr`, and `z9zstddecomp`.

Corpus classification with the v166 seed-built compiler
(`ZIG=/tmp/p5m3_std/zig1_5_clean`;
`bash scripts/corpus/classify "$ZIG" /tmp/p5m3_corpus.txt`) is
**1358 dirs = 1156 OK / 62 GREEN / 140 FAIL / 0 ICE / 0 CRASH**. The 21 new M3
directories are classified rather than excluded:

| Directory | Class | Why |
|:--|:--|:--|
| 15 `repro/mi_matrix/stdlib_*_xmod` M3 fixtures | OK | codec/image/JSON/ZIP baseline |
| `repro/mi_matrix/win_m3_px_variable_xmod` | FAIL (Windows-only) | native gcc lacks `windows.h` |
| `repro/mi_matrix/win_m3_screen_metrics_xmod` | FAIL (Windows-only) | native gcc lacks `windows.h` |
| `repro/mi_matrix/win_m3_wallpaper_xmod` | FAIL (Windows-only) | native gcc lacks `windows.h`/`shellapi.h` |
| `examples/z98/z98view` | FAIL (Windows-only) | `std_gfx_px` GDI path |
| `examples/z98/z98wall` | FAIL (Windows-only) | `std_shell`/Win32 registry |
| `examples/z98/z98zip` | OK | target-neutral console ZIP tool |

These are expected Windows-only native classifications, not silent exclusions;
M3 adds **0 ICE / 0 CRASH**. Relative to the post-M2 v161 baseline (1337 dirs =
1140 OK / 62 GREEN / 135 FAIL) M3 is **+21 dirs = +16 OK / +5 FAIL**.

Operator checklist for real Win98 (record exact output/screenshots; Wine/Xvfb
is evidence only and every line is **PENDING** until the operator runs it):

- **Viewer:** open PNG/JPEG/GIF/BMP/TGA/PNM, `--fit` letterbox, `--save` BMP
  opens in Paint, Esc/close exits; unsupported WebP/AVIF/HEIC/JPEG XL print the
  conversion message.
- **Watermark:** 1x at width `<=800`, 2x above; bottom-left date/credit block.
- **1024x768 wallpaper:** `wall.bmp` is exactly 1024x768, 24-bit, fills the
  screen untiled/unstretched; `TileWallpaper=0`, `WallpaperStyle=0`.
- **Resolution matrix:** 640x480, 800x600, 1024x768, 1280x1024, 1600x1200 —
  exact screen-sized BMP and the expected watermark scale each time.
- **Offline cache:** `mode=collection` rotates `COLLECT\MANIFEST.INI` with no
  network; missing/corrupt manifest or no usable slot keeps the last wallpaper.
- **Fetch:** `mode=fetch` fetches the manifest and one image over HTTPS (CRC
  stored in `MANIFEST.INI`); offline/TLS/DNS failure keeps the last wallpaper.
- **ZIP optional:** `z98zip list`/`extract` are optional and not required for
  the M3 exit demo.
- **PENDING:** real Win98 OWC/MSVC/MinGW hardware results, window pixels, tray/
  resident hourly behavior, and fetch on real hardware remain operator evidence.

The maintained app checklists are `examples/z98/z98view/WIN98.md` and
`examples/z98/z98wall/WIN98.md`; the kit cookbook is `lin_bin/cookbook.md`. No
push, no seed rotation, and no full stdlib rerun in Task 19.

### 9.16 P5-M4A Task 6 — full stdlib gate and seed v167 (2026-12-08)

The P5-M4A refinements freeze at seed **v167**, rotated with
`scripts/seed/archive_seed.sh` from packaging base HEAD `f79c3e4d`. The
compiler is unchanged, so the fixed point stays
`1a42993a219f5f402bd906503ba814d5`; the archived binary, the `gen/` set (48
`.c` + 49 `.h`, 13,146,829 bytes), and `lib/` are the same compiler state as
v166, with `lib/` carrying the new std sources.

| field | value |
|---|---|
| seed | `release/seed/zig1-seed.tgz` (v167) |
| archive md5 | `4e6fb6cae4181f88333b2a4e3fefa5e4` |
| Win9x zip | `release/seed/zig1_seed_w9.zip` (md5 `29c660410e78d8ce4e2137ef560b1f6b`) |
| fixed point | `1a42993a219f5f402bd906503ba814d5` |
| `lib/manifest.md5` | `9dc24e80799b0279a5deea5dc0e3d68e` (97 std files) |
| std counts | 97 files / 96 `std_*.zig` / by-path 79 (67+11+1) |

The archived `lib/` is byte-identical to `sf/src/std*.zig` (all 97 files
`cmp`-equal); archive/zip/manifest md5s above are recorded in
`release/seed/CHANGELOG.md` and the docs.

Gates (all on `/tmp/p5m4a_work/zig1_5_clean` with `sf/src/std*.zig` copied to
its `lib/`):

- **Full stdlib gate:** `run_fixtures.sh` = **409 PASS / 0 FAIL over 409
  dirs** (404-dir baseline + the five new pinned Linux fixtures).
- **Default `-fsafe` harness:** **18/18 PASS**, all `rc=0`, **0 traps**, over
  the new JPEG/PNG/resident/shell fixtures plus the existing crypto/JPEG/PNG
  (and resident dispatch) fixtures. `run_fixtures.sh` alone is `-ffast`; this
  safe run is the trap-count evidence.
- **Crosscheck:** **10/10** modules.
- **Binding gate:** `BINDING GATE OK (97 std files; 79 by-path = 67
  public/core + 11 PAL + 1 data)` (97/96/17/79/67/11/1 unchanged; no edit
  required).
- **Emit gate:** `check_emit_support.sh` = **9/9** support files
  byte-identical (6 core + 3 conditional preludes).

New pinned Linux fixtures (all PASS, in `scripts/stdlib/expected_dirs.txt`):
`repro/mi_matrix/stdlib_jpeg_scale_xmod`,
`repro/mi_matrix/stdlib_png_downscale_xmod`,
`repro/mi_matrix/stdlib_resident_launch_xmod`,
`repro/mi_matrix/stdlib_qr_dib_xmod`,
`repro/mi_matrix/stdlib_shell_lan_xmod`. The Windows-only companion fixtures
(`win_m4a_resident_launch_xmod`, `win_m4a_qr_window_xmod`,
`win_m4a_lan_xmod`) are intentionally not pinned.

PngSuite caveat (repeated from §9.13): the host PngSuite harness is
**full-decode-only** — it calls `std_png.decode` and does not exercise the
row-streaming `decodeScaled` path, and it remains a manual `/tmp` procedure.
`stdlib_png_downscale_xmod` is the scaled-path gate (filters, palette depths,
16-bit high byte, fractional boxes, the row-width cap, 2M/4M destination caps,
and the 4000x3000 dimensions-only case).

LAN API placement / D37: per the Task 5 operator ruling the LAN address
selection lives in `std_net` (`localAddresses`, `lanCandidates`,
`selectLanAddress`, `lanAddress`) and `std_shell` stays clean. The full gate
initially exposed a cross-module local name collision in the compiler
(`error[3062]: index 61 outside array of length 8` from `std_net.lanCandidates`
in `stdlib_pathfind_plus_xmod`), recorded as **D37** in
`examples/compiler_defects.md` (docs commits `c0d41f5d`, corrected
`f79c3e4d`). The authorized workaround prefixes every `lanCandidates`
local/parameter (`lan_out`, `lan_all`, `lan_n`, `lan_count`, `lan_i`,
`lan_j`, `lan_dup`) at commit `952e865e`; the fixture now emits `rc 0`.
Those D37 docs/fix commits are separate from the Task 6 freeze commit.

### 9.17 P5-M4A Task 6c — PNG scratch API and seed v168 (2026-12-09)

Task 6b moved the PNG row buffers to a caller scratch arena
(`std_png.decode`/`decodeScaled` now take `(src, arena, scratch, ...)`;
`RowSink`, `ScaledSink`, and `vsum` live in `scratch`, and `arena` holds only
the output image). Task 6c rotates the seed for that operator-approved API
change. Per plan amendment Ruling 1A, **v168 is the M4A seed**; the compiler
source is unchanged, so the self-emission fixed point is unmodified.

| field | value |
|---|---|
| seed | `release/seed/zig1-seed.tgz` (v168) |
| packaging base HEAD | `45e7c55e` (Task 6b `feat(std): move PNG row buffers to scratch`) |
| archive md5 | `3c23fe3a3806f400c7c7712b3de346ca` |
| Win9x zip | `release/seed/zig1_seed_w9.zip` (md5 `a59e43f35747f2ad3633506b61d1562d`) |
| archive binary md5 | `1a42993a219f5f402bd906503ba814d5` (= fixed point) |
| fixed point | `1a42993a219f5f402bd906503ba814d5` (unchanged) |
| `gen/` | 48 `.c` + 49 `.h`, 13,146,829 bytes |
| `lib/manifest.md5` | `b7831914677b41cd4bdfc78f8e1c97c9` (97 std files) |
| std counts | 97 files / 96 `std_*.zig` / by-path 79 (67+11+1) |

A fresh compiler built from the committed v167 archive
(`scripts/seed/build_from_seed.sh`) closed two-hop at
`hop1 == hop2 == 1a42993a219f5f402bd906503ba814d5` with 97 `lib/` files; the
self-emission dump had the same module `gen/` set as v167. The archived `lib/`
is byte-identical to `sf/src/std*.zig` (all 97 files `cmp`-equal) and the
archive/zip/manifest md5s above are recorded in `release/seed/CHANGELOG.md`.

Gates (all on `scripts/seed/build_from_seed.sh`-built `/tmp/p5m4a_work/zig1_5_clean`
with `sf/src/std*.zig` copied to its `lib/`):

- **Full stdlib gate:** `run_fixtures.sh` = **409 PASS / 0 FAIL over 409
  dirs**.
- **Crosscheck:** **10/10** modules.
- **Binding gate:** `BINDING GATE OK (97 std files; 79 by-path = 67
  public/core + 11 PAL + 1 data)` (97/96/17/79/67/11/1 unchanged; no edit
  required).
- **Emit gate:** `check_emit_support.sh` = **9/9** support files
  byte-identical (6 core + 3 conditional preludes).

The PNG fixtures and the `z98view`/`z98wall` callers pass the new scratch
arena; the 2M/8MB boundary evidence in `stdlib_png_downscale_xmod` confirms the
image arena holds only the output pixels. The PngSuite caveat from §9.13/§9.16
stands (full-decode-only; `stdlib_png_downscale_xmod` is the scaled-path gate).

### 9.18 P5-M4B Task 13 — full stdlib gate, PQ/TLS freeze, and seed v169 (2026-12-09)

The P5-M4B post-quantum/TLS freeze first closed at seed **v169**, rotated with
`scripts/seed/archive_seed.sh` from packaging base HEAD `ad71915d`. Only the
stdlib payload changed; the compiler source is unchanged, so the self-emission
fixed point stays `1a42993a219f5f402bd906503ba814d5` and the `gen/` set is
unchanged (48 `.c` + 49 `.h`, 13,146,829 bytes). The binding contract was
updated **before** the gate to 103 files / 102 `std_*.zig` / 17 re-exports /
by-path 85 = 73 public/core + 11 PAL + 1 data.

| field | value |
|---|---|
| seed | `release/seed/zig1-seed.tgz` (v169) |
| packaging base HEAD | `ad71915d` |
| archive md5 | `0299e98c68d41ee0d9cb3f42e5cf2d8e` |
| Win9x zip | `release/seed/zig1_seed_w9.zip` (md5 `06235b86850f5c978f59f1c57fc99503`) |
| archive binary md5 | `1a42993a219f5f402bd906503ba814d5` (= fixed point) |
| fixed point | `1a42993a219f5f402bd906503ba814d5` (unchanged) |
| `lib/manifest.md5` | `b43890ee1bf59161cec3d8c04e410aac` (103 std files) |
| std counts | 103 files / 102 `std_*.zig` / by-path 85 (73+11+1) |

A fresh build from the committed v168 archive (`scripts/seed/build_from_seed.sh`)
closed two-hop at `hop1 == hop2 == 1a42993a219f5f402bd906503ba814d5` with 103
`lib/` files. The archived `lib/` is byte-identical to `sf/src/std*.zig` (all
103 files `cmp`-equal) and the archive/zip/manifest md5s above are recorded in
`release/seed/CHANGELOG.md`.

**Six new modules.** `std_shake` (SHAKE128/256, SHA3-256/512, Keccak-f[1600]),
`std_mlkem` (FIPS 203 ML-KEM-512/768/1024), `std_mldsa` (FIPS 204 verify for
ML-DSA-44/65/87), `std_slhdsa` (FIPS 205 verify for all 12 SHA2/SHAKE
128/192/256 s/f sets), `std_pq_hybrid` (RFC 10024 X25519MLKEM768 and
SecP256r1MLKEM768 combiners), and the test-only `std_pq_test` KAT/downgrade/root
registry.

**KAT provenance.** NIST ACVP FIPS 203 (`std_mlkem`: 9 vectors), FIPS 204
(`std_mldsa`: 6 external-pure `sigVer` vectors), and FIPS 205 (`std_slhdsa`: 12
external-pure good vectors) subsets; SHAKE/SHA3 vectors generated with Python
`hashlib` plus an independent Keccak-f[1600]; hybrid combiner vectors are
locally derived RFC 10024 transcripts (RFC 10024 publishes no transcript test
vectors, and the plan claims none).

**Exact wire values.** PQ TLS hybrid groups `X25519MLKEM768 = 0x11EC` and
`SecP256r1MLKEM768 = 0x11EB` (client shares 1216/1249 B, server shares
1120/1153 B); ML-DSA signature schemes `0x0904`/`0x0905`/`0x0906`; SLH-DSA
SHA2-128s/128f/192s/192f/256s/256f = `0x0911..0x0916` and SHAKE-128s/128f/
192s/192f/256s/256f = `0x0917..0x091C`. PQ X.509 uses the 15 CSOR OIDs
`2.16.840.1.101.3.4.3.17..31` (ML-DSA-44/65/87 then the 12 SLH-DSA sets), with
no AlgorithmIdentifier parameters; the unregistered sibling
`2.16.840.1.101.3.4.3.99` and SHA-1 remain unknown/`UnsupportedAlgorithm`.

**Classical closure.** X25519/P-256/P-384, RSA PKCS#1 v1.5/PSS, TLS 1.2, and
the TLS 1.3 classical fallback are unchanged; `offer_pq = false` and a
classical server selection remain fail-closed. `TLS_HANDSHAKE_MAX` stays
`65536`: a certificate handshake message exactly at 64 KiB is accepted and a
larger SLH-DSA chain (70,013-byte message) is explicitly `RecordTooLarge`
(`stdlib_tls_large_chain_xmod`).

Gates (all on the v169-built `/tmp/p5m4b_work/zig1_5_clean`):

- **Full stdlib gate:** `verify_stdlib.sh` = `run_fixtures` **427 PASS / 0 FAIL
  over 427 dirs** (409 baseline + the 18 new M4B dirs), crosscheck **10/10**,
  then `BINDING GATE OK (103 std files; 85 by-path = 73 public/core + 11 PAL +
  1 data)`, ending in **`STDLIB GATE OK`**.
- **KAT accessors non-empty:** SHAKE 16, ML-KEM 9, ML-DSA 6, SLH-DSA 12, hybrid
  2 vectors; the registry fixture returns `pq registry ok`.
- **Default `-fsafe`:** `run_crypto_safe.sh` **40/40 PASS** and
  `run_ecc_safe.sh` **40/40 PASS** over the crypto/KEM/signature/TLS/X.509
  fixtures, all `rc=0`, **0 traps/panics**.
- **Crosscheck:** **10 PASS / 0 FAIL over 10 modules**.
- **Emit gate:** `check_emit_support.sh` **9/9** support files byte-identical
  (6 core + 3 conditional preludes). The known pre-existing
  `examples/z98/z9git/httpgit.zig` emit failure is outside this gate and did not
  appear; it remains a pre-existing base blocker, not fixed here.

**Performance/memory (default `-fsafe`, gcc `-O0`, 32-bit).** Emitted-binary
section sizes (`text`/`data`/`bss`): `stdlib_mlkem_kat_xmod`
1,023,862/596/421,684 B, `stdlib_mldsa_kat_xmod` 992,862/596/421,684 B,
`stdlib_slhdsa_kat_xmod` 1,497,386/2,048/421,684 B,
`stdlib_tls_pq_handshake_xmod` 1,505,906/1,088/292,404 B,
`stdlib_tls_large_chain_xmod` 1,513,766/1,088/1,038,676 B. Primitive stack
frames are small: Keccak-f[1600] 2,432 B, ML-KEM/ML-DSA `ntt`/`invNtt` 320-416
B, `sampleNtt` 2,160 B (all <=4 KiB); ML-KEM decapsulation
(`mlkemDecapsInternal`) is 11,680 B (<=16 KiB). The full emitted `-O0` stack
frames (observed `.su` maxima across the KAT/TLS fixtures) are larger because
the emitter hoists nested locals and the fixtures own large buffers:
`pq_fixture buildFlight` 251,456 B, `std_tls handleCertificateVerify`
190,800 B, `std_mldsa verifyWithContext` 132,000 B (TLS PQ fixture),
`std_mlkem pkeEncrypt` 114,352 B, `std_mlkem` keygen 112,512 B, ML-DSA KAT
`verifyWithContext` 50,960 B, `sha512Block` 23,344 B, and ML-KEM KAT
`pkeEncrypt` 18,288 B. Per operator ruling R7, the literal all-set ML-DSA-65
<=16 KiB and largest-frame <=4 KiB budgets are **waived as recorded
limitations**; this document does not claim them. The recorded primitive
Keccak/NTT <=4 KiB and ML-KEM decapsulation <=16 KiB bounds above stand, the
algorithmic working sets remain bounded, and caller output buffers are not
stack copies. Timings (unoptimized
`-O0`, no hardware claim): SHAKE KAT 0.07 s, ML-KEM KAT 75.58 s (includes 1,000
round-trips), ML-DSA KAT 2.26 s, SLH-DSA KAT 65.47 s, large-chain fixture
10.98 s; peak RSS 2.0-3.4 MiB. **Hardware performance remains PENDING.**

**Constant-time audit (Task 0 checklist, re-checked on the frozen source).**
- **ML-KEM decaps/FO (A1-A8): PASS.** `mlkemDecapsInternal` branches only on
  public lengths/parameters; secret bytes are read sequentially; the
  re-encryption compare is a full-length XOR/OR with no early exit and the
  implicit-rejection select is a mask/select (no secret branch); malformed
  ciphertext takes the full path; Keccak/NTT loops are fixed-bound; no secret
  logging.
- **ML-DSA verify (B1-B6): PASS.** Public-only inputs; pk/sig lengths checked
  before parse; `hintBitUnpack` validates count/order/bounds before indexing;
  fixed loops; 64-bit products only at the modulus boundary; wrong
  message/key/signature/length reject with `error.BadSignature` and no panic.
- **Keccak/SHAKE (C1-C6): PASS.** `keccakF1600` always runs 24 rounds; state is
  `[50]u32`; lane rotates use the masked-shift idiom; XOF padding/domain are
  fixed by algorithm/output length; no secret logging.

The independent plan review and operator approval are still required; no merge
until then.

### 9.19 P5-M4B Task 15 — post-review PQ constant-collision fix, stack measurement, and seed v170 (2026-12-09)

The post-review Critical defect was a cross-module top-level constant collision
in the frozen emitter (**D38**): `std_mlkem`, `std_mldsa`, and `std_slhdsa` each
declared `MAX_K`, and the first module in the import graph won for every
unqualified reference. A program importing `std_mlkem` before `std_mldsa` got
ML-DSA arrays sized 4 instead of 8 (stack OOB); SLH-DSA's 35-entry arrays could
be undersized in the reverse order. The same class also affected the shared
`Q` (`std_mlkem.Q = 3329` vs `std_mldsa.Q = 8380417`): an inlined ML-DSA
modulus comparison used the literal `3329`. No compiler fix was authorized.

**Source workaround (operator-approved).** Unique-prefix the colliding module
constants and update every use:

| module | constants |
|---|---|
| `std_mlkem` | `MLKEM_MAX_K = 4`, `MLKEM_Q = 3329` |
| `std_mldsa` | `MLDSA_MAX_K = 8` |
| `std_slhdsa` | `SLH_MAX_K = 35` |

The shared `N = 256` and the module-hashed `Zetas`/`Poly` symbols did not cause
observable corruption and were left unchanged. The `std_slhdsa`-first import
workarounds were removed from `examples/z98/z98tls/main.zig` and
`examples/z98/z98tls/tests/make_fixture.zig`.

**Hostile import-order regressions.** `stdlib_mldsa_kat_xmod` now imports
`std_mlkem` before `std_mldsa`; `stdlib_slhdsa_kat_xmod` imports `std_mldsa`
before `std_slhdsa`. With the pre-rename constants both fixtures fail
(RED: trace/breakpoint trap, stdout mismatch); with the rename both valid KAT
sets pass (GREEN). No new fixture dirs were added; the pin stays 427.

**`sampleInBall`.** `sf/src/std_mldsa.zig` now copies the first 8 sign bytes
into a local before any SHAKE256 re-squeeze, so sign bits are never read from a
re-filled block (they were previously read from the working buffer and could
drift after the first 136-byte block). The KAT fixtures do exercise
`sampleInBall` through verification (`mldsaVerifyContext` -> `verifyWithContext`
-> `sampleInBall`), but no committed vector forces the **`>136`-byte XOF
re-squeeze branch**. That branch therefore remains verified **by inspection
only**; the production verifier uses `sampleInBall` and there is no ML-DSA
signer in production, so only the verifier path is present. No test-only public
API was added and no stdlib behavior changed; the regression is recorded as a
deferred minor entry in the ledger.

**`-fsafe` app tier.** `examples/z98/z98tls/tests/tier_tls_probe.sh` now builds
a second `z98tls` with `-fsafe` and reruns the four recorded replay cases
(classical/PQ x key=value/`--json`); the `-ffast` build and replay remain as the
supplemental regression. Result: **14/14 PASS** (8 fast-path + safe build + 4
safe replay + Win9x import gate 2 DLLs).

**Stack measurement (renamed source, `-fsafe`, gcc `-m32 -O0
-fstack-usage`).** The emitted `z98tls` safe tree has 33 `.su` files. Largest
frames (bytes): `std_tls handleCertificateVerify` 190,800;
`std_tls handleRecord` 66,896; `main handshake` 66,640;
`std_mldsa verifyWithContext` 52,512; `std_tls verifyServerKeyExch` 50,416;
`std_tls tlsWrite` 33,872; `std_tls queueRecord` 33,600;
`main replayHandshake` 33,472; `std_tls protectRecord13` 33,424;
`sha512Block` 23,344; `buildClientHello13` 21,120; `mlkemDecapsInternal`
11,680; ML-KEM `pkeEncrypt` 19,120 / keygen 17,280; `pkeDecrypt` 13,952.
The measured replay path fits a 1 MB stack: both committed fixtures run with
`ulimit -s 1024` at `rc=0` and exact `version`/`group`/`cert_sig`/`fallback`
output (`server_classical.bin` -> classical/fallback=true;
`server_pq.bin` -> x25519mlkem768/fallback=false). Stack safety is therefore
established for Task 16's prerequisite; no kit was built and `tls_demo` was not
modified.

**Gates (current renamed source, seed-built `/tmp/p5m4b_work/zig1_5_clean`).**
- Focused PQ/TLS/X.509 fixtures: **21 PASS / 0 FAIL** (fast) and **21/21
  PASS** (`-fsafe`).
- Full gate: `verify_stdlib.sh` = **427 PASS / 0 FAIL over 427 dirs**,
  crosscheck **10/10**, `BINDING GATE OK (103 std files; 85 by-path)`,
  **`STDLIB GATE OK`**.
- Safe gates: `run_crypto_safe.sh` **41/41 PASS**, `run_ecc_safe.sh` **41/41
  PASS** over the crypto/KEM/signature/TLS/X.509 set (the WireGuard fixture
  below was excluded from this Task 15 list).
- Emit gate: `check_emit_support.sh` **9/9** support files byte-identical.

**WireGuard safe-mode trap (fixed in P5-M4C Task 0A).** `stdlib_wg_transport_xmod`
previously trapped (`SIGTRAP`, runner rc 133) under the compiler default
`-fsafe` while passing under `-ffast`; the trap also reproduced on the
pre-rename baseline, so it was recorded as a pre-existing `std_wireguard`
safe-mode defect, unrelated to the PQ constant-collision fix. Task 0A fixed the
two safe-mode left shifts in `sf/src/std_wireguard.zig`: the `replayAccept`
replay-window rotate masks the high bit before each per-word `<< 1`, and
`rotl32` masks the low `32 - s` bits before `keep << s`. The trap is fixed, the
fixture now passes under `-fsafe` (`rc=0`, 0 traps), and it is included in the
M4C crypto safe gate. Fast-mode output and `stdlib_wireguard_cross_xmod` are
unchanged.

**Seed v170.** Rotated with `scripts/seed/archive_seed.sh` from current
`sf/src`; only the std payload changed, so the compiler fixed point is unchanged.

| field | value |
|---|---|
| seed | `release/seed/zig1-seed.tgz` (v170) |
| packaging base HEAD | `6a8955df` |
| archive md5 | `c672101b6e25c9a4c238ae4afa483221` |
| Win9x zip | `release/seed/zig1_seed_w9.zip` (md5 `f2d14aa751b16ae28ddeb08841d9e7bf`) |
| archive binary md5 | `1a42993a219f5f402bd906503ba814d5` (= fixed point) |
| fixed point | `1a42993a219f5f402bd906503ba814d5` (unchanged) |
| `lib/manifest.md5` | `146ba757cd85b2aacca2190196f40aa9` (103 std files) |
| std counts | 103 files / 102 `std_*.zig` / by-path 85 (73+11+1) |

A fresh build from the committed v169 archive closed two-hop at
`hop1 == hop2 == 1a42993a219f5f402bd906503ba814d5`; the archived `lib/` is
byte-identical to all 103 `sf/src/std*.zig` files and the manifest verifies.
The M4C plan start seed is updated to v170. Hardware performance and real
Win98 acceptance remain **PENDING**.

### 9.20 P5-M4C Task 9 — full stdlib gate, publish-apps freeze, and seed v171 (2026-12-10)

The P5-M4C publish-apps stdlib freeze closes at seed **v171**, rotated with
`scripts/seed/archive_seed.sh` from packaging base HEAD `e8b6cf95`. Only the
stdlib payload changed; the compiler source is unchanged, so the self-emission
fixed point stays `1a42993a219f5f402bd906503ba814d5` and the `gen/` set is
unchanged (48 `.c` + 49 `.h`, 13,146,829 bytes). The binding contract in
`scripts/stdlib/check_win32_bindings.sh` was updated **before** the gate to
106 files / 105 `std_*.zig` / 17 re-exports / by-path 88 = 76 public/core + 11
PAL + 1 data.

| field | value |
|---|---|
| seed | `release/seed/zig1-seed.tgz` (v171) |
| packaging base HEAD | `e8b6cf95` |
| archive md5 | `ad65cb5c3c0c2d1940d7783a2962346e` |
| Win9x zip | `release/seed/zig1_seed_w9.zip` (md5 `f7859fb1bbf568ccb3a2871c2f462c0e`) |
| archive binary md5 | `1a42993a219f5f402bd906503ba814d5` (= fixed point) |
| fixed point | `1a42993a219f5f402bd906503ba814d5` (unchanged) |
| `lib/manifest.md5` | `bf627e73307f05562403fa1bb09b7fb7` (106 std files) |
| std counts | 106 files / 105 `std_*.zig` / by-path 88 (76+11+1) |

The archive's gcc-only rebuild of its self-emission C reproduces
`1a42993a219f5f402bd906503ba814d5`, and the extracted `lib/` is byte-identical
to all 106 `sf/src/std*.zig` files (`cmp`-equal) with `lib/manifest.md5`
verifying. The archive/zip/manifest md5s above are recorded in
`release/seed/CHANGELOG.md`.

**Three new modules.** `std_jsonw` (streaming JSON writer with
`boolValue`/`nullValue` and invalid-UTF-8 rejection), `std_upload`
(resumable/chunked upload substrate; 64-bit lengths/offsets kept as `lo`/`hi`
pairs, `TooLarge` at/above 4 GiB for single-PUT uploads, CRC/rollback resume
state, redacted headers/URLs), and `std_shell_clip` (target-neutral clipboard
filter: printable ASCII + CR/LF/TAB, `MAX_CLIP = 32768`, dropped-control
count).

**Task-1..8 capabilities frozen here.** `std_http` streaming PUT with
`Expect: 100-continue`; `std_pngenc.encodeCompressed` fixed-Huffman DEFLATE
(32 KiB greedy LZ77, caller `workspace`; the stored-block `encode` remains);
`std_qr` v4-v6 with exact capacities 78/106/134 (`MAX_URL`; 134 accept / 135
`TooLong`) and every consumer buffer updated (qrtool, z98res, z98drop,
`std_resident`); `std_shell.clipboardGetText` (bounded `OpenClipboard` retry,
32 KiB cap) beside the existing setter. The 64-bit file-offset behavior is
audited and pinned by the Windows fixture only (no new Linux fixture), and the
IA/Bluesky/YouTube credential-hygiene and `--forget` expectations are defined
for the app tasks.

Gates (all on `/tmp/p5m4c_work/zig1_5_clean`, lib refreshed from `sf/src`):

- **Full stdlib gate (one run):** `verify_stdlib.sh` = **434 PASS / 0 FAIL over
  434 dirs** (427 M4B + the seven M4C Linux fixtures
  `stdlib_http_put_xmod`, `stdlib_jsonw_xmod`, `stdlib_iso8601_xmod`,
  `stdlib_pngenc_fixed_xmod`, `stdlib_qr_large_xmod`, `stdlib_upload_xmod`,
  `stdlib_clipboard_filter_xmod`), crosscheck **10/10**, then
  `BINDING GATE OK (106 std files; 88 by-path = 76 public/core + 11 PAL + 1
  data)`, ending in **`STDLIB GATE OK`**. Windows-only fixtures are not in
  `expected_dirs.txt`.
- **Default `-fsafe`:** `run_crypto_safe.sh` **49/49 PASS** and
  `run_ecc_safe.sh` **49/49 PASS** over the 41-dir M4B
  crypto/KEM/signature/TLS/X.509 set, now including
  `stdlib_wg_transport_xmod` (Task 0A), plus the seven M4C fixtures; all
  `rc=0`, **0 traps/panics**.
- **Crosscheck:** **10 PASS / 0 FAIL over 10 modules**.
- **Emit gate:** `check_emit_support.sh` **9/9** support files byte-identical
  (6 core + 3 conditional preludes).

Hardware performance and real Win98 acceptance remain **PENDING**; no hardware
claim is made here.

### 9.21 P5-M4C Task 9C — robust streaming redirects, replayable uploads, and seed v172 (2026-12-10)

The P5-M4C stdlib reopens after v171 for the operator-approved robust redirect
and replay task, then closes again at seed **v172**. Only the stdlib payload
changed; the compiler source is unchanged, so the self-emission fixed point
stays `1a42993a219f5f402bd906503ba814d5` and the `gen/` set is unchanged (48
`.c` + 49 `.h`, 13,146,829 bytes). The pinned fixture count stays **434** (the
new redirect/replay cases extend the existing `stdlib_http_put_xmod` and
`stdlib_upload_xmod`; no fixture directory was added).

| field | value |
|---|---|
| seed | `release/seed/zig1-seed.tgz` (v172) |
| packaging base HEAD | `e7c14037` |
| archive md5 | `9630f4a6d033a2ac78d49589232fe896` |
| Win9x zip | `release/seed/zig1_seed_w9.zip` (md5 `79b2bee7783f4ec2fbee931e67f195f2`) |
| archive binary md5 | `1a42993a219f5f402bd906503ba814d5` (= fixed point) |
| fixed point | `1a42993a219f5f402bd906503ba814d5` (unchanged) |
| `lib/manifest.md5` | `1dbf3bbde50acf709a841adf14d4bd7c` (106 std files) |
| std counts | 106 files / 105 `std_*.zig` / by-path 88 (76+11+1) |

The archive's gcc-only rebuild of its self-emission C reproduces
`1a42993a219f5f402bd906503ba814d5`, and the extracted `lib/` is byte-identical
to all 106 `sf/src/std*.zig` files (`cmp`-equal) with `lib/manifest.md5`
verifying. The archive/zip/manifest md5s above are recorded in
`release/seed/CHANGELOG.md`.

**`std_http` redirect/replay surface.** `RedirectPolicy`
(`max_hops`, `https_only`, `allow_host_suffix`, `forward_sensitive_headers`),
`TransportFactory`, `ReplaySource`, and
`httpRequestBodyRedirectOver` add body-request redirects: only 307/308 with
`Location` are followed; 301/302/303, a missing `Location`, an HTTPS
downgrade, a disallowed host, or exceeding `max_hops` is `BadResponse`.
Relative `Location` resolves against the current URL and preserves the scheme.
A 308 with `Range` and no `Location` is returned to the caller as a resume ack;
a 308 with both `Location` and `Range` is `BadResponse`. `reset_fn` is called
before every replay (reset failure is `BadResponse`), `Authorization` and
`Proxy-Authorization` are forwarded only when `forward_sensitive_headers` is
true, and every factory-opened transport is closed on all paths. An empty
`allow_host_suffix` requires the exact current host; a non-empty suffix matches
that host or a `*.` suffix at a dot boundary, case-insensitively.

**`std_upload` single-PUT IA surface.** `UploadSource.reset_fn`,
`UploadRedirect`, and `uploadPutRedirect` wrap the source in a `ReplaySource`
and delegate to `httpRequestBodyRedirectOver`; `state offset != 0` is
`ResumeMismatch`, `total_hi != 0` is `TooLarge` before any read/request, and
the existing `uploadStream` chunked 308+Range resume is unchanged. The IA
policy is `max_hops=5`, `https_only=true`, `allow_host_suffix="archive.org"`,
`forward_sensitive_headers=true`; any other host fails closed.

Gates (all on `/tmp/p5m4c_work/zig1_5_clean`, lib refreshed from `sf/src`):

- **Full stdlib gate (one completed run):** `verify_stdlib.sh` = **434 PASS / 0
  FAIL over 434 dirs**, crosscheck **10/10**, then `BINDING GATE OK (106 std
  files; 88 by-path = 76 public/core + 11 PAL + 1 data)`, ending in
  **`STDLIB GATE OK`**.
- **Default `-fsafe`:** `run_crypto_safe.sh` **49/49 PASS** and
  `run_ecc_safe.sh` **49/49 PASS**; all `rc=0`, **0 traps/panics**.
- **Emit gate:** `check_emit_support.sh` **9/9** support files byte-identical
  (6 core + 3 conditional preludes).
- **Focused redirect/replay fixtures:** both extended fixtures PASS with the
  redirect cases and the existing HTTP/TLS fixtures (27/27) PASS.

Hardware performance and real Win98 acceptance remain **PENDING**; no hardware
claim is made here.

### 9.22 P5-M4C Task 9C fix round 1 — redirect hardening and seed v173 (2026-12-10)

Independent review approved Task 9C and flagged four hardening gaps; the fix
round closes only those gaps in `sf/src/std_http.zig` plus covering cases in
the existing redirect fixture. No new fixture directory was added (pinned
count stays **434**).

- **Initial host policy:** when `allow_host_suffix` is non-empty, the initial
  URL host is validated against it before any transport opens. This closes the
  case where `forward_sensitive_headers=true` could send `Authorization` /
  `Proxy-Authorization` to an initial host outside the IA suffix.
- **Absolute `Location` injection:** `hasHeaderInjection` now runs before the
  absolute-URL early return, so CR/NUL in an absolute `Location` is
  `BadResponse` (previously only the relative path checked).
- **Sensitive header names:** `Authorization` / `Proxy-Authorization` matching
  now trims surrounding spaces/tabs, so a caller-supplied
  `Authorization\t` is stripped on a non-forwarding redirect.
- **Relative dot-segments:** relative `Location` paths are normalized
  (`..`/`.` removed) before the next request line is built.

Covering fixture cases added to `stdlib_http_put_xmod`: initial host outside
`archive.org` rejected before open; absolute `Location` with NUL rejected
without reset; whitespace-suffixed sensitive headers stripped on cross-host
redirect with forwarding disabled; `../next?x=1` normalized to `/a/next?x=1`.
The focused `http_put` and `upload` fixtures PASS, the HTTP/TLS set PASSes
27/27, and the full gate re-run is **434 PASS / 0 FAIL**, crosscheck **10/10**,
binding gate OK, **`STDLIB GATE OK`**.

Because the stdlib payload changed, the seed was rotated to **v173** from
packaging base HEAD `17904708` (the previous Task 9C commit). The compiler
fixed point stays `1a42993a219f5f402bd906503ba814d5`.

| field | value |
|---|---|
| seed | `release/seed/zig1-seed.tgz` (v173) |
| packaging base HEAD | `17904708` |
| archive md5 | `1d6a4707d40b4a357caf213074a64084` |
| Win9x zip | `release/seed/zig1_seed_w9.zip` (md5 `98a7b998284b7109f1ec0cbf18bd8062`) |
| archive binary md5 | `1a42993a219f5f402bd906503ba814d5` (= fixed point) |
| fixed point | `1a42993a219f5f402bd906503ba814d5` (unchanged) |
| `lib/manifest.md5` | `6e89df97e868322bed111f22cf0dc98b` (106 std files) |
| std counts | 106 files / 105 `std_*.zig` / by-path 88 (76+11+1) |

The extracted archive's 106 `lib/*.zig` files are `cmp`-identical to the
current `sf/src/std*.zig` set and `md5sum -c manifest.md5` passes. The gcc-only
rebuild of the archive C reproduces the fixed point.

Hardware performance and real Win98 acceptance remain **PENDING**; no hardware
claim is made here.

### 9.23 P5-M4C Task 15 — regression-edge hardening and seed v174 (2026-12-10)

Operator-approved hardening pass after the publish apps landed. Only the
existing `stdlib_http_put_xmod` and `stdlib_upload_xmod` were extended; no
fixture directory or `expected_dirs.txt` entry was added (pinned count stays
**434**).

- **`std_http.HttpError.RedirectDenied`.** `httpRequestBodyRedirectOver`
  returns it (instead of `BadResponse`) for a disallowed host, an HTTPS
  downgrade, the hop/loop limit, a missing or ambiguous `Location`, and a
  replay `reset_fn` failure. 307/308 payload/replay semantics and the
  sensitive-header/auth policy are unchanged; `301/302/303` remain
  `BadResponse`.
- **`Location` normalization.** Absolute, protocol-relative, relative,
  query-only, trailing-slash, duplicate-slash, and dot-segment forms all
  resolve through one normalizer, so the scheme/host policy sees the same
  canonical shape for every form.
- **`std_upload` fail-fast.** `uploadPutRedirect` maps `RedirectDenied` to
  `NonRetryable`; the chunked `doRequest` path maps `BadUrl`, `BadHeader`,
  `TooLarge`, and `RedirectDenied` to `NonRetryable`, so policy/encoding
  failures never enter the 1/2/4/8/16/32/60 s retry ladder.
- **Fixed chunk header copy.** The chunked path uses a fixed `[16]Header`
  local copy and rejects `headers.len + 1 > 16` as `NonRetryable` before any
  I/O; the previous unaligned byte-arena `@ptrCast([*]Header, …)` is gone.
  Chunked 308 `Range` resume and the 24 MB image/upload budgets are unchanged.

App/test edges closed: qrtool `--show` prints
`QR too large for preview; use --bmp` and exits before drawing when
`cdim * 2 > 80` or `cdim > 40` (v4-v6 rejected); Task 1 adds CR/LF/NUL header
rejection and short/over body-length rejection; Task 12 adds identity-mismatch
discard, 404 session-lost restart, and >2 KB `Location` rejection; the new
`examples/z98/common/tests/tier_common.sh` runs `tls_http_test` and
`cred_test`; and the z98wall fetch test consumes the shared
`examples/z98/common/mock_http.zig` with no inline duplicate.

Gate evidence: full gate **434 PASS / 0 FAIL**, default `-fsafe` crypto
**49/49** and ecc **49/49**, crosscheck **10/10**, emit **9/9**. The focused
`http_put`/`upload` fixtures, HTTP/TLS set, qrtool, z98up, z98wall-fetch, and
`tier_common` all PASS.

Because the stdlib payload changed, the seed was rotated to **v174** from
packaging base HEAD `fcc4d429`. The compiler fixed point stays
`1a42993a219f5f402bd906503ba814d5` and the 106 `lib/*.zig` files are
`cmp`-identical to `sf/src`.

| field | value |
|---|---|
| seed | `release/seed/zig1-seed.tgz` (v174) |
| packaging base HEAD | `fcc4d429` |
| archive md5 | `243274194248e40bdca26e8166868a34` |
| Win9x zip | `release/seed/zig1_seed_w9.zip` (md5 `a24aa9c963fab752a88e7083e7be604d`) |
| archive binary md5 | `1a42993a219f5f402bd906503ba814d5` (= fixed point) |
| fixed point | `1a42993a219f5f402bd906503ba814d5` (unchanged) |
| `lib/manifest.md5` | `3dcfa3cf9cb513fd2f7b7d773dd227c2` (106 std files) |
| std counts | 106 files / 105 `std_*.zig` / by-path 88 (76+11+1) |

Hardware performance and real Win98/live publish acceptance remain
**PENDING**; no hardware or live-network claim is made here.

### 9.24 P5-M4D Task 14 — Part A stdlib gate and seed v175 (2026-12-11)

Task 14 closes P5-M4D Part A with the preferred path only: the binding
contract was updated to the final counts **before** the gate, then the
full gate and the safe gates ran, then the stdlib was frozen at seed
**v175**. Task 8A was not invoked, so there is no v176/v177 contingency.

- **Six new by-path modules, no new re-exports.** `std_ui` (native UI
  layout/diff/widgets), `std_gemini` (Gemini response codec), `std_irc`
  (IRC line/message codec), `std_ipp` (IPP request/response codec), `std_ps`
  (PostScript page/text encoder), and `std_pwg` (PWG raster encoder) join the
  set. `sf/src/std.zig` still re-exports 17 modules.
- **Final counts:** 112 std files / 111 `std_*.zig` / 17 re-exports /
  by-path 94 = 82 public/core + 11 PAL + 1 data. The stdlib fixture pin is
  **443** dirs.
- **No post-freeze stdlib edits.** The compiler source is unchanged; the
  fixed point and the six documented module surfaces are frozen here.

Gate evidence (seed-built work compiler):

- Binding gate: `BINDING GATE OK (112 std files; 94 by-path = 82
  public/core + 11 PAL + 1 data)`.
- Full stdlib gate: `run_fixtures.sh` = **443 PASS / 0 FAIL over 443 dirs**.
- Crosscheck: **10/10** modules.
- Emit gate: **9/9** support files byte-identical.
- Default `-fsafe` gates: `run_crypto_safe.sh` **1/1**, `run_ecc_safe.sh`
  **2/2**, and the nine new Part A fixtures **9/9 PASS**.

Seed freeze:

- Built from the current `sf/src` tree at packaging base HEAD `1d1a2af0`;
  the archived `lib/` is `cmp`-identical to all 112 `sf/src/std*.zig` files.
- `gen/` is 48 `.c` + 49 `.h` (13,146,829 bytes); the Win9x companion `win/`
  carries 52 `.c` + 51 `.h`.
- A rebuild from the committed archive is two-hop
  **hop1 == hop2 == `1a42993a219f5f402bd906503ba814d5`** (fixed point
  unchanged).

| field | value |
|---|---|
| seed | `release/seed/zig1-seed.tgz` (v175) |
| packaging base HEAD | `1d1a2af0` |
| archive md5 | `811a04fa6a5b4aff5cf739fc5638a5b0` |
| Win9x zip | `release/seed/zig1_seed_w9.zip` (md5 `1ff7a5f19d781655f9d0bc213287f3fc`) |
| archive binary md5 | `1a42993a219f5f402bd906503ba814d5` (= fixed point) |
| fixed point | `1a42993a219f5f402bd906503ba814d5` (unchanged) |
| `lib/manifest.md5` | `bc337b79b182667838c771ad929e7c1c` (112 std files) |
| std counts | 112 files / 111 `std_*.zig` / by-path 94 (82+11+1) |
| stdlib fixture pin | 443 dirs |

Hardware performance and real Win98/OWC/MSVC/live-service acceptance remain
operator-only **PENDING**; no hardware or live-service claim is made here.

### 9.25 P5-M4D Task 14B — Part A re-freeze after D38, seed v176 (2026-12-11)

Task 14A reopened Part A to apply the D38 fixed-point workaround and the
accepted `std_ui`/TOFU/IPP/HTTP fixes; Task 14B re-runs the full gate and
re-freezes the stdlib at seed **v176**. No Task 15A/16 work was performed.

- **D38 unique-prefix workaround.** The colliding module-top-level
  `MAX_CELLS` constants are renamed to `UI_MAX_CELLS` (4000),
  `GFX_MAX_CELLS` (20000), and `QR_MAX_CELLS` (1681); every use and fixture
  was updated. Import order is not the workaround; the hostile-order fixture
  `stdlib_ui_qr_order_xmod` pins the unique prefixes.
- **Counts unchanged:** 112 std files / 111 `std_*.zig` / 17 re-exports /
  by-path 94 = 82 public/core + 11 PAL + 1 data. The stdlib fixture pin is
  now **444** dirs (was 443; `stdlib_ui_qr_order_xmod` added).
- **No post-freeze stdlib edits.** The compiler source is unchanged; the
  fixed point and the six documented Part A module surfaces are frozen here.

Gate evidence (seed-built work compiler):

- Binding gate: `BINDING GATE OK (112 std files; 94 by-path = 82
  public/core + 11 PAL + 1 data)`.
- Full stdlib gate: `run_fixtures.sh` = **444 PASS / 0 FAIL over 444 dirs**.
- Crosscheck: **10/10** modules.
- Emit gate: **9/9** support files byte-identical.
- Default `-fsafe` gates: `run_crypto_safe.sh` **1/1** and `run_ecc_safe.sh`
  **2/2**.

Seed freeze:

- Built from the current `sf/src` tree at packaging base HEAD `02f58a3c`;
  the archived `lib/` is `cmp`-identical to all 112 `sf/src/std*.zig` files.
- `gen/` is 48 `.c` + 49 `.h` (13,146,829 bytes); the Win9x companion `win/`
  carries 52 `.c` + 51 `.h`.
- A rebuild from the committed archive is two-hop
  **hop1 == hop2 == `1a42993a219f5f402bd906503ba814d5`** (fixed point
  unchanged).

| field | value |
|---|---|
| seed | `release/seed/zig1-seed.tgz` (v176) |
| packaging base HEAD | `02f58a3c` |
| archive md5 | `590c9daade648707b07cc71e3da34d08` |
| Win9x zip | `release/seed/zig1_seed_w9.zip` (md5 `6fc54cbb05a808fdbbb8298a5b91d998`) |
| archive binary md5 | `1a42993a219f5f402bd906503ba814d5` (= fixed point) |
| fixed point | `1a42993a219f5f402bd906503ba814d5` (unchanged) |
| `lib/manifest.md5` | `9d47406c51ba35b894811997eb72af37` (112 std files) |
| std counts | 112 files / 111 `std_*.zig` / by-path 94 (82+11+1) |
| stdlib fixture pin | 444 dirs |

Hardware performance and real Win98/OWC/MSVC/live-service acceptance remain
operator-only **PENDING**; no hardware or live-service claim is made here.

### 9.26 P5-M4D Task 20 — native clients kit, imports, matrix, corpus, credential gate (2026-12-11)

Task 20 closes the P5-M4D kit and verification surface. No stdlib or seed
archive was changed; the seed stays **v176** (archive md5
`590c9daade648707b07cc71e3da34d08`, binary/fixed point
`1a42993a219f5f402bd906503ba814d5`, 112 std files, **444** stdlib fixture
dirs).

- **Kit.** `scripts/win32_cross/prepare_p5_all_kit.sh` at Task 20 pinned the v176 seed
  and emitted `z98gem`, `z98irc`, `z98print`, and `z98shot` (conditional on its
  source) beside the existing apps. A scratch generation produced **16 apps /
  96 manifest variants** with no `.o/.obj/.exe/.log/.zip` output; every app
  keeps emitted C/H, runtime support, compiler scripts, and a manifest wrapper.
  Native clients link KERNEL32/USER32/GDI32/WSOCK32; `z98shot` links
  KERNEL32/USER32/GDI32/SHELL32/ADVAPI32 and no WSOCK32.
- **Import gates.** The no-CRT PEs pass the exact 9x whitelist:
  `z98gem.exe`, `z98irc.exe`, and `z98print.exe` import
  `DLL KERNEL32/USER32/GDI32/WSOCK32`; `z98shot.exe` imports
  `DLL KERNEL32/USER32/GDI32/SHELL32/ADVAPI32`. No new symbol or DLL was
  added to `check_win9x_imports.sh`.
- **Recorded Wine/Xvfb evidence.** Seed-v176 tiers PASS:
  `tier_common` 4/0, `tier_ui_gfx` 7/0, `tier_gem` 21/0, `tier_irc` 15/0,
  `tier_print` 41/0, and `tier_shot` 11/0 with 2 hardware-pixel PENDING items.
  These are Linux-hosted replay results, not a Win98 claim.
- **Matrix.** The native example matrix remains **30/30** with the documented
  `-ffast -o OUT` + `sh OUT/build_target.sh linux prog` recipe. The four new
  apps are Windows-only non-matrix entries because they transitively include
  Windows headers through `std_gfx_pal`.
- **Corpus.** The v176 classifier reports **1415 dirs = 1205 OK / 62 GREEN /
  148 FAIL / 0 ICE / 0 CRASH**. The new `z98gem`, `z98irc`, `z98print`, and
  `z98shot` dirs are expected Windows-only native FAILs; both credential
  fixtures classify OK.
- **Credential gate.** `scripts/check_credential_hygiene.sh` accepts
  `TARGET=<dir>`, still rejects committed secret patterns and Bilibili/upos
  code, and now also rejects a missing
  `cred.installCrashRedaction` in `examples/z98/z98irc` and
  credential-to-log calls to `std.io.print`/`printInt`/`write` whose
  identifier arguments are `password`, `passwd`, `secret`, `token`,
  `api_key`, `refresh_token`, or carry `_password`/`_token` suffixes. String
  literals/help text are exempt, as is the IRC flood-token counter.
  `cred_hygiene_good_xmod` passes (`CREDENTIAL HYGIENE OK`); the explicit
  `cred_hygiene_bad_xmod` run fails with `FAIL: credential-to-log calls` and
  exit 1.
- **State/security facts.** Gemini TOFU pins (`known_hosts.ini`) and z98print
  IPPS pins are plaintext local state keyed by `(host, port)`; TOFU replaces
  chain trust only, CertificateVerify/key possession is still verified, and a
  mismatch is a hard block. IRC SASL credentials are plaintext at rest through
  the shared credential slot with redacted crash text. Text prints as Level 2
  PostScript; images negotiate PNG/JPEG/PWG. `z98shot` streams BMP rows through
  the shared PixelSource and `z98print` never captures.

Live Gemini capsules, live IRC servers, live CUPS devices, OWC/MSVC compile,
and real Win98 hardware remain operator-only **PENDING**; no live-service or
hardware PASS is claimed.

### 9.27 P5 post-M4D OWC/UI repair — Part A gate and seed v177 (2026-12-12)

Task 10 closes Part A of the post-M4D OWC/UI repair plan: it rebuilds the
compiler from the current `sf/src`, runs the full stdlib/crosscheck/emit/
binding/safe and generated-C OWC gates, and freezes seed **v177**. No Task 11
app work was performed.

- **Compiler fixed point moved** `1a42993a219f5f402bd906503ba814d5` →
  `0e78817e97d520355ea13406a38c5637`. The move comes from Task 2F/2BF
  universal emitted-C89 literal chunking (`c89_emit.zig`): every source-derived
  string literal token, including `emitNameBlob` and the aggregate-printer name
  sites, is written as adjacent C89 literal tokens of at most 4096 emitted
  bytes. Task 3 (`std_pq_test` startup hardening), Task 1F (`<shellapi.h>`
  order), Task 4 (generated-C OWC gate), and the Tasks 5-9 shared UI substrate
  change stdlib/app sources, not the compiler.
- **Counts unchanged:** 112 std files / 111 `std_*.zig` / 17 re-exports /
  by-path 94 = 82 public/core + 11 PAL + 1 data. The stdlib fixture pin is now
  **446** dirs (Task 2F adds `stdlib_owc_literal_xmod`; Task 2BF adds
  `stdlib_owc_nameblob_xmod`).
- **No `std.zig` re-export change.** The six P5-M4D Part A by-path modules
  `std_ui`, `std_gemini`, `std_irc`, `std_ipp`, `std_ps`, `std_pwg` and the D38
  unique top-level constant prefixes `UI_MAX_CELLS`, `GFX_MAX_CELLS`,
  `QR_MAX_CELLS` are retained.

Gate evidence (seed-built work compiler, independently reproduced
`hop1 == hop2 == 0e78817e97d520355ea13406a38c5637`):

- Binding gate: `BINDING GATE OK (112 std files; 94 by-path = 82 public/core +
  11 PAL + 1 data)`.
- Full stdlib gate: `run_fixtures.sh` = **446 PASS / 0 FAIL over 446 dirs**;
  crosscheck **10/10** modules; `STDLIB GATE OK`.
- Emit gate: `check_emit_support.sh` = **9/9** support files byte-identical.
- Default `-fsafe` gates: `run_crypto_safe.sh` **1/1**, `run_ecc_safe.sh`
  **2/2**, `run_gpa_safe.sh` **9/9**, `run_phase33_safe.sh` **1/1**.
- Generated-C OWC gate: `check_owc_generated_c.sh` = **17 apps**, 1452 files
  at the 65535 OWC truncation limit, 10 shell headers with `<shellapi.h>`
  before the hand `Shell_NotifyIconA` declaration; the same 1452 files also
  pass the stricter 4096 emitter bound. All 17 app dumps compile with the
  local MinGW C89 flags (708 translation units, 17/17 apps); OWC `wcc386`
  itself remains operator-only.

Seed freeze:

- Built from the current `sf/src` tree at packaging base HEAD `da2fdf65`; the
  archived `lib/` is `cmp`-identical to all 112 `sf/src/std*.zig` files
  (`lib_checked=112 lib_diff=0`).
- `gen/` is 48 `.c` + 49 `.h` (13,157,639 bytes); the Win9x companion `win/`
  carries 52 `.c` + 51 `.h`.
- A rebuild from the committed archive is two-hop
  **hop1 == hop2 == `0e78817e97d520355ea13406a38c5637`**; a gcc-only rebuild
  of the archived C also reproduces that fixed point.

| field | value |
|---|---|
| seed | `release/seed/zig1-seed.tgz` (v177) |
| packaging base HEAD | `da2fdf65` |
| archive md5 | `e27b9e09b25b351d4692dbf3040edfa5` |
| Win9x zip | `release/seed/zig1_seed_w9.zip` (md5 `5f058ef8ddaa27d90faa95e027e20a30`) |
| archive binary md5 | `0e78817e97d520355ea13406a38c5637` (= fixed point) |
| fixed point | `0e78817e97d520355ea13406a38c5637` (moved from `1a42993a…`) |
| `lib/manifest.md5` | `fde259c930ee46e8431bd7f9558afa9e` (112 std files) |
| std counts | 112 files / 111 `std_*.zig` / by-path 94 (82+11+1) |
| stdlib fixture pin | 446 dirs |

Hardware performance and real Win98/OWC/MSVC/live-service acceptance remain
operator-only **PENDING**; no hardware or live-service claim is made here.
