# Z98 P5-M3 — Codecs and Pixels Design

**Status:** Approved; implementation through Task 11c complete. Task 11d/12 amended 2026-12-07.
**Date:** 2026-12-06
**Milestone:** P5-M3 (P4 viewer/codecs + P6 wallpaper)
**Primary target:** Windows 98SE/ME, PE32, no-CRT, Z98 -> C89
**Predecessors:** M1 trusted base and M2 bytes-in/out are closed for code; seed
v161 is current. Real Win98 z98res/tray evidence remains PENDING.
**Source material:** `examples/P5-M3.txt`, the P5 umbrella design/plan, and the
M1/M2 implementation experience.

This document is self-contained. It supersedes the umbrella's provisional M3
module list where they differ:

- No `std_inflate`; extend existing `std_deflate`.
- No public `std_font8x16`; fold the verified 8x16 font into `std_image`.
- Add `std_json`, `std_gif`, `std_tga`, `std_pnm` as required.
- Add BMP **read** by extending `std_bmp`.
- Reuse `std_gfx_px` viewer presentation; no new pixel API.
- Reuse `std_tls`/`std_tls_io`/`std_http`/`std_rootca`/`std_time_sync`; no new
  HTTPS module.

## 1. Intent

M3 is the image milestone. It must deliver a credible Win98 image pipeline:

1. Fetch or read an image from a local collection.
2. Decode PNG, JPEG, GIF, BMP, TGA, or PNM.
3. Fit/crop and resize it to the actual screen size.
4. Add a deterministic calendar/credit watermark.
5. Write a screen-sized 24-bit BMP.
6. Set it as the Win98 wallpaper without depending on Windows stretch or web
   image decoding.
7. Work offline from a five-image encoded cache.

M3 also delivers a minimal foreground viewer and an optional ZIP extractor.
It does not deliver the P7 TLS/PQ work, the P8 uploader, or the M2 file-drop
server.

## 2. Goals

- Correct at 640x480, 800x600, 1024x768, 1280x1024, and 1600x1200.
- 1024x768 is the P4 acceptance case; P2/300 numbers are stretch targets.
- Decode and compose entirely inside caller-owned arenas; codecs never allocate
  hidden heap. M3 apps may back stage arenas with `std_gpa` (see §6).
- Deterministic codec results on Linux native C89 KATs.
- Win32 integration is evidence under Wine; real Win98 is authoritative.
- One stdlib freeze plus authorized reopen rotations (current v165), then all
  M3 apps.
- One M3 hardware kit with clear, Win9x-safe entry points.
- Update `STD_README.MD` and seed records after the stdlib freeze, before apps.

## 3. Non-goals and clean rejects

| Out of scope | Behavior |
|---|---|
| Progressive JPEG (SOF2) | clean `Unsupported` |
| Interlaced PNG (Adam7) | clean `Unsupported` |
| ZIP64 | clean `Unsupported` |
| RLE4/RLE8 BMP input | clean `Unsupported` |
| BI_BITFIELDS / 16-bit BMP input | clean `Unsupported` |
| WebP, AVIF, HEIC, JPEG XL | clean reject with conversion guidance |
| Animated GIF/WebP | first frame only |
| Multi-monitor spanning | primary monitor only |
| SFTP | not implemented; static HTTPS JSON manifest is the protocol |
| Zoom in viewer | removed by operator decision; open/fit/save/Esc only |
| Palette/8bpp viewer mode | 16bpp 565 or GDI DIB fallback only |
| Threads | none; z98res timer drives resident work |

## 4. Approaches considered

### A. Reuse-first, adapt existing modules, add only missing codecs (chosen)

Reuse `std_deflate` for DEFLATE/zlib; extend it for gzip and expose Adler-32.
Reuse `std_bmp` writer and add reader. Reuse `std_gfx_px`, `std_gdi_capture`,
`std_http`, `std_tls_io`, `std_rootca`, `std_time_sync`, `std_state`,
`std_path83`, `std_shell`, `std_resident`. Add only the missing shared image,
JSON, ZIP, and codec modules.

Trade-off: `std_deflate` and `std_bmp` grow; codec dependencies stay explicit.
Benefit: no duplicate inflater, no duplicate font module, no cross-example
asset import, smaller seed growth.

### B. New wrapper modules per umbrella list

Create `std_inflate` and `std_font8x16` alongside existing `std_deflate` and
the example font. Rejected: duplicates proven code and data, adds two modules,
and creates an asset-ownership problem the operator explicitly rejected.

