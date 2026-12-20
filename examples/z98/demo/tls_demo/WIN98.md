> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# tls_demo on Windows 98 / Win9x — build and smoke test

`tls_demo.exe` is the M4B HTTPS GET/POST demo with explicit PQ and AES-256
offers. This is the Win9x build/run note. Wine results are evidence only; every
real-hardware line below is **PENDING** until an operator runs it on a real
Win98 machine.

## Build (no-CRT Win9x)

The kit under `lin_bin/p5m4_kit/tls_demo/` already contains the emitted C89
sources (seed v170) and the wrappers. From the app directory:

```bat
tls_demo_owc_nocrt.bat
REM or: sh tls_demo_mingw_nocrt.sh
REM or: tls_demo_msvc_nocrt.bat
```

The PE imports only `KERNEL32.DLL` and `WSOCK32.DLL` (no CRT/msvcrt) and passes
`scripts/win32_cross/check_win9x_imports.sh 9x`. Copy `tls_demo.exe` and
`ca_store.bin` (8.3-safe name, e.g. `CA_STORE.BIN`) into one Win98 directory.

## Operator smoke test (real Win98)

Run from the directory holding both files. Pass `--clock <unix>` only when the
RTC is dead or implausible.

1. **Default HTTPS remains unchanged.**

   ```text
   tls_demo.exe https://example.com/ ca_store.bin
   ```

   Expected: `status=200`, body output, the `tls_demo ok ...` resource line,
   then `tls_group=classical` and `tls_fallback=false` (no `--pq`).

2. **PQ offer / classical fallback.**

   ```text
   tls_demo.exe --pq https://example.com/ ca_store.bin
   ```

   Expected: `status=200`; if the server selected a classical group,
   `tls_group=classical` and `tls_fallback=true`. Against a PQ-capable peer,
   `tls_group=x25519mlkem768` or `secp256r1mlkem768` and `tls_fallback=false`.

3. **AES-256 suite offer (combinable).**

   ```text
   tls_demo.exe --aes256 https://example.com/ ca_store.bin
   tls_demo.exe --pq --aes256 https://example.com/ ca_store.bin
   ```

   Expected: the same status/resource lines; the `tls_*` lines still report the
   negotiated group and fallback. Both flags default off and may be combined.

4. **Record.** Record the exact endpoint, `status`, `tls_group`,
   `tls_fallback`, exit code, and whether `--clock <unix>` was needed. Do not
   record a Wine run as a hardware PASS.

## Notes

- The demo never prints key material, session keys, or certificates.
- `tls_group`/`tls_fallback` come from the frozen TLS API
  (`TlsSession.peer_group` and `std_tls.fallbackUsed()`).
- Win95 needs the Winsock 2 update; Win98/ME ship it.
- Real hardware, OWC, and MSVC results remain operator gates.
