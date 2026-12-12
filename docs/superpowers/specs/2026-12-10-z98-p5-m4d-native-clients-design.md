# P5-M4D Native Clients Design

## 1. Purpose

M4D delivers the final P5-M4 clients:

- `z98gem` — Gemini browser.
- `z98irc` — IRC client over TLS with SASL.
- `z98print` — CUPS/IPP printer client.

The shared enabler is `std_ui`, a cell-native, renderer-agnostic widget layer built on the existing `std_gfx` cell grid. The milestone is not a pixel toolkit and does not wrap Win32 common controls.

The design is self-contained. No external discussion document is required to implement it. This milestone supersedes the earlier umbrella note that IRC-over-TLS and IPP were parked; both are in scope by operator approval.

## 2. Goals

- Build a serious, period-correct cell UI: mouse affordances, focus/selection states, pixel frames, wheel scrolling, visible caret, truthful status bars.
- Keep protocol codecs pure: bytes in, structs out; no sockets.
- Keep `std_ui` free of Win32/DDraw/GDI. The backend contract is the only renderer seam.
- Preserve headless determinism: layout/token goldens, protocol fixtures, recorded transport replay.
- Add TOFU without weakening key possession.
- Keep all stdlib work in one phase before app work.
- Keep the 32-bit/Win9x/no-heap/Z98 constraints.

## 3. Non-goals

- No pixel toolkit, proportional fonts, or CP437 atlas in v1.
- No context menus, Alt chords, `SetCursor`, or drag capture in v1.
- No resident print spooler in v1.
- No print-time screenshot capture; `z98print` prints files, `z98shot` captures.
- No Gemini client certificates or IRC CertFP/SASL EXTERNAL in v1.
- No live-service pass/fail gates; live runs are operator evidence.
- No new stdlib amendments after the Part A freeze.

## 4. Current-state facts that shape the design

- Current baseline is seed v174: 106 `std*.zig`, 105 `std_*.zig`, 17 re-exports, by-path 88, 434 fixture dirs.
- `std_gfx` is cell-based. `gfxOpenMemory` + `gfxDumpGrid` are the headless path. `gfxDumpGrid` is ASCII-only; memory grids carry no colour.
- `gfxEndFrame` already skips a clean present; `gfxBeginFrame` still reacquires the DC. Empty-diff frames should skip both `begin` and `end`.
- `std_gfx.EventKind` already includes `focus_lost` and `focus_gained`; the PAL polls `GetForegroundWindow`. The existing `std_gfx` doc is stale and must be corrected.
- `gfxFillRect` already draws a one-pixel foreground frame when `fg != bg` and the interior is larger than 2×2 pixels.
- Text is limited to glyphs 32–126. `std_gfx.sanitize` and the PAL compositor both map other bytes to `?`.
- `std_tls` has no peer-certificate/fingerprint accessor and always verifies the chain. Gemini needs TOFU, not a CA chain.
- `std_stream` has File and Socket line readers; neither wraps the TLS pump.
- `std_http` is the HTTP client; `std_http1` is the HTTP server. The current body client emits `Expect: 100-continue` but does not wait for `100`.
- `std_base64` already exists and must be reused for SASL.
- `std_x509.Cert` already carries `not_after` as `i64`.

## 5. Architecture

```
apps:         z98gem        z98irc        z98print (+ z98shot PixelSource)
              no Win32/DDraw/GDI
ui:           std_ui (widgets/layout/focus/diff/input)
backend:      UiBackend -> examples/z98/common/ui_gfx.zig -> std_gfx
codecs:       std_gemini   std_irc   std_ipp   std_ps   std_pwg
transport:    std_tls / std_tls_io / std_stream / std_http
platform:     std_gfx_pal / Win9x PAL / memory backend
```

Three hard rules:

1. Protocol codecs never touch a socket. They are pure and fixture-tested.
2. `std_ui` never touches DD7 or GDI. It emits cells through `UiBackend`.
3. Apps declare widgets and handle commands; they do not compute layout or hit-testing.

## 6. Part A — stdlib

All stdlib work is completed before app work. The plan may split the seed rotation after the foundation and after the protocol codecs, but no app work starts until the std surface is frozen.

### 6.1 `std_ui`

Default grid: 100×40 = 4000 cells. Comfortable minimum 80×30; absolute floor 80×25 (80×25–80×29 use the compact layout). Cell metrics 8×16.