### C. App-local codecs and JSON

Keep codecs inside `z98view`/`z98wall`. Rejected: prevents reuse by `z98zip`,
makes deterministic tests harder, and contradicts the stdlib-first mechanism
policy.

## 5. Architecture and module ownership

```text
stdlib
  std_deflate      DEFLATE/zlib (existing) + gzip + public Adler-32
  std_zip          central directory, stored/deflate, CRC verify
  std_png          PNG decoder (RGBA8 canonical)
  std_pngenc       PNG encoder, stored DEFLATE blocks
  std_jpeg         baseline JPEG decoder (RGBA8 canonical)
  std_gif          GIF87a/89a first-frame decoder (RGBA8)
  std_tga          TGA decoder (RGBA8)
  std_pnm          P5/P6 PNM decoder (RGBA8)
  std_image        RGBA8 Image, resize/fit/blend/rotate, private 8x16 font
  std_bmp          writer (existing) + uncompressed BI_RGB reader
  std_gdi_capture  screen capture (existing) + public screen metrics
  std_shell        shell helpers (existing) + wallpaper setter
  std_gfx_px       viewer surface/present (existing)
  std_http         HTTP transport (existing)
  std_tls_io       TLS transport (existing)
  std_rootca       root trust (existing)
  std_time_sync    clock gate (existing)

apps
  z98view.exe      minimal PNG/JPEG/GIF/BMP/TGA/PNM viewer
  z98wall.exe      --once / --resident / --folder wallpaper pipeline
  z98zip.exe       optional ZIP list/extract
```

Boundary rules:

- Stdlib owns parsing, filters, Huffman/IDCT, LZW, color conversion, resize,
  blend, font data, and BMP byte emission.
- Apps own source selection, adapters, cache policy, watermark placement,
  viewer window policy, tray text, and wallpaper style policy.
- Codec modules import `std_image`; `std_image` must **not** import codecs.
  Magic sniffing and format dispatch live in the apps or in a small app-local
  dispatch helper.
- No app imports assets from another app. The 8x16 font data moves into
  `std_image` with its public-domain provenance; apps do not import
  `examples/z98/undersanded/font8x16.zig`.
- No new compiler feature is authorized. If implementation needs one, STOP and
  reopen a compiler plan.

## 6. Shared image model

Canonical decoded image: **RGBA8**, top-down, tightly packed rows.

```zig
pub const RGB8: u8 = 0;
pub const RGBA8: u8 = 1;

pub const Image = struct {
    w: i32,
    h: i32,
    stride: usize,   // w * 4 for RGBA8
    pixels: []u8,    // w*h*4
    fmt: u8,         // RGBA8 in M3 decoders
};
```

- All decoders produce RGBA8. RGB sources expand alpha to 255.
- Alpha is carried through resize/blend; wallpaper output drops alpha to 24-bit
  BMP by writing BGR.
- `max_pixels = 4_000_000`. Larger images fail with `TooLarge`. M3 apps pass
  `max_pixels = 2_000_000` (covers 1600x1200) to bound app memory; the library
  cap remains 4M for fixtures.
- M3 apps use three stage arenas: `source` (encoded bytes, <=10,000,000 B),
  `image` (decoded RGBA8), and `scratch` (codec/fit intermediates). `source`
  is released after decode; `scratch` is reset after each codec/fit call;
  `image` is released after compose/present. `gpaAlloc`/`gpaFree` back the
  stages; codecs still receive caller-owned arenas and allocate no hidden heap.
- The M3 app image-pipeline budget is 24,000,000 B live bytes: source +
  decoded image + scratch/one fit intermediate. It excludes the existing
  `std_gfx_px` 565 surface (<=3.84 MB at 1600x1200), stack, and code. At
  2,000,000 pixels: 8 MB decoded + 8 MB composed + 8 MB fit scratch = 24 MB;
  at 1600x1200: 3 x 7.68 MB = 23.04 MB. JPEG 4:4:4 planes are typically
  <=6 MB and 4:2:0 planes <=3 MB in `scratch`; near-cap 4:4:4 MCU padding can
  exceed 6 MB. The 8 MB fit scratch covers 1600x1200 and common 2M aspect
  ratios; a 2000x1000 -> 1600x1200 fit needs a ~9.6 MB horizontal intermediate
  and returns `OutOfMemory`. These edge limits are documented by the apps.
  An encoded source larger than 10,000,000 B is rejected by the apps as
  `image too large`.
