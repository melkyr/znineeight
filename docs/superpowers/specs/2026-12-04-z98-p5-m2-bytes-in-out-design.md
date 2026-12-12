# Z98 P5-M2 Bytes In / Bytes Out Design

**Status:** proposed for independent re-review, 2026-12-04.
**Authority:** this document is self-contained for M2. No external roadmap or
milestone text file is required to execute it.
**Plan:** `docs/superpowers/plans/2026-12-04-z98-p5-m2-bytes-in-out-plan.md`.
**Predecessor:** M1 trusted base (`2026-12-04-z98-p5-m1-trusted-base-design.md`),
seed v158, fixed point `9b0f17fb245692bd4a93bc8008d4ef7c`.

## 1. Intent

M2 turns the M1 trusted clock/QR/BMP base into bidirectional transfer on a
Win98SE/ME machine:

> A phone scans the tray QR, uploads a photo into `C:\INBOX`, and a screenshot
> taken on the Win98 box appears in the same browser session.

M2 is also the first resident tray process. It must keep one message loop, one
window owner, and no threads. The resident never opens a `std_gfx` window; it
uses the shell/tray/GDI layer directly.

## 2. Goals

- Deliver `z98res` (resident hub), `z98drop` (foreground/debug transfer), and
  `z98shot` (screenshot) as no-CRT Win9x PE32 tools.
- Add the stdlib mechanisms they share: HTTP/1.1 server primitives, streaming
  multipart, 8.3 path safety, shell helper, resident message/tray framework,
  WSAAsyncSelect, TCP listen/accept, and GDI screen capture.
- Keep stdlib mechanisms separate from app policy: routes, tokens, tray text,
  inbox/outbox layout, retention, and hotkeys remain app-owned.
- Keep deterministic native tests for pure modules; use cross-build/import
  evidence for Windows-only modules. Win98 hardware remains authoritative.
- Rotate the compiler seed exactly once after the M2 stdlib freeze.

## 3. Non-goals

- No inflate, PNG, JPEG, wallpaper, TLS-PQ, uploader, or playlist work.
- No NT service, VxD, threads, coroutine resident scheduler, or hidden heap.
- No `std_gfx` window in the resident.
- No `std_ddraw`/`std_gfx` unification.
- No TLS in M2; LAN HTTP/1.1 only.
- No >2 GiB upload path; M2 documents the 32 MiB default and 64 MiB hard cap.
- No Python source, external source, or downloaded reference data is committed.

## 4. Exit criteria

| Gate | Requirement |
|---|---|
| Resident | `z98res.exe` starts hidden, owns one tray icon and message loop |
| Single instance | Second launch signals the first and exits |
| Startup | Optional `HKCU\...\Run` registration works; uninstall removes it |
| Shutdown | `WM_QUERYENDSESSION` flushes state; tray removed on exit |
| Upload | Browser POSTs multipart to `/upload?t=TOKEN`; file lands in inbox with a safe 8.3 name |
| Download | Browser lists and fetches a screenshot BMP from outbox |
| Screenshot | `z98shot.exe` writes a correct 24-bit BMP of the primary screen |
| Safety | Traversal, reserved names, oversize headers, bad tokens, and bad lengths are rejected |
| Throughput | ≥150 KB/s upload on P2/300 with 10 Mbps NIC; ≥250 KB/s download |
| Imports | `check_win9x_imports.sh ... 9x` passes for every shipped PE32 |
| Hardware | Tray, QR scan, upload, download, screenshot, shutdown, and CPU checks are operator-PENDING until Win98 signoff |

## 5. Constraint envelope

| Constraint | Value |
|---|---|
| Threads | none; `WSAAsyncSelect` + `WM_TIMER` only |
| Process model | tray process, not SCM/VxD |
| GUI | tray + `MessageBoxA` + shell-open; no `std_gfx` window |
| Memory | arena/fixed buffers; 16 KiB body and 8 KiB header per connection |
| File offsets | 32-bit M2 policy; hard upload cap 64 MiB |
| Filenames | 8.3-safe, FAT32, `MAX_PATH` 260 |
| HTTP | LAN HTTP/1.1, `Connection: close`, no TLS |
| CRT | no `MSVCRT.DLL` in shipped PE32 |
| Hardware | Win98SE/ME authoritative; Wine/Xvfb evidence only |

## 6. Architecture and ownership

