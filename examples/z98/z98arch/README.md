> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# z98arch — Internet Archive publish

`z98arch.exe` publishes one image file to the Internet Archive through the
S3-like ias3 endpoint. It is a no-CRT Win9x PE32 console tool built on the
shared M4C TLS/credential/upload stack.

## Usage

```text
z98arch.exe <file>
z98arch.exe --set-key <access>:<secret>
z98arch.exe --forget
```

- `<file>` is streamed. The tool never loads the whole image into memory.
- `--set-key` stores the IA access/secret pair in `z98arch.cred` beside the
  executable using `std_state` CRC + rollback. It is never printed or logged.
- `--forget` removes `z98arch.cred` (and its `.tp`/`.bk` siblings) and zeroes
  the in-memory slot.

## Upload shape

```text
PUT https://s3.us.archive.org/<identifier>/<filename>
Authorization: LOW <access>:<secret>
x-archive-auto-make-bucket: 1
x-archive-meta-mediatype: image
x-archive-meta-collection: opensource
x-archive-meta-title: <identifier>
x-archive-queue-derive: 0
x-archive-size-hint: <bytes>
Content-Type: image/<format>
Content-Length: <bytes>
Expect: 100-continue
```

- The upload uses `std_upload.uploadPutRedirect` with the Task 9C IA policy:
  `max_hops=5`, HTTPS-only, `allow_host_suffix="archive.org"`, sensitive
  headers forwarded. IA's common `307 Location` (for example
  `s3.us.archive.org` -> `ia*.us.archive.org`) replays the body.
- Transient 5xx failures retry with the shared deterministic backoff; the
  replayable source is rewound before each retry.
- `<filename>` is the input basename, percent-encoded into the request path.
- `<identifier>` is deterministic and ASCII:
  `z98-image-<yyyymmdd>-<crc32hex>` (27 bytes, hard cap 100). The date is the
  UTC publish day; the CRC-32 is over the exact file bytes. Same content and
  day produce the same identifier; different content differs.
- Non-image input (PNG/JPEG/GIF/BMP/TGA/PNM magic only) is rejected with
  `z98arch: not an image` before any PUT.
- Files at or above 4 GiB (`total_hi != 0`) are rejected with
  `z98arch: file too large` before any read or PUT.

## Output

```text
z98arch: uploaded z98-image-<yyyymmdd>-<crc32hex>
item: https://archive.org/details/<identifier>
file: https://archive.org/download/<identifier>/<filename>
metadata: https://archive.org/metadata/<identifier>
qr: <path>/z98arch-qr.bmp
```

`z98arch-qr.bmp` is a 1-bit BMP QR of the item URL (4 px/module, 4-module
quiet zone). The item URL is at most 128 bytes using the 100-byte identifier
cap, well inside `std_qr.MAX_URL=134`; a text-BMP fallback remains for any
over-capacity URL.

## Credentials and crash state

`--set-key` and upload both call `cred.installCrashRedaction()` before any
credential load. The app's trap handler writes `crash.dmp`/`crash.log` beside
the executable and runs `cred.redactCrashState()` over the backtrace before it
is written. Secret bytes are never included in an error or normal log line.

## Build and focused tier

```sh
ZIG=/tmp/p5m4c_work/zig1_5_clean OUT=/tmp/p5m4c_arch \
  sh examples/z98/z98arch/tests/tier_arch.sh
```

Expected: `TIER_ARCH PASS` with no live network. The tier builds
`tests/arch_test.zig` against `examples/z98/common/mock_http.zig` and the
recorded `tests/fixtures/*.http` responses, then checks the CLI credential
paths and the sparse 4 GiB reject. Real Win98 and live archive.org acceptance
are operator-only; see `WIN98.md`.