- Row buffers are at most `16 KiB` for PNG/GIF. PNG enforces `rowbytes = ceil(w * bits_pp / 8) <= 16384` (wider -> `TooLarge`) and keeps a separate 32 KiB DEFLATE history window; GIF enforces its source index row `w <= 16384` (wider -> `TooLarge`). JPEG MCU buffers are separate.
- Pixel arithmetic uses `i32` to avoid `-fsafe` `u8` overflow traps.

## 7. Stdlib contracts

### 7.1 `std_deflate` (adapt)

Keep existing `inflateRaw`/`inflateZlib` signatures. Add:

```zig
pub fn inflateGzip(src: []const u8, dst: []u8, used: *usize) !u32;
pub fn adler32(b: []const u8) u32;

pub const InflateSource = struct { state: *void, read_fn: fn (*void, []u8) !usize };
pub const InflateSink = struct { state: *void, write_fn: fn (*void, []const u8) !void };
pub fn inflateZlibStream(src: InflateSource, sink: InflateSink) !u32;
```

- `inflateGzip`: RFC 1952 header (FEXTRA/FNAME/FCOMMENT/FHCRC skipped), CRC32
  and ISIZE verification; reject malformed wrapper.
- `adler32`: expose the existing verified implementation for `std_pngenc`.
- `inflateZlibStream`: streaming RFC 1950 inflater used by `std_png`. The source
  yields zlib bytes (PNG IDAT payloads, skipping chunk framing) and the sink
  receives decompressed bytes in order; Adler-32 is verified. It keeps only a
  32 KiB LZ77 history window plus small I/O buffers, so no full decompressed or
  IDAT buffer is required. (Operator amendment 2026-12-06.)
- No `std_inflate` module.

### 7.2 `std_zip`

```zig
pub const ZipError = error{ BadArchive, BadEntry, Unsupported, CrcMismatch, TooLarge, OutOfMemory };
pub const Entry = struct { name: []const u8, method: u16, crc32: u32, compressed: u32, uncompressed: u32, local_offset: u32 };
pub fn list(src: []const u8, arena: *Arena) ZipError![]Entry;
pub fn extract(src: []const u8, entry: Entry, dst: []u8) ZipError!usize;
```

- PKZIP central directory; comment <= 65535; local-header cross-check.
- Methods 0 (stored) and 8 (deflate) only.
- CRC-32 via `std_crypto.crc32`.
- Data descriptor (bit 3) supported.
- ZIP64 and encryption cleanly `Unsupported`.

### 7.3 `std_png`

```zig
pub const PngError = error{ BadSignature, BadChunk, BadCrc, Unsupported, TooLarge, OutOfMemory };
pub fn decode(src: []const u8, arena: *Arena, max_pixels: i32) PngError!Image;
```

- Color types 0/2/3/4/6; bit depths 1/2/4/8 for gray/palette, 8 for
  truecolor/RGBA; 16-bit uses high byte.
- Five filters, row streaming with one previous row; Paeth required.
- Row streaming uses `std_deflate.inflateZlibStream`; `rowbytes <= 16384`
  (wider -> `TooLarge`); only the output image plus the 32 KiB window is buffered.
- `tRNS` palette/key support.
- Adam7 `Unsupported`.
- Palette bounds, CRC over type+data, IDAT concatenation, exact stride.
- Output RGBA8.

### 7.4 `std_pngenc`

```zig
pub const PngEncodeError = error{ TooLarge, OutputFull, OutOfMemory };
pub fn encode(img: Image, out: []u8) PngEncodeError!usize;
```

- PNG color type 6 (RGBA8) only.
- DEFLATE stored blocks (no compressor); zlib header + Adler-32 from
  `std_deflate.adler32`.
- Deterministic chunk order; CRC table via `std_crypto.crc32`.
- Caller supplies output buffer; no hidden allocation.

### 7.5 `std_jpeg`

```zig
pub const JpegError = error{ BadHeader, BadHuffman, BadCoefficient, Unsupported, TooLarge, OutOfMemory };
pub fn decode(src: []const u8, arena: *Arena, scratch: *Arena, max_pixels: i32) JpegError!Image;
```

