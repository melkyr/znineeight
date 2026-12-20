> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# z98up on Windows 9x

`z98up` is a no-CRT console executable. It uses the shared M4B TLS/root-CA/time
transport (`examples/z98/common/tls_http.zig`), the shared credential helper
(`examples/z98/common/cred.zig`), and the shared upload substrate
(`sf/src/std_upload.zig`). No compiler feature change is required.

## Build and import gate

```sh
ZIG=/tmp/p5m4c_work/zig1_5_clean
ROOT="$PWD" DUMP_TARGET=-osw EXTRA_LIBS="-lwsock32" \
  bash scripts/win32_cross/cross_nocrt.sh \
  "$ZIG" examples/z98/z98up/main.zig /tmp/z98up_cross /tmp/z98up_cross/z98up.exe
bash scripts/win32_cross/check_win9x_imports.sh /tmp/z98up_cross/z98up.exe 9x
```

`tier_up.sh` runs both steps automatically when `i686-w64-mingw32-gcc` and
`i686-w64-mingw32-objdump` exist, and asserts a PE32 i386 console image plus a
closed-world Win9x import set.

## Operator checklist (real Win98 / live YouTube)

1. Copy `z98up.exe` beside the other z98 tools (for example `C:\Z98`).
2. Create a Google OAuth client of the TV/limited-input type for the YouTube
   Data API and note its client id and secret.
3. Run `z98up --set-client <id>:<secret>`. Confirm `z98up.client` appears
   beside the executable and no secret appears on screen or in `crash.log`.
4. Either run `z98up --paste-refresh-token <token>` with an existing refresh
   token, or let the device flow print the verification URL, large user code,
   and `z98up-qr.bmp`.
5. Ensure the M1 clock is plausible (2026 or later) and the M4B root store is
   available; TLS uses the shared time gate and root CA.
6. Run `z98up --youtube C:\PATH\CLIP.MP4`. The upload can be interrupted and
   restarted with the same file; `z98up.state` resumes the same session.
7. Confirm the printed `video:` URL resolves and the quota line is shown.
8. Run `z98up --forget` and confirm `z98up.client`, `z98up.cred`, and
   `z98up.state` are gone.

Live YouTube success and real Win98 hardware are not claimed by CI; the
recorded gate uses only `tests/fixtures/` and no live network.
