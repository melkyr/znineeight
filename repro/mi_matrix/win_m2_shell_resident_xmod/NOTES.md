# win_m2_shell_resident_xmod

Purpose: durable repro for the P5-M2 Win32 binding collision between
`std_shell` and `std_resident`.

- Seed: v159, fixed point `9b0f17fb245692bd4a93bc8008d4ef7c`
- Compiler: `/tmp/p5m2_std/zig1_5_clean`
- Not in `scripts/stdlib/expected_dirs.txt`; this is a Windows cross fixture.
- Current expected result: `XRUNRC=GCCFAIL` because two declarations of
  `Shell_NotifyIconA` enter one translation unit:
  - `std_shell_pal.zig:8` includes `<shellapi.h>` (`DWORD`, `PNOTIFYICONDATAA*`)
  - `std_resident_pal.zig:22,139` injects/declares `(unsigned int, void*)`

Command:

```sh
ROOT="$PWD" DUMP_TARGET=-osw EXTRA_LIBS="-luser32 -lshell32 -ladvapi32" \
  bash scripts/win32_cross/cross_nocrt.sh /tmp/p5m2_std/zig1_5_clean \
  repro/mi_matrix/win_m2_shell_resident_xmod/main.zig \
  /tmp/p5m2_shell_resident /tmp/p5m2_shell_resident/prog.exe
```

Observed failure:

```text
conflicting types for 'Shell_NotifyIconA'
```

After Task 11, this same fixture must build and run with `XRUNRC=0`.