- Baseline SOF0; SOF1 accepted if trivial; progressive/arithmetic rejected.
- Huffman lookahead, AAN IDCT with dequant folding, merged upsample + color.
- Grayscale, 4:4:4, 4:2:2, 4:2:0; restart markers; Adobe APP14 transform.
- EXIF orientation 1-8 parsed and applied while writing the final image; no
  extra full RGBA copy. `scratch` holds component planes and MCU/row buffers;
  the caller may reset it after return.
- Output RGBA8.

### 7.6 `std_gif`

```zig
pub const GifError = error{ BadHeader, BadLzw, BadTable, Unsupported, TooLarge, OutOfMemory };
pub fn decode(src: []const u8, arena: *Arena, max_pixels: i32) GifError!Image;
```

- GIF87a/89a; first frame only.
- LZW with KwKwK, clear at/without 4096, code-width boundary, sub-block spanning.
- Interlace 4-pass row mapping; GCT/LCT; GCE transparency.
- Source index row `w <= 16384` (wider -> `TooLarge`); decode row-wise.
- A first frame smaller than the logical screen fills uncovered pixels with
  the GCT background colour (alpha 255), or transparent black (0,0,0,0) when
  no GCT is present.
- Output RGBA8.

### 7.7 `std_tga` and `std_pnm`

```zig
pub const TgaError = error{ BadHeader, Unsupported, TooLarge, OutOfMemory };
pub fn decode(src: []const u8, arena: *Arena, max_pixels: i32) TgaError!Image;

pub const PnmError = error{ BadHeader, Unsupported, TooLarge, OutOfMemory };
pub fn decode(src: []const u8, arena: *Arena, max_pixels: i32) PnmError!Image;
```

- TGA: types 1/2/3 and RLE 9/10/11; 8/16/24/32-bit; origin bit both ways;
  BGR/BGRA/5551 to RGBA8; skip TGA 2.0 footer.
- PNM: P5/P6 with maxval <=255; comments in header; ASCII forms cleanly
  `Unsupported` in M3.

### 7.8 `std_image`

```zig
pub const ImageError = error{ InvalidSize, TooLarge, OutOfMemory };
pub fn boxDownscale(src: Image, dw: i32, dh: i32, arena: *Arena) ImageError!Image;
pub fn bilinearUpscale(src: Image, dw: i32, dh: i32, arena: *Arena) ImageError!Image;
pub fn fitCrop(src: Image, dw: i32, dh: i32, mode: u8, arena: *Arena, scratch: *Arena) ImageError!Image;
pub fn blendOver(dst: []u8, src: []const u8, w: i32, h: i32) void;
pub fn rotate90(src: Image, dir: u8, arena: *Arena) ImageError!Image;
pub fn flipH(src: Image, arena: *Arena) ImageError!Image;
pub fn flipV(src: Image, arena: *Arena) ImageError!Image;
pub fn drawText8x16(dst: []u8, w: i32, h: i32, stride: usize, x: i32, y: i32,
    text: []const u8, scale: i32, rgb: u32, alpha: u8) void;
pub const SniffFormat = enum(u8) { png, jpeg, gif, bmp, tga, pnm, unsupported, unknown };
pub fn sniff(src: []const u8) SniffFormat;
```

- Known unsupported magic tags (WebP `RIFF....WEBP`, AVIF/HEIC ISO-BMFF
  `ftyp` brands, JPEG XL codestream/container) return `unsupported`.
- Unrecognized, truncated, or unreadable input returns `unknown`; apps report
  `unsupported format; convert to PNG/JPEG/GIF/BMP/TGA/PNM` or
  `unreadable image`, respectively.

- `fitCrop` modes: `FIT=0` letterbox, `FILL=1` crop, `STRETCH=2` documented
  but not used for wallpaper. It writes the final image to `arena`; `scratch`
  holds at most one full-size intermediate. It must not allocate boxH + boxV +
  output simultaneously. Public `boxDownscale`/`bilinearUpscale` signatures
  stay unchanged.
- Box downscale two-pass; bilinear 16.16; exact Porter-Duff divide-by-255.
- Private 8x16 font table copied from the verified public-domain IBM VGA font
  with provenance; ASCII 32-126. No public font module.
- `drawText8x16` clips; `scale` >= 1; fractional anchor policy is app-side.
- `sniff` only reports format; dispatch lives in apps.

### 7.9 `std_bmp` (adapt)

Keep the existing writer. Add:

```zig
pub const BmpReadError = error{ BadHeader, Unsupported, TooLarge, OutOfMemory };
pub fn read(src: []const u8, arena: *Arena, max_pixels: i32) BmpReadError!Image;
```