```zig
pub const Cell = struct { ch: u8, fg: u8, bg: u8, attr: u8 }; // attr reserved = 0
```

`fg`/`bg` are semantic tokens, not palette indices. The app-common adapter maps tokens to palette indices.

| Token | Index | Role |
|---|---:|---|
| surface | 0 | window background |
| panel | 1 | chrome/bars/frames |
| text | 2 | primary content |
| muted | 3 | secondary/hints |
| field | 4 | input background |
| ok | 5 | success/connected |
| warn | 6 | caution/retrying |
| status | 7 | status bar |
| alt | 8 | alternate rows/hover/preformat |
| link | 9 | clickable |
| accent2 | 10 | pressed/active tab |
| accent3 | 11 | heading 2 |
| accent4 | 12 | heading 3 |
| select | 13 | selection/focus/thumb |
| attention | 14 | error/mismatch/highlight |
| bright | 15 | reserved, unused in v1 |

`bright` is black in the white theme; it cannot mean "light". Unknown token values are rejected by the adapter, not silently wrapped.

Widget states are token pairs:

| State | fg | bg |
|---|---|---|
| normal | text | panel |
| hover | text | alt |
| focus | surface | select |
| selected | surface | select |
| pressed | surface | accent2 |
| disabled | muted | panel |
| error | attention | surface |

Chrome:

- one-pixel frames via `gfxFillRect`;
- one-cell panel padding;
- one-row bars;
- one-column gutters/scrollbars;
- minimum pane 20×3; below that the pane is omitted and a one-row muted `pane too small` stub is drawn.

`Widget.flags` bits: `1` focusable, `2` read-only, `4` hidden (excluded from layout and hit-testing), `8` default command target, `16` disabled (drawn disabled, not focusable or clickable). All other bits must be zero.

Core types:

```zig
pub const WidgetKind = enum(u8) {
    panel, label, button, edit, list, textarea, scrollbar, tabs, splitter
};
pub const Dock = enum(u8) { none, top, bottom, left, right, fill };

pub const Widget = struct {
    id: u16, parent: u16, kind: WidgetKind, dock: Dock,
    want_w: i32, want_h: i32,
    x: i32, y: i32, w: i32, h: i32,
    flags: u32,
    text: []const u8,          // labels/read-only
    edit_buf: []u8,            // app-owned mutable buffer for edit widgets
    edit_cap: usize,
    items: *const ItemSource,  // empty source for non-lists
    on_event: fn(*void, u16, *const UiEvent) bool,
    app: *void,
};

pub const WidgetState = struct {
    cursor: i32, sel_anchor: i32, gap_start: i32, gap_end: i32,
    text_len: i32,
    top_index: i32, scroll_y: i32, scroll_x: i32, sel_index: i32,
    drag_kind: u8, drag_origin: i32, drag_accum: i32, drag_last_ms: u32,
    last_click_ms: u32, last_click_x: i32, last_click_y: i32, last_click_button: u8,
    hover: bool, focused: bool, pressed: bool,
};

pub const UiEventKind = enum(u8) {
    key, char, mouse_down, mouse_up, mouse_move, wheel,
    focus_in, focus_out, resize, close, command, timer
};

pub const UiEvent = struct {
    kind: UiEventKind, target: u16,
    ch: u8, code: u16, mods: u8,
    x: i32, y: i32, button: u8, clicks: u8, wheel: i32,
    cols: u32, rows: u32, cmd: u16, now_ms: u32,
};

pub const UiBackend = struct {
    ctx: *void,
    metrics:  fn(*void, *u32, *u32) void,
    begin:    fn(*void) bool,
    rect:     fn(*void, i32, i32, i32, i32, u8, u8) void,
    draw:     fn(*void, u32, u32, []const Cell) void,
    scroll:   fn(*void, i32, i32, i32, i32, i32) bool,
    end:      fn(*void) bool,
    clip_set: fn(*void, []const u8) bool,
    clip_get: fn(*void, *std_arena.Arena) ?[]u8,
    title:    fn(*void, []const u8) bool,
};
```

All function fields are plain `fn`; optional function pointers are not used. The backend is synchronous.

