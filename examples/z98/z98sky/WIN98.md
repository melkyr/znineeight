> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# z98sky on Windows 9x

`z98sky` is a no-CRT console executable. It uses the shared M4B TLS/root-CA/time
transport (`examples/z98/common/tls_http.zig`) and the shared credential helper
(`examples/z98/common/cred.zig`). No compiler feature change is required.

## Build and import gate

```sh
ZIG=/tmp/p5m4c_work/zig1_5_clean
ROOT="$PWD" DUMP_TARGET=-osw EXTRA_LIBS="-lwsock32" \
  bash scripts/win32_cross/cross_nocrt.sh \
  "$ZIG" examples/z98/z98sky/main.zig /tmp/z98sky_cross /tmp/z98sky_cross/z98sky.exe
bash scripts/win32_cross/check_win9x_imports.sh /tmp/z98sky_cross/z98sky.exe 9x
```

`tier_sky.sh` runs both steps automatically when `i686-w64-mingw32-gcc` and
`i686-w64-mingw32-objdump` exist, and asserts a PE32 i386 console image plus a
closed-world Win9x import set.

## Operator checklist (real Win98 / live Bluesky)

1. Copy `z98sky.exe` beside the other z98 tools (for example `C:\Z98`).
2. Create a Bluesky app password in the account settings (not the account
   password).
3. Run `z98sky --set-app-password user.bsky.social:xxxx-xxxx-xxxx-xxxx`.
   Confirm `z98sky.cred` appears beside the executable and no password appears
   on screen or in `crash.log`.
4. Ensure the M1 clock is plausible (2026 or later) and the M4B root store is
   available; TLS uses the shared time gate and root CA.
5. Run `z98sky C:\PATH\IMAGE.PNG`.
6. Confirm the printed `post:` URL resolves in a browser and
   `z98sky-qr.bmp` scans (or shows the URL text when the URL exceeds 134 bytes).
7. Run `z98sky --forget` and confirm `z98sky.cred` is gone.

Live bsky.social success and real Win98 hardware are not claimed by CI; the
recorded gate uses only `tests/fixtures/` and no live network.
