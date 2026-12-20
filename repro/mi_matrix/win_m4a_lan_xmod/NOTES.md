> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# win_m4a_lan_xmod

Purpose: Windows/Wine evidence for the Task 5 LAN address selection:

- `std_net.localAddresses` over the existing Winsock 1.1 `gethostname` /
  `gethostbyname` bindings (`WSAStartup(1,1)` via `std_net.init`).
- `std_net.lanCandidates`, `std_net.selectLanAddress`,
  `std_net.lanAddress`.
- No `WSAIoctl`, `WS2_32.DLL`, or `IPHLPAPI.DLL`; no new DLL is added. The
  cross link adds only the already-authorized `-lwsock32`; this fixture does
  not import `std_shell`, so it needs no shell OS libs.

Assertions are invariant-based because Wine's adapter set is not fixed:
`localAddresses` writes at most 8 entries and never `0.0.0.0`; `lanCandidates`
returns RFC1918 addresses only and never loopback/link-local/`0.0.0.0`; the
synthetic selector picks 10.1.2.3 and rejects loopback-only; the explicit
override `192.168.50.7` always wins; the no-override `lanAddress` result is null
exactly when the candidate list is empty and otherwise matches a candidate.

`expected.txt`: `lan ok`; `expected.rc`: `0`.

Command:

```sh
ROOT="$PWD" DUMP_TARGET=-osw \
  EXTRA_LIBS="-lwsock32" \
  bash scripts/win32_cross/cross_nocrt.sh /tmp/p5m4a_work/zig1_5_clean \
  repro/mi_matrix/win_m4a_lan_xmod/main.zig \
  /tmp/p5m4a_lan_win /tmp/p5m4a_lan_win/prog.exe
```

Run:

```sh
rm -rf /tmp/p5m4a_lan_wine && mkdir -p /tmp/p5m4a_lan_wine
WINEPREFIX=/tmp/p5m4a_lan_wine WINEARCH=win32 WINEDEBUG=-all \
  xvfb-run -a wine /tmp/p5m4a_lan_win/prog.exe
```

Expected: `lan ok`, run exit code 0. Import gate:

```sh
bash scripts/win32_cross/check_win9x_imports.sh /tmp/p5m4a_lan_win/prog.exe 9x
```