```zig
pub const ThemeToken = enum(u8) {
    surface = 0, panel, text, muted, field, ok, warn, status, alt, link,
    accent2, accent3, accent4, select, attention, bright
};
pub const MAX_WIDGETS = 64;
pub const MAX_CELLS = 4000;
pub const Ui = struct {
    backend: UiBackend,
    arena: *std_arena.Arena,
    widgets: [MAX_WIDGETS]Widget,
    states: [MAX_WIDGETS]WidgetState,
    front: [MAX_CELLS]Cell,
    back: [MAX_CELLS]Cell,
    widget_count: u16,
    focus: u16,
    cols: u16,
    rows: u16,
    dirty_all: bool,
    scroll_x: i32,
    scroll_y: i32,
    scroll_w: i32,
    scroll_h: i32,
    scroll_dy: i32,
    modal_count: u8,
    modals: [2]u16,
    now_ms: u32,
    last_activity_ms: u32,
};
```

`uiInit(out, backend, arena, widgets)` copies up to `MAX_WIDGETS` from `widgets: []const Widget`, sets `cols=100`, `rows=40`, zeroes states/front/back/widget_count/focus/modals/last_activity/scroll/now_ms, and clears dirty state; it does not allocate. `Widgets`, states, front, and back are fixed inline arrays. Apps that need stack headroom must place `Ui` in static storage. Resize events clamp `u32` dimensions to the 80×25 floor and 100×40 ceiling before storing them in the `u16` fields. `uiThemeChanged` sets `dirty_all`; `uiDraw` then emits every cell once and clears it. `uiResetDirty` clears all pending dirty state.

`UiBackend` semantics are cell-based:

- `metrics` writes cell width and height in pixels; the adapter uses 8×16.
- `rect` takes cell `x,y,w,h` plus `fg,bg` tokens.
- `draw` takes cell `x,y` and a tight row-major `Cell` slice.
- `scroll` takes a cell rectangle and a row delta; positive `dy` moves content down. It returns `false` when the backend cannot scroll that rectangle.
- `clip_set`/`clip_get` exchange UTF-8 text; `clip_get` may allocate only in the caller arena.
- `title` sets the window title from UTF-8 text.

All public `std_ui` entry points are free functions: `uiInit`, `uiAdd`, `uiLayout`, `uiHitTest`, `uiHandle`, `uiSetScroll`, `uiDraw`, `uiDumpCells`, `uiDumpTree`, `uiReplay`, `uiResetDirty`, `uiThemeChanged`. `uiAdd` returns `false` when the fixed widget table is full. `uiSetScroll(ui,x,y,w,h,dy)` stores the pending scroll rectangle/delta; `uiDraw` consumes and clears it. `Ui` holds at most 64 widgets and 64 widget states; there is no eviction.

`UiEvent.now_ms` is an app-supplied monotonic millisecond timestamp. `uiHandle` uses it for double-click, drag expiry, and caret activity; `uiDraw(ui, now_ms)` uses it for the caret visibility window. `UiEventKind.timer` lets the app drive periodic redraw without a clock inside `std_ui`; tests use fixed timestamps. `UiEvent.mods` bits are: `1` shift, `2` ctrl, `4` alt, `8` meta; all other bits zero.

`ItemSource` renders only requested rows:

```zig
pub const ItemSource = struct {
    ctx: *void,
    count: fn(*void) u32,
    render: fn(*void, u32, []Cell) u32,
};
```

`count` is the total item count. `render(ctx, start, out)` fills up to `out.len` consecutive rows beginning at `start` and returns the number written. It never allocates and writes zero rows past `count`.

Layout is a one-pass dock solver in declaration order: top/bottom, left/right, fill. No flexbox.

Dirty diff:

- front/back 4000-cell buffers;
- detect a vertical scroll delta before drawing: call `UiBackend.scroll`; if it returns `true`, shift both front and back ghosts first, then draw the new frame into back and emit the newly exposed rows; if it returns `false`, do not shift, draw normally, and full-diff the rectangle;
- draw into back;
- emit changed runs by `(fg,bg,attr)` and position;
- theme change calls `uiThemeChanged`, which marks all cells dirty;
- resize relayouts and marks all dirty;
- empty diff skips `begin` and `end`;
- steady state never calls `gfxClear`;
- there is never both a backend scroll and a full redraw for the same delta.

Input:

- Tab/Shift-Tab focus ring in declaration order;
- mouse-down sets focus;
- wheel goes to pane under cursor, 3 lines/notch;
- double-click synthesized in `std_ui` (same cell/button within 400 ms);
- drag is capture-tolerant: end on mouse-up, elsewhere mouse-down, or 2 s no movement;
- caret is a block, visible only in a 3-second activity window and hidden on focus loss;
- modal stack depth 2, focus trap, Enter default, Esc cancel, background dim.

