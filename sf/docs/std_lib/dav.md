> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# DAV — `std_dav`

| | |
|---|---|
| **Modules** | `std_dav` |
| **Layers** | `L5` — pure WebDAV/HTTP protocol client over injected transport |
| **Import (by path)** | `const std_dav = @import("std_dav");` |

## Module overview

`std_dav` is a pure, replayable WebDAV protocol client. It consumes `std_xml`
(streaming multistatus pull parser), `std_http` (`TransportFactory`,
`httpRequestOver`, `ResponseSink`, `RequestSource`, `Header`, `Response`,
`RedirectPolicy`), `std_arena`, and `std_buf`. It never opens sockets, resolves
DNS, terminates TLS, or writes local files; callers inject a
`std_http.TransportFactory` and own every sink and local-write boundary.

Supported methods are the v1 subset: `PROPFIND Depth: 1`, `GET`, `PUT`,
`MKCOL`, `DELETE`, `MOVE`, and `COPY`. `LOCK`/`UNLOCK`, `PROPPATCH`, and
`Depth: infinity` are intentionally out of scope.

The multistatus parser is streaming and fixed-buffer: it keeps one entry and
one propstat staging slot, never the document. `Entry` slices point into
parser-owned fixed buffers and are valid **only during the `emit_fn` callback**
(unless the app copies them into its own arena). `Entry.href` is a normalized
server path preserving the server's percent-encoding; `Entry.name` is display
text; neither is a local filesystem path. Request path arguments
(`path`/`src_path`/`dst_path`) are decoded logical paths, so callers must
percent-decode `Entry.href` before passing it as a path argument (`%` would
otherwise be re-encoded to `%25`; decoding then encoding round-trips the
server href exactly once). Apps sanitize local destinations through
`std_path83.sanitizeFilename` and allocate unique names through
`std_path83.reserveUnique`.

### Security invariant (credentials)

The credential (`Client.auth_value`) is attached only to requests issued to the
original `base_url` host, and only on a scheme at least as strong as every
scheme already used in the redirect chain:

- same host `http -> https` upgrade is allowed and retains `Authorization`;
- same host `https -> http` is refused before any request is issued;
- any host change is refused before any request is issued;
- `http -> http` on the same host is allowed (plain HTTP base is supported);
- once any URL in the chain is `https`, every later redirect target must be
  `https`.

`std_dav` never constructs Basic authentication and never logs credentials;
apps pass the full header value (for example from
`std_http.basicAuthValue`) as `auth_value`. A caller-supplied `Authorization`
header in `getToSink` is ignored; only `Client.auth_value` is emitted. A `401`
response maps to `AuthRequired`; there is no automatic retry.

## Quick start

```zig
const std = @import("std");
const std_dav = @import("std_dav");
const std_http = @import("std_http");

fn onEntry(ctx: *void, e: *const std_dav.Entry) std_dav.DavError!void {
    _ = ctx;
    // e.href / e.name / e.modified / e.etag are valid only during this call.
}

pub fn main() !void {
    var backing: [131072]u8 = undefined;
    var arena = std.arena.init(backing[0..]);
    // factory is supplied by the app (plain/TLS/replay transport).
    var factory = makeFactory();
    var client = try std_dav.clientInit(&arena, "http://host/dav/", auth_value, &factory);
    var sink = std_dav.EntrySink{ .ctx = undefined, .emit_fn = onEntry };
    try std_dav.propfindDepth1(&client, "dir/", &sink);
}
```

## API

### `DavError`

**Signature** — `pub const DavError = error{ OutOfMemory, HttpFailed, BadResponse, RedirectDenied, TooManyEntries, EntryTooLarge, InvalidPath, Conflict, AuthRequired };`

**Semantics**
- `OutOfMemory` — arena/allocation failure.
- `HttpFailed` — transport or non-status HTTP failure from `std_http`
  (connect/DNS/timeout/bad URL/bad header/HTTP framing), except names mapped
  below.
