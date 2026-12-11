# z98print on Windows 9x

Status: build and replay evidence only (Wine/Xvfb on Linux). Real Win98
hardware and a live CUPS device remain operator-only PENDING.

- Cross-build with `scripts/win32_cross/cross_nocrt.sh` and
  `EXTRA_LIBS="-lwsock32 -luser32 -lgdi32"`.
- The Win9x import gate must stay inside the closed world
  (`KERNEL32.DLL`, `USER32.DLL`, `GDI32.DLL`, `WSOCK32.DLL`).
- The app uses `std_net`/`std_tls`; there is no Win32 import in neutral code
  and no resident service.
- TOFU pins live beside the executable in plaintext `known_hosts.ini`.
- The recorded tier opens no live socket and makes no Win98 claim.