Text fidelity:

| Sink | Encoding |
|---|---|
| Display cells | ASCII 32–126 fold |
| Clipboard out | CP1252 fold |
| Storage/URL/wire | original UTF-8 bytes |

One codepoint → one cell. Combining marks are dropped. Unmapped codepoints become `?` and are counted once per session. Apps store UTF-8 bytes plus the folded cell array. Clipping is not storage.

`std_ui` exposes dump/replay hooks for headless tests: widget tree, token cell grid, event replay.

### 6.2 `std_gfx` scroll support

Add:

```zig
pub fn gfxScroll(g: *Gfx, x: u32, y: u32, w: u32, h: u32, dy: i32) bool;
```

Memory mode moves cells; GDI windowed mode uses `ScrollDC`; DirectDraw windowed mode returns `false` so `std_ui` falls back to a full diff instead of scrolling a surface DC. All successful paths also shift the `std_gfx` cell buffer, and windowed open/resize sizes the client and offscreen surfaces from `cols×8` by `rows×16` (100×40 => 800×640). The app-common `UiBackend.scroll` maps to it.

Also update `sf/docs/std_lib/gfx.md` to describe the actual clean-frame skip, existing focus events, DC lifecycle, 95-glyph limit, and scroll API.

### 6.3 TLS trust and peer identity

Add:

```zig
pub const TrustMode = enum(u8) { ca = 0, tofu = 1 };

// TlsConfig gains trust_mode: TrustMode (explicit in every initializer)
pub fn tlsPeerFingerprintSha256(s: *const TlsSession, out: *[32]u8) bool;
pub fn tlsPeerNotAfter(s: *const TlsSession) i64;
```

Rules:

- `.ca` behavior is unchanged.
- `.tofu` skips chain trust but still parses the leaf certificate, stores the SHA-256 fingerprint and `not_after`, and still verifies `CertificateVerify`/key possession.
- TOFU replaces chain trust, never key possession.
- Pin identity is `(host, port)`.
- Fingerprint mismatch is a hard block.
- Expired certificate warns and permits explicit continuation.
- No peer DER is exposed; fingerprint plus not-after is sufficient.

`TlsSession` stores `peer_fingerprint[32]`, `peer_fingerprint_valid`, `peer_not_after`, `peer_cert_valid`. Every `TlsConfig` initializer must explicitly set `trust_mode`. `TlsConfig.store` remains required and is ignored in `.tofu`; apps may pass an empty store. `tlsPeerFingerprintSha256` returns `false` without a valid peer certificate; `tlsPeerNotAfter` returns `0` when no leaf was parsed.

### 6.4 TLS line framing

Add a synchronous byte-source seam to `std_stream` and a `TlsLineReader`:

```zig
pub const ByteSource = struct {
    ctx: *void,
    read_fn: fn(*void, []u8) i32, // >0 bytes, 0 would-block, <0 closed/error
};
```

- source callback returns bytes, `0` for would-block, or a negative closed/error status;
- `TlsLineReader.read` returns `error.WouldBlock` after preserving pending CR, overflow, and continuation state; a later retry resumes exactly where it stopped;
- line contract matches File/Socket readers: LF and CRLF stripped, final unterminated line returned, boundary CR carried, exact-multiple overflow carried;
- overlong lines return a full-buffer prefix and continuation; IRC discards the continuation;
- `TlsLineReader = struct { source: ByteSource, buf: [8192]u8, len: usize, pending_cr: bool, overflow_cont: bool }`; `tlsLineReaderInit(source) TlsLineReader` and `tlsLineReaderRead(out) ![]const u8`;
- no async suspension in the reader; the app pump drives it.

### 6.5 HTTP client

Use `std_http`, not `std_http1`.

Add true bounded `Expect: 100-continue` handling as an opt-in API; existing `httpRequestBodyOver`/upload callers keep their current immediate-body behavior. The opt-in path:

- send headers;
- caller supplies a `wait_readable(ctx, remaining_ms) bool` seam; wait before each transport read, recomputing remaining time, so a blocked read cannot exceed the caller deadline;
- on `100`, stream the exact body length;
- on final response, do not send the body;
- on timeout or wait failure, fail closed or follow the caller policy; the default is fail closed for IPP.