```text
stdlib
  ├─ std_shell          exe/writable dir, Run key, clipboard, shell-open
  ├─ std_resident       task table, hidden window owner, tray/timers/menu/mutex
  ├─ std_wsa_async      WSAAsyncSelect binding to the resident window
  ├─ std_net ext        TCP listen/accept + local IP helper
  ├─ std_http1          request tokenizer + nonblocking response writer
  ├─ std_multipart      streaming CRLF--boundary scanner
  ├─ std_path83         sanitize, reserved names, collision-safe 8.3
  └─ std_gdi_capture    top-down 24-bit screen DIB
apps
  ├─ z98res.exe         resident: clock + drop + shot tasks, tray menu
  ├─ z98drop.exe        same drop engine, foreground/debug
  └─ z98shot.exe        foreground capture
```

**Boundary rule:** stdlib owns parsing, framing, boundary search, path
sanitization, DIB capture, window/tray plumbing, and TCP binding. Apps own
routes, token policy, inbox/outbox layout, tray text, retention, and hotkeys.

## 7. Stdlib file and count contract

M2 adds nine std files:

- Public: `std_shell.zig`, `std_resident.zig`, `std_wsa_async.zig`,
  `std_http1.zig`, `std_multipart.zig`, `std_path83.zig`,
  `std_gdi_capture.zig`.
- Internal PAL: `std_shell_pal.zig`, `std_resident_pal.zig`.
- `std_net.zig` is modified, not added.

Count rule: `std.zig` re-exports 17 core modules. “By-path” counts only the
remaining 48 higher-layer public/core modules, 9 `*_pal` companions, and 1
internal `std_rootca_data`. Current v158: 17 core + 48 by-path public/core +
9 PAL + 1 data = 75 `std_*.zig`; plus `std.zig` = 76 files.

M2's Task 8 contract adds 7 higher-layer public/core + 2 PAL:
v159 had 85 std files (`std.zig` + 84 `std_*.zig`), by-path 67 =
55 public/core + 11 `*_pal` + 1 `std_rootca_data`. The binding-ownership
change then adds three public/core modules (`std_win32_shell`,
`std_win32_base`, `std_win32_gdi`), so the shipped counts are **v160: 88 std
files** (`std.zig` + 87 `std_*.zig`), by-path **70** =
58 public/core + 11 `*_pal` + 1 `std_rootca_data`. See
`2026-12-04-z98-win32-binding-ownership-design.md` §11.

The compiler fixed point must remain
`9b0f17fb245692bd4a93bc8008d4ef7c`. M2 changes stdlib files only.

## 8. Stdlib contracts

### 8.1 `std_http1`

Allocation-free request tokenizer plus nonblocking response writer. No
`std_http` client change is required.

```zig
pub const HttpError = error{
    BadRequest, HeaderTooLarge, UnsupportedMethod, UnsupportedVersion,
    LengthRequired, UnsupportedTransferEncoding, ExpectationFailed,
    WouldBlock, OutputFull, SendFailed, Closed,
};

pub const Request = struct {
    method: []const u8,
    path: []const u8,
    query: []const u8,
    content_length: i64,
    boundary: []const u8,   // empty when not multipart
    expect_continue: bool,
    keep_alive: bool,       // always false in M2
};

pub const SendFn = fn(*Conn, []const u8) HttpError!usize;

pub const Conn = struct {
    fd: std_net.Socket,     // -1 for memory sink
    out: []u8,
    used: usize,
    sent: usize,
    want_write: bool,
    closed: bool,
    send: SendFn,
};

pub fn parseRequest(buf: []const u8, out: *Request) HttpError!?usize;
pub fn connMemory(out: []u8) Conn;
pub fn connSocket(fd: std_net.Socket, out: []u8) Conn;
pub fn connWithSend(out: []u8, send: SendFn) Conn; // deterministic short-write test seam
pub fn flush(w: *Conn) HttpError!void;
pub fn writeStatus(w: *Conn, code: u16, reason: []const u8) HttpError!void;
pub fn writeHeader(w: *Conn, name: []const u8, value: []const u8) HttpError!void;
pub fn endHeaders(w: *Conn) HttpError!void;
pub fn writeBody(w: *Conn, bytes: []const u8) HttpError!void;
```

Rules:

- `parseRequest` returns `null` when the header block is incomplete; `usize`
  is the number of bytes consumed through the final `CRLF CRLF`. There is no
  `NeedMore` error.
- Header block hard cap 8 KiB; direct `LF` header termination is `BadRequest`.
- Methods: `GET`, `HEAD`, `POST`; others `UnsupportedMethod`.
- HTTP version: 1.0/1.1; others `UnsupportedVersion`.
- `POST` requires `Content-Length`; missing -> `LengthRequired`.
- `Transfer-Encoding: chunked` -> `UnsupportedTransferEncoding` (501).
- `Expect: 100-continue` sets `expect_continue`; the app sends `100 Continue`
  before reading the body. Unsupported expectation -> `ExpectationFailed` (417).
