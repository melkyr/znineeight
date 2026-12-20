> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# stdlib_upload_xmod

Task 7 fixture for the shared upload substrate in `sf/src/std_upload.zig`.

## Contract

Drives `uploadStream` through a mock `std_http.HttpTransport` (no sockets).
GREEN contract: deterministic byte-exact stdout `upload ok\n` with exit code 0.

## Covered

- **One-shot PUT** (`chunk_size=0`): exact `Content-Length`, exact streamed
  body, no `Content-Range` added by the substrate.
- **2 KB `Location`**: a 2048-byte session URI is copied verbatim into
  `UploadResult.location` with `location_len == 2048`.
- **256 KiB chunks** (`chunk_size=262144`): three PUTs for 600000 bytes with
  exact per-chunk `Content-Length` and
  `Content-Range: bytes <start>-<end>/<total>`.
- **`308 Resume Incomplete` + `Range`**: a partial ack (`bytes=0-99999`)
  resumes the buffered chunk at 100000 without re-reading the source, then
  sends the remaining chunk and the tail; every request body is byte-exact.
- **Restart resume**: a pre-set lo/hi state offset (262144) makes the source be
  skipped to that offset before the first PUT; only the remaining range is
  sent, proving resume survives a restart.
- **Retry/backoff**: a retryable 500 is retried under the deterministic ladder
  (`1000/2000/4000/8000/16000/32000/60000` ms plus deterministic jitter), the
  retried chunk body is replayed from the buffer, and the state is cleared on
  success. The explicit `std_upload.UploadIo.sleep_fn` seam records delays
  instead of sleeping.
- **Non-retryable abort**: a source `error.NonRetryable` sends no request; an
  HTTP 401 is returned as `NonRetryable` without a retry or backoff.
- **`TooLarge`**: `chunk_size=0` with `total_hi != 0` returns `TooLarge` before
  any request and without reading the source.
- **Resume-state CRC/rollback**: `encodeState`/`decodeState` use a 4-byte
  `std_state.crc32`; a corrupted state returns `BadState` and leaves the
  caller's state untouched.
- **Redaction**: `redactHeader` hides sensitive header values; `redactUrl`
  removes userinfo/password and sensitive query values while keeping benign
  text.
- **lo/hi reassembly**: `totalFromHiLo` reconstructs a 64-bit length into an
  `i64` local (`hi=1, lo=5` -> 4294967301).

The fixture supplies an explicit UploadIo with recording sleep_fn so the ladder
is asserted without wall-clock sleeps; it uses a fresh arena per scenario over
a global storage block.