`std_http` stays HTTP/1.1 and TLS-free. Plain IPP transport uses `std_http`; TLS/TOFU transport uses `examples/z98/common/tls_http.zig` built on `std_tls`. For `.tofu`, `tls_http` permits an empty CA store and skips `MissingRoot`; the time gate remains, and TLS apps call the existing time-ensure path before connecting. Preserve `std_http1` as server-only.

### 6.6 `std_gemini`

Pure codec:

```zig
pub const GeminiLineKind = enum(u8) { link, preformat, heading, list, quote, text };
pub const GeminiLine = struct { kind: GeminiLineKind, text: []const u8, link: []const u8 };
pub fn geminiHeader(src: []const u8, meta: []u8, consumed: *usize) ?u16;
pub fn geminiLines(src: []const u8, out: []GeminiLine) ?usize;
pub fn geminiResolveUri(base: []const u8, ref: []const u8, out: []u8) ?[]const u8;
pub fn geminiRedirect(status: u16, meta: []const u8, current: []const u8, next: []u8) ?[]const u8;
```

- response header: 2-digit status + space + meta up to 1024 bytes + CRLF;
- status classes 1x/2x/3x/4x/5x/6x;
- redirect target resolution; the app tracks the 5-hop cap and visited-set loop detection;
- URI parse and percent-encoding; ASCII hosts accepted; IDN rejected in v1;
- `text/gemini` line types: link, preformat, heading, list, quote, text;
- link extraction and cached render lines;
- response body is the bytes after the header CRLF until TLS close/EOF; truncation is visible to the app;
- no TLS, no sockets, no app state.

### 6.7 `std_irc`

Pure codec:

```zig
pub const IrcMessage = struct {
    tags: []const u8, prefix: []const u8, command: []const u8,
    params: [15][]const u8, param_count: u8, trailing: []const u8
};
pub fn ircParseLine(line: []const u8, out: *IrcMessage) bool;
pub fn ircCasefold(mode: u8, src: []const u8, out: []u8) ?[]const u8;
pub const IrcIsupport = struct {
    prefix: []const u8, chantypes: []const u8, chanmodes: []const u8, casemapping: u8,
    nicklen: u32, channellen: u32, topiclen: u32, network: []const u8,
    targmax: []const u8, statusmsg: []const u8, monitor: u32
};
pub fn ircIsupport(src: []const u8, out: *IrcIsupport) bool;
pub fn ircCapAccumulate(prev: []const u8, line: []const u8, out: []u8) ?[]const u8;
pub fn ircCtcp(msg: *const IrcMessage, out: []u8) ?[]const u8;
pub fn ircMircRuns(text: []const u8, out: []u8) usize;
pub fn ircSaslPlain(user: []const u8, pass: []const u8, out: []u8) ?[]const u8;
```

- parse tags, prefix, command, up to 15 params, trailing;
- 512-byte classic and 8192-byte IRCv3 line caps;
- tag escaping;
- casefold `ascii`, `rfc1459`, `rfc1459-strict`;
- ISUPPORT tokens: `PREFIX`, `CHANTYPES`, `CHANMODES`, `CASEMAPPING`, `NICKLEN`, `CHANNELLEN`, `TOPICLEN`, `NETWORK`, `TARGMAX`, `STATUSMSG`, `MONITOR`;
- CTCP ACTION/VERSION/PING; ignore DCC;
- mIRC color/bold/italic/underline/reset → styled runs;
- CAP LS 302 multiline accumulation;
- SASL PLAIN uses existing `std_base64`;
- overlong continuation is discarded, not parsed as a command.

### 6.8 `std_ipp`

Pure codec:

```zig
pub const Attr = struct { group: u8, name: []const u8, value_tag: u8, value: []const u8 };
pub const IppResponse = struct {
    major: u8, minor: u8, status: u16, request_id: u32, attrs: []Attr
};
pub fn ippEncode(out: []u8, operation: u16, request_id: u32, attrs: []const Attr) ?usize;
pub fn ippDecode(src: []const u8, resp: *IppResponse, attrs: []Attr) ?usize;
```