- Uncompressed `BI_RGB`, 1/4/8/24/32 bpp; bottom-up and top-down.
- 32-bit treated as BGRX; alpha 255.
- Palette validation for 1/4/8.
- RLE4/RLE8, BI_BITFIELDS, compressed, malformed sizes -> `Unsupported`/`BadHeader`.
- Output RGBA8.

### 7.10 `std_gdi_capture` (adapt)

Add:

```zig
pub const ScreenMetrics = struct { width: i32, height: i32 };
pub fn screenMetrics() CapError!ScreenMetrics;
```

- `GetSystemMetrics(SM_CXSCREEN/SM_CYSCREEN)` only; `GetSystemMetrics` is
  already local to `std_gdi_capture.zig`.
- No `GetDeviceCaps`, no `GetDC`/`ReleaseDC`, no full-screen capture for
  metrics. Wallpaper sizing needs only width/height.

### 7.11 `std_shell` (adapt)

Add:

```zig
pub fn setWallpaper(path: []const u8) ShellError!void;
```

- `SystemParametersInfoA(SPI_SETDESKWALLPAPER, 0, path, SPIF_UPDATEINIFILE | SPIF_SENDWININICHANGE)`.
- `SystemParametersInfoA` is a unique local declaration in
  `std_shell_pal.zig`; no new shared Win32 binding owner is created.
- Set `HKCU\Control Panel\Desktop` `TileWallpaper=0`, `WallpaperStyle=0`.
- App supplies a screen-sized BMP path; no stretch dependency.

### 7.12 `std_json`

```zig
pub const JsonError = error{ BadSyntax, TooDeep, TooManyNodes, Unsupported, OutOfMemory, OutputFull };
pub const JsonEvent = union(enum) {
    object_begin, object_end, array_begin, array_end,
    key: []const u8, string: []const u8, number: []const u8,
    boolean: bool, null_value, done,
};
pub const Parser = struct { /* source, index, depth, nodes */ };
pub fn init(src: []const u8) Parser;
pub fn next(p: *Parser, arena: *Arena) JsonError!JsonEvent;
```

- Iterative state machine; no recursion; fixed depth cap 64; fixed node cap
  100_000; no global 1 MiB buffer. Exceeding either returns
  `TooDeep`/`TooManyNodes` before any further allocation.
- Strings: slices into input when unescaped; arena copy when escapes are
  present. UTF-8 validation delegated to `std_utf8` where needed.
- Numbers: returned as source slice; app parses exact fields it needs.
- Manifest parsing uses `key`/`string`/`number` events only.

## 8. App contracts

### 8.1 `z98view.exe`

```text
z98view.exe image.png
z98view.exe image.jpg --fit
z98view.exe image.png --save out.bmp
```

- Minimal per operator decision: open, fit, save BMP, Esc. No zoom.
- Dispatch by `std_image.sniff`; decode PNG/JPEG/GIF/BMP/TGA/PNM.
- Before decode, print `Opening <FORMAT> image...` (uppercase format from
  sniff; `Opening image...` when unknown).
- `unsupported` -> `unsupported format; convert to PNG/JPEG/GIF/BMP/TGA/PNM`.
- Decoder `Unsupported` (interlaced PNG, progressive JPEG, etc.) ->
  `unsupported image feature; convert to a basic non-interlaced PNG, JPEG, or
  BMP`.
- `unknown` or decoder `BadHeader` -> `unreadable image`.
- Adam7 interlaced PNG is unsupported; the app reports the clearer message and
  does not convert the file. Document the limit in README/WIN98/cookbook.
- Present through existing `std_gfx_px`; GDI DIB fallback if DD not usable.
- Window sized to `min(image, work area)` up to 1600x1200 via the seed-v164
  variable-size `std_gfx_px` windowed open (memory mode and `gfxPxAttach` stay
  at 640x480; GDI present is banded through a ~200 KiB buffer); no tray/timers.
  If `SPI_GETWORKAREA` fails, fall back to `screenMetrics` and document the
  full-screen fallback.
- Decode with `max_pixels = 2_000_000`; `TooLarge` or encoded source
  >10,000,000 B -> `image too large`; allocator failure -> `out of memory`.
- Use three GPA-backed stage arenas (`source` 10,000,000 B, `image`
  8,000,000 B, `scratch` up to 8,000,000 B), releasing/resetting each at
  stage boundaries. The image-pipeline live budget is 24,000,000 B; no 40 MiB
  static BSS.