- `Connection` never keeps the socket alive; every M2 response ends `close`.
- `Content-Type: multipart/form-data; boundary=...` extracts `boundary` by
  slice into the request buffer; quoted parameter values are accepted.
- `flush` uses `Conn.send` and never blocks. `send` is `sendNonBlocking` for a
  socket and a memory sink for tests. A short send advances `sent`; a
  `WouldBlock` sets `want_write` and returns `WouldBlock`. The app registers
  `FD_WRITE` and calls `flush` again. `writeStatus`/`writeHeader`/`endHeaders`/
  `writeBody` may return `WouldBlock`; unsent bytes remain in `out[sent..used]`.
  On `WouldBlock`, the caller resumes with `flush`, not by re-appending the
  same call. The socket adapter maps `NetError.WouldBlock` to
  `HttpError.WouldBlock`, `NetError.Timeout`/`ConnReset`/`NotConnected` to
  `SendFailed`, and all other socket errors to `SendFailed`.
  When `sent == used`, `flush` resets `sent = used = 0`; before appending,
  `writeBody` compacts `out[sent..used]` to the front. This lets a download
  stream through an `out` buffer smaller than the body.
  `HEAD` responses never write a body. Downloads set `Content-Length`.
- Malformed multipart boundary/body maps to `400`; missing length to `411`;
  unsupported media to `415` where applicable.

### 8.2 `std_multipart`

Streaming `multipart/form-data` parser. The app never buffers the request body.

```zig
pub const MpEvent = enum(u8) {
    need_more, part_begin, part_data, part_end, done, malformed,
};

pub const Part = struct {
    name: [64]u8,
    name_len: usize,
    filename: [128]u8,
    filename_len: usize,
    content_type: [64]u8,
    ct_len: usize,
};

pub const MpState = struct {
    // Public: data/part. All other fields are private implementation detail.
    data: []const u8,
    part: Part,
};

pub fn init(buf: []u8, boundary: []const u8) MpState;
pub fn feed(st: *MpState, chunk: []const u8) MpEvent;
pub fn next(st: *MpState) MpEvent;
```

Rules:

- Boundary length is capped at **70 bytes** (RFC-style). Longer boundary sets
  the state malformed; `feed` returns `malformed`. The cap prevents
  attacker-controlled `Content-Type` from overflowing the fixed shift/carry.
- Pattern is `CRLF + "--" + boundary`; BMH with a 256-entry shift table built
  once at `init`.
- Carry the last `pattern_len - 1` bytes across `feed` calls.
- Final delimiter `--boundary--` ends the stream; epilogue is discarded.
- `part_data` yields a slice into the current caller chunk or carry buffer; it
  is valid until the next `feed`/`next`. The app writes it immediately.
- Part headers: `Content-Disposition` with quoted-string-aware `name=` and
  optional `filename=`; optional `Content-Type`.
- Caps: 8 parts, 64-byte names, 128-byte filenames, 64-byte content type,
  8 KiB per-part headers. Exceeding any cap -> `malformed`.
- `next` continues a buffered chunk without new bytes; `feed` returns the first
  event and retains the remainder. The app loops `next` until `need_more`.

### 8.3 `std_path83`

```zig
pub const PathError = error{
    InvalidName, NameTooLong, PathTooLong, NoUniqueName, OpenDirFailed, OutOfMemory,
};

pub fn sanitizeFilename(raw: []const u8, out: []u8) PathError!usize;
pub fn reserveUnique(dir: []const u8, base: []const u8, out: []u8) PathError!void;
```

Rules, in order:

