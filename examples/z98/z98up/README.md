> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# z98up — YouTube upload (P5-M4C Task 12)

`z98up` uploads one video to YouTube through the official Google OAuth device
flow and the YouTube resumable-upload protocol. It is the P8 adapter over the
shared M4C TLS/credential/mock helpers and the `std_upload` 256 KiB chunk
substrate.

## Usage

```text
z98up --youtube <file>
z98up --set-client <id>:<secret>
z98up --paste-refresh-token <token>
z98up --forget
```

- `<file>` is any regular non-empty video file. The file is inspected (size +
  CRC-32) before any network request, so a missing or empty file fails before
  the device flow.
- `--set-client` stores the BYO OAuth `<client id>:<client secret>` pair in
  `z98up.client` beside the executable (CRC + rollback through
  `examples/z98/common/cred.zig`). A client is required.
- `--paste-refresh-token` stores a refresh token directly in `z98up.cred`
  (the fallback when the device flow is unavailable).
- `--forget` removes `z98up.client`, `z98up.cred`, and `z98up.state` (plus the
  `.tp`/`.bk` rollback siblings) and zeroes the in-memory slots.

The refresh token, client secret, and any pasted token are never printed,
logged, or formatted into an error. Crash backtraces are redacted before
`crash.log` is written. Access tokens are memory-only.

## Device flow

1. `POST https://oauth2.googleapis.com/device/code` with `client_id` and the
   `https://www.googleapis.com/auth/youtube` scope.
2. Print the `verification_url`, a large boxed `user_code`, and a 1-bit BMP QR
   of the verification URL (`z98up-qr.bmp`). The user code is case-sensitive and
   is shown as prominent text because the QR carries only the URL.
3. Poll `POST https://oauth2.googleapis.com/token`:
   - `authorization_pending` retries at the current interval;
   - `slow_down` adds 5 seconds and retries;
   - `access_denied`, `expired_token`, `invalid_client`, and `invalid_grant`
     stop with a mapped error.
4. On success the refresh token is saved through `CredentialSlot`; the access
   token stays in memory. A stored refresh token is refreshed first on later
   runs.

## Upload shape

1. `POST https://www.googleapis.com/upload/youtube/v3/videos?uploadType=resumable&part=snippet,status`
   with `Authorization: Bearer`, `X-Upload-Content-Length`,
   `X-Upload-Content-Type`, and a `{"snippet":...,"status":...}` video resource
   (`privacyStatus` is `private`). The `Location` response header is the session
   URI.
2. `PUT <session URI>` in 262144-byte chunks with `Content-Range:
   bytes <first>-<last>/<total>` through `std_upload.uploadStream`. A `308
   Resume Incomplete` + `Range` resumes at the confirmed byte; the last chunk
   may be shorter.
3. Before resuming from persisted state, `PUT` an empty body with
   `Content-Range: bytes */<total>` to reconcile the server-confirmed bytes.
   `308` + `Range` resumes there, `200` means the video is already complete,
   and `404` restarts the session.
4. 5xx status queries retry on the same session under the deterministic
   `std_upload` backoff (1s/2s/4s/8s/16s/32s/60s plus jitter).
5. A final status query returns the video id; the app prints:

```text
z98up: uploaded <video id>
video: https://youtu.be/<video id>
quota: videos.insert 1 unit; 100/day bucket (10000/day overall); resets midnight PT
```

`z98up.state` persists the session URI (2 KB), confirmed bytes lo/hi, and file
identity (size + CRC-32) through `std_state` CRC + rollback. A restart with the
same file resumes the session; a different file discards it.

The app compacts the HTTP scratch arena after each request head, so the shared
`std_http` 1 MiB stream buffer does not accumulate across a multi-chunk upload;
the chunk buffer and caller-supplied headers stay below the compaction base.

## Quota

Google exposes no quota-query endpoint. The printed line is the pinned
`videos.insert` cost and bucket: 1 unit in its own 100/day bucket, inside the
default 10,000 units/day overall, resetting at midnight Pacific.

## Recorded gate

```sh
ZIG=/tmp/p5m4c_work/zig1_5_clean
cp sf/src/std*.zig /tmp/p5m4c_work/lib/
sh examples/z98/z98up/tests/tier_up.sh
```

`tier_up.sh` builds `tests/up_test.zig` against
`examples/z98/common/mock_http.zig` and uses only recorded responses in
`tests/fixtures/`; no socket, DNS, TLS, or live network is touched. It covers
the pending/slow_down/denied/expired/refresh flows, the user-code banner,
session-init `Location`, status query and 5xx retry, 256 KiB alignment,
restart resume, paste/refresh fallback, quota text, QR BMPs, state CRC, and
token redaction. It also builds the CLI, checks
`--set-client`/`--paste-refresh-token`/`--forget`, asserts early file
rejection, and runs the guarded no-CRT Win9x cross-build/import gate when
MinGW is available.

Live YouTube acceptance and real Win98 hardware remain operator-only.