- Tests use six committed tiny per-format fixtures, a documented
  `z98view --esc-test` hook, a 2,000,001-pixel `TooLarge` case, and a host
  fit-budget test asserting <=24,000,000 B live. Wine pixels are evidence only.

### 8.2 `z98wall.exe`

```text
z98wall.exe --once C:\PICS\IMG.JPG
z98wall.exe --resident
z98wall.exe --folder C:\PICS
```

- `--once`: choose collection/cache/source, decode, fit/fill to screen, watermark,
  write `wall.bmp` at exactly screen size, set wallpaper, exit. Task 13 requires
  the explicit local image path shown above as the local override; Task 14 keeps
  it and adds `--folder`/config source selection.
- `--resident`: one `std_resident` task; hourly timer; hosted by z98res.
- `--folder`: scan local collection, no network.
- Config: `wall.ini` INI keys `mode=folder|collection|fetch`, `folder=`,
  `collection=COLLECT`, `keep=5` (clamp 1..50), `manifest_url=`,
  `source=static|custom|nasa|wikimedia` (default static), `api_key=` (default
  `DEMO_KEY`), `credit=` (default empty). Missing file -> defaults; unknown keys ignored. `--folder PATH`
  selects folder mode; `--once IMAGE` remains the local override. Task 14 parses
  `fetch` but, without its Task 15 adapter, logs unsupported and keeps the last
  wallpaper.
- Offline: rotate collection; if empty, keep last good BMP; never blank.
- Unsupported/unreadable source: skip it, keep the last wallpaper, and log the
  generic `unsupported format` or `unreadable image` reason.
- Calendar overlay: top-right; scale 1x for screen width <=800, 2x for width
  >800; margin `max(8,w/64)`. Month/year title, weekday header `S M T W T F S`,
  7-column grid, 6 rows, correct first weekday, days 1..30/31. Today gets a
  filled white disc with a transparent day number (background restored through
  the glyph). Optional `credit=` under the calendar, right-aligned; default
  empty. Use local `GetLocalTime` (local declaration; add `GetLocalTime` to the
  9x import whitelist); no compile-time date/credit strings.
- Interlaced PNG is unsupported for wallpaper sources; skip it and keep the
  last wallpaper, with the clearer unsupported-feature message and the
  documented conversion note.
- Cache: `COLLECT\MANIFEST.INI` INI: `version=1`, `next=0`, `keep=5`, then
  `[0]`..`[keep-1]` sections with `id`, `file`, `crc`, `fetched`, `title`,
  `credit`. `fetched` is an opaque monotonic integer (Task 14 counter; Task 15
  may use `YYYYMMDDHHMMSS`). Evict smallest `fetched`, tie -> lowest slot.
  Duplicate `id` rejected; CRC mismatch/truncated slot skipped; corrupt/
  truncated manifest keeps the last wallpaper. Encoded originals only; slot
  files are `IMG000.*`..; M1 `std_state` CRC/rollback where practical.
- Decode with `max_pixels = 2_000_000`; `TooLarge` or encoded source
  >10,000,000 B -> skip source, keep last wallpaper. Stage source/decode,
  compose, and BMP with the same three GPA-backed stage arenas and the
  24,000,000 B live budget; reset/release each stage so source + screen + BMP
  do not coexist.
- Limits: the 8,000,000 B fit scratch covers 1600x1200 and common 2M fits.
  Extreme aspect (e.g. 2000x1000 -> 1600x1200, ~9.6 MB horizontal intermediate)
  and near-cap 4:4:4 JPEG scratch padding return `out of memory`; the app exits
  before `setWallpaper`, so the previous wallpaper remains. Documented in the
  app README/WIN98.

### 8.3 Fetch adapters (app-side)

- Static/custom manifest JSON: `{"images":[{"id":"...","url":"https://...",
  "title":"...","credit":"..."}]}`. `id` and `url` required; `title`/`credit`
  optional; unknown fields ignored; invalid/truncated -> keep last wallpaper.
  `source=custom` uses the same schema at `manifest_url`; `source=static` uses
  `manifest_url` (or the configured default).
- NASA APOD: `https://api.nasa.gov/planetary/apod?api_key=<api_key>` (default
  `DEMO_KEY`) or `manifest_url` override; `date` -> id, `url`/`hdurl` -> url,
  `title` -> title, `copyright` -> credit; skip `media_type != image`.
