> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# z98arch on Windows 98 / Win9x — build and operator checklist

`z98arch.exe` is the P5-M4C Internet Archive publisher. This note is the Win9x
build/run guide and the real-hardware acceptance checklist. Wine results are
evidence only; every hardware line below is **PENDING** until the operator runs
it on a real Win98 machine, and is never recorded as PASS from CI.

## Build (no-CRT Win9x)

Run from the repo root with the v173 seed-built compiler:

```sh
ROOT="$PWD" DUMP_TARGET=-osw EXTRA_LIBS="-lwsock32" \
  bash scripts/win32_cross/cross_nocrt.sh \
  /tmp/p5m4c_work/zig1_5_clean examples/z98/z98arch/main.zig \
  /tmp/p5m4c_arch/win /tmp/p5m4c_arch/z98arch.exe
bash scripts/win32_cross/check_win9x_imports.sh \
  /tmp/p5m4c_arch/z98arch.exe 9x
```

Expected: `XRUNRC=0` and `IMPORT GATE PASS (9x)`. The PE imports KERNEL32,
WSOCK32, and the shared M4B root-CA/time modules; **no MSVCRT.DLL**. Copy
`z98arch.exe` to the Win98 test directory. The M4B root store is loaded from the
shared TLS helper (M1 CA store); no private credential is embedded.

`tests/tier_arch.sh` performs the same cross-build and import gate as part of
its focused run.

## Operator checklist (real Win98)

Run each command from the Win98 command prompt and record the exact output.

1. **Store keys.**

   ```text
   z98arch.exe --set-key ACCESSKEY:SECRET
   ```

   Expected: exit 0 and `z98arch: key saved`. `z98arch.cred` appears beside the
   executable. Do not paste the secret into a transcript.

2. **Reject an oversized file.**

   ```text
   z98arch.exe BIG.PNG
   ```

   For a file at/above 4 GiB, expect exit 1 and exactly
   `z98arch: file too large` with no upload output and no network traffic.

3. **Publish one image.**

   ```text
   z98arch.exe PHOTO.PNG
   ```

   Expected: exit 0 and five output lines beginning
   `z98arch: uploaded z98-image-...`, followed by `item:`, `file:`,
   `metadata:`, and `qr:`. Open the item URL in a browser and confirm the
   image and metadata are present. The QR BMP is `z98arch-qr.bmp` beside the
   executable.

4. **Reject a non-image.**

   ```text
   z98arch.exe NOTES.TXT
   ```

   Expected: exit 1 and `z98arch: not an image` with no PUT.

5. **Forget credentials.**

   ```text
   z98arch.exe --forget
   ```

   Expected: exit 0, `z98arch: credentials forgotten`, and `z98arch.cred`
   removed.

6. **Record.** Record the file size, exact output lines, exit codes, and
   whether the M4B time gate worked on the hardware RTC. Do not record a live
   endpoint as PASS from Wine; Wine is evidence only.

## Notes

- The file is streamed twice (sniff/CRC, then the PUT body); it is never loaded
  whole.
- The upload follows at most 5 HTTPS `307`/`308` redirects whose target host
  matches `archive.org`; any other host fails closed.
- Crash state: `crash.dmp`/`crash.log` beside the executable; backtrace text is
  redacted with the registered credential before writing.
- Live archive.org success is operator-only. CI uses recorded mock transports.