- version, operation/status, request-id;
- groups, delimiter tags, value tags, name/value lengths;
- `1setOf` repeated attributes with zero-length names;
- value tags: integer, boolean, enum, octetString, rangeOfInteger, textWithoutLanguage, nameWithoutLanguage, keyword, uri, charset, naturalLanguage, mimeMediaType;
- `attributes-charset` and `attributes-natural-language` are the first two operation attributes;
- request-id is caller-supplied and must be nonzero; the app/connection layer supplies a strictly increasing value;
- operations: Get-Printer-Attributes, Validate-Job, Print-Job, Create-Job, Send-Document, Get-Job-Attributes, Get-Jobs, Cancel-Job, CUPS-Get-Printers;
- decode consumes the complete response buffer; trailing bytes or truncated groups are rejected;
- decode bounds and unknown-large-value skipping without allocation.

### 6.9 `std_ps`

Level 2 text PostScript:

```zig
pub const PsPage = struct {
    width_pt: u32, height_pt: u32,
    cell_w_pt: u32, cell_h_pt: u32, font_size_pt: u32,
};
pub fn psBegin(page: PsPage, out: []u8) ?usize;
pub fn psText(page: PsPage, x_cells: u32, y_cells: u32, text: []const u8, out: []u8) ?usize;
pub fn psEnd(out: []u8) ?usize;
```