- Wikimedia featured: `https://api.wikimedia.org/feed/v1/wikipedia/en/featured/
  YYYY/MM/DD` or `manifest_url` override; image object -> url/title/credit.
- Custom: direct `manifest_url` using the static schema.
- HTTPS transport: `std_http.HttpTransport` over `std_tls_io`; trust from
  `std_rootca`; clock from `std_time_sync`; no new TLS/HTTP module. Tests use a
  mock transport; no live network.
- `If-Modified-Since`/304; backoff 1h -> 3h -> 6h -> 12h cap held in memory for
  Task 16; no new persistent schema. User-Agent `Z98Wall/1.0`. Downloaded
  source cap 10,000,000 B; CRC via cache; over-cap/invalid -> keep last
  wallpaper.

### 8.4 `z98zip.exe` (optional)

```text
z98zip.exe list archive.zip
z98zip.exe extract archive.zip outdir
```

- Uses `std_zip`; optional; not required for M3 exit demo.

### 8.5 Resident integration

- `z98wall --resident` is hosted by z98res or a Wine/self-test harness.
- Real z98res/tray hardware remains PENDING from M2; do not claim it.
- No threads; timer-driven synchronous decode.

## 9. Build, seed, and count policy

- M3 starts from seed v161: fixed point `1a42993a219f5f402bd906503ba814d5`,
  88 std files / 87 `std_*.zig` / by-path 70.
- During stdlib work: focused fixtures only.
- After the last stdlib change: run the full stdlib gate once, rotate the seed,
  verify archive/zip/manifest and byte identity, then build apps. The freeze
  was rotated v162, then v164 for variable-size pixels; the codec scratch/fit
  reopen rotated v165; the D33 parameter-shadowing workaround rotates **v166**.
- New modules: `std_json`, `std_image`, `std_zip`, `std_png`, `std_pngenc`,
  `std_jpeg`, `std_gif`, `std_tga`, `std_pnm` (9). M4 consumes this `std_json`
  and must not create a second JSON module.
- v166 retains the v162 inventory: **97 std files / 96 `std_*.zig` / by-path
  79** = 67 public/core + 11 PAL + 1 data.
- Fixed point MUST remain `1a42993a...` unless a compiler source change is
  separately authorized; stdlib additions do not change the compiler binary.
- After the freeze, update `STD_README.MD` to the current seed (v165) and the
  new module inventory, plus `README.md`, `docs/sf/QUICK_REF.md`,
  `release/seed/CHANGELOG.md`, and current-count comments. Historical counts
  stay historical.
- No app changes stdlib. If an app finds a stdlib defect, reopen the stdlib
  phase, rerun focused + full gate, and rotate a new seed.

## 10. Testing and evidence

Deterministic gates:

- Inflate: RFC 1951/1950/1952 vectors; stored/fixed/dynamic; bad distance,
  length, wrapper checks; gzip checksums.
- ZIP: stored/deflate, descriptors, CRC mismatch, ZIP64 reject.
- PNG: PngSuite baseline, five filters, color types, tRNS, 16-bit high byte,
  Adam7 reject.
- JPEG: IJG/ITU baseline, 4:4:4/4:2:2/4:2:0, restarts, APP14, EXIF, progressive
  reject.
- GIF: KwKwK, clear/no-clear at 4096, code-width boundaries, interlace,
  transparency.
- TGA/PNM: RLE/TGA origins, P5/P6, comments, maxval boundaries.
- BMP read: 1/4/8/24/32, top/bottom, palette, rejects.
- Image: box/bilinear/fit/fill/blend/rotate/font goldens.
- Resolution matrix: 640x480, 800x600, 1024x768, 1280x1024, 1600x1200 exact BMP
  dimensions; watermark fractional anchors. Committed native
  `z98wall/tests/compose_test.zig` owns all five sizes.
- Manifest/cache: new/duplicate id, 304, bad CRC, truncated JSON, offline rotate,
  empty collection keeps last BMP.
- Caps: 4M pixels exact accept/reject boundary for `std_image`, `std_bmp.read`,
  PNG, JPEG, GIF, TGA, and PNM; `-fsafe` no OOB; boundary lengths.
- Unsupported/unreadable: WebP/AVIF/HEIC/JXL magic -> `unsupported`; truncated
  and unknown magic -> `unknown`; app guidance text tested.