1. strip directory components (`/`, `\`, `:`);
2. reject `.` and `..`;
3. map bytes outside `A-Z a-z 0-9 . _ -` to `_`;
4. uppercase; split at the last dot; keep the segment before the first dot;
5. reject reserved device names when that first-dot segment, after trimming
   trailing dots and spaces, is a reserved stem
   `CON PRN AUX NUL COM1..COM9 LPT1..LPT9`;
6. truncate stem to 8 bytes and extension to 3 bytes;
7. `reserveUnique` writes the joined `dir\name` path; on collision append
   `~1`..`~9999` before the extension, truncating the stem to fit 8 bytes;
8. reject any joined path >= 260 bytes or a `dir` containing path traversal.

`sanitizeFilename` is pure. `reserveUnique` checks existence via `std_file`
and returns `NoUniqueName` after 9999 attempts. It never creates the file.
Native Linux tests cover `sanitizeFilename` only; `reserveUnique` join and
collision behavior is covered by a Windows cross/Wine fixture because the
M2 joined path separator is `\`.

### 8.4 `std_shell` + `std_shell_pal`

```zig
pub const ShellError = error{
    PathFailed, WriteFailed, RegistryFailed, ClipboardFailed, OpenFailed, OutOfMemory,
};

pub fn exeDir(arena: *std.arena.Arena) ShellError![]u8;
pub fn writableDir(arena: *std.arena.Arena) ShellError![]u8;
pub fn ensureDir(path: []const u8) ShellError!void;
pub fn runKeySet(name: []const u8, cmd: []const u8) ShellError!void;
pub fn runKeyRemove(name: []const u8) ShellError!void;
pub fn clipboardSetText(s: []const u8) ShellError!void;
pub fn shellOpen(path: []const u8) ShellError!void;
```

`std_shell` owns path composition and writable-dir policy. `std_shell_pal`
owns Win32 calls: `GetModuleFileNameA`, `CreateDirectoryA`, `RegCreateKeyExA`,
`RegSetValueExA`, `RegOpenKeyExA`, `RegDeleteValueA`, `RegCloseKey`,
`OpenClipboard`, `EmptyClipboard`, `SetClipboardData`, `GlobalAlloc`,
`GlobalLock`, `GlobalUnlock`, `GlobalFree`, `CloseClipboard`, `ShellExecuteA`.

`writableDir` probes the exe dir with create+delete; if that fails, it probes
`std_os.env("TEMP")`; if that fails, it returns `C:\WINDOWS\TEMP` and lets the
caller observe write failure. It returns a directory path and creates no
fallback subdirectory. `ensureDir` is one-level only and ignores already-exists.

Run key is `HKCU\Software\Microsoft\Windows\CurrentVersion\Run`. `runKeySet`
writes a `REG_SZ` whose value is the full command line provided by the caller
(the app quotes an absolute exe path); `runKeyRemove` deletes the value and
treats missing as success. Clipboard uses `CF_TEXT`. `shellOpen` uses
`ShellExecuteA` with `"open"` and requires a return > 32.

### 8.5 `std_resident` + `std_resident_pal`

`std_resident.zig` owns the public types, pure task fan-out, and public API.
`std_resident_pal.zig` owns the Win32 window/tray/menu/mutex implementation.
The PAL uses the target-neutral `std_os_prelude.h` and Zig-defined Win32
structs, so the pure native fixture can import `std_resident` and call
`dispatchMessage` without linking or invoking Windows calls. `open`/`run` are
Windows-only execution paths.

```zig
pub const ResError = error{
    ClassFailed, WindowFailed, TrayFailed, TimerFailed, AlreadyRunning,
};

pub const Ctx = struct {
    r: *Resident,
    index: u32,
    hwnd: *void,
};

pub const Task = struct {
    name: []const u8,
    init: fn(*Ctx) ResError!void,
    tick: fn(*Ctx) void,
    command: fn(*Ctx, u32) void,
    message: fn(*Ctx, u32, u32, i32) void,
    shutdown: fn(*Ctx) void,
};

pub fn open(title: []const u8, tasks: []const Task) ResError!*Resident;
pub fn openTest(tasks: []const Task, ctxs: []Ctx) *Resident; // no window/tray/mutex
pub fn run(r: *Resident) void;
pub fn close(r: *Resident) void;
pub fn trayTip(r: *Resident, text: []const u8) bool;
pub fn menuAdd(r: *Resident, id: u32, text: []const u8) bool;
pub fn timerSet(r: *Resident, id: u32, ms: u32) bool;
pub fn dispatchMessage(r: *Resident, msg: u32, wparam: u32, lparam: i32) void;
```

Rules:

- One static resident per process; `open` returns `AlreadyRunning` if the
  mutex exists. The second launch uses `FindWindowA` + `PostMessage` to surface
  the first and exits.
- Hidden overlapped window; `HWND_MESSAGE` is not used.
- Win98 `NOTIFYICONDATAA` layout and `cbSize`; tray callback on right click;
  `SetForegroundWindow` before `TrackPopupMenu`, then `PostMessage(WM_NULL)`.
- `WM_TIMER` -> `tasks[id].tick`; `WM_COMMAND` -> every task's `command`
  (tasks ignore unknown IDs); `WM_SOCKET`/`WM_HOTKEY` -> every task's `message`.
- `WM_QUERYENDSESSION` calls every task's `shutdown` and returns 1;
  `WM_ENDSESSION` closes sockets/removes tray; `WM_DESTROY` posts quit.
- `Task.message` is synchronous and non-suspending; the resident never stores
  a suspending function pointer.
- Tray icon is `LoadIconA(NULL, IDI_APPLICATION)`; no icon resource is required.
- `openTest` initializes a static resident with no mutex/window/tray; the
  native fixture uses it to construct `Ctx.r` and dispatch synthetic messages.
- Every `std_resident_pal` function body is `@isWindows`-guarded; on Linux the
  false branch returns `WindowFailed`/`TrayFailed` without referencing Win32
  symbols. Task 5 verifies the native fixture binary has no `RegisterClassA`,
  `Shell_NotifyIconA`, or `LoadIconA` undefined symbols via `nm -u`.
- `--self-test` uses `openTest` and never calls `Shell_NotifyIconA`.

### 8.6 `std_net` extension and `std_wsa_async`

```zig
// std_net additions
pub fn tcpListen(port: u16, backlog: u32) NetError!Socket;
pub fn tcpAccept(s: *Socket) NetError!?Socket;
pub fn localIp() NetError!IpAddr;
pub fn formatIp(buf: []u8, addr: IpAddr) []u8;

// std_wsa_async
pub const FD_ACCEPT: u32;
pub const FD_READ: u32;
pub const FD_WRITE: u32;
pub const FD_CLOSE: u32;
pub fn bindToWindow(s: *std_net.Socket, hwnd: *void, msg: u32, events: u32) std_net.NetError!void;
pub fn event(lparam: i32) u32;
pub fn eventError(lparam: i32) u32;
```

`tcpListen` reuses `createTcpServer` + `bindListen`; `tcpAccept` reuses
`accept` and maps `WouldBlock` to `null`. `localIp` uses `gethostname` +
`gethostbyname`; it maps network bytes to `IpAddr{ a=p[0], b=p[1], c=p[2],
d=p[3] }` (a is the first dotted octet) and prefers the first non-loopback
IPv4, falling back to `127.0.0.1`. `formatIp` writes dotted-decimal with the
same `a.b.c.d` order and no allocation; the native `stdlib_net_tcp_xmod` pins
`formatIp(IpAddr{192,168,1,100}) == "192.168.1.100"`. The app may override the
advertised host with `[drop] host=...`.

`std_wsa_async` uses `WSAAsyncSelect` with `FD_ACCEPT|FD_READ|FD_WRITE|FD_CLOSE`.
The socket is implicitly non-blocking. `FD_WRITE` is the backpressure resume
signal; no blocking `recv` on the UI thread.

### 8.7 `std_gdi_capture`

```zig
pub const CapError = error{ScreenFailed, TooLarge, DibFailed, BltFailed, CursorFailed};

pub const Capture = struct {
    dib: *void,
    pixels: [*]u8,
    width: i32,
    height: i32,
    stride: i32,
};

pub fn screen(arena: *std.arena.Arena) CapError!Capture;
pub fn release(c: *Capture) void;
pub fn drawCursor(c: *Capture) CapError!void;
```

`screen` uses `GetSystemMetrics(SM_CXSCREEN/SM_CYSCREEN)`, rejects
>1600×1200, creates a top-down 24-bit `BI_RGB` DIB (`biHeight = -height`),
`BitBlt SRCCOPY`, `GdiFlush`, then releases the temporary DCs. `Capture.dib`
owns the DIB; `release` calls `DeleteObject`. `drawCursor` creates a temporary
DC, selects the DIB, and uses `DrawIconEx`. `GetCursorInfo` is a Windows
2000-only API, so it is **not** a static import: `drawCursor` resolves it at
runtime from `user32.dll` via `LoadLibraryA`/`GetProcAddress`; if unavailable
(Win98), it returns `CursorFailed` and leaves the captured pixels unchanged.
`DrawIconEx` is Win9x-available. Any cursor failure maps to `CursorFailed`.
The arena is reserved for M2 and unused; the DIB is GDI-owned. The app writes
rows in reverse order through `std_bmp` (bottom-up BMP).

## 9. Application contracts

### 9.1 `z98shot.exe`

```text
z98shot.exe --out C:\OUTBOX --delay 3000 --cursor
```

- `--delay` is **milliseconds**, bounded 0..30000. The example means 3 seconds.
- `z98shot` reads `resident.ini` from the writable dir; `[shot] outdir`,
  `[shot] delay` (ms), `[shot] cursor` are defaults. Missing config uses
  `C:\OUTBOX`, delay 0, cursor off.
- `ensureDir(outdir)` before capture; output name `SHOT.BMP` with
  `std_path83.reserveUnique` (collision `SHOT~1.BMP`).
- Capture -> optional cursor -> `std_bmp` 24-bit -> close. No PNG in M2.
- Crash handler writes `crash.dmp`/`crash.log`; no stdout requirement.

### 9.2 `z98drop.exe` and shared drop engine

Routes:

| Route | Auth | Behavior |
|---|---|---|
| `GET /` | `t=TOKEN` | minimal HTML upload form |
| `GET /shots` | `t=TOKEN` | list outbox BMP names |
| `GET /shots/<name>` | `t=TOKEN` | serve BMP with `Content-Type: image/bmp` |
| `POST /upload?t=TOKEN` | `t=TOKEN` | multipart stream to inbox |

Token: 128-bit (16 random bytes) encoded as **22-character Base64url** with
the alphabet `A-Z a-z 0-9 - _` and no padding. This fits the M1 QR limit:
`http://` + 15-char IPv4 + `:8080` + `/?t=` + 22 = **53 bytes**. If a
configured `host` is not a dotted IPv4 <= 15 chars, the app falls back to
`localIp`; if the resulting URL is > 53 bytes, it shows an error and does not
write a QR (`std_qr.TooLong` is handled). Token is persisted in `drop.state`
with `std_state`; comparison is a single loop over the 22 bytes with an XOR
accumulator and no early exit.

Entropy: `CryptGenRandom` (`PROV_RSA_FULL`, `CRYPT_VERIFYCONTEXT`) when
available; otherwise xorshift seeded from `highRes`, `ticksMs`, process id,
cursor position, and memory stats. Threat model is a casual LAN, not a hostile
network.

Connection state machine: `READ_HEADERS -> (100 Continue?) -> READ_BODY ->
SEND_RESPONSE -> CLOSE`. Limits: 4 connections, 16 KiB body buffer, 8 KiB
headers, 32 MiB default max file, 64 MiB hard cap, 10 s header timeout,
30 s body idle timeout, 10 min total.

Uploads use per-connection temp names `inbox\PART0.TMP`..`PART3.TMP`; aborted
uploads delete their own partial. Successful uploads use a `.bk` rename sequence
(`final -> final.bk`, `tmp -> final`, rollback on failure) and a safe 8.3 name.
The foreground `z98drop.exe` uses the same `drop.zig` engine under
`std_resident` with no tray; logs go to `drop.log`, never stdout.

### 9.3 `z98res.exe`

Config:

```ini
[resident]
autostart=0
state_dir=C:\Z98

[drop]
host=
port=8080
inbox=C:\INBOX
outbox=C:\OUTBOX
max_file_mb=32
max_conn=4

[shot]
outdir=C:\OUTBOX
delay=0
cursor=0
```

Time uses the M1 `[time]` section of `z98time.ini`: `floor=1767225600`,
`slack=86400`, `timeout_ms=1500`, `servers=pool.ntp.org,time.windows.com`,
`state=z98time.st`, and `allow_approximate=false`. Crash handling uses the M1
contract: `std.debug.setTrapHandler` writes `crash.dmp` and a `crash.log`
backtrace.

Tasks:

| Slot | Task | Timer | Responsibility |
|---|---|---|---|
| 0 | clock | 30 s retry -> 24 h | `timeEnsure` |
| 1 | drop | 1 s housekeeping | listen, timeouts, reaping, `WM_SOCKET` |
| 2 | shot | on demand | capture into outbox |

Tray menu: Show upload URL / QR; Open inbox; Open outbox; Capture screenshot;
Sync time now; Start with Windows toggle; Exit.

- Show URL uses `[drop] host` if non-empty and a dotted IPv4 <= 15 chars, else
  `std_net.localIp`; URL is `http://HOST:PORT/?t=TOKEN`; if > 53 bytes, show
  an error and skip the QR. `drop.zig` exposes `pub fn qrUrlFits(url: []const
  u8) bool` (returns `url.len <= 53`) so the 53/54 test can use a synthetic
  vector even when a real URL is always <= 53. Otherwise write `qr.bmp` via
  `std_qr`/`std_bmp`, copy URL to clipboard, and shell-open the BMP.
- Capture uses the shared shot writer with the configured outbox.
- `--install` writes the Run key; `--uninstall` removes it; tray toggle uses
  the same policy. The Run value is the quoted absolute exe path.
- `--self-test` uses `openTest`, skips `Shell_NotifyIconA`, ticks 100 times
  with resident task work disabled, then runs the synthetic 53/54 `qrUrlFits`
  vectors and writes `qr.bmp` as test evidence, and exits; it does not start
  the listener, set the clock, touch the clipboard, or shell-open.
- Crash handler writes `crash.dmp`/`crash.log`; normal logs go to
  `resident.log`, never stdout.

## 10. Config and state

- `resident.ini` lives in the writable dir; defaults above.
- `z98time.ini` is reused from M1 with the exact keys listed in §9.3.
- `drop.state` holds the 22-character token and counters, written with
  `std_state`.
- `resident.log`, `crash.dmp`, `crash.log` live in the writable dir.
- `inbox`, `outbox`, and `state_dir` are created with `std_shell.ensureDir`
  when configured; one level only.
- No time or token is written to the registry.

## 11. Security

- Path traversal/device names/8.3/MAX_PATH are enforced by `std_path83`.
- Upload names are sanitized before any file open; outbox names are sanitized
  and constrained to `.BMP`.
- Token is required on every route and compared without early exit.
- Multipart boundary is capped at 70 bytes; header/body caps and timeouts
  reject slowloris and oversize requests.
- `Connection: close` on every response; no keep-alive state.
- Per-connection temp files prevent concurrent-upload corruption.
- No directory listing outside inbox/outbox; no shell execution from uploads.
- Manual states the LAN threat model; no claim of hostile-network hardening.

## 12. Memory and performance

| Component | Budget |
|---|---|
| Resident core | <= 256 KiB |
| 4 body buffers | 64 KiB |
| 4 header buffers | 32 KiB |
| BMH shift + carry | <= 1 KiB/request |
| Multipart metadata | <= 2 KiB |
| QR BMP | <= 4 KiB |
| 1024x768x24 DIB | 2.36 MiB |
| 1280x1024x24 DIB | 3.93 MiB |
| BMP row buffer | <= 8 KiB |
| Resident idle working set | < 1.5 MiB |
| Peak capture at 1280x1024 | < 6 MiB |

Performance targets on P2/300, 64 MB, 10 Mbps: 0% idle CPU; timer tick < 0.2 ms;
header parse < 1 ms; BMH >= 20 MB/s in-memory; upload >= 150 KB/s; download
>= 250 KB/s; capture 1024x768 < 80 ms; BMP write < 600 ms; tray menu < 50 ms.
Python is never a performance authority.

## 13. Win9x integration and imports

- Win98 `NOTIFYICONDATAA` layout; correct `cbSize`.
- Tray menu `SetForegroundWindow` + `PostMessage(WM_NULL)` workaround.
- Hidden overlapped window; no message-only window.
- `WSAStartup` once; `WSAAsyncSelect` only; no blocking recv on the UI thread.
- Registry: `HKCU\...\Run` only.
- Shell: `ShellExecuteA` for BMP/folders.
- Paths: 8.3, `MAX_PATH`, reserved names rejected.
- Files: `.bk` rollback; no atomic replace on FAT32.
- Shutdown: `WM_QUERYENDSESSION` flush; `WM_ENDSESSION` close/remove tray.
- No `MSVCRT.DLL`; no threads; no `std_gfx`.

Exact whitelist additions:

| DLL | New symbols |
|---|---|
| KERNEL32 | `CreateDirectoryA`, `GetCurrentProcessId`, `GlobalAlloc`, `GlobalFree`, `GlobalLock`, `GlobalUnlock`, `GlobalMemoryStatus`, `GetLastError`, `CreateMutexA`, `GetModuleFileNameA`, `GetModuleHandleA` |
| USER32 | `LoadIconA`, `LoadCursorA`, `RegisterClassA`, `CreateWindowExA`, `DefWindowProcA`, `DestroyWindow`, `PostQuitMessage`, `GetMessageA`, `TranslateMessage`, `DispatchMessageA`, `SetForegroundWindow`, `PostMessageA`, `CreatePopupMenu`, `AppendMenuA`, `TrackPopupMenu`, `DestroyMenu`, `SetTimer`, `KillTimer`, `GetClientRect`, `GetSystemMetrics`, `GetDC`, `ReleaseDC`, `FindWindowA`, `DrawIconEx`, `GetWindowLongA`, `SetWindowLongA`, `MessageBoxA`, `GetCursorPos` |
| SHELL32 | `Shell_NotifyIconA`, `ShellExecuteA` |
| ADVAPI32 | `RegCreateKeyExA`, `RegSetValueExA`, `RegOpenKeyExA`, `RegDeleteValueA`, `RegCloseKey`, `CryptAcquireContextA`, `CryptGenRandom`, `CryptReleaseContext` |
| GDI32 | `BitBlt`, `CreateCompatibleDC`, `CreateDIBSection`, `DeleteDC`, `DeleteObject`, `SelectObject`, `GdiFlush` |
| WSOCK32 | `WSAAsyncSelect`, `gethostname` (existing winsock symbols otherwise unchanged) |

Import command:

```sh
bash scripts/win32_cross/check_win9x_imports.sh <app.exe> 9x
```

Expected: `IMPORT GATE PASS (9x)`.

## 14. Testing and oracle policy

Native deterministic gates (stdlib pin 389 = 379 `repro/mi_matrix` + 10
`stdlib_test`):

1. `stdlib_http1_parse_xmod` — parser, errors, and `connWithSend` short-write.
2. `stdlib_multipart_scan_xmod` — every delimiter split, boundary cap.
3. `stdlib_path83_sanitize_xmod` — sanitize only.
4. `stdlib_resident_dispatch_xmod` — pure `openTest` fan-out.
5. `stdlib_net_tcp_xmod` — `tcpListen(0, 4)` and `formatIp` dotted-order vector.

Windows cross/evidence tests (not in the stdlib pin):

- `win_m2_shell_xmod` — shell PAL compile/run under Wine prints exe/writable dir.
- `win_m2_path83_join_xmod` — `reserveUnique` join/collision with `\`.
- `win_m2_wsa_async_xmod` — WSAAsyncSelect/TCP compile.
- `win_m2_capture_xmod` — GDI capture and BMP geometry under Wine/Xvfb.
- `win_m2_resident_xmod` — resident PAL compile.
- `tier_shot.sh`, `tier_drop.sh`, `tier_res.sh` — app cross-build, import gate,
  Wine smoke; hardware PENDING.

Native matrix list (30/30; the six excluded dirs are `demo`, `gfx_demo`,
`undersanded`, `z9dbg`, `z9edit`, `qrtool`): `days_in_month`, `fibonacci`,
`func_ptr_return`, `game_of_life`, `heapsort`, `hello`, `json_parser`,
`json_parser_upgraded`, `json_parser_workaround`, `lisp_interpreter`,
`lisp_interpreter_adv`, `lisp_interpreter_curr`, `lisp_interpreter_upgraded`,
`lzw`, `mandelbrot`, `mud_server`, `prime`, `quicksort`, `rogue_mud`,
`rogue_mud_upgraded`, `sort_strings`, `tco_defer`, `tco_factorial`,
`tco_return_try`, `z98time`, `z9gb`, `z9git`, `z9play`, `z9torr`,
`z9zstddecomp`. Run each with the documented per-entry dump/gcc/link recipe;
there is no aggregate runner.

Exact capture evidence:

```sh
xvfb-run -a -s "-screen 0 1024x768x24" wine /tmp/p5m2_capture/prog.exe
```

Expected BMP: width 1024, height 768, 24 bpp, stride 3072, header 54,
file size `54 + 768*3072`. Pixel content is hardware-PENDING; geometry is the
gate.

Python 3 oracle policy:

- Python `http.client`/`http.server` for HTTP request corpora.
- Python `email.parser` for multipart metadata/body checks.
- Python `bytes.find` for every boundary split offset.
- Python reference for path sanitizer vectors.
- Python version and exact commands recorded in
  `sf/docs/tech_docs/14_p5_tool_suite.md`; no Python file committed.
- External oracles generate/verify only; Z98 fixtures/goldens are committed.

## 15. Seed and records

- Current seed v158; M2 baseline rotated v159 and Task 11g froze **v160**.
- Fixed point MUST remain `9b0f17fb245692bd4a93bc8008d4ef7c`.
- v160: 88 std files / 87 `std_*.zig`; by-path 70 =
  58 public/core + 11 `*_pal` + 1 `std_rootca_data` (binding design §11).
- Archive, Win9x zip, manifest, fixed point, and generation counts recorded in
  README/QUICK_REF/CHANGELOG after rotation.
- Historical v158 counts stay historical.
- New `repro/mi_matrix/win_m2_*` and app dirs are classified with
  `scripts/corpus/classify`; record OK/FAIL/GREEN and check 0 ICE/CRASH.

## 16. Decisions recorded

- One M2 plan through the resident tray.
- `std_http1` is the module name; umbrella `std_http1_server` is the same
  subsystem.
- `std_shell_pal` and `std_resident_pal` are internal PAL files; `std_resident`
  owns public API and pure `openTest`/dispatch.
- `Task.message` is added for `WM_SOCKET`/`WM_HOTKEY`; the P5-M2 sketch had no
  socket hook.
- Upload URL uses `[drop] host` when set and valid, else `std_net.localIp`.
- Token is 16 bytes encoded as 22 Base64url chars to fit the 53-byte QR limit.
- `std_shell.ensureDir` is a one-level M2 additive for state/inbox/outbox.
- `z98shot --delay` and `[shot] delay` are milliseconds.
- Python is correctness-only; performance is measured on Z98 hardware.

## 17. Hardware signoff and merge

Implementation, full gates, seed v160, and docs finish first. Then STOP for
operator Win98 signoff: tray, QR scan, upload, download, screenshot, shutdown,
Run-key install/uninstall, idle CPU, and throughput. No merge or push before
signoff. Missing hardware evidence is recorded `PENDING`, never `PASS`.
