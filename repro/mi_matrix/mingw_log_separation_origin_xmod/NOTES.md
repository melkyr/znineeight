> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# mingw_log_separation_origin_xmod

P5-M2 Investigation Task I2. Evidence-only repro for the **mixed-toolchain log
defect**. There is no new Z98 source: the fixture is the kit-v1 capture layout.

## Contamination evidence

`lin_bin/p5_m2_kit/z98drop/mingw_out/main_E62FAFF1.err` is an OpenWatcom
diagnostic file, not MinGW output:

```text
std_win32_shell_547433DF.h(8): Error! E1026: Invalid declarator
std_win32_shell_547433DF.h(8): Error! E1009: Expecting ';' but found 'int'
std_net_A8A17192.h(10): Error! E1026: Invalid declarator
std_net_A8A17192.h(10): Error! E1009: Expecting ';' but found 'int'
main_E62FAFF1.c(184): Error! E1010: Type mismatch
main_E62FAFF1.c(184): Note! I2003: source conversion type is ...
```

The same bytes are in the OWC capture
`lin_bin/p5_m2_kit/z98drop/owc_out/main_E62FAFF1.err`.

Conversely, the MinGW captures lose their real stderr. For example
`lin_bin/p5_m2_kit/qrtool/mingw_out/00.txt` and
`lin_bin/p5_m2_kit/z98res/mingw_out/00.txt` end with:

```text
BUILD FAILED
see *.err for OWC or the console for MinGW stderr
```

but contain no gcc/linker diagnostics. The actual undefined-library errors from
the MinGW link existed only on the operator console.

## Mechanism

The compiler-generated scripts share fixed names and capture only stdout:

- Both `build_owc_*.bat` and `build_mingw_*.bat` truncate the same `00.txt` and
  append command/stdout (`>> 00.txt`).
- OWC writes per-TU `*.err` diagnostics; those files survive in the output
  directory.
- MinGW gcc writes diagnostics to stderr. The scripts send stdout to `00.txt`
  and let stderr go to the console; Win9x `command.com` has no `2>`/`2>&1`
  stream merge, so the `.bat` cannot record it.
- If OWC and MinGW run in the same directory (or captures are copied together),
  the stale OWC `.err` is read as MinGW output and the real MinGW stderr is
  gone.

This is a **kit-generator log-integrity defect**, not an ABI/compile fact.

## F2 requirement (frozen in the I2 investigation doc)

- Never share log names between toolchains. OWC: `owc_00.txt` + per-TU
  `owc_<tu>.err`. MinGW: a single `mingw_build.log` containing commands and
  both streams.
- Capture stderr for both compile and link. On Win9x `command.com` the current
  `.bat` cannot; MinGW evidence must therefore be captured through the POSIX
  `build_target.sh`/Wine/MSYS harness (`> log 2>&1`), or a verified
  stderr-capable helper. Do not claim Win9x `.bat` stderr capture.
- Clear each toolchain's own logs at start; never delete or reinterpret the
  other toolchain's files.
- Kit validation fails on cross-toolchain signatures: OWC `Error! E####` /
  `Warning! W####` inside a MinGW log, or gcc `undefined reference` /
  `error:` inside an OWC log.