- `BadResponse` — unexpected HTTP status (`403`/`404`/other `4xx`/all `5xx`),
  malformed multistatus/XML, non-multistatus root, missing/empty redirect
  `Location`, or cross-host href.
- `RedirectDenied` — redirect policy refusal (non-followable method, hop cap,
  host change, HTTPS downgrade/latch violation) or `std_http.RedirectDenied`.
- `TooManyEntries` — more than `MAX_ENTRIES` (4096) entries in one
  multistatus response.
- `EntryTooLarge` — an entry href exceeds `MAX_HREF` (2048 bytes) before or
  after normalization/trailing-slash addition.
- `InvalidPath` — remote path/base URL rejected by the path rules.
- `Conflict` — HTTP `409` or `412` (`If-Match` precondition failure).
- `AuthRequired` — HTTP `401`.

There are no `Forbidden`, `NotFound`, `PreconditionFailed`, or `Malformed`
members. `out_head.status` / `out.status` are available to `getToSink` and
`putFromSource` callers for successful responses; other operations signal by
error name.

### Constants

**Signatures**
```zig
pub const MAX_ENTRIES: usize = 4096;
pub const MAX_HREF: usize = 2048;
pub const DAV_REDIRECT: std_http.RedirectPolicy = .{
    .max_hops = 5,
    .https_only = false,
    .allow_host_suffix = "",
    .forward_sensitive_headers = false,
};
pub const NO_FOLLOW: std_http.RedirectPolicy = .{
    .max_hops = 0,
    .https_only = false,
    .allow_host_suffix = "",
    .forward_sensitive_headers = false,
};
```

**Gotchas** — `DAV_REDIRECT.max_hops` is read by `std_dav`'s own redirect loop.
`httpRequestRedirectOver` is never called (it cannot express the HTTPS latch);
each hop opens a transport with `factory.open_fn` and issues one non-following
`std_http.httpRequestOver` exchange.

### `Entry`, `EntrySink`

```zig
pub const Entry = struct {
    href: []const u8,
    name: []const u8,
    is_dir: bool,
    size: u64,
    modified: []const u8,
    etag: []const u8,
};
pub const EntrySink = struct {
    ctx: *void,
    emit_fn: fn (*void, *const Entry) DavError!void,
};
```

- `href` is the normalized server path (`/...`, percent-encoding preserved from
  the server, dot segments removed, trailing slash added for collections).
  Request path arguments are decoded logical paths; pass a percent-decoded
  `href` (relative to `base_url`) to `getToSink`/`move`/`delete`/etc. to avoid
  double-encoding.
- `name` is display text: the `displayname` property if present (trimmed and
  percent-decoded), otherwise the percent-decoded basename of `href`.
- `is_dir` comes from a 2xx `resourcetype/collection`.
- `size` comes from `getcontentlength`; missing or invalid values are `0`.
- `modified` is `getlastmodified` text; `etag` is `getetag` text with quotes
  preserved.
- `emit_fn` errors abort `propfindDepth1` and propagate unchanged (for example
  `Conflict` or `OutOfMemory`). There is no error field on `Entry`.
- Slices are valid only during the callback; `std_dav` reuses its fixed
  parser buffers for the next entry.

### `Entry.href` percent-encoding round-trip is pinned by `stdlib_dav_ops_xmod`
(server `/dav/dir/My%20File.txt` -> decoded logical path `dir/My File.txt` ->
request `/dav/dir/My%20File.txt` encoded once); the same fixture pins transport
`RedirectDenied` propagation.

### `Client`, `clientInit`

```zig
pub const Client = struct {
    arena: *std.arena.Arena,
    base_url: []const u8,
    auth_value: []const u8,
    factory: *std_http.TransportFactory,
};
pub fn clientInit(arena: *std.arena.Arena, base_url: []const u8, auth_value: []const u8, factory: *std_http.TransportFactory) DavError!Client;
```