- `psBegin` writes the Level 2 header and selects Courier at `font_size_pt`;
- `psText` writes one `moveto`/`show` line; `x_cells`/`y_cells` are top-left cell coordinates, converted with `cell_w_pt`/`cell_h_pt`; `y` is measured from the top of the page;
- `psEnd` writes `showpage` and the trailer;
- escape `(`, `)`, `\` with a backslash;
- caller buffer; functions append to `out` and return bytes written, or `null` if the buffer is too small;
- byte golden.

### 6.10 `std_pwg`

Minimal PWG Raster encoder:

- 1796-byte page header;
- 8-bit sRGB, one page, 600 dpi;
- RGB row input;
- caller buffer, no hidden heap;
- header writer plus row encoder; never materialize a full page;
- caller supplies page dimensions with a 5100×6600 upper bound;
- golden 2×2 page plus full-page arithmetic/row-count bounds using a single row buffer.

### 6.11 Seed policy

Preferred:

- Start v174.
- Complete all Part A stdlib work.
- Freeze **v175**: 112 std files / 111 `std_*.zig` / 17 re-exports / by-path 94 = 82+11+1; 443 fixture dirs.

Fallback:

- Freeze foundation (107/106/17/89; 438 dirs) as v175.
- Freeze protocol codecs (112/111/17/94; 443 dirs) as v176.

Worst case:

- One compiler-defect contingency rotation: v176 after the preferred v175 freeze; v177 only after the fallback v176 freeze.

No app work before the std surface is frozen. No stdlib changes after app work starts. Each new or changed stdlib module updates its `sf/docs/std_lib/*.md` page in the task that completes it; `std_ui` gets `ui.md` in Task 4, and the five protocol modules get matching pages.

## 7. Part B — apps

### 7.1 App-common

`examples/z98/common/ui_gfx.zig` maps `Cell` tokens to `std_gfx` palette indices and implements `UiBackend`; it is not a stdlib module.

`examples/z98/common/text_fold.zig` implements ASCII display fold, CP1252 clipboard fold, UTF-8 storage, combining-mark drop, and unmapped counting. TLS apps (`z98gem`, `z98irc`, IPPS in `z98print`) call the existing `timeEnsure` before connecting.

`examples/z98/common/pixel_source.zig` provides:

```zig
pub const PixelSource = struct {
    ctx: *void,
    size: fn(*void, *i32, *i32) bool,
    row: fn(*void, i32, []u8) bool, // RGB8
};
```

Implementations: PNM file in the neutral `pixel_source.zig`; GDI screen in a Windows-only `pixel_source_win.zig` PAL that may include Win32 headers. `z98shot` uses both; `z98print` prints files and never captures.

### 7.2 `z98gem`

- address bar, document pane, status bar;
- Gemini transport is `std_tls`/`std_tls_io` plus `std_stream.TlsLineReader`; it is not HTTP;
- TLS + TOFU, first-contact and mismatch modals;
- pin state `pinned/new/CHANGED`;
- text/gemini rendering with headings, lists, quotes, preformat, links;
- keyboard link navigation and `Ctrl+1..9`;
- back/forward, bookmarks, save body;
- status: mime, bytes, pin state, link count.

### 7.3 `z98irc`

- tabs, topic, virtual message pane, nick list, splitter, input, status;
- TLS 1.3, CAP, SASL PLAIN, NICK/USER, join, PING/PONG;
- credentials through `examples/z98/common/cred.zig`; `--set-password`/`--forget`;
- 2000-line scrollback ring with RLE styled runs; 10k messages tolerated;
- nick completion, history, flood token bucket, reconnect/backoff;
- overlong lines discarded; no DCC.

### 7.4 `z98print`

- no-arg full-screen picker; `--printer/--file` CLI;
- both `ipp://` and `ipps://`; TOFU for self-signed IPPS, with fingerprint pinning and CertificateVerify still enforced;
- printer list, data-driven options, Validate-Job, Print-Job, progress, Cancel; the app supplies strictly increasing IPP request IDs per connection;
- text and image files; PostScript is text-only, images negotiate PNG/JPEG/PWG, and an image sent to a PS-only printer is unsupported;
- no capture, no resident spooler;
- exit codes 0 completed, 1 aborted/cancelled, 2 bad args, 3 transport, 4 unsupported format.

### 7.5 `z98shot` / PixelSource

`z98shot` uses the injectable `PixelSource`; GDI screen on Win32, PNM on headless. `z98print` never captures.

### 7.6 Kit and documentation

- Add `z98gem`, `z98irc`, `z98print` to the kit; include `z98shot` if its PixelSource path is exposed.
- Pin v175 (or v176 after a preferred-path compiler contingency, or v176 fallback codecs, or v177 only after the fallback contingency).
- Import gates, Win9x wrappers, Wine evidence, matrix/corpus, docs.
- State plaintext-at-rest for IRC credentials, local Gemini known-host/TOFU pins, and local z98print IPPS pins.
- State live service/hardware status as PENDING.

## 8. Security invariants

- TOFU mismatch is a hard block, never a silent accept.
- TOFU still verifies CertificateVerify/key possession.
- Credentials are never logged; crash text is redacted; the credential-hygiene gate also checks for `cred.installCrashRedaction` in `z98irc` and obvious credential-to-log patterns.
- Overlong IRC lines are discarded, not reinterpreted.
- IPP request IDs are caller-supplied, nonzero, and increase per connection; operation attributes are ordered.
- No hidden heap; all caller buffers and arenas are explicit.
- No app imports Win32 in neutral code; PALs remain isolated.

## 9. Testing

Tier 1 — pure codecs, native Linux, pass/fail:

- `std_ui` token-grid and layout goldens;
- dirty-cell counts and scroll path;
- Gemini header/text/link; IRC parser/casefold/CTCP/mIRC; IPP codec/order/tags; PostScript bytes; PWG header/rows;
- credential redaction grep.

Tier 2 — recorded transport replay, pass/fail:

- TLS handshake and line framing over partial records;
- TOFU mismatch; Gemini redirects; IRC CAP/SASL; IPP job polling and 401; 100-continue.

Tier 3 — live operator evidence:

- real Gemini capsule, Libera, CUPS; Win98; OWC/MSVC. Not gated.

## 10. Risks

- `std_ui` scope creep toward a pixel toolkit.
- TOFU being mistaken for "skip certificate checks".
- Line reader data loss on partial TLS records or exact-multiple overflows.
- Dirty-diff stale colors on theme change.
- IPP attribute ordering/value tags and PWG header errors.
- IRC casefold/overlong handling.
- Seed creep from std changes after app work.
- PWG/PS image conversion scope.

## 11. Deferred

CP437 atlas, context menus, `SetCursor`, Alt chords, drag capture, pixel backend, resident print spooler, Gemini client certificates, IRC CertFP/SASL EXTERNAL, cap/redirect edge extensions beyond fixtures.

## 12. Exit criteria

- `std_ui` headless token grid and layout golden pass; empty-diff frames skip begin/end; dirty frames emit bounded runs.
- `z98gem` fetches a real capsule over TLS with TOFU first-contact/mismatch behavior; links, back/forward, bookmarks work.
- `z98irc` connects with TLS+SASL, joins, survives 10k messages with bounded scrollback, completion, nick list, and reconnect/backoff.
- `z98print` discovers CUPS printers, negotiates a format, validates and prints text and image files to a real device.
- All Part A stdlib gates pass; the actual final seed (v175, v176 preferred contingency or fallback, or v177 fallback contingency) is byte-identical to `sf/src`; no post-freeze stdlib edits.
- Hardware/live service checks remain operator PENDING.
