> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# z98sky — Bluesky publish (P5-M4C Task 11)

`z98sky` posts one image to Bluesky through the AT Protocol XRPC API using an
app password. It is the M4C secondary publish demo after `z98arch`.

## Usage

```text
z98sky <image>
z98sky --set-app-password <handle>:<password>
z98sky --forget
```

- `<image>` is PNG, JPEG, GIF, BMP, TGA, or PNM.
- `--set-app-password` stores the exact `<handle>:<password>` pair in
  `z98sky.cred` beside the executable (CRC + rollback through
  `examples/z98/common/cred.zig`).
- `--forget` removes `z98sky.cred` (and its `.tp`/`.bk` rollback siblings).

The app password and JWTs are never printed, logged, or formatted into an
error. Crash backtraces are redacted before `crash.log` is written.

## Publish shape

1. `POST https://bsky.social/xrpc/com.atproto.server.createSession` with
   `{"identifier":"<handle>","password":"<app password>"}`.
2. Decode the image, fit the long edge to at most 1000 px, and encode a
   fixed-Huffman PNG (`std_pngenc.encodeCompressed`).
3. If the PNG exceeds 1,000,000 bytes, retry at 20% smaller dimensions for at
   most 4 attempts. If none fit, post text only and print
   `image: skipped (image too large)`.
4. `POST com.atproto.repo.uploadBlob` with `Authorization: Bearer <accessJwt>`
   and `Content-Type: image/png`.
5. `POST com.atproto.repo.createRecord` with
   `collection: "app.bsky.feed.post"`, ASCII `text` (at most 300 bytes),
   `createdAt` exactly `YYYY-MM-DDTHH:MM:SS.000Z`, and an
   `app.bsky.embed.images` embed whose `image` is the uploaded blob.
6. A `401` on uploadBlob/createRecord triggers one
   `com.atproto.server.refreshSession` with the refresh JWT and a retry.

The post URL is `https://bsky.app/profile/<handle-or-did>/post/<rkey>`.
It is printed as `post: <url>` and rendered as a 1-bit BMP (`z98sky-qr.bmp`).
If the URL exceeds `std_qr.MAX_URL` (134 bytes), the same BMP path renders the
URL text instead of a QR matrix, and the printed URL remains the source of
truth.

Default post text is the input filename filtered to printable ASCII, capped at
300 bytes; an empty result becomes `Posted from Z98`.

## Recorded gate

```sh
ZIG=/tmp/p5m4c_work/zig1_5_clean
cp sf/src/std*.zig /tmp/p5m4c_work/lib/
sh examples/z98/z98sky/tests/tier_sky.sh
```

`tier_sky.sh` builds `tests/sky_test.zig` against
`examples/z98/common/mock_http.zig` and uses only recorded responses in
`tests/fixtures/`; no socket, DNS, TLS, or live network is touched. It also
builds the CLI, checks `--set-app-password`/`--forget`, and runs the guarded
no-CRT Win9x cross-build/import gate when MinGW is available.

Live bsky.social acceptance and real Win98 hardware remain operator-only.