- Win32: Wine GDI/DIB/SPI smoke; import gate; real Win98 operator.

Golden policy:

- Small generated goldens committed; PngSuite/IJG/GIF corpora and external
  oracles are host-only and never committed.
- Record tool/version/commands in
  `sf/docs/tech_docs/14_p5_tool_suite.md` and M3 notes.
- Wine pixels are evidence, not byte gates.

## 11. Win9x and build constraints

- PE32, no-CRT; no MSVCRT; no static DDRAW.
- Required imports include KERNEL32/USER32/GDI32/SHELL32/ADVAPI32/WSOCK32;
  DDraw dynamic.
- `SystemParametersInfoA`, `GetSystemMetrics`, `CreateDIBSection`,
  `GetDC`/`ReleaseDC`, `StretchDIBits`, registry calls must be in the exact
  9x whitelist. No `GetDeviceCaps` addition.
- Wallpaper output BMP bottom-up, 24bpp, 4-byte row padding; `TileWallpaper=0`,
  `WallpaperStyle=0`.
- Screen size queried, never assumed; 1024x768 primary acceptance.
- `Z98_CDECL`/`Z98_STDCALL` rules from F1 apply; no prefix `Z98_STDCALL int`.
- C89 syntax; `long long`/`LL`/`ULL` only where permitted by toolchain; prefer
  i32 pixel math. OWC/MSVC compatibility is a gate; no compiler assumptions.
- Wrapper policy from M2: no `cd /d "%~dp0"` on Win9x; run from the app directory
  or use a Win9x-safe guard; use compiler-generated scripts as the compile step.

## 12. Preflight (mandatory before implementation)

Before any M3 code, a dedicated preflight task must verify:

1. Seed v161 builds in `/tmp/p5m3_work`; fixed point, 88/87/70 counts, and
   archive/zip/manifest md5s match.
2. `std_deflate`, `std_bmp`, `std_gfx_px`, `std_gdi_capture`, `std_http`,
   `std_tls_io`, `std_rootca`, `std_time_sync`, `std_shell`, `std_state` have
   the exact surfaces the plan uses.
3. `std_json`, `std_image`, `std_zip`, `std_png`, `std_pngenc`, `std_jpeg`,
   `std_gif`, `std_tga`, `std_pnm` names are free.
4. The 8x16 font data can be embedded in `std_image` from the verified
   public-domain source without an app-to-app asset import.
5. Z98 can express the event parser, RGBA8 struct, resize math, and codec
   tables without a compiler change.
6. C89/minGW/OWC/MSVC probe compile a representative codec TU (fixed arrays,
   fn pointers, `Z98_CDECL`, no unsupported C99 beyond permitted long long).
7. Win9x import whitelist has or can add the exact M3 symbols; DDraw7 headers
   and dynamic loading work.
8. Screen metrics, wallpaper SPI, registry style, and GDI DIB paths are
   available and testable under Wine.
9. 4M pixel cap and memory budgets are plausible under the arena.
10. End with GO/NO-GO. Any false assumption is a STOP, not a workaround.

## 13. Review Focus

- **Resolution:** never assume 640x480; every wallpaper/composition test uses a
  screen-size matrix.
- **Memory:** 4M pixel cap, row streaming, no hidden heap, arena exhaustion.
- **C89/toolchain:** codec kernels must compile under C89/OWC/MSVC without
  new compiler features; no `u8` overflow traps.
- **Win9x:** wallpaper is BMP; no stretch/Active Desktop dependency; import
  gate; no static DDraw.
- **Offline/corrupt input:** bad cache/manifest/CRC, empty collection, truncated
  codec data must fail cleanly and keep last wallpaper.
- **Wrapper/kit:** Win9x-safe wrapper entry points; no `cd /d`; logs retained.

## 14. Exit criteria

- `std_deflate` gzip, ZIP, PNG, JPEG, GIF, TGA, PNM, BMP read, image, JSON,
  PNG encoder all pass focused and full gates.
- Seed v162 packages 97 std files/96 `std_*.zig`/by-path 79; fixed point
  unchanged; `STD_README.MD` updated.
- `z98view` opens, fits, saves BMP; `z98wall --once` composes and sets a
  screen-sized BMP; `--folder`/collection/offline rotate; fetch adapters work
  under Wine/evidence; optional `z98zip` works if enabled.
- M3 kit builds with OWC/MinGW/MSVC wrappers on target; Win98 operator signoff
  remains the external gate.