`base_url` must be an absolute `http://` or `https://` URL with a host;
otherwise `clientInit` returns `InvalidPath`. `auth_value` is the complete
`Authorization` header value (empty means no header). The `Client` borrows
the arena, base URL, auth value, and factory; keep them alive for operations.

### `propfindDepth1`

`pub fn propfindDepth1(c: *Client, path: []const u8, sink: *EntrySink) DavError!void`

Issues `PROPFIND` with `Depth: 1` and streams the 207 multistatus response
into `sink`:

- namespace matching compares URI `DAV:`, never a prefix (default namespace and
  arbitrary prefixes work);
- multiple `propstat` elements are merged; only 2xx `propstat` properties are
  committed, so `propstat` 404 properties remain missing (defaults);
- a `<response>` with a direct non-2xx `<status>` is skipped; a response with a
  missing or empty `<href>` is skipped;
- status text accepts `HTTP/1.1 200 OK`, `HTTP/1.0 200`, and bare `200`;
- absolute `http(s)` and protocol-relative hrefs are checked against the
  original base host (case-insensitive; cross-host is `BadResponse`);
  relative hrefs resolve against the final request URL; absolute paths are
  normalized (dot segments removed); collections get a trailing `/`;
- malformed XML, truncated responses, and non-`multistatus` roots map to
  `BadResponse`; more than 4096 entries maps to `TooManyEntries` (the 4097th
  trips before emission); hrefs over 2048 bytes map to `EntryTooLarge`.

### `getToSink`

`pub fn getToSink(c: *Client, path: []const u8, headers: []const std_http.Header, sink: *std_http.ResponseSink, out_head: *std_http.Response) DavError!void`

Streams a `GET` response body to `sink` using the final successful response
only. Redirect responses and non-2xx error response bodies are discarded
rather than forwarded. Caller headers are passed through (except any
`Authorization`, which is replaced by `Client.auth_value`). Status mapping:
2xx success; 401 `AuthRequired`; 409/412 `Conflict`; other 4xx/5xx
`BadResponse`.

### `putFromSource`

`pub fn putFromSource(c: *Client, path: []const u8, src: *std_http.RequestSource, len: u64, content_type: []const u8, etag: []const u8, out: *std_http.Response) DavError!void`

Streams exactly `len` bytes from `src` as `PUT`. `content_type` is sent when
non-empty; non-empty `etag` is sent as `If-Match` (caller supplies quotes).
`out.status` carries the successful status (`200`/`201`/`204`). `412` maps to
`Conflict`, `401` to `AuthRequired`, other failures per the status map.

### `mkcol`, `delete`

```zig
pub fn mkcol(c: *Client, path: []const u8) DavError!void;
pub fn delete(c: *Client, path: []const u8, if_match: []const u8) DavError!void;
```

`mkcol` issues `MKCOL`. `delete` issues `DELETE` with `If-Match` when
`if_match` is non-empty (`409`/`412` -> `Conflict`).

### `move`, `copy`

```zig
pub fn move(c: *Client, src_path: []const u8, dst_path: []const u8, overwrite: bool) DavError!void;
pub fn copy(c: *Client, src_path: []const u8, dst_path: []const u8, overwrite: bool) DavError!void;
```

Both percent-encode the source path and build `Destination` as an absolute URL
from `base_url` + encoded `dst_path` (single slash join). `Overwrite` is `T`
when `overwrite` is true, `F` otherwise.

## Remote path rules

Remote `path` / `src_path` / `dst_path` arguments are **decoded logical
relative paths under `base_url`** (while `Entry.href` preserves the server's
percent-encoding). `std_dav` rejects rather than sanitizes; any of the following
returns `InvalidPath` before a transport is opened:

- a leading `/` (absolute local path), leading `//`, or a URL scheme
  (`://`);
- a leading `..` or any `..` path segment;
- any backslash `\\`;
- a drive prefix segment (`C:`, `C:/x`, `c:foo`, or `dir/C:x`);
- any byte `< 0x20` or `0x7F`.

