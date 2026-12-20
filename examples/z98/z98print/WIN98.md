> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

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
- The picker is a cell-native UI with an address field, printer list, format
  options, progress row, and action buttons. Print/progress runs on timer ticks;
  Cancel issues a real Cancel-Job after submission. First/expired pins are
  modal-gated and a changed pin hard-blocks the request.
- `F1` opens a focus-trapped help overlay closed by `F1`/`Esc`/`Enter` with
  the z98print key map, CLI/commands, and 16-token colour legend; the hint and
  status row advertise `F1 help`. Printer/IPP/TOFU policies are unchanged.
- The recorded tier opens no live socket and makes no Win98 claim.
