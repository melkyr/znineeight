> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# win_m2_shell_resident_xmod

Purpose: durable repro and regression guard for the P5-M2 Win32 binding
collision between `std_shell` and `std_resident` (Task 10; fixed by Task 11c).

- Seed: v159, fixed point `9b0f17fb245692bd4a93bc8008d4ef7c`
- Compiler: `/tmp/p5m2_std/zig1_5_clean`
- Not in `scripts/stdlib/expected_dirs.txt`; this is a Windows cross fixture.
- Before Task 11c: `XRUNRC=GCCFAIL` because two declarations of
  `Shell_NotifyIconA` entered one translation unit:
  - `std_shell_pal.zig` included `<shellapi.h>` (`DWORD`, `PNOTIFYICONDATAA*`)
  - `std_resident_pal.zig` injected/declared `(unsigned int, void*)`
- After Task 11c: `XRUNRC=0` and the PE32 console image runs. Both PALs use the
  shared `std_win32_shell` owner, whose injection is type-compatible with
  shellapi.h.

Command:

```sh
ROOT="$PWD" DUMP_TARGET=-osw EXTRA_LIBS="-luser32 -lshell32 -ladvapi32" \
  bash scripts/win32_cross/cross_nocrt.sh /tmp/p5m2_std/zig1_5_clean \
  repro/mi_matrix/win_m2_shell_resident_xmod/main.zig \
  /tmp/p5m2_shell_resident /tmp/p5m2_shell_resident/prog.exe
```

Run:

```sh
xvfb-run -a wine /tmp/p5m2_shell_resident/prog.exe
```

Expected: `XRUNRC=0`, run exit code 0, no conflicting-types diagnostic.