Accepted paths are joined to `base_url` with exactly one slash between the
base path and the path, and every segment byte outside URL-unreserved
characters is percent-encoded with uppercase hex (`%` -> `%25`, space ->
`%20`, UTF-8 bytes -> `%XX`). `Destination` uses the same encoding and join.
Hrefs received from the server are never written to disk; hostile hrefs such
as `../../AUTOEXEC.BAT` normalize for display/href only, and the app-side
`std_path83.sanitizeFilename`/`reserveUnique` boundary decides local names.

## Redirect loop

`GET`, `HEAD` (followable in the loop), and `PROPFIND` follow
`301`/`302`/`303`/`307`/`308`:

1. issue one exchange via `factory.open_fn` + non-following `httpRequestOver`;
2. a non-redirect status returns;
3. any other method (`PUT`/`DELETE`/`MKCOL`/`MOVE`/`COPY`) returns
   `RedirectDenied`;
4. `hops += 1`; `hops > 5` returns `RedirectDenied`;
5. missing/empty `Location` returns `BadResponse`; otherwise resolve against
   the current URL (absolute, protocol-relative, absolute path, relative, or
   query-only);
6. target host must equal the original base host case-insensitively (port may
   change), else `RedirectDenied`;
7. `https -> http` and any downgrade after an HTTPS hop are refused before the
   request, else `RedirectDenied`;
8. `303` switches to body-less `GET`; `301`/`302`/`307`/`308` preserve the
   method;
9. headers are rebuilt on every hop from `Client.auth_value` and the loop
   continues.

## Memory / ownership

- Multistatus parsing uses fixed parser buffers and emits entries one at a
  time; the 1000-entry fixture keeps the resident arena allocation (including
  `std_http`'s fixed 32 KiB stream buffer) at or below 64 KiB.
- `std_dav` allocates its workspace (request URL, header list, transport
  buffers owned by `std_http`) from `Client.arena`; use a scratch arena and
  reset it between logical operations if many sequential requests are issued.
- Returned `Entry` slices and `out_head.headers` are transient/arena-owned as
  documented; `std_dav` performs no file or network I/O itself.

## Conformance, fuzz, and perf gates (S10 freeze)

- **CI mandatory fixtures:** pinned `repro/mi_matrix/stdlib_dav_*_xmod/` dirs
  (propfind/ops/redirect/perf) with locally authored README provenance; no
  external litmus suite files are vendored.
- **Fuzz/perf entry points:** `scripts/stdlib/p5m5_fuzz.sh dav` (10000 seeds
  under `-fsafe` over recorded in-memory transport responses/paths) and
  `scripts/stdlib/p5m5_perf.sh dav` (`dav_propfind_ms` <= 300 ms,
  `dav_listing_bytes` <= 65536 bytes).
- **Operator hook:** `scripts/stdlib/run_external_conformance.sh litmus`
  (`Z98_LITMUS_DIR`, or `Z98_LITMUS_URL` fallback; DIR wins). Missing corpus
  prints `SKIP litmus: corpus not present` exit 0; present failing exits 1;
  CI treats SKIP as report-only, operator gate requires it present/passing.
- **Supplemental:** `repro/p5m5/dav/README.md` and
  `repro/p5m5/fuzz/dav/`.

## Module fixtures

- `repro/mi_matrix/stdlib_dav_propfind_xmod` — 207/multistatus, prefixes,
  propstat merge/404, non-2xx response skip, status forms, href variants,
  cross-host, caps, emit-abort, malformed.
- `repro/mi_matrix/stdlib_dav_ops_xmod` — GET/PUT/MKCOL/DELETE/MOVE/COPY,
  auth/path/encoding/status map, invalid paths, local `std_path83` boundary.
- `repro/mi_matrix/stdlib_dav_redirect_xmod` — redirect follow/cap/host/https
  latch/303/auth rebuild/non-followable denial.
- `repro/mi_matrix/stdlib_dav_perf_xmod` — 1000-entry streaming <=300 ms and
  resident <=64 KiB.
